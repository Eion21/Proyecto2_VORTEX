//! VÓRTEX — `routes/admin.rs` (worker `rust-routes-admin` B3)
//!
//! Endpoints del Panel Admin (§2.3 del BACKEND_CONTRACT). TODOS protegidos por
//! el extractor [`AdminUser`] (401 sin sesión, 403 si `rol != "ADMIN"`).
//!
//! Reglas duras respetadas:
//!   * CERO SQL dinámico/concatenado: todo va como `EXEC dbo.sp_...` con
//!     parámetros `@P1..@Pn` vinculados por Tiberius (`Client::query`, que es
//!     la API por referencia `&dyn ToSql` y por eso admite `Decimal`,
//!     `NaiveDateTime`, `bool` y `Option<T>` sin conversiones manuales).
//!   * CERO consulta directa a tablas base: las ÚNICAS lecturas que no son
//!     `EXEC` son `SELECT * FROM dbo.vw_inventario_critico` y
//!     `SELECT * FROM dbo.vw_resumen_comercial`, vistas con `GRANT SELECT`
//!     para `vortex_app_user` (SQL_CONTRACT §3).
//!   * Structs de request/query definidos localmente (regla de acoplamiento
//!     §1.3): sólo se importa de `crate::{AppState, auth::*, db::*, error::AppError}`.
//!   * `f64` → `rust_decimal::Decimal::try_from` antes de vincular parámetros
//!     `DECIMAL(12,2)` (Tiberius implementa `ToSql` para `Decimal`).

use crate::{auth::*, db::*, error::AppError, AppState};

use axum::{
    extract::{Path, Query as AxumQuery, State},
    http::StatusCode,
    routing::{get, put},
    Json, Router,
};
use chrono::{NaiveDate, NaiveDateTime};
use rust_decimal::Decimal;
use serde::Deserialize;
use serde_json::{json, Map, Value};
use tiberius::{Row, ToSql};

// ---------------------------------------------------------------------------
// Router (§2.3)
// ---------------------------------------------------------------------------

pub fn router() -> Router<AppState> {
    Router::new()
        // Resumen & alertas
        .route("/api/admin/summary", get(summary))
        // Marcas
        .route("/api/admin/brands", get(brands_list).post(brand_create))
        .route("/api/admin/brands/:id", put(brand_update).delete(brand_delete))
        // Categorías
        .route(
            "/api/admin/categories",
            get(categories_list).post(category_create),
        )
        .route(
            "/api/admin/categories/:id",
            put(category_update).delete(category_delete),
        )
        // Productos
        .route(
            "/api/admin/products",
            get(products_list).post(product_create),
        )
        .route(
            "/api/admin/products/:id",
            put(product_update).delete(product_delete),
        )
        // Clientes
        .route("/api/admin/clients", get(clients_list))
        .route("/api/admin/clients/:id", put(client_update))
        // Inventario
        .route("/api/admin/inventory/critical", get(inventory_critical))
        .route(
            "/api/admin/inventory/movements",
            get(movements_list).post(movement_create),
        )
        // Pedidos
        .route("/api/admin/orders", get(orders_list))
        .route("/api/admin/orders/:id", get(order_detail))
        .route("/api/admin/orders/:id/status", put(order_status))
        // Auditoría
        .route("/api/admin/audit", get(audit_list))
}

// ---------------------------------------------------------------------------
// Structs de request/query locales
// ---------------------------------------------------------------------------

#[derive(Deserialize)]
struct BrandsQuery {
    #[serde(default)]
    q: Option<String>,
}

#[derive(Deserialize)]
struct BrandBody {
    nombre: String,
    #[serde(default)]
    pais: Option<String>,
    #[serde(default)]
    activo: Option<bool>,
}

#[derive(Deserialize)]
struct BrandUpdateBody {
    #[serde(default)]
    nombre: Option<String>,
    #[serde(default)]
    pais: Option<String>,
    #[serde(default)]
    activo: Option<bool>,
}

#[derive(Deserialize)]
struct CategoriesQuery {
    #[serde(default)]
    q: Option<String>,
}

#[derive(Deserialize)]
struct CategoryBody {
    nombre: String,
    #[serde(default)]
    descripcion: Option<String>,
    #[serde(default)]
    activo: Option<bool>,
}

#[derive(Deserialize)]
struct CategoryUpdateBody {
    #[serde(default)]
    nombre: Option<String>,
    #[serde(default)]
    descripcion: Option<String>,
    #[serde(default)]
    activo: Option<bool>,
}

#[derive(Deserialize)]
struct ProductsQuery {
    #[serde(default)]
    q: Option<String>,
    /// `1|true|si|on` → activo, `0|false|no|off` → inactivo, ausente → todos.
    #[serde(default)]
    activo: Option<String>,
    #[serde(default)]
    categoria_id: Option<i32>,
    #[serde(default)]
    marca_id: Option<i32>,
}

#[derive(Deserialize)]
struct ProductCreateBody {
    sku: String,
    nombre: String,
    descripcion: String,
    #[serde(default)]
    requisitos: Option<String>,
    marca_id: i32,
    categoria_id: i32,
    tipo_producto_id: i32,
    #[serde(default)]
    juego_id: Option<i32>,
    plataforma_id: i32,
    region_id: i32,
    precio_actual: f64,
    #[serde(default)]
    precio_anterior: Option<f64>,
    costo_actual: f64,
    #[serde(default)]
    existencia_inicial: Option<i32>,
    #[serde(default)]
    stock_minimo: Option<i32>,
    #[serde(default)]
    destacado: Option<bool>,
    #[serde(default)]
    imagen_url: Option<String>,
}

#[derive(Deserialize)]
struct ProductUpdateBody {
    #[serde(default)]
    nombre: Option<String>,
    #[serde(default)]
    descripcion: Option<String>,
    #[serde(default)]
    precio_actual: Option<f64>,
    #[serde(default)]
    precio_anterior: Option<f64>,
    #[serde(default)]
    costo_actual: Option<f64>,
    #[serde(default)]
    stock_minimo: Option<i32>,
    #[serde(default)]
    destacado: Option<bool>,
    #[serde(default)]
    activo: Option<bool>,
}

#[derive(Deserialize)]
struct ClientsQuery {
    #[serde(default)]
    q: Option<String>,
    #[serde(default)]
    activo: Option<String>,
}

#[derive(Deserialize)]
struct ClientUpdateBody {
    #[serde(default)]
    nombre_completo: Option<String>,
    #[serde(default)]
    telefono: Option<String>,
    #[serde(default)]
    activo: Option<bool>,
}

#[derive(Deserialize)]
struct MovementsQuery {
    #[serde(default)]
    producto_id: Option<i32>,
    #[serde(default)]
    tipo: Option<String>,
    #[serde(default)]
    top: Option<i32>,
}

#[derive(Deserialize)]
struct MovementBody {
    producto_id: i32,
    tipo: String,
    cantidad: i32,
    #[serde(default)]
    signo: Option<i16>,
    motivo: String,
}

#[derive(Deserialize)]
struct OrdersQuery {
    #[serde(default)]
    estado: Option<String>,
    #[serde(default)]
    desde: Option<String>,
    #[serde(default)]
    hasta: Option<String>,
    #[serde(default)]
    cliente_id: Option<i32>,
}

#[derive(Deserialize)]
struct OrderStatusBody {
    estado_nuevo: String,
    #[serde(default)]
    observacion: Option<String>,
}

#[derive(Deserialize)]
struct AuditQuery {
    #[serde(default)]
    tipo: Option<String>,
    #[serde(default)]
    top: Option<i32>,
}

// ---------------------------------------------------------------------------
// Helpers de ejecución y de lectura de resultsets
// ---------------------------------------------------------------------------

/// Ejecuta un batch parametrizado (`EXEC dbo.sp_... @p = @P1, ...`) y devuelve
/// TODOS los resultsets para no perder ningún `SELECT` intermedio del SP
/// (contrato §1.3, "Regla de oro Tiberius"). `Client::query` es la API por
/// referencia y acepta `Decimal`, `NaiveDateTime`, `bool` y `Option<T>` como
/// `&dyn ToSql`, evitando conversiones manuales a `tiberius::Numeric`.
async fn exec_sql(
    state: &AppState,
    sql: &str,
    params: &[&dyn ToSql],
) -> Result<Vec<Vec<Row>>, AppError> {
    let mut conn = state
        .pool
        .get()
        .await
        .map_err(|e| AppError::Internal(format!("No se pudo obtener conexión del pool: {e}")))?;
    let stream = conn.query(sql, params).await?;
    let results = stream.into_results().await?;
    Ok(results)
}

fn rows_json(rows: &[Row]) -> Vec<Value> {
    rows.iter().map(|r| Value::Object(row_to_json(r))).collect()
}

fn rows_maps(rows: &[Row]) -> Vec<Map<String, Value>> {
    rows.iter().map(row_to_json).collect()
}

/// Primer row del primer resultset (o `None`).
fn first_row(results: &[Vec<Row>]) -> Option<Map<String, Value>> {
    results
        .first()
        .and_then(|rs| rs.first())
        .map(row_to_json)
}

/// Busca `col` en los resultsets de atrás hacia adelante (patrón `OUTPUT`:
/// el `SELECT @out AS ...` agregado al final del batch es el último resultset).
fn find_value(results: &[Vec<Row>], col: &str) -> Option<Value> {
    for rs in results.iter().rev() {
        if let Some(row) = rs.first() {
            if row.columns().iter().any(|c| c.name() == col) {
                return row_to_json(row).get(col).cloned();
            }
        }
    }
    None
}

fn find_i64(results: &[Vec<Row>], col: &str) -> Option<i64> {
    match find_value(results, col) {
        Some(Value::Number(n)) => n.as_i64(),
        Some(Value::String(s)) => s.parse::<i64>().ok(),
        _ => None,
    }
}

/// `f64` numérico desde un `Value` de `row_to_json` (Decimal → f64, §1.3).
fn num(v: &Map<String, Value>, key: &str) -> f64 {
    match v.get(key) {
        Some(Value::Number(n)) => n.as_f64().unwrap_or(0.0),
        Some(Value::String(s)) => s.parse::<f64>().unwrap_or(0.0),
        _ => 0.0,
    }
}

fn int(v: &Map<String, Value>, key: &str) -> i64 {
    match v.get(key) {
        Some(Value::Number(n)) => n
            .as_i64()
            .or_else(|| n.as_f64().map(|f| f as i64))
            .unwrap_or(0),
        Some(Value::String(s)) => s.parse::<i64>().unwrap_or(0),
        _ => 0,
    }
}

fn text(v: &Map<String, Value>, key: &str) -> String {
    match v.get(key) {
        Some(Value::String(s)) => s.clone(),
        Some(Value::Null) | None => String::new(),
        Some(other) => other.to_string(),
    }
}

/// `f64` → `rust_decimal::Decimal` (obligatorio antes de vincular un
/// `DECIMAL(12,2)`); se redondea a 2 decimales para respetar la escala de la BD.
fn dec(f: f64, campo: &str) -> Result<Decimal, AppError> {
    if !f.is_finite() {
        return Err(AppError::BadRequest(format!("{campo} inválido: {f}")));
    }
    Decimal::try_from(f)
        .map(|d| d.round_dp(2))
        .map_err(|_| AppError::BadRequest(format!("{campo} inválido: {f}")))
}

fn dec_opt(f: Option<f64>, campo: &str) -> Result<Option<Decimal>, AppError> {
    match f {
        Some(v) => Ok(Some(dec(v, campo)?)),
        None => Ok(None),
    }
}

/// Normaliza un texto opcional (trim + vacío → `None`).
fn norm_opt(s: Option<String>) -> Option<String> {
    s.map(|v| v.trim().to_string()).filter(|v| !v.is_empty())
}

/// Query-string `?activo=1|true|si|on|0|false|no|off`.
fn parse_bool_param(v: Option<&str>) -> Result<Option<bool>, AppError> {
    match v.map(|s| s.trim().to_ascii_lowercase()) {
        None => Ok(None),
        Some(s) if s.is_empty() => Ok(None),
        Some(s) => match s.as_str() {
            "1" | "true" | "si" | "sí" | "on" | "yes" => Ok(Some(true)),
            "0" | "false" | "no" | "off" => Ok(Some(false)),
            _ => Err(AppError::BadRequest(format!(
                "Valor booleano inválido: '{s}'. Use 1/0, true/false."
            ))),
        },
    }
}

/// `YYYY-MM-DD` → `NaiveDateTime` (00:00:00 para `desde`,
/// 23:59:59 para `hasta`, de modo que el rango incluya el día completo).
fn parse_date_param(v: &Option<String>, campo: &str, end_of_day: bool) -> Result<Option<NaiveDateTime>, AppError> {
    let raw = match norm_opt(v.clone()) {
        Some(s) => s,
        None => return Ok(None),
    };
    let date = NaiveDate::parse_from_str(&raw, "%Y-%m-%d").map_err(|_| {
        AppError::BadRequest(format!(
            "Parámetro '{campo}' inválido: se espera YYYY-MM-DD (recibido '{raw}')."
        ))
    })?;
    let dt = if end_of_day {
        date.and_hms_opt(23, 59, 59)
    } else {
        date.and_hms_opt(0, 0, 0)
    }
    .ok_or_else(|| AppError::BadRequest(format!("Fecha inválida en '{campo}': {raw}")))?;
    Ok(Some(dt))
}

// ===========================================================================
// GET /api/admin/summary — KPIs agregados + alertas de stock crítico
// ===========================================================================

async fn summary(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
) -> Result<Json<Value>, AppError> {
    // Únicas dos lecturas directas permitidas: vistas con GRANT SELECT.
    let criticos_rows = exec_sql(
        &state,
        "SELECT * FROM dbo.vw_inventario_critico \
         ORDER BY unidades_faltantes DESC, producto_id;",
        &[],
    )
    .await?;
    let comercial_rows = exec_sql(
        &state,
        "SELECT * FROM dbo.vw_resumen_comercial;",
        &[],
    )
    .await?;

    let criticos = criticos_rows.first().map(|rs| rows_maps(rs)).unwrap_or_default();
    let comercial = comercial_rows.first().map(|rs| rows_maps(rs)).unwrap_or_default();

    // KPIs comerciales (excluye Cancelado por definición de la vista).
    let mut total_ventas_netas = 0.0_f64;
    let mut utilidad_bruta = 0.0_f64;
    let mut costo_historico_total = 0.0_f64;
    let mut costo_envio_total = 0.0_f64;
    let mut total_facturado = 0.0_f64;
    let mut unidades_vendidas: i64 = 0;
    let mut cantidad_lineas: i64 = 0;
    let mut pedidos_activos: i64 = 0;
    let mut pedidos_totales: i64 = 0;

    for p in &comercial {
        total_ventas_netas += num(p, "ingresos_mercancia");
        utilidad_bruta += num(p, "utilidad_bruta");
        costo_historico_total += num(p, "costo_historico_total");
        costo_envio_total += num(p, "costo_envio");
        total_facturado += num(p, "total_pedido");
        unidades_vendidas += int(p, "unidades_vendidas");
        cantidad_lineas += int(p, "cantidad_lineas");
        pedidos_totales += 1;
        let estado = text(p, "estado_actual");
        if matches!(
            estado.as_str(),
            "Pendiente" | "Confirmado" | "En preparacion" | "Enviado"
        ) {
            pedidos_activos += 1;
        }
    }

    let margen_pct = if total_ventas_netas > 0.0 {
        (utilidad_bruta / total_ventas_netas) * 100.0
    } else {
        0.0
    };
    let ticket_promedio = if pedidos_totales > 0 {
        total_ventas_netas / pedidos_totales as f64
    } else {
        0.0
    };

    // KPIs de inventario crítico.
    let alertas_stock_critico = criticos.len() as i64;
    let mut unidades_faltantes_total: i64 = 0;
    let mut unidades_sugeridas_total: i64 = 0;
    let mut costo_estimado_reposicion = 0.0_f64;
    for c in &criticos {
        unidades_faltantes_total += int(c, "unidades_faltantes");
        unidades_sugeridas_total += int(c, "unidades_sugeridas_reposicion");
        costo_estimado_reposicion += num(c, "costo_estimado_reposicion");
    }

    Ok(Json(json!({
        "ok": true,
        // Alias con los nombres EXACTOS que consume `adminFetchSummary()` de
        // `frontend/js/data_adapter.js` (`resumen?.ventas_netas`,
        // `utilidad_bruta`, `pedidos`, `bajo_minimo`, `ticket_promedio`).
        "resumen": {
            "ventas_netas": round2(total_ventas_netas),
            "utilidad_bruta": round2(utilidad_bruta),
            "pedidos": pedidos_totales,
            "pedidos_activos": pedidos_activos,
            "bajo_minimo": alertas_stock_critico,
            "ticket_promedio": round2(ticket_promedio),
            "unidades_vendidas": unidades_vendidas,
            "margen_pct": round2(margen_pct)
        },
        // Alias adicional: `adminFetchSummary()` busca `alertas` /
        // `inventario_critico` / `criticos` para la tabla de reposición.
        "alertas": criticos.iter().map(|m| Value::Object(m.clone())).collect::<Vec<Value>>(),
        "kpis": {
            "total_ventas_netas": round2(total_ventas_netas),
            "utilidad_bruta": round2(utilidad_bruta),
            "costo_historico_total": round2(costo_historico_total),
            "margen_pct": round2(margen_pct),
            "costo_envio_total": round2(costo_envio_total),
            "total_facturado": round2(total_facturado),
            "ticket_promedio": round2(ticket_promedio),
            "unidades_vendidas": unidades_vendidas,
            "cantidad_lineas": cantidad_lineas,
            "pedidos_activos": pedidos_activos,
            "pedidos_totales": pedidos_totales,
            "alertas_stock_critico": alertas_stock_critico,
            "unidades_faltantes_total": unidades_faltantes_total,
            "unidades_sugeridas_total": unidades_sugeridas_total,
            "costo_estimado_reposicion": round2(costo_estimado_reposicion)
        },
        "criticos": criticos.iter().map(|m| Value::Object(m.clone())).collect::<Vec<Value>>()
    })))
}

fn round2(v: f64) -> f64 {
    (v * 100.0).round() / 100.0
}

// ===========================================================================
// MARCAS — dbo.sp_marca_crud (@accion, @marca_id OUTPUT, @nombre, @pais, @activo)
// ===========================================================================

async fn brands_list(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<BrandsQuery>,
) -> Result<Json<Value>, AppError> {
    let results = exec_sql(&state, "EXEC dbo.sp_marca_crud @accion = N'LISTAR';", &[]).await?;
    let mut marcas = rows_json(results.first().map(|v| v.as_slice()).unwrap_or(&[]));

    // Filtro de conveniencia en memoria (el SP LISTAR no parametriza búsqueda).
    if let Some(term) = norm_opt(q.q) {
        let needle = term.to_lowercase();
        marcas.retain(|m| {
            let obj = m.as_object();
            let nombre = obj
                .map(|o| text(o, "nombre").to_lowercase())
                .unwrap_or_default();
            let pais = obj
                .map(|o| text(o, "pais").to_lowercase())
                .unwrap_or_default();
            nombre.contains(&needle) || pais.contains(&needle)
        });
    }

    Ok(Json(json!({ "marcas": marcas, "total": marcas.len() })))
}

async fn brand_create(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    Json(body): Json<BrandBody>,
) -> Result<(StatusCode, Json<Value>), AppError> {
    let sql = "DECLARE @out INT; \
               EXEC dbo.sp_marca_crud @accion = N'CREAR', @marca_id = @out OUTPUT, \
                    @nombre = @P1, @pais = @P2, @activo = @P3; \
               SELECT @out AS marca_id;";
    let nombre = body.nombre.trim().to_string();
    let pais = norm_opt(body.pais);
    let activo = body.activo.unwrap_or(true);
    let params: Vec<&dyn ToSql> = vec![&nombre, &pais, &activo];
    let results = exec_sql(&state, sql, &params).await?;

    let marca = first_row(&results);
    let marca_id = find_i64(&results, "marca_id").unwrap_or(0);
    Ok((
        StatusCode::CREATED,
        Json(json!({ "ok": true, "marca_id": marca_id, "marca": marca })),
    ))
}

async fn brand_update(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    Path(marca_id): Path<i32>,
    Json(body): Json<BrandUpdateBody>,
) -> Result<Json<Value>, AppError> {
    let sql = "EXEC dbo.sp_marca_crud @accion = N'ACTUALIZAR', @marca_id = @P1, \
               @nombre = @P2, @pais = @P3, @activo = @P4;";
    let nombre = norm_opt(body.nombre);
    let pais = norm_opt(body.pais);
    let activo = body.activo;
    let params: Vec<&dyn ToSql> = vec![&marca_id, &nombre, &pais, &activo];
    let results = exec_sql(&state, sql, &params).await?;

    Ok(Json(json!({
        "ok": true,
        "marca_id": marca_id,
        "marca": first_row(&results)
    })))
}

async fn brand_delete(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    Path(marca_id): Path<i32>,
) -> Result<Json<Value>, AppError> {
    let sql = "EXEC dbo.sp_marca_crud @accion = N'DESACTIVAR', @marca_id = @P1;";
    let results = exec_sql(&state, sql, &[&marca_id]).await?;
    Ok(Json(json!({
        "ok": true,
        "marca_id": marca_id,
        "marca": first_row(&results)
    })))
}

// ===========================================================================
// CATEGORÍAS — dbo.sp_categoria_crud (@accion, @categoria_id OUTPUT, @nombre,
//                                      @descripcion, @activo)
// ===========================================================================

async fn categories_list(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<CategoriesQuery>,
) -> Result<Json<Value>, AppError> {
    let results = exec_sql(
        &state,
        "EXEC dbo.sp_categoria_crud @accion = N'LISTAR';",
        &[],
    )
    .await?;
    let mut categorias = rows_json(results.first().map(|v| v.as_slice()).unwrap_or(&[]));

    if let Some(term) = norm_opt(q.q) {
        let needle = term.to_lowercase();
        categorias.retain(|c| {
            let obj = c.as_object();
            let nombre = obj
                .map(|o| text(o, "nombre").to_lowercase())
                .unwrap_or_default();
            let desc = obj
                .map(|o| text(o, "descripcion").to_lowercase())
                .unwrap_or_default();
            nombre.contains(&needle) || desc.contains(&needle)
        });
    }

    Ok(Json(json!({
        "categorias": categorias,
        "total": categorias.len()
    })))
}

async fn category_create(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    Json(body): Json<CategoryBody>,
) -> Result<(StatusCode, Json<Value>), AppError> {
    let sql = "DECLARE @out INT; \
               EXEC dbo.sp_categoria_crud @accion = N'CREAR', @categoria_id = @out OUTPUT, \
                    @nombre = @P1, @descripcion = @P2, @activo = @P3; \
               SELECT @out AS categoria_id;";
    let nombre = body.nombre.trim().to_string();
    let descripcion = norm_opt(body.descripcion);
    let activo = body.activo.unwrap_or(true);
    let params: Vec<&dyn ToSql> = vec![&nombre, &descripcion, &activo];
    let results = exec_sql(&state, sql, &params).await?;

    let categoria = first_row(&results);
    let categoria_id = find_i64(&results, "categoria_id").unwrap_or(0);
    Ok((
        StatusCode::CREATED,
        Json(json!({
            "ok": true,
            "categoria_id": categoria_id,
            "categoria": categoria
        })),
    ))
}

async fn category_update(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    Path(categoria_id): Path<i32>,
    Json(body): Json<CategoryUpdateBody>,
) -> Result<Json<Value>, AppError> {
    let sql = "EXEC dbo.sp_categoria_crud @accion = N'ACTUALIZAR', @categoria_id = @P1, \
               @nombre = @P2, @descripcion = @P3, @activo = @P4;";
    let nombre = norm_opt(body.nombre);
    let descripcion = norm_opt(body.descripcion);
    let activo = body.activo;
    let params: Vec<&dyn ToSql> = vec![&categoria_id, &nombre, &descripcion, &activo];
    let results = exec_sql(&state, sql, &params).await?;

    Ok(Json(json!({
        "ok": true,
        "categoria_id": categoria_id,
        "categoria": first_row(&results)
    })))
}

async fn category_delete(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    Path(categoria_id): Path<i32>,
) -> Result<Json<Value>, AppError> {
    let sql = "EXEC dbo.sp_categoria_crud @accion = N'DESACTIVAR', @categoria_id = @P1;";
    let results = exec_sql(&state, sql, &[&categoria_id]).await?;
    Ok(Json(json!({
        "ok": true,
        "categoria_id": categoria_id,
        "categoria": first_row(&results)
    })))
}

// ===========================================================================
// PRODUCTOS — dbo.sp_admin_listar_productos / sp_crear_producto /
//             sp_actualizar_producto / sp_desactivar_producto
// ===========================================================================

async fn products_list(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<ProductsQuery>,
) -> Result<Json<Value>, AppError> {
    let sql = "EXEC dbo.sp_admin_listar_productos @q = @P1, @activo = @P2, \
               @categoria_id = @P3, @marca_id = @P4;";
    let texto = norm_opt(q.q);
    let activo = parse_bool_param(q.activo.as_deref())?;
    let categoria_id = q.categoria_id;
    let marca_id = q.marca_id;
    let params: Vec<&dyn ToSql> = vec![&texto, &activo, &categoria_id, &marca_id];
    let results = exec_sql(&state, sql, &params).await?;

    let productos = rows_json(results.first().map(|v| v.as_slice()).unwrap_or(&[]));
    Ok(Json(json!({
        "productos": productos,
        "total": productos.len()
    })))
}

async fn product_create(
    State(state): State<AppState>,
    AdminUser(claims): AdminUser,
    Json(body): Json<ProductCreateBody>,
) -> Result<(StatusCode, Json<Value>), AppError> {
    // @usuario_id SIEMPRE desde el JWT (nunca desde el body).
    let usuario_id: i32 = claims.sub;
    let sql = "DECLARE @out INT; \
               EXEC dbo.sp_crear_producto \
                    @sku = @P1, @nombre = @P2, @descripcion = @P3, @requisitos = @P4, \
                    @marca_id = @P5, @categoria_id = @P6, @tipo_producto_id = @P7, \
                    @juego_id = @P8, @plataforma_id = @P9, @region_id = @P10, \
                    @precio_actual = @P11, @precio_anterior = @P12, @costo_actual = @P13, \
                    @existencia_inicial = @P14, @stock_minimo = @P15, @destacado = @P16, \
                    @imagen_url = @P17, @usuario_id = @P18, \
                    @nuevo_producto_id = @out OUTPUT; \
               SELECT @out AS nuevo_producto_id;";

    let sku = body.sku.trim().to_string();
    let nombre = body.nombre.trim().to_string();
    let descripcion = body.descripcion.trim().to_string();
    let requisitos = norm_opt(body.requisitos);
    let marca_id = body.marca_id;
    let categoria_id = body.categoria_id;
    let tipo_producto_id = body.tipo_producto_id;
    let juego_id = body.juego_id;
    let plataforma_id = body.plataforma_id;
    let region_id = body.region_id;
    let precio_actual = dec(body.precio_actual, "precio_actual")?;
    let precio_anterior = dec_opt(body.precio_anterior, "precio_anterior")?;
    let costo_actual = dec(body.costo_actual, "costo_actual")?;
    let existencia_inicial = body.existencia_inicial.unwrap_or(0);
    let stock_minimo = body.stock_minimo.unwrap_or(3);
    let destacado = body.destacado.unwrap_or(false);
    let imagen_url = norm_opt(body.imagen_url);

    let params: Vec<&dyn ToSql> = vec![
        &sku,
        &nombre,
        &descripcion,
        &requisitos,
        &marca_id,
        &categoria_id,
        &tipo_producto_id,
        &juego_id,
        &plataforma_id,
        &region_id,
        &precio_actual,
        &precio_anterior,
        &costo_actual,
        &existencia_inicial,
        &stock_minimo,
        &destacado,
        &imagen_url,
        &usuario_id,
    ];
    let results = exec_sql(&state, sql, &params).await?;

    let producto = first_row(&results);
    let nuevo_producto_id = find_i64(&results, "nuevo_producto_id")
        .or_else(|| producto.as_ref().map(|p| int(p, "producto_id")))
        .unwrap_or(0);
    Ok((
        StatusCode::CREATED,
        Json(json!({
            "ok": true,
            "producto_id": nuevo_producto_id,
            "producto": producto
        })),
    ))
}

async fn product_update(
    State(state): State<AppState>,
    AdminUser(claims): AdminUser,
    Path(producto_id): Path<i32>,
    Json(body): Json<ProductUpdateBody>,
) -> Result<Json<Value>, AppError> {
    let usuario_id: i32 = claims.sub;
    let sql = "EXEC dbo.sp_actualizar_producto @producto_id = @P1, @nombre = @P2, \
               @descripcion = @P3, @precio_actual = @P4, @precio_anterior = @P5, \
               @costo_actual = @P6, @stock_minimo = @P7, @destacado = @P8, \
               @activo = @P9, @usuario_id = @P10;";

    let nombre = norm_opt(body.nombre);
    let descripcion = norm_opt(body.descripcion);
    let precio_actual = dec_opt(body.precio_actual, "precio_actual")?;
    let precio_anterior = dec_opt(body.precio_anterior, "precio_anterior")?;
    let costo_actual = dec_opt(body.costo_actual, "costo_actual")?;
    let stock_minimo = body.stock_minimo;
    let destacado = body.destacado;
    let activo = body.activo;

    let params: Vec<&dyn ToSql> = vec![
        &producto_id,
        &nombre,
        &descripcion,
        &precio_actual,
        &precio_anterior,
        &costo_actual,
        &stock_minimo,
        &destacado,
        &activo,
        &usuario_id,
    ];
    let results = exec_sql(&state, sql, &params).await?;

    Ok(Json(json!({
        "ok": true,
        "producto_id": producto_id,
        "producto": first_row(&results)
    })))
}

async fn product_delete(
    State(state): State<AppState>,
    AdminUser(claims): AdminUser,
    Path(producto_id): Path<i32>,
) -> Result<Json<Value>, AppError> {
    let usuario_id: i32 = claims.sub;
    let sql = "EXEC dbo.sp_desactivar_producto @producto_id = @P1, @usuario_id = @P2;";
    let results = exec_sql(&state, sql, &[&producto_id, &usuario_id]).await?;
    Ok(Json(json!({
        "ok": true,
        "producto_id": producto_id,
        "producto": first_row(&results)
    })))
}

// ===========================================================================
// CLIENTES — dbo.sp_cliente_listar / dbo.sp_cliente_actualizar
// ===========================================================================

async fn clients_list(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<ClientsQuery>,
) -> Result<Json<Value>, AppError> {
    let sql = "EXEC dbo.sp_cliente_listar @q = @P1, @activo = @P2;";
    let texto = norm_opt(q.q);
    let activo = parse_bool_param(q.activo.as_deref())?;
    let params: Vec<&dyn ToSql> = vec![&texto, &activo];
    let results = exec_sql(&state, sql, &params).await?;

    let clientes = rows_json(results.first().map(|v| v.as_slice()).unwrap_or(&[]));
    Ok(Json(json!({
        "clientes": clientes,
        "total": clientes.len()
    })))
}

async fn client_update(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    Path(cliente_id): Path<i32>,
    Json(body): Json<ClientUpdateBody>,
) -> Result<Json<Value>, AppError> {
    // @nombre_completo es obligatorio en el SP (THROW 50009 si NULL).
    let nombre_completo = norm_opt(body.nombre_completo).ok_or_else(|| {
        AppError::BadRequest(
            "El campo 'nombre_completo' es obligatorio para actualizar un cliente.".to_string(),
        )
    })?;
    let telefono = norm_opt(body.telefono);
    let activo = body.activo;

    let sql = "EXEC dbo.sp_cliente_actualizar @cliente_id = @P1, \
               @nombre_completo = @P2, @telefono = @P3, @activo = @P4;";
    let params: Vec<&dyn ToSql> = vec![&cliente_id, &nombre_completo, &telefono, &activo];
    let results = exec_sql(&state, sql, &params).await?;

    Ok(Json(json!({
        "ok": true,
        "cliente_id": cliente_id,
        "cliente": first_row(&results)
    })))
}

// ===========================================================================
// INVENTARIO — vista crítica, kardex y registro de movimientos
// ===========================================================================

async fn inventory_critical(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
) -> Result<Json<Value>, AppError> {
    let results = exec_sql(
        &state,
        "SELECT * FROM dbo.vw_inventario_critico \
         ORDER BY unidades_faltantes DESC, producto_id;",
        &[],
    )
    .await?;
    let criticos = rows_json(results.first().map(|v| v.as_slice()).unwrap_or(&[]));
    let mut total_faltantes: i64 = 0;
    let mut costo_reposicion = 0.0_f64;
    for c in &criticos {
        if let Some(o) = c.as_object() {
            total_faltantes += int(o, "unidades_faltantes");
            costo_reposicion += num(o, "costo_estimado_reposicion");
        }
    }
    Ok(Json(json!({
        "criticos": criticos,
        "total": criticos.len(),
        "unidades_faltantes_total": total_faltantes,
        "costo_estimado_reposicion": round2(costo_reposicion)
    })))
}

async fn movements_list(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<MovementsQuery>,
) -> Result<Json<Value>, AppError> {
    let sql = "EXEC dbo.sp_listar_movimientos_inventario @producto_id = @P1, \
               @tipo = @P2, @top = @P3;";
    let producto_id = q.producto_id;
    let tipo = norm_opt(q.tipo);
    let top = q.top.unwrap_or(100).clamp(1, 1000);
    let params: Vec<&dyn ToSql> = vec![&producto_id, &tipo, &top];
    let results = exec_sql(&state, sql, &params).await?;

    let movimientos = rows_json(results.first().map(|v| v.as_slice()).unwrap_or(&[]));
    Ok(Json(json!({
        "movimientos": movimientos,
        "total": movimientos.len()
    })))
}

async fn movement_create(
    State(state): State<AppState>,
    AdminUser(claims): AdminUser,
    Json(body): Json<MovementBody>,
) -> Result<(StatusCode, Json<Value>), AppError> {
    let usuario_id: i32 = claims.sub;
    let sql = "EXEC dbo.sp_registrar_movimiento_inventario @producto_id = @P1, \
               @tipo = @P2, @cantidad = @P3, @signo = @P4, @usuario_id = @P5, \
               @motivo = @P6;";
    let producto_id = body.producto_id;
    let tipo = body.tipo.trim().to_string();
    let cantidad = body.cantidad;
    let signo = body.signo;
    let motivo = body.motivo.trim().to_string();
    let params: Vec<&dyn ToSql> = vec![
        &producto_id,
        &tipo,
        &cantidad,
        &signo,
        &usuario_id,
        &motivo,
    ];
    let results = exec_sql(&state, sql, &params).await?;

    Ok((
        StatusCode::CREATED,
        Json(json!({
            "ok": true,
            "producto_id": producto_id,
            "movimiento": first_row(&results)
        })),
    ))
}

// ===========================================================================
// PEDIDOS — dbo.sp_reporte_r10 / sp_obtener_detalle_pedido /
//           sp_cambiar_estado_pedido
// ===========================================================================

async fn orders_list(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<OrdersQuery>,
) -> Result<Json<Value>, AppError> {
    let sql = "EXEC dbo.sp_reporte_r10 @estado = @P1, @desde = @P2, \
               @hasta = @P3, @cliente_id = @P4;";
    let estado = norm_opt(q.estado);
    let desde = parse_date_param(&q.desde, "desde", false)?;
    let hasta = parse_date_param(&q.hasta, "hasta", true)?;
    if let (Some(d), Some(h)) = (desde, hasta) {
        if d > h {
            return Err(AppError::BadRequest(
                "'desde' no puede ser posterior a 'hasta'.".to_string(),
            ));
        }
    }
    let cliente_id = q.cliente_id;
    let params: Vec<&dyn ToSql> = vec![&estado, &desde, &hasta, &cliente_id];
    let results = exec_sql(&state, sql, &params).await?;

    let rows = results.first().map(|v| v.as_slice()).unwrap_or(&[]);
    let (columnas, filas) = resultset_to_table(rows);
    Ok(Json(json!({
        "pedidos": filas.iter().map(|m| Value::Object(m.clone())).collect::<Vec<Value>>(),
        "columnas": columnas,
        "total": filas.len()
    })))
}

async fn order_detail(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    Path(pedido_id): Path<i32>,
) -> Result<Json<Value>, AppError> {
    let results = exec_sql(
        &state,
        "EXEC dbo.sp_obtener_detalle_pedido @pedido_id = @P1;",
        &[&pedido_id],
    )
    .await?;

    let pedido = first_row(&results)
        .ok_or_else(|| AppError::NotFound("El pedido indicado no existe.".to_string()))?;
    let lineas = results.get(1).map(|rs| rows_json(rs)).unwrap_or_default();
    let historial = results.get(2).map(|rs| rows_json(rs)).unwrap_or_default();

    Ok(Json(json!({
        "pedido": pedido,
        "lineas": lineas,
        "historial": historial
    })))
}

async fn order_status(
    State(state): State<AppState>,
    AdminUser(claims): AdminUser,
    Path(pedido_id): Path<i32>,
    Json(body): Json<OrderStatusBody>,
) -> Result<Json<Value>, AppError> {
    let usuario_id: i32 = claims.sub;
    let estado_nuevo = body.estado_nuevo.trim().to_string();
    let observacion = norm_opt(body.observacion);

    let sql = "EXEC dbo.sp_cambiar_estado_pedido @pedido_id = @P1, \
               @estado_nuevo = @P2, @usuario_id = @P3, @observacion = @P4;";
    let params: Vec<&dyn ToSql> = vec![&pedido_id, &estado_nuevo, &usuario_id, &observacion];
    let results = exec_sql(&state, sql, &params).await?;

    Ok(Json(json!({
        "ok": true,
        "pedido_id": pedido_id,
        "estado_nuevo": estado_nuevo,
        "pedido": first_row(&results)
    })))
}

// ===========================================================================
// AUDITORÍA — dbo.sp_auditoria_listar (@tipo: precios|estados|ambas, @top)
// ===========================================================================

async fn audit_list(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<AuditQuery>,
) -> Result<Json<Value>, AppError> {
    let tipo = norm_opt(q.tipo)
        .map(|t| t.to_lowercase())
        .unwrap_or_else(|| "ambas".to_string());
    if !matches!(tipo.as_str(), "precios" | "estados" | "ambas") {
        return Err(AppError::BadRequest(
            "Parámetro 'tipo' inválido: use precios, estados o ambas.".to_string(),
        ));
    }
    let top = q.top.unwrap_or(100).clamp(1, 1000);

    let sql = "EXEC dbo.sp_auditoria_listar @tipo = @P1, @top = @P2;";
    let params: Vec<&dyn ToSql> = vec![&tipo, &top];
    let results = exec_sql(&state, sql, &params).await?;

    let rs0 = results.first().map(|rs| rows_json(rs)).unwrap_or_default();
    let rs1 = results.get(1).map(|rs| rows_json(rs)).unwrap_or_default();

    let (precios, estados) = match tipo.as_str() {
        "precios" => (rs0, Vec::new()),
        "estados" => (Vec::new(), rs0),
        _ => (rs0, rs1),
    };

    Ok(Json(json!({
        "tipo": tipo,
        "precios": precios,
        "estados": estados,
        "total_precios": precios.len(),
        "total_estados": estados.len()
    })))
}
