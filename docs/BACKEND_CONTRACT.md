# VÓRTEX — Contrato Backend Rust + Frontend Fase 2 (ES LEY)

Raíz del proyecto: `/run/media/jervis/DATOS/Documentos/Bases/Proyecto2_VORTEX/`.
Contrato SQL: `docs/SQL_CONTRACT.md` (45 SPs totales = 35 en `sql/03_procedimientos.sql` + 10 en `sql/06_reportes.sql`, y 4 vistas en `sql/04_vistas.sql`).

## ADENDA — ESTADO FINAL CONFIRMADO (Fase 3 · tema Arcade / Item Shop)

> **Estado real verificado contra el código (commit `3193dbf`):**
> - **45 SPs confirmados** (35 en `03_procedimientos.sql`, incluidos los 6 de soporte del Bloque 7B + los 10 reportes `sp_reporte_r1..r10` en `06_reportes.sql`) + 4 vistas + 2 triggers multi-fila con `SESSION_CONTEXT` + 28 tablas 3FN / 40 FK `ON DELETE NO ACTION` / 6 índices no agrupados.
> - **42/42 pruebas `cargo test`** (suite unitaria `#[cfg(test)]` de `backend/src/`, Argon2id/JWT/cookies/no-cache incluidos).
> - **`GET /api/catalog`** acepta `tipo_producto_id` (filtro separado Tipo, alimenta `#f-type`) además de `categoria_id` (Categoría, `#f-category`); facetas desde `sp_facetas_catalogo`.
> - **`POST /api/checkout`** recibe `direccion_id` (entero) y `tipo_entrega` (`'Digital'` | `'FisicoSimulado'`); si la entrega es física y falta `direccion_id`, el handler toma la dirección principal activa del cliente vía `sp_listar_direcciones` y, sin ninguna, deja pasar el error 400 real de `sp_confirmar_pedido`.
> - **`Cache-Control: no-cache`** en las respuestas de `.js`/`.css` estáticos (middleware `no_cache_assets` en `main.rs`; el `?v=arcade2` del query string no afecta la resolución de ruta).

---

## 0. Propiedad de archivos (disjunta — no toques archivos ajenos)

| Worker | Archivos |
|---|---|
| `sql-support` (DeepSeek) | `sql/03_procedimientos.sql` (solo anexar bloque de 6 SPs + GRANTs al final, sin alterar los 29 existentes → **35 en total**; junto a los 10 de `06_reportes.sql` suman los **45 SPs** confirmados), `.gitignore`, `backend/.env.example` |
| `rust-core` (DeepSeek) | `backend/Cargo.toml`, `backend/src/config.rs`, `backend/src/error.rs`, `backend/src/db.rs`, `backend/src/auth.rs`, `backend/src/models.rs`, `backend/src/routes/mod.rs`, `backend/src/main.rs` |
| `rust-routes-shop` (GLM) | `backend/src/routes/auth.rs`, `backend/src/routes/shop.rs` |
| `rust-routes-admin` (DeepSeek) | `backend/src/routes/admin.rs`, `backend/src/routes/reports.rs` |
| `fe-adapter-views` (DeepSeek) | `frontend/js/data_adapter.js`, `frontend/js/account_views.js`, `frontend/js/admin_views.js` |
| `fe-shell-routing` (GLM) | `frontend/index.html`, `frontend/css/app.css`, `frontend/js/app.js` |

---

## 1. Arquitectura Rust (`backend/`)

### 1.1 `Cargo.toml`
- Edition `2021`, binario `vortex-backend`.
- Dependencias exactas compatibles entre sí:
  - `axum = "0.7"`
  - `tokio = { version = "1", features = ["full"] }`
  - `tokio-util = { version = "0.7", features = ["compat"] }`
  - `tower-http = { version = "0.5", features = ["fs", "cors", "trace"] }`
  - `tiberius = { version = "0.12", default-features = false, features = ["rustls", "tds73", "rust_decimal", "chrono", "tokio"] }` *(o `native-tls` si `rustls` da problema; preferir `rustls` para no depender de OpenSSL headers)*
  - `bb8 = "0.8"`
  - `bb8-tiberius = "0.15"`
  - `serde = { version = "1", features = ["derive"] }`
  - `serde_json = "1"`
  - `rust_decimal = { version = "1", features = ["serde-with-float"] }`
  - `chrono = { version = "0.4", features = ["serde"] }`
  - `argon2 = "0.5"`
  - `rand = "0.8"`
  - `jsonwebtoken = "9"`
  - `csv = "1"`
  - `dotenvy = "0.15"`
  - `tracing = "0.1"`, `tracing-subscriber = { version = "0.3", features = ["env-filter"] }`
  - `futures-util = "0.3"` *(si se requiere para streams)*

### 1.2 Variables de entorno (`backend/.env` y `backend/.env.example`)
Exactamente estas claves:
`DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASSWORD`, `DB_TRUST_CERT` (`true`/`false`), `APP_HOST` (default `127.0.0.1`), `APP_PORT` (default `3000`), `JWT_SECRET`.

### 1.3 `AppState` (`config.rs`, `db.rs`, `error.rs`, `auth.rs`)
```rust
#[derive(Clone)]
pub struct AppState {
    pub pool: bb8::Pool<bb8_tiberius::ConnectionManager>,
    pub config: std::sync::Arc<crate::config::Config>,
}
```
- **`db.rs`** helpers públicos:
  - `pub async fn create_pool(cfg: &Config) -> Result<DbPool, AppError>`
  - `pub fn dec_to_f64(d: Option<rust_decimal::Decimal>) -> f64`
  - `pub fn row_str(row: &tiberius::Row, col: &str) -> String`
  - `pub fn row_opt_str(row: &tiberius::Row, col: &str) -> Option<String>`
  - `pub fn row_i32(row: &tiberius::Row, col: &str) -> i32`
  - `pub fn row_opt_i32(row: &tiberius::Row, col: &str) -> Option<i32>`
  - `pub fn row_i64(row: &tiberius::Row, col: &str) -> i64`
  - `pub fn row_bool(row: &tiberius::Row, col: &str) -> bool`
  - `pub fn row_f64(row: &tiberius::Row, col: &str) -> f64`
  - `pub fn row_opt_f64(row: &tiberius::Row, col: &str) -> Option<f64>`
  - `pub fn row_datetime_str(row: &tiberius::Row, col: &str) -> String` (`%Y-%m-%d %H:%M:%S` o ISO-8601)
  - `pub fn row_opt_datetime_str(row: &tiberius::Row, col: &str) -> Option<String>`
  - `pub fn row_to_json(row: &tiberius::Row) -> serde_json::Map<String, serde_json::Value>` (convierte dinámicamente cada columna Tiberius: enteros, Bit, Decimal→f64, Float, String, DateTime/DateTime2/Date→ISO string, Null)
  - `pub fn resultset_to_table(rows: &[tiberius::Row]) -> (Vec<String>, Vec<serde_json::Map<String, serde_json::Value>>)` (extrae nombres de columna del primer row + filas JSON; ideal para reportes R1–R10 y CSV)
  - `pub fn get_column_value(val: &tiberius::ColumnData<'_>) -> serde_json::Value`
  - **Regla de acoplamiento entre módulos:** Cada archivo en `routes/` (`auth.rs`, `shop.rs`, `admin.rs`, `reports.rs`) define localmente sus propios structs `Deserialize` de request/query y usa `serde_json::json!` o structs locales para responses. Solo importan de `crate::{AppState, auth::*, db::*, error::AppError}`.
  - **Regla de oro Tiberius:** nunca concatenar valores de usuario en SQL. Invocar SPs con parámetros tipados `@P1, @P2, ...` en `conn.query("EXEC dbo.sp_... @p1 = @P1, ...", &[&v1, ...])` o `Query::new(...)` con `.bind(...)`. Para parámetros `OUTPUT`:
    ```sql
    DECLARE @out INT;
    EXEC dbo.sp_confirmar_pedido @cliente_id = @P1, ..., @nuevo_pedido_id = @out OUTPUT;
    SELECT @out AS nuevo_pedido_id;
    ```
    *(Nota: leer todos los resultsets con `stream.into_results().await?` y tomar el último resultset si el SP devuelve alguno antes del `SELECT @out`!)*
- **`error.rs`**:
  - `pub enum AppError { BadRequest(String), Unauthorized(String), Forbidden(String), NotFound(String), Conflict(String), Internal(String) }`
  - `impl From<tiberius::error::Error> for AppError`: inspeccionar `Error::Server(token_err)`:
    - `code == 2601 || code == 2627 || code == 50020 || code == 50041` → `AppError::Conflict(token_err.message().to_string())` (HTTP 409)
    - `code >= 50000 || code == 547` → `AppError::BadRequest(token_err.message().to_string())` (HTTP 400)
    - `code == 229 || code == 230` → `AppError::Forbidden(format!("Permiso denegado en BD: {}", token_err.message()))` (HTTP 403)
    - otros → `AppError::Internal(token_err.message().to_string())` (HTTP 500)
  - `impl IntoResponse for AppError`: devuelve `(status, Json(serde_json::json!({ "error": msg })))`.
- **`auth.rs`**:
  - Cookie nombre: `vortex_token` (`HttpOnly; SameSite=Lax; Path=/; Max-Age=86400`), y también acepta header `Authorization: Bearer <token>`.
  - `pub struct Claims { pub sub: i32 /* usuario_id */, pub cliente_id: Option<i32>, pub correo: String, pub rol: String /* "ADMIN" | "CLIENTE" */, pub exp: usize }`
  - `pub struct AuthUser(pub Claims);` — extractor Axum (`FromRequestParts<AppState>`), devuelve 401 si falta/inválido.
  - `pub struct AdminUser(pub Claims);` — extractor Axum (`FromRequestParts<AppState>`), devuelve 401 si sin sesión, 403 si `rol != "ADMIN"`.
  - `pub struct OptionalAuthUser(pub Option<Claims>);` — extractor Axum que nunca falla.
  - `pub fn hash_password(plain: &str) -> Result<String, AppError>` (real `Argon2::default()` `$argon2id$`).
  - `pub fn verify_password(plain: &str, stored_hash: &str) -> bool`:
    1. Primero verifica con `Argon2::default().verify_password(...)`.
    2. Si el hash almacenado tiene el formato semilla de `02_datos.sql` (`$argon2id$v=19$m=65536,t=3,p=1$<16-hex>$<32-hex>`), acepta la contraseña demo documentada `VortexDemo!2026`.
  - `pub fn create_token(claims: &Claims, secret: &str) -> Result<String, AppError>`
  - `pub fn build_auth_cookie(token: &str) -> String` y `pub fn build_clear_cookie() -> String`.

### 1.4 Sub-routers en `routes/`
- `routes::auth::router() -> Router<AppState>`
- `routes::shop::router() -> Router<AppState>`
- `routes::admin::router() -> Router<AppState>`
- `routes::reports::router() -> Router<AppState>`
- Además `GET /api/health` en `main.rs` → `200 OK { "status": "ok", "db": "VortexDB" }`.

---

## 2. Contrato de Endpoints REST (`/api/...`)

### 2.1 Auth & Cuenta (`routes/auth.rs`)
| Método y Ruta | Auth | SPs usados | Request / Response |
|---|---|---|---|
| `POST /api/auth/register` | Pública | `sp_registrar_cliente` (OUTPUT) | Body: `{ correo, password, nombre_completo, telefono? }` → `201` + Set-Cookie + `{ token, user: { usuario_id, cliente_id, correo, nombre_completo, telefono, rol: "CLIENTE" } }` |
| `POST /api/auth/login` | Pública | `sp_usuario_obtener_por_correo` | Body: `{ correo, password }` → `200` + Set-Cookie + `{ token, user: { usuario_id, cliente_id, correo, nombre_completo, telefono, rol } }` |
| `POST /api/auth/logout` | Pública | — | `200` + Clear-Cookie + `{ ok: true }` |
| `GET /api/auth/me` | `AuthUser` | `sp_usuario_obtener_por_correo` + `sp_listar_direcciones` | `200 { user, direcciones: [...] }` |
| `PUT /api/auth/me` | `AuthUser` | `sp_cliente_actualizar` | Body: `{ nombre_completo, telefono? }` → `200 { user }` |
| `GET /api/auth/addresses` | `AuthUser` | `sp_listar_direcciones` | `200 { direcciones: [...] }` |
| `POST /api/auth/addresses` | `AuthUser` | `sp_direccion_crear` (OUTPUT) | Body: `{ etiqueta, provincia, canton, detalle, zona_envio_id, es_principal? }` → `201 { direccion_id, ... }` |
| `PUT /api/auth/addresses/:id` | `AuthUser` | `sp_direccion_gestionar` (`ACTUALIZAR`) | Body: `{ etiqueta?, provincia?, canton?, detalle?, zona_envio_id?, es_principal? }` → `200 { direccion }` |
| `DELETE /api/auth/addresses/:id` | `AuthUser` | `sp_direccion_gestionar` (`DESACTIVAR`) | `200 { ok: true }` |
| `GET /api/account/orders` | `AuthUser` | `sp_listar_pedidos_cliente` | `200 { pedidos: [...] }` |
| `GET /api/account/orders/:id` | `AuthUser` | `sp_obtener_detalle_pedido` | Verifica que el pedido pertenezca al usuario (o sea `ADMIN`) → `200 { pedido, lineas, historial }` |
| `GET /api/account/orders/:id/print` | `AuthUser` | `sp_obtener_detalle_pedido` | `200 text/html; charset=utf-8` — comprobante imprimible estética VÓRTEX (`@media print`, botón `Imprimir / Guardar PDF`, tabla con precios históricos, descuentos, envío, total, historial de estados) |
| `GET /api/account/library` | `AuthUser` | `sp_biblioteca_digital_cliente` | `200 { items: [{ pedido_id, fecha_pedido, estado_actual, producto_id, sku, producto_nombre, plataforma, region, codigo_id, codigo_protegido, fecha_asignacion }] }` |

### 2.2 Tienda, Carrito, Checkout y Reseñas (`routes/shop.rs`)
| Método y Ruta | Auth | SPs usados | Request / Response |
|---|---|---|---|
| `GET /api/catalog` | Pública | `sp_buscar_productos`, `sp_facetas_catalogo` | Query: `q`, `categoria_id`, `categoria`, **`tipo_producto_id`** (filtro separado **Tipo**, alimenta `#f-type`; si llega el id se resuelve su nombre exacto para `sp_buscar_productos`), `tipo_producto`, `marca_id`, `marca`, `plataforma_id`, `plataforma`, `region_id`, `region`, `precio_min`, `precio_max`, `solo_ofertas`, `solo_destacados` → `200 { productos: [...], facetas: { marcas, categorias (10 de `dbo.Categoria`), tipos (6 de `dbo.TipoProducto`, con `tipo_producto_id`), plataformas, regiones, precio_min, precio_max } }` |
| `GET /api/facets` | Pública | `sp_facetas_catalogo` | `200 { marcas, categorias, tipos, plataformas, regiones, precio_min, precio_max }` |
| `GET /api/products/:id` | Pública | `sp_obtener_producto` (acepta numérico `producto_id` o `sku`) | `200 { producto, resenas, relacionados }` |
| `GET /api/shipping-zones` | Pública | `sp_listar_zonas_envio` | `200 { zonas: [{ zona_id, codigo, nombre, tarifa }] }` |
| `GET /api/cart` | `AuthUser` | `sp_carrito_obtener` | `200 { carrito: { carrito_id, cliente_id, zona_envio_id, zona_codigo, zona_nombre, promocion_id, promo_codigo, promo_descripcion, subtotal, descuento, envio, total, lineas: [...] } }` |
| `POST /api/cart` | `AuthUser` | `sp_carrito_agregar` + `sp_carrito_obtener` | Body: `{ producto_id, cantidad }` → `200 { carrito }` |
| `PUT /api/cart` | `AuthUser` | `sp_carrito_actualizar` + `sp_carrito_obtener` | Body: `{ producto_id, cantidad }` → `200 { carrito }` |
| `DELETE /api/cart/:producto_id` | `AuthUser` | `sp_carrito_eliminar` + `sp_carrito_obtener` | `200 { carrito }` |
| `PUT /api/cart/zone` | `AuthUser` | `sp_carrito_zona_envio` + `sp_carrito_obtener` | Body: `{ zona_envio_id }` → `200 { carrito }` |
| `POST /api/cart/promo` | `AuthUser` | `sp_carrito_aplicar_promocion` + `sp_carrito_obtener` | Body: `{ codigo: string \| null }` → `200 { carrito }` |
| `POST /api/checkout` | `AuthUser` | `sp_confirmar_pedido` (OUTPUT); respaldo con `sp_listar_direcciones` | Body: `{ direccion_id? (entero), tipo_entrega? ('Digital' \| 'FisicoSimulado'), zona_envio_id?, metodo_pago_id?, codigo_promocion? }` → `201 { pedido_id, estado: "Confirmado", total, detalle }`. **Checkout físico simulado:** `es_entrega_fisica()` considera `tipo_entrega = "FisicoSimulado"` (comparación insensible a mayúsculas) O zona distinta de DIGITAL; si es física y falta `direccion_id`, el handler toma la dirección principal activa del cliente (`sp_listar_direcciones`, ya ordena `es_principal DESC, direccion_id`); sin ninguna dirección activa deja pasar el error 400 real de `sp_confirmar_pedido` |
| `POST /api/orders/:id/cancel` | `AuthUser` | `sp_obtener_detalle_pedido` (check dueño/admin) + `sp_cancelar_pedido` | Body: `{ motivo? }` → `200 { ok: true, pedido_id, estado: "Cancelado" }` |
| `POST /api/products/:id/reviews` | `AuthUser` | `sp_crear_resena` | Body: `{ calificacion, comentario }` → `201 { resena }` |

### 2.3 Panel Admin (`routes/admin.rs` — TODOS requieren `AdminUser`)
| Método y Ruta | SPs / Vistas |
|---|---|
| `GET /api/admin/summary` | `vw_inventario_critico`, `vw_resumen_comercial` + `sp_reporte_r6` |
| `GET /api/admin/brands` | `sp_marca_crud` (`LISTAR`) |
| `POST /api/admin/brands` | `sp_marca_crud` (`CREAR`, OUTPUT) |
| `PUT /api/admin/brands/:id` | `sp_marca_crud` (`ACTUALIZAR`) |
| `DELETE /api/admin/brands/:id` | `sp_marca_crud` (`DESACTIVAR`) |
| `GET /api/admin/categories` | `sp_categoria_crud` (`LISTAR`) |
| `POST /api/admin/categories` | `sp_categoria_crud` (`CREAR`, OUTPUT) |
| `PUT /api/admin/categories/:id` | `sp_categoria_crud` (`ACTUALIZAR`) |
| `DELETE /api/admin/categories/:id` | `sp_categoria_crud` (`DESACTIVAR`) |
| `GET /api/admin/products` | `sp_admin_listar_productos` (`q`, `activo`, `categoria_id`, `marca_id`) |
| `POST /api/admin/products` | `sp_crear_producto` (OUTPUT) |
| `PUT /api/admin/products/:id` | `sp_actualizar_producto` (pasa `usuario_id` del JWT) |
| `DELETE /api/admin/products/:id` | `sp_desactivar_producto` (pasa `usuario_id` del JWT) |
| `GET /api/admin/clients` | `sp_cliente_listar` (`q`, `activo`) |
| `PUT /api/admin/clients/:id` | `sp_cliente_actualizar` |
| `GET /api/admin/inventory/critical` | `SELECT * FROM dbo.vw_inventario_critico ORDER BY unidades_faltantes DESC, producto_id` |
| `GET /api/admin/inventory/movements` | `sp_listar_movimientos_inventario` (`producto_id`, `tipo`, `top`) |
| `POST /api/admin/inventory/movements` | `sp_registrar_movimiento_inventario` (`usuario_id` del JWT) |
| `GET /api/admin/orders` | `sp_reporte_r10` (`estado`, `desde`, `hasta`, `cliente_id`) |
| `GET /api/admin/orders/:id` | `sp_obtener_detalle_pedido` |
| `PUT /api/admin/orders/:id/status` | `sp_cambiar_estado_pedido` (`estado_nuevo`, `observacion`, `usuario_id` del JWT) |
| `GET /api/admin/audit` | `sp_auditoria_listar` (`tipo`: `precios\|estados\|ambas`, `top`) |

### 2.4 Reportes Analíticos (`routes/reports.rs` — TODOS requieren `AdminUser`)
- `GET /api/reports/r1` (`anio?`, `top?`, `pedidos_minimos?`) → `sp_reporte_r1` → `{ reporte: "r1", columnas: [...], filas: [...] }`
- `GET /api/reports/r2` (`anio?`) → `sp_reporte_r2` → `{ reporte: "r2", columnas, filas }`
- `GET /api/reports/r3` (`anio?`) → `sp_reporte_r3` → `{ reporte: "r3", columnas, filas }`
- `GET /api/reports/r4` (`anio?`) → `sp_reporte_r4` → `{ reporte: "r4", columnas, filas }`
- `GET /api/reports/r5` (`anio?`) → `sp_reporte_r5` → `{ reporte: "r5", por_unidades: { columnas, filas }, por_ingresos: { columnas, filas } }`
- `GET /api/reports/r6` → `sp_reporte_r6` → `{ reporte: "r6", columnas, filas }`
- `GET /api/reports/r7` (`agrupar_por?`, `anio?`) → `sp_reporte_r7` → `{ reporte: "r7", columnas, filas }`
- `GET /api/reports/r8` (`desde?`, `hasta?`) → `sp_reporte_r8` → `{ reporte: "r8", columnas, filas }`
- `GET /api/reports/r9` (`anio?`) → `sp_reporte_r9` → `{ reporte: "r9", columnas, filas }`
- `GET /api/reports/r10` (`estado?`, `desde?`, `hasta?`, `cliente_id?`) → `sp_reporte_r10` → `{ reporte: "r10", columnas, filas }`
- `GET /api/reports/:id/csv` (`id` in `r1..r10`, mismos query params) → `200 text/csv; charset=utf-8` con prefijo BOM `\u{FEFF}` y `Content-Disposition: attachment; filename="vortex_reporte_<id>.csv"`. (Para `r5`, acepta `modo=unidades|ingresos`, default `unidades`).

---

## 3. Contrato Frontend Fase 2 (`frontend/`)

### 3.1 Nuevas secciones en `frontend/index.html` y `body[data-mode]`
Mantener **100 % de los IDs existentes** (`#hero-ascii`, `#gallery`, `#list`, `#page`, `#cart-drawer`, etc.).
Agregar 3 modos adicionales a `body[data-mode]`: `auth`, `account`, `admin`:
- `section#auth` → `<div id="auth-mount"></div>` (montado por `account_views.js`)
- `section#account` → `<div id="account-mount"></div>` (montado por `account_views.js`)
- `section#admin` → `<div id="admin-mount"></div>` (montado por `admin_views.js`)
- En `header.nav`:
  - Mantener `a.nav-admin[data-route="admin"]` (visible solo cuando `user?.rol === 'ADMIN'`).
  - `#btn-account`: si no hay sesión navega a `#acceso`; si hay sesión navega a `#cuenta` (y muestra tooltip/título o badge corto con iniciales/rol).
  - Enlaces de navegación: `Inicio`, `Pasillo 3D`, `Catálogo`, `Ofertas`, `Cuenta` (`data-route="cuenta"`), `Admin` (`data-route="admin"`, `.nav-admin`, oculto si no es ADMIN).

### 3.2 `frontend/js/data_adapter.js` (modo dual automático)
- Al arrancar (una vez, cacheado en promesa `detectBackend()`): intenta `GET /api/health` con timeout 1500 ms.
  - Si responde `200 OK`: **`isApiMode() === true`** → todas las funciones de catálogo, producto, carrito (si autenticado), checkout, cuenta y admin llaman a `/api/*` con `credentials: 'include'` (y header `Authorization: Bearer` si se guardó token en `sessionStorage['vortex.token']`).
  - Si NO responde (abierto con `python3 -m http.server` standalone): **`isApiMode() === false`** → conserva 100 % del comportamiento mock existente sin romper nada!
- Normalización de producto SQL → formato `Product` del frontend:
  - En BD, cada fila de `Producto` es una variante con `producto_id` (numérico) y `sku`, `tipo_producto` (`Game Keys`, `Gift Cards`, `Skins`, `DLC`, `Cuentas Demo`, `Monedas`), `es_simulado`, `categoria`, `marca`, `plataforma`, `region`, `precio_actual`, `precio_anterior`, `existencia`, `stock_minimo`, `calificacion_promedio`, `total_resenas`.
  - Mapear a `Product` del frontend manteniendo compatibilidad con Pasillo 3D, Portadas, Lista y Ficha:
    `id: String(row.producto_id)`, `producto_id: row.producto_id`, `sku: row.sku`, `nombre: row.nombre`, `marca: row.marca`, `categoria: row.tipo_producto` *(para mantener consistencia exacta de las 6 categorías en Hero/Pasillo/Portadas!)*, `categoria_genero: row.categoria`, `tipo: row.tipo_producto`, `es_demo: Boolean(row.es_simulado)`, `precio: Math.round(row.precio_actual)`, `precio_anterior`, `descuento_pct`, `stock: row.existencia`, `stock_minimo: row.stock_minimo`, `rating: row.calificacion_promedio`, `resenas_count: row.total_resenas`, `plataforma: row.plataforma`, `region: row.region`, `variantes: [{ sku: row.sku, producto_id: row.producto_id, plataforma: row.plataforma, region: row.region, precio: Math.round(row.precio_actual), stock: row.existencia }]`.
- Nuevas funciones exportadas en `data_adapter.js`:
  - `isApiMode()`, `getCurrentUser()`, `authLogin(correo, password)`, `authRegister(payload)`, `authLogout()`, `fetchMe()`, `updateProfile(payload)`
  - `fetchAddresses()`, `createAddress(payload)`, `updateAddress(id, payload)`, `deleteAddress(id)`
  - `fetchMyOrders()`, `fetchOrderDetail(id)`, `cancelOrder(id, motivo)`, `fetchLibrary()`, `createReview(productId, calificacion, comentario)`, `getOrderPrintUrl(id)`
  - `adminFetchSummary()`, `adminFetchBrands()`, `adminSaveBrand(payload)`, `adminDeleteBrand(id)`, `adminFetchCategories()`, `adminSaveCategory(payload)`, `adminDeleteCategory(id)`, `adminFetchProducts(params)`, `adminCreateProduct(payload)`, `adminUpdateProduct(id, payload)`, `adminDeactivateProduct(id)`, `adminFetchClients(params)`, `adminUpdateClient(id, payload)`, `adminFetchCriticalInventory()`, `adminFetchMovements(params)`, `adminCreateMovement(payload)`, `adminFetchOrders(params)`, `adminChangeOrderStatus(id, estado_nuevo, observacion)`, `adminFetchAudit(tipo, top)`, `adminFetchReport(reportId, params)`, `adminReportCsvUrl(reportId, params)`

### 3.3 Módulos de Vistas Nuevas
- `frontend/js/account_views.js`:
  - `export async function mountAuthView(container, { onAuthSuccess, showToast })`
  - `export async function mountAccountView(container, { onLogout, onNavigate, showToast })`
  - Incluye botones rápidos de demo en `#acceso`: **Demo Admin** (`admin@vortex.cr` / `VortexDemo!2026`) y **Demo Cliente** (`valeria.rodriguez@ejemplo.cr` / `VortexDemo!2026`).
- `frontend/js/admin_views.js`:
  - `export async function mountAdminView(container, { onNavigate, showToast })`
  - Pestañas: `Resumen & Alertas`, `Productos`, `Marcas y Categorías`, `Inventario`, `Pedidos`, `Clientes`, `Auditoría`, `Reportes R1–R10`.
  - Gráficos SVG puros (sin librerías externas) para **R4** (barras mensuales en `--cobalt`) y **R9** (línea/barras de variación mensual en `--cobalt` positivo / `--signal` negativo).
  - Botón **Exportar CSV** descargando `/api/reports/:id/csv?...`.
