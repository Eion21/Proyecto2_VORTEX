//! Pool de conexiones a SQL Server y utilidades de lectura de filas Tiberius.
//!
//! Decisiones de Tiberius 0.12 documentadas aquí:
//!
//! * Se compila con las features `rustls` + `tds73` + `rust_decimal` + `chrono`
//!   + `tokio`, por lo que:
//!   - `row.try_get::<rust_decimal::Decimal, _>("col")` funciona sobre columnas
//!     `DECIMAL/NUMERIC` (todas las de dinero del esquema son `DECIMAL`).
//!   - `row.try_get::<chrono::NaiveDateTime, _>("col")` cubre `DATETIME`,
//!     `DATETIME2` y `SMALLDATETIME`; `NaiveDate` cubre `DATE`; `NaiveTime`
//!     cubre `TIME`; `chrono::DateTime<Utc>` cubre `DATETIMEOFFSET`.
//! * `get_column_value` no duplica esa lógica frágil a mano: para los tipos de
//!   fecha/hora y `numeric` usa conversores propios basados en chrono y
//!   `rust_decimal` (los mismos que usa Tiberius internamente), de modo que no
//!   dependemos de `Row` dentro de la función (la firma del contrato recibe un
//!   `ColumnData`). El detalle IMPORTANTE es que `ColumnData::DateTime2` guarda
//!   `Date` (días desde 0001-01-01) y `Time` (incrementos de 10^-scale s), y
//!   `ColumnData::DateTime` guarda días desde 1900-01-01 con fragmentos de
//!   1/300 s: esas dos bases distintas son la causa clásica de fechas
//!   desfasadas, por eso se convierten explícitamente.
//! * `row_to_json` recorre `row.cells()` (que empareja `Column` + `ColumnData`
//!   en el orden de las columnas), lo que evita índices mágicos y usa el mismo
//!   conversor dinámico de `get_column_value`.
//! * Con TLS `rustls` el nivel de cifrado por defecto es `Required`; si
//!   `DB_TRUST_CERT=true` se acepta el certificado autofirmado del contenedor
//!   oficial de SQL Server 2022 (imprescindible en Docker local).
//!
//! Regla de oro: los valores de usuario SIEMPRE viajan como parámetros
//! (`@P1`, `@P2`, ...) o con `Query::bind`; nunca concatenados en el SQL.

// Los helpers de lectura (`row_*`, `dec_to_f64`, `resultset_to_table`, …) son
// API pública exigida por el contrato §1.3 y los consumen los cuatro módulos de
// `routes/`; como no todos los endpoints usan todos los helpers, `dead_code` se
// silencia a nivel de módulo en lugar de función por función.
#![allow(dead_code)]

use std::time::Duration;

use bb8::Pool;
use bb8_tiberius::ConnectionManager;
use chrono::{DateTime, Datelike, NaiveDate, NaiveDateTime, NaiveTime, Timelike, Utc};
use rust_decimal::Decimal;
use serde_json::{Map, Value};
use tiberius::{AuthMethod, ColumnData, Config as TiberiusConfig, EncryptionLevel, Row};

use crate::config::Config;
use crate::error::AppError;

/// Pool de conexiones Tiberius compartido por todos los handlers.
pub type DbPool = bb8::Pool<bb8_tiberius::ConnectionManager>;

/// Formato de fecha/hora usado en las respuestas JSON de la API.
pub const DATETIME_FORMAT: &str = "%Y-%m-%d %H:%M:%S";

/// Crea el pool de conexiones a SQL Server.
///
/// `bb8` abre `min_idle` conexiones antes de devolver el pool, así que un
/// `Err` aquí significa que la base no está accesible o las credenciales son
/// incorrectas: el arranque debe fallar rápido y con un mensaje claro.
pub async fn create_pool(cfg: &Config) -> Result<DbPool, AppError> {
    let manager = ConnectionManager::new(build_tiberius_config(cfg));

    let pool = Pool::builder()
        .max_size(16)
        .min_idle(Some(1))
        .connection_timeout(Duration::from_secs(15))
        .test_on_check_out(true)
        .build(manager)
        .await
        .map_err(|err| {
            AppError::Internal(format!(
                "No se pudo conectar a SQL Server en {}:{} (base {}): {}",
                cfg.db_host, cfg.db_port, cfg.db_name, err
            ))
        })?;

    tracing::info!(
        "pool de conexiones listo: {} conexión(es) disponibles",
        pool.state().connections
    );

    Ok(pool)
}

/// Construye la configuración de Tiberius a partir de nuestra `Config`.
///
/// `EncryptionLevel::Required` es el valor por defecto con `rustls`; el
/// certificado del contenedor de SQL Server 2022 es autofirmado, por eso
/// `DB_TRUST_CERT=true` activa `trust_cert()`.
pub fn build_tiberius_config(cfg: &Config) -> TiberiusConfig {
    let mut tcfg = TiberiusConfig::new();
    tcfg.host(&cfg.db_host);
    tcfg.port(cfg.db_port);
    tcfg.database(&cfg.db_name);
    tcfg.authentication(AuthMethod::sql_server(&cfg.db_user, &cfg.db_password));
    tcfg.application_name("vortex-backend");
    tcfg.encryption(EncryptionLevel::Required);
    if cfg.db_trust_cert {
        tcfg.trust_cert();
    }
    tcfg
}

/// Verifica que la BD responde con una consulta real de mínimo privilegio.
///
/// Usa `EXEC dbo.sp_listar_zonas_envio`, que solo requiere `EXECUTE` sobre un
/// SP con `GRANT` para `rl_vortex_app`; así `/api/health` prueba credenciales,
/// permisos y conectividad sin leer tablas base directamente.
pub async fn ping(pool: &DbPool) -> Result<(), AppError> {
    let mut conn = pool.get().await?;
    let stream = conn.query("EXEC dbo.sp_listar_zonas_envio", &[]).await?;
    let rows = stream.into_first_result().await?;
    tracing::debug!("health: sp_listar_zonas_envio devolvió {} fila(s)", rows.len());
    Ok(())
}

// ---------------------------------------------------------------------------
// Conversión de `Decimal` (Tiberius / rust_decimal) a f64
// ---------------------------------------------------------------------------

/// Convierte un `Decimal` opcional a `f64` (0.0 si es NULL).
///
/// Se usa `to_string()` + `parse()` porque `Decimal as f64` vía `ToPrimitive`
/// puede truncar en escalas altas; con `DECIMAL(12,2)` ambos caminos coinciden,
/// pero el parseo conserva exactamente el valor textual para cualquier escala.
pub fn dec_to_f64(d: Option<Decimal>) -> f64 {
    match d {
        Some(value) => decimal_to_f64(value),
        None => 0.0,
    }
}

fn decimal_to_f64(value: Decimal) -> f64 {
    use std::str::FromStr;
    f64::from_str(&value.to_string()).unwrap_or(0.0)
}

// ---------------------------------------------------------------------------
// Lectura tolerante de columnas
// ---------------------------------------------------------------------------
// Todos los helpers son "tolerantes": si la columna no existe o el tipo no es
// el esperado, devuelven el valor neutro ("" / 0 / false / None) en lugar de
// entrar en pánico. Los handlers de `routes/` reciben entonces JSON completo y
// nunca un 500 por una columna opcional que un SP no devolvió.

/// Busca el `ColumnData` de una columna por nombre (case-insensitive).
fn cell<'a>(row: &'a Row, col: &str) -> Option<&'a ColumnData<'static>> {
    row.cells()
        .find(|(column, _)| column.name().eq_ignore_ascii_case(col))
        .map(|(_, data)| data)
}

/// `String` de una columna; `""` si es NULL o no convertible.
pub fn row_str(row: &Row, col: &str) -> String {
    row_opt_str(row, col).unwrap_or_default()
}

/// `Option<String>` de una columna.
pub fn row_opt_str(row: &Row, col: &str) -> Option<String> {
    if let Ok(value) = row.try_get::<&str, _>(col) {
        return value.map(|s| s.to_string());
    }
    // Columnas no textuales (un SP puede devolver un id en un campo esperado
    // como texto): se cae al conversor dinámico.
    match cell(row, col) {
        Some(data) => match get_column_value(data) {
            Value::Null => None,
            Value::String(s) => Some(s),
            other => Some(other.to_string()),
        },
        None => None,
    }
}

/// `i32` de una columna; `0` si es NULL o no convertible.
pub fn row_i32(row: &Row, col: &str) -> i32 {
    row_opt_i32(row, col).unwrap_or(0)
}

/// `Option<i32>` de una columna (acepta `tinyint`/`smallint`/`int`).
pub fn row_opt_i32(row: &Row, col: &str) -> Option<i32> {
    if let Ok(Some(value)) = row.try_get::<i32, _>(col) {
        return Some(value);
    }
    if let Ok(Some(value)) = row.try_get::<i16, _>(col) {
        return Some(i32::from(value));
    }
    if let Ok(Some(value)) = row.try_get::<u8, _>(col) {
        return Some(i32::from(value));
    }
    if let Ok(Some(value)) = row.try_get::<i64, _>(col) {
        return i32::try_from(value).ok();
    }
    cell(row, col).and_then(|data| match get_column_value(data) {
        Value::Number(n) => n.as_i64().and_then(|v| i32::try_from(v).ok()),
        Value::String(s) => s.parse::<i32>().ok(),
        _ => None,
    })
}

/// `i64` de una columna; `0` si es NULL o no convertible.
pub fn row_i64(row: &Row, col: &str) -> i64 {
    row_opt_i64(row, col).unwrap_or(0)
}

/// `Option<i64>` de una columna.
pub fn row_opt_i64(row: &Row, col: &str) -> Option<i64> {
    if let Ok(Some(value)) = row.try_get::<i64, _>(col) {
        return Some(value);
    }
    if let Ok(Some(value)) = row.try_get::<i32, _>(col) {
        return Some(i64::from(value));
    }
    if let Ok(Some(value)) = row.try_get::<i16, _>(col) {
        return Some(i64::from(value));
    }
    cell(row, col).and_then(|data| match get_column_value(data) {
        Value::Number(n) => n.as_i64(),
        Value::String(s) => s.parse::<i64>().ok(),
        _ => None,
    })
}

/// `bool` de una columna; `false` si es NULL o no convertible.
pub fn row_bool(row: &Row, col: &str) -> bool {
    row_opt_bool(row, col).unwrap_or(false)
}

/// `Option<bool>` de una columna (acepta `BIT` y también 0/1 numérico).
pub fn row_opt_bool(row: &Row, col: &str) -> Option<bool> {
    if let Ok(value) = row.try_get::<bool, _>(col) {
        return value;
    }
    cell(row, col).and_then(|data| match get_column_value(data) {
        Value::Bool(b) => Some(b),
        Value::Number(n) => n.as_i64().map(|v| v != 0),
        Value::String(s) => match s.to_ascii_lowercase().as_str() {
            "1" | "true" | "t" | "yes" => Some(true),
            "0" | "false" | "f" | "no" => Some(false),
            _ => None,
        },
        _ => None,
    })
}

/// `f64` de una columna; `0.0` si es NULL o no convertible.
///
/// Acepta columnas `DECIMAL/NUMERIC`, `FLOAT` y también enteros, de modo que
/// los reportes no dependan de que el SP devuelva exactamente un `FLOAT`.
pub fn row_f64(row: &Row, col: &str) -> f64 {
    row_opt_f64(row, col).unwrap_or(0.0)
}

/// `Option<f64>` de una columna (acepta `DECIMAL/NUMERIC/FLOAT/int`).
pub fn row_opt_f64(row: &Row, col: &str) -> Option<f64> {
    if let Ok(Some(value)) = row.try_get::<Decimal, _>(col) {
        return Some(decimal_to_f64(value));
    }
    if let Ok(Some(value)) = row.try_get::<f64, _>(col) {
        return Some(value);
    }
    if let Ok(Some(value)) = row.try_get::<f32, _>(col) {
        return Some(f64::from(value));
    }
    if let Ok(Some(value)) = row.try_get::<i32, _>(col) {
        return Some(f64::from(value));
    }
    if let Ok(Some(value)) = row.try_get::<i64, _>(col) {
        return Some(value as f64);
    }
    cell(row, col).and_then(|data| match get_column_value(data) {
        Value::Number(n) => n.as_f64(),
        Value::String(s) => s.parse::<f64>().ok(),
        _ => None,
    })
}

/// Fecha/hora de una columna en formato `%Y-%m-%d %H:%M:%S`; `""` si NULL.
pub fn row_datetime_str(row: &Row, col: &str) -> String {
    row_opt_datetime_str(row, col).unwrap_or_default()
}

/// `Option<String>` de fecha/hora en formato `%Y-%m-%d %H:%M:%S`.
///
/// Intenta `NaiveDateTime` (DATETIME / DATETIME2 / SMALLDATETIME), luego
/// `NaiveDate` (DATE) y por último `DateTime<Utc>` (DATETIMEOFFSET).
pub fn row_opt_datetime_str(row: &Row, col: &str) -> Option<String> {
    if let Ok(Some(value)) = row.try_get::<NaiveDateTime, _>(col) {
        return Some(format_datetime(value));
    }
    if let Ok(Some(value)) = row.try_get::<NaiveDate, _>(col) {
        return Some(value.format("%Y-%m-%d").to_string());
    }
    if let Ok(Some(value)) = row.try_get::<DateTime<Utc>, _>(col) {
        return Some(format_datetime(value.naive_utc()));
    }
    if let Ok(Some(value)) = row.try_get::<NaiveTime, _>(col) {
        return Some(value.format("%H:%M:%S").to_string());
    }
    match cell(row, col) {
        Some(data) => match get_column_value(data) {
            Value::String(s) => Some(s),
            Value::Null => None,
            _ => None,
        },
        None => None,
    }
}

fn format_datetime(value: NaiveDateTime) -> String {
    value.format(DATETIME_FORMAT).to_string()
}

// ---------------------------------------------------------------------------
// Conversión dinámica columna → JSON
// ---------------------------------------------------------------------------

/// Convierte un valor `ColumnData` de Tiberius a `serde_json::Value`.
///
/// * Enteros (`U8`, `I16`, `I32`, `I64`, `Bit`) → número / booleano.
/// * `F32`/`F64` → número.
/// * `String`/`Xml` → string.
/// * `Numeric` (DECIMAL/NUMERIC) → número `f64` (las columnas de dinero del
///   esquema son `DECIMAL(12,2)`, exactas en `f64`); si el valor excediera el
///   rango representable se emite como string para no perder precisión.
/// * Fechas/horas → string ISO-8601 (`YYYY-MM-DD HH:MM:SS`).
/// * `Guid`/`Binary` → string (hex/uuid) para que el JSON sea serializable.
/// * NULL → `Value::Null`.
pub fn get_column_value(val: &ColumnData<'_>) -> Value {
    match val {
        ColumnData::U8(Some(v)) => Value::from(*v),
        ColumnData::I16(Some(v)) => Value::from(*v),
        ColumnData::I32(Some(v)) => Value::from(*v),
        ColumnData::I64(Some(v)) => Value::from(*v),
        ColumnData::F32(Some(v)) => serde_json::Number::from_f64(f64::from(*v))
            .map(Value::Number)
            .unwrap_or(Value::Null),
        ColumnData::F64(Some(v)) => serde_json::Number::from_f64(*v)
            .map(Value::Number)
            .unwrap_or(Value::Null),
        ColumnData::Bit(Some(v)) => Value::Bool(*v),
        ColumnData::String(Some(v)) => Value::String(v.to_string()),
        ColumnData::Guid(Some(v)) => Value::String(v.to_string()),
        // `XmlData::into_string` consume el valor, pero aquí solo tenemos una
        // referencia (`&Cow<XmlData>`): `XmlData` implementa `Display`, así que
        // se serializa a texto sin moverlo.
        ColumnData::Xml(Some(v)) => Value::String(v.to_string()),
        ColumnData::Binary(Some(v)) => {
            // Los binarios del esquema son hashes/adjuntos pequeños; se emiten
            // como cadena hex para que el JSON siga siendo válido.
            let mut hex = String::with_capacity(v.len() * 2);
            for byte in v.iter() {
                use std::fmt::Write as _;
                let _ = write!(hex, "{byte:02x}");
            }
            Value::String(hex)
        }
        ColumnData::Numeric(Some(n)) => numeric_to_json(n.value(), n.scale()),
        ColumnData::DateTime(Some(v)) => shift_json(datetime_from_parts(
            v.days(),
            1900,
            v.seconds_fragments() as u64,
            300,
        )),
        // OJO: en TDS `smalldatetime` guarda MINUTOS desde medianoche (Tiberius
        // llama `seconds_fragments` al campo, pero su propio conversor multiplica
        // por 60 para obtener segundos). Interpretarlo como 1/300 s desfasa la
        // hora por completo.
        ColumnData::SmallDateTime(Some(v)) => shift_json(datetime_from_minutes(
            i32::from(v.days()),
            1900,
            u32::from(v.seconds_fragments()),
        )),
        ColumnData::Time(Some(v)) => time_to_json(v.increments(), u32::from(v.scale())),
        ColumnData::Date(Some(v)) => date_to_json(v.days()),
        ColumnData::DateTime2(Some(v)) => {
            let date = date_to_naive_date(v.date().days());
            let time = time_from_increments(v.time().increments(), u32::from(v.time().scale()));
            match (date, time) {
                (Some(d), Some(t)) => Value::String(format_datetime(NaiveDateTime::new(d, t))),
                _ => Value::Null,
            }
        }
        ColumnData::DateTimeOffset(Some(v)) => {
            let date = date_to_naive_date(v.datetime2().date().days());
            let time = time_from_increments(
                v.datetime2().time().increments(),
                u32::from(v.datetime2().time().scale()),
            );
            match (date, time) {
                (Some(d), Some(t)) => {
                    let naive = NaiveDateTime::new(d, t);
                    // Se normaliza a UTC usando el offset en minutos.
                    let utc = naive - chrono::Duration::minutes(i64::from(v.offset()));
                    Value::String(format_datetime(utc))
                }
                _ => Value::Null,
            }
        }
        _ => Value::Null,
    }
}

fn shift_json(value: Option<NaiveDateTime>) -> Value {
    match value {
        Some(dt) => Value::String(format_datetime(dt)),
        None => Value::Null,
    }
}

fn numeric_to_json(value: i128, scale: u8) -> Value {
    match Decimal::try_from_i128_with_scale(value, u32::from(scale)) {
        Ok(decimal) => {
            let as_f64 = decimal_to_f64(decimal);
            if as_f64.is_finite() {
                serde_json::Number::from_f64(as_f64)
                    .map(Value::Number)
                    .unwrap_or_else(|| Value::String(decimal.to_string()))
            } else {
                Value::String(decimal.to_string())
            }
        }
        Err(_) => Value::String(format!("{value}e-{scale}")),
    }
}

/// `DATETIME`/`SMALLDATETIME`: días desde `base_year` (1900) y fragmentos de
/// `1/fragments_per_second` de segundo.
fn datetime_from_parts(
    days: i32,
    base_year: i32,
    fragments: u64,
    fragments_per_second: u64,
) -> Option<NaiveDateTime> {
    let base = NaiveDate::from_ymd_opt(base_year, 1, 1)?;
    let date = base.checked_add_signed(chrono::Duration::days(i64::from(days)))?;
    let nanos = (fragments as f64 / fragments_per_second as f64 * 1_000_000_000.0).round() as i64;
    let time = NaiveTime::from_num_seconds_from_midnight_opt(
        (nanos / 1_000_000_000) as u32,
        (nanos % 1_000_000_000) as u32,
    )?;
    Some(NaiveDateTime::new(date, time))
}

/// `SMALLDATETIME`: días desde `base_year` (1900) y MINUTOS desde medianoche.
fn datetime_from_minutes(days: i32, base_year: i32, minutes: u32) -> Option<NaiveDateTime> {
    let base = NaiveDate::from_ymd_opt(base_year, 1, 1)?;
    let date = base.checked_add_signed(chrono::Duration::days(i64::from(days)))?;
    let seconds = minutes.checked_mul(60)?;
    if seconds >= 86_400 {
        return None;
    }
    let time = NaiveTime::from_num_seconds_from_midnight_opt(seconds, 0)?;
    Some(NaiveDateTime::new(date, time))
}

/// `DATE`: días desde 0001-01-01.
fn date_to_naive_date(days: u32) -> Option<NaiveDate> {
    NaiveDate::from_ymd_opt(1, 1, 1)?.checked_add_signed(chrono::Duration::days(i64::from(days)))
}

fn date_to_json(days: u32) -> Value {
    match date_to_naive_date(days) {
        Some(date) => Value::String(date.format("%Y-%m-%d").to_string()),
        None => Value::Null,
    }
}

/// `TIME`: incrementos de `10^-scale` segundos desde medianoche.
fn time_from_increments(increments: u64, scale: u32) -> Option<NaiveTime> {
    // `increments` cuenta unidades de 10^-scale segundos. Se separan segundos y
    // nanosegundos ANTES de convertir a u32: el total de nanosegundos de un día
    // (8.64e13) no cabe en u32 y truncarlo devolvía `None` para casi toda hora.
    let nanos = u128::from(increments).checked_mul(10u128.pow(9u32.saturating_sub(scale.min(9))))?;

    const NANOS_PER_SECOND: u128 = 1_000_000_000;
    let seconds = nanos / NANOS_PER_SECOND;
    let subsec_nanos = (nanos % NANOS_PER_SECOND) as u32;

    if seconds >= 86_400 {
        return None;
    }
    NaiveTime::from_num_seconds_from_midnight_opt(seconds as u32, subsec_nanos)
}

fn time_to_json(increments: u64, scale: u32) -> Value {
    match time_from_increments(increments, scale) {
        Some(time) => Value::String(format!(
            "{:02}:{:02}:{:02}",
            time.hour(),
            time.minute(),
            time.second()
        )),
        None => Value::Null,
    }
}

/// Convierte una fila completa a un mapa JSON ordenado por columnas.
pub fn row_to_json(row: &Row) -> Map<String, Value> {
    let mut map = Map::with_capacity(row.columns().len());
    for (column, data) in row.cells() {
        map.insert(column.name().to_string(), get_column_value(data));
    }
    map
}

/// Extrae `(columnas, filas)` de un resultset: ideal para R1–R10 y CSV.
///
/// Las columnas se obtienen del primer row (todos los rows del mismo resultset
/// comparten metadatos en TDS). Si el resultset está vacío se devuelve
/// `(vec![], vec![])`.
pub fn resultset_to_table(rows: &[Row]) -> (Vec<String>, Vec<Map<String, Value>>) {
    let columns: Vec<String> = match rows.first() {
        Some(first) => first.columns().iter().map(|c| c.name().to_string()).collect(),
        None => Vec::new(),
    };
    let table = rows.iter().map(row_to_json).collect();
    (columns, table)
}

/// `true` si el día `days` desde 0001-01-01 es válido (ayuda en tests).
#[doc(hidden)]
pub fn date_is_valid(days: u32) -> bool {
    date_to_naive_date(days).is_some()
}

/// Año de una fecha naive (atajo usado por reportes).
pub fn year_of(dt: NaiveDateTime) -> i32 {
    dt.year()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dec_to_f64_handles_none_and_values() {
        assert_eq!(dec_to_f64(None), 0.0);
        assert_eq!(dec_to_f64(Some(Decimal::new(12345, 2))), 123.45);
        assert_eq!(dec_to_f64(Some(Decimal::new(-500, 1))), -50.0);
        assert_eq!(dec_to_f64(Some(Decimal::new(0, 2))), 0.0);
    }

    #[test]
    fn column_value_scalars() {
        assert_eq!(get_column_value(&ColumnData::U8(Some(7))), Value::from(7));
        assert_eq!(get_column_value(&ColumnData::I16(Some(-2))), Value::from(-2));
        assert_eq!(get_column_value(&ColumnData::I32(Some(42))), Value::from(42));
        assert_eq!(get_column_value(&ColumnData::I64(Some(9_000_000_000))), Value::from(9_000_000_000i64));
        assert_eq!(get_column_value(&ColumnData::Bit(Some(true))), Value::Bool(true));
        assert_eq!(
            get_column_value(&ColumnData::String(Some("VortexDB".into()))),
            Value::String("VortexDB".into())
        );
        assert_eq!(get_column_value(&ColumnData::I32(None)), Value::Null);
        assert_eq!(get_column_value(&ColumnData::Bit(None)), Value::Null);
    }

    #[test]
    fn column_value_decimals_are_numbers() {
        // DECIMAL(12,2) 1234.56 -> Numeric{ value: 123456, scale: 2 }
        let dec = ColumnData::Numeric(Some(tiberius::numeric::Numeric::new_with_scale(123_456, 2)));
        let json = get_column_value(&dec);
        assert_eq!(json.as_f64(), Some(1234.56));

        let neg = ColumnData::Numeric(Some(tiberius::numeric::Numeric::new_with_scale(-5_05, 2)));
        assert_eq!(get_column_value(&neg).as_f64(), Some(-5.05));

        // NULL decimal -> null, no 0.0 (para distinguir "sin dato" de "cero").
        assert_eq!(get_column_value(&ColumnData::Numeric(None)), Value::Null);
    }

    #[test]
    fn datetime_and_date_conversions_use_correct_epochs() {
        // DATETIME: 2026-01-02 08:11:00 -> días desde 1900-01-01.
        let date = NaiveDate::from_ymd_opt(2026, 1, 2).unwrap();
        let days = date
            .signed_duration_since(NaiveDate::from_ymd_opt(1900, 1, 1).unwrap())
            .num_days() as i32;
        let seconds_since_midnight = 8 * 3600 + 11 * 60; // 08:11:00
        let fragments = (seconds_since_midnight * 300) as u32;
        let value = get_column_value(&ColumnData::DateTime(Some(tiberius::time::DateTime::new(
            days, fragments,
        ))));
        assert_eq!(value, Value::String("2026-01-02 08:11:00".to_string()));

        // DATE: días desde 0001-01-01 (¡otra base distinta!).
        let days_from_year_one = date
            .signed_duration_since(NaiveDate::from_ymd_opt(1, 1, 1).unwrap())
            .num_days() as u32;
        let date_value = get_column_value(&ColumnData::Date(Some(tiberius::time::Date::new(
            days_from_year_one,
        ))));
        assert_eq!(date_value, Value::String("2026-01-02".to_string()));

        // DATETIME2 con escala 0: incrementos de 1 s.
        let dt2 = tiberius::time::DateTime2::new(
            tiberius::time::Date::new(days_from_year_one),
            tiberius::time::Time::new(29_460, 0), // 08:11:00
        );
        assert_eq!(
            get_column_value(&ColumnData::DateTime2(Some(dt2))),
            Value::String("2026-01-02 08:11:00".to_string())
        );
    }

    #[test]
    fn smalldatetime_and_time_conversions() {
        let date = NaiveDate::from_ymd_opt(2026, 3, 15).unwrap();
        let days = date
            .signed_duration_since(NaiveDate::from_ymd_opt(1900, 1, 1).unwrap())
            .num_days() as u16;
        // smalldatetime: el campo de hora son MINUTOS desde medianoche (13:45 = 825).
        let minutes = 13 * 60 + 45;
        let small = get_column_value(&ColumnData::SmallDateTime(Some(
            tiberius::time::SmallDateTime::new(days, minutes as u16),
        )));
        assert_eq!(small, Value::String("2026-03-15 13:45:00".to_string()));

        // time(7): 45296 s = 12:34:56 -> increments = 45296 * 10^7.
        let time = get_column_value(&ColumnData::Time(Some(tiberius::time::Time::new(
            452_960_000_000,
            7,
        ))));
        // 45296 s = 12:34:56
        assert_eq!(time, Value::String("12:34:56".to_string()));
    }

    #[test]
    fn binary_is_hex_and_xml_is_text() {
        let bin = ColumnData::Binary(Some(vec![0xde, 0xad, 0xbe, 0xef].into()));
        assert_eq!(get_column_value(&bin), Value::String("deadbeef".into()));

        let xml = ColumnData::Xml(Some(std::borrow::Cow::Owned(
            tiberius::xml::XmlData::new("<a>1</a>"),
        )));
        assert_eq!(get_column_value(&xml), Value::String("<a>1</a>".into()));
    }

    #[test]
    fn time_helpers_bounds() {
        assert!(time_from_increments(0, 7).is_some());
        // Un día completo en escala 0 = 86400 s -> fuera de rango (medianoche del día siguiente).
        assert!(time_from_increments(86_400, 0).is_none());
        assert!(date_is_valid(0));
        assert!(date_is_valid(
            NaiveDate::from_ymd_opt(2026, 11, 27)
                .unwrap()
                .signed_duration_since(NaiveDate::from_ymd_opt(1, 1, 1).unwrap())
                .num_days() as u32
        ));
    }

    #[test]
    fn format_datetime_matches_contract() {
        let dt = NaiveDate::from_ymd_opt(2026, 12, 31)
            .unwrap()
            .and_hms_opt(23, 59, 59)
            .unwrap();
        assert_eq!(format_datetime(dt), "2026-12-31 23:59:59");
        assert_eq!(year_of(dt), 2026);
    }
}
