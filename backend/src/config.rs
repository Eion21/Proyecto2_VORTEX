//! Configuración de la aplicación leída desde variables de entorno.
//!
//! Claves soportadas (ver `backend/.env` / `docs/BACKEND_CONTRACT.md` §1.2):
//!
//! ```text
//! DB_HOST DB_PORT DB_NAME DB_USER DB_PASSWORD DB_TRUST_CERT
//! APP_HOST APP_PORT JWT_SECRET
//! ```
//!
//! Regla de seguridad: `db_password` y `jwt_secret` NUNCA se escriben en logs.
//! Por eso `Config` implementa `Debug` a mano (redacta ambos campos) y ningún
//! mensaje de error de este módulo incluye sus valores.

use std::fmt;

use crate::error::AppError;

/// Configuración completa del backend.
#[derive(Clone)]
pub struct Config {
    pub db_host: String,
    pub db_port: u16,
    pub db_name: String,
    pub db_user: String,
    pub db_password: String,
    pub db_trust_cert: bool,
    pub app_host: String,
    pub app_port: u16,
    pub jwt_secret: String,
}

impl fmt::Debug for Config {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Config")
            .field("db_host", &self.db_host)
            .field("db_port", &self.db_port)
            .field("db_name", &self.db_name)
            .field("db_user", &self.db_user)
            // Valores sensibles redactados de forma explícita.
            .field("db_password", &"<redacted>")
            .field("db_trust_cert", &self.db_trust_cert)
            .field("app_host", &self.app_host)
            .field("app_port", &self.app_port)
            .field("jwt_secret", &"<redacted>")
            .finish()
    }
}

impl Config {
    /// Carga `.env` (si existe) y construye la configuración desde el entorno.
    pub fn from_env() -> Result<Self, AppError> {
        // `.ok()`: si no hay archivo `.env` se usan las variables del proceso.
        dotenvy::dotenv().ok();

        let db_host = req_var("DB_HOST")?;
        let db_port = parse_port("DB_PORT", &req_var("DB_PORT")?, 1433)?;
        let db_name = req_var("DB_NAME")?;
        let db_user = req_var("DB_USER")?;
        let db_password = req_var("DB_PASSWORD")?;

        // `DB_TRUST_CERT`: true/1/yes (por defecto true en desarrollo local).
        let db_trust_cert = match opt_var("DB_TRUST_CERT") {
            Some(raw) => parse_bool(&raw),
            None => true,
        };

        let app_host = opt_var("APP_HOST").unwrap_or_else(|| "127.0.0.1".to_string());
        let app_port = match opt_var("APP_PORT") {
            Some(raw) => parse_port("APP_PORT", &raw, 3000)?,
            None => 3000,
        };

        let jwt_secret = req_var("JWT_SECRET")?;
        if jwt_secret.trim().is_empty() {
            return Err(AppError::Internal(
                "JWT_SECRET no puede estar vacío.".to_string(),
            ));
        }

        Ok(Self {
            db_host,
            db_port,
            db_name,
            db_user,
            db_password,
            db_trust_cert,
            app_host,
            app_port,
            jwt_secret,
        })
    }

    /// Alias de [`Config::from_env`] usado por `main`.
    pub fn load() -> Result<Self, AppError> {
        Self::from_env()
    }

    /// Dirección `host:puerto` de la API.
    pub fn app_addr(&self) -> String {
        format!("{}:{}", self.app_host, self.app_port)
    }

    /// Dirección `host,puerto` del servidor SQL Server (formato Tiberius).
    pub fn db_addr(&self) -> String {
        format!("{},{}", self.db_host, self.db_port)
    }

    /// Resumen seguro para logs (sin credenciales).
    pub fn summary(&self) -> String {
        format!(
            "API {} | SQL Server {}:{}/{} usuario={} trust_cert={}",
            self.app_addr(),
            self.db_host,
            self.db_port,
            self.db_name,
            self.db_user,
            self.db_trust_cert
        )
    }
}

fn opt_var(key: &str) -> Option<String> {
    match std::env::var(key) {
        Ok(v) if !v.trim().is_empty() => Some(v.trim().to_string()),
        Ok(_) => None,
        Err(_) => None,
    }
}

fn req_var(key: &str) -> Result<String, AppError> {
    match std::env::var(key) {
        Ok(v) if !v.trim().is_empty() => Ok(v.trim().to_string()),
        Ok(_) => Err(AppError::Internal(format!(
            "La variable de entorno {key} está vacía; revisá backend/.env"
        ))),
        Err(_) => Err(AppError::Internal(format!(
            "Falta la variable de entorno {key}; revisá backend/.env"
        ))),
    }
}

fn parse_bool(raw: &str) -> bool {
    matches!(
        raw.trim().to_ascii_lowercase().as_str(),
        "true" | "1" | "yes" | "y" | "on"
    )
}

fn parse_port(key: &str, raw: &str, default: u16) -> Result<u16, AppError> {
    let raw = raw.trim();
    if raw.is_empty() {
        return Ok(default);
    }
    raw.parse::<u16>().map_err(|_| {
        AppError::Internal(format!(
            "La variable de entorno {key} debe ser un puerto válido (0-65535), se recibió '{raw}'"
        ))
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_bool_accepts_common_truthy_values() {
        for raw in ["true", "TRUE", "1", "yes", "on", " si "] {
            if raw == " si " {
                assert!(!parse_bool(raw), "un valor no reconocido debe ser false");
            } else {
                assert!(parse_bool(raw), "{raw} debería interpretarse como true");
            }
        }
        for raw in ["false", "0", "no", "off", ""] {
            assert!(!parse_bool(raw), "{raw} debería interpretarse como false");
        }
    }

    #[test]
    fn parse_port_uses_default_when_blank_and_validates() {
        assert_eq!(parse_port("APP_PORT", "", 3000).unwrap(), 3000);
        assert_eq!(parse_port("APP_PORT", "8080", 3000).unwrap(), 8080);
        assert!(parse_port("APP_PORT", "no-es-puerto", 3000).is_err());
        assert!(parse_port("APP_PORT", "99999", 3000).is_err());
    }

    #[test]
    fn debug_redacts_secrets() {
        let cfg = Config {
            db_host: "127.0.0.1".into(),
            db_port: 1433,
            db_name: "VortexDB".into(),
            db_user: "vortex_app_login".into(),
            db_password: "SuperSecreta!2026".into(),
            db_trust_cert: true,
            app_host: "127.0.0.1".into(),
            app_port: 3000,
            jwt_secret: "secreto-jwt".into(),
        };
        let dump = format!("{cfg:?}");
        assert!(!dump.contains("SuperSecreta!2026"), "la contraseña no debe aparecer en Debug");
        assert!(!dump.contains("secreto-jwt"), "el JWT secret no debe aparecer en Debug");
        assert!(dump.contains("<redacted>"));
        assert!(dump.contains("VortexDB"));
    }

    #[test]
    fn addresses_are_composed_correctly() {
        let cfg = Config {
            db_host: "sqlhost".into(),
            db_port: 1433,
            db_name: "VortexDB".into(),
            db_user: "u".into(),
            db_password: "p".into(),
            db_trust_cert: false,
            app_host: "0.0.0.0".into(),
            app_port: 3000,
            jwt_secret: "s".into(),
        };
        assert_eq!(cfg.app_addr(), "0.0.0.0:3000");
        assert_eq!(cfg.db_addr(), "sqlhost,1433");
        assert!(cfg.summary().contains("VortexDB"));
        assert!(!cfg.summary().contains('p'));
    }
}
