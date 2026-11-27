//! Sub-routers HTTP de VÓRTEX.
//!
//! Cada módulo expone `pub fn router() -> Router<AppState>` y define localmente
//! sus structs de request/query (regla de acoplamiento del contrato §1.3): solo
//! importan de `crate::{AppState, auth::*, db::*, error::AppError}`.
//!
//! * `auth`    → `/api/auth/*` y `/api/account/*`
//! * `shop`    → `/api/catalog`, `/api/products`, `/api/cart`, `/api/checkout`, …
//! * `admin`   → `/api/admin/*`
//! * `reports` → `/api/reports/r1..r10` + CSV

pub mod admin;
pub mod auth;
pub mod reports;
pub mod shop;
