# VÓRTEX — Tienda de claves digitales con catálogo 3D

`Proyecto II · Bases de Datos · SQL Server 2022` · Rust/Axum + Frontend ES modules

---

## Resumen

**VÓRTEX** es una tienda de bienes digitales (game keys, gift cards, skins, DLC,
cuentas demo y packs de moneda virtual) con **catálogo 3D navegable**. Todos los
datos son ficticios y los importes se expresan en **₡ CRC (colones costarricenses)**.

Arquitectura en tres capas:

```
SQL Server 2022 (45 SPs + 4 vistas + 2 triggers multi-fila)
        ↑  Tiberius / bb8
Rust + Axum (API REST + estáticos)
        ↑  fetch (credenciales, cookie HttpOnly)
Frontend ES modules (Three.js WebGL, vórtice ASCII en Canvas, tema Arcade/Item Shop)
```

- **Base de datos** (`sql/`): 28 tablas en 3FN, 35 procedimientos en
  `03_procedimientos.sql` + 10 de reportes en `06_reportes.sql` (**45 SPs**),
  4 vistas, 2 triggers de auditoría que procesan **multi-fila**, 6 índices no
  agrupados y seguridad de mínimo privilegio (`rl_vortex_app`).
- **Backend** (`backend/`): API REST con Axum + Tiberius, contraseñas
  **Argon2id**, sesión **JWT HS256** en cookie `HttpOnly`, y servido de los
  estáticos del frontend en el mismo puerto.
- **Frontend** (`frontend/`): módulos ES nativos, pasillo 3D con **Three.js
  WebGL**, **vórtice ASCII** dibujado en Canvas 2D para el hero, y estética
  **Arcade / Item Shop**.

---

## Prerrequisitos

| Requisito | Detalle |
|---|---|
| **Docker** | Imagen `mcr.microsoft.com/mssql/server:2022-latest`. `sqlcmd` ya viene dentro del contenedor en `/opt/mssql-tools18/bin/sqlcmd`. |
| **Rust / Cargo** | **≥ 1.75** (probado con **1.100.0**). |
| **Navegador moderno** | Chromium / Chrome / Edge / Firefox (WebGL habilitado para el pasillo 3D). |

No hace falta instalar `sqlcmd` en el host: todos los comandos lo ejecutan
dentro del contenedor.

---

## Nota importante para discos **exFAT**

Si el repositorio vive en un disco formateado **exFAT** (por ejemplo rutas como
`/run/media/<usuario>/...`), `rustc` puede abortar con un **ICE**:

```
thread 'rustc' panicked at ... compiler unexpectedly panicked
```

Es un problema del sistema de archivos, no del código. **Compilá siempre con el
directorio de artefactos en un filesystem nativo**:

```bash
export CARGO_TARGET_DIR=/tmp/vortex-target
```

Ese `export` (o el prefijo `CARGO_TARGET_DIR=... ` en cada comando) es
obligatorio en este entorno: sin él, `cargo build`, `cargo run` y `cargo test`
pueden fallar de forma intermitente.

---

## Instalación paso a paso

### 1. Levantar SQL Server en Docker

```bash
docker run -d --name vortex-mssql \
  -e "ACCEPT_EULA=Y" \
  -e "MSSQL_SA_PASSWORD=<TuPasswordFuerte!2026>" \
  -p 1433:1433 \
  mcr.microsoft.com/mssql/server:2022-latest
```

Esperá unos segundos hasta que el motor acepte conexiones
(`docker logs -f vortex-mssql` muestra `SQL Server is now ready for client
connections`).

### 2. Crear esquema, datos, SPs, vistas, triggers y reportes

Los scripts se ejecutan **en orden** dentro del contenedor. `01_esquema.sql`
recrea `VortexDB` desde cero, así que la secuencia es idempotente.

```bash
docker exec -i vortex-mssql /opt/mssql-tools18/bin/sqlcmd \
  -S localhost -U sa -P "<SA_PASSWORD>" -C -I -b -f 65001 < sql/01_esquema.sql
```

Repetí el mismo comando para cada script, en este orden:

```bash
for f in 01_esquema.sql 02_datos.sql 03_procedimientos.sql \
         04_vistas.sql 05_triggers.sql 06_reportes.sql; do
  echo ">>> $f"
  docker exec -i vortex-mssql /opt/mssql-tools18/bin/sqlcmd \
    -S localhost -U sa -P "<SA_PASSWORD>" -C -I -b -f 65001 < "sql/$f" || break
done
```

Qué hace cada script:

| Script | Contenido |
|---|---|
| `sql/01_esquema.sql` | **28 tablas** en 3FN, restricciones nombradas, 6 índices no agrupados (§1.4) y el rol `rl_vortex_app` + usuario `vortex_app_user` (mínimo privilegio). |
| `sql/02_datos.sql` | Datos semilla 100 % ficticios con IDs congelados; bloque final de aserciones que **revierte todo** si los totales no concilian. |
| `sql/03_procedimientos.sql` | **35 SPs** de catálogo, carrito, checkout, inventario, cuenta, admin y direcciones + `GRANT EXECUTE` al rol. |
| `sql/04_vistas.sql` | **4 vistas** (`vw_catalogo_disponible`, `vw_inventario_critico`, `vw_resumen_comercial`, `vw_biblioteca_digital_cliente`) + `GRANT SELECT`. |
| `sql/05_triggers.sql` | **2 triggers** de auditoría (`trg_auditoria_precio_producto`, `trg_auditoria_estado_pedido`) que registran **multi-fila** en un solo statement. |
| `sql/06_reportes.sql` | **10 SPs** de reportes **R1–R10** + `GRANT EXECUTE` y las consultas analíticas de contraste. |

Banderas de `sqlcmd`: `-C` confía en el certificado autofirmado, `-I` activa
`QUOTED_IDENTIFIER` (obligatorio para el índice filtrado), `-b` aborta al primer
error y `-f 65001` fuerza UTF-8 (acentos y el símbolo ₡).

### 3. Crear el LOGIN de mínimo privilegio y mapearlo al usuario de BD

`01_esquema.sql` ya creó el usuario `vortex_app_user` (sin login) y el rol
`rl_vortex_app`; los `GRANT EXECUTE` / `GRANT SELECT` viven en `03`, `04` y `06`.
Sólo falta el login del servidor y su vínculo:

```sql
USE master; GO
CREATE LOGIN vortex_app_login WITH PASSWORD = N'<VORTEX_APP_PASSWORD>', CHECK_POLICY = OFF; GO
USE VortexDB; GO
ALTER USER vortex_app_user WITH LOGIN = vortex_app_login; GO
```

Guardá el SQL en un archivo temporal y pasalo por `stdin` para que la contraseña
no quede en el historial de la shell ni en el repositorio:

```bash
docker exec -i vortex-mssql /opt/mssql-tools18/bin/sqlcmd \
  -S localhost -U sa -P "<SA_PASSWORD>" -C -I -b -f 65001 < login.sql
rm -f login.sql
```

> El script `scripts/reset_demo_db.sh` hace los pasos 2 y 3 de una sola vez, sin
> escribir la contraseña a disco.

### 4. Configurar el backend

```bash
cp backend/.env.example backend/.env
```

Completá en `backend/.env`:

- `DB_PASSWORD` → la **misma** contraseña de `<VORTEX_APP_PASSWORD>` del paso 3.
- `JWT_SECRET` → un secreto largo y aleatorio (≥ 32 caracteres), por ejemplo
  `openssl rand -hex 32`.

**NUNCA** commitees `backend/.env`: está en `.gitignore`. La plantilla
versionada es `backend/.env.example`.

### 5. Compilar y abrir

```bash
cd backend
CARGO_TARGET_DIR=/tmp/vortex-target cargo run --release
```

Abrí **<http://127.0.0.1:3000>**. El backend sirve la API y el frontend en el
mismo puerto (no hay un segundo servidor).

---

## Credenciales de demostración

Los hashes semilla de `sql/02_datos.sql` aceptan la contraseña demo
`VortexDemo!2026`.

| Correo | Contraseña | Rol | Qué se puede ver |
|---|---|---|---|
| `admin@vortex.cr` | `VortexDemo!2026` | **ADMIN** | Panel completo en `#admin`: productos, marcas, clientes, inventario crítico, pedidos, auditoría y reportes R1–R10 (con export CSV). |
| `valeria.rodriguez@ejemplo.cr` | `VortexDemo!2026` | **CLIENTE** | Cuenta con pedidos, detalle y comprobante imprimible, biblioteca digital de claves y gestión de direcciones. |

En la pantalla `#acceso` hay **botones de acceso rápido** que cargan cada una de
estas cuentas sin escribir el correo.

---

## Ruta de reproducción de pruebas

### Rust — pruebas unitarias

```bash
cd backend
CARGO_TARGET_DIR=/tmp/vortex-target cargo test
```

Esperado: **42/42 pruebas en verde** (0 fallos). Cubren configuración y
redacción de secretos, conversión de tipos de Tiberius, Argon2id/JWT,
resolución del directorio estático y las regresiones de rutas `/api/...`.

### SQL — batería funcional T1–T12

```bash
docker exec -i vortex-mssql /opt/mssql-tools18/bin/sqlcmd \
  -S localhost -U sa -P "<SA_PASSWORD>" -C -I -b -f 65001 < sql/07_pruebas.sql
```

`sql/07_pruebas.sql` recorre **T1–T12** (compra exitosa y biblioteca digital,
quiebre de stock, atomicidad multi-línea, cancelación idempotente, transiciones
inválidas, precios históricos, duplicados, triggers multi-fila, concurrencia,
seguridad con `EXECUTE AS USER = 'vortex_app_user'` e índices con
`SET STATISTICS IO`). Cada aserción imprime un `PRINT` y lanza `;THROW 510XX` al
fallar: ejecutá con **`-b`** para abortar en el primer fallo.

### SQL — concurrencia en 2 sesiones (cero sobreventa)

`sql/07_prueba_concurrencia_sesiones.sql` es una guía ejecutable para **dos
ventanas simultáneas** (SSMS o dos `sqlcmd`): la sesión A retiene el `UPDLOCK,
ROWLOCK` con `@delay_segundos = 8` y la sesión B compite por la **misma última
unidad**. Resultado esperado: **un solo pedido** y la sesión B rechazada con el
error `50001` (stock insuficiente), sin sobreventa.

La corrida real está transcripta en `docs/evidencia_concurrencia.txt`, con
marcas de tiempo, `existencia = 0` (nunca −1) y la línea de cierre
`CONCURRENCIA OK: SOLO 1 PEDIDO, EXISTENCIA = 0, CERO SOBREVENTA`.

### Índices — evidencia de impacto

```bash
docker exec -i vortex-mssql /opt/mssql-tools18/bin/sqlcmd \
  -S localhost -U sa -P "<SA_PASSWORD>" -C -I -b -f 65001 < scripts/evidencia_indices.sql
```

`scripts/evidencia_indices.sql` compara, para los **6 índices** del contrato
§1.4, la misma consulta representativa **con índice** y **forzada sin índice**
(`WITH (INDEX(0))`), con `SET STATISTICS IO ON`. La diferencia de *logical reads*
en la pestaña de mensajes es la evidencia que se cita en la documentación.

### Reinicio limpio de la demo

```bash
export MSSQL_SA_PASSWORD='<TuPasswordFuerte!2026>'
export VORTEX_APP_PASSWORD='<VORTEX_APP_PASSWORD>'
./scripts/reset_demo_db.sh
```

Recrea `VortexDB`, recarga los datos, deja el login de aplicación listo e
imprime el comando para levantar el backend.

---

## Estructura del repositorio

```
Proyecto2_VORTEX/
├── sql/        8 scripts: esquema, datos, 35 SPs, 4 vistas, 2 triggers, reportes, pruebas T1–T12 y concurrencia
├── backend/    API Rust/Axum/Tiberius (auth Argon2id + JWT), rutas de tienda, cuenta, admin y reportes, y tests
├── frontend/   Shell HTML + CSS (tema Arcade/Item Shop) y módulos ES: router, pasillo 3D, vórtice ASCII, vistas
├── docs/       Contratos (SQL, backend, frontend), especificación del proyecto y evidencia de concurrencia
└── scripts/    reset_demo_db.sh (reinicio limpio con login mínimo) y evidencia_indices.sql (impacto de índices)
```

---

## Seguridad

- **Mínimo privilegio**: la aplicación se conecta con `vortex_app_login` →
  `vortex_app_user` → rol `rl_vortex_app`, que sólo tiene `EXECUTE` sobre los
  SPs y `SELECT` sobre las 4 vistas. **Cero permisos directos** sobre las tablas
  base; toda la escritura pasa por procedimientos almacenados.
- **Contraseñas**: Argon2id (hash con sal única por usuario). Los hashes semilla
  de demostración son ficticios y sólo habilitan la contraseña demo.
- **Sesión**: JWT **HS256** guardado en cookie `HttpOnly` (no accesible desde
  `document.cookie`), con `JWT_SECRET` fuera del repositorio.
- **Cero SQL dinámico**: todos los SPs son parametrizados; no se concatenan
  cadenas para armar consultas.
- **Secretos**: `.env` está en `.gitignore`; el único archivo versionado es
  `backend/.env.example` con marcadores de posición.

---

## Nota sobre el tema visual

La interfaz usa una paleta **Arcade / Item Shop** definida en
`frontend/css/tokens.css`:

| Token | Valor | Uso |
|---|---|---|
| `--bg` | `#0A0E1A` | Fondo, paredes 3D y niebla WebGL |
| `--surface` | `#111A2E` | Fichas, lista y superficies elevadas |
| `--cyan` | `#00E5FF` | Hero, enlaces y botones primarios |
| `--magenta` | `#FF2D7A` | Errores, alertas y badge del carrito |
| `--yellow` | `#FFD84D` | Descuentos, stock bajo y focus |

Tipografías: **Barlow Condensed** (display), **Chakra Petch** (UI) y **DM Mono**
(monoespaciada, también usada por el vórtice ASCII).

Los colores vivos son de pantalla. El **comprobante imprimible**
`/api/account/orders/:id/print` usa deliberadamente una hoja **blanco y negro**
(papel blanco, tinta oscura) para que el PDF salga legible y ahorre tóner.
