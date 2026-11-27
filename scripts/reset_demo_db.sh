#!/usr/bin/env bash
# =============================================================================
# VÓRTEX — scripts/reset_demo_db.sh
# -----------------------------------------------------------------------------
# Recrea la base de datos de demostración desde cero y deja listo el login de
# mínimo privilegio que usa el backend Rust.
#
# QUÉ HACE (en este orden)
#   1. Ejecuta sql/01_esquema.sql .. sql/06_reportes.sql dentro del contenedor.
#      El propio 01_esquema.sql recrea VortexDB (DROP + CREATE), así que el
#      script es idempotente: se puede correr las veces que haga falta.
#   2. Crea el LOGIN vortex_app_login (si no existe) y lo mapea al usuario de
#      base de datos vortex_app_user, que 01_esquema.sql ya creó sin LOGIN y
#      agregó al rol rl_vortex_app.
#   3. Imprime un resumen y el comando para levantar el backend.
#
# SEGURIDAD
#   - Las contraseñas NUNCA se escriben en disco: llegan por variable de
#     entorno y el SQL del login se genera en memoria y se pasa por stdin a
#     sqlcmd (printf ... | docker exec -i ...).
#   - Las comillas simples de la contraseña se escapan duplicándolas, para que
#     un password con apóstrofo no rompa el literal T-SQL.
#
# USO
#   export MSSQL_SA_PASSWORD='<TuPasswordFuerte!2026>'
#   export VORTEX_APP_PASSWORD='<VortexAppPassword>'
#   ./scripts/reset_demo_db.sh
#
# VARIABLES
#   Obligatorias:
#     MSSQL_SA_PASSWORD    contraseña del usuario sa del contenedor SQL Server.
#     VORTEX_APP_PASSWORD  contraseña del login de aplicación (la misma que se
#                          pone en DB_PASSWORD dentro de backend/.env).
#   Opcionales:
#     MSSQL_CONTAINER      nombre del contenedor (default: vortex-mssql).
#     SQL_DIR              carpeta con los scripts .sql (default: <raíz>/sql).
#
# DETALLE DEL ESCAPE DE COMILLAS
#   T-SQL delimita cadenas con comillas simples y las escapa duplicándolas.
#   Por eso el password se interpola con:
#       '"${VORTEX_APP_PASSWORD//\'/\'\'}"'
#   que reemplaza cada ' por '' antes de armar el literal N'...'.
# =============================================================================

set -euo pipefail

# ── Rutas ────────────────────────────────────────────────────────────────────
# Raíz del repo resuelta desde la ubicación del propio script, para que
# funcione sin importar el directorio desde el que se invoque.
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# ── Valores por defecto ──────────────────────────────────────────────────────
MSSQL_CONTAINER="${MSSQL_CONTAINER:-vortex-mssql}"
SQL_DIR="${SQL_DIR:-$REPO_ROOT/sql}"
SQLCMD="/opt/mssql-tools18/bin/sqlcmd"

# ── Validación de variables obligatorias ─────────────────────────────────────
faltantes=()
[ -n "${MSSQL_SA_PASSWORD:-}" ]    || faltantes+=("MSSQL_SA_PASSWORD")
[ -n "${VORTEX_APP_PASSWORD:-}" ]  || faltantes+=("VORTEX_APP_PASSWORD")

if [ "${#faltantes[@]}" -gt 0 ]; then
    echo "ERROR: faltan variables de entorno obligatorias: ${faltantes[*]}" >&2
    echo "" >&2
    echo "Exportalas antes de ejecutar el script, por ejemplo:" >&2
    echo "  export MSSQL_SA_PASSWORD='<TuPasswordFuerte!2026>'" >&2
    echo "  export VORTEX_APP_PASSWORD='<VortexAppPassword>'" >&2
    echo "  ./scripts/reset_demo_db.sh" >&2
    exit 1
fi

if [ ! -d "$SQL_DIR" ]; then
    echo "ERROR: no existe el directorio de scripts SQL: $SQL_DIR" >&2
    echo "Definí SQL_DIR apuntando a la carpeta sql/ del repositorio." >&2
    exit 1
fi

# ── Utilidad: ejecuta un script .sql dentro del contenedor ───────────────────
# -C  confía en el certificado autofirmado del contenedor
# -I  QUOTED_IDENTIFIER ON (obligatorio para los índices filtrados)
# -b  aborta con código != 0 ante el primer error
# -f 65001  entrada en UTF-8 (acentos y ₡ de los scripts)
ejecutar_sql() {
    local archivo="$1"
    if [ ! -f "$archivo" ]; then
        echo "ERROR: no se encontró el script requerido: $archivo" >&2
        exit 1
    fi
    echo ">>> $(basename "$archivo")"
    docker exec -i "$MSSQL_CONTAINER" \
        "$SQLCMD" -S localhost -U sa -P "$MSSQL_SA_PASSWORD" -C -I -b -f 65001 \
        < "$archivo"
}

echo "=============================================================="
echo " VÓRTEX · reinicio limpio de VortexDB"
echo " Contenedor : $MSSQL_CONTAINER"
echo " Scripts SQL: $SQL_DIR"
echo "=============================================================="

# ── 1. Esquema, datos, SPs, vistas, triggers y reportes (en orden) ───────────
for script in \
    01_esquema.sql \
    02_datos.sql \
    03_procedimientos.sql \
    04_vistas.sql \
    05_triggers.sql \
    06_reportes.sql
do
    ejecutar_sql "$SQL_DIR/$script"
done

# ── 2. Login de aplicación (idempotente) y mapeo al usuario de BD ────────────
# 01_esquema.sql crea el usuario vortex_app_user WITHOUT LOGIN y lo agrega a
# rl_vortex_app; acá sólo se crea el LOGIN del servidor y se vincula.
# No se hace DROP LOGIN: puede fallar si el login tiene sesiones abiertas y no
# es necesario, porque el usuario de BD se reutiliza con ALTER USER.
echo ">>> login de aplicación (vortex_app_login → vortex_app_user)"

# Escapa comillas simples duplicándolas (regla de literales T-SQL).
VORTEX_APP_PASSWORD_SQL="${VORTEX_APP_PASSWORD//\'/\'\'}"

# Si el login ya existe con OTRA contraseña, el script no la cambia (no se hace
# DROP LOGIN porque falla con sesiones abiertas). En ese caso, corregila a mano:
#   ALTER LOGIN vortex_app_login WITH PASSWORD = N'<VORTEX_APP_PASSWORD>';
printf '%s\n' \
    "IF SUSER_ID(N'vortex_app_login') IS NULL" \
    "BEGIN" \
    "    CREATE LOGIN vortex_app_login" \
    "        WITH PASSWORD = N'${VORTEX_APP_PASSWORD_SQL}'," \
    "             CHECK_POLICY = OFF," \
    "             CHECK_EXPIRATION = OFF;" \
    "END;" \
    "GO" \
    "USE VortexDB;" \
    "GO" \
    "ALTER USER vortex_app_user WITH LOGIN = vortex_app_login;" \
    "GO" \
    "PRINT N'LOGIN vortex_app_login vinculado a vortex_app_user.';" \
    "GO" \
| docker exec -i "$MSSQL_CONTAINER" \
    "$SQLCMD" -S localhost -U sa -P "$MSSQL_SA_PASSWORD" -C -I -b -f 65001

# ── 3. Resumen ───────────────────────────────────────────────────────────────
echo "=============================================================="
echo " VortexDB recreada · 45 SPs · login de aplicación listo"
echo "--------------------------------------------------------------"
echo " Recordá que backend/.env debe tener:"
echo "   DB_USER=vortex_app_login"
echo "   DB_PASSWORD=<VORTEX_APP_PASSWORD>   (nunca se versiona)"
echo ""
echo " Levantá el backend con:"
echo "   cd backend && CARGO_TARGET_DIR=/tmp/vortex-target cargo run --release"
echo " Luego abrí:  http://127.0.0.1:3000"
echo "=============================================================="
