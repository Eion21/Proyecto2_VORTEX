//! VÓRTEX · API REST (Axum 0.7 + Tiberius 0.12 + SQL Server 2022).
//!
//! Responsabilidades de este binario:
//! * Cargar `Config` desde `backend/.env` (nunca loguea secretos).
//! * Crear el pool `bb8` de conexiones Tiberius.
//! * Montar `/api/health` (ping real de mínimo privilegio) + los 4 sub-routers.
//! * CORS con credenciales (la cookie `vortex_token` viaja con `credentials:
//!   include` desde el frontend), `TraceLayer` para logging HTTP y fallback
//!   `ServeDir` que sirve el frontend estático desde `../frontend`.

mod auth;
mod config;
mod db;
mod error;
mod models;
mod routes;

// Re-export exigido por el contrato: los módulos de `routes/` importan
// `crate::AppState`.
pub use models::AppState;

use std::net::SocketAddr;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use axum::extract::{Request, State};
use axum::http::{header, HeaderValue, Method, StatusCode};
use axum::middleware::Next;
use axum::response::{IntoResponse, Response};
use axum::routing::get;
use axum::{Json, Router};
use serde_json::json;
use tower_http::cors::{AllowOrigin, CorsLayer};
use tower_http::services::{ServeDir, ServeFile};
use tower_http::trace::TraceLayer;

use crate::config::Config;

#[tokio::main]
async fn main() {
    // Logging estructurado; RUST_LOG decide el nivel (por defecto info).
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("info,tower_http=info")),
        )
        .with_target(false)
        .compact()
        .init();

    if let Err(err) = run().await {
        // El mensaje de `AppError` nunca contiene contraseñas ni el JWT secret.
        tracing::error!("no se pudo iniciar el backend: {err}");
        std::process::exit(1);
    }
}

async fn run() -> Result<(), error::AppError> {
    let config = Arc::new(Config::from_env()?);
    tracing::info!("VÓRTEX backend: {}", config.summary());

    let pool = db::create_pool(&config).await?;
    let state = AppState::new(pool, Arc::clone(&config));

    let frontend_dir = resolve_frontend_dir();
    tracing::info!("sirviendo frontend estático desde {}", frontend_dir.display());

    let app = build_router(state, &frontend_dir);

    let addr: SocketAddr = format!("{}:{}", config.app_host, config.app_port)
        .parse()
        .map_err(|err| {
            error::AppError::Internal(format!(
                "APP_HOST/APP_PORT inválidos ({}:{}): {err}",
                config.app_host, config.app_port
            ))
        })?;

    let listener = tokio::net::TcpListener::bind(addr).await.map_err(|err| {
        error::AppError::Internal(format!("no se pudo escuchar en {addr}: {err}"))
    })?;

    tracing::info!("API lista en http://{addr} (health: /api/health)");

    axum::serve(listener, app)
        .await
        .map_err(|err| error::AppError::Internal(format!("el servidor terminó con error: {err}")))
}

/// Construye el `Router` completo (extraído para poder probarlo/inspeccionarlo).
///
/// IMPORTANTE: los cuatro sub-routers de `routes/` ya declaran sus rutas con el
/// prefijo `/api/...` completo (p. ej. `/api/auth/login`, `/api/admin/summary`),
/// por eso aquí se usa `.merge(...)` y NO `.nest("/api", ...)`: anidar bajo
/// `/api` duplicaría el prefijo (`/api/api/auth/login`) y todo devolvería 404.
fn build_router(state: AppState, frontend_dir: &Path) -> Router {
    let index_file = frontend_dir.join("index.html");
    let static_files = ServeDir::new(frontend_dir).not_found_service(ServeFile::new(index_file));

    Router::new()
        .route("/api/health", get(health))
        // Sub-routers de los otros workers; cada uno ya devuelve `Router<AppState>`
        // con rutas absolutas `/api/...`.
        .merge(routes::auth::router())
        .merge(routes::shop::router())
        .merge(routes::admin::router())
        .merge(routes::reports::router())
        .with_state(state)
        // Fallback: sirve `frontend/`; si la ruta no existe, entrega index.html
        // (SPA con rutas en hash, así que el fallback es solo una red de seguridad).
        .fallback_service(static_files)
        // Etapa 1.3: nunca dejar que el navegador reutilice un `.js`/`.css`
        // cacheado (el frontend se recompila con frecuencia y quedaría
        // desincronizado). Se declara después de `fallback_service` para que el
        // middleware también envuelva la respuesta del `ServeDir`.
        .layer(axum::middleware::from_fn(no_cache_assets))
        .layer(cors_layer())
        .layer(TraceLayer::new_for_http())
}

/// ¿La ruta pedida corresponde a un asset estático que no debe cachearse?
///
/// Solo `.js` y `.css` (comparación **case-sensitive**: `.JS`/`.CSS` no
/// cuentan, igual que en los ficheros que genera el proyecto). El resto queda
/// intacto: `index.html` y `/api/*` siguen cacheables por el navegador.
///
/// Se recorta cualquier query string o fragmento (`?v=arcade2`, `#hash`) antes
/// de mirar la extensión. El middleware pasa `req.uri().path()`, que ya lo
/// excluye, pero esta normalización hace la función correcta por sí sola
/// (defensa en profundidad si otro llamador pasa el URI completo).
fn wants_no_cache(path: &str) -> bool {
    let path = path.split(['?', '#']).next().unwrap_or(path);
    path.ends_with(".js") || path.ends_with(".css")
}

/// Middleware que añade `Cache-Control: no-cache` a las respuestas de `.js`/`.css`.
///
/// Se ejecuta después del `ServeDir` (necesita la respuesta ya generada). No
/// toca `/api/*` ni `index.html` porque `wants_no_cache` filtra por extensión.
async fn no_cache_assets(req: Request, next: Next) -> Response {
    let path = req.uri().path().to_string();
    let mut res = next.run(req).await;
    if wants_no_cache(&path) {
        res.headers_mut()
            .insert(header::CACHE_CONTROL, HeaderValue::from_static("no-cache"));
    }
    res
}

/// CORS con credenciales: el frontend puede abrirse desde `file://`,
/// `http://127.0.0.1:*` o un `python3 -m http.server`, así que se refleja el
/// origen de la petición. Es seguro porque la autenticación viaja en cookie
/// `SameSite=Lax`/header explícito y la API no usa CSRF-prone state sin token.
fn cors_layer() -> CorsLayer {
    CorsLayer::new()
        .allow_origin(AllowOrigin::mirror_request())
        .allow_credentials(true)
        .allow_methods([
            Method::GET,
            Method::POST,
            Method::PUT,
            Method::DELETE,
            Method::PATCH,
            Method::OPTIONS,
        ])
        .allow_headers([
            header::AUTHORIZATION,
            header::CONTENT_TYPE,
            header::ACCEPT,
            header::COOKIE,
            header::ORIGIN,
        ])
        .expose_headers([header::CONTENT_DISPOSITION, header::CONTENT_TYPE])
        .max_age(std::time::Duration::from_secs(600))
}

/// `GET /api/health` → `200 { "status": "ok", "db": "VortexDB" }`.
///
/// Hace un ping REAL (`EXEC dbo.sp_listar_zonas_envio`) para que el frontend
/// detecte el modo API solo cuando la base responde y el usuario de aplicación
/// tiene permisos. Si la BD falla devuelve 503 con el detalle.
async fn health(State(state): State<AppState>) -> Response {
    match db::ping(&state.pool).await {
        Ok(()) => (
            StatusCode::OK,
            Json(json!({
                "status": "ok",
                "db": state.config.db_name,
                "version": env!("CARGO_PKG_VERSION"),
            })),
        )
            .into_response(),
        Err(err) => {
            tracing::warn!("health: la base de datos no respondió: {err}");
            (
                StatusCode::SERVICE_UNAVAILABLE,
                Json(json!({
                    "status": "degraded",
                    "db": state.config.db_name,
                    "error": err.message(),
                })),
            )
                .into_response()
        }
    }
}

/// Localiza el directorio `frontend/` de forma robusta.
///
/// Se prueban, en orden:
/// 1. `$VORTEX_FRONTEND_DIR` (override explícito).
/// 2. `../frontend` relativo al directorio de trabajo (caso `cargo run` desde
///    `backend/`).
/// 3. `frontend` relativo al directorio de trabajo (caso ejecución desde la raíz).
/// 4. `../frontend` y `frontend` relativos al directorio del ejecutable.
/// 5. `<manifest>/../frontend` (ruta de compilación, último recurso).
fn resolve_frontend_dir() -> PathBuf {
    if let Ok(custom) = std::env::var("VORTEX_FRONTEND_DIR") {
        let path = PathBuf::from(custom);
        if path.is_dir() {
            return path;
        }
        tracing::warn!(
            "VORTEX_FRONTEND_DIR='{}' no es un directorio; se usa la detección automática",
            path.display()
        );
    }

    let mut candidates: Vec<PathBuf> = Vec::new();

    if let Ok(cwd) = std::env::current_dir() {
        candidates.push(cwd.join("../frontend"));
        candidates.push(cwd.join("frontend"));
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            candidates.push(dir.join("../frontend"));
            candidates.push(dir.join("frontend"));
        }
    }
    candidates.push(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../frontend"));

    for candidate in &candidates {
        if candidate.is_dir() {
            // Normaliza `..` para logs legibles sin depender de `canonicalize`.
            if let Ok(canonical) = candidate.canonicalize() {
                return canonical;
            }
            return candidate.clone();
        }
    }

    tracing::warn!(
        "no se encontró el directorio frontend/; se sirve '{}' (puede no existir)",
        candidates[0].display()
    );
    candidates
        .into_iter()
        .next()
        .unwrap_or_else(|| PathBuf::from("../frontend"))
}

/// Utilidad para pruebas manuales: cabecera `Set-Cookie` válida.
#[allow(dead_code)]
fn cookie_header(value: &str) -> HeaderValue {
    HeaderValue::from_str(value).unwrap_or(HeaderValue::from_static("vortex_token="))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Regresión real detectada al probar el servidor: los sub-routers ya
    /// declaran `/api/...`, así que anidarlos con `.nest("/api", ...)` producía
    /// `/api/api/...` y todo devolvía 404. Esta prueba fija el contrato.
    #[test]
    fn api_routes_are_not_double_prefixed() {
        let source = include_str!("main.rs");
        // `/api/health` se declara con su prefijo completo.
        assert!(source.contains("\"/api/health\""));
        // Y la API se mergea, nunca se anida bajo "/api". Se inspeccionan solo
        // líneas de código (los comentarios/documentación mencionan el patrón
        // incorrecto a propósito para explicar por qué NO se usa).
        let code_uses_nest = source.lines().any(|line| {
            let code = line.trim_start();
            !code.starts_with("//") && code.contains(".nest(\"/api\"")
        });
        assert!(
            !code_uses_nest,
            "no se debe anidar bajo /api: los routers ya incluyen el prefijo"
        );
        assert!(source.contains(".merge(routes::auth::router())"));
        assert!(source.contains(".merge(routes::shop::router())"));
        assert!(source.contains(".merge(routes::admin::router())"));
        assert!(source.contains(".merge(routes::reports::router())"));
    }

    /// El prefijo real de cada sub-router debe ser `/api/...` (si un worker
    /// cambiara a rutas relativas, este test avisa antes de romper el frontend).
    #[test]
    fn sub_routers_declare_absolute_api_paths() {
        for (name, source) in [
            ("auth", include_str!("routes/auth.rs")),
            ("shop", include_str!("routes/shop.rs")),
            ("admin", include_str!("routes/admin.rs")),
            ("reports", include_str!("routes/reports.rs")),
        ] {
            assert!(
                source.contains("\"/api/"),
                "el router `{name}` debe declarar rutas con prefijo /api/"
            );
        }
    }

    #[test]
    fn frontend_resolution_finds_a_directory() {
        let dir = resolve_frontend_dir();
        // En el layout del proyecto `frontend/` existe junto a `backend/`.
        assert!(
            dir.ends_with("frontend"),
            "se esperaba un directorio frontend, se obtuvo {}",
            dir.display()
        );
    }

    #[test]
    fn cookie_header_helper_never_panics() {
        assert_eq!(
            cookie_header("vortex_token=abc").to_str().unwrap(),
            "vortex_token=abc"
        );
        // Un valor inválido NO debe provocar pánico: cae al valor por defecto.
        assert_eq!(
            cookie_header("valor con\nsalto").to_str().unwrap(),
            "vortex_token="
        );
    }

    /// Etapa 1.3: solo `.js`/`.css` deben recibir `Cache-Control: no-cache`.
    /// `index.html` y la API quedan cacheables de forma normal.
    #[test]
    fn wants_no_cache_only_for_js_and_css() {
        // Assets que SÍ deben revalidarse siempre.
        assert!(wants_no_cache("/js/app.js"), "/js/app.js debe ser no-cache");
        assert!(
            wants_no_cache("/css/app.css"),
            "/css/app.css debe ser no-cache"
        );
        // La ruta anidada también funciona (solo importa la extensión).
        assert!(wants_no_cache("/js/vendor/arcade2.js"));

        // El query string NO debe romper la detección: `uri().path()` ya lo
        // excluye y, además, `wants_no_cache` lo recorta por defensa.
        assert!(
            wants_no_cache("/js/app.js?v=arcade2"),
            "el query string no debe impedir detectar el asset"
        );
        assert!(wants_no_cache("/css/app.css?v=arcade2"));

        // Documentos y API: caché normal, sin cabecera especial.
        for path in [
            "/",
            "/index.html",
            "/api/catalog",
            "/api/account/orders/1/print",
            "/api/health",
        ] {
            assert!(
                !wants_no_cache(path),
                "`{path}` no debe recibir no-cache (caché normal)"
            );
        }

        // Comparación case-sensitive documentada: el proyecto no genera `.JS`.
        assert!(!wants_no_cache("/js/app.JS"));
    }

    /// Comprueba que `build_router` cablea el middleware y que el valor
    /// insertado es exactamente `no-cache`.
    #[test]
    fn build_router_wires_no_cache_middleware() {
        let source = include_str!("main.rs");

        // El middleware está cableado en el router, solo en líneas de código.
        let wired = source.lines().any(|line| {
            let code = line.trim_start();
            !code.starts_with("//")
                && code.contains(".layer(axum::middleware::from_fn(no_cache_assets))")
        });
        assert!(
            wired,
            "build_router debe cablear `.layer(axum::middleware::from_fn(no_cache_assets))`"
        );

        // Y la cabecera insertada es literalmente `no-cache`.
        assert!(
            source.contains("HeaderValue::from_static(\"no-cache\")"),
            "el middleware debe insertar exactamente `no-cache`"
        );
    }

    /// El middleware debe registrarse **después** de `fallback_service`: el
    /// `ServeDir` genera la respuesta y solo entonces se puede añadir la
    /// cabecera. Si alguien lo moviera antes, los `.js`/`.css` dejarían de
    /// recibirla silenciosamente.
    #[test]
    fn no_cache_middleware_is_registered_after_fallback() {
        let source = include_str!("main.rs");
        let fallback = source
            .find(".fallback_service(static_files)")
            .expect("build_router debe declarar `.fallback_service(static_files)`");
        let middleware = source
            .find(".layer(axum::middleware::from_fn(no_cache_assets))")
            .expect("build_router debe cablear el middleware de no-cache");
        assert!(
            middleware > fallback,
            "el middleware de no-cache debe registrarse después de fallback_service"
        );
    }
}
