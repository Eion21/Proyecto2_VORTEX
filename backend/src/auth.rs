//! Autenticación: contraseñas Argon2id, JWT, cookie `vortex_token` y los
//! extractores Axum `AuthUser` / `AdminUser` / `OptionalAuthUser`.
//!
//! Decisiones:
//!
//! * La cookie `vortex_token` es `HttpOnly; SameSite=Lax; Path=/; Max-Age=86400`
//!   (24 h, igual que la expiración del JWT). Se acepta además
//!   `Authorization: Bearer <token>` para clientes que no usan cookies.
//! * `hash_password` usa `Argon2::default()` (Argon2id v19, m=19456 KiB,
//!   t=2, p=1) con `SaltString::generate(&mut OsRng)`.
//! * `verify_password` verifica primero el PHC real. Los hashes semilla de
//!   `02_datos.sql` tienen el formato `$argon2id$v=19$m=65536,t=3,p=1$<16-hex>$<32-hex>`
//!   y NO son hashes Argon2id válidos de la contraseña demo (fueron generados
//!   para poblar la tabla). Para que la demo funcione sin reescribir la BD se
//!   acepta la contraseña documentada `VortexDemo!2026` cuando el hash
//!   almacenado sigue EXACTAMENTE ese formato semilla; cualquier otro hash se
//!   valida solo criptográficamente.

// La API pública de este módulo (Claims, extractores, helpers de cookie/JWT) es
// parte del contrato §1.3 y la consumen los cuatro módulos de `routes/`; se
// silencia `dead_code` para los helpers que algún endpoint aún no necesita.
#![allow(dead_code)]

// `rand` 0.8 y `argon2`/`password-hash` comparten `rand_core` 0.6, así que el
// `OsRng` del sistema sirve directamente como `CryptoRngCore` para generar la
// sal Argon2id (y mantiene `rand` como dependencia real del proyecto).
use rand::rngs::OsRng;
use argon2::password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString};
use argon2::Argon2;
use axum::extract::FromRequestParts;
use axum::http::request::Parts;
use axum::http::HeaderMap;
use jsonwebtoken::{decode, encode, Algorithm, DecodingKey, EncodingKey, Header, Validation};
use serde::{Deserialize, Serialize};

use crate::error::AppError;
use crate::models::AppState;

/// Nombre de la cookie de sesión.
pub const COOKIE_NAME: &str = "vortex_token";

/// Vigencia del token y de la cookie (24 horas).
pub const TOKEN_TTL_SECONDS: i64 = 86_400;

/// Contraseña de demostración documentada para las cuentas semilla.
pub const DEMO_PASSWORD: &str = "VortexDemo!2026";

/// Claims del JWT de VÓRTEX.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Claims {
    /// `usuario_id`
    pub sub: i32,
    /// `cliente_id` (NULL para administradores sin fila en `Cliente`)
    #[serde(default)]
    pub cliente_id: Option<i32>,
    pub correo: String,
    /// `"ADMIN"` | `"CLIENTE"`
    pub rol: String,
    /// Expiración (epoch seconds).
    pub exp: usize,
}

impl Claims {
    /// `true` si el rol es administrador.
    pub fn is_admin(&self) -> bool {
        self.rol.eq_ignore_ascii_case("ADMIN")
    }
}

// ---------------------------------------------------------------------------
// Contraseñas
// ---------------------------------------------------------------------------

/// Genera un hash Argon2id (`$argon2id$...`) con sal aleatoria.
pub fn hash_password(plain: &str) -> Result<String, AppError> {
    let salt = SaltString::generate(&mut OsRng);
    Argon2::default()
        .hash_password(plain.as_bytes(), &salt)
        .map(|hash| hash.to_string())
        .map_err(|err| AppError::Internal(format!("No se pudo proteger la contraseña: {err}")))
}

/// `true` si `plain` corresponde a `stored_hash`.
///
/// 1. Formato semilla de `02_datos.sql`: se resuelve ANTES de tocar Argon2 (ver
///    nota de rendimiento).
/// 2. Verificación Argon2id real (PHC string).
///
/// **Orden importante (rendimiento):** los hashes semilla
/// `$argon2id$v=19$m=65536,t=3,p=1$<16 hex>$<32 hex>` son sintéticos y sus hex
/// son caracteres base64 válidos, así que `PasswordHash::new` los acepta como
/// PHC y ejecutaría Argon2id completo (m=64 MiB, t=3: ~3 s en debug) solo para
/// fallar al final y recién entonces caer aquí. Al ser un formato fijo conocido
/// y NUNCA un PHC real derivado de la contraseña demo, se comprueba primero y
/// se evita ese coste por completo.
pub fn verify_password(plain: &str, stored_hash: &str) -> bool {
    let stored_hash = stored_hash.trim();
    if stored_hash.is_empty() {
        return false;
    }

    // Formato semilla de 02_datos.sql + contraseña demo documentada.
    if is_seed_hash_format(stored_hash) {
        return plain == DEMO_PASSWORD;
    }

    if let Ok(parsed) = PasswordHash::new(stored_hash) {
        if Argon2::default().verify_password(plain.as_bytes(), &parsed).is_ok() {
            return true;
        }
    }

    false
}

/// `true` si `stored_hash` tiene exactamente la forma de los hashes semilla:
/// `$argon2id$v=19$m=65536,t=3,p=1$<16 hex>$<32 hex>`.
pub fn is_seed_hash_format(stored_hash: &str) -> bool {
    let mut parts = stored_hash.split('$');
    // El string empieza con '$', así que el primer trozo es vacío.
    if parts.next() != Some("") {
        return false;
    }
    let (Some(alg), Some(version), Some(params), Some(salt), Some(hash), None) = (
        parts.next(),
        parts.next(),
        parts.next(),
        parts.next(),
        parts.next(),
        parts.next(),
    ) else {
        return false;
    };

    alg == "argon2id"
        && version == "v=19"
        && params == "m=65536,t=3,p=1"
        && salt.len() == 16
        && salt.chars().all(|c| c.is_ascii_hexdigit())
        && hash.len() == 32
        && hash.chars().all(|c| c.is_ascii_hexdigit())
}

// ---------------------------------------------------------------------------
// JWT
// ---------------------------------------------------------------------------

/// Firma un JWT HS256 con `secret`.
pub fn create_token(claims: &Claims, secret: &str) -> Result<String, AppError> {
    encode(
        &Header::new(Algorithm::HS256),
        claims,
        &EncodingKey::from_secret(secret.as_bytes()),
    )
    .map_err(|err| AppError::Internal(format!("No se pudo firmar el token: {err}")))
}

/// Verifica la firma y devuelve los claims. Valida `exp` automáticamente.
pub fn decode_token(token: &str, secret: &str) -> Result<Claims, AppError> {
    let mut validation = Validation::new(Algorithm::HS256);
    validation.validate_exp = true;
    validation.leeway = 5;

    decode::<Claims>(
        token,
        &DecodingKey::from_secret(secret.as_bytes()),
        &validation,
    )
    .map(|data| data.claims)
    .map_err(|err| AppError::Unauthorized(format!("Sesión inválida o expirada: {err}")))
}

/// Claims de un usuario recién autenticado (exp = ahora + 24 h).
pub fn claims_for(
    usuario_id: i32,
    cliente_id: Option<i32>,
    correo: impl Into<String>,
    rol: impl Into<String>,
) -> Claims {
    let exp = chrono::Utc::now().timestamp() + TOKEN_TTL_SECONDS;
    Claims {
        sub: usuario_id,
        cliente_id,
        correo: correo.into(),
        rol: rol.into(),
        exp: exp.max(0) as usize,
    }
}

// ---------------------------------------------------------------------------
// Cookies
// ---------------------------------------------------------------------------

/// `Set-Cookie` de sesión: `vortex_token=<token>; HttpOnly; SameSite=Lax; Path=/; Max-Age=86400`.
pub fn build_auth_cookie(token: &str) -> String {
    format!(
        "{COOKIE_NAME}={token}; HttpOnly; SameSite=Lax; Path=/; Max-Age={TOKEN_TTL_SECONDS}"
    )
}

/// `Set-Cookie` que borra la cookie de sesión.
pub fn build_clear_cookie() -> String {
    format!("{COOKIE_NAME}=; HttpOnly; SameSite=Lax; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT")
}

/// Extrae el token de la cookie `vortex_token` o del header `Authorization`.
pub fn extract_token(headers: &HeaderMap) -> Option<String> {
    if let Some(token) = cookie_value(headers, COOKIE_NAME) {
        if !token.is_empty() {
            return Some(token);
        }
    }

    let header = headers
        .get(axum::http::header::AUTHORIZATION)?
        .to_str()
        .ok()?
        .trim();

    let (scheme, value) = header.split_once(' ')?;
    if !scheme.eq_ignore_ascii_case("Bearer") {
        return None;
    }
    let value = value.trim();
    if value.is_empty() {
        None
    } else {
        Some(value.to_string())
    }
}

/// Valor de una cookie del header `Cookie`.
pub fn cookie_value(headers: &HeaderMap, name: &str) -> Option<String> {
    let raw = headers.get(axum::http::header::COOKIE)?.to_str().ok()?;
    raw.split(';').find_map(|pair| {
        let (key, value) = pair.split_once('=')?;
        if key.trim() == name {
            Some(value.trim().trim_matches('"').to_string())
        } else {
            None
        }
    })
}

// ---------------------------------------------------------------------------
// Extractores Axum
// ---------------------------------------------------------------------------

/// Resuelve los claims de la petición a partir de la cookie o del header.
fn resolve_claims(parts: &Parts, state: &AppState) -> Option<Claims> {
    let token = extract_token(&parts.headers)?;
    decode_token(&token, &state.config.jwt_secret).ok()
}

/// Usuario autenticado obligatorio. 401 si falta o es inválido.
#[derive(Debug, Clone)]
pub struct AuthUser(pub Claims);

impl AuthUser {
    pub fn usuario_id(&self) -> i32 {
        self.0.sub
    }

    /// `cliente_id` garantizado: los endpoints de cliente lo necesitan.
    pub fn cliente_id(&self) -> Result<i32, AppError> {
        self.0.cliente_id.ok_or_else(|| {
            AppError::Forbidden("Esta operación requiere una cuenta de cliente.".to_string())
        })
    }

    pub fn is_admin(&self) -> bool {
        self.0.is_admin()
    }
}

#[axum::async_trait]
impl FromRequestParts<AppState> for AuthUser {
    type Rejection = AppError;

    async fn from_request_parts(parts: &mut Parts, state: &AppState) -> Result<Self, Self::Rejection> {
        resolve_claims(parts, state)
            .map(AuthUser)
            .ok_or_else(|| AppError::Unauthorized("Se requiere iniciar sesión.".to_string()))
    }
}

/// Usuario administrador obligatorio. 401 sin sesión, 403 si no es `ADMIN`.
#[derive(Debug, Clone)]
pub struct AdminUser(pub Claims);

impl AdminUser {
    pub fn usuario_id(&self) -> i32 {
        self.0.sub
    }
}

#[axum::async_trait]
impl FromRequestParts<AppState> for AdminUser {
    type Rejection = AppError;

    async fn from_request_parts(parts: &mut Parts, state: &AppState) -> Result<Self, Self::Rejection> {
        let claims = resolve_claims(parts, state)
            .ok_or_else(|| AppError::Unauthorized("Se requiere iniciar sesión.".to_string()))?;

        if claims.is_admin() {
            Ok(AdminUser(claims))
        } else {
            Err(AppError::Forbidden(
                "Se requieren permisos de administrador.".to_string(),
            ))
        }
    }
}

/// Sesión opcional: nunca falla; `None` si no hay token válido.
#[derive(Debug, Clone)]
pub struct OptionalAuthUser(pub Option<Claims>);

impl OptionalAuthUser {
    pub fn claims(&self) -> Option<&Claims> {
        self.0.as_ref()
    }

    pub fn usuario_id(&self) -> Option<i32> {
        self.0.as_ref().map(|c| c.sub)
    }

    pub fn is_admin(&self) -> bool {
        self.0.as_ref().map(Claims::is_admin).unwrap_or(false)
    }
}

#[axum::async_trait]
impl FromRequestParts<AppState> for OptionalAuthUser {
    type Rejection = AppError;

    async fn from_request_parts(parts: &mut Parts, state: &AppState) -> Result<Self, Self::Rejection> {
        Ok(OptionalAuthUser(resolve_claims(parts, state)))
    }
}

/// `AuthUser` como `Option`: usada por rutas que se comportan distinto para
/// visitantes y para sesiones válidas sin llegar a rechazar la petición.
pub type MaybeAuthUser = OptionalAuthUser;

#[cfg(test)]
mod tests {
    use super::*;
    use axum::http::{HeaderMap, HeaderValue};

    const SECRET: &str = "secreto-de-prueba-vortex";

    #[test]
    fn hash_and_verify_roundtrip_is_real_argon2id() {
        let stored = hash_password("ClaveSegura!2026").expect("hash");
        assert!(stored.starts_with("$argon2id$v=19$"), "hash obtenido: {stored}");
        assert!(verify_password("ClaveSegura!2026", &stored));
        assert!(!verify_password("ClaveSegura!2025", &stored));
        assert!(!verify_password("", &stored));
    }

    #[test]
    fn hashes_are_salted_and_unique() {
        let a = hash_password("misma-clave").unwrap();
        let b = hash_password("misma-clave").unwrap();
        assert_ne!(a, b, "dos hashes de la misma clave deben diferir por la sal");
        assert!(verify_password("misma-clave", &a));
        assert!(verify_password("misma-clave", &b));
    }

    #[test]
    fn seed_hash_format_detection() {
        // Hash semilla real de 02_datos.sql (admin@vortex.cr).
        let seed = "$argon2id$v=19$m=65536,t=3,p=1$25f43b1486ad95a1$dc90cf07de907ccc64636ceddb38e552";
        assert!(is_seed_hash_format(seed));
        // Variantes que NO deben considerarse semilla.
        assert!(!is_seed_hash_format("$argon2id$v=19$m=65536,t=2,p=1$25f43b1486ad95a1$dc90cf07de907ccc64636ceddb38e552"));
        assert!(!is_seed_hash_format("$argon2id$v=19$m=65536,t=3,p=1$25f43b1486ad95a$dc90cf07de907ccc64636ceddb38e552"));
        assert!(!is_seed_hash_format("$2b$12$abc"));
        assert!(!is_seed_hash_format(""));
    }

    #[test]
    fn seed_demo_password_is_accepted_only_for_seed_hashes() {
        let seed = "$argon2id$v=19$m=65536,t=3,p=1$25f43b1486ad95a1$dc90cf07de907ccc64636ceddb38e552";
        assert!(verify_password(DEMO_PASSWORD, seed));
        assert!(!verify_password("otra-clave", seed));

        // Un hash real no debe aceptar la contraseña demo salvo coincidencia real.
        let real = hash_password("otra-clave-real").unwrap();
        assert!(!verify_password(DEMO_PASSWORD, &real));
        assert!(verify_password("otra-clave-real", &real));
    }

    /// El hash semilla debe resolverse por la vía rápida: si se colara a
    /// `PasswordHash::new` + `Argon2::default().verify_password`, cada intento
    /// de login demo gastaría ~3 s de CPU (m=64 MiB, t=3) para terminar
    /// fallando igual. Se comprueba el resultado Y que el coste sea ínfimo
    /// (margen muy holgado para no ser intermitente en CI).
    #[test]
    fn seed_hash_verification_skips_argon2() {
        let seed = "$argon2id$v=19$m=65536,t=3,p=1$25f43b1486ad95a1$dc90cf07de907ccc64636ceddb38e552";

        let start = std::time::Instant::now();
        assert!(verify_password(DEMO_PASSWORD, seed));
        assert!(!verify_password("clave-incorrecta", seed));
        let elapsed = start.elapsed();

        assert!(
            elapsed < std::time::Duration::from_millis(500),
            "la ruta semilla no debe ejecutar Argon2 (tardó {elapsed:?})"
        );
    }

    #[test]
    fn jwt_roundtrip_and_role_helpers() {
        let claims = claims_for(2, Some(1), "valeria.rodriguez@ejemplo.cr", "CLIENTE");
        assert!(!claims.is_admin());

        let token = create_token(&claims, SECRET).unwrap();
        let decoded = decode_token(&token, SECRET).unwrap();
        assert_eq!(decoded.sub, 2);
        assert_eq!(decoded.cliente_id, Some(1));
        assert_eq!(decoded.correo, "valeria.rodriguez@ejemplo.cr");
        assert_eq!(decoded.rol, "CLIENTE");
        assert!(!decoded.is_admin());

        let admin = claims_for(1, None, "admin@vortex.cr", "ADMIN");
        assert!(admin.is_admin());
        assert_eq!(admin.exp, claims.exp);
        assert!(decode_token(&create_token(&admin, SECRET).unwrap(), SECRET).is_ok());
    }

    #[test]
    fn jwt_rejects_tampered_and_wrong_secret() {
        let claims = claims_for(1, None, "admin@vortex.cr", "ADMIN");
        let token = create_token(&claims, SECRET).unwrap();
        assert!(decode_token(&token, "otro-secreto").is_err());

        let mut tampered = token.clone();
        tampered.push('x');
        assert!(decode_token(&tampered, SECRET).is_err());
        assert!(decode_token("no-es-un-jwt", SECRET).is_err());
    }

    #[test]
    fn expired_token_is_rejected() {
        let mut claims = claims_for(5, Some(5), "cliente@ejemplo.cr", "CLIENTE");
        claims.exp = (chrono::Utc::now().timestamp() - 3_600).max(0) as usize;
        let token = create_token(&claims, SECRET).unwrap();
        assert!(decode_token(&token, SECRET).is_err());
    }

    #[test]
    fn cookies_have_expected_flags() {
        let cookie = build_auth_cookie("abc.def.ghi");
        assert!(cookie.starts_with("vortex_token=abc.def.ghi"));
        assert!(cookie.contains("HttpOnly"));
        assert!(cookie.contains("SameSite=Lax"));
        assert!(cookie.contains("Path=/"));
        assert!(cookie.contains("Max-Age=86400"));

        let cleared = build_clear_cookie();
        assert!(cleared.starts_with("vortex_token=;"));
        assert!(cleared.contains("Max-Age=0"));
    }

    #[test]
    fn token_extraction_prefers_cookie_then_bearer() {
        let mut headers = HeaderMap::new();
        assert!(extract_token(&headers).is_none());

        headers.insert(
            axum::http::header::AUTHORIZATION,
            HeaderValue::from_static("Bearer token-123"),
        );
        assert_eq!(extract_token(&headers).as_deref(), Some("token-123"));

        headers.insert(
            axum::http::header::COOKIE,
            HeaderValue::from_static("otra=1; vortex_token=cookie-456; x=2"),
        );
        assert_eq!(extract_token(&headers).as_deref(), Some("cookie-456"));

        // Esquema distinto de Bearer -> no se toma.
        let mut only_basic = HeaderMap::new();
        only_basic.insert(
            axum::http::header::AUTHORIZATION,
            HeaderValue::from_static("Basic dXNlcjpwYXNz"),
        );
        assert!(extract_token(&only_basic).is_none());
    }

    #[test]
    fn cookie_value_handles_quotes_and_spacing() {
        let mut headers = HeaderMap::new();
        headers.insert(
            axum::http::header::COOKIE,
            HeaderValue::from_static("a=1;  vortex_token = \"q-1\" ;b=2"),
        );
        assert_eq!(cookie_value(&headers, "vortex_token").as_deref(), Some("q-1"));
        assert!(cookie_value(&headers, "inexistente").is_none());
    }
}
