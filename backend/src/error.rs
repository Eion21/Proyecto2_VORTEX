//! Manejo unificado de errores de la API.
//!
//! `AppError` se convierte en una respuesta JSON `{ "error": "..." }` con el
//! código HTTP indicado en `docs/BACKEND_CONTRACT.md` §1.3:
//!
//! | Variante | HTTP |
//! |---|---|
//! | `BadRequest` | 400 |
//! | `Unauthorized` | 401 |
//! | `Forbidden` | 403 |
//! | `NotFound` | 404 |
//! | `Conflict` | 409 |
//! | `Internal` | 500 |

// Los atajos `not_found` / `bad_request` son utilidades del contrato y puede que
// ningún endpoint los use todavía; se silencia `dead_code` para ellos.
#![allow(dead_code)]

use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::Json;
use serde_json::json;

/// Error de aplicación; convertible a respuesta HTTP.
#[derive(Debug, Clone)]
pub enum AppError {
    BadRequest(String),
    Unauthorized(String),
    Forbidden(String),
    NotFound(String),
    Conflict(String),
    Internal(String),
}

impl AppError {
    /// Código HTTP asociado a la variante.
    pub fn status(&self) -> StatusCode {
        match self {
            AppError::BadRequest(_) => StatusCode::BAD_REQUEST,
            AppError::Unauthorized(_) => StatusCode::UNAUTHORIZED,
            AppError::Forbidden(_) => StatusCode::FORBIDDEN,
            AppError::NotFound(_) => StatusCode::NOT_FOUND,
            AppError::Conflict(_) => StatusCode::CONFLICT,
            AppError::Internal(_) => StatusCode::INTERNAL_SERVER_ERROR,
        }
    }

    /// Mensaje público (el que viaja en `{ "error": ... }`).
    pub fn message(&self) -> &str {
        match self {
            AppError::BadRequest(m)
            | AppError::Unauthorized(m)
            | AppError::Forbidden(m)
            | AppError::NotFound(m)
            | AppError::Conflict(m)
            | AppError::Internal(m) => m,
        }
    }
}

impl std::fmt::Display for AppError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{} (HTTP {})", self.message(), self.status().as_u16())
    }
}

impl std::error::Error for AppError {}

impl IntoResponse for AppError {
    fn into_response(self) -> Response {
        let status = self.status();
        let message = self.message().to_string();

        // Los errores 5xx se registran; los 4xx son parte del flujo normal.
        if status.is_server_error() {
            tracing::error!(status = status.as_u16(), error = %message, "error interno atendiendo la petición");
        } else {
            tracing::debug!(status = status.as_u16(), error = %message, "petición rechazada");
        }

        (status, Json(json!({ "error": message }))).into_response()
    }
}

impl From<tiberius::error::Error> for AppError {
    fn from(err: tiberius::error::Error) -> Self {
        match &err {
            tiberius::error::Error::Server(token_err) => {
                let code = token_err.code();
                let message = token_err.message().to_string();
                match code {
                    // Unicidad / duplicados lanzados por SPs o constraints.
                    2601 | 2627 | 50020 | 50041 => AppError::Conflict(message),
                    // Errores de validación de negocio (THROW >= 50000) y FK (547).
                    c if c >= 50000 || c == 547 => AppError::BadRequest(message),
                    // Permisos de base de datos.
                    229 | 230 => AppError::Forbidden(format!("Permiso denegado en BD: {message}")),
                    _ => AppError::Internal(message),
                }
            }
            _ => AppError::Internal(err.to_string()),
        }
    }
}

impl From<bb8::RunError<tiberius::error::Error>> for AppError {
    fn from(err: bb8::RunError<tiberius::error::Error>) -> Self {
        match err {
            bb8::RunError::User(inner) => AppError::from(inner),
            bb8::RunError::TimedOut => {
                AppError::Internal("Tiempo de espera agotado obteniendo una conexión a BD.".to_string())
            }
        }
    }
}

impl From<bb8::RunError<bb8_tiberius::Error>> for AppError {
    fn from(err: bb8::RunError<bb8_tiberius::Error>) -> Self {
        match err {
            bb8::RunError::User(inner) => match inner {
                bb8_tiberius::Error::Tiberius(e) => AppError::from(e),
                bb8_tiberius::Error::Io(e) => {
                    AppError::Internal(format!("Error de E/S con SQL Server: {e}"))
                }
            },
            bb8::RunError::TimedOut => {
                AppError::Internal("Tiempo de espera agotado obteniendo una conexión a BD.".to_string())
            }
        }
    }
}

impl From<bb8::RunError<bb8_tiberius::Error>> for Box<AppError> {
    fn from(err: bb8::RunError<bb8_tiberius::Error>) -> Self {
        Box::new(AppError::from(err))
    }
}

impl From<bb8_tiberius::Error> for AppError {
    fn from(err: bb8_tiberius::Error) -> Self {
        match err {
            bb8_tiberius::Error::Tiberius(e) => AppError::from(e),
            bb8_tiberius::Error::Io(e) => AppError::Internal(format!("Error de E/S con SQL Server: {e}")),
        }
    }
}

impl From<serde_json::Error> for AppError {
    fn from(err: serde_json::Error) -> Self {
        AppError::Internal(format!("Error serializando JSON: {err}"))
    }
}

impl From<std::io::Error> for AppError {
    fn from(err: std::io::Error) -> Self {
        AppError::Internal(format!("Error de E/S: {err}"))
    }
}

impl From<argon2::password_hash::Error> for AppError {
    fn from(err: argon2::password_hash::Error) -> Self {
        AppError::Internal(format!("Error procesando el hash de contraseña: {err}"))
    }
}

impl From<jsonwebtoken::errors::Error> for AppError {
    fn from(err: jsonwebtoken::errors::Error) -> Self {
        AppError::Unauthorized(format!("Token inválido: {err}"))
    }
}

impl From<csv::Error> for AppError {
    fn from(err: csv::Error) -> Self {
        AppError::Internal(format!("Error generando CSV: {err}"))
    }
}

/// Atajo: error `NotFound` a partir de un mensaje.
pub fn not_found(msg: impl Into<String>) -> AppError {
    AppError::NotFound(msg.into())
}

/// Atajo: error `BadRequest` a partir de un mensaje.
pub fn bad_request(msg: impl Into<String>) -> AppError {
    AppError::BadRequest(msg.into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn statuses_match_contract() {
        assert_eq!(AppError::BadRequest(String::new()).status(), StatusCode::BAD_REQUEST);
        assert_eq!(AppError::Unauthorized(String::new()).status(), StatusCode::UNAUTHORIZED);
        assert_eq!(AppError::Forbidden(String::new()).status(), StatusCode::FORBIDDEN);
        assert_eq!(AppError::NotFound(String::new()).status(), StatusCode::NOT_FOUND);
        assert_eq!(AppError::Conflict(String::new()).status(), StatusCode::CONFLICT);
        assert_eq!(
            AppError::Internal(String::new()).status(),
            StatusCode::INTERNAL_SERVER_ERROR
        );
    }

    #[test]
    fn display_contains_message_and_status() {
        let err = AppError::Conflict("El correo ya está registrado".into());
        let text = err.to_string();
        assert!(text.contains("El correo ya está registrado"));
        assert!(text.contains("409"));
    }

    #[test]
    fn json_error_shape_is_error_key() {
        let err = AppError::NotFound("Producto inexistente".into());
        let body = json!({ "error": err.message() });
        assert_eq!(body["error"], "Producto inexistente");
    }
}
