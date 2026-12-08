use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::{IntoResponse, Response},
    routing::get,
    Json, Router,
};
use serde::{Deserialize, Serialize};
use serde_json::json;
use std::sync::Arc;
use tiberius::{AuthMethod, Client, Config, Row};
use tokio::net::TcpStream;
use tokio_util::compat::{Compat, TokioAsyncWriteCompatExt};

type Db = Client<Compat<TcpStream>>;
type App = State<Arc<Config>>;

#[derive(Serialize)]
#[serde(rename_all = "PascalCase")]
struct Director {
    id_director: i32,
    nombre: Option<String>,
    pais: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct Nuevo {
    id_director: i32,
    nombre: Option<String>,
    pais: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "PascalCase")]
struct Datos {
    nombre: Option<String>,
    pais: Option<String>,
}

struct ApiError(StatusCode, &'static str);

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        (self.0, Json(json!({ "error": self.1 }))).into_response()
    }
}

fn interno<E: std::fmt::Display>(e: E) -> ApiError {
    eprintln!("{e}");
    ApiError(StatusCode::INTERNAL_SERVER_ERROR, "Error interno del servidor")
}

const NO_EXISTE: ApiError = ApiError(StatusCode::NOT_FOUND, "Director no encontrado");

// Abre una conexión por petición (suficiente para una tarea)
async fn conectar(config: &Config) -> Result<Db, ApiError> {
    let tcp = TcpStream::connect(config.get_addr()).await.map_err(interno)?;
    tcp.set_nodelay(true).map_err(interno)?;
    Client::connect(config.clone(), tcp.compat_write()).await.map_err(interno)
}

fn validar_id(id: i32) -> Result<(), ApiError> {
    if id > 0 { Ok(()) } else { Err(ApiError(StatusCode::BAD_REQUEST, "Id inválido")) }
}

fn validar_texto(v: &Option<String>) -> Result<(), ApiError> {
    match v {
        Some(s) if s.encode_utf16().count() > 50 => {
            Err(ApiError(StatusCode::BAD_REQUEST, "Máximo 50 caracteres"))
        }
        _ => Ok(()),
    }
}

fn leer(row: &Row) -> Result<Director, ApiError> {
    Ok(Director {
        id_director: row
            .try_get::<i32, _>("IdDirector")
            .map_err(interno)?
            .ok_or_else(|| interno("IdDirector nulo"))?,
        nombre: row.try_get::<&str, _>("Nombre").map_err(interno)?.map(String::from),
        pais: row.try_get::<&str, _>("Pais").map_err(interno)?.map(String::from),
    })
}

async fn listar(State(cfg): App) -> Result<Json<Vec<Director>>, ApiError> {
    let mut db = conectar(&cfg).await?;
    let rows = db
        .query("SELECT IdDirector, Nombre, Pais FROM dbo.DIRECTOR ORDER BY IdDirector", &[])
        .await.map_err(interno)?
        .into_first_result().await.map_err(interno)?;
    Ok(Json(rows.iter().map(leer).collect::<Result<_, _>>()?))
}

async fn obtener(State(cfg): App, Path(id): Path<i32>) -> Result<Json<Director>, ApiError> {
    validar_id(id)?;
    let mut db = conectar(&cfg).await?;
    let row = db
        .query("SELECT IdDirector, Nombre, Pais FROM dbo.DIRECTOR WHERE IdDirector = @P1", &[&id])
        .await.map_err(interno)?
        .into_row().await.map_err(interno)?
        .ok_or(NO_EXISTE)?;
    Ok(Json(leer(&row)?))
}

async fn crear(State(cfg): App, Json(d): Json<Nuevo>) -> Result<(StatusCode, Json<Director>), ApiError> {
    validar_id(d.id_director)?;
    validar_texto(&d.nombre)?;
    validar_texto(&d.pais)?;
    let mut db = conectar(&cfg).await?;
    // La tabla no tiene llave primaria, así que se revisa el duplicado aquí
    let r = db
        .execute(
            "INSERT INTO dbo.DIRECTOR (IdDirector, Nombre, Pais) SELECT @P1, @P2, @P3 \
             WHERE NOT EXISTS (SELECT 1 FROM dbo.DIRECTOR WITH (UPDLOCK, HOLDLOCK) WHERE IdDirector = @P1)",
            &[&d.id_director, &d.nombre.as_deref(), &d.pais.as_deref()],
        )
        .await.map_err(interno)?;
    if r.total() == 0 {
        return Err(ApiError(StatusCode::CONFLICT, "Ese IdDirector ya existe"));
    }
    let creado = Director { id_director: d.id_director, nombre: d.nombre, pais: d.pais };
    Ok((StatusCode::CREATED, Json(creado)))
}

async fn actualizar(State(cfg): App, Path(id): Path<i32>, Json(d): Json<Datos>) -> Result<Json<Director>, ApiError> {
    validar_id(id)?;
    validar_texto(&d.nombre)?;
    validar_texto(&d.pais)?;
    let mut db = conectar(&cfg).await?;
    let r = db
        .execute(
            "UPDATE dbo.DIRECTOR SET Nombre = @P1, Pais = @P2 WHERE IdDirector = @P3",
            &[&d.nombre.as_deref(), &d.pais.as_deref(), &id],
        )
        .await.map_err(interno)?;
    if r.total() == 0 {
        return Err(NO_EXISTE);
    }
    Ok(Json(Director { id_director: id, nombre: d.nombre, pais: d.pais }))
}

async fn eliminar(State(cfg): App, Path(id): Path<i32>) -> Result<StatusCode, ApiError> {
    validar_id(id)?;
    let mut db = conectar(&cfg).await?;
    let r = db
        .execute("DELETE FROM dbo.DIRECTOR WHERE IdDirector = @P1", &[&id])
        .await.map_err(interno)?;
    if r.total() == 0 {
        return Err(NO_EXISTE);
    }
    Ok(StatusCode::NO_CONTENT)
}

fn var(nombre: &str) -> String {
    std::env::var(nombre).unwrap_or_else(|_| panic!("Falta {nombre} en .env"))
}

#[tokio::main]
async fn main() {
    dotenvy::dotenv().ok();

    let mut config = Config::new();
    config.host(var("DB_SERVER"));
    config.port(var("DB_PORT").parse().expect("DB_PORT inválido"));
    config.database(var("DB_NAME"));
    config.authentication(AuthMethod::sql_server(var("DB_USER"), var("DB_PASSWORD")));
    config.trust_cert();

    let app = Router::new()
        .route("/api/directores", get(listar).post(crear))
        .route("/api/directores/:id", get(obtener).put(actualizar).delete(eliminar))
        .with_state(Arc::new(config));

    let dir = format!("127.0.0.1:{}", var("PORT"));
    let listener = tokio::net::TcpListener::bind(&dir).await.expect("Puerto ocupado");
    println!("API en http://{dir}/api/directores");
    axum::serve(listener, app).await.expect("Error del servidor");
}
