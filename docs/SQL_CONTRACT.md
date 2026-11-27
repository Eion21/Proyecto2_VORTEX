# VÓRTEX — Contrato SQL Server (Fase 1 · 80 % de la rúbrica)

Este contrato es **LEY** para todos los workers de `Proyecto2_VORTEX/sql/`. No modifiques este archivo; seguí los nombres exactos de tablas, columnas, restricciones, IDs semilla y firmas de procedimientos para garantizar integración perfecta entre los scripts `01` → `07`.

Base de datos destino: **Microsoft SQL Server 2022** (`VortexDB`).
Encabezado obligatorio en TODOS los scripts (y antes de batches con vistas/SPs/triggers sobre tablas con índices filtrados):
```sql
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
```

---

## 0. Propiedad de archivos (disjunta — no toques archivos ajenos)

| Worker | Archivos |
|---|---|
| S1 Schema & Views | `sql/01_esquema.sql`, `sql/04_vistas.sql` |
| S2 Seed Data | `sql/02_datos.sql` |
| S3 Procs & Triggers | `sql/03_procedimientos.sql`, `sql/05_triggers.sql` |
| S4 Reports & Tests | `sql/06_reportes.sql`, `sql/07_pruebas.sql`, `sql/07_prueba_concurrencia_sesiones.sql` |

---

## 1. Esquema Relacional Exacto (`sql/01_esquema.sql`)

`01_esquema.sql` recrea `VortexDB` desde cero (`USE master; IF DB_ID(N'VortexDB') IS NOT NULL ... DROP DATABASE VortexDB; CREATE DATABASE VortexDB; GO USE VortexDB; GO`).
Política de eliminación: **todas las FKs usan `ON DELETE NO ACTION`** (desactivación lógica mediante `activo BIT DEFAULT 1`; se impide borrado físico de registros referenciados).

### 1.1 Seguridad y Clientes

1. **`dbo.Rol`**
   - `rol_id INT IDENTITY(1,1) PRIMARY KEY`
   - `nombre NVARCHAR(30) NOT NULL UNIQUE` — CHECK IN `(N'ADMIN', N'CLIENTE')`
   - `descripcion NVARCHAR(150) NULL`

2. **`dbo.Usuario`**
   - `usuario_id INT IDENTITY(1,1) PRIMARY KEY`
   - `correo NVARCHAR(150) NOT NULL UNIQUE`
   - `password_hash NVARCHAR(255) NOT NULL` (hash seguro Argon2id/bcrypt, nunca texto plano; CHECK `LEN(password_hash) >= 20`)
   - `rol_id INT NOT NULL FK -> dbo.Rol(rol_id)`
   - `activo BIT NOT NULL DEFAULT 1`
   - `fecha_creacion DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()`

3. **`dbo.Cliente`** (1:1 con `Usuario`)
   - `cliente_id INT IDENTITY(1,1) PRIMARY KEY`
   - `usuario_id INT NOT NULL UNIQUE FK -> dbo.Usuario(usuario_id)`
   - `nombre_completo NVARCHAR(120) NOT NULL`
   - `telefono NVARCHAR(30) NULL`
   - `activo BIT NOT NULL DEFAULT 1`
   - `fecha_registro DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()`

4. **`dbo.ZonaEnvio`**
   - `zona_id INT IDENTITY(1,1) PRIMARY KEY`
   - `codigo NVARCHAR(20) NOT NULL UNIQUE` (`DIGITAL`, `GAM`, `RESTO`)
   - `nombre NVARCHAR(80) NOT NULL UNIQUE` (`Digital (₡0)`, `GAM`, `Resto del País`)
   - `tarifa DECIMAL(12,2) NOT NULL CHECK (tarifa >= 0)`
   - `activo BIT NOT NULL DEFAULT 1`

5. **`dbo.Direccion`**
   - `direccion_id INT IDENTITY(1,1) PRIMARY KEY`
   - `cliente_id INT NOT NULL FK -> dbo.Cliente(cliente_id)`
   - `etiqueta NVARCHAR(60) NOT NULL DEFAULT N'Principal'`
   - `provincia NVARCHAR(60) NOT NULL`
   - `canton NVARCHAR(80) NOT NULL`
   - `detalle NVARCHAR(255) NOT NULL`
   - `zona_envio_id INT NOT NULL FK -> dbo.ZonaEnvio(zona_id)`
   - `es_principal BIT NOT NULL DEFAULT 0`
   - `activo BIT NOT NULL DEFAULT 1`

### 1.2 Catálogo Gamer

6. **`dbo.Marca`**
   - `marca_id INT IDENTITY(1,1) PRIMARY KEY`
   - `nombre NVARCHAR(80) NOT NULL UNIQUE`
   - `pais NVARCHAR(60) NULL`
   - `activo BIT NOT NULL DEFAULT 1`

7. **`dbo.Categoria`**
   - `categoria_id INT IDENTITY(1,1) PRIMARY KEY`
   - `nombre NVARCHAR(80) NOT NULL UNIQUE`
   - `descripcion NVARCHAR(250) NULL`
   - `activo BIT NOT NULL DEFAULT 1`

8. **`dbo.TipoProducto`**
   - `tipo_producto_id INT IDENTITY(1,1) PRIMARY KEY`
   - `nombre NVARCHAR(40) NOT NULL UNIQUE` — exactos: `Game Keys`, `Gift Cards`, `Skins`, `DLC`, `Cuentas Demo`, `Monedas`
   - `es_simulado BIT NOT NULL DEFAULT 0` (`1` para `Skins` y `Cuentas Demo`)
   - `requiere_codigo BIT NOT NULL DEFAULT 0` (`1` para `Game Keys`, `Gift Cards`, `DLC`)
   - `activo BIT NOT NULL DEFAULT 1`

9. **`dbo.Juego`**
   - `juego_id INT IDENTITY(1,1) PRIMARY KEY`
   - `titulo NVARCHAR(120) NOT NULL UNIQUE`
   - `marca_id INT NOT NULL FK -> dbo.Marca(marca_id)`
   - `anio_lanzamiento SMALLINT NULL CHECK (anio_lanzamiento BETWEEN 1980 AND 2035)`
   - `clasificacion NVARCHAR(20) NULL`
   - `activo BIT NOT NULL DEFAULT 1`

10. **`dbo.Plataforma`**
    - `plataforma_id INT IDENTITY(1,1) PRIMARY KEY`
    - `nombre NVARCHAR(40) NOT NULL UNIQUE` (`Steam`, `Xbox`, `PlayStation`, `Epic`, `Nintendo`, `PC`)
    - `activo BIT NOT NULL DEFAULT 1`

11. **`dbo.RegionActivacion`**
    - `region_id INT IDENTITY(1,1) PRIMARY KEY`
    - `codigo NVARCHAR(20) NOT NULL UNIQUE` (`GLOBAL`, `LATAM`, `NA`, `EU`)
    - `descripcion NVARCHAR(120) NULL`
    - `activo BIT NOT NULL DEFAULT 1`

12. **`dbo.Producto`**
    - `producto_id INT IDENTITY(1,1) PRIMARY KEY`
    - `sku NVARCHAR(40) NOT NULL UNIQUE`
    - `nombre NVARCHAR(160) NOT NULL`
    - `descripcion NVARCHAR(1000) NOT NULL`
    - `requisitos NVARCHAR(500) NULL`
    - `marca_id INT NOT NULL FK -> dbo.Marca(marca_id)`
    - `categoria_id INT NOT NULL FK -> dbo.Categoria(categoria_id)`
    - `tipo_producto_id INT NOT NULL FK -> dbo.TipoProducto(tipo_producto_id)`
    - `juego_id INT NULL FK -> dbo.Juego(juego_id)`
    - `plataforma_id INT NOT NULL FK -> dbo.Plataforma(plataforma_id)`
    - `region_id INT NOT NULL FK -> dbo.RegionActivacion(region_id)`
    - `precio_actual DECIMAL(12,2) NOT NULL CHECK (precio_actual > 0)`
    - `precio_anterior DECIMAL(12,2) NULL CHECK (precio_anterior IS NULL OR precio_anterior > 0)`
    - `costo_actual DECIMAL(12,2) NOT NULL CHECK (costo_actual >= 0)`
    - `destacado BIT NOT NULL DEFAULT 0`
    - `activo BIT NOT NULL DEFAULT 1`
    - `fecha_creacion DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()`

13. **`dbo.ImagenProducto`**
    - `imagen_id INT IDENTITY(1,1) PRIMARY KEY`
    - `producto_id INT NOT NULL FK -> dbo.Producto(producto_id)`
    - `url NVARCHAR(500) NOT NULL`
    - `orden INT NOT NULL DEFAULT 1 CHECK (orden >= 1)`
    - `UNIQUE(producto_id, orden)`

### 1.3 Inventario, Claves Digitales y Movimientos

14. **`dbo.Inventario`**
    - `producto_id INT PRIMARY KEY FK -> dbo.Producto(producto_id)`
    - `existencia INT NOT NULL DEFAULT 0 CHECK (existencia >= 0)`
    - `stock_minimo INT NOT NULL DEFAULT 3 CHECK (stock_minimo >= 0)`
    - `fecha_actualizacion DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()`

15. **`dbo.MetodoPago`**
    - `metodo_pago_id INT IDENTITY(1,1) PRIMARY KEY`
    - `nombre NVARCHAR(60) NOT NULL UNIQUE` (`Tarjeta Simulada`, `SINPE Simulado`, `Saldo VÓRTEX`)
    - `activo BIT NOT NULL DEFAULT 1`

16. **`dbo.Promocion`**
    - `promocion_id INT IDENTITY(1,1) PRIMARY KEY`
    - `codigo NVARCHAR(40) NOT NULL UNIQUE`
    - `descripcion NVARCHAR(250) NOT NULL`
    - `tipo_descuento NVARCHAR(20) NOT NULL CHECK (tipo_descuento IN (N'Porcentaje', N'MontoFijo'))`
    - `valor DECIMAL(12,2) NOT NULL CHECK (valor > 0)`
    - `fecha_inicio DATETIME2 NOT NULL`
    - `fecha_fin DATETIME2 NOT NULL`
    - `activo BIT NOT NULL DEFAULT 1`
    - `CHECK (fecha_fin > fecha_inicio)`
    - `CHECK (tipo_descuento <> N'Porcentaje' OR valor <= 100)`

17. **`dbo.Carrito`**
    - `carrito_id INT IDENTITY(1,1) PRIMARY KEY`
    - `cliente_id INT NOT NULL UNIQUE FK -> dbo.Cliente(cliente_id)`
    - `zona_envio_id INT NOT NULL DEFAULT 1 FK -> dbo.ZonaEnvio(zona_id)`
    - `promocion_id INT NULL FK -> dbo.Promocion(promocion_id)`
    - `fecha_actualizacion DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()`

18. **`dbo.DetalleCarrito`**
    - `detalle_carrito_id INT IDENTITY(1,1) PRIMARY KEY`
    - `carrito_id INT NOT NULL FK -> dbo.Carrito(carrito_id)`
    - `producto_id INT NOT NULL FK -> dbo.Producto(producto_id)`
    - `cantidad INT NOT NULL CHECK (cantidad > 0)`
    - `fecha_agregado DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()`
    - `UNIQUE(carrito_id, producto_id)`

19. **`dbo.Pedido`**
    - `pedido_id INT IDENTITY(1,1) PRIMARY KEY`
    - `cliente_id INT NOT NULL FK -> dbo.Cliente(cliente_id)`
    - `direccion_id INT NULL FK -> dbo.Direccion(direccion_id)`
    - `zona_envio_id INT NOT NULL FK -> dbo.ZonaEnvio(zona_id)`
    - `promocion_id INT NULL FK -> dbo.Promocion(promocion_id)`
    - `estado_actual NVARCHAR(20) NOT NULL DEFAULT N'Pendiente' CHECK (estado_actual IN (N'Pendiente', N'Confirmado', N'En preparacion', N'Enviado', N'Entregado', N'Cancelado'))`
    - `subtotal DECIMAL(12,2) NOT NULL CHECK (subtotal >= 0)`
    - `descuento_total DECIMAL(12,2) NOT NULL DEFAULT 0 CHECK (descuento_total >= 0)`
    - `costo_envio DECIMAL(12,2) NOT NULL DEFAULT 0 CHECK (costo_envio >= 0)`
    - `total DECIMAL(12,2) NOT NULL CHECK (total >= 0)`
    - `inventario_devuelto BIT NOT NULL DEFAULT 0`
    - `fecha_pedido DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()`

20. **`dbo.DetallePedido`**
    - `detalle_pedido_id INT IDENTITY(1,1) PRIMARY KEY`
    - `pedido_id INT NOT NULL FK -> dbo.Pedido(pedido_id)`
    - `producto_id INT NOT NULL FK -> dbo.Producto(producto_id)`
    - `cantidad INT NOT NULL CHECK (cantidad > 0)`
    - `precio_unitario_historico DECIMAL(12,2) NOT NULL CHECK (precio_unitario_historico > 0)`
    - `costo_unitario_historico DECIMAL(12,2) NOT NULL CHECK (costo_unitario_historico >= 0)`
    - `descuento_unitario_historico DECIMAL(12,2) NOT NULL DEFAULT 0 CHECK (descuento_unitario_historico >= 0)`
    - `subtotal_linea DECIMAL(12,2) NOT NULL CHECK (subtotal_linea >= 0)`
    - `UNIQUE(pedido_id, producto_id)`
    - `CHECK (precio_unitario_historico >= descuento_unitario_historico)`
    - **Regla financiera exacta:** `subtotal_linea = CAST(cantidad * (precio_unitario_historico - descuento_unitario_historico) AS DECIMAL(12,2))`, `Pedido.subtotal = SUM(cantidad * precio_unitario_historico)`, `Pedido.descuento_total = SUM(cantidad * descuento_unitario_historico)`, `Pedido.total = (Pedido.subtotal - Pedido.descuento_total) + Pedido.costo_envio`. Así todos los reportes concilian al céntimo.

21. **`dbo.CodigoDigital`** (se crea después de `DetallePedido` por su FK)
    - `codigo_id INT IDENTITY(1,1) PRIMARY KEY`
    - `producto_id INT NOT NULL FK -> dbo.Producto(producto_id)`
    - `codigo_protegido NVARCHAR(255) NOT NULL UNIQUE`
    - `estado NVARCHAR(20) NOT NULL DEFAULT N'Disponible' CHECK (estado IN (N'Disponible', N'Reservado', N'Entregado', N'Anulado'))`
    - `detalle_pedido_id INT NULL FK -> dbo.DetallePedido(detalle_pedido_id)`
    - `fecha_creacion DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()`
    - `fecha_asignacion DATETIME2 NULL`

22. **`dbo.MovimientoInventario`** (se crea después de `Pedido` por su FK)
    - `movimiento_id INT IDENTITY(1,1) PRIMARY KEY`
    - `producto_id INT NOT NULL FK -> dbo.Producto(producto_id)`
    - `tipo NVARCHAR(20) NOT NULL CHECK (tipo IN (N'Entrada', N'Salida', N'Ajuste', N'Devolucion'))`
    - `signo SMALLINT NOT NULL DEFAULT 1 CHECK (signo IN (1, -1))`
    - `cantidad INT NOT NULL CHECK (cantidad > 0)`
    - `usuario_id INT NOT NULL FK -> dbo.Usuario(usuario_id)`
    - `pedido_id INT NULL FK -> dbo.Pedido(pedido_id)`
    - `motivo NVARCHAR(255) NOT NULL`
    - `fecha DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()`
    - `CHECK ((tipo IN (N'Entrada', N'Devolucion') AND signo = 1) OR (tipo = N'Salida' AND signo = -1) OR (tipo = N'Ajuste' AND signo IN (1, -1)))`
    - **Conciliación exacta:** para cada producto `SUM(cantidad * signo) = Inventario.existencia`.

23. **`dbo.HistorialEstadoPedido`**
    - `historial_id INT IDENTITY(1,1) PRIMARY KEY`
    - `pedido_id INT NOT NULL FK -> dbo.Pedido(pedido_id)`
    - `estado_anterior NVARCHAR(20) NULL`
    - `estado_nuevo NVARCHAR(20) NOT NULL CHECK (estado_nuevo IN (N'Pendiente', N'Confirmado', N'En preparacion', N'Enviado', N'Entregado', N'Cancelado'))`
    - `usuario_id INT NOT NULL FK -> dbo.Usuario(usuario_id)`
    - `observacion NVARCHAR(255) NULL`
    - `fecha_cambio DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()`

24. **`dbo.PagoSimulado`**
    - `pago_id INT IDENTITY(1,1) PRIMARY KEY`
    - `pedido_id INT NOT NULL FK -> dbo.Pedido(pedido_id)`
    - `metodo_pago_id INT NOT NULL FK -> dbo.MetodoPago(metodo_pago_id)`
    - `monto DECIMAL(12,2) NOT NULL CHECK (monto >= 0)`
    - `estado NVARCHAR(20) NOT NULL CHECK (estado IN (N'Aprobado', N'Rechazado', N'Reembolsado'))`
    - `referencia NVARCHAR(80) NOT NULL UNIQUE`
    - `fecha_pago DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()`

25. **`dbo.Envio`**
    - `envio_id INT IDENTITY(1,1) PRIMARY KEY`
    - `pedido_id INT NOT NULL UNIQUE FK -> dbo.Pedido(pedido_id)`
    - `tipo_entrega NVARCHAR(20) NOT NULL CHECK (tipo_entrega IN (N'Digital', N'FisicoSimulado'))`
    - `estado NVARCHAR(30) NOT NULL DEFAULT N'Pendiente' CHECK (estado IN (N'Pendiente', N'Preparando', N'Enviado', N'Entregado', N'Cancelado'))`
    - `codigo_seguimiento NVARCHAR(60) NOT NULL UNIQUE`
    - `fecha_envio DATETIME2 NULL`
    - `fecha_entrega DATETIME2 NULL`

26. **`dbo.Resena`**
    - `resena_id INT IDENTITY(1,1) PRIMARY KEY`
    - `producto_id INT NOT NULL FK -> dbo.Producto(producto_id)`
    - `cliente_id INT NOT NULL FK -> dbo.Cliente(cliente_id)`
    - `calificacion TINYINT NOT NULL CHECK (calificacion BETWEEN 1 AND 5)`
    - `comentario NVARCHAR(600) NOT NULL`
    - `fecha DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()`
    - `UNIQUE(producto_id, cliente_id)`

27. **`dbo.AuditoriaPrecioProducto`**
    - `auditoria_precio_id INT IDENTITY(1,1) PRIMARY KEY`
    - `producto_id INT NOT NULL FK -> dbo.Producto(producto_id)`
    - `precio_anterior DECIMAL(12,2) NOT NULL`
    - `precio_nuevo DECIMAL(12,2) NOT NULL`
    - `usuario_id INT NOT NULL FK -> dbo.Usuario(usuario_id)`
    - `fecha_cambio DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()`

28. **`dbo.AuditoriaEstadoPedido`**
    - `auditoria_estado_id INT IDENTITY(1,1) PRIMARY KEY`
    - `pedido_id INT NOT NULL FK -> dbo.Pedido(pedido_id)`
    - `estado_anterior NVARCHAR(20) NOT NULL`
    - `estado_nuevo NVARCHAR(20) NOT NULL`
    - `usuario_id INT NOT NULL FK -> dbo.Usuario(usuario_id)`
    - `fecha_cambio DATETIME2 NOT NULL DEFAULT SYSUTCDATETIME()`

### 1.4 Índices No Agrupados (6 obligatorios en `01_esquema.sql`, cada uno con comentario de justificación)
1. `IX_Producto_Filtros` ON `dbo.Producto (activo, categoria_id, marca_id, tipo_producto_id, precio_actual) INCLUDE (nombre, sku, plataforma_id, region_id)`
2. `IX_Pedido_Fecha_Estado` ON `dbo.Pedido (estado_actual, fecha_pedido) INCLUDE (cliente_id, total)`
3. `IX_DetallePedido_Producto` ON `dbo.DetallePedido (producto_id) INCLUDE (pedido_id, cantidad, precio_unitario_historico, costo_unitario_historico, subtotal_linea)`
4. `IX_CodigoDigital_Disponible` ON `dbo.CodigoDigital (producto_id, estado) WHERE estado = N'Disponible'`
5. `IX_MovimientoInventario_Producto_Fecha` ON `dbo.MovimientoInventario (producto_id, fecha DESC)`
6. `IX_Resena_Producto` ON `dbo.Resena (producto_id) INCLUDE (calificacion)`

### 1.5 Seguridad de Mínimo Privilegio (sin contraseñas embebidas)
- En `01_esquema.sql`: crear rol `rl_vortex_app` y usuario `CREATE USER vortex_app_user WITHOUT LOGIN;` y agregarlo a `rl_vortex_app`. (Incluir comentario de cómo vincularlo a un LOGIN en producción sin embeber secretos).
- En `04_vistas.sql`: otorgar `GRANT SELECT ON dbo.vw_... TO rl_vortex_app;` para las 4 vistas.
- En `03_procedimientos.sql` y `06_reportes.sql`: otorgar `GRANT EXECUTE ON dbo.sp_... TO rl_vortex_app;` para cada SP creado (sin otorgar permisos directos sobre las tablas base).

---

## 2. IDs Semilla Congelados (`sql/02_datos.sql`)

Usar orden determinista de `INSERT` (empezando desde IDENTITY = 1) para que todos los scripts y pruebas conozcan los IDs:
- **`Rol`**: `1 = ADMIN`, `2 = CLIENTE`
- **`Usuario`**: `1..2` ADMIN (`admin@vortex.cr`, `ops@vortex.cr`), `3..22` CLIENTE (20 clientes). Hashes simulados formato `$argon2id$v=19$m=65536,t=3,p=1$...` (≥ 60 chars, nunca texto plano).
- **`Cliente`**: `1..20` vinculados a `usuario_id 3..22`.
  - **Clientes 1..17**: tienen ≥ 2 pedidos cada uno (34+ pedidos totales en 2026).
  - **Clientes 18..20**: 0 pedidos (para que **R8 Clientes sin compras** devuelva resultados claros sin tener que inventar casos aparte).
- **`ZonaEnvio`**: `1 = DIGITAL (₡0)`, `2 = GAM (₡2500)`, `3 = RESTO (₡4000)`
- **`MetodoPago`**: `1 = Tarjeta Simulada`, `2 = SINPE Simulado`, `3 = Saldo VÓRTEX`
- **`TipoProducto`**: `1 = Game Keys (sim=0, cod=1)`, `2 = Gift Cards (sim=0, cod=1)`, `3 = Skins (sim=1, cod=0)`, `4 = DLC (sim=0, cod=1)`, `5 = Cuentas Demo (sim=1, cod=0)`, `6 = Monedas (sim=0, cod=0)`
- **`Marca`** (10): `1=NORTHFALL STUDIO`, `2=ESTUDIO MARGEN`, `3=ÓRBITA NUEVE`, `4=VÓRTEX`, `5=ARCADIA COSTA`, `6=NIEBLA LABS`, `7=MERIDIANO`, `8=SOLARIS INTERACTIVE`, `9=BRUMA DIGITAL`, `10=KRONOS FORGE`
- **`Categoria`** (10): `1=Acción y Aventura`, `2=Thriller Narrativo`, `3=Simulación y Estrategia`, `4=Tarjetas de Saldo`, `5=Cosméticos y Skins`, `6=Expansiones y Pases`, `7=Cuentas de Demostración`, `8=Moneda Virtual`, `9=RPG y Fantasía`, `10=Indie y Cooperativo`
- **`Plataforma`** (6): `1=Steam`, `2=Xbox`, `3=PlayStation`, `4=Epic`, `5=Nintendo`, `6=PC`
- **`RegionActivacion`** (4): `1=GLOBAL`, `2=LATAM`, `3=NA`, `4=EU`
- **`Producto`** (50):
  - `1..12`: exactamente los 12 productos de `frontend/js/data_adapter.js` (SKUs exactos: `VX-ASH-STEAM-GL`, `VX-CAU-STEAM-GL`, `VX-ORB-STM-GL`, `VX-GC25-GL`, `VX-AC15-XBX-GL`, `VX-SKN-NUC-STM-GL`, `VX-SKN-FAN-STM-GL`, `VX-DLC-NIE-STM-GL`, `VX-DLC-MER-STM-GL`, `VX-DEMO-IN7-STM-GL`, `VX-DEMO-BIB-STM-GL`, `VX-COIN-1200-GL`, mismos nombres/marcas/precios/stock_minimo).
  - `13..50`: 38 productos adicionales distribuidos en las 10 marcas, 10 categorías, 6 tipos, 6 plataformas y 4 regiones. Al menos 6 productos en total quedan con `existencia <= stock_minimo` (para R6).
- **`Promocion`** (5):
  - `1 = VORTEX10` (`Porcentaje`, `10.00`, vigente 2026-01-01 a 2027-12-31, `activo=1`)
  - `2 = BIENVENIDA` (`MontoFijo`, `2000.00`, vigente 2026-01-01 a 2027-12-31, `activo=1`)
  - `3 = GAMER15` (`Porcentaje`, `15.00`, vigente 2026-01-01 a 2027-12-31, `activo=1`)
  - `4 = VERANO2025` (`Porcentaje`, `20.00`, vencida 2025-01-01 a 2025-03-31, `activo=1`)
  - `5 = CYBER2025` (`MontoFijo`, `3500.00`, vencida 2025-11-01 a 2025-11-30, `activo=0`)
- **`Pedido`** (36 pedidos en total: 33 activos/entregados/enviados/confirmados/en preparación distribuidos en los meses 1..11 de 2026 + 3 pedidos `Cancelado` con `inventario_devuelto = 1` y su `Devolucion` correspondiente). Cada pedido tiene entre 1 y 8 líneas (incluyendo al menos uno de 6–8 líneas).
- **`MovimientoInventario`**:
  - Entrada inicial por cada uno de los 50 productos (50 movimientos `Entrada`).
  - Salida por cada línea de pedido (≥ 80 movimientos `Salida`, `signo = -1`).
  - Devolución por cada línea de pedido cancelado (`Devolucion`, `signo = +1`).
  - Ajustes auditados adicionales (`Ajuste`, positivos y negativos) con motivo.
  - Calcular `Inventario.existencia` desde `MovimientoInventario` y ejecutar bloque de **aserción al final de `02_datos.sql`** verificando: (a) 0 productos descuadrados entre `Inventario.existencia` y `SUM(cantidad * signo)`, (b) 0 productos con existencia negativa, (c) para productos con `requiere_codigo = 1`, `COUNT(CodigoDigital Disponible) = Inventario.existencia`, (d) conteos mínimos cumplidos (≥10 marcas, ≥10 categorías, ≥50 productos, ≥20 clientes, ≥30 pedidos, ≥5 promociones, ≥20 reseñas, ≥30 movimientos).

---

## 3. Vistas Obligatorias (`sql/04_vistas.sql`)

1. **`dbo.vw_catalogo_disponible`**: productos `activo = 1` con `producto_id`, `sku`, `nombre`, `descripcion`, `requisitos`, `marca_id`, `marca`, `categoria_id`, `categoria`, `tipo_producto_id`, `tipo_producto`, `es_simulado`, `requiere_codigo`, `plataforma_id`, `plataforma`, `region_id`, `region`, `precio_actual`, `precio_anterior`, `costo_actual`, `destacado`, `existencia`, `stock_minimo`, `calificacion_promedio` (DECIMAL(3,2)), `total_resenas`, `imagen_principal`.
2. **`dbo.vw_inventario_critico`**: productos activos donde `existencia <= stock_minimo` con `producto_id`, `sku`, `nombre`, `marca`, `categoria`, `existencia`, `stock_minimo`, `unidades_faltantes` (`CASE WHEN stock_minimo - existencia > 0 THEN stock_minimo - existencia ELSE 0 END`), `unidades_sugeridas_reposicion` (`(stock_minimo * 2) - existencia`), `costo_actual`, `costo_estimado_reposicion` (`((stock_minimo * 2) - existencia) * costo_actual`).
3. **`dbo.vw_resumen_comercial`**: pedidos con `estado_actual <> N'Cancelado'`, con `pedido_id`, `fecha_pedido`, `anio`, `mes`, `cliente_id`, `estado_actual`, `cantidad_lineas`, `unidades_vendidas`, `ingresos_mercancia` (`SUM(dp.subtotal_linea)`), `costo_historico_total` (`SUM(dp.cantidad * dp.costo_unitario_historico)`), `utilidad_bruta` (`SUM(dp.subtotal_linea) - SUM(dp.cantidad * dp.costo_unitario_historico)`), `costo_envio`, `total_pedido`.
4. **`dbo.vw_biblioteca_digital_cliente`**: une `Pedido`, `DetallePedido`, `Producto`, `Plataforma`, `RegionActivacion`, `CodigoDigital` filtrando **`WHERE p.estado_actual IN (N'Enviado', N'Entregado') AND cd.estado = N'Entregado'`**, exponiendo `cliente_id`, `pedido_id`, `fecha_pedido`, `estado_actual`, `producto_id`, `sku`, `producto_nombre`, `plataforma`, `region`, `codigo_id`, `codigo_protegido`, `fecha_asignacion`.

---

## 4. Procedimientos Almacenados Obligatorios (`sql/03_procedimientos.sql`)

Todos parametrizados, sin SQL dinámico concatenado, con validación de entradas y `THROW` descriptivo (códigos `50001..50099`).

### Catálogos / CRUD
- `dbo.sp_marca_crud` (`@accion NVARCHAR(15)`, `@marca_id INT = NULL OUTPUT`, `@nombre NVARCHAR(80) = NULL`, `@pais NVARCHAR(60) = NULL`, `@activo BIT = 1`) — acciones: `CREAR`, `ACTUALIZAR`, `DESACTIVAR`, `LISTAR`, `OBTENER`
- `dbo.sp_categoria_crud` (`@accion`, `@categoria_id INT = NULL OUTPUT`, `@nombre`, `@descripcion`, `@activo`)
- `dbo.sp_crear_producto` (`@sku`, `@nombre`, `@descripcion`, `@requisitos = NULL`, `@marca_id`, `@categoria_id`, `@tipo_producto_id`, `@juego_id = NULL`, `@plataforma_id`, `@region_id`, `@precio_actual`, `@precio_anterior = NULL`, `@costo_actual`, `@existencia_inicial = 0`, `@stock_minimo = 3`, `@destacado = 0`, `@imagen_url = NULL`, `@usuario_id = 1`, **`@nuevo_producto_id INT OUTPUT`**)
- `dbo.sp_actualizar_producto` (`@producto_id`, `@nombre = NULL`, `@descripcion = NULL`, `@precio_actual = NULL`, `@precio_anterior = NULL`, `@costo_actual = NULL`, `@stock_minimo = NULL`, `@destacado = NULL`, `@activo = NULL`, `@usuario_id = 1`) — setea `SESSION_CONTEXT(N'usuario_id')` antes del `UPDATE`!
- `dbo.sp_desactivar_producto` (`@producto_id`, `@usuario_id = 1`)
- `dbo.sp_registrar_cliente` (`@correo`, `@password_hash`, `@nombre_completo`, `@telefono = NULL`, **`@nuevo_cliente_id INT OUTPUT`**, `@nuevo_usuario_id INT = NULL OUTPUT`)
- `dbo.sp_cliente_actualizar` (`@cliente_id`, `@nombre_completo`, `@telefono = NULL`, `@activo = 1`)
- `dbo.sp_listar_direcciones` (`@cliente_id`) y `dbo.sp_direccion_crear` (`@cliente_id`, `@etiqueta`, `@provincia`, `@canton`, `@detalle`, `@zona_envio_id`, `@es_principal = 0`, `@nueva_direccion_id INT OUTPUT`)

### Búsqueda y Catálogo (alineado con `data_adapter.js`)
- `dbo.sp_buscar_productos` (`@q NVARCHAR(120) = NULL`, `@categoria_id INT = NULL`, `@categoria_nombre NVARCHAR(80) = NULL`, `@tipo_producto NVARCHAR(40) = NULL`, `@marca_id INT = NULL`, `@marca_nombre NVARCHAR(80) = NULL`, `@plataforma_id INT = NULL`, `@plataforma_nombre NVARCHAR(40) = NULL`, `@region_id INT = NULL`, `@region_codigo NVARCHAR(20) = NULL`, `@precio_min DECIMAL(12,2) = NULL`, `@precio_max DECIMAL(12,2) = NULL`, `@solo_ofertas BIT = 0`, `@solo_destacados BIT = 0`)
- `dbo.sp_obtener_producto` (`@producto_id INT = NULL`, `@sku NVARCHAR(40) = NULL`) — devuelve 3 resultsets: producto, reseñas, 4 relacionados.
- `dbo.sp_facetas_catalogo` () — devuelve marcas, categorías, tipos, plataformas, regiones y rango min/max de precios.

### Carrito, Promociones y Envío
- `dbo.sp_listar_zonas_envio` ()
- `dbo.sp_carrito_obtener` (`@cliente_id INT`)
- `dbo.sp_carrito_agregar` (`@cliente_id INT`, `@producto_id INT`, `@cantidad INT`)
- `dbo.sp_carrito_actualizar` (`@cliente_id INT`, `@producto_id INT`, `@cantidad INT`) — si `@cantidad = 0`, elimina la línea
- `dbo.sp_carrito_eliminar` (`@cliente_id INT`, `@producto_id INT`)
- `dbo.sp_carrito_zona_envio` (`@cliente_id INT`, `@zona_envio_id INT`)
- `dbo.sp_validar_promocion` (`@codigo NVARCHAR(40)`, `@subtotal DECIMAL(12,2) = NULL`) — valida existencia, `activo = 1` y vigencia (`SYSUTCDATETIME() BETWEEN fecha_inicio AND fecha_fin`), devuelve promoción y descuento calculado nunca mayor al subtotal.
- `dbo.sp_carrito_aplicar_promocion` (`@cliente_id INT`, `@codigo NVARCHAR(40) = NULL`) — regla explícita: 1 promoción por carrito/pedido (reemplaza anterior; `NULL` la quita).

### Transacciones Críticas de Compra, Estados, Cancelación, Inventario y Reseñas
- `dbo.sp_confirmar_pedido` (`@cliente_id INT`, `@direccion_id INT = NULL`, `@zona_envio_id INT = NULL`, `@metodo_pago_id INT = 1`, `@codigo_promocion NVARCHAR(40) = NULL`, `@usuario_id INT = NULL`, `@delay_segundos INT = 0` *(para prueba de concurrencia controlada, default 0)*, **`@nuevo_pedido_id INT OUTPUT`**):
  - `SET XACT_ABORT ON; BEGIN TRY BEGIN TRAN;`
  - `EXEC sys.sp_set_session_context @key = N'usuario_id', @value = @usuario_efectivo;`
  - Bloquea `Inventario WITH (UPDLOCK, ROWLOCK)` ordenado por `producto_id` (evita deadlocks) para todas las líneas del carrito del cliente.
  - Si `@delay_segundos > 0`, espera brevemente (solo para demostración de concurrencia con `WAITFOR DELAY`).
  - Valida que TODAS las líneas tengan `existencia >= cantidad` y para productos `requiere_codigo = 1` que existan suficientes `CodigoDigital` en `Disponible`. Si falta en cualquiera → `THROW 50001, N'Stock insuficiente para completar el pedido.', 1;` + `ROLLBACK`.
  - Valida promoción si se envió (o la del carrito), calcula descuentos unitarios exactos para que `subtotal - descuento_total = SUM(subtotal_linea)` y nunca sea negativo.
  - Inserta `Pedido` (en estado `Confirmado`), `DetallePedido` (copiando `precio_actual` y `costo_actual` como históricos), descuenta `Inventario`, inserta `MovimientoInventario` (`Salida`, `signo = -1`), reserva `CodigoDigital` (`Disponible` → `Reservado`, `detalle_pedido_id`, usando `UPDLOCK, READPAST`), inserta `PagoSimulado` (`Aprobado`), `Envio` (`Digital` si zona DIGITAL else `FisicoSimulado`), `HistorialEstadoPedido` (`Pendiente`→`Confirmado`), vacía `DetalleCarrito` y limpia `Carrito.promocion_id`, `COMMIT`.
- `dbo.sp_checkout_confirmar`: wrapper 1:1 que delega a `dbo.sp_confirmar_pedido` (compatibilidad con `data_adapter.js`).
- `dbo.sp_cambiar_estado_pedido` (`@pedido_id INT`, `@estado_nuevo NVARCHAR(20)`, `@usuario_id INT`, `@observacion NVARCHAR(255) = NULL`):
  - Valida grafo de transiciones:
    - `Pendiente` → `Confirmado`, `Cancelado`
    - `Confirmado` → `En preparacion`, `Cancelado`
    - `En preparacion` → `Enviado`, `Cancelado`
    - `Enviado` → `Entregado`
    - (`Cancelado` y `Entregado` son terminales).
  - Si `@estado_nuevo = N'Cancelado'`, delegar a `sp_cancelar_pedido` (o impedir cancelar directo sin reintegro).
  - Al pasar a `Enviado`: `CodigoDigital` reservados del pedido pasan a `Entregado` (`fecha_asignacion = SYSUTCDATETIME()`) y `Envio` pasa a `Enviado` (`fecha_envio = SYSUTCDATETIME()`). Al pasar a `Entregado`: `Envio` pasa a `Entregado` (`fecha_entrega = SYSUTCDATETIME()`).
  - Setea `SESSION_CONTEXT(N'usuario_id')`, actualiza `Pedido`, inserta `HistorialEstadoPedido`.
- `dbo.sp_cancelar_pedido` (`@pedido_id INT`, `@usuario_id INT`, `@motivo NVARCHAR(255) = N'Cancelación solicitada'`):
  - `SET XACT_ABORT ON; BEGIN TRY BEGIN TRAN;`
  - Bloquea `Pedido WITH (UPDLOCK, ROWLOCK)`.
  - Si `estado_actual = N'Cancelado'` OR `inventario_devuelto = 1` → `THROW 50020, N'El pedido ya fue cancelado y su inventario ya fue reintegrado.', 1;`.
  - Si `estado_actual NOT IN (N'Pendiente', N'Confirmado', N'En preparacion')` → `THROW 50021, N'No se permite cancelar un pedido que ya fue enviado o entregado.', 1;`.
  - Setea `SESSION_CONTEXT(N'usuario_id')`, marca `estado_actual = N'Cancelado'`, `inventario_devuelto = 1`, devuelve `Inventario.existencia`, inserta `MovimientoInventario` (`Devolucion`, `signo = +1`), libera `CodigoDigital` (`Reservado` → `Disponible`, `detalle_pedido_id = NULL`, `fecha_asignacion = NULL`), actualiza `PagoSimulado` (`Reembolsado`), `Envio` (`Cancelado`), inserta `HistorialEstadoPedido`, `COMMIT`.
- `dbo.sp_registrar_movimiento_inventario` (`@producto_id INT`, `@tipo NVARCHAR(20)`, `@cantidad INT`, `@signo SMALLINT = NULL`, `@usuario_id INT`, `@motivo NVARCHAR(255)`):
  - Transacción con `UPDLOCK, ROWLOCK` en `Inventario`; impide `existencia < 0` con `THROW 50030`; actualiza `Inventario` e inserta `MovimientoInventario`.
- `dbo.sp_crear_resena` (`@producto_id INT`, `@cliente_id INT`, `@calificacion TINYINT`, `@comentario NVARCHAR(600)`):
  - Valida 1–5, verifica que el cliente tenga un pedido `Enviado` o `Entregado` con ese producto (`THROW 50040` si no), verifica no duplicada (`THROW 50041` + `UNIQUE`).
- `dbo.sp_listar_pedidos_cliente` (`@cliente_id INT`) y `dbo.sp_obtener_detalle_pedido` (`@pedido_id INT`) y `dbo.sp_biblioteca_digital_cliente` (`@cliente_id INT`).

### Soporte de Autenticación, Administración y Direcciones (anexados al final de `03_procedimientos.sql`)
- `dbo.sp_usuario_obtener_por_correo` (`@correo NVARCHAR(150) = NULL`, `@usuario_id INT = NULL`):
  - Valida que al menos uno de `@correo` o `@usuario_id` venga informado (`THROW 50009` si ambos son `NULL`).
  - Devuelve `usuario_id`, `correo`, `password_hash`, `rol_id`, `rol` (`ADMIN` | `CLIENTE`), `activo`, `fecha_creacion`, `cliente_id` (`NULL` para `ADMIN` sin fila en `Cliente`), `nombre_completo`, `telefono`.
- `dbo.sp_cliente_listar` (`@q NVARCHAR(120) = NULL`, `@activo BIT = NULL`):
  - Devuelve `cliente_id`, `usuario_id`, `correo`, `nombre_completo`, `telefono`, `activo`, `fecha_registro`, `total_pedidos` (excluyendo `Cancelado`), `total_gastado` (excluyendo `Cancelado`). Filtra por `@q` (nombre/correo/teléfono) y `@activo`.
- `dbo.sp_admin_listar_productos` (`@q NVARCHAR(120) = NULL`, `@activo BIT = NULL`, `@categoria_id INT = NULL`, `@marca_id INT = NULL`):
  - Devuelve todos los productos (activos e inactivos) con `producto_id`, `sku`, `nombre`, `descripcion`, `requisitos`, `marca_id`, `marca`, `categoria_id`, `categoria`, `tipo_producto_id`, `tipo_producto`, `es_simulado`, `requiere_codigo`, `plataforma_id`, `plataforma`, `region_id`, `region`, `precio_actual`, `precio_anterior`, `costo_actual`, `destacado`, `activo`, `existencia`, `stock_minimo`, `fecha_creacion`.
- `dbo.sp_listar_movimientos_inventario` (`@producto_id INT = NULL`, `@tipo NVARCHAR(20) = NULL`, `@top INT = 100`):
  - Devuelve `TOP (@top)` filas de `MovimientoInventario` unidas con `Producto` y `Usuario`, ordenadas por `fecha DESC, movimiento_id DESC`: `movimiento_id`, `producto_id`, `sku`, `producto_nombre`, `tipo`, `signo`, `cantidad`, `usuario_id`, `usuario_correo`, `pedido_id`, `motivo`, `fecha`.
- `dbo.sp_auditoria_listar` (`@tipo NVARCHAR(20) = N'ambas'`, `@top INT = 100`):
  - `@tipo IN (N'precios', N'estados', N'ambas')` (`THROW 50009` si es inválido).
  - Si `@tipo IN (N'precios', N'ambas')`: resultset de `AuditoriaPrecioProducto` (`auditoria_precio_id`, `producto_id`, `sku`, `producto_nombre`, `precio_anterior`, `precio_nuevo`, `usuario_id`, `usuario_correo`, `fecha_cambio`) ordenado por `fecha_cambio DESC, auditoria_precio_id DESC`.
  - Si `@tipo IN (N'estados', N'ambas')`: resultset de `AuditoriaEstadoPedido` (`auditoria_estado_id`, `pedido_id`, `cliente_nombre`, `estado_anterior`, `estado_nuevo`, `usuario_id`, `usuario_correo`, `fecha_cambio`) ordenado por `fecha_cambio DESC, auditoria_estado_id DESC`.
- `dbo.sp_direccion_gestionar` (`@accion NVARCHAR(15)`, `@direccion_id INT`, `@cliente_id INT`, `@etiqueta NVARCHAR(60) = NULL`, `@provincia NVARCHAR(60) = NULL`, `@canton NVARCHAR(80) = NULL`, `@detalle NVARCHAR(255) = NULL`, `@zona_envio_id INT = NULL`, `@es_principal BIT = NULL`):
  - Acciones `N'ACTUALIZAR'` y `N'DESACTIVAR'`. Valida propiedad (`direccion_id` pertenece a `@cliente_id`, `THROW 50005` si no). En `ACTUALIZAR`, valida zona activa y si `@es_principal = 1` limpia las demás direcciones del cliente dentro de transacción. En `DESACTIVAR`, marca `activo = 0, es_principal = 0`. Devuelve la dirección actualizada.
- Todos estos 6 SPs reciben `GRANT EXECUTE ON dbo.sp_... TO rl_vortex_app;` al final de `03_procedimientos.sql`.

---

## 5. Triggers Multi-Fila (`sql/05_triggers.sql`)

1. **`dbo.trg_auditoria_precio_producto`** (`ON dbo.Producto AFTER UPDATE`):
   - `SET NOCOUNT ON;`
   - Solo inserta si `UPDATE(precio_actual)` y `i.precio_actual <> d.precio_actual`, usando `JOIN INSERTED i ON d.producto_id = i.producto_id` (100 % basado en conjuntos / multi-fila).
   - `usuario_id = COALESCE(TRY_CAST(SESSION_CONTEXT(N'usuario_id') AS INT), 1)`.
2. **`dbo.trg_auditoria_estado_pedido`** (`ON dbo.Pedido AFTER UPDATE`):
   - `SET NOCOUNT ON;`
   - Solo inserta si `UPDATE(estado_actual)` y `i.estado_actual <> d.estado_actual`, usando `JOIN INSERTED i ON d.pedido_id = i.pedido_id` (100 % multi-fila).
   - `usuario_id = COALESCE(TRY_CAST(SESSION_CONTEXT(N'usuario_id') AS INT), 1)`.

---

## 6. Reportes Analíticos (`sql/06_reportes.sql`) y Pruebas (`sql/07_pruebas.sql`)

- SPs obligatorios: `dbo.sp_reporte_r1` hasta `dbo.sp_reporte_r10` (más `GRANT EXECUTE ... TO rl_vortex_app`).
  - `sp_reporte_r1` (`@anio INT = NULL`, `@top INT = 5`, `@pedidos_minimos INT = 1`): Top N clientes (monto comprado, cantidad de pedidos, productos distintos) — usa **`HAVING COUNT(DISTINCT p.pedido_id) >= @pedidos_minimos`**.
  - `sp_reporte_r2` (`@anio INT = NULL`): Matriz cliente × categoría (agregación condicional o `PIVOT` sobre las 10 categorías + total).
  - `sp_reporte_r3` (`@anio INT = 2026`): Ventas mensuales por marca mostrando los 12 meses (CTE recursiva `1..12` + `CROSS JOIN Marca` + `LEFT JOIN`).
  - `sp_reporte_r4` (`@anio INT = 2026`): Evolución mensual (mes, ventas, cantidad de pedidos, ticket promedio).
  - `sp_reporte_r5` (`@anio INT = NULL`): Dos resultsets: Top 10 productos por unidades y Top 10 por ingresos, con marca y categoría (usando `DENSE_RANK() OVER`).
  - `sp_reporte_r6` (): Inventario crítico desde `dbo.vw_inventario_critico`.
  - `sp_reporte_r7` (`@agrupar_por NVARCHAR(20) = N'producto'`, `@anio INT = NULL`): Rentabilidad (`ingresos`, `costo_historico`, `utilidad_bruta`, `margen_pct`) por producto o por categoría.
  - `sp_reporte_r8` (`@desde DATETIME2 = NULL`, `@hasta DATETIME2 = NULL`): Clientes sin compras (o sin compras en el rango) usando **`NOT EXISTS`**.
  - `sp_reporte_r9` (`@anio INT = 2026`): Comparación temporal mensual usando **`LAG(ventas) OVER (ORDER BY mes)`**, con variación absoluta y porcentual.
  - `sp_reporte_r10` (`@estado NVARCHAR(20) = NULL`, `@desde DATETIME2 = NULL`, `@hasta DATETIME2 = NULL`, `@cliente_id INT = NULL`): Resumen de pedidos parametrizado (estado, número de líneas, total, fecha, cliente).
- Al final de `06_reportes.sql`, incluir bloque independiente de consultas analíticas `R1–R10` listas para ejecutar y contrastar.
- `07_pruebas.sql`: pruebas 1..10 con `PRINT` claros + aserciones (`IF ... THROW`) + prueba de biblioteca digital (`Enviado` revela código) + prueba `EXECUTE AS USER = 'vortex_app_user'` + sección de `SET STATISTICS IO ON` demostrando uso de los índices no agrupados. Dejar la BD limpia (o restaurar datos de prueba de forma clara) tras las pruebas destructivas.
- `07_prueba_concurrencia_sesiones.sql`: guía ejecutable con Sesión A (`@delay_segundos = 8`) y Sesión B simultánea intentando comprar la última unidad de un producto, demostrando cero sobreventa (`UPDLOCK, ROWLOCK`).
