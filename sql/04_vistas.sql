-- ============================================================================
-- VÓRTEX — Fase 1 · sql/04_vistas.sql  (Worker S1: Schema & Views)
-- Motor destino: Microsoft SQL Server 2022 · Base de datos: VortexDB
-- ----------------------------------------------------------------------------
-- Las 4 vistas obligatorias del contrato (docs/SQL_CONTRACT.md §3):
--   1. dbo.vw_catalogo_disponible      — catálogo activo con rating agregado
--                                        e imagen principal (orden = 1).
--   2. dbo.vw_inventario_critico       — stock en nivel crítico y reposición.
--   3. dbo.vw_resumen_comercial        — ingresos / costo histórico / utilidad
--                                        bruta por pedido (excluye Cancelado).
--   4. dbo.vw_biblioteca_digital_cliente — códigos entregados del cliente.
-- Cada CREATE OR ALTER VIEW va en su PROPIO batch (GO) porque CREATE VIEW
-- debe ser la primera sentencia del batch. Al final: GRANT SELECT de las
-- 4 vistas a rl_vortex_app (§1.5).
-- ============================================================================

USE VortexDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- ----------------------------------------------------------------------------
-- 1) dbo.vw_catalogo_disponible
--    ACELERA: listado del catálogo del frontend (data_adapter.js).
--    TÉCNICA: subconsultas/agregación para calificacion_promedio (AVG) y
--             total_resenas (COUNT); LEFT JOIN sobre ImagenProducto filtrada
--             a orden = 1 para imagen_principal (productos sin imagen
--             devuelven NULL sin descartar filas).
-- ----------------------------------------------------------------------------
CREATE OR ALTER VIEW dbo.vw_catalogo_disponible
AS
SELECT
    p.producto_id,
    p.sku,
    p.nombre,
    p.descripcion,
    p.requisitos,
    p.marca_id,
    m.nombre               AS marca,
    p.categoria_id,
    c.nombre               AS categoria,
    p.tipo_producto_id,
    tp.nombre              AS tipo_producto,
    tp.es_simulado,
    tp.requiere_codigo,
    p.plataforma_id,
    pla.nombre             AS plataforma,
    p.region_id,
    reg.codigo             AS region,
    p.precio_actual,
    p.precio_anterior,
    p.costo_actual,
    p.destacado,
    inv.existencia,
    inv.stock_minimo,
    ISNULL(rs.calificacion_promedio, CAST(0 AS DECIMAL(3,2))) AS calificacion_promedio,
    ISNULL(rs.total_resenas, 0)                               AS total_resenas,
    img.url                AS imagen_principal
FROM dbo.Producto AS p
INNER JOIN dbo.Marca            AS m   ON m.marca_id          = p.marca_id
INNER JOIN dbo.Categoria        AS c   ON c.categoria_id      = p.categoria_id
INNER JOIN dbo.TipoProducto     AS tp  ON tp.tipo_producto_id = p.tipo_producto_id
INNER JOIN dbo.Plataforma       AS pla ON pla.plataforma_id   = p.plataforma_id
INNER JOIN dbo.RegionActivacion AS reg ON reg.region_id       = p.region_id
INNER JOIN dbo.Inventario       AS inv ON inv.producto_id     = p.producto_id
LEFT JOIN
(
    SELECT
        producto_id,
        CAST(AVG(CAST(calificacion AS DECIMAL(3,2))) AS DECIMAL(3,2)) AS calificacion_promedio,
        COUNT_BIG(*) AS total_resenas
    FROM dbo.Resena
    GROUP BY producto_id
) AS rs ON rs.producto_id = p.producto_id
LEFT JOIN
(
    SELECT producto_id, url
    FROM dbo.ImagenProducto
    WHERE orden = 1
) AS img ON img.producto_id = p.producto_id
WHERE p.activo = 1;
GO

-- ----------------------------------------------------------------------------
-- 2) dbo.vw_inventario_critico
--    ACELERA: reporte R6 (inventario crítico) y reposición de stock.
--    TÉCNICA: agregación de reposición en línea con CASE / aritmética exacta:
--      unidades_faltantes          = max(0, stock_minimo - existencia)
--      unidades_sugeridas_reposicion = (stock_minimo * 2) - existencia
--      costo_estimado_reposicion   = unidades_sugeridas_reposicion * costo_actual
-- ----------------------------------------------------------------------------
CREATE OR ALTER VIEW dbo.vw_inventario_critico
AS
SELECT
    p.producto_id,
    p.sku,
    p.nombre,
    m.nombre AS marca,
    c.nombre AS categoria,
    inv.existencia,
    inv.stock_minimo,
    CASE WHEN inv.stock_minimo - inv.existencia > 0
         THEN inv.stock_minimo - inv.existencia
         ELSE 0
    END AS unidades_faltantes,
    (inv.stock_minimo * 2) - inv.existencia AS unidades_sugeridas_reposicion,
    p.costo_actual,
    ((inv.stock_minimo * 2) - inv.existencia) * p.costo_actual AS costo_estimado_reposicion
FROM dbo.Inventario AS inv
INNER JOIN dbo.Producto   AS p ON p.producto_id = inv.producto_id
INNER JOIN dbo.Marca      AS m ON m.marca_id    = p.marca_id
INNER JOIN dbo.Categoria  AS c ON c.categoria_id = p.categoria_id
WHERE p.activo = 1
  AND inv.existencia <= inv.stock_minimo;
GO

-- ----------------------------------------------------------------------------
-- 3) dbo.vw_resumen_comercial
--    ACELERA: reportes R4/R7/R9/R10 y cualquier dashboard comercial.
--    TÉCNICA: una fila por pedido con estado_actual <> N'Cancelado';
--             agregación por pedido sobre DetallePedido:
--               ingresos_mercancia   = SUM(dp.subtotal_linea)
--               costo_historico_total= SUM(dp.cantidad * dp.costo_unitario_historico)
--               utilidad_bruta       = ingresos_mercancia - costo_historico_total
--             costo_envio y total_pedido se toman del encabezado del pedido,
--             que por diseño concilian al céntimo con las líneas.
-- ----------------------------------------------------------------------------
CREATE OR ALTER VIEW dbo.vw_resumen_comercial
AS
SELECT
    p.pedido_id,
    p.fecha_pedido,
    YEAR(p.fecha_pedido)  AS anio,
    MONTH(p.fecha_pedido) AS mes,
    p.cliente_id,
    p.estado_actual,
    COUNT_BIG(*) AS cantidad_lineas,
    SUM(dp.cantidad) AS unidades_vendidas,
    SUM(dp.subtotal_linea) AS ingresos_mercancia,
    SUM(dp.cantidad * dp.costo_unitario_historico) AS costo_historico_total,
    SUM(dp.subtotal_linea) - SUM(dp.cantidad * dp.costo_unitario_historico) AS utilidad_bruta,
    p.costo_envio,
    p.total AS total_pedido
FROM dbo.Pedido AS p
INNER JOIN dbo.DetallePedido AS dp ON dp.pedido_id = p.pedido_id
WHERE p.estado_actual <> N'Cancelado'
GROUP BY
    p.pedido_id,
    p.fecha_pedido,
    p.cliente_id,
    p.estado_actual,
    p.costo_envio,
    p.total;
GO

-- ----------------------------------------------------------------------------
-- 4) dbo.vw_biblioteca_digital_cliente
--    ACELERA: sp_biblioteca_digital_cliente (mi biblioteca) y prueba del
--             flujo digital: el código se revela SÓLO cuando el pedido está
--             Enviado/Entregado y el código quedó Entregado.
--    TÉCNICA: filtro estricto del contrato (§3 #4):
--               p.estado_actual IN (N'Enviado', N'Entregado')
--               AND cd.estado = N'Entregado'
-- ----------------------------------------------------------------------------
CREATE OR ALTER VIEW dbo.vw_biblioteca_digital_cliente
AS
SELECT
    p.cliente_id,
    p.pedido_id,
    p.fecha_pedido,
    p.estado_actual,
    pr.producto_id,
    pr.sku,
    pr.nombre           AS producto_nombre,
    pla.nombre          AS plataforma,
    reg.codigo          AS region,
    cd.codigo_id,
    cd.codigo_protegido,
    cd.fecha_asignacion
FROM dbo.Pedido            AS p
INNER JOIN dbo.DetallePedido     AS dp  ON dp.pedido_id    = p.pedido_id
INNER JOIN dbo.Producto          AS pr  ON pr.producto_id  = dp.producto_id
INNER JOIN dbo.Plataforma        AS pla ON pla.plataforma_id = pr.plataforma_id
INNER JOIN dbo.RegionActivacion  AS reg ON reg.region_id   = pr.region_id
INNER JOIN dbo.CodigoDigital     AS cd  ON cd.detalle_pedido_id = dp.detalle_pedido_id
WHERE p.estado_actual IN (N'Enviado', N'Entregado')
  AND cd.estado = N'Entregado';
GO

-- ----------------------------------------------------------------------------
-- §1.5 — Permisos de las vistas al rol de mínimo privilegio rl_vortex_app
--        (sin permisos directos sobre las tablas base).
-- ----------------------------------------------------------------------------
GRANT SELECT ON dbo.vw_catalogo_disponible        TO rl_vortex_app;
GO
GRANT SELECT ON dbo.vw_inventario_critico         TO rl_vortex_app;
GO
GRANT SELECT ON dbo.vw_resumen_comercial          TO rl_vortex_app;
GO
GRANT SELECT ON dbo.vw_biblioteca_digital_cliente TO rl_vortex_app;
GO
