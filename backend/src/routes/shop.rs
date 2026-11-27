//! VÓRTEX — `routes/shop.rs` (worker `rust-routes-shop` B2)
//!
//! Endpoints de §2.2 del BACKEND_CONTRACT: catálogo, facetas, ficha de
//! producto, zonas de envío, carrito, checkout, cancelación y reseñas.
//! Regla dura: CERO SQL concatenado y CERO acceso directo a tablas base —
//! 100 % `EXEC dbo.sp_...` con `@P1..@Pn` tipados vía
//! `tiberius::Query::new(...).bind(...)`.
//!
//! Nota de compatibilidad Tiberius 0.12: `Query::bind` consume `IntoSql` por
//! VALOR (`String`, `Option<String>`, `i32`, `Option<i32>`, `bool`, `u8`, ...),
//! por eso los strings obligatorios se bindean por referencia (`&String`) y los
//! opcionales con `.as_deref()`; los primitivos (Copy) se bindean por valor.
//! Para `DECIMAL(12,2)` se usa `f64 → rust_decimal::Decimal::try_from →
//! tiberius::Numeric` (el tipo TDS decimal nativo, IntoSql nativo — `Decimal`
//! solo implementa `ToSql`, no `IntoSql`, en tiberius 0.12).

use crate::{auth::*, db::*, error::AppError, AppState};

use axum::{
    extract::{Path, Query as AxumQuery, State},
    http::{StatusCode},
    response::{IntoResponse, Response},
    routing::{delete, get, post, put},
    Json, Router,
};
use rust_decimal::Decimal;
use serde::Deserialize;
use serde_json::{json, Map, Value};
use tiberius::numeric::Numeric;
use tiberius::Row;

// ---------------------------------------------------------------------------
// Router
// ---------------------------------------------------------------------------

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/api/catalog", get(catalog))
        .route("/api/facets", get(facets))
        .route("/api/products/:id", get(product_detail))
        .route("/api/products/:id/reviews", post(create_review))
        .route("/api/shipping-zones", get(shipping_zones))
        .route("/api/cart", get(cart_get).post(cart_add).put(cart_update))
        .route("/api/cart/zone", put(cart_zone))
        .route("/api/cart/promo", post(cart_promo))
        .route("/api/cart/:producto_id", delete(cart_remove))
        .route("/api/checkout", post(checkout))
        .route("/api/orders/:id/cancel", post(order_cancel))
}

// ---------------------------------------------------------------------------
// Structs de request/query locales (regla de acoplamiento §1.3)
// ---------------------------------------------------------------------------

#[derive(Deserialize)]
struct CatalogQuery {
    q: Option<String>,
    categoria_id: Option<i32>,
    categoria: Option<String>,
    #[serde(default)]
    pub tipo_producto_id: Option<i32>,
    tipo_producto: Option<String>,
    marca_id: Option<i32>,
    marca: Option<String>,
    plataforma_id: Option<i32>,
    plataforma: Option<String>,
    region_id: Option<i32>,
    region: Option<String>,
    precio_min: Option<f64>,
    precio_max: Option<f64>,
    solo_ofertas: Option<bool>,
    solo_destacados: Option<bool>,
}

#[derive(Deserialize)]
struct CartItemBody {
    producto_id: i32,
    cantidad: i32,
}

#[derive(Deserialize)]
struct ZoneBody {
    zona_envio_id: i32,
}

#[derive(Deserialize)]
struct PromoBody {
    #[serde(default)]
    codigo: Option<String>,
}

#[derive(Deserialize)]
struct CheckoutBody {
    #[serde(default)]
    direccion_id: Option<i32>,
    #[serde(default)]
    zona_envio_id: Option<i32>,
    #[serde(default)]
    metodo_pago_id: Option<i32>,
    #[serde(default)]
    codigo_promocion: Option<String>,
    /// Tipo de entrega pedido por el cliente (`"FisicoSimulado"` / `"Digital"`).
    /// Opcional: las llamadas antiguas que no lo envían siguen funcionando.
    #[serde(default)]
    pub tipo_entrega: Option<String>,
}

#[derive(Deserialize)]
struct CancelBody {
    #[serde(default)]
    motivo: Option<String>,
}

#[derive(Deserialize)]
struct ReviewBody {
    calificacion: u8,
    comentario: String,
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

fn obj(m: Map<String, Value>) -> Value {
    Value::Object(m)
}

fn norm_opt(s: Option<String>) -> Option<String> {
    s.map(|v| v.trim().to_string())
        .filter(|v| !v.is_empty())
}

/// Exige cliente autenticado (los ADMIN no tienen carrito).
fn require_cliente(claims: &Claims) -> Result<i32, AppError> {
    claims.cliente_id.ok_or_else(|| {
        AppError::Forbidden(
            "La operación de carrito requiere una cuenta de cliente (no administrativa)."
                .to_string(),
        )
    })
}

/// `f64` → `rust_decimal::Decimal` (TryFrom) → `tiberius::Numeric`, el tipo
/// TDS `decimal/numeric` nativo que Tiberius bindea con `IntoSql` en `Query`.
/// (En tiberius 0.12 `Decimal` solo implementa `ToSql` — la API por referencia
/// de `Client::query` — y NO `IntoSql` de `Query::bind`.)
fn dec_numeric(f: f64) -> Result<Numeric, AppError> {
    let d = Decimal::try_from(f)
        .map_err(|_| AppError::BadRequest(format!("Precio inválido: {f}")))?;
    let scale = d.scale() as u8;
    if scale > 37 {
        return Err(AppError::BadRequest(format!(
            "Precio con demasiadas decimales: {f}"
        )));
    }
    Ok(Numeric::new_with_scale(d.mantissa(), scale))
}

fn dec_numeric_opt(f: Option<f64>) -> Result<Option<Numeric>, AppError> {
    match f {
        Some(v) => Ok(Some(dec_numeric(v)?)),
        None => Ok(None),
    }
}

// ---------------------------------------------------------------------------
// Carrito: parser de los 2 resultsets de sp_carrito_obtener
//   RESULTSET 1: líneas · RESULTSET 2: resumen (subtotal/descuento/envío/total)
// ---------------------------------------------------------------------------

fn carrito_from_results(results: &[Vec<Row>]) -> Result<Value, AppError> {
    let resumen = results
        .get(1)
        .and_then(|rs| rs.first())
        .ok_or_else(|| {
            AppError::Internal(
                "sp_carrito_obtener no devolvió el resumen del carrito.".to_string(),
            )
        })?;

    let mut carrito = row_to_json(resumen);
    let lineas = results
        .first()
        .map(|rs| rows_to_json(rs))
        .unwrap_or_default();
    carrito.insert("lineas".to_string(), Value::Array(lineas));
    Ok(obj(carrito))
}

/// Zona de envío `DIGITAL` (tarifa 0) sembrada en `sql/02_datos.sql`; es la
/// única zona con entrega no física.
const ZONA_DIGITAL: i32 = 1;

/// ¿El checkout es de ENTREGA FÍSICA (simulada)?
///
/// Sí cuando el cliente lo pide explícitamente con
/// `tipo_entrega = "FisicoSimulado"` (comparación insensible a mayúsculas y
/// espacios) o cuando la zona de envío efectiva NO es `DIGITAL` (`zona_id = 1`).
fn es_entrega_fisica(tipo_entrega: Option<&str>, zona_efectiva: i32) -> bool {
    tipo_entrega
        .map(|t| t.trim().eq_ignore_ascii_case("FisicoSimulado"))
        .unwrap_or(false)
        || zona_efectiva != ZONA_DIGITAL
}

/// Devuelve el carrito FRESCO directamente de `sp_carrito_obtener`.
async fn carrito_fresco(state: &AppState, cliente_id: i32) -> Result<Value, AppError> {
    let sql = "EXEC dbo.sp_carrito_obtener @cliente_id = @P1;";
    let mut q = tiberius::Query::new(sql);
    q.bind(cliente_id);
    let results = sp_exec(state, q).await?;
    carrito_from_results(&results)
}

/// Zona de envío actual del carrito (`resultsets` 0 = líneas, 1 = resumen).
async fn zona_carrito(state: &AppState, cliente_id: i32) -> Result<Option<i32>, AppError> {
    let sql = "EXEC dbo.sp_carrito_obtener @cliente_id = @P1;";
    let mut q = tiberius::Query::new(sql);
    q.bind(cliente_id);
    let results = sp_exec(state, q).await?;
    Ok(results
        .get(1)
        .and_then(|rs| rs.first())
        .and_then(|r| row_opt_i32(r, "zona_envio_id")))
}

/// `direccion_id` de la dirección activa principal del cliente.
///
/// Usa `sp_listar_direcciones` (ya ordena `es_principal DESC, direccion_id`):
/// se prefiere la fila con `es_principal = true` y, si ninguna la tiene, la
/// primera fila activa. `None` cuando el cliente no tiene direcciones activas
/// (el SP de checkout lanzará entonces su error 400 de negocio).
async fn direccion_principal_cliente(
    state: &AppState,
    cliente_id: i32,
) -> Result<Option<i32>, AppError> {
    let sql = "EXEC dbo.sp_listar_direcciones @cliente_id = @P1;";
    let mut q = tiberius::Query::new(sql);
    q.bind(cliente_id);
    let results = sp_exec(state, q).await?;
    let filas: &[Row] = results.first().map(Vec::as_slice).unwrap_or(&[]);

    // Filas activas (el SP ya filtra `activo = 1`, se revalida por robustez).
    let activas: Vec<&Row> = filas
        .iter()
        .filter(|r| row_opt_bool(r, "activo").unwrap_or(true))
        .collect();

    let principal = activas
        .iter()
        .find(|r| row_opt_bool(r, "es_principal").unwrap_or(false));

    let elegida = principal.or_else(|| activas.first());
    Ok(elegida.and_then(|r| row_opt_i32(r, "direccion_id")).filter(|d| *d > 0))
}

// ---------------------------------------------------------------------------
// Facetas: parser de los 6 resultsets de sp_facetas_catalogo
// ---------------------------------------------------------------------------

async fn facetas_value(state: &AppState) -> Result<Value, AppError> {
    Ok(facetas_crudo(state).await?.0)
}

/// Igual que [`facetas_value`] pero devuelve también las filas crudas del
/// resultset de TIPOS (resultset 3 de `sp_facetas_catalogo`) para resolver
/// `tipo_producto_id → nombre` sin una segunda llamada al SP.
async fn facetas_crudo(state: &AppState) -> Result<(Value, Vec<Map<String, Value>>), AppError> {
    let q = tiberius::Query::new("EXEC dbo.sp_facetas_catalogo;");
    let results = sp_exec(state, q).await?;

    let marcas = results.first().map(|rs| rows_to_json(rs)).unwrap_or_default();
    let categorias = results.get(1).map(|rs| rows_to_json(rs)).unwrap_or_default();
    let tipos = results.get(2).map(|rs| rows_to_json(rs)).unwrap_or_default();
    let plataformas = results.get(3).map(|rs| rows_to_json(rs)).unwrap_or_default();
    let regiones = results.get(4).map(|rs| rows_to_json(rs)).unwrap_or_default();

    // Resultset 6: rango de precios del catálogo activo.
    let (precio_min, precio_max, total_productos) = results
        .get(5)
        .and_then(|rs| rs.first())
        .map(|r| {
            (
                row_f64(r, "precio_min"),
                row_f64(r, "precio_max"),
                row_i32(r, "total_productos"),
            )
        })
        .unwrap_or((0.0, 0.0, 0));

    let facetas = json!({
        "marcas": marcas,
        "categorias": categorias,
        "tipos": tipos,
        "plataformas": plataformas,
        "regiones": regiones,
        "precio_min": precio_min,
        "precio_max": precio_max,
        "total_productos": total_productos,
    });

    let tipos_crudos: Vec<Map<String, Value>> = results
        .get(2)
        .map(|rs| rs.iter().map(row_to_json).collect())
        .unwrap_or_default();

    Ok((facetas, tipos_crudos))
}

/// Resuelve el NOMBRE exacto de un tipo de producto a partir de su id usando las
/// filas ya cargadas de `sp_facetas_catalogo` (resultset 3 `tipos`).
///
/// `None` = el id no existe entre los tipos con productos activos; el llamador
/// debe devolver una lista vacía en lugar de ignorar el filtro.
fn tipo_nombre_por_id(tipos: &[Map<String, Value>], tipo_producto_id: i32) -> Option<String> {
    tipos
        .iter()
        .find(|t| {
            t.get("tipo_producto_id")
                .and_then(Value::as_i64)
                .map(|v| v as i32)
                == Some(tipo_producto_id)
        })
        .and_then(|t| t.get("nombre"))
        .and_then(Value::as_str)
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
}

// ---------------------------------------------------------------------------
// Detalle de pedido (uso interno de checkout y cancelación)
// ---------------------------------------------------------------------------

struct DetallePedido {
    pedido: Map<String, Value>,
    lineas: Vec<Map<String, Value>>,
    historial: Vec<Map<String, Value>>,
}

/// `sp_obtener_detalle_pedido` — 3 resultsets: encabezado, líneas (+códigos),
/// historial. Códigos protegidos enmascarados salvo pedido Enviado/Entregado
/// con código `Entregado`.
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
            let visible =
                revelar && row_opt_str(r, "estado_codigo").as_deref() == Some("Entregado");
            if !visible {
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

/// Verifica pertenencia del pedido (dueño o ADMIN) → 403 si no.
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
// GET /api/catalog — sp_buscar_productos (14 filtros) + sp_facetas_catalogo
// ---------------------------------------------------------------------------

async fn catalog(
    State(state): State<AppState>,
    AxumQuery(q): AxumQuery<CatalogQuery>,
) -> Result<Json<Value>, AppError> {
    // Normalización mínima en memoria (los SP revalidan todo en BD).
    let texto = norm_opt(q.q.clone());
    let categoria_nombre = norm_opt(q.categoria.clone());
    let marca_nombre = norm_opt(q.marca.clone());
    let plataforma_nombre = norm_opt(q.plataforma.clone());
    let region_codigo = norm_opt(q.region.clone());
    let precio_min = dec_numeric_opt(q.precio_min)?;
    let precio_max = dec_numeric_opt(q.precio_max)?;
    let solo_ofertas = q.solo_ofertas.unwrap_or(false);
    let solo_destacados = q.solo_destacados.unwrap_or(false);

    // `sp_buscar_productos` filtra el tipo por NOMBRE (`@tipo_producto
    // NVARCHAR(40)` comparado con `tp.nombre = @tipo_norm`), no por id. Cuando
    // el cliente envía `tipo_producto_id` (y no un nombre) se resuelve el nombre
    // exacto con las facetas de `sp_facetas_catalogo`, que se piden ANTES del
    // buscador SOLO en ese caso y luego se reutilizan en la respuesta (una sola
    // llamada a `sp_facetas_catalogo` por request).
    let tipo_producto_id = q.tipo_producto_id.filter(|id| *id > 0);
    let mut tipo = norm_opt(q.tipo_producto.clone());
    let mut facetas_previas: Option<Value> = None;
    let mut tipo_id_desconocido = false;
    if tipo.is_none() {
        if let Some(id) = tipo_producto_id {
            let (facets, tipos) = facetas_crudo(&state).await?;
            tipo = tipo_nombre_por_id(&tipos, id);
            // Id inexistente entre los tipos con productos activos: se respeta
            // el filtro devolviendo `productos: []` (con facetas) en vez de
            // ignorarlo y listar todo el catálogo.
            tipo_id_desconocido = tipo.is_none();
            facetas_previas = Some(facets);
        }
    }

    let productos = if tipo_id_desconocido {
        Vec::new()
    } else {
        // Orden EXACTO de parámetros de sp_buscar_productos:
        // @q, @categoria_id, @categoria_nombre, @tipo_producto, @marca_id,
        // @marca_nombre, @plataforma_id, @plataforma_nombre, @region_id,
        // @region_codigo, @precio_min, @precio_max, @solo_ofertas, @solo_destacados
        let sql = "EXEC dbo.sp_buscar_productos \
                   @q = @P1, @categoria_id = @P2, @categoria_nombre = @P3, @tipo_producto = @P4, \
                   @marca_id = @P5, @marca_nombre = @P6, @plataforma_id = @P7, \
                   @plataforma_nombre = @P8, @region_id = @P9, @region_codigo = @P10, \
                   @precio_min = @P11, @precio_max = @P12, @solo_ofertas = @P13, \
                   @solo_destacados = @P14;";

        let mut query = tiberius::Query::new(sql);
        query.bind(texto.as_deref());
        query.bind(q.categoria_id);
        query.bind(categoria_nombre.as_deref());
        query.bind(tipo.as_deref());
        query.bind(q.marca_id);
        query.bind(marca_nombre.as_deref());
        query.bind(q.plataforma_id);
        query.bind(plataforma_nombre.as_deref());
        query.bind(q.region_id);
        query.bind(region_codigo.as_deref());
        query.bind(precio_min);
        query.bind(precio_max);
        query.bind(solo_ofertas);
        query.bind(solo_destacados);

        let results = sp_exec(&state, query).await?;
        results.first().map(|rs| rows_to_json(rs)).unwrap_or_default()
    };

    let facetas = match facetas_previas {
        Some(facets) => facets,
        None => facetas_value(&state).await?,
    };

    Ok(Json(json!({ "productos": productos, "facetas": facetas })))
}

// ---------------------------------------------------------------------------
// GET /api/facets — sp_facetas_catalogo (6 resultsets)
// ---------------------------------------------------------------------------

async fn facets(State(state): State<AppState>) -> Result<Json<Value>, AppError> {
    Ok(Json(facetas_value(&state).await?))
}

// ---------------------------------------------------------------------------
// GET /api/products/:id — sp_obtener_producto (numérico producto_id o SKU)
// ---------------------------------------------------------------------------

async fn product_detail(
    State(state): State<AppState>,
    Path(id): Path<String>,
) -> Result<Json<Value>, AppError> {
    let id_trim = id.trim().to_string();
    if id_trim.is_empty() {
        return Err(AppError::BadRequest(
            "Debe indicar el producto_id numérico o el SKU.".to_string(),
        ));
    }

    // Acepta producto_id numérico o SKU (NVARCHAR(40)): cualquier texto que no
    // quepa como i32 positivo se trata como SKU; el SP valida existencia.
    let producto_id: Option<i32> = id_trim.parse::<i32>().ok().filter(|v| *v > 0);
    let sku: Option<String> = if producto_id.is_some() {
        None
    } else {
        Some(id_trim)
    };

    let sql = "EXEC dbo.sp_obtener_producto @producto_id = @P1, @sku = @P2;";
    let mut q = tiberius::Query::new(sql);
    q.bind(producto_id);
    q.bind(sku.as_deref());

    let results = sp_exec(&state, q).await?;

    // 3 resultsets EXACTOS: producto, reseñas, 4 relacionados.
    let producto = results
        .first()
        .and_then(|rs| rs.first())
        .map(|r| obj(row_to_json(r)))
        .ok_or_else(|| AppError::NotFound("El producto indicado no existe.".to_string()))?;

    let resenas = results.get(1).map(|rs| rows_to_json(rs)).unwrap_or_default();
    let relacionados = results.get(2).map(|rs| rows_to_json(rs)).unwrap_or_default();

    Ok(Json(json!({
        "producto": producto,
        "resenas": resenas,
        "relacionados": relacionados,
    })))
}

// ---------------------------------------------------------------------------
// GET /api/shipping-zones — sp_listar_zonas_envio
// ---------------------------------------------------------------------------

async fn shipping_zones(State(state): State<AppState>) -> Result<Json<Value>, AppError> {
    let q = tiberius::Query::new("EXEC dbo.sp_listar_zonas_envio;");
    let results = sp_exec(&state, q).await?;
    let zonas = results.first().map(|rs| rows_to_json(rs)).unwrap_or_default();
    Ok(Json(json!({ "zonas": zonas })))
}

// ---------------------------------------------------------------------------
// GET /api/cart — sp_carrito_obtener
// ---------------------------------------------------------------------------

async fn cart_get(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
) -> Result<Json<Value>, AppError> {
    let cliente_id = require_cliente(&claims)?;
    Ok(Json(json!({ "carrito": carrito_fresco(&state, cliente_id).await? })))
}

// ---------------------------------------------------------------------------
// POST /api/cart — sp_carrito_agregar + sp_carrito_obtener fresco
// ---------------------------------------------------------------------------

async fn cart_add(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Json(body): Json<CartItemBody>,
) -> Result<Json<Value>, AppError> {
    let cliente_id = require_cliente(&claims)?;
    if body.producto_id <= 0 {
        return Err(AppError::BadRequest(
            "producto_id es obligatorio (entero > 0).".to_string(),
        ));
    }
    if body.cantidad <= 0 {
        return Err(AppError::BadRequest(
            "La cantidad debe ser un entero mayor que 0.".to_string(),
        ));
    }

    let sql = "EXEC dbo.sp_carrito_agregar \
               @cliente_id = @P1, @producto_id = @P2, @cantidad = @P3;";
    let mut q = tiberius::Query::new(sql);
    q.bind(cliente_id);
    q.bind(body.producto_id);
    q.bind(body.cantidad);
    // Los SPs de carrito ya devuelven sp_carrito_obtener al final; se drena
    // y se vuelve a pedir un carrito FRESCO para la respuesta.
    let _ = sp_exec(&state, q).await?;

    Ok(Json(json!({ "carrito": carrito_fresco(&state, cliente_id).await? })))
}

// ---------------------------------------------------------------------------
// PUT /api/cart — sp_carrito_actualizar (cantidad 0 elimina) + fresco
// ---------------------------------------------------------------------------

async fn cart_update(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Json(body): Json<CartItemBody>,
) -> Result<Json<Value>, AppError> {
    let cliente_id = require_cliente(&claims)?;
    if body.producto_id <= 0 {
        return Err(AppError::BadRequest(
            "producto_id es obligatorio (entero > 0).".to_string(),
        ));
    }
    if body.cantidad < 0 {
        return Err(AppError::BadRequest(
            "La cantidad no puede ser negativa (0 elimina la línea).".to_string(),
        ));
    }

    let sql = "EXEC dbo.sp_carrito_actualizar \
               @cliente_id = @P1, @producto_id = @P2, @cantidad = @P3;";
    let mut q = tiberius::Query::new(sql);
    q.bind(cliente_id);
    q.bind(body.producto_id);
    q.bind(body.cantidad);
    let _ = sp_exec(&state, q).await?;

    Ok(Json(json!({ "carrito": carrito_fresco(&state, cliente_id).await? })))
}

// ---------------------------------------------------------------------------
// DELETE /api/cart/:producto_id — sp_carrito_eliminar + fresco
// ---------------------------------------------------------------------------

async fn cart_remove(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Path(producto_id): Path<i32>,
) -> Result<Json<Value>, AppError> {
    let cliente_id = require_cliente(&claims)?;
    if producto_id <= 0 {
        return Err(AppError::BadRequest(
            "producto_id debe ser un entero > 0.".to_string(),
        ));
    }

    let sql = "EXEC dbo.sp_carrito_eliminar @cliente_id = @P1, @producto_id = @P2;";
    let mut q = tiberius::Query::new(sql);
    q.bind(cliente_id);
    q.bind(producto_id);
    let _ = sp_exec(&state, q).await?;

    Ok(Json(json!({ "carrito": carrito_fresco(&state, cliente_id).await? })))
}

// ---------------------------------------------------------------------------
// PUT /api/cart/zone — sp_carrito_zona_envio + fresco
// ---------------------------------------------------------------------------

async fn cart_zone(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Json(body): Json<ZoneBody>,
) -> Result<Json<Value>, AppError> {
    let cliente_id = require_cliente(&claims)?;
    if body.zona_envio_id <= 0 {
        return Err(AppError::BadRequest(
            "zona_envio_id es obligatorio (entero > 0).".to_string(),
        ));
    }

    let sql = "EXEC dbo.sp_carrito_zona_envio @cliente_id = @P1, @zona_envio_id = @P2;";
    let mut q = tiberius::Query::new(sql);
    q.bind(cliente_id);
    q.bind(body.zona_envio_id);
    let _ = sp_exec(&state, q).await?;

    Ok(Json(json!({ "carrito": carrito_fresco(&state, cliente_id).await? })))
}

// ---------------------------------------------------------------------------
// POST /api/cart/promo — sp_carrito_aplicar_promocion (NULL quita) + fresco
// ---------------------------------------------------------------------------

async fn cart_promo(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Json(body): Json<PromoBody>,
) -> Result<Json<Value>, AppError> {
    let cliente_id = require_cliente(&claims)?;

    // Regla del SP: @codigo = NULL (o vacío) QUITA la promoción.
    let codigo = norm_opt(body.codigo);

    let sql = "EXEC dbo.sp_carrito_aplicar_promocion @cliente_id = @P1, @codigo = @P2;";
    let mut q = tiberius::Query::new(sql);
    q.bind(cliente_id);
    q.bind(codigo.as_deref());
    let _ = sp_exec(&state, q).await?;

    Ok(Json(json!({ "carrito": carrito_fresco(&state, cliente_id).await? })))
}

// ---------------------------------------------------------------------------
// POST /api/checkout — sp_confirmar_pedido (@nuevo_pedido_id OUTPUT)
// ---------------------------------------------------------------------------

async fn checkout(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Json(body): Json<CheckoutBody>,
) -> Result<Response, AppError> {
    let cliente_id = require_cliente(&claims)?;
    if let Some(z) = body.zona_envio_id {
        if z <= 0 {
            return Err(AppError::BadRequest(
                "zona_envio_id debe ser un entero > 0.".to_string(),
            ));
        }
    }
    if let Some(m) = body.metodo_pago_id {
        if m <= 0 {
            return Err(AppError::BadRequest(
                "metodo_pago_id debe ser un entero > 0.".to_string(),
            ));
        }
    }

    let codigo_promocion = norm_opt(body.codigo_promocion);
    let metodo_pago_id = body.metodo_pago_id.unwrap_or(1);
    let usuario_id: Option<i32> = Some(claims.sub);
    let delay_segundos = 0; // la prueba de concurrencia usa SQL directo

    // Zona efectiva = la enviada o, si no se envió, la que ya tiene el carrito
    // (`sp_confirmar_pedido` hace el mismo COALESCE). Se usa solo para decidir
    // si la entrega es física; el SP revalida todo.
    let zona_pedida = body.zona_envio_id.filter(|z| *z > 0);
    let zona_efectiva = match zona_pedida {
        Some(z) => z,
        None => zona_carrito(&state, cliente_id).await?.unwrap_or(1),
    };
    let entrega_fisica = es_entrega_fisica(body.tipo_entrega.as_deref(), zona_efectiva);

    // Respaldo seguro: si la entrega es física y no llegó `direccion_id`, se
    // resuelve la dirección activa principal del cliente con
    // `sp_listar_direcciones` (100 % SP, cero tablas base). Si el cliente no
    // tiene direcciones activas se deja `None` a propósito para que
    // `sp_confirmar_pedido` emita su 400 real
    // ("La entrega física simulada requiere una dirección de envío del cliente.").
    let mut direccion_id = body.direccion_id.filter(|d| *d > 0);
    if direccion_id.is_none() && entrega_fisica {
        direccion_id = direccion_principal_cliente(&state, cliente_id).await?;
    }
    let zona_envio_id = zona_pedida;

    // @nuevo_pedido_id OUTPUT → SELECT final; el SP ya emite su resultset de
    // confirmación ANTES (pedido_id, estado, subtotal, descuento, envío,
    // total, fecha, tipo_entrega, pago...). Leer TODOS los resultsets y
    // tomar el último para el OUTPUT (contrato §1.3).
    let sql = "DECLARE @out INT; \
               EXEC dbo.sp_confirmar_pedido \
                    @cliente_id = @P1, @direccion_id = @P2, @zona_envio_id = @P3, \
                    @metodo_pago_id = @P4, @codigo_promocion = @P5, @usuario_id = @P6, \
                    @delay_segundos = @P7, @nuevo_pedido_id = @out OUTPUT; \
               SELECT @out AS nuevo_pedido_id;";

    let mut q = tiberius::Query::new(sql);
    q.bind(cliente_id);
    q.bind(direccion_id);
    q.bind(zona_envio_id);
    q.bind(metodo_pago_id);
    q.bind(codigo_promocion.as_deref());
    q.bind(usuario_id);
    q.bind(delay_segundos);

    let results = sp_exec(&state, q).await?;

    // Resultset 1 (SP): fila de confirmación con total. Resultset 2: @out.
    let confirmacion = results
        .first()
        .and_then(|rs| rs.first())
        .ok_or_else(|| {
            AppError::Internal(
                "sp_confirmar_pedido no devolvió la confirmación del pedido.".to_string(),
            )
        })?;

    let nuevo_pedido_id = results
        .last()
        .and_then(|rs| rs.first())
        .map(|r| row_i32(r, "nuevo_pedido_id"))
        .ok_or_else(|| {
            AppError::Internal("sp_confirmar_pedido no devolvió @nuevo_pedido_id.".to_string())
        })?;

    let total = row_f64(confirmacion, "total");
    let estado = row_str(confirmacion, "estado_actual");

    // Detalle completo (pedido, líneas con precios históricos, historial).
    let detalle = cargar_detalle_pedido(&state, nuevo_pedido_id).await?;

    Ok((
        StatusCode::CREATED,
        Json(json!({
            "pedido_id": nuevo_pedido_id,
            "estado": estado,
            "total": total,
            "detalle": {
                "pedido": obj(detalle.pedido),
                "lineas": detalle.lineas.into_iter().map(obj).collect::<Vec<_>>(),
                "historial": detalle.historial.into_iter().map(obj).collect::<Vec<_>>(),
            },
        })),
    )
        .into_response())
}

// ---------------------------------------------------------------------------
// POST /api/orders/:id/cancel — check dueño/ADMIN + sp_cancelar_pedido
// ---------------------------------------------------------------------------

async fn order_cancel(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Path(id): Path<i32>,
    body: Option<Json<CancelBody>>,
) -> Result<Json<Value>, AppError> {
    // body opcional: {"motivo": "..."} (puede no enviarse).
    let motivo = body
        .and_then(|Json(b)| b.motivo)
        .and_then(|m| {
            let t = m.trim().to_string();
            if t.is_empty() { None } else { Some(t) }
        })
        .unwrap_or_else(|| "Cancelación solicitada por el cliente.".to_string());

    // Pertenencia: dueño del pedido o ADMIN (contrato §2.2).
    let detalle = cargar_detalle_pedido(&state, id).await?;
    verificar_propiedad(&claims, &detalle.pedido)?;

    let sql = "EXEC dbo.sp_cancelar_pedido @pedido_id = @P1, @usuario_id = @P2, @motivo = @P3;";
    let mut q = tiberius::Query::new(sql);
    q.bind(id);
    let usuario_id = claims.sub;
    q.bind(usuario_id);
    q.bind(&motivo);

    let results = sp_exec(&state, q).await?;

    // El SP devuelve el estado final; lo validamos por si acaso.
    let estado = results
        .first()
        .and_then(|rs| rs.first())
        .map(|r| row_str(r, "estado_actual"))
        .unwrap_or_else(|| "Cancelado".to_string());
    if estado != "Cancelado" {
        return Err(AppError::Conflict(format!(
            "El pedido no pudo cancelarse (estado actual: {estado})."
        )));
    }

    Ok(Json(json!({ "ok": true, "pedido_id": id, "estado": "Cancelado" })))
}

// ---------------------------------------------------------------------------
// POST /api/products/:id/reviews — sp_crear_resena
// ---------------------------------------------------------------------------

async fn create_review(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Path(producto_id): Path<i32>,
    Json(body): Json<ReviewBody>,
) -> Result<Response, AppError> {
    let cliente_id = require_cliente(&claims)?;
    if producto_id <= 0 {
        return Err(AppError::BadRequest(
            "producto_id debe ser un entero > 0.".to_string(),
        ));
    }
    let calificacion = body.calificacion;
    if !(1..=5).contains(&calificacion) {
        return Err(AppError::BadRequest(
            "La calificación debe estar entre 1 y 5 estrellas.".to_string(),
        ));
    }
    let comentario = body.comentario.trim().to_string();
    if comentario.is_empty() {
        return Err(AppError::BadRequest(
            "El comentario de la reseña es obligatorio.".to_string(),
        ));
    }

    let sql = "EXEC dbo.sp_crear_resena \
               @producto_id = @P1, @cliente_id = @P2, @calificacion = @P3, @comentario = @P4;";
    let mut q = tiberius::Query::new(sql);
    q.bind(producto_id);
    q.bind(cliente_id);
    // TINYINT en TDS: u8 mapea a TinyInt en Tiberius.
    q.bind(calificacion);
    q.bind(&comentario);

    let results = sp_exec(&state, q).await?;

    let row = results
        .first()
        .and_then(|rs| rs.first())
        .ok_or_else(|| {
            AppError::Internal("sp_crear_resena no devolvió la reseña creada.".to_string())
        })?;

    Ok((StatusCode::CREATED, Json(obj(row_to_json(row)))).into_response())
}

// ---------------------------------------------------------------------------
// Tests de la resolución de filtros del catálogo y del respaldo de checkout
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;

    fn fila(pares: &[(&str, Value)]) -> Map<String, Value> {
        pares
            .iter()
            .map(|(k, v)| ((*k).to_string(), v.clone()))
            .collect()
    }

    /// `?tipo_producto_id=3` se traduce al nombre exacto del tipo (`Skins`),
    /// que es lo que `sp_buscar_productos` compara en `tp.nombre = @tipo_norm`.
    #[test]
    fn tipo_nombre_por_id_resuelve_el_nombre_exacto() {
        let tipos = vec![
            fila(&[("tipo_producto_id", json!(1)), ("nombre", json!("Licencias"))]),
            fila(&[("tipo_producto_id", json!(3)), ("nombre", json!("Skins"))]),
        ];
        assert_eq!(tipo_nombre_por_id(&tipos, 3).as_deref(), Some("Skins"));
        assert_eq!(tipo_nombre_por_id(&tipos, 1).as_deref(), Some("Licencias"));
    }

    /// Un id inexistente devuelve `None`: el handler responde `productos: []`
    /// en vez de ignorar el filtro y listar todo el catálogo.
    #[test]
    fn tipo_nombre_por_id_desconocido_es_none() {
        let tipos = vec![fila(&[
            ("tipo_producto_id", json!(2)),
            ("nombre", json!("Suscripciones")),
        ])];
        assert!(tipo_nombre_por_id(&tipos, 99).is_none());
        assert!(tipo_nombre_por_id(&[], 2).is_none());
    }

    /// El nombre se normaliza (trim) y los tipos sin nombre no resuelven.
    #[test]
    fn tipo_nombre_por_id_recorta_y_descarta_vacios() {
        let tipos = vec![
            fila(&[("tipo_producto_id", json!(5)), ("nombre", json!("  Skins  "))]),
            fila(&[("tipo_producto_id", json!(6)), ("nombre", json!("   "))]),
        ];
        assert_eq!(tipo_nombre_por_id(&tipos, 5).as_deref(), Some("Skins"));
        assert!(tipo_nombre_por_id(&tipos, 6).is_none());
    }

    /// La entrega física se activa por `tipo_entrega` O por zona distinta de
    /// DIGITAL (1), y `tipo_entrega` se compara sin distinguir mayúsculas.
    #[test]
    fn entrega_fisica_segun_tipo_y_zona() {
        assert!(es_entrega_fisica(Some("FisicoSimulado"), ZONA_DIGITAL));
        assert!(es_entrega_fisica(Some("  fisicosimulado "), ZONA_DIGITAL));
        assert!(es_entrega_fisica(None, 2));
        assert!(es_entrega_fisica(Some("Digital"), 3));
        assert!(!es_entrega_fisica(None, ZONA_DIGITAL));
        assert!(!es_entrega_fisica(Some("Digital"), ZONA_DIGITAL));
        assert!(!es_entrega_fisica(Some(""), ZONA_DIGITAL));
    }
}
