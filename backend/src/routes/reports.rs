//! VÓRTEX — `routes/reports.rs` (worker `rust-routes-admin` B3)
//!
//! Endpoints analíticos del §2.4 del BACKEND_CONTRACT: `GET /api/reports/r1`
//! … `GET /api/reports/r10` (todos `AdminUser`) + `GET /api/reports/:id/csv`
//! con BOM UTF-8 y `Content-Disposition: attachment`.
//!
//! Reglas duras respetadas:
//!   * CERO SQL dinámico/concatenado: los 10 reportes son `EXEC dbo.sp_reporte_rN`
//!     con parámetros `@P1..@Pn`; el único dinamismo admitido es el NOMBRE de
//!     SP, resuelto con `match` sobre el `id` del path (`r1..r10`), nunca
//!     interpolado desde texto libre.
//!   * Fechas `YYYY-MM-DD` parseadas con `chrono::NaiveDate` → `NaiveDateTime`
//!     ANTES de bindear a Tiberius (los SPs reciben `DATETIME2`).
//!   * Serialización CSV con la crate `csv::Writer` + BOM `\u{FEFF}`.
//!   * `resultset_to_table(&rows)` de `crate::db` para columnas + filas.

use crate::{auth::*, db::*, error::AppError, AppState};

use axum::{
    extract::{Path, Query as AxumQuery, State},
    http::{header, HeaderValue, StatusCode},
    response::{IntoResponse, Response},
    routing::get,
    Json, Router,
};
use chrono::{NaiveDate, NaiveDateTime};
use serde::Deserialize;
use serde_json::{json, Map, Value};
use tiberius::{Row, ToSql};

// ---------------------------------------------------------------------------
// Router
// ---------------------------------------------------------------------------

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/api/reports/r1", get(report_r1))
        .route("/api/reports/r2", get(report_r2))
        .route("/api/reports/r3", get(report_r3))
        .route("/api/reports/r4", get(report_r4))
        .route("/api/reports/r5", get(report_r5))
        .route("/api/reports/r6", get(report_r6))
        .route("/api/reports/r7", get(report_r7))
        .route("/api/reports/r8", get(report_r8))
        .route("/api/reports/r9", get(report_r9))
        .route("/api/reports/r10", get(report_r10))
        .route("/api/reports/:id/csv", get(report_csv))
}

// ---------------------------------------------------------------------------
// Query params (superset: cada endpoint lee lo que su SP admite)
// ---------------------------------------------------------------------------

#[derive(Deserialize, Default)]
struct ReportQuery {
    #[serde(default)]
    anio: Option<i32>,
    #[serde(default)]
    top: Option<i32>,
    #[serde(default)]
    pedidos_minimos: Option<i32>,
    #[serde(default)]
    agrupar_por: Option<String>,
    #[serde(default)]
    desde: Option<String>,
    #[serde(default)]
    hasta: Option<String>,
    #[serde(default)]
    estado: Option<String>,
    #[serde(default)]
    cliente_id: Option<i32>,
    /// Sólo para R5 en CSV: `unidades` (default) | `ingresos`.
    #[serde(default)]
    modo: Option<String>,
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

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

fn norm_opt(s: Option<String>) -> Option<String> {
    s.map(|v| v.trim().to_string()).filter(|v| !v.is_empty())
}

/// `YYYY-MM-DD` → `NaiveDateTime`. `end_of_day` genera 23:59:59 para que el
/// rango `desde..hasta` incluya el día completo aunque la columna sea
/// `DATETIME2` con fracciones de segundo.
fn parse_date(
    raw: &Option<String>,
    campo: &str,
    end_of_day: bool,
) -> Result<Option<NaiveDateTime>, AppError> {
    let texto = match norm_opt(raw.clone()) {
        Some(s) => s,
        None => return Ok(None),
    };
    let fecha = NaiveDate::parse_from_str(&texto, "%Y-%m-%d").map_err(|_| {
        AppError::BadRequest(format!(
            "Parámetro '{campo}' inválido: se espera YYYY-MM-DD (recibido '{texto}')."
        ))
    })?;
    let dt = if end_of_day {
        fecha.and_hms_opt(23, 59, 59)
    } else {
        fecha.and_hms_opt(0, 0, 0)
    }
    .ok_or_else(|| AppError::BadRequest(format!("Fecha inválida en '{campo}': {texto}")))?;
    Ok(Some(dt))
}

fn parse_rango(
    q: &ReportQuery,
) -> Result<(Option<NaiveDateTime>, Option<NaiveDateTime>), AppError> {
    let desde = parse_date(&q.desde, "desde", false)?;
    let hasta = parse_date(&q.hasta, "hasta", true)?;
    if let (Some(d), Some(h)) = (desde, hasta) {
        if d > h {
            return Err(AppError::BadRequest(
                "'desde' no puede ser posterior a 'hasta'.".to_string(),
            ));
        }
    }
    Ok((desde, hasta))
}

fn agrupar_por(q: &ReportQuery) -> String {
    match norm_opt(q.agrupar_por.clone())
        .map(|v| v.to_lowercase())
        .as_deref()
    {
        Some("categoria") | Some("categoría") => "categoria".to_string(),
        _ => "producto".to_string(),
    }
}

/// Ejecuta un SP de reporte y devuelve `(columnas, filas)` del PRIMER resultset.
///
/// La sentencia llega ESCRITA COMPLETA desde el handler (sin `format!` ni
/// interpolación alguna): cada reporte tiene su SQL literal como constante, de
/// modo que jamás se construye texto SQL a partir de datos.
async fn run_report(
    state: &AppState,
    sql: &'static str,
    params: &[&dyn ToSql],
) -> Result<(Vec<String>, Vec<Map<String, Value>>), AppError> {
    let results = exec_sql(state, sql, params).await?;
    let rows = results.first().map(|v| v.as_slice()).unwrap_or(&[]);
    Ok(resultset_to_table(rows))
}

fn tabla_json(columnas: &[String], filas: &[Map<String, Value>]) -> Value {
    json!({
        "columnas": columnas,
        "filas": filas.iter().map(|m| Value::Object(m.clone())).collect::<Vec<Value>>(),
        "total": filas.len()
    })
}

// ---------------------------------------------------------------------------
// R1 — Top N clientes (@anio, @top, @pedidos_minimos)
// ---------------------------------------------------------------------------

async fn report_r1(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<ReportQuery>,
) -> Result<Json<Value>, AppError> {
    let anio = q.anio;
    let top = q.top.unwrap_or(5).clamp(1, 1000);
    let pedidos_minimos = q.pedidos_minimos.unwrap_or(1).max(1);
    let params: Vec<&dyn ToSql> = vec![&anio, &top, &pedidos_minimos];
    let (columnas, filas) = run_report(&state, "EXEC dbo.sp_reporte_r1 @anio = @P1, @top = @P2, @pedidos_minimos = @P3;", &params).await?;
    let mut out = tabla_json(&columnas, &filas);
    out["reporte"] = json!("r1");
    Ok(Json(out))
}

// ---------------------------------------------------------------------------
// R2 — Matriz cliente × categoría (@anio)
// ---------------------------------------------------------------------------

async fn report_r2(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<ReportQuery>,
) -> Result<Json<Value>, AppError> {
    let anio = q.anio;
    let params: Vec<&dyn ToSql> = vec![&anio];
    let (columnas, filas) = run_report(&state, "EXEC dbo.sp_reporte_r2 @anio = @P1;", &params).await?;
    let mut out = tabla_json(&columnas, &filas);
    out["reporte"] = json!("r2");
    Ok(Json(out))
}

// ---------------------------------------------------------------------------
// R3 — Ventas mensuales por marca (@anio, default 2026)
// ---------------------------------------------------------------------------

async fn report_r3(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<ReportQuery>,
) -> Result<Json<Value>, AppError> {
    let anio = q.anio.unwrap_or(2026);
    let params: Vec<&dyn ToSql> = vec![&anio];
    let (columnas, filas) = run_report(&state, "EXEC dbo.sp_reporte_r3 @anio = @P1;", &params).await?;
    let mut out = tabla_json(&columnas, &filas);
    out["reporte"] = json!("r3");
    out["anio"] = json!(anio);
    Ok(Json(out))
}

// ---------------------------------------------------------------------------
// R4 — Evolución mensual (@anio, default 2026)
// ---------------------------------------------------------------------------

async fn report_r4(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<ReportQuery>,
) -> Result<Json<Value>, AppError> {
    let anio = q.anio.unwrap_or(2026);
    let params: Vec<&dyn ToSql> = vec![&anio];
    let (columnas, filas) = run_report(&state, "EXEC dbo.sp_reporte_r4 @anio = @P1;", &params).await?;
    let mut out = tabla_json(&columnas, &filas);
    out["reporte"] = json!("r4");
    out["anio"] = json!(anio);
    Ok(Json(out))
}

// ---------------------------------------------------------------------------
// R5 — Top 10 por unidades + Top 10 por ingresos (DOS resultsets)
// ---------------------------------------------------------------------------

async fn report_r5(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<ReportQuery>,
) -> Result<Json<Value>, AppError> {
    let anio = q.anio;
    let params: Vec<&dyn ToSql> = vec![&anio];
    let sql = "EXEC dbo.sp_reporte_r5 @anio = @P1;";
    let results = exec_sql(&state, sql, &params).await?;

    let rs_unidades = results.first().map(|v| v.as_slice()).unwrap_or(&[]);
    let rs_ingresos = results.get(1).map(|v| v.as_slice()).unwrap_or(&[]);
    let (col_u, fil_u) = resultset_to_table(rs_unidades);
    let (col_i, fil_i) = resultset_to_table(rs_ingresos);

    Ok(Json(json!({
        "reporte": "r5",
        "anio": anio,
        "por_unidades": {
            "columnas": col_u,
            "filas": fil_u.iter().map(|m| Value::Object(m.clone())).collect::<Vec<Value>>(),
            "total": fil_u.len()
        },
        "por_ingresos": {
            "columnas": col_i,
            "filas": fil_i.iter().map(|m| Value::Object(m.clone())).collect::<Vec<Value>>(),
            "total": fil_i.len()
        }
    })))
}

// ---------------------------------------------------------------------------
// R6 — Inventario crítico (sin parámetros)
// ---------------------------------------------------------------------------

async fn report_r6(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
) -> Result<Json<Value>, AppError> {
    let (columnas, filas) = run_report(&state, "EXEC dbo.sp_reporte_r6;", &[]).await?;
    let mut out = tabla_json(&columnas, &filas);
    out["reporte"] = json!("r6");
    Ok(Json(out))
}

// ---------------------------------------------------------------------------
// R7 — Rentabilidad (@agrupar_por, @anio)
// ---------------------------------------------------------------------------

async fn report_r7(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<ReportQuery>,
) -> Result<Json<Value>, AppError> {
    let agrupacion = agrupar_por(&q);
    let anio = q.anio;
    let params: Vec<&dyn ToSql> = vec![&agrupacion, &anio];
    let (columnas, filas) = run_report(&state, "EXEC dbo.sp_reporte_r7 @agrupar_por = @P1, @anio = @P2;", &params).await?;
    let mut out = tabla_json(&columnas, &filas);
    out["reporte"] = json!("r7");
    out["agrupar_por"] = json!(agrupacion);
    Ok(Json(out))
}

// ---------------------------------------------------------------------------
// R8 — Clientes sin compras (@desde, @hasta)
// ---------------------------------------------------------------------------

async fn report_r8(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<ReportQuery>,
) -> Result<Json<Value>, AppError> {
    let (desde, hasta) = parse_rango(&q)?;
    let params: Vec<&dyn ToSql> = vec![&desde, &hasta];
    let (columnas, filas) = run_report(&state, "EXEC dbo.sp_reporte_r8 @desde = @P1, @hasta = @P2;", &params).await?;
    let mut out = tabla_json(&columnas, &filas);
    out["reporte"] = json!("r8");
    Ok(Json(out))
}

// ---------------------------------------------------------------------------
// R9 — Comparación temporal mensual (@anio, default 2026)
// ---------------------------------------------------------------------------

async fn report_r9(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<ReportQuery>,
) -> Result<Json<Value>, AppError> {
    let anio = q.anio.unwrap_or(2026);
    let params: Vec<&dyn ToSql> = vec![&anio];
    let (columnas, filas) = run_report(&state, "EXEC dbo.sp_reporte_r9 @anio = @P1;", &params).await?;
    let mut out = tabla_json(&columnas, &filas);
    out["reporte"] = json!("r9");
    out["anio"] = json!(anio);
    Ok(Json(out))
}

// ---------------------------------------------------------------------------
// R10 — Resumen parametrizado de pedidos (@estado, @desde, @hasta, @cliente_id)
// ---------------------------------------------------------------------------

async fn report_r10(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    AxumQuery(q): AxumQuery<ReportQuery>,
) -> Result<Json<Value>, AppError> {
    let (desde, hasta) = parse_rango(&q)?;
    let estado = norm_opt(q.estado.clone());
    let cliente_id = q.cliente_id;
    let params: Vec<&dyn ToSql> = vec![&estado, &desde, &hasta, &cliente_id];
    let (columnas, filas) = run_report(&state, "EXEC dbo.sp_reporte_r10 @estado = @P1, @desde = @P2, @hasta = @P3, @cliente_id = @P4;", &params).await?;
    let mut out = tabla_json(&columnas, &filas);
    out["reporte"] = json!("r10");
    Ok(Json(out))
}

// ===========================================================================
// GET /api/reports/:id/csv — CSV con BOM UTF-8 (id ∈ r1..r10)
// ===========================================================================

async fn report_csv(
    State(state): State<AppState>,
    AdminUser(_claims): AdminUser,
    Path(id): Path<String>,
    AxumQuery(q): AxumQuery<ReportQuery>,
) -> Result<Response, AppError> {
    let id = id.trim().to_ascii_lowercase();
    if !matches!(
        id.as_str(),
        "r1" | "r2" | "r3" | "r4" | "r5" | "r6" | "r7" | "r8" | "r9" | "r10"
    ) {
        return Err(AppError::NotFound(format!(
            "Reporte '{id}' inexistente: use r1..r10."
        )));
    }

    let (columnas, filas) = csv_dataset(&state, &id, &q).await?;

    // csv::Writer sobre memoria + BOM UTF-8 al frente.
    let mut wtr = csv::Writer::from_writer(Vec::<u8>::new());
    wtr.write_record(columnas.iter())
        .map_err(|e| AppError::Internal(format!("No se pudo escribir la cabecera CSV: {e}")))?;
    for fila in &filas {
        let registro: Vec<String> = columnas.iter().map(|c| csv_cell(fila.get(c))).collect();
        wtr.write_record(registro.iter())
            .map_err(|e| AppError::Internal(format!("No se pudo escribir una fila CSV: {e}")))?;
    }
    let cuerpo = wtr
        .into_inner()
        .map_err(|e| AppError::Internal(format!("No se pudo cerrar el CSV: {e}")))?;

    let mut bytes: Vec<u8> = Vec::with_capacity(cuerpo.len() + 3);
    bytes.extend_from_slice("\u{FEFF}".as_bytes());
    bytes.extend_from_slice(&cuerpo);

    let disposition = format!("attachment; filename=\"vortex_reporte_{id}.csv\"");
    let headers = [
        (
            header::CONTENT_TYPE,
            HeaderValue::from_static("text/csv; charset=utf-8"),
        ),
        (
            header::CONTENT_DISPOSITION,
            HeaderValue::from_str(&disposition)
                .map_err(|_| AppError::Internal("Filename CSV inválido.".to_string()))?,
        ),
        (
            header::CACHE_CONTROL,
            HeaderValue::from_static("no-store"),
        ),
    ];

    Ok((StatusCode::OK, headers, bytes).into_response())
}

/// Ejecuta el reporte pedido y devuelve `(columnas, filas)` serializables.
async fn csv_dataset(
    state: &AppState,
    id: &str,
    q: &ReportQuery,
) -> Result<(Vec<String>, Vec<Map<String, Value>>), AppError> {
    match id {
        "r1" => {
            let anio = q.anio;
            let top = q.top.unwrap_or(5).clamp(1, 1000);
            let minimos = q.pedidos_minimos.unwrap_or(1).max(1);
            let params: Vec<&dyn ToSql> = vec![&anio, &top, &minimos];
            run_report(state, "EXEC dbo.sp_reporte_r1 @anio = @P1, @top = @P2, @pedidos_minimos = @P3;", &params).await
        }
        "r2" => {
            let anio = q.anio;
            let params: Vec<&dyn ToSql> = vec![&anio];
            run_report(state, "EXEC dbo.sp_reporte_r2 @anio = @P1;", &params).await
        }
        "r3" => {
            let anio = q.anio.unwrap_or(2026);
            let params: Vec<&dyn ToSql> = vec![&anio];
            run_report(state, "EXEC dbo.sp_reporte_r3 @anio = @P1;", &params).await
        }
        "r4" => {
            let anio = q.anio.unwrap_or(2026);
            let params: Vec<&dyn ToSql> = vec![&anio];
            run_report(state, "EXEC dbo.sp_reporte_r4 @anio = @P1;", &params).await
        }
        "r5" => {
            // Dos resultsets; el CSV exporta uno según `?modo=unidades|ingresos`.
            let modo = norm_opt(q.modo.clone())
                .map(|m| m.to_lowercase())
                .unwrap_or_else(|| "unidades".to_string());
            let indice = match modo.as_str() {
                "ingresos" => 1usize,
                "unidades" => 0usize,
                _ => {
                    return Err(AppError::BadRequest(format!(
                        "Parámetro 'modo' inválido: '{modo}'. Use unidades o ingresos."
                    )))
                }
            };
            let anio = q.anio;
            let params: Vec<&dyn ToSql> = vec![&anio];
            let results = exec_sql(state, "EXEC dbo.sp_reporte_r5 @anio = @P1;", &params).await?;
            let rows = results.get(indice).map(|v| v.as_slice()).unwrap_or(&[]);
            Ok(resultset_to_table(rows))
        }
        "r6" => run_report(state, "EXEC dbo.sp_reporte_r6;", &[]).await,
        "r7" => {
            let agrupacion = agrupar_por(q);
            let anio = q.anio;
            let params: Vec<&dyn ToSql> = vec![&agrupacion, &anio];
            run_report(state, "EXEC dbo.sp_reporte_r7 @agrupar_por = @P1, @anio = @P2;", &params).await
        }
        "r8" => {
            let (desde, hasta) = parse_rango(q)?;
            let params: Vec<&dyn ToSql> = vec![&desde, &hasta];
            run_report(state, "EXEC dbo.sp_reporte_r8 @desde = @P1, @hasta = @P2;", &params).await
        }
        "r9" => {
            let anio = q.anio.unwrap_or(2026);
            let params: Vec<&dyn ToSql> = vec![&anio];
            run_report(state, "EXEC dbo.sp_reporte_r9 @anio = @P1;", &params).await
        }
        "r10" => {
            let estado = norm_opt(q.estado.clone());
            let (desde, hasta) = parse_rango(q)?;
            let cliente_id = q.cliente_id;
            let params: Vec<&dyn ToSql> = vec![&estado, &desde, &hasta, &cliente_id];
            run_report(state, "EXEC dbo.sp_reporte_r10 @estado = @P1, @desde = @P2, @hasta = @P3, @cliente_id = @P4;", &params).await
        }
        _ => Err(AppError::NotFound(format!(
            "Reporte '{id}' inexistente: use r1..r10."
        ))),
    }
}

/// Aplana un valor JSON a una celda CSV (NULL → vacío, números sin comillas
/// innecesarias, arrays/objetos como JSON compacto).
fn csv_cell(v: Option<&Value>) -> String {
    match v {
        None | Some(Value::Null) => String::new(),
        Some(Value::String(s)) => s.clone(),
        Some(Value::Bool(b)) => b.to_string(),
        Some(Value::Number(n)) => n.to_string(),
        Some(other) => other.to_string(),
    }
}
