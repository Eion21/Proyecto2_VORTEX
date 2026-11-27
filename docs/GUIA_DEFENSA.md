# VÓRTEX — Guía de Defensa (Proyecto Programado II · Bases de Datos)

> Esta guía es para la defensa oral del Proyecto II. Todo lo citado existe en el
> repositorio real: `sql/`, `docs/SQL_CONTRACT.md`, `docs/evidencia_concurrencia.txt`,
> `frontend/js/admin_views.js` y `README.md`. No se inventa nada: si la guía dice
> "mostrá X", es porque X está implementado y verificado.

---

## 0. Preparación (5 minutos antes de la cita)

Checklist, en orden:

- [ ] **Base de datos limpia:** ejecutá `./scripts/reset_demo_db.sh` (con
      `MSSQL_SA_PASSWORD` y `VORTEX_APP_PASSWORD` exportadas). Recrea `VortexDB`
      completa (`01`→`06`), recarga los datos semilla y deja listo el login de
      aplicación `vortex_app_login`.
- [ ] **Backend corriendo:** en `backend/`, con
      `CARGO_TARGET_DIR=/tmp/vortex-target cargo run --release`.
      El `CARGO_TARGET_DIR` es **obligatorio** en este disco exFAT (sin él
      `rustc` aborta con ICE). Verificá `http://127.0.0.1:3000`.
- [ ] **Navegador con sesión limpia:** abrí `http://127.0.0.1:3000`, cerrá
      cualquier sesión anterior (logout) para partir de la pantalla `#acceso`.
- [ ] **SSMS / Azure Data Studio conectado** a `VortexDB` con `sa` (para
      verificar en vivo cada paso de la GUI).
- [ ] **Editor abierto con el código SQL a la vista:**
      `sql/03_procedimientos.sql` (SPs: `sp_confirmar_pedido` L2093,
      `sp_cambiar_estado_pedido` L2666, `sp_cancelar_pedido` L2827,
      `sp_registrar_movimiento_inventario` L2955, `sp_crear_resena` L3047) y
      `sql/06_reportes.sql` (R1–R10).

**Credenciales demo** (hashes semilla de `sql/02_datos.sql`, contraseña
`VortexDemo!2026` para ambas):

| Correo | Contraseña | Rol | Qué muestra |
|---|---|---|---|
| `admin@vortex.cr` | `VortexDemo!2026` | ADMIN | Panel `#admin` completo: productos, inventario, pedidos, auditoría y reportes R1–R10 con export CSV. |
| `valeria.rodriguez@ejemplo.cr` | `VortexDemo!2026` | CLIENTE | Cuenta con pedidos, biblioteca digital de claves y direcciones. |

En la pantalla `#acceso` hay **botones de acceso rápido** que cargan cada cuenta
sin tipear el correo: usalos, ahorran tiempo de demo.

---

## 1. Guion de demostración en vivo (10 minutos)

Regla de oro: **cada acción en la GUI tiene su contraparte T-SQL para copiar y
pegar en SSMS al mismo tiempo.** La idea que vende el proyecto es "la GUI no es
la fuente de verdad; la BD sí".

### Paso 1 · (0:00–1:00) Compra del cliente

**GUI:** login demo **CLIENTE** (botón rápido de Valeria) → comprar en el
**Pasillo 3D** o el Catálogo → carrito → **checkout** con zona **GAM**
(dirección preseleccionada, tarifa ₡2 500).

**Verificar en SQL Server (pegar en SSMS):**

```sql
SELECT pedido_id, estado_actual, subtotal, descuento_total, costo_envio, total
FROM dbo.Pedido ORDER BY pedido_id DESC;

SELECT TOP 5 * FROM dbo.MovimientoInventario ORDER BY movimiento_id DESC;

SELECT estado, COUNT(*) AS claves
FROM dbo.CodigoDigital GROUP BY estado;
```

**Qué apuntar:** el pedido recién insertado está en `Confirmado` con `subtotal`,
`descuento_total`, `costo_envio` y `total` que cuadran al céntimo; el
`MovimientoInventario` de tipo `Salida` con `signo = -1`; y las claves del
producto comprado pasaron a `Reservado` en `dbo.CodigoDigital`.

### Paso 2 · (1:00–2:30) Flujo admin: estados y entrega digital

**GUI:** login **ADMIN** → pestaña **Pedidos** → pasar el pedido del paso 1 a
`En preparacion` y luego a `Enviado`.

**Verificar en SQL Server:**

```sql
SELECT codigo_protegido, estado, fecha_asignacion
FROM dbo.CodigoDigital
WHERE detalle_pedido_id IN
  (SELECT detalle_pedido_id FROM dbo.DetallePedido WHERE pedido_id = <N>);

SELECT * FROM dbo.HistorialEstadoPedido WHERE pedido_id = <N>
ORDER BY fecha_cambio DESC;

SELECT * FROM dbo.AuditoriaEstadoPedido WHERE pedido_id = <N>
ORDER BY fecha_cambio DESC;
```

**Qué apuntar:** al pasar a `Enviado`, las claves pasan de `Reservado` a
`Entregado` (SP `sp_cambiar_estado_pedido`, L2666) y en la GUI del cliente la
**Biblioteca Digital** (vista `vw_biblioteca_digital_cliente`) revela la clave.
Mencionar el trigger `trg_auditoria_estado_pedido` (`sql/05_triggers.sql`,
L105): cada cambio de estado quedó registrado en `AuditoriaEstadoPedido` Y en
`HistorialEstadoPedido`, con el `usuario_id` del admin que lo ejecutó.

### Paso 3 · (2:30–3:30) Cancelación idempotente

**GUI:** login **CLIENTE** → Mi Cuenta → cancelar un pedido en estado
`Confirmado` (puede ser otro pedido de demo).

**Verificar en SQL Server:**

```sql
SELECT pedido_id, estado_actual, inventario_devuelto
FROM dbo.Pedido WHERE pedido_id = <N>;

SELECT tipo, signo, cantidad, motivo
FROM dbo.MovimientoInventario
WHERE pedido_id = <N> ORDER BY movimiento_id DESC;

SELECT estado FROM dbo.CodigoDigital
WHERE detalle_pedido_id IN
  (SELECT detalle_pedido_id FROM dbo.DetallePedido WHERE pedido_id = <N>);
```

**El remate (hacer en vivo):** intentar cancelar el MISMO pedido otra vez —
desde la GUI o desde SSMS con `EXEC dbo.sp_cancelar_pedido @pedido_id = <N>, @usuario_id = 3;` —
SQL Server lanza **`50020`** ("El pedido ya fue cancelado y su inventario ya fue
reintegrado") y el frontend muestra el error exacto en su caja de alertas. **Sin
doble reintegro:** la segunda corrida no inserta otro movimiento `Devolucion`.

**Qué apuntar:** `inventario_devuelto = 1` es el flag de idempotencia, verificado
DENTRO de la transacción con `UPDLOCK` (`sql/03_procedimientos.sql` L2858, L2865).

### Paso 4 · (3:30–5:00) Intento de sobreventa

**GUI:** en la ficha de un producto con pocas unidades, agregar al carrito más
cantidad que el stock y confirmar el checkout → el backend muestra el error
`50001` de `sp_confirmar_pedido` y el carrito queda intacto.

**Verificar en SQL Server:**

```sql
SELECT inv.producto_id, pr.sku, inv.existencia, inv.stock_minimo
FROM dbo.Inventario inv JOIN dbo.Producto pr ON pr.producto_id = inv.producto_id
WHERE pr.sku = '<SKU-DEMO>';
```

El stock **queda intacto**: `SET XACT_ABORT ON` + `THROW 50001` + `ROLLBACK`
deshacen todo el pedido, no solo la línea que falló (prueba T3 de
`sql/07_pruebas.sql`: pedido de 2 líneas, una con stock y otra sin → falla
atómica).

**Qué apuntar (decirlo mientras se muestra el código):** en
`sp_confirmar_pedido` (L2093) el inventario se bloquea con
`UPDLOCK, ROWLOCK` **ordenado por `producto_id`** (L2280, L2298) para evitar
deadlocks, y la reserva de claves usa `UPDLOCK, READPAST` (L2523). La evidencia
de las 2 sesiones reales está en `docs/evidencia_concurrencia.txt`: la Sesión A
retiene el lock 8 segundos (`@delay_segundos = 8`), la Sesión B compite por la
**misma última unidad**, queda bloqueada y falla con `50001`; resultado final:
`existencia = 0`, **nunca −1**, un solo pedido.

### Paso 5 · (5:00–6:30) Inventario admin: entradas, alertas y error 50030

**GUI:** login **ADMIN** → pestaña **Inventario** → registrar una **Entrada**
(la GUI llama `sp_registrar_movimiento_inventario`, L2955). Ir a
**Resumen & Alertas** y mostrar el inventario crítico
(`dbo.vw_inventario_critico`: productos con `existencia <= stock_minimo`,
unidades faltantes y costo de reposición).

**El remate:** intentar una **Salida** mayor al stock → la GUI muestra el error
**`50030`** de SQL Server ("La operación dejaría la existencia en negativo"),
que viene del SP (L3010) y además lo respalda el CHECK `existencia >= 0` de la
tabla.

**Verificar en SQL Server:**

```sql
SELECT * FROM dbo.vw_inventario_critico;

SELECT m.tipo, m.signo, m.cantidad, m.motivo, u.correo
FROM dbo.MovimientoInventario m
JOIN dbo.Usuario u ON u.usuario_id = m.usuario_id
ORDER BY m.movimiento_id DESC;
```

**Qué apuntar:** conciliación exacta — para cada producto,
`SUM(cantidad * signo) = Inventario.existencia` (aserción final de
`sql/02_datos.sql`).

### Paso 6 · (6:30–8:00) Reportes R1–R10

**GUI:** login **ADMIN** → pestaña **Reportes R1–R10** → ejecutar:

- **R1 · Top N clientes** — por monto comprado, pedidos y productos distintos
  (`DENSE_RANK` + `HAVING COUNT(DISTINCT p.pedido_id) >= @pedidos_minimos`,
  `sql/06_reportes.sql` L39–83).
- **R4 · Evolución mensual** — ventas, cantidad de pedidos y ticket promedio,
  con **gráfico SVG puro** en la GUI (12 meses, CTE recursiva, división
  protegida con `NULLIF`; L211–239).
- **R7 · Rentabilidad** — ingresos, **costo histórico**, utilidad bruta y
  margen %, agrupado por producto o categoría (L385–449).

**Verificar en SQL Server (contraste directo):**

```sql
EXEC dbo.sp_reporte_r1 @anio = 2026, @top = 5;
```

y en la GUI **exportar el CSV de R1** y abrirlo: los números coinciden con el
resultado del SP (la prueba T9 de `sql/07_pruebas.sql` verifica SP contra
consulta independiente al céntimo).

**Qué apuntar:** todos los reportes de ventas **excluyen `Cancelado`**
(`p.estado_actual <> N'Cancelado'`) y usan las columnas congeladas
`precio_unitario_historico` / `costo_unitario_historico` de
`dbo.DetallePedido`. Excepción de diseño: R10 es un listado parametrizado que
sí admite `@estado = N'Cancelado'`.

### Paso 7 · (8:00–9:00) Auditoría y triggers multi-fila

**SSMS (mostrar que el trigger es multi-fila, no cursor):**

```sql
EXEC sys.sp_set_session_context @key = N'usuario_id', @value = 2;

UPDATE dbo.Producto
SET precio_actual = precio_actual + 100
WHERE producto_id IN (13, 14, 15);

SELECT producto_id, precio_anterior, precio_nuevo, usuario_id
FROM dbo.AuditoriaPrecioProducto
ORDER BY auditoria_precio_id DESC;
```

**GUI:** login **ADMIN** → pestaña **Auditoría** → aparecen **exactamente 3
filas nuevas** con `usuario_id = 2`, una por producto, de UN solo `UPDATE`
statement.

**Qué apuntar:** el trigger `trg_auditoria_precio_producto`
(`sql/05_triggers.sql` L66) es 100 % basado en conjuntos: `JOIN INSERTED i ON
d.producto_id = i.producto_id` y filtra `UPDATE(precio_actual)` y
`i.precio_actual <> d.precio_actual`. El `usuario_id` se lee de
`SESSION_CONTEXT` con `COALESCE(TRY_CAST(...), 1)` (fallback a 1 si nadie lo
fijó).

### Paso 8 · (9:00–10:00) Seguridad y cierre

**SSMS:** conectar con el login de aplicación `vortex_app_login` (el que usa el
backend, creado por `scripts/reset_demo_db.sh`):

```sql
SELECT * FROM dbo.Usuario;      -- DENEGADO: no hay permisos sobre tablas base
EXEC dbo.sp_buscar_productos @q = N'steam';   -- FUNCIONA: GRANT EXECUTE
```

**Qué apuntar:** el usuario de BD `vortex_app_user` (miembro del rol
`rl_vortex_app`) **solo** tiene `EXECUTE` sobre los 45 SPs y `SELECT` sobre las
4 vistas; **cero permisos** sobre las tablas base, cero SQL dinámico, cero
credenciales en el código (`.env` en `.gitignore`), contraseñas **Argon2id** y
sesión JWT HS256 en cookie `HttpOnly`.

**Cierre (30 segundos):** "VÓRTEX: modelo relacional de 28 tablas en 3FN,
45 procedimientos almacenados (35 de negocio + 10 reportes), 4 vistas,
2 triggers multi-fila, 6 índices no agrupados justificados, transacciones con
bloqueo pesimista que garantizan cero sobreventa, cancelación idempotente y
seguridad de mínimo privilegio."

---

## 2. Preguntas técnicas típicas del docente (respuesta concisa + dónde mostrarla)

### ¿Por qué su modelo está en 3FN?

Porque eliminamos las dependencias transitivas: la zona de envío está
normalizada en `ZonaEnvio` (tarifa en un solo lugar) y las direcciones en
`Direccion`; y los **históricos congelados** en `DetallePedido`
(`precio_unitario_historico`, `costo_unitario_historico`,
`descuento_unitario_historico`) son HECHOS de la venta, no atributos derivados
del catálogo. Las únicas desnormalizaciones están **justificadas y son de
lectura**: `estado_actual`, `subtotal` y `total` en `Pedido` son el cache de un
documento cerrado que se calcula una sola vez en la transacción, más los
históricos. Dónde: `docs/SQL_CONTRACT.md` §1.2 (tabla 20 con la regla financiera
exacta) y `sql/01_esquema.sql`.

### ¿Por qué `UPDLOCK, ROWLOCK` en el checkout y `READPAST` en la reserva de códigos?

El bloqueo es **pesimista y ordenado**: `sp_confirmar_pedido` bloquea las filas
de `Inventario` con `UPDLOCK, ROWLOCK` recorriendo las líneas **ordenadas por
`producto_id`**; ese orden fijo elimina el patrón de deadlock clásico (dos
clientes que bloquean las mismas filas en orden distinto). `READPAST` en la
reserva de `CodigoDigital` se salta las filas de claves ya reservadas/bloqueadas
por la otra transacción, en lugar de esperarlas. La evidencia real de 2 sesiones
compitiendo por la última unidad está en `docs/evidencia_concurrencia.txt`
(Sesión A con `@delay_segundos = 8`, Sesión B rechazada con `50001`,
`existencia = 0`, nunca −1). Dónde: `sql/03_procedimientos.sql` L2280, L2298 y
L2523; `sql/07_prueba_concurrencia_sesiones.sql`.

### ¿Cómo funciona `SESSION_CONTEXT` en los triggers multi-fila?

Los triggers de auditoría (`trg_auditoria_precio_producto`,
`trg_auditoria_estado_pedido`) no aceptan parámetros, así que el usuario
responsable viaja por el contexto de sesión: cada SP de escritura ejecuta
`EXEC sys.sp_set_session_context @key = N'usuario_id', @value = ...` **antes**
del `UPDATE` (por ejemplo L2255, L2748, L2870), y el trigger lo lee con
`COALESCE(TRY_CAST(SESSION_CONTEXT(N'usuario_id') AS INT), 1)`: `TRY_CAST`
porque `SESSION_CONTEXT` devuelve `sql_variant`, y el fallback a 1 si nadie lo
fijó. El trigger inserta **una fila por registro en `INSERTED`/`DELETED`** con
un solo statement (demo del paso 7: 1 UPDATE → 3 filas de auditoría). Dónde:
`sql/05_triggers.sql` L61–80 y L103.

### ¿Por qué la cancelación es idempotente?

Porque `sp_cancelar_pedido` verifica **dentro de la transacción** y con
`UPDLOCK, ROWLOCK` sobre `Pedido` las dos condiciones: `estado_actual =
N'Cancelado'` OR `inventario_devuelto = 1` → `THROW 50020` (L2858, L2865). El
flag `inventario_devuelto` se marca en la MISMA transacción que reintegra
inventario (`Devolucion`, `signo = +1`), libera códigos a `Disponible`, marca
`PagoSimulado` como `Reembolsado` y registra `HistorialEstadoPedido`. Una
segunda cancelación entra a la transacción, ve el flag ya en 1 bajo lock y aborta
**sin duplicar ningún reintegro**. Dónde: `sql/03_procedimientos.sql` L2827–2950
y prueba T4 de `sql/07_pruebas.sql`.

### ¿Por qué R7 usa `costo_unitario_historico` y no `costo_actual`?

Porque el costo del catálogo cambia con el tiempo: `Producto.costo_actual` es el
precio de reposición de HOY, pero la utilidad real del pedido es
**ingreso histórico − costo histórico al momento de la venta**. Ambos valores
se congelaron en `DetallePedido` al confirmar el pedido, así que R7
(`ingresos = SUM(subtotal_linea)`, `costo_historico = SUM(cantidad *
costo_unitario_historico)`, `margen_pct` con `NULLIF`) refleja lo que realmente
ganó esa venta. Si usara `costo_actual`, la utilidad mentiría cada vez que el
proveedor cambia el precio. Dónde: `sql/06_reportes.sql` L376–449 y la vista
`vw_resumen_comercial` (`sql/04_vistas.sql`) que usa la misma fórmula.

### ¿Qué significa mínimo privilegio aquí?

Que la aplicación se conecta con un login dedicado (`vortex_app_login` →
usuario de BD `vortex_app_user`) miembro del rol `rl_vortex_app`, que **solo**
tiene `GRANT EXECUTE` sobre los 45 SPs y `GRANT SELECT` sobre las 4 vistas;
**cero permisos directos** sobre las tablas base (todo el CRUD pasa por SPs).
Además: cero SQL dinámico concatenado (todos los SPs son parametrizados), cero
credenciales en el código (`.env` en `.gitignore`; solo `backend/.env.example`
versionado), contraseñas con Argon2id y JWT en cookie `HttpOnly`. Demo en el
paso 8: `SELECT * FROM dbo.Usuario` con ese login → denegado;
`EXEC dbo.sp_buscar_productos` → funciona. Dónde: `docs/SQL_CONTRACT.md` §1.5,
GRANTs al final de `sql/03_procedimientos.sql`, `sql/04_vistas.sql` y
`sql/06_reportes.sql`, y prueba T11 (`EXECUTE AS USER = 'vortex_app_user'`).

### ¿Por qué las reseñas exigen compra previa y no se duplican?

Porque `sp_crear_resena` (L3047) valida las dos reglas **y la base las refuerza
con restricciones**: exige que el cliente tenga un pedido en estado `Enviado` o
`Entregado` que contenga ese producto (`THROW 50040`, L3084) y rechaza
duplicados con `THROW 50041` (L3087), respaldado por el constraint
`UNIQUE(producto_id, cliente_id)` de la tabla `Resena` (defensa en profundidad:
si el SP fallara, la BD igual lo impide). Dónde: `sql/03_procedimientos.sql`
L3047–3110 y `docs/SQL_CONTRACT.md` §1.2 (tabla 26).

### ¿Por qué los reportes excluyen pedidos 'Cancelado'?

Porque una venta cancelada no es ingreso: el pedido cancelado conserva su
detalle con los precios históricos (para trazabilidad y para el reintegro de
inventario), pero **el reporte filtra el estado en el encabezado**
(`p.estado_actual <> N'Cancelado'` en el JOIN de `Pedido`). Así R1–R9 nunca
cuentan dinero de ventas deshechas. La excepción es R10, que es un listado
parametrizado de pedidos y por diseño admite `@estado = N'Cancelado'`. Dónde:
`sql/06_reportes.sql` (encabezado L9–14 y cada SP) y `vw_resumen_comercial`
(`sql/04_vistas.sql`) con el mismo filtro.

### ¿Cómo evitan existencias negativas?

Con tres capas: (1) el CHECK `existencia >= 0` en `Inventario` como última
defensa de la base; (2) la validación previa DENTRO de la transacción, con las
filas bloqueadas (`UPDLOCK, ROWLOCK`) antes de comparar `existencia >=
cantidad` — si falta, `THROW 50001` o `THROW 50030` + `ROLLBACK` atómico (con
`SET XACT_ABORT ON`, el rollback deshace todo el pedido, no media línea); y
(3) el frontend no es fuente de verdad: solo refleja el error real que devuelve
el backend. Dónde: `sql/01_esquema.sql` (CHECK),
`sql/03_procedimientos.sql` L2280–2341 y L3001–3010, y `docs/evidencia_concurrencia.txt`
(cierre: `existencia = 0`, nunca −1).

---

## 3. Consejos de defensa

### Reparto del guion entre integrantes (2–4)

Los 8 pasos del guion se reparten así (cada integrante queda con **1 SP y 1
reporte**, requisito del docente):

| Integrante | Pasos | SP que explica | Reporte que explica |
|---|---|---|---|
| A | 1 (compra) y 2 (estados) | `sp_confirmar_pedido` | R4 (evolución mensual, SVG) |
| B | 3 (cancelación) y 4 (sobreventa) | `sp_cancelar_pedido` | R1 (top clientes) |
| C | 5 (inventario) y 6 (reportes) | `sp_registrar_movimiento_inventario` | R7 (rentabilidad) |
| D | 7 (auditoría) y 8 (seguridad) | `sp_crear_resena` (o `sp_actualizar_producto`) | R8 (clientes sin compras, `NOT EXISTS`) |

Con 2 integrantes: A+B al primero, C+D al segundo. Con 3: D absorbe el paso 8
completo. Pasen el control del navegador y SSMS con calma: mejor 10 segundos de
silencio que pisar al compañero.

### Frases exactas para no trabarse (una por tema)

- **Transacciones:** "El inventario nunca se descuenta a medias: la transacción
  es todo-o-nada; si una línea falla, se hace rollback del pedido completo."
- **Concurrencia:** "Bloqueo pesimista ordenado por `producto_id`: el orden fijo
  elimina deadlocks y el `UPDLOCK` garantiza que nadie lea stock que ya se está
  vendiendo."
- **Idempotencia:** "La cancelación tiene un flag `inventario_devuelto` que se
  verifica bajo lock dentro de la transacción: cancelar dos veces es imposible,
  la segunda recibe el error 50020."
- **Históricos:** "Precio y costo se congelan en el detalle del pedido: los
  reportes cuentan lo que pasó, no lo que vale hoy."
- **Auditoría:** "Los triggers son multi-fila y basados en conjuntos: un UPDATE
  de 3 productos genera 3 filas de auditoría en un solo statement."
- **Seguridad:** "Mínimo privilegio real: la app solo puede ejecutar SPs; no
  existe el UPDATE directo desde la aplicación."
- **GUI vs BD:** "El frontend no es fuente de verdad: si la BD rechaza, la GUI
  muestra el error real de SQL Server, con su código exacto."

### Recordatorios operativos

- Si algo se rompe en vivo, no pánico: `./scripts/reset_demo_db.sh` reinicia
  `VortexDB` en ~1 minuto; si es solo la sesión del navegador, logout y login
  con los botones rápidos de `#acceso`.
- La batería T1–T12 de `sql/07_pruebas.sql` y la evidencia de concurrencia
  (`docs/evidencia_concurrencia.txt`) son el respaldo si el docente pide prueba
  documental en vez de en vivo.
- Para evidencia de índices: `scripts/evidencia_indices.sql` compara cada
  consulta con y sin índice (`SET STATISTICS IO ON`); la diferencia de *logical
  reads* es la prueba numérica.

---

*Fin de la guía — VÓRTEX · Proyecto Programado II · Bases de Datos (SQL Server 2022).*
