//! Estado compartido de la aplicación (`AppState`).
//!
//! El contrato (`docs/BACKEND_CONTRACT.md` §1.3) exige:
//!
//! ```rust,ignore
//! #[derive(Clone)]
//! pub struct AppState {
//!     pub pool: bb8::Pool<bb8_tiberius::ConnectionManager>,
//!     pub config: std::sync::Arc<crate::config::Config>,
//! }
//! ```
//!
//! `AppState` se re-exporta como `crate::AppState` desde `main.rs` para que los
//! módulos de `routes/` puedan importar `crate::AppState` directamente.

use std::sync::Arc;

use crate::config::Config;
use crate::db::DbPool;

/// Estado compartido por todos los handlers (clonado barato: pool + `Arc`).
#[derive(Clone)]
pub struct AppState {
    pub pool: DbPool,
    pub config: Arc<Config>,
}

impl AppState {
    /// Construye el estado a partir del pool ya inicializado y la configuración.
    pub fn new(pool: DbPool, config: Arc<Config>) -> Self {
        Self { pool, config }
    }
}

impl std::fmt::Debug for AppState {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("AppState")
            // `Config` ya redacta sus secretos en su propio `Debug`.
            .field("config", &self.config)
            .finish_non_exhaustive()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn app_state_is_clone_and_send_sync() {
        fn assert_send_sync<T: Send + Sync + 'static>() {}
        assert_send_sync::<AppState>();
        assert_send_sync::<DbPool>();
    }

    #[test]
    fn config_is_shared_not_copied() {
        let cfg = Arc::new(Config {
            db_host: "127.0.0.1".into(),
            db_port: 1433,
            db_name: "VortexDB".into(),
            db_user: "vortex_app_login".into(),
            db_password: "x".into(),
            db_trust_cert: true,
            app_host: "127.0.0.1".into(),
            app_port: 3000,
            jwt_secret: "y".into(),
        });
        let same = Arc::clone(&cfg);
        assert_eq!(Arc::strong_count(&cfg), 2);
        assert_eq!(same.db_name, "VortexDB");
        assert_eq!(same.app_addr(), "127.0.0.1:3000");
    }
}
