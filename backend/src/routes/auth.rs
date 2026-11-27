//! VÓRTEX — `routes/auth.rs` (worker `rust-routes-shop` B2)
//!
//! Endpoints de §2.1 del BACKEND_CONTRACT: registro, login, logout, perfil,
//! direcciones, pedidos del cliente, comprobante imprimible y biblioteca
//! digital. Regla dura: CERO SQL concatenado y CERO acceso directo a tablas
//! base — 100 % `EXEC dbo.sp_...` con `@P1..@Pn` tipados vía
//! `tiberius::Query::new(...).bind(...)`.
//!
//! Nota de compatibilidad Tiberius 0.12: `Query::bind` consume `IntoSql` por
//! VALOR (`String`, `Option<String>`, `i32`, `Option<i32>`, `bool`, `u8`, ...),
//! por eso los strings obligatorios se bindean por referencia (`&String`) y los
//! opcionales con `.as_deref()`; los primitivos (Copy) se bindean por valor.

use crate::{auth::*, db::*, error::AppError, AppState};

use axum::{
    extract::{Path, State},
    http::{header, HeaderValue, StatusCode},
    response::{Html, IntoResponse, Response},
    routing::{get, post, put},
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Map, Value};
use tiberius::Row;

// ---------------------------------------------------------------------------
// Router
// ---------------------------------------------------------------------------

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/api/auth/register", post(register))
        .route("/api/auth/login", post(login))
        .route("/api/auth/logout", post(logout))
        .route("/api/auth/me", get(me_get).put(me_put))
        .route(
            "/api/auth/addresses",
            get(addresses_list).post(addresses_create),
        )
        .route(
            "/api/auth/addresses/:id",
            put(addresses_update).delete(addresses_delete),
        )
        .route("/api/account/orders", get(orders_list))
        .route("/api/account/orders/:id", get(order_detail))
        .route("/api/account/orders/:id/print", get(order_print))
        .route("/api/account/library", get(library))
}

// ---------------------------------------------------------------------------
// Structs de request locales (regla de acoplamiento §1.3)
// ---------------------------------------------------------------------------

#[derive(Deserialize)]
struct RegisterBody {
    correo: String,
    password: String,
    nombre_completo: String,
    #[serde(default)]
    telefono: Option<String>,
}

#[derive(Deserialize)]
struct LoginBody {
    correo: String,
    password: String,
}

#[derive(Deserialize)]
struct ProfileBody {
    nombre_completo: String,
    #[serde(default)]
    telefono: Option<String>,
}

#[derive(Deserialize)]
struct AddressBody {
    #[serde(default)]
    etiqueta: Option<String>,
    provincia: String,
    canton: String,
    detalle: String,
    zona_envio_id: i32,
    #[serde(default)]
    es_principal: Option<bool>,
}

#[derive(Deserialize)]
struct AddressUpdateBody {
    #[serde(default)]
    etiqueta: Option<String>,
    #[serde(default)]
    provincia: Option<String>,
    #[serde(default)]
    canton: Option<String>,
    #[serde(default)]
    detalle: Option<String>,
    #[serde(default)]
    zona_envio_id: Option<i32>,
    #[serde(default)]
    es_principal: Option<bool>,
}

// ---------------------------------------------------------------------------
// Helpers locales de ejecución de SPs
// ---------------------------------------------------------------------------

/// Ejecuta un `tiberius::Query` (SP parametrizado @P1..@Pn) y devuelve TODOS
/// los resultsets (`stream.into_results()`), para no perder ningún SELECT
/// intermedio del procedimiento (contrato §1.3 "Regla de oro Tiberius").
async fn sp_exec(
    state: &AppState,
    query: tiberius::Query<'_>,
) -> Result<Vec<Vec<Row>>, AppError> {
    let mut conn = state.pool.get().await.map_err(|e| {
        AppError::Internal(format!("No se pudo obtener conexión del pool: {e}"))
    })?;
    let stream = query.query(&mut conn).await?;
    let results = stream.into_results().await?;
    Ok(results)
}

fn rows_to_json(rows: &[Row]) -> Vec<Value> {
    rows.iter()
        .map(|r| Value::Object(row_to_json(r)))
        .collect()
}

/// Exige que el JWT pertenezca a un CLIENTE (los ADMIN no tienen fila en
/// `dbo.Cliente`, por lo que perfil/direcciones/biblioteca no aplican).
fn require_cliente(claims: &Claims) -> Result<i32, AppError> {
    claims.cliente_id.ok_or_else(|| {
        AppError::Forbidden(
            "La operación requiere una cuenta de cliente (no administrativa).".to_string(),
        )
    })
}

fn norm_opt(s: Option<String>) -> Option<String> {
    s.map(|v| v.trim().to_string())
        .filter(|v| !v.is_empty())
}

/// Convierte un Map JSON en `Value::Object` (atajo de tipado).
fn obj(m: Map<String, Value>) -> Value {
    Value::Object(m)
}

/// Respuesta con sesión: agrega `Set-Cookie: vortex_token=...` sobre la
/// respuesta JSON estándar.
fn with_session_cookie(status: StatusCode, token: &str, body: Value) -> Result<Response, AppError> {
    let cookie = build_auth_cookie(token);
    let mut response = (status, Json(body)).into_response();
    let value = HeaderValue::from_str(&cookie)
        .map_err(|_| AppError::Internal("La cookie de sesión generó un header inválido.".to_string()))?;
    response.headers_mut().insert(header::SET_COOKIE, value);
    Ok(response)
}

fn claims_exp() -> usize {
    chrono::Utc::now().timestamp() as usize + 24 * 60 * 60
}

/// User JSON canónico para register/login/PUT me (§2.1).
fn user_json(
    usuario_id: i32,
    cliente_id: Option<i32>,
    correo: &str,
    nombre_completo: &str,
    telefono: Option<&str>,
    rol: &str,
) -> Value {
    json!({
        "usuario_id": usuario_id,
        "cliente_id": cliente_id,
        "correo": correo,
        "nombre_completo": nombre_completo,
        "telefono": telefono,
        "rol": rol,
    })
}

// ---------------------------------------------------------------------------
// Detalle de pedido (usado por /orders/:id y /orders/:id/print)
// ---------------------------------------------------------------------------

struct DetallePedido {
    pedido: Map<String, Value>,
    lineas: Vec<Map<String, Value>>,
    historial: Vec<Map<String, Value>>,
}

/// `sp_obtener_detalle_pedido` devuelve 3 resultsets en orden EXACTO:
/// 1) encabezado, 2) líneas + códigos digitales, 3) historial de estados.
///
/// Los códigos protegidos se enmascaran salvo pedido Enviado/Entregado con
/// código en estado `Entregado` (revelación biblioteca digital §2.1).
async fn cargar_detalle_pedido(
    state: &AppState,
    pedido_id: i32,
) -> Result<DetallePedido, AppError> {
    let sql = "EXEC dbo.sp_obtener_detalle_pedido @pedido_id = @P1;";
    let mut q = tiberius::Query::new(sql);
    q.bind(pedido_id);
    let results = sp_exec(state, q).await?;

    let pedido_row = results
        .first()
        .and_then(|rs| rs.first())
        .ok_or_else(|| AppError::NotFound("El pedido indicado no existe.".to_string()))?;

    let estado = row_str(pedido_row, "estado_actual");
    let revelar = estado == "Enviado" || estado == "Entregado";

    let mut lineas = Vec::new();
    if let Some(rs) = results.get(1) {
        for r in rs {
            let mut linea = row_to_json(r);
            let codigo_visible =
                revelar && row_opt_str(r, "estado_codigo").as_deref() == Some("Entregado");
            if !codigo_visible {
                linea.insert("codigo_protegido".to_string(), Value::Null);
            }
            lineas.push(linea);
        }
    }

    let historial = results
        .get(2)
        .map(|rs| rs.iter().map(row_to_json).collect())
        .unwrap_or_default();

    Ok(DetallePedido {
        pedido: row_to_json(pedido_row),
        lineas,
        historial,
    })
}

/// Verifica que el pedido pertenezca al cliente del JWT (o sea ADMIN).
/// Devuelve 403 Forbidden si no, respetando el contrato §2.1.
fn verificar_propiedad(claims: &Claims, pedido: &Map<String, Value>) -> Result<(), AppError> {
    if claims.rol == "ADMIN" {
        return Ok(());
    }
    let dueno = pedido
        .get("cliente_id")
        .and_then(Value::as_i64)
        .map(|v| v as i32);
    if claims.cliente_id.is_some() && dueno == claims.cliente_id {
        return Ok(());
    }
    Err(AppError::Forbidden(
        "El pedido no pertenece a la cuenta autenticada.".to_string(),
    ))
}

// ---------------------------------------------------------------------------
// POST /api/auth/register — sp_registrar_cliente (2 OUTPUT)
// ---------------------------------------------------------------------------

async fn register(
    State(state): State<AppState>,
    Json(body): Json<RegisterBody>,
) -> Result<Response, AppError> {
    let correo = body.correo.trim().to_string();
    let nombre = body.nombre_completo.trim().to_string();
    let password = body.password.trim().to_string();

    if correo.is_empty() {
        return Err(AppError::BadRequest("El correo es obligatorio.".to_string()));
    }
    if nombre.is_empty() {
        return Err(AppError::BadRequest(
            "El nombre completo es obligatorio.".to_string(),
        ));
    }
    if password.is_empty() {
        return Err(AppError::BadRequest("La contraseña es obligatoria.".to_string()));
    }

    let hash = hash_password(&password)?;
    let telefono = norm_opt(body.telefono);

    // @nuevo_cliente_id y @nuevo_usuario_id OUTPUT → SELECT final con ambos.
    let sql = "DECLARE @cid INT, @uid INT; \
               EXEC dbo.sp_registrar_cliente \
                    @correo = @P1, @password_hash = @P2, @nombre_completo = @P3, \
                    @telefono = @P4, \
                    @nuevo_cliente_id = @cid OUTPUT, @nuevo_usuario_id = @uid OUTPUT; \
               SELECT @cid AS nuevo_cliente_id, @uid AS nuevo_usuario_id;";

    let mut q = tiberius::Query::new(sql);
    q.bind(&correo);
    q.bind(&hash);
    q.bind(&nombre);
    q.bind(telefono.as_deref());

    let results = sp_exec(&state, q).await?;

    // Resultset 1: la fila cliente/usuario que devuelve el propio SP.
    let row = results
        .first()
        .and_then(|rs| rs.first())
        .ok_or_else(|| {
            AppError::Internal("sp_registrar_cliente no devolvió datos del cliente.".to_string())
        })?;

    let usuario_id = row_i32(row, "usuario_id");
    let cliente_id = row_opt_i32(row, "cliente_id");
    let correo_db = row_str(row, "correo");
    let nombre_db = row_str(row, "nombre_completo");
    let telefono_db = row_opt_str(row, "telefono");

    let claims = Claims {
        sub: usuario_id,
        cliente_id,
        correo: correo_db.clone(),
        rol: "CLIENTE".to_string(),
        exp: claims_exp(),
    };
    let token = create_token(&claims, &state.config.jwt_secret)?;

    let user = user_json(
        usuario_id,
        cliente_id,
        &correo_db,
        &nombre_db,
        telefono_db.as_deref(),
        "CLIENTE",
    );

    with_session_cookie(
        StatusCode::CREATED,
        &token,
        json!({ "token": token, "user": user }),
    )
}

// ---------------------------------------------------------------------------
// POST /api/auth/login — sp_usuario_obtener_por_correo (@correo)
// ---------------------------------------------------------------------------

async fn login(
    State(state): State<AppState>,
    Json(body): Json<LoginBody>,
) -> Result<Response, AppError> {
    let correo = body.correo.trim().to_string();
    if correo.is_empty() {
        return Err(AppError::BadRequest("El correo es obligatorio.".to_string()));
    }

    let sql = "EXEC dbo.sp_usuario_obtener_por_correo @correo = @P1, @usuario_id = @P2;";
    let mut q = tiberius::Query::new(sql);
    q.bind(&correo);
    let none_usuario_id: Option<i32> = None;
    q.bind(none_usuario_id);

    let results = sp_exec(&state, q).await?;

    let row = results
        .first()
        .and_then(|rs| rs.first())
        .ok_or_else(|| AppError::Unauthorized("Credenciales inválidas.".to_string()))?;

    if !row_bool(row, "activo") {
        return Err(AppError::Unauthorized(
            "La cuenta está desactivada. Contacte al administrador.".to_string(),
        ));
    }

    let stored_hash = row_str(row, "password_hash");
    if !verify_password(&body.password, &stored_hash) {
        return Err(AppError::Unauthorized("Credenciales inválidas.".to_string()));
    }

    let usuario_id = row_i32(row, "usuario_id");
    let cliente_id = row_opt_i32(row, "cliente_id");
    let rol = row_str(row, "rol");
    let nombre = row_opt_str(row, "nombre_completo").unwrap_or_default();
    let telefono = row_opt_str(row, "telefono");

    let claims = Claims {
        sub: usuario_id,
        cliente_id,
        correo: correo.clone(),
        rol: rol.clone(),
        exp: claims_exp(),
    };
    let token = create_token(&claims, &state.config.jwt_secret)?;

    let user = user_json(
        usuario_id,
        cliente_id,
        &correo,
        &nombre,
        telefono.as_deref(),
        &rol,
    );

    with_session_cookie(StatusCode::OK, &token, json!({ "token": token, "user": user }))
}

// ---------------------------------------------------------------------------
// POST /api/auth/logout — limpia cookie
// ---------------------------------------------------------------------------

async fn logout() -> Result<Response, AppError> {
    let mut response = (StatusCode::OK, Json(json!({ "ok": true }))).into_response();
    let value = HeaderValue::from_str(&build_clear_cookie())
        .map_err(|_| AppError::Internal("No se pudo construir la cookie de cierre de sesión.".to_string()))?;
    response.headers_mut().insert(header::SET_COOKIE, value);
    Ok(response)
}

// ---------------------------------------------------------------------------
// GET /api/auth/me — sp_usuario_obtener_por_correo (@usuario_id) + direcciones
// ---------------------------------------------------------------------------

async fn me_get(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
) -> Result<Json<Value>, AppError> {
    let sql = "EXEC dbo.sp_usuario_obtener_por_correo @correo = @P1, @usuario_id = @P2;";
    let mut q = tiberius::Query::new(sql);
    let none_correo: Option<String> = None;
    let usuario_id = claims.sub;
    q.bind(none_correo.as_deref());
    q.bind(usuario_id);

    let results = sp_exec(&state, q).await?;

    let row = results
        .first()
        .and_then(|rs| rs.first())
        .ok_or_else(|| AppError::Unauthorized("El usuario de la sesión ya no existe.".to_string()))?;

    let user = user_json(
        row_i32(row, "usuario_id"),
        row_opt_i32(row, "cliente_id"),
        &row_str(row, "correo"),
        &row_opt_str(row, "nombre_completo").unwrap_or_default(),
        row_opt_str(row, "telefono").as_deref(),
        &row_str(row, "rol"),
    );

    // Direcciones solo si el usuario tiene fila en dbo.Cliente.
    let mut direcciones: Vec<Value> = Vec::new();
    if let Some(cliente_id) = claims.cliente_id {
        let sql = "EXEC dbo.sp_listar_direcciones @cliente_id = @P1;";
        let mut q = tiberius::Query::new(sql);
        q.bind(cliente_id);
        let results = sp_exec(&state, q).await?;
        if let Some(rs) = results.first() {
            direcciones = rows_to_json(rs);
        }
    }

    Ok(Json(json!({ "user": user, "direcciones": direcciones })))
}

// ---------------------------------------------------------------------------
// PUT /api/auth/me — sp_cliente_actualizar
// ---------------------------------------------------------------------------

async fn me_put(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Json(body): Json<ProfileBody>,
) -> Result<Json<Value>, AppError> {
    let cliente_id = require_cliente(&claims)?;
    let nombre = body.nombre_completo.trim().to_string();
    if nombre.is_empty() {
        return Err(AppError::BadRequest(
            "El nombre completo es obligatorio.".to_string(),
        ));
    }
    let telefono = norm_opt(body.telefono);

    let sql = "EXEC dbo.sp_cliente_actualizar \
               @cliente_id = @P1, @nombre_completo = @P2, @telefono = @P3, @activo = @P4;";
    let mut q = tiberius::Query::new(sql);
    q.bind(cliente_id);
    q.bind(&nombre);
    q.bind(telefono.as_deref());
    q.bind(true);

    let results = sp_exec(&state, q).await?;

    let row = results
        .first()
        .and_then(|rs| rs.first())
        .ok_or_else(|| {
            AppError::Internal(
                "sp_cliente_actualizar no devolvió la fila actualizada.".to_string(),
            )
        })?;

    let user = user_json(
        row_i32(row, "usuario_id"),
        Some(row_i32(row, "cliente_id")),
        &row_str(row, "correo"),
        &row_str(row, "nombre_completo"),
        row_opt_str(row, "telefono").as_deref(),
        &claims.rol,
    );

    Ok(Json(json!({ "user": user })))
}

// ---------------------------------------------------------------------------
// GET /api/auth/addresses — sp_listar_direcciones
// ---------------------------------------------------------------------------

async fn addresses_list(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
) -> Result<Json<Value>, AppError> {
    let cliente_id = require_cliente(&claims)?;
    let sql = "EXEC dbo.sp_listar_direcciones @cliente_id = @P1;";
    let mut q = tiberius::Query::new(sql);
    q.bind(cliente_id);
    let results = sp_exec(&state, q).await?;
    let direcciones = results.first().map(|rs| rows_to_json(rs)).unwrap_or_default();
    Ok(Json(json!({ "direcciones": direcciones })))
}

// ---------------------------------------------------------------------------
// POST /api/auth/addresses — sp_direccion_crear (@nueva_direccion_id OUTPUT)
// ---------------------------------------------------------------------------

async fn addresses_create(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Json(body): Json<AddressBody>,
) -> Result<Response, AppError> {
    let cliente_id = require_cliente(&claims)?;

    let provincia = body.provincia.trim().to_string();
    let canton = body.canton.trim().to_string();
    let detalle = body.detalle.trim().to_string();
    if provincia.is_empty() || canton.is_empty() || detalle.is_empty() {
        return Err(AppError::BadRequest(
            "Provincia, cantón y detalle de la dirección son obligatorios.".to_string(),
        ));
    }
    if body.zona_envio_id <= 0 {
        return Err(AppError::BadRequest(
            "zona_envio_id es obligatorio (entero > 0).".to_string(),
        ));
    }

    let etiqueta = norm_opt(body.etiqueta);
    let es_principal = body.es_principal.unwrap_or(false);

    let sql = "DECLARE @out INT; \
               EXEC dbo.sp_direccion_crear \
                    @cliente_id = @P1, @etiqueta = @P2, @provincia = @P3, @canton = @P4, \
                    @detalle = @P5, @zona_envio_id = @P6, @es_principal = @P7, \
                    @nueva_direccion_id = @out OUTPUT; \
               SELECT @out AS nueva_direccion_id;";

    let mut q = tiberius::Query::new(sql);
    q.bind(cliente_id);
    q.bind(etiqueta.as_deref());
    q.bind(&provincia);
    q.bind(&canton);
    q.bind(&detalle);
    q.bind(body.zona_envio_id);
    q.bind(es_principal);

    let results = sp_exec(&state, q).await?;

    // Resultset 1: la fila de la dirección que devuelve el propio SP.
    let row = results
        .first()
        .and_then(|rs| rs.first())
        .ok_or_else(|| {
            AppError::Internal("sp_direccion_crear no devolvió la dirección creada.".to_string())
        })?;

    Ok((StatusCode::CREATED, Json(obj(row_to_json(row)))).into_response())
}

// ---------------------------------------------------------------------------
// PUT /api/auth/addresses/:id — sp_direccion_gestionar ACTUALIZAR
// ---------------------------------------------------------------------------

async fn addresses_update(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Path(id): Path<i32>,
    Json(body): Json<AddressUpdateBody>,
) -> Result<Json<Value>, AppError> {
    let cliente_id = require_cliente(&claims)?;

    if let Some(z) = body.zona_envio_id {
        if z <= 0 {
            return Err(AppError::BadRequest(
                "zona_envio_id debe ser un entero > 0.".to_string(),
            ));
        }
    }

    let sql = "EXEC dbo.sp_direccion_gestionar \
               @accion = @P1, @direccion_id = @P2, @cliente_id = @P3, @etiqueta = @P4, \
               @provincia = @P5, @canton = @P6, @detalle = @P7, @zona_envio_id = @P8, \
               @es_principal = @P9;";

    let accion = "ACTUALIZAR".to_string();
    let etiqueta = norm_opt(body.etiqueta);
    let provincia = norm_opt(body.provincia);
    let canton = norm_opt(body.canton);
    let detalle = norm_opt(body.detalle);
    let zona_envio_id = body.zona_envio_id.filter(|z| *z > 0);

    let mut q = tiberius::Query::new(sql);
    q.bind(&accion);
    q.bind(id);
    q.bind(cliente_id);
    q.bind(etiqueta.as_deref());
    q.bind(provincia.as_deref());
    q.bind(canton.as_deref());
    q.bind(detalle.as_deref());
    q.bind(zona_envio_id);
    q.bind(body.es_principal);

    let results = sp_exec(&state, q).await?;

    let row = results
        .first()
        .and_then(|rs| rs.first())
        .ok_or_else(|| {
            AppError::Internal(
                "sp_direccion_gestionar no devolvió la dirección actualizada.".to_string(),
            )
        })?;

    Ok(Json(json!({ "direccion": obj(row_to_json(row)) })))
}

// ---------------------------------------------------------------------------
// DELETE /api/auth/addresses/:id — sp_direccion_gestionar DESACTIVAR
// ---------------------------------------------------------------------------

async fn addresses_delete(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Path(id): Path<i32>,
) -> Result<Json<Value>, AppError> {
    let cliente_id = require_cliente(&claims)?;

    let sql = "EXEC dbo.sp_direccion_gestionar \
               @accion = @P1, @direccion_id = @P2, @cliente_id = @P3;";

    let accion = "DESACTIVAR".to_string();
    let mut q = tiberius::Query::new(sql);
    q.bind(&accion);
    q.bind(id);
    q.bind(cliente_id);

    // Se drenan los resultsets para garantizar la ejecución completa del SP.
    let _ = sp_exec(&state, q).await?;

    Ok(Json(json!({ "ok": true })))
}

// ---------------------------------------------------------------------------
// GET /api/account/orders — sp_listar_pedidos_cliente (2 resultsets)
// ---------------------------------------------------------------------------

async fn orders_list(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
) -> Result<Json<Value>, AppError> {
    let cliente_id = require_cliente(&claims)?;

    let sql = "EXEC dbo.sp_listar_pedidos_cliente @cliente_id = @P1;";
    let mut q = tiberius::Query::new(sql);
    q.bind(cliente_id);
    let results = sp_exec(&state, q).await?;

    // Resultset 1: encabezados. Resultset 2: líneas de todos los pedidos.
    let mut pedidos: Vec<Value> = results
        .first()
        .map(|rs| rows_to_json(rs))
        .unwrap_or_default();

    let mut lineas_por_pedido: std::collections::BTreeMap<i64, Vec<Value>> =
        std::collections::BTreeMap::new();
    if let Some(rs) = results.get(1) {
        for r in rs {
            let linea = row_to_json(r);
            let pedido_id = linea.get("pedido_id").and_then(Value::as_i64).unwrap_or(0);
            lineas_por_pedido
                .entry(pedido_id)
                .or_default()
                .push(Value::Object(linea));
        }
    }

    for pedido in pedidos.iter_mut() {
        if let Some(p) = pedido.as_object_mut() {
            let pid = p.get("pedido_id").and_then(Value::as_i64).unwrap_or(0);
            p.insert(
                "lineas".to_string(),
                Value::Array(lineas_por_pedido.remove(&pid).unwrap_or_default()),
            );
        }
    }

    Ok(Json(json!({ "pedidos": pedidos })))
}

// ---------------------------------------------------------------------------
// GET /api/account/orders/:id — sp_obtener_detalle_pedido (+ check dueño/ADMIN)
// ---------------------------------------------------------------------------

async fn order_detail(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Path(id): Path<i32>,
) -> Result<Json<Value>, AppError> {
    let detalle = cargar_detalle_pedido(&state, id).await?;
    verificar_propiedad(&claims, &detalle.pedido)?;

    Ok(Json(json!({
        "pedido": obj(detalle.pedido),
        "lineas": detalle.lineas.into_iter().map(obj).collect::<Vec<_>>(),
        "historial": detalle.historial.into_iter().map(obj).collect::<Vec<_>>(),
    })))
}

// ---------------------------------------------------------------------------
// GET /api/account/orders/:id/print — comprobante HTML imprimible VÓRTEX
// ---------------------------------------------------------------------------

/// Escape HTML mínimo contra XSS (todo texto dinámico pasa por aquí).
fn esc(s: &str) -> String {
    s.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
        .replace('\'', "&#39;")
}

fn jstr(m: &Map<String, Value>, k: &str) -> String {
    m.get(k).and_then(Value::as_str).unwrap_or("").to_string()
}

fn jnum(m: &Map<String, Value>, k: &str) -> f64 {
    m.get(k).and_then(Value::as_f64).unwrap_or(0.0)
}

/// Colones costarricenses con 2 decimales (₡).
fn cr(v: f64) -> String {
    format!("₡ {:.2}", v)
}

fn order_print_html(detalle: &DetallePedido) -> String {
    let p = &detalle.pedido;
    let pedido_id = p.get("pedido_id").and_then(Value::as_i64).unwrap_or(0);
    let fecha_pedido = jstr(p, "fecha_pedido");
    let estado = jstr(p, "estado_actual");
    let cliente = jstr(p, "cliente");
    let cliente_correo = jstr(p, "cliente_correo");
    let zona_codigo = jstr(p, "zona_codigo");
    let zona_nombre = jstr(p, "zona_nombre");
    let promo_codigo = jstr(p, "promo_codigo");
    let metodo_pago = jstr(p, "metodo_pago");
    let referencia_pago = jstr(p, "referencia_pago");
    let estado_pago = jstr(p, "estado_pago");
    let tipo_entrega = jstr(p, "tipo_entrega");
    let codigo_seguimiento = jstr(p, "codigo_seguimiento");
    let estado_envio = jstr(p, "estado_envio");

    let direccion_html = if p.get("direccion_id").map(|v| !v.is_null()).unwrap_or(false) {
        format!(
            "<p><strong>Dirección:</strong> {} · {} , {} — {}</p>",
            esc(&jstr(p, "direccion_etiqueta")),
            esc(&jstr(p, "provincia")),
            esc(&jstr(p, "canton")),
            esc(&jstr(p, "direccion_detalle")),
        )
    } else {
        "<p><strong>Dirección:</strong> Entrega digital (sin dirección física).</p>".to_string()
    };

    // -------- Tabla de líneas con precios y descuentos históricos ----------
    let mut lineas_html = String::new();
    let mut bloques_codigos = String::new();
    for (i, l) in detalle.lineas.iter().enumerate() {
        let sku = jstr(l, "sku");
        let nombre = jstr(l, "producto_nombre");
        let plataforma = jstr(l, "plataforma");
        let region = jstr(l, "region");
        let cantidad = jnum(l, "cantidad") as i64;
        let precio = jnum(l, "precio_unitario_historico");
        let desc = jnum(l, "descuento_unitario_historico");
        let sublinea = jnum(l, "subtotal_linea");
        let requiere_codigo = l
            .get("requiere_codigo")
            .and_then(Value::as_bool)
            .unwrap_or(false);

        lineas_html.push_str(&format!(
            "<tr><td>{}</td><td>{}<br><small>{}</small></td><td>{} u</td><td class=\"num\">{}</td><td class=\"num\">{}</td><td class=\"num\">{}</td></tr>",
            i + 1,
            esc(&nombre),
            esc(&format!("{} · {} · {}", sku, plataforma, region)),
            cantidad,
            cr(precio),
            cr(desc),
            cr(sublinea),
        ));

        if requiere_codigo {
            let estado_codigo = jstr(l, "estado_codigo");
            let visible = !l
                .get("codigo_protegido")
                .map(|v| v.is_null())
                .unwrap_or(true);
            if visible {
                bloques_codigos.push_str(&format!(
                    "<li><code>{}</code> — {} ({}): <strong>ENTREGADO</strong> · asignado {}</li>",
                    esc(&jstr(l, "codigo_protegido")),
                    esc(&nombre),
                    esc(&sku),
                    esc(&jstr(l, "fecha_asignacion")),
                ));
            } else if estado_codigo == "Reservado" {
                bloques_codigos.push_str(&format!(
                    "<li>{} ({}): código <strong>reservado</strong> — se revelará cuando el pedido pase a estado Enviado.</li>",
                    esc(&nombre),
                    esc(&sku),
                ));
            } else {
                bloques_codigos.push_str(&format!(
                    "<li>{} ({}): estado del código {}.</li>",
                    esc(&nombre),
                    esc(&sku),
                    esc(&estado_codigo),
                ));
            }
        }
    }

    // -------- Historial de estados ----------------------------------------
    let mut historial_html = String::new();
    for h in detalle.historial.iter() {
        let anterior = jstr(h, "estado_anterior");
        let nuevo = jstr(h, "estado_nuevo");
        let transicion = if anterior.is_empty() {
            nuevo.clone()
        } else {
            format!("{} → {}", anterior, nuevo)
        };
        let obs = jstr(h, "observacion");
        historial_html.push_str(&format!(
            "<li><strong>{}</strong> — {} {}</li>",
            esc(&jstr(h, "fecha_cambio")),
            esc(&transicion),
            if obs.is_empty() {
                String::new()
            } else {
                format!("· {}", esc(&obs))
            },
        ));
    }

    let subtotal = jnum(p, "subtotal");
    let descuento = jnum(p, "descuento_total");
    let envio = jnum(p, "costo_envio");
    let total = jnum(p, "total");

    let promocion_html = if promo_codigo.is_empty() {
        String::new()
    } else {
        format!(
            "<p><strong>Promoción aplicada:</strong> {}</p>",
            esc(&promo_codigo)
        )
    };

    let nota_codigos = if bloques_codigos.is_empty() {
        "<p class=\"muted\">Este pedido no incluye productos con clave digital.</p>".to_string()
    } else {
        format!("<ul class=\"codigos\">{}</ul>", bloques_codigos)
    };

    format!(
        r#"<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>VÓRTEX · Comprobante de pedido #{pid}</title>
<style>
  :root {{ --papel: #FFFFFF; --tinta: #0A0E1A; --borde: #2B3A5C; }}
  * {{ box-sizing: border-box; }}
  html, body {{ background: #FFFFFF; color: #0A0E1A; }}
  body {{ margin: 0; padding: 24px; background: #FFFFFF; color: #0A0E1A;
         font-family: "Courier New", "IBM Plex Mono", monospace;
         -webkit-print-color-adjust: exact; print-color-adjust: exact; }}
  .page {{ max-width: 820px; margin: 0 auto; background: #FFFFFF; color: #0A0E1A;
           padding: 32px; border: 2px solid var(--borde); box-shadow: none; }}
  h1 {{ margin: 0 0 4px; font-size: 26px; letter-spacing: 2px; text-transform: uppercase;
        color: #0A0E1A; }}
  .riso-tag {{ display: inline-block; border: 2px solid var(--borde); padding: 2px 10px;
               font-weight: bold; margin-bottom: 12px; color: #0A0E1A; }}
  h2 {{ font-size: 15px; text-transform: uppercase; letter-spacing: 1px; color: #0A0E1A;
        border-bottom: 2px solid var(--borde); padding-bottom: 4px; margin-top: 28px; }}
  p {{ margin: 4px 0; font-size: 13px; color: #0A0E1A; }}
  strong {{ color: #0A0E1A; }}
  small {{ font-size: 11px; color: #0A0E1A; }}
  table {{ width: 100%; border-collapse: collapse; margin-top: 8px; }}
  th, td {{ border: 1px solid var(--borde); padding: 6px 8px; font-size: 12px;
            text-align: left; vertical-align: top; color: #0A0E1A;
            background: #FFFFFF; }}
  th {{ background: #FFFFFF; color: #0A0E1A; text-transform: uppercase; letter-spacing: 1px; }}
  td.num, th.num {{ text-align: right; white-space: nowrap; }}
  .totales {{ margin-top: 12px; width: 320px; margin-left: auto; }}
  .totales td {{ border: none; padding: 3px 8px; background: #FFFFFF; }}
  .totales .fila-total td {{ border-top: 2px solid #0A0E1A; font-weight: bold;
                             font-size: 15px; }}
  .toolbar {{ margin: 0 0 20px; text-align: center; }}
  .toolbar button {{ background: #FFFFFF; color: #0A0E1A; border: 2px solid #0A0E1A;
                     padding: 10px 24px; font: inherit; font-weight: bold;
                     cursor: pointer; letter-spacing: 1px; }}
  .toolbar button:hover {{ background: #0A0E1A; color: #FFFFFF; }}
  ul {{ margin: 6px 0; padding-left: 20px; font-size: 12px; color: #0A0E1A; }}
  li {{ margin: 3px 0; color: #0A0E1A; }}
  code {{ background: #FFFFFF; color: #0A0E1A; border: 1px solid var(--borde);
          padding: 1px 6px; }}
  .muted {{ color: #0A0E1A; opacity: .8; }}
  .badge {{ border: 2px solid var(--borde); padding: 2px 8px; font-weight: bold;
            color: #0A0E1A; }}
  footer {{ margin-top: 28px; text-align: center; font-size: 11px; color: #0A0E1A;
            text-transform: uppercase; letter-spacing: 2px; }}
  @media print {{
    @page {{ margin: 12mm; }}
    html, body {{ background: #FFFFFF !important; color: #0A0E1A !important;
                  padding: 0; margin: 0; }}
    .page {{ border: 2px solid var(--borde); box-shadow: none; max-width: none;
             background: #FFFFFF !important; padding: 0; }}
    th, td, p, li, h1, h2, small, code {{ background: #FFFFFF !important;
                                         color: #0A0E1A !important; }}
    .toolbar {{ display: none !important; }}
    a {{ color: #0A0E1A !important; text-decoration: none; }}
  }}
</style>
</head>
<body>
<div class="page">
  <div class="toolbar">
    <button type="button" onclick="window.print()">Imprimir / Guardar PDF</button>
  </div>

  <span class="riso-tag">VÓRTEX · RISO TIENDA DIGITAL</span>
  <h1>Comprobante de pedido #{pid}</h1>
  <p>Fecha del pedido: <strong>{fecha}</strong> · Estado: <span class="badge">{estado}</span></p>

  <h2>Cliente</h2>
  <p><strong>{cliente}</strong> · {correo}</p>

  <h2>Entrega</h2>
  {direccion}
  <p><strong>Zona de envío:</strong> {zona_cod} — {zona_nom} · <strong>Tarifa:</strong> {tarifa}</p>
  <p><strong>Tipo de entrega:</strong> {entrega} · <strong>Seguimiento:</strong> {seguimiento} ({envio_estado})</p>

  <h2>Pago</h2>
  <p><strong>Método:</strong> {pago} · <strong>Estado:</strong> {estado_pago} · <strong>Referencia:</strong> {referencia}</p>
  {promo}

  <h2>Detalle (precios históricos)</h2>
  <table>
    <thead>
      <tr><th>#</th><th>Producto</th><th>Cant.</th>
          <th class="num">Precio unit.</th><th class="num">Desc. unit.</th>
          <th class="num">Subtotal</th></tr>
    </thead>
    <tbody>{lineas}</tbody>
  </table>

  <table class="totales">
    <tr><td>Subtotal</td><td class="num">{subtotal}</td></tr>
    <tr><td>Descuento</td><td class="num">-{descuento}</td></tr>
    <tr><td>Envío</td><td class="num">{envio}</td></tr>
    <tr class="fila-total"><td>TOTAL</td><td class="num">{total}</td></tr>
  </table>

  <h2>Historial de estados</h2>
  <ul>{historial}</ul>

  <h2>Claves digitales</h2>
  <p class="muted">Los códigos se revelan únicamente para pedidos en estado Enviado/Entregado.</p>
  {codigos}

  <footer>¡Gracias por comprar en VÓRTEX! · Documento generado por vortex-backend</footer>
</div>
</body>
</html>
"#,
        pid = pedido_id,
        fecha = esc(&fecha_pedido),
        estado = esc(&estado),
        cliente = esc(&cliente),
        correo = esc(&cliente_correo),
        direccion = direccion_html,
        zona_cod = esc(&zona_codigo),
        zona_nom = esc(&zona_nombre),
        tarifa = cr(jnum(p, "zona_tarifa")),
        entrega = esc(&tipo_entrega),
        seguimiento = esc(&codigo_seguimiento),
        envio_estado = esc(&estado_envio),
        pago = esc(&metodo_pago),
        estado_pago = esc(&estado_pago),
        referencia = esc(&referencia_pago),
        promo = promocion_html,
        lineas = lineas_html,
        subtotal = cr(subtotal),
        descuento = cr(descuento),
        envio = cr(envio),
        total = cr(total),
        historial = historial_html,
        codigos = nota_codigos,
    )
}

async fn order_print(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Path(id): Path<i32>,
) -> Result<Html<String>, AppError> {
    let detalle = cargar_detalle_pedido(&state, id).await?;
    verificar_propiedad(&claims, &detalle.pedido)?;
    Ok(Html(order_print_html(&detalle)))
}

// ---------------------------------------------------------------------------
// GET /api/account/library — sp_biblioteca_digital_cliente
// ---------------------------------------------------------------------------

async fn library(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
) -> Result<Json<Value>, AppError> {
    let cliente_id = require_cliente(&claims)?;

    let sql = "EXEC dbo.sp_biblioteca_digital_cliente @cliente_id = @P1;";
    let mut q = tiberius::Query::new(sql);
    q.bind(cliente_id);
    let results = sp_exec(&state, q).await?;

    // El SP ya filtra estado_actual IN (Enviado, Entregado) AND cd.estado = Entregado:
    // aquí SOLO se revelan códigos entregados.
    let items = results.first().map(|rs| rows_to_json(rs)).unwrap_or_default();
    Ok(Json(json!({ "items": items })))
}

// ---------------------------------------------------------------------------
// Tests del comprobante imprimible (fondo blanco, tinta oscura, solo ₡)
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;

    fn detalle_minimo() -> DetallePedido {
        let mut pedido = Map::new();
        pedido.insert("pedido_id".to_string(), json!(7));
        pedido.insert("estado_actual".to_string(), json!("Confirmado"));
        pedido.insert("cliente".to_string(), json!("Cliente Demo"));
        pedido.insert("cliente_correo".to_string(), json!("demo@vortex.cr"));
        pedido.insert("zona_codigo".to_string(), json!("DIGITAL"));
        pedido.insert("zona_nombre".to_string(), json!("Digital"));
        pedido.insert("subtotal".to_string(), json!(1000.0));
        pedido.insert("descuento_total".to_string(), json!(0.0));
        pedido.insert("costo_envio".to_string(), json!(0.0));
        pedido.insert("total".to_string(), json!(1000.0));
        DetallePedido {
            pedido,
            lineas: Vec::new(),
            historial: Vec::new(),
        }
    }

    /// El comprobante usa fondo blanco puro y texto oscuro, tanto en pantalla
    /// como en `@media print`, y no conserva los colores papel/tinta viejos.
    #[test]
    fn comprobante_usa_fondo_blanco_y_texto_oscuro() {
        let html = order_print_html(&detalle_minimo());
        assert!(html.contains("background: #FFFFFF"), "falta fondo blanco");
        assert!(html.contains("color: #0A0E1A"), "falta texto oscuro");
        assert!(html.contains("@media print"), "falta bloque @media print");
        assert!(html.contains("#2B3A5C"), "falta color de borde");
        for viejo in ["#F1E4CD", "#F7EFE0", "#0038A8"] {
            assert!(!html.contains(viejo), "quedó el color viejo {viejo}");
        }
    }

    /// El bloque `@media print` fuerza fondo blanco y tinta oscura con
    /// `!important` (algunos navegadores ignoran el fondo sin él).
    #[test]
    fn bloque_impresion_fuerza_blanco_y_oscuro() {
        let html = order_print_html(&detalle_minimo());
        let print = &html[html.find("@media print").expect("@media print")..];
        assert!(print.contains("background: #FFFFFF !important"));
        assert!(print.contains("color: #0A0E1A !important"));
        assert!(print.contains(".toolbar { display: none !important; }"));
    }

    /// El importe se formatea solo en colones (₡), nunca en euros (€).
    #[test]
    fn importes_solo_en_colones() {
        let html = order_print_html(&detalle_minimo());
        assert!(html.contains("₡ 1000.00"), "falta el importe en colones");
        assert!(!html.contains('€'), "el comprobante no debe usar €");
        assert_eq!(cr(1500.5), "₡ 1500.50");
    }
}
