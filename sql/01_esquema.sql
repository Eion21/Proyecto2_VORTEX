-- ============================================================================
-- VÓRTEX — Fase 1 · sql/01_esquema.sql  (Worker S1: Schema & Views)
-- Motor destino: Microsoft SQL Server 2022 · Base de datos: VortexDB
-- ----------------------------------------------------------------------------
-- DISEÑO Y NORMALIZACIÓN (3FN)
--   * El modelo cumple la Tercera Forma Normal (3FN):
--       - 1FN: todos los atributos son atómicos (un valor por celda, sin
--         listas ni columnas repetidas; las imágenes de producto viven en su
--         propia tabla dbo.ImagenProducto con un orden por fila).
--       - 2FN: toda la clave primaria determina cada atributo no clave; las
--         tablas de detalle (DetallePedido, DetalleCarrito, Resena, ...) usan
--         claves surrogate (IDENTITY) y dependencias completas.
--       - 3FN: no existen dependencias transitivas: los descriptores
--         dependientes (nombre de marca, de categoría, plataforma, región,
--         zona de envío, tarifa de zona) viven en sus tablas de catálogo y son
--         referenciados por FK, nunca duplicados en las tablas transaccionales.
--         Los valores "históricos" de una venta (precio_unitario_historico,
--         costo_unitario_historico) NO son redundancia de 3FN: son hechos
--         congelados de la transacción que deben sobrevivir a futuros cambios
--         de precio/costo en dbo.Producto.
--   * Integridad reforzada a nivel de esquema con CHECK, UNIQUE y DEFAULT con
--     nombre explícito (PK_..., FK_..., UQ_..., CK_..., DF_...) para que los
--     mensajes de error y la documentación sean autodescriptivos.
--
-- POLÍTICA DE ELIMINACIÓN (LÓGICA, NUNCA FÍSICA)
--   * TODAS las claves foráneas usan ON DELETE NO ACTION: se impide el borrado
--     físico de cualquier registro referenciado por otro (p. ej. no se puede
--     eliminar un Producto con ventas, ni un Usuario con movimientos).
--   * La eliminación es LÓGICA: las tablas de negocio con ciclo de vida llevan
--     una columna `activo BIT NOT NULL DEFAULT 1` (DF_...); el desactivado se
--     hace por UPDATE (activo = 0) y la capa de consultas filtra activo = 1.
--   * Los registros de auditoría (AuditoriaPrecioProducto,
--     AuditoriaEstadoPedido) e histórico (HistorialEstadoPedido,
--     MovimientoInventario) son apéndice-only: jamás se eliminan.
--
-- ESTRUCTURA DEL SCRIPT
--   1. Recreación limpia e idempotente de VortexDB desde master.
--   2. Las 28 tablas del contrato (docs/SQL_CONTRACT.md §1) en orden
--      topológico de dependencias FK (grafo acíclico).
--   3. Los 6 índices no agrupados obligatorios (§1.4), cada uno con su
--      justificación de rendimiento.
--   4. Seguridad de mínimo privilegio (§1.5): rol rl_vortex_app + usuario
--      vortex_app_user WITHOUT LOGIN (sin secretos embebidos).
--
-- Orden topológico de creación (dependencias FK, sin ciclos):
--   Rol → Usuario → Cliente → ZonaEnvio → Direccion →
--   Marca, Categoria, TipoProducto → Juego → Plataforma, RegionActivacion →
--   Producto → ImagenProducto, Inventario → MetodoPago, Promocion →
--   Carrito → DetalleCarrito → Pedido → DetallePedido → CodigoDigital →
--   MovimientoInventario, HistorialEstadoPedido, PagoSimulado, Envio →
--   Resena, AuditoriaPrecioProducto, AuditoriaEstadoPedido
-- ============================================================================

USE master;
GO

-- ----------------------------------------------------------------------------
-- Recreación limpia e idempotente de la base de datos
-- ----------------------------------------------------------------------------
IF DB_ID(N'VortexDB') IS NOT NULL
BEGIN
    ALTER DATABASE VortexDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE VortexDB;
END;
GO

CREATE DATABASE VortexDB;
GO

USE VortexDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- ============================================================================
-- §1.1 SEGURIDAD Y CLIENTES
-- ============================================================================

-- 1) dbo.Rol — catálogo de roles del sistema (ADMIN / CLIENTE)
CREATE TABLE dbo.Rol
(
    rol_id       INT IDENTITY(1,1)
                     CONSTRAINT PK_Rol PRIMARY KEY,
    nombre       NVARCHAR(30) NOT NULL
                     CONSTRAINT UQ_Rol_nombre UNIQUE,
    descripcion  NVARCHAR(150) NULL,
    CONSTRAINT CK_Rol_nombre CHECK (nombre IN (N'ADMIN', N'CLIENTE'))
);
GO

-- 2) dbo.Usuario — credenciales de acceso (hash seguro, nunca texto plano)
CREATE TABLE dbo.Usuario
(
    usuario_id      INT IDENTITY(1,1)
                        CONSTRAINT PK_Usuario PRIMARY KEY,
    correo          NVARCHAR(150) NOT NULL
                        CONSTRAINT UQ_Usuario_correo UNIQUE,
    password_hash   NVARCHAR(255) NOT NULL,
    rol_id          INT NOT NULL
                        CONSTRAINT FK_Usuario_Rol FOREIGN KEY REFERENCES dbo.Rol (rol_id) ON DELETE NO ACTION,
    activo          BIT NOT NULL
                        CONSTRAINT DF_Usuario_activo DEFAULT (1),
    fecha_creacion  DATETIME2 NOT NULL
                        CONSTRAINT DF_Usuario_fecha_creacion DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_Usuario_password_hash CHECK (LEN(password_hash) >= 20)
);
GO

-- 3) dbo.Cliente — perfil de compra, 1:1 con Usuario (usuario_id UNIQUE)
CREATE TABLE dbo.Cliente
(
    cliente_id        INT IDENTITY(1,1)
                          CONSTRAINT PK_Cliente PRIMARY KEY,
    usuario_id        INT NOT NULL
                          CONSTRAINT FK_Cliente_Usuario FOREIGN KEY REFERENCES dbo.Usuario (usuario_id) ON DELETE NO ACTION,
    nombre_completo   NVARCHAR(120) NOT NULL,
    telefono          NVARCHAR(30) NULL,
    activo            BIT NOT NULL
                          CONSTRAINT DF_Cliente_activo DEFAULT (1),
    fecha_registro    DATETIME2 NOT NULL
                          CONSTRAINT DF_Cliente_fecha_registro DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_Cliente_usuario UNIQUE (usuario_id)
);
GO

-- 4) dbo.ZonaEnvio — zonas con tarifa (DIGITAL ₡0 / GAM / RESTO)
CREATE TABLE dbo.ZonaEnvio
(
    zona_id    INT IDENTITY(1,1)
                   CONSTRAINT PK_ZonaEnvio PRIMARY KEY,
    codigo     NVARCHAR(20) NOT NULL
                   CONSTRAINT UQ_ZonaEnvio_codigo UNIQUE,
    nombre     NVARCHAR(80) NOT NULL
                   CONSTRAINT UQ_ZonaEnvio_nombre UNIQUE,
    tarifa     DECIMAL(12,2) NOT NULL,
    activo     BIT NOT NULL
                   CONSTRAINT DF_ZonaEnvio_activo DEFAULT (1),
    CONSTRAINT CK_ZonaEnvio_tarifa CHECK (tarifa >= 0)
);
GO

-- 5) dbo.Direccion — direcciones de envío del cliente (múltiples por cliente)
CREATE TABLE dbo.Direccion
(
    direccion_id    INT IDENTITY(1,1)
                        CONSTRAINT PK_Direccion PRIMARY KEY,
    cliente_id      INT NOT NULL
                        CONSTRAINT FK_Direccion_Cliente FOREIGN KEY REFERENCES dbo.Cliente (cliente_id) ON DELETE NO ACTION,
    etiqueta        NVARCHAR(60) NOT NULL
                        CONSTRAINT DF_Direccion_etiqueta DEFAULT (N'Principal'),
    provincia       NVARCHAR(60) NOT NULL,
    canton          NVARCHAR(80) NOT NULL,
    detalle         NVARCHAR(255) NOT NULL,
    zona_envio_id   INT NOT NULL
                        CONSTRAINT FK_Direccion_ZonaEnvio FOREIGN KEY REFERENCES dbo.ZonaEnvio (zona_id) ON DELETE NO ACTION,
    es_principal    BIT NOT NULL
                        CONSTRAINT DF_Direccion_es_principal DEFAULT (0),
    activo          BIT NOT NULL
                        CONSTRAINT DF_Direccion_activo DEFAULT (1)
);
GO

-- ============================================================================
-- §1.2 CATÁLOGO GAMER
-- ============================================================================

-- 6) dbo.Marca — estudio / editora del juego
CREATE TABLE dbo.Marca
(
    marca_id   INT IDENTITY(1,1)
                   CONSTRAINT PK_Marca PRIMARY KEY,
    nombre     NVARCHAR(80) NOT NULL
                   CONSTRAINT UQ_Marca_nombre UNIQUE,
    pais       NVARCHAR(60) NULL,
    activo     BIT NOT NULL
                   CONSTRAINT DF_Marca_activo DEFAULT (1)
);
GO

-- 7) dbo.Categoria — categoría comercial del producto
CREATE TABLE dbo.Categoria
(
    categoria_id   INT IDENTITY(1,1)
                       CONSTRAINT PK_Categoria PRIMARY KEY,
    nombre         NVARCHAR(80) NOT NULL
                       CONSTRAINT UQ_Categoria_nombre UNIQUE,
    descripcion    NVARCHAR(250) NULL,
    activo         BIT NOT NULL
                       CONSTRAINT DF_Categoria_activo DEFAULT (1)
);
GO

-- 8) dbo.TipoProducto — tipo de mercancía digital y sus flags de negocio
--    es_simulado = 1 para Skins y Cuentas Demo; requiere_codigo = 1 para
--    Game Keys, Gift Cards y DLC (contrato §1.2 #8).
CREATE TABLE dbo.TipoProducto
(
    tipo_producto_id   INT IDENTITY(1,1)
                           CONSTRAINT PK_TipoProducto PRIMARY KEY,
    nombre             NVARCHAR(40) NOT NULL
                           CONSTRAINT UQ_TipoProducto_nombre UNIQUE,
    es_simulado        BIT NOT NULL
                           CONSTRAINT DF_TipoProducto_es_simulado DEFAULT (0),
    requiere_codigo    BIT NOT NULL
                           CONSTRAINT DF_TipoProducto_requiere_codigo DEFAULT (0),
    activo             BIT NOT NULL
                           CONSTRAINT DF_TipoProducto_activo DEFAULT (1)
);
GO

-- 9) dbo.Juego — juego asociado (opcional para el producto)
CREATE TABLE dbo.Juego
(
    juego_id             INT IDENTITY(1,1)
                             CONSTRAINT PK_Juego PRIMARY KEY,
    titulo               NVARCHAR(120) NOT NULL
                             CONSTRAINT UQ_Juego_titulo UNIQUE,
    marca_id             INT NOT NULL
                             CONSTRAINT FK_Juego_Marca FOREIGN KEY REFERENCES dbo.Marca (marca_id) ON DELETE NO ACTION,
    anio_lanzamiento     SMALLINT NULL,
    clasificacion        NVARCHAR(20) NULL,
    activo               BIT NOT NULL
                             CONSTRAINT DF_Juego_activo DEFAULT (1),
    CONSTRAINT CK_Juego_anio_lanzamiento CHECK (anio_lanzamiento BETWEEN 1980 AND 2035)
);
GO

-- 10) dbo.Plataforma — tienda / ecosistema de activación
CREATE TABLE dbo.Plataforma
(
    plataforma_id   INT IDENTITY(1,1)
                        CONSTRAINT PK_Plataforma PRIMARY KEY,
    nombre          NVARCHAR(40) NOT NULL
                        CONSTRAINT UQ_Plataforma_nombre UNIQUE,
    activo          BIT NOT NULL
                        CONSTRAINT DF_Plataforma_activo DEFAULT (1)
);
GO

-- 11) dbo.RegionActivacion — región de activación del código
CREATE TABLE dbo.RegionActivacion
(
    region_id     INT IDENTITY(1,1)
                      CONSTRAINT PK_RegionActivacion PRIMARY KEY,
    codigo        NVARCHAR(20) NOT NULL
                      CONSTRAINT UQ_RegionActivacion_codigo UNIQUE,
    descripcion   NVARCHAR(120) NULL,
    activo        BIT NOT NULL
                      CONSTRAINT DF_RegionActivacion_activo DEFAULT (1)
);
GO

-- 12) dbo.Producto — corazón del catálogo: SKU único, precios actuales y costo
CREATE TABLE dbo.Producto
(
    producto_id       INT IDENTITY(1,1)
                          CONSTRAINT PK_Producto PRIMARY KEY,
    sku               NVARCHAR(40) NOT NULL
                          CONSTRAINT UQ_Producto_sku UNIQUE,
    nombre            NVARCHAR(160) NOT NULL,
    descripcion       NVARCHAR(1000) NOT NULL,
    requisitos        NVARCHAR(500) NULL,
    marca_id          INT NOT NULL
                          CONSTRAINT FK_Producto_Marca FOREIGN KEY REFERENCES dbo.Marca (marca_id) ON DELETE NO ACTION,
    categoria_id      INT NOT NULL
                          CONSTRAINT FK_Producto_Categoria FOREIGN KEY REFERENCES dbo.Categoria (categoria_id) ON DELETE NO ACTION,
    tipo_producto_id  INT NOT NULL
                          CONSTRAINT FK_Producto_TipoProducto FOREIGN KEY REFERENCES dbo.TipoProducto (tipo_producto_id) ON DELETE NO ACTION,
    juego_id          INT NULL
                          CONSTRAINT FK_Producto_Juego FOREIGN KEY REFERENCES dbo.Juego (juego_id) ON DELETE NO ACTION,
    plataforma_id     INT NOT NULL
                          CONSTRAINT FK_Producto_Plataforma FOREIGN KEY REFERENCES dbo.Plataforma (plataforma_id) ON DELETE NO ACTION,
    region_id         INT NOT NULL
                          CONSTRAINT FK_Producto_RegionActivacion FOREIGN KEY REFERENCES dbo.RegionActivacion (region_id) ON DELETE NO ACTION,
    precio_actual     DECIMAL(12,2) NOT NULL,
    precio_anterior   DECIMAL(12,2) NULL,
    costo_actual      DECIMAL(12,2) NOT NULL,
    destacado         BIT NOT NULL
                          CONSTRAINT DF_Producto_destacado DEFAULT (0),
    activo            BIT NOT NULL
                          CONSTRAINT DF_Producto_activo DEFAULT (1),
    fecha_creacion    DATETIME2 NOT NULL
                          CONSTRAINT DF_Producto_fecha_creacion DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_Producto_precio_actual CHECK (precio_actual > 0),
    CONSTRAINT CK_Producto_precio_anterior CHECK (precio_anterior IS NULL OR precio_anterior > 0),
    CONSTRAINT CK_Producto_costo_actual CHECK (costo_actual >= 0)
);
GO

-- 13) dbo.ImagenProducto — galería de imágenes con orden (orden = 1 es la principal)
CREATE TABLE dbo.ImagenProducto
(
    imagen_id     INT IDENTITY(1,1)
                      CONSTRAINT PK_ImagenProducto PRIMARY KEY,
    producto_id   INT NOT NULL
                      CONSTRAINT FK_ImagenProducto_Producto FOREIGN KEY REFERENCES dbo.Producto (producto_id) ON DELETE NO ACTION,
    url           NVARCHAR(500) NOT NULL,
    orden         INT NOT NULL
                      CONSTRAINT DF_ImagenProducto_orden DEFAULT (1),
    CONSTRAINT CK_ImagenProducto_orden CHECK (orden >= 1),
    CONSTRAINT UQ_ImagenProducto_producto_orden UNIQUE (producto_id, orden)
);
GO

-- ============================================================================
-- §1.3 INVENTARIO, CLAVES DIGITALES Y MOVIMIENTOS
-- ============================================================================

-- 14) dbo.Inventario — 1:1 con Producto (PK = FK = producto_id)
--     Conciliación exacta: Inventario.existencia = SUM(MovimientoInventario.cantidad * signo)
CREATE TABLE dbo.Inventario
(
    producto_id           INT NOT NULL
                              CONSTRAINT PK_Inventario PRIMARY KEY
                              CONSTRAINT FK_Inventario_Producto FOREIGN KEY REFERENCES dbo.Producto (producto_id) ON DELETE NO ACTION,
    existencia            INT NOT NULL
                              CONSTRAINT DF_Inventario_existencia DEFAULT (0),
    stock_minimo          INT NOT NULL
                              CONSTRAINT DF_Inventario_stock_minimo DEFAULT (3),
    fecha_actualizacion   DATETIME2 NOT NULL
                              CONSTRAINT DF_Inventario_fecha_actualizacion DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_Inventario_existencia CHECK (existencia >= 0),
    CONSTRAINT CK_Inventario_stock_minimo CHECK (stock_minimo >= 0)
);
GO

-- 15) dbo.MetodoPago — medios de pago simulados
CREATE TABLE dbo.MetodoPago
(
    metodo_pago_id   INT IDENTITY(1,1)
                         CONSTRAINT PK_MetodoPago PRIMARY KEY,
    nombre           NVARCHAR(60) NOT NULL
                         CONSTRAINT UQ_MetodoPago_nombre UNIQUE,
    activo           BIT NOT NULL
                         CONSTRAINT DF_MetodoPago_activo DEFAULT (1)
);
GO

-- 16) dbo.Promocion — cupones con vigencia; Porcentaje limitado a 100
CREATE TABLE dbo.Promocion
(
    promocion_id     INT IDENTITY(1,1)
                         CONSTRAINT PK_Promocion PRIMARY KEY,
    codigo           NVARCHAR(40) NOT NULL
                         CONSTRAINT UQ_Promocion_codigo UNIQUE,
    descripcion      NVARCHAR(250) NOT NULL,
    tipo_descuento   NVARCHAR(20) NOT NULL,
    valor            DECIMAL(12,2) NOT NULL,
    fecha_inicio     DATETIME2 NOT NULL,
    fecha_fin        DATETIME2 NOT NULL,
    activo           BIT NOT NULL
                         CONSTRAINT DF_Promocion_activo DEFAULT (1),
    CONSTRAINT CK_Promocion_tipo_descuento CHECK (tipo_descuento IN (N'Porcentaje', N'MontoFijo')),
    CONSTRAINT CK_Promocion_valor CHECK (valor > 0),
    CONSTRAINT CK_Promocion_fechas CHECK (fecha_fin > fecha_inicio),
    CONSTRAINT CK_Promocion_porcentaje_max CHECK (tipo_descuento <> N'Porcentaje' OR valor <= 100)
);
GO

-- 17) dbo.Carrito — 1 carrito por cliente (cliente_id UNIQUE)
CREATE TABLE dbo.Carrito
(
    carrito_id            INT IDENTITY(1,1)
                              CONSTRAINT PK_Carrito PRIMARY KEY,
    cliente_id            INT NOT NULL
                              CONSTRAINT FK_Carrito_Cliente FOREIGN KEY REFERENCES dbo.Cliente (cliente_id) ON DELETE NO ACTION,
    zona_envio_id         INT NOT NULL
                              CONSTRAINT DF_Carrito_zona_envio_id DEFAULT (1)
                              CONSTRAINT FK_Carrito_ZonaEnvio FOREIGN KEY REFERENCES dbo.ZonaEnvio (zona_id) ON DELETE NO ACTION,
    promocion_id          INT NULL
                              CONSTRAINT FK_Carrito_Promocion FOREIGN KEY REFERENCES dbo.Promocion (promocion_id) ON DELETE NO ACTION,
    fecha_actualizacion   DATETIME2 NOT NULL
                              CONSTRAINT DF_Carrito_fecha_actualizacion DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT UQ_Carrito_cliente UNIQUE (cliente_id)
);
GO

-- 18) dbo.DetalleCarrito — líneas del carrito (1 producto por carrito, UNIQUE)
CREATE TABLE dbo.DetalleCarrito
(
    detalle_carrito_id   INT IDENTITY(1,1)
                             CONSTRAINT PK_DetalleCarrito PRIMARY KEY,
    carrito_id           INT NOT NULL
                             CONSTRAINT FK_DetalleCarrito_Carrito FOREIGN KEY REFERENCES dbo.Carrito (carrito_id) ON DELETE NO ACTION,
    producto_id          INT NOT NULL
                             CONSTRAINT FK_DetalleCarrito_Producto FOREIGN KEY REFERENCES dbo.Producto (producto_id) ON DELETE NO ACTION,
    cantidad             INT NOT NULL,
    fecha_agregado       DATETIME2 NOT NULL
                             CONSTRAINT DF_DetalleCarrito_fecha_agregado DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_DetalleCarrito_cantidad CHECK (cantidad > 0),
    CONSTRAINT UQ_DetalleCarrito_carrito_producto UNIQUE (carrito_id, producto_id)
);
GO

-- 19) dbo.Pedido — encabezado de la transacción de compra
--     direccion_id es NULL para entregas 100 % digitales (zona DIGITAL).
CREATE TABLE dbo.Pedido
(
    pedido_id             INT IDENTITY(1,1)
                              CONSTRAINT PK_Pedido PRIMARY KEY,
    cliente_id            INT NOT NULL
                              CONSTRAINT FK_Pedido_Cliente FOREIGN KEY REFERENCES dbo.Cliente (cliente_id) ON DELETE NO ACTION,
    direccion_id          INT NULL
                              CONSTRAINT FK_Pedido_Direccion FOREIGN KEY REFERENCES dbo.Direccion (direccion_id) ON DELETE NO ACTION,
    zona_envio_id         INT NOT NULL
                              CONSTRAINT FK_Pedido_ZonaEnvio FOREIGN KEY REFERENCES dbo.ZonaEnvio (zona_id) ON DELETE NO ACTION,
    promocion_id          INT NULL
                              CONSTRAINT FK_Pedido_Promocion FOREIGN KEY REFERENCES dbo.Promocion (promocion_id) ON DELETE NO ACTION,
    estado_actual         NVARCHAR(20) NOT NULL
                              CONSTRAINT DF_Pedido_estado_actual DEFAULT (N'Pendiente'),
    subtotal              DECIMAL(12,2) NOT NULL,
    descuento_total       DECIMAL(12,2) NOT NULL
                              CONSTRAINT DF_Pedido_descuento_total DEFAULT (0),
    costo_envio           DECIMAL(12,2) NOT NULL
                              CONSTRAINT DF_Pedido_costo_envio DEFAULT (0),
    total                 DECIMAL(12,2) NOT NULL,
    inventario_devuelto   BIT NOT NULL
                              CONSTRAINT DF_Pedido_inventario_devuelto DEFAULT (0),
    fecha_pedido          DATETIME2 NOT NULL
                              CONSTRAINT DF_Pedido_fecha_pedido DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_Pedido_estado_actual CHECK (estado_actual IN (N'Pendiente', N'Confirmado', N'En preparacion', N'Enviado', N'Entregado', N'Cancelado')),
    CONSTRAINT CK_Pedido_subtotal CHECK (subtotal >= 0),
    CONSTRAINT CK_Pedido_descuento_total CHECK (descuento_total >= 0),
    CONSTRAINT CK_Pedido_costo_envio CHECK (costo_envio >= 0),
    CONSTRAINT CK_Pedido_total CHECK (total >= 0)
);
GO

-- 20) dbo.DetallePedido — líneas del pedido con precios/costos HISTÓRICOS
--     Regla financiera del contrato (§1.3 #20):
--       subtotal_linea = CAST(cantidad * (precio_unitario_historico - descuento_unitario_historico) AS DECIMAL(12,2))
--       Pedido.subtotal         = SUM(cantidad * precio_unitario_historico)
--       Pedido.descuento_total  = SUM(cantidad * descuento_unitario_historico)
--       Pedido.total            = (subtotal - descuento_total) + costo_envio
CREATE TABLE dbo.DetallePedido
(
    detalle_pedido_id              INT IDENTITY(1,1)
                                       CONSTRAINT PK_DetallePedido PRIMARY KEY,
    pedido_id                      INT NOT NULL
                                       CONSTRAINT FK_DetallePedido_Pedido FOREIGN KEY REFERENCES dbo.Pedido (pedido_id) ON DELETE NO ACTION,
    producto_id                    INT NOT NULL
                                       CONSTRAINT FK_DetallePedido_Producto FOREIGN KEY REFERENCES dbo.Producto (producto_id) ON DELETE NO ACTION,
    cantidad                       INT NOT NULL,
    precio_unitario_historico      DECIMAL(12,2) NOT NULL,
    costo_unitario_historico       DECIMAL(12,2) NOT NULL,
    descuento_unitario_historico   DECIMAL(12,2) NOT NULL
                                       CONSTRAINT DF_DetallePedido_descuento_unitario_historico DEFAULT (0),
    subtotal_linea                 DECIMAL(12,2) NOT NULL,
    CONSTRAINT CK_DetallePedido_cantidad CHECK (cantidad > 0),
    CONSTRAINT CK_DetallePedido_precio_unitario_historico CHECK (precio_unitario_historico > 0),
    CONSTRAINT CK_DetallePedido_costo_unitario_historico CHECK (costo_unitario_historico >= 0),
    CONSTRAINT CK_DetallePedido_descuento_unitario_historico CHECK (descuento_unitario_historico >= 0),
    CONSTRAINT CK_DetallePedido_subtotal_linea CHECK (subtotal_linea >= 0),
    CONSTRAINT CK_DetallePedido_precio_vs_descuento CHECK (precio_unitario_historico >= descuento_unitario_historico),
    CONSTRAINT UQ_DetallePedido_pedido_producto UNIQUE (pedido_id, producto_id)
);
GO

-- 21) dbo.CodigoDigital — claves de activación; requiere FK a DetallePedido,
--     por eso se crea DESPUÉS de DetallePedido (contrato §1.3 #21).
CREATE TABLE dbo.CodigoDigital
(
    codigo_id           INT IDENTITY(1,1)
                            CONSTRAINT PK_CodigoDigital PRIMARY KEY,
    producto_id         INT NOT NULL
                            CONSTRAINT FK_CodigoDigital_Producto FOREIGN KEY REFERENCES dbo.Producto (producto_id) ON DELETE NO ACTION,
    codigo_protegido    NVARCHAR(255) NOT NULL
                            CONSTRAINT UQ_CodigoDigital_codigo_protegido UNIQUE,
    estado              NVARCHAR(20) NOT NULL
                            CONSTRAINT DF_CodigoDigital_estado DEFAULT (N'Disponible'),
    detalle_pedido_id   INT NULL
                            CONSTRAINT FK_CodigoDigital_DetallePedido FOREIGN KEY REFERENCES dbo.DetallePedido (detalle_pedido_id) ON DELETE NO ACTION,
    fecha_creacion      DATETIME2 NOT NULL
                            CONSTRAINT DF_CodigoDigital_fecha_creacion DEFAULT (SYSUTCDATETIME()),
    fecha_asignacion    DATETIME2 NULL,
    CONSTRAINT CK_CodigoDigital_estado CHECK (estado IN (N'Disponible', N'Reservado', N'Entregado', N'Anulado'))
);
GO

-- 22) dbo.MovimientoInventario — bitácora kardex (apéndice-only).
--     Conciliación exacta: por producto, SUM(cantidad * signo) = Inventario.existencia.
--     Regla signo/tipo: Entrada/Devolución (+1), Salida (-1), Ajuste (±1).
CREATE TABLE dbo.MovimientoInventario
(
    movimiento_id   INT IDENTITY(1,1)
                        CONSTRAINT PK_MovimientoInventario PRIMARY KEY,
    producto_id     INT NOT NULL
                        CONSTRAINT FK_MovimientoInventario_Producto FOREIGN KEY REFERENCES dbo.Producto (producto_id) ON DELETE NO ACTION,
    tipo            NVARCHAR(20) NOT NULL,
    signo           SMALLINT NOT NULL
                        CONSTRAINT DF_MovimientoInventario_signo DEFAULT (1),
    cantidad        INT NOT NULL,
    usuario_id      INT NOT NULL
                        CONSTRAINT FK_MovimientoInventario_Usuario FOREIGN KEY REFERENCES dbo.Usuario (usuario_id) ON DELETE NO ACTION,
    pedido_id       INT NULL
                        CONSTRAINT FK_MovimientoInventario_Pedido FOREIGN KEY REFERENCES dbo.Pedido (pedido_id) ON DELETE NO ACTION,
    motivo          NVARCHAR(255) NOT NULL,
    fecha           DATETIME2 NOT NULL
                        CONSTRAINT DF_MovimientoInventario_fecha DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_MovimientoInventario_tipo CHECK (tipo IN (N'Entrada', N'Salida', N'Ajuste', N'Devolucion')),
    CONSTRAINT CK_MovimientoInventario_signo CHECK (signo IN (1, -1)),
    CONSTRAINT CK_MovimientoInventario_cantidad CHECK (cantidad > 0),
    CONSTRAINT CK_MovimientoInventario_tipo_signo CHECK
    (
        (tipo IN (N'Entrada', N'Devolucion') AND signo = 1)
        OR (tipo = N'Salida' AND signo = -1)
        OR (tipo = N'Ajuste' AND signo IN (1, -1))
    )
);
GO

-- 23) dbo.HistorialEstadoPedido — bitácora de transiciones de estado del pedido
CREATE TABLE dbo.HistorialEstadoPedido
(
    historial_id     INT IDENTITY(1,1)
                         CONSTRAINT PK_HistorialEstadoPedido PRIMARY KEY,
    pedido_id        INT NOT NULL
                         CONSTRAINT FK_HistorialEstadoPedido_Pedido FOREIGN KEY REFERENCES dbo.Pedido (pedido_id) ON DELETE NO ACTION,
    estado_anterior  NVARCHAR(20) NULL,
    estado_nuevo     NVARCHAR(20) NOT NULL,
    usuario_id       INT NOT NULL
                         CONSTRAINT FK_HistorialEstadoPedido_Usuario FOREIGN KEY REFERENCES dbo.Usuario (usuario_id) ON DELETE NO ACTION,
    observacion      NVARCHAR(255) NULL,
    fecha_cambio     DATETIME2 NOT NULL
                         CONSTRAINT DF_HistorialEstadoPedido_fecha_cambio DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_HistorialEstadoPedido_estado_nuevo CHECK (estado_nuevo IN (N'Pendiente', N'Confirmado', N'En preparacion', N'Enviado', N'Entregado', N'Cancelado'))
);
GO

-- 24) dbo.PagoSimulado — pago de un pedido con estado y referencia única
CREATE TABLE dbo.PagoSimulado
(
    pago_id          INT IDENTITY(1,1)
                         CONSTRAINT PK_PagoSimulado PRIMARY KEY,
    pedido_id        INT NOT NULL
                         CONSTRAINT FK_PagoSimulado_Pedido FOREIGN KEY REFERENCES dbo.Pedido (pedido_id) ON DELETE NO ACTION,
    metodo_pago_id   INT NOT NULL
                         CONSTRAINT FK_PagoSimulado_MetodoPago FOREIGN KEY REFERENCES dbo.MetodoPago (metodo_pago_id) ON DELETE NO ACTION,
    monto            DECIMAL(12,2) NOT NULL,
    estado           NVARCHAR(20) NOT NULL,
    referencia       NVARCHAR(80) NOT NULL
                         CONSTRAINT UQ_PagoSimulado_referencia UNIQUE,
    fecha_pago       DATETIME2 NOT NULL
                         CONSTRAINT DF_PagoSimulado_fecha_pago DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_PagoSimulado_monto CHECK (monto >= 0),
    CONSTRAINT CK_PagoSimulado_estado CHECK (estado IN (N'Aprobado', N'Rechazado', N'Reembolsado'))
);
GO

-- 25) dbo.Envio — 1 envío por pedido (pedido_id UNIQUE)
CREATE TABLE dbo.Envio
(
    envio_id               INT IDENTITY(1,1)
                               CONSTRAINT PK_Envio PRIMARY KEY,
    pedido_id              INT NOT NULL
                               CONSTRAINT FK_Envio_Pedido FOREIGN KEY REFERENCES dbo.Pedido (pedido_id) ON DELETE NO ACTION,
    tipo_entrega           NVARCHAR(20) NOT NULL,
    estado                 NVARCHAR(30) NOT NULL
                               CONSTRAINT DF_Envio_estado DEFAULT (N'Pendiente'),
    codigo_seguimiento     NVARCHAR(60) NOT NULL
                               CONSTRAINT UQ_Envio_codigo_seguimiento UNIQUE,
    fecha_envio            DATETIME2 NULL,
    fecha_entrega          DATETIME2 NULL,
    CONSTRAINT CK_Envio_tipo_entrega CHECK (tipo_entrega IN (N'Digital', N'FisicoSimulado')),
    CONSTRAINT CK_Envio_estado CHECK (estado IN (N'Pendiente', N'Preparando', N'Enviado', N'Entregado', N'Cancelado')),
    CONSTRAINT UQ_Envio_pedido UNIQUE (pedido_id)
);
GO

-- 26) dbo.Resena — calificación 1..5; 1 reseña por (producto, cliente)
CREATE TABLE dbo.Resena
(
    resena_id      INT IDENTITY(1,1)
                       CONSTRAINT PK_Resena PRIMARY KEY,
    producto_id    INT NOT NULL
                       CONSTRAINT FK_Resena_Producto FOREIGN KEY REFERENCES dbo.Producto (producto_id) ON DELETE NO ACTION,
    cliente_id     INT NOT NULL
                       CONSTRAINT FK_Resena_Cliente FOREIGN KEY REFERENCES dbo.Cliente (cliente_id) ON DELETE NO ACTION,
    calificacion   TINYINT NOT NULL,
    comentario     NVARCHAR(600) NOT NULL,
    fecha          DATETIME2 NOT NULL
                       CONSTRAINT DF_Resena_fecha DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT CK_Resena_calificacion CHECK (calificacion BETWEEN 1 AND 5),
    CONSTRAINT UQ_Resena_producto_cliente UNIQUE (producto_id, cliente_id)
);
GO

-- 27) dbo.AuditoriaPrecioProducto — auditoría de cambios de precio (apéndice-only)
CREATE TABLE dbo.AuditoriaPrecioProducto
(
    auditoria_precio_id   INT IDENTITY(1,1)
                              CONSTRAINT PK_AuditoriaPrecioProducto PRIMARY KEY,
    producto_id           INT NOT NULL
                              CONSTRAINT FK_AuditoriaPrecioProducto_Producto FOREIGN KEY REFERENCES dbo.Producto (producto_id) ON DELETE NO ACTION,
    precio_anterior       DECIMAL(12,2) NOT NULL,
    precio_nuevo          DECIMAL(12,2) NOT NULL,
    usuario_id            INT NOT NULL
                              CONSTRAINT FK_AuditoriaPrecioProducto_Usuario FOREIGN KEY REFERENCES dbo.Usuario (usuario_id) ON DELETE NO ACTION,
    fecha_cambio          DATETIME2 NOT NULL
                              CONSTRAINT DF_AuditoriaPrecioProducto_fecha_cambio DEFAULT (SYSUTCDATETIME())
);
GO

-- 28) dbo.AuditoriaEstadoPedido — auditoría de cambios de estado del pedido (apéndice-only)
CREATE TABLE dbo.AuditoriaEstadoPedido
(
    auditoria_estado_id   INT IDENTITY(1,1)
                              CONSTRAINT PK_AuditoriaEstadoPedido PRIMARY KEY,
    pedido_id             INT NOT NULL
                              CONSTRAINT FK_AuditoriaEstadoPedido_Pedido FOREIGN KEY REFERENCES dbo.Pedido (pedido_id) ON DELETE NO ACTION,
    estado_anterior       NVARCHAR(20) NOT NULL,
    estado_nuevo          NVARCHAR(20) NOT NULL,
    usuario_id            INT NOT NULL
                              CONSTRAINT FK_AuditoriaEstadoPedido_Usuario FOREIGN KEY REFERENCES dbo.Usuario (usuario_id) ON DELETE NO ACTION,
    fecha_cambio          DATETIME2 NOT NULL
                              CONSTRAINT DF_AuditoriaEstadoPedido_fecha_cambio DEFAULT (SYSUTCDATETIME())
);
GO

-- ============================================================================
-- §1.4 ÍNDICES NO AGRUPADOS OBLIGATORIOS (6) — con justificación de rendimiento
-- ============================================================================

-- Índice 1 de 6 — IX_Producto_Filtros
-- ACELERA: dbo.sp_buscar_productos, dbo.sp_facetas_catalogo y la vista
--          dbo.vw_catalogo_disponible (catálogo del frontend / data_adapter.js).
-- PATRÓN: Covering Index. La clave (activo, categoria_id, marca_id,
--         tipo_producto_id, precio_actual) resuelve como SEEK los filtros
--         combinados de catálogo (activo + categoría + marca + tipo + rango de
--         precio); las columnas INCLUDE (nombre, sku, plataforma_id, region_id)
--         cubren el resto de la proyección evitando Key Lookup hacia la tabla
--         base en las búsquedas por facetas.
CREATE INDEX IX_Producto_Filtros
    ON dbo.Producto (activo, categoria_id, marca_id, tipo_producto_id, precio_actual)
    INCLUDE (nombre, sku, plataforma_id, region_id);
GO

-- Índice 2 de 6 — IX_Pedido_Fecha_Estado
-- ACELERA: dbo.sp_reporte_r4 / sp_reporte_r9 (evolución y comparación mensual),
--          sp_reporte_r10 (resumen de pedidos por estado/rango) y la vista
--          dbo.vw_resumen_comercial.
-- PATRÓN: Seek por prefijo (estado_actual) + intervalo de fecha_pedido. Con
--         INCLUDE (cliente_id, total) las agregaciones por cliente y por monto
--         se resuelven completamente en el índice (Covering), sin tocar la
--         tabla base de pedidos.
CREATE INDEX IX_Pedido_Fecha_Estado
    ON dbo.Pedido (estado_actual, fecha_pedido)
    INCLUDE (cliente_id, total);
GO

-- Índice 3 de 6 — IX_DetallePedido_Producto
-- ACELERA: sp_reporte_r1/r2/r3/r5/r7 (top de clientes, matriz por categoría,
--          ventas por marca, top productos, rentabilidad) y la vista
--          dbo.vw_resumen_comercial.
-- PATRÓN: Covering Index por producto. Toda la aritmética de ventas
--         (cantidad, precio_unitario_historico, costo_unitario_historico,
--         subtotal_linea) y el enlace al pedido (pedido_id) están en las hojas
--         del índice, de modo que los JOIN con Pedido/Productos y las SUM()
--         no generan Key Lookup (la agregación se lee secuencialmente de las
--         hojas del índice).
CREATE INDEX IX_DetallePedido_Producto
    ON dbo.DetallePedido (producto_id)
    INCLUDE (pedido_id, cantidad, precio_unitario_historico, costo_unitario_historico, subtotal_linea);
GO

-- Índice 4 de 6 — IX_CodigoDigital_Disponible
-- ACELERA: dbo.sp_confirmar_pedido (reserva de claves con UPDLOCK, READPAST),
--          dbo.sp_cambiar_estado_pedido y sp_cancelar_pedido.
-- PATRÓN: Filtered Index. Sólo indexa las filas estado = N'Disponible'
--         (la fracción consultada para reservar stock de códigos), lo que da
--         un índice pequeño y Seek directo por (producto_id, estado). Requiere
--         SET ANSI_NULLS/QUOTED_IDENTIFIER ON para su mantenimiento.
CREATE INDEX IX_CodigoDigital_Disponible
    ON dbo.CodigoDigital (producto_id, estado)
    WHERE estado = N'Disponible';
GO

-- Índice 5 de 6 — IX_MovimientoInventario_Producto_Fecha
-- ACELERA: consultas de kardex por producto (dbo.sp_reporte_r6 y auditorías de
--          inventario) y la conciliación existencia vs. movimientos.
-- PATRÓN: Seek por producto con lectura en orden DESC de fecha (las hojas se
--         recorren hacia atrás), que devuelve los últimos movimientos de un
--         producto sin Sort ni Scan; rango de fechas también resuelve por Seek.
CREATE INDEX IX_MovimientoInventario_Producto_Fecha
    ON dbo.MovimientoInventario (producto_id, fecha DESC);
GO

-- Índice 6 de 6 — IX_Resena_Producto
-- ACELERA: dbo.vw_catalogo_disponible (calificacion_promedio / total_resenas),
--          dbo.sp_obtener_producto (resultset de reseñas) y sp_crear_resena.
-- PATRÓN: Covering Index. El Seek por producto_id + INCLUDE (calificacion)
--         permite calcular AVG/COUNT de calificaciones leyendo sólo el índice,
--         sin Key Lookup sobre la tabla base de reseñas.
CREATE INDEX IX_Resena_Producto
    ON dbo.Resena (producto_id)
    INCLUDE (calificacion);
GO

-- ============================================================================
-- §1.5 SEGURIDAD DE MÍNIMO PRIVILEGIO (sin secretos embebidos)
-- ----------------------------------------------------------------------------
-- Se crea un ROL de aplicación (rl_vortex_app) y un USUARIO de base de datos
-- sin LOGIN asociado (vortex_app_user). El rol NO recibe permisos directos
-- sobre las tablas base: los SPs (03/06) y las vistas (04) otorgan sus
-- permisos a este rol y son la única superficie de acceso de la aplicación.
--
-- VINCULACIÓN A UN LOGIN EN PRODUCCIÓN (sin contraseñas embebidas):
--   1. Crear el LOGIN desde la configuración del servidor (no en este script):
--        CREATE LOGIN vortex_app_login WITH PASSWORD = <desde Secret Vault>;
--   2. Vincularlo al usuario existente sin recrearlo:
--        ALTER USER vortex_app_user WITH LOGIN = vortex_app_login;
--   3. La aplicación abre su conexión con 'vortex_app_login' y hereda los
--      permisos de rl_vortex_app a través de vortex_app_user.
--   Así el script sigue siendo reproducible y no embebe ningún secreto.
-- ============================================================================

CREATE ROLE rl_vortex_app;
GO

CREATE USER vortex_app_user WITHOUT LOGIN;
GO

ALTER ROLE rl_vortex_app ADD MEMBER vortex_app_user;
GO
