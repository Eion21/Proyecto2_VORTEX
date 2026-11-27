/* ============================================================================
   VÓRTEX — sql/06_reportes.sql (Worker S4 · Reportes & Pruebas)
   ----------------------------------------------------------------------------
   Contrato: docs/SQL_CONTRACT.md §6 (ES LEY). No modificar.
   Contenido:
     1) 10 procedimientos almacenados dbo.sp_reporte_r1 .. dbo.sp_reporte_r10
     2) GRANT EXECUTE ... TO rl_vortex_app para cada SP
     3) BLOQUE INDEPENDIENTE: CONSULTAS ANALÍTICAS R1–R10 (contraste vs SPs)
   Regla transversal de VENTAS: SIEMPRE se excluyen pedidos con
   estado_actual = N'Cancelado'. Toda la métrica financiera usa las columnas
   históricas congeladas de dbo.DetallePedido:
     precio_unitario_historico / costo_unitario_historico / subtotal_linea.
   Nota: dbo.sp_reporte_r10 es un listado parametrizado de pedidos (admite
   @estado = N'Cancelado'), por lo que NO excluye cancelados por diseño.
   Codificación: UTF-8 (SSMS o sqlcmd -f 65001).
   Ejecutar después de 01_esquema.sql .. 05_triggers.sql.
============================================================================ */

IF DB_ID(N'VortexDB') IS NULL
BEGIN
    ;THROW 50051, N'La base de datos VortexDB no existe. Ejecute primero 01_esquema.sql.', 1;
END
GO
USE VortexDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
SET NOCOUNT ON;
GO

/* ============================================================================
   R1 — Top N clientes por monto comprado
   dbo.sp_reporte_r1 (@anio INT = NULL, @top INT = 5, @pedidos_minimos INT = 1)
   Debe usar HAVING COUNT(DISTINCT p.pedido_id) >= @pedidos_minimos y DENSE_RANK().
============================================================================ */
IF OBJECT_ID(N'dbo.sp_reporte_r1', N'P') IS NOT NULL DROP PROCEDURE dbo.sp_reporte_r1;
GO
CREATE PROCEDURE dbo.sp_reporte_r1
    @anio INT = NULL,
    @top INT = 5,
    @pedidos_minimos INT = 1
AS
BEGIN
    SET NOCOUNT ON;

    IF @top IS NULL OR @top < 1
    BEGIN
        ;THROW 50061, N'Parámetro @top inválido: debe ser un entero mayor o igual a 1.', 1;
    END;
    IF @pedidos_minimos IS NULL OR @pedidos_minimos < 1
    BEGIN
        ;THROW 50061, N'Parámetro @pedidos_minimos inválido: debe ser un entero mayor o igual a 1.', 1;
    END;

    ;WITH Compras AS
    (
        SELECT
            cl.cliente_id,
            nombre_completo = cl.nombre_completo,
            monto_comprado = CAST(SUM(dp.subtotal_linea) AS DECIMAL(12,2)),
            cantidad_pedidos = COUNT(DISTINCT p.pedido_id),
            productos_distintos = COUNT(DISTINCT dp.producto_id)
        FROM dbo.Cliente cl
        JOIN dbo.Pedido p
            ON p.cliente_id = cl.cliente_id
           AND p.estado_actual <> N'Cancelado'
           AND (@anio IS NULL OR YEAR(p.fecha_pedido) = @anio)
        JOIN dbo.DetallePedido dp
            ON dp.pedido_id = p.pedido_id
        GROUP BY cl.cliente_id, cl.nombre_completo
        HAVING COUNT(DISTINCT p.pedido_id) >= @pedidos_minimos
    )
    SELECT TOP (@top)
        ranking = DENSE_RANK() OVER (ORDER BY monto_comprado DESC, cliente_id),
        cliente_id,
        nombre_completo,
        monto_comprado,
        cantidad_pedidos,
        productos_distintos
    FROM Compras
    ORDER BY ranking, cliente_id;
END
GO
GRANT EXECUTE ON dbo.sp_reporte_r1 TO rl_vortex_app;
GO

/* ============================================================================
   R2 — Matriz cliente × categoría (agregación condicional sobre las 10
   categorías exactas del contrato §2) + total_comprado.
   dbo.sp_reporte_r2 (@anio INT = NULL)
============================================================================ */
IF OBJECT_ID(N'dbo.sp_reporte_r2', N'P') IS NOT NULL DROP PROCEDURE dbo.sp_reporte_r2;
GO
CREATE PROCEDURE dbo.sp_reporte_r2
    @anio INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        cl.cliente_id,
        cliente = cl.nombre_completo,
        [Acción y Aventura]        = CAST(SUM(CASE WHEN cat.nombre = N'Acción y Aventura'        THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
        [Thriller Narrativo]       = CAST(SUM(CASE WHEN cat.nombre = N'Thriller Narrativo'       THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
        [Simulación y Estrategia]  = CAST(SUM(CASE WHEN cat.nombre = N'Simulación y Estrategia'  THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
        [Tarjetas de Saldo]        = CAST(SUM(CASE WHEN cat.nombre = N'Tarjetas de Saldo'        THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
        [Cosméticos y Skins]       = CAST(SUM(CASE WHEN cat.nombre = N'Cosméticos y Skins'       THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
        [Expansiones y Pases]      = CAST(SUM(CASE WHEN cat.nombre = N'Expansiones y Pases'      THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
        [Cuentas de Demostración]  = CAST(SUM(CASE WHEN cat.nombre = N'Cuentas de Demostración'  THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
        [Moneda Virtual]           = CAST(SUM(CASE WHEN cat.nombre = N'Moneda Virtual'           THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
        [RPG y Fantasía]           = CAST(SUM(CASE WHEN cat.nombre = N'RPG y Fantasía'           THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
        [Indie y Cooperativo]      = CAST(SUM(CASE WHEN cat.nombre = N'Indie y Cooperativo'      THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
        total_comprado = CAST(SUM(dp.subtotal_linea) AS DECIMAL(12,2))
    FROM dbo.Cliente cl
    JOIN dbo.Pedido p
        ON p.cliente_id = cl.cliente_id
       AND p.estado_actual <> N'Cancelado'
       AND (@anio IS NULL OR YEAR(p.fecha_pedido) = @anio)
    JOIN dbo.DetallePedido dp
        ON dp.pedido_id = p.pedido_id
    JOIN dbo.Producto pr
        ON pr.producto_id = dp.producto_id
    JOIN dbo.Categoria cat
        ON cat.categoria_id = pr.categoria_id
    GROUP BY cl.cliente_id, cl.nombre_completo
    ORDER BY total_comprado DESC, cl.cliente_id;
END
GO
GRANT EXECUTE ON dbo.sp_reporte_r2 TO rl_vortex_app;
GO

/* ============================================================================
   R3 — Ventas mensuales por marca: SIEMPRE los 12 meses (aunque sean 0).
   CTE recursiva Meses 1..12 + CROSS JOIN dbo.Marca + LEFT JOIN ventas.
   dbo.sp_reporte_r3 (@anio INT = 2026)
============================================================================ */
IF OBJECT_ID(N'dbo.sp_reporte_r3', N'P') IS NOT NULL DROP PROCEDURE dbo.sp_reporte_r3;
GO
CREATE PROCEDURE dbo.sp_reporte_r3
    @anio INT = 2026
AS
BEGIN
    SET NOCOUNT ON;

    IF @anio IS NULL
    BEGIN
        ;THROW 50063, N'Parámetro @anio requerido para el reporte de ventas mensuales por marca.', 1;
    END;

    ;WITH Meses AS
    (
        SELECT mes = 1
        UNION ALL
        SELECT mes + 1 FROM Meses WHERE mes < 12
    ),
    Ventas AS
    (
        SELECT
            m.marca_id,
            mes = MONTH(p.fecha_pedido),
            ventas = SUM(dp.subtotal_linea),
            pedidos = COUNT(DISTINCT p.pedido_id)
        FROM dbo.DetallePedido dp
        JOIN dbo.Pedido p
            ON p.pedido_id = dp.pedido_id
           AND p.estado_actual <> N'Cancelado'
           AND YEAR(p.fecha_pedido) = @anio
        JOIN dbo.Producto pr
            ON pr.producto_id = dp.producto_id
        JOIN dbo.Marca m
            ON m.marca_id = pr.marca_id
        GROUP BY m.marca_id, MONTH(p.fecha_pedido)
    )
    SELECT
        marca_id = m.marca_id,
        marca = m.nombre,
        mes = mm.mes,
        nombre_mes = CHOOSE(mm.mes, N'Enero', N'Febrero', N'Marzo', N'Abril', N'Mayo', N'Junio', N'Julio', N'Agosto', N'Septiembre', N'Octubre', N'Noviembre', N'Diciembre'),
        ventas = CAST(COALESCE(v.ventas, 0) AS DECIMAL(12,2)),
        cantidad_pedidos = COALESCE(v.pedidos, 0)
    FROM dbo.Marca m
    CROSS JOIN Meses mm
    LEFT JOIN Ventas v
        ON v.marca_id = m.marca_id
       AND v.mes = mm.mes
    ORDER BY m.marca_id, mm.mes;
END
GO
GRANT EXECUTE ON dbo.sp_reporte_r3 TO rl_vortex_app;
GO

/* ============================================================================
   R4 — Evolución mensual (12 meses: ventas, cantidad de pedidos, ticket
   promedio; división protegida con NULLIF).
   dbo.sp_reporte_r4 (@anio INT = 2026)
============================================================================ */
IF OBJECT_ID(N'dbo.sp_reporte_r4', N'P') IS NOT NULL DROP PROCEDURE dbo.sp_reporte_r4;
GO
CREATE PROCEDURE dbo.sp_reporte_r4
    @anio INT = 2026
AS
BEGIN
    SET NOCOUNT ON;

    IF @anio IS NULL
    BEGIN
        ;THROW 50064, N'Parámetro @anio requerido para la evolución mensual.', 1;
    END;

    ;WITH Meses AS
    (
        SELECT mes = 1
        UNION ALL
        SELECT mes + 1 FROM Meses WHERE mes < 12
    ),
    VentasMes AS
    (
        SELECT
            mes = MONTH(p.fecha_pedido),
            ventas = SUM(dp.subtotal_linea),
            pedidos = COUNT(DISTINCT p.pedido_id)
        FROM dbo.Pedido p
        JOIN dbo.DetallePedido dp
            ON dp.pedido_id = p.pedido_id
        WHERE p.estado_actual <> N'Cancelado'
          AND YEAR(p.fecha_pedido) = @anio
        GROUP BY MONTH(p.fecha_pedido)
    )
    SELECT
        mes = mm.mes,
        nombre_mes = CHOOSE(mm.mes, N'Enero', N'Febrero', N'Marzo', N'Abril', N'Mayo', N'Junio', N'Julio', N'Agosto', N'Septiembre', N'Octubre', N'Noviembre', N'Diciembre'),
        ventas = CAST(COALESCE(v.ventas, 0) AS DECIMAL(12,2)),
        cantidad_pedidos = COALESCE(v.pedidos, 0),
        ticket_promedio = CAST(CAST(COALESCE(v.ventas, 0) AS DECIMAL(19,4)) / NULLIF(COALESCE(v.pedidos, 0), 0) AS DECIMAL(19,4))
    FROM Meses mm
    LEFT JOIN VentasMes v
        ON v.mes = mm.mes
    ORDER BY mm.mes;
END
GO
GRANT EXECUTE ON dbo.sp_reporte_r4 TO rl_vortex_app;
GO

/* ============================================================================
   R5 — Top 10 productos por UNIDADES y Top 10 por INGRESOS (dos resultsets),
   con marca y categoría, usando DENSE_RANK().
   dbo.sp_reporte_r5 (@anio INT = NULL)
============================================================================ */
IF OBJECT_ID(N'dbo.sp_reporte_r5', N'P') IS NOT NULL DROP PROCEDURE dbo.sp_reporte_r5;
GO
CREATE PROCEDURE dbo.sp_reporte_r5
    @anio INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    /* Resultset 1: Top 10 productos por unidades vendidas */
    ;WITH Ventas AS
    (
        SELECT
            dp.producto_id,
            unidades = SUM(dp.cantidad),
            ingresos = SUM(dp.subtotal_linea)
        FROM dbo.DetallePedido dp
        JOIN dbo.Pedido p
            ON p.pedido_id = dp.pedido_id
           AND p.estado_actual <> N'Cancelado'
           AND (@anio IS NULL OR YEAR(p.fecha_pedido) = @anio)
        GROUP BY dp.producto_id
    ),
    Ranked AS
    (
        SELECT
            pr.producto_id,
            sku = pr.sku,
            producto = pr.nombre,
            marca = m.nombre,
            categoria = cat.nombre,
            v.unidades,
            v.ingresos,
            ranking = DENSE_RANK() OVER (ORDER BY v.unidades DESC, pr.producto_id)
        FROM Ventas v
        JOIN dbo.Producto pr ON pr.producto_id = v.producto_id
        JOIN dbo.Marca m ON m.marca_id = pr.marca_id
        JOIN dbo.Categoria cat ON cat.categoria_id = pr.categoria_id
    )
    SELECT TOP (10)
        ranking,
        producto_id,
        sku,
        producto,
        marca,
        categoria,
        unidades,
        ingresos = CAST(ingresos AS DECIMAL(12,2))
    FROM Ranked
    ORDER BY ranking, producto_id;

    /* Resultset 2: Top 10 productos por ingresos */
    ;WITH Ventas AS
    (
        SELECT
            dp.producto_id,
            unidades = SUM(dp.cantidad),
            ingresos = SUM(dp.subtotal_linea)
        FROM dbo.DetallePedido dp
        JOIN dbo.Pedido p
            ON p.pedido_id = dp.pedido_id
           AND p.estado_actual <> N'Cancelado'
           AND (@anio IS NULL OR YEAR(p.fecha_pedido) = @anio)
        GROUP BY dp.producto_id
    ),
    Ranked AS
    (
        SELECT
            pr.producto_id,
            sku = pr.sku,
            producto = pr.nombre,
            marca = m.nombre,
            categoria = cat.nombre,
            v.unidades,
            v.ingresos,
            ranking = DENSE_RANK() OVER (ORDER BY v.ingresos DESC, pr.producto_id)
        FROM Ventas v
        JOIN dbo.Producto pr ON pr.producto_id = v.producto_id
        JOIN dbo.Marca m ON m.marca_id = pr.marca_id
        JOIN dbo.Categoria cat ON cat.categoria_id = pr.categoria_id
    )
    SELECT TOP (10)
        ranking,
        producto_id,
        sku,
        producto,
        marca,
        categoria,
        unidades,
        ingresos = CAST(ingresos AS DECIMAL(12,2))
    FROM Ranked
    ORDER BY ranking, producto_id;
END
GO
GRANT EXECUTE ON dbo.sp_reporte_r5 TO rl_vortex_app;
GO

/* ============================================================================
   R6 — Inventario crítico (consulta de dbo.vw_inventario_critico, contrato §3).
   dbo.sp_reporte_r6 ()
============================================================================ */
IF OBJECT_ID(N'dbo.sp_reporte_r6', N'P') IS NOT NULL DROP PROCEDURE dbo.sp_reporte_r6;
GO
CREATE PROCEDURE dbo.sp_reporte_r6
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        producto_id,
        sku,
        nombre,
        marca,
        categoria,
        existencia,
        stock_minimo,
        unidades_faltantes,
        unidades_sugeridas_reposicion,
        costo_actual,
        costo_estimado_reposicion
    FROM dbo.vw_inventario_critico
    ORDER BY unidades_faltantes DESC, existencia ASC, producto_id;
END
GO
GRANT EXECUTE ON dbo.sp_reporte_r6 TO rl_vortex_app;
GO

/* ============================================================================
   R7 — Rentabilidad (ingresos, costo_historico, utilidad_bruta, margen_pct)
   agrupada por producto o por categoría.
   IMPORTANTE: utilidad_bruta = ingresos - costo_historico (NUNCA confundir
   utilidad con ventas).
   dbo.sp_reporte_r7 (@agrupar_por NVARCHAR(20) = N'producto', @anio INT = NULL)
============================================================================ */
IF OBJECT_ID(N'dbo.sp_reporte_r7', N'P') IS NOT NULL DROP PROCEDURE dbo.sp_reporte_r7;
GO
CREATE PROCEDURE dbo.sp_reporte_r7
    @agrupar_por NVARCHAR(20) = N'producto',
    @anio INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF @agrupar_por NOT IN (N'producto', N'categoria')
    BEGIN
        ;THROW 50067, N'Parámetro @agrupar_por inválido: use N''producto'' o N''categoria''.', 1;
    END;

    IF @agrupar_por = N'producto'
    BEGIN
        SELECT
            producto_id = pr.producto_id,
            sku = pr.sku,
            producto = pr.nombre,
            marca = m.nombre,
            categoria = cat.nombre,
            ingresos = CAST(SUM(dp.subtotal_linea) AS DECIMAL(12,2)),
            costo_historico = CAST(SUM(dp.cantidad * dp.costo_unitario_historico) AS DECIMAL(12,2)),
            utilidad_bruta = CAST(SUM(dp.subtotal_linea) - SUM(dp.cantidad * dp.costo_unitario_historico) AS DECIMAL(12,2)),
            margen_pct =
                CASE WHEN SUM(dp.subtotal_linea) = 0 THEN NULL
                     ELSE CAST((SUM(dp.subtotal_linea) - SUM(dp.cantidad * dp.costo_unitario_historico)) * 100.0
                               / NULLIF(SUM(dp.subtotal_linea), 0) AS DECIMAL(14,4))
                END
        FROM dbo.DetallePedido dp
        JOIN dbo.Pedido p
            ON p.pedido_id = dp.pedido_id
           AND p.estado_actual <> N'Cancelado'
           AND (@anio IS NULL OR YEAR(p.fecha_pedido) = @anio)
        JOIN dbo.Producto pr ON pr.producto_id = dp.producto_id
        JOIN dbo.Marca m ON m.marca_id = pr.marca_id
        JOIN dbo.Categoria cat ON cat.categoria_id = pr.categoria_id
        GROUP BY pr.producto_id, pr.sku, pr.nombre, m.nombre, cat.nombre
        ORDER BY utilidad_bruta DESC, pr.producto_id;
    END
    ELSE
    BEGIN
        SELECT
            categoria_id = cat.categoria_id,
            categoria = cat.nombre,
            ingresos = CAST(SUM(dp.subtotal_linea) AS DECIMAL(12,2)),
            costo_historico = CAST(SUM(dp.cantidad * dp.costo_unitario_historico) AS DECIMAL(12,2)),
            utilidad_bruta = CAST(SUM(dp.subtotal_linea) - SUM(dp.cantidad * dp.costo_unitario_historico) AS DECIMAL(12,2)),
            margen_pct =
                CASE WHEN SUM(dp.subtotal_linea) = 0 THEN NULL
                     ELSE CAST((SUM(dp.subtotal_linea) - SUM(dp.cantidad * dp.costo_unitario_historico)) * 100.0
                               / NULLIF(SUM(dp.subtotal_linea), 0) AS DECIMAL(14,4))
                END
        FROM dbo.DetallePedido dp
        JOIN dbo.Pedido p
            ON p.pedido_id = dp.pedido_id
           AND p.estado_actual <> N'Cancelado'
           AND (@anio IS NULL OR YEAR(p.fecha_pedido) = @anio)
        JOIN dbo.Producto pr ON pr.producto_id = dp.producto_id
        JOIN dbo.Categoria cat ON cat.categoria_id = pr.categoria_id
        GROUP BY cat.categoria_id, cat.nombre
        ORDER BY utilidad_bruta DESC, cat.categoria_id;
    END
END
GO
GRANT EXECUTE ON dbo.sp_reporte_r7 TO rl_vortex_app;
GO

/* ============================================================================
   R8 — Clientes sin compras (o sin compras en el rango), con NOT EXISTS
   explícito (el EXISTS/NOT EXISTS interno también excluye los cancelados).
   dbo.sp_reporte_r8 (@desde DATETIME2 = NULL, @hasta DATETIME2 = NULL)
============================================================================ */
IF OBJECT_ID(N'dbo.sp_reporte_r8', N'P') IS NOT NULL DROP PROCEDURE dbo.sp_reporte_r8;
GO
CREATE PROCEDURE dbo.sp_reporte_r8
    @desde DATETIME2 = NULL,
    @hasta DATETIME2 = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF @desde IS NOT NULL AND @hasta IS NOT NULL AND @desde > @hasta
    BEGIN
        ;THROW 50068, N'Parámetros de rango inválidos: @desde no puede ser posterior a @hasta.', 1;
    END;

    SELECT
        cliente_id = cl.cliente_id,
        nombre_completo = cl.nombre_completo,
        correo = u.correo,
        fecha_registro = cl.fecha_registro,
        activo = cl.activo
    FROM dbo.Cliente cl
    JOIN dbo.Usuario u
        ON u.usuario_id = cl.usuario_id
    WHERE NOT EXISTS
    (
        SELECT 1
        FROM dbo.Pedido p
        WHERE p.cliente_id = cl.cliente_id
          AND p.estado_actual <> N'Cancelado'
          AND (@desde IS NULL OR p.fecha_pedido >= @desde)
          AND (@hasta IS NULL OR p.fecha_pedido <= @hasta)
    )
    ORDER BY cl.cliente_id;
END
GO
GRANT EXECUTE ON dbo.sp_reporte_r8 TO rl_vortex_app;
GO

/* ============================================================================
   R9 — Comparación temporal mensual con LAG(ventas) OVER (ORDER BY mes):
   variación absoluta y variación porcentual (división por cero con NULLIF).
   dbo.sp_reporte_r9 (@anio INT = 2026)
============================================================================ */
IF OBJECT_ID(N'dbo.sp_reporte_r9', N'P') IS NOT NULL DROP PROCEDURE dbo.sp_reporte_r9;
GO
CREATE PROCEDURE dbo.sp_reporte_r9
    @anio INT = 2026
AS
BEGIN
    SET NOCOUNT ON;

    IF @anio IS NULL
    BEGIN
        ;THROW 50069, N'Parámetro @anio requerido para la comparación temporal mensual.', 1;
    END;

    ;WITH Meses AS
    (
        SELECT mes = 1
        UNION ALL
        SELECT mes + 1 FROM Meses WHERE mes < 12
    ),
    VentasMes AS
    (
        SELECT
            mes = MONTH(p.fecha_pedido),
            ventas = SUM(dp.subtotal_linea)
        FROM dbo.Pedido p
        JOIN dbo.DetallePedido dp
            ON dp.pedido_id = p.pedido_id
        WHERE p.estado_actual <> N'Cancelado'
          AND YEAR(p.fecha_pedido) = @anio
        GROUP BY MONTH(p.fecha_pedido)
    ),
    Base AS
    (
        SELECT
            mm.mes,
            ventas = CAST(COALESCE(v.ventas, 0) AS DECIMAL(12,2))
        FROM Meses mm
        LEFT JOIN VentasMes v
            ON v.mes = mm.mes
    ),
    ConLag AS
    (
        SELECT
            mes,
            ventas,
            ventas_mes_anterior = LAG(ventas) OVER (ORDER BY mes)
        FROM Base
    )
    SELECT
        mes,
        nombre_mes = CHOOSE(mes, N'Enero', N'Febrero', N'Marzo', N'Abril', N'Mayo', N'Junio', N'Julio', N'Agosto', N'Septiembre', N'Octubre', N'Noviembre', N'Diciembre'),
        ventas,
        ventas_mes_anterior,
        variacion_absoluta = CAST(ventas - ventas_mes_anterior AS DECIMAL(12,2)),
        variacion_porcentual =
            CASE WHEN ventas_mes_anterior IS NULL OR ventas_mes_anterior = 0 THEN NULL
                 ELSE CAST((ventas - ventas_mes_anterior) * 100.0 / ventas_mes_anterior AS DECIMAL(14,4))
            END
    FROM ConLag
    ORDER BY mes;
END
GO
GRANT EXECUTE ON dbo.sp_reporte_r9 TO rl_vortex_app;
GO

/* ============================================================================
   R10 — Resumen parametrizado de pedidos (estado, número de líneas, total,
   fecha, cliente). Listado: NO excluye cancelados (admite @estado = N'Cancelado').
   dbo.sp_reporte_r10 (@estado NVARCHAR(20) = NULL, @desde DATETIME2 = NULL,
                       @hasta DATETIME2 = NULL, @cliente_id INT = NULL)
============================================================================ */
IF OBJECT_ID(N'dbo.sp_reporte_r10', N'P') IS NOT NULL DROP PROCEDURE dbo.sp_reporte_r10;
GO
CREATE PROCEDURE dbo.sp_reporte_r10
    @estado NVARCHAR(20) = NULL,
    @desde DATETIME2 = NULL,
    @hasta DATETIME2 = NULL,
    @cliente_id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF @estado IS NOT NULL AND @estado NOT IN (N'Pendiente', N'Confirmado', N'En preparacion', N'Enviado', N'Entregado', N'Cancelado')
    BEGIN
        ;THROW 50060, N'Parámetro @estado inválido: use Pendiente, Confirmado, En preparacion, Enviado, Entregado o Cancelado.', 1;
    END;
    IF @desde IS NOT NULL AND @hasta IS NOT NULL AND @desde > @hasta
    BEGIN
        ;THROW 50060, N'Parámetros de rango inválidos: @desde no puede ser posterior a @hasta.', 1;
    END;

    SELECT
        pedido_id = p.pedido_id,
        fecha_pedido = p.fecha_pedido,
        estado_actual = p.estado_actual,
        cliente_id = cl.cliente_id,
        cliente = cl.nombre_completo,
        zona_envio = z.nombre,
        cantidad_lineas = COUNT(dp.detalle_pedido_id),
        unidades = COALESCE(SUM(dp.cantidad), 0),
        subtotal = p.subtotal,
        descuento_total = p.descuento_total,
        costo_envio = p.costo_envio,
        total = p.total
    FROM dbo.Pedido p
    JOIN dbo.Cliente cl
        ON cl.cliente_id = p.cliente_id
    JOIN dbo.ZonaEnvio z
        ON z.zona_id = p.zona_envio_id
    LEFT JOIN dbo.DetallePedido dp
        ON dp.pedido_id = p.pedido_id
    WHERE (@estado IS NULL OR p.estado_actual = @estado)
      AND (@desde IS NULL OR p.fecha_pedido >= @desde)
      AND (@hasta IS NULL OR p.fecha_pedido <= @hasta)
      AND (@cliente_id IS NULL OR p.cliente_id = @cliente_id)
    GROUP BY p.pedido_id, p.fecha_pedido, p.estado_actual,
             cl.cliente_id, cl.nombre_completo, z.nombre,
             p.subtotal, p.descuento_total, p.costo_envio, p.total
    ORDER BY p.fecha_pedido DESC, p.pedido_id DESC;
END
GO
GRANT EXECUTE ON dbo.sp_reporte_r10 TO rl_vortex_app;
GO

/* ============================================================================
   BLOQUE INDEPENDIENTE: CONSULTAS ANALÍTICAS R1–R10
   ----------------------------------------------------------------------------
   Consultas SQL independientes (sin SPs), listas para ejecutar y CONTRASTAR
   contra dbo.sp_reporte_r1 .. dbo.sp_reporte_r10. Todo el bloque es de solo
   lectura: puede ejecutarse el archivo completo sin errores. Las fórmulas
   replican 1:1 las de los SPs (mismos CASTs) para permitir comparación
   exacta al céntimo (véase 07_pruebas.sql, prueba T9).
============================================================================ */
SET NOCOUNT ON;

DECLARE @anio_consulta INT = 2026;
DECLARE @desde_consulta DATETIME2 = '20260101';
DECLARE @hasta_consulta DATETIME2 = '20261231';
DECLARE @estado_consulta NVARCHAR(20) = NULL;
DECLARE @cliente_consulta INT = NULL;

PRINT N'=== CONSULTA INDEPENDIENTE R1: Top 5 clientes 2026 ===';
;WITH Compras AS
(
    SELECT
        cl.cliente_id,
        nombre_completo = cl.nombre_completo,
        monto_comprado = CAST(SUM(dp.subtotal_linea) AS DECIMAL(12,2)),
        cantidad_pedidos = COUNT(DISTINCT p.pedido_id),
        productos_distintos = COUNT(DISTINCT dp.producto_id)
    FROM dbo.Cliente cl
    JOIN dbo.Pedido p
        ON p.cliente_id = cl.cliente_id
       AND p.estado_actual <> N'Cancelado'
       AND (@anio_consulta IS NULL OR YEAR(p.fecha_pedido) = @anio_consulta)
    JOIN dbo.DetallePedido dp
        ON dp.pedido_id = p.pedido_id
    GROUP BY cl.cliente_id, cl.nombre_completo
    HAVING COUNT(DISTINCT p.pedido_id) >= 1
)
SELECT TOP (5)
    ranking = DENSE_RANK() OVER (ORDER BY monto_comprado DESC, cliente_id),
    cliente_id, nombre_completo, monto_comprado, cantidad_pedidos, productos_distintos
FROM Compras
ORDER BY ranking, cliente_id;

PRINT N'=== CONSULTA INDEPENDIENTE R2: matriz cliente x categoria 2026 ===';
SELECT
    cl.cliente_id,
    cliente = cl.nombre_completo,
    [Acción y Aventura]        = CAST(SUM(CASE WHEN cat.nombre = N'Acción y Aventura'        THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
    [Thriller Narrativo]       = CAST(SUM(CASE WHEN cat.nombre = N'Thriller Narrativo'       THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
    [Simulación y Estrategia]  = CAST(SUM(CASE WHEN cat.nombre = N'Simulación y Estrategia'  THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
    [Tarjetas de Saldo]        = CAST(SUM(CASE WHEN cat.nombre = N'Tarjetas de Saldo'        THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
    [Cosméticos y Skins]       = CAST(SUM(CASE WHEN cat.nombre = N'Cosméticos y Skins'       THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
    [Expansiones y Pases]      = CAST(SUM(CASE WHEN cat.nombre = N'Expansiones y Pases'      THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
    [Cuentas de Demostración]  = CAST(SUM(CASE WHEN cat.nombre = N'Cuentas de Demostración'  THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
    [Moneda Virtual]           = CAST(SUM(CASE WHEN cat.nombre = N'Moneda Virtual'           THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
    [RPG y Fantasía]           = CAST(SUM(CASE WHEN cat.nombre = N'RPG y Fantasía'           THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
    [Indie y Cooperativo]      = CAST(SUM(CASE WHEN cat.nombre = N'Indie y Cooperativo'      THEN dp.subtotal_linea ELSE 0 END) AS DECIMAL(12,2)),
    total_comprado = CAST(SUM(dp.subtotal_linea) AS DECIMAL(12,2))
FROM dbo.Cliente cl
JOIN dbo.Pedido p
    ON p.cliente_id = cl.cliente_id
   AND p.estado_actual <> N'Cancelado'
   AND (@anio_consulta IS NULL OR YEAR(p.fecha_pedido) = @anio_consulta)
JOIN dbo.DetallePedido dp ON dp.pedido_id = p.pedido_id
JOIN dbo.Producto pr ON pr.producto_id = dp.producto_id
JOIN dbo.Categoria cat ON cat.categoria_id = pr.categoria_id
GROUP BY cl.cliente_id, cl.nombre_completo
ORDER BY total_comprado DESC, cl.cliente_id;

PRINT N'=== CONSULTA INDEPENDIENTE R3: ventas mensuales por marca (12 meses) ===';
;WITH Meses AS
(
    SELECT mes = 1
    UNION ALL
    SELECT mes + 1 FROM Meses WHERE mes < 12
),
VentasMarca AS
(
    SELECT
        m.marca_id,
        mes = MONTH(p.fecha_pedido),
        ventas = SUM(dp.subtotal_linea),
        pedidos = COUNT(DISTINCT p.pedido_id)
    FROM dbo.DetallePedido dp
    JOIN dbo.Pedido p
        ON p.pedido_id = dp.pedido_id
       AND p.estado_actual <> N'Cancelado'
       AND YEAR(p.fecha_pedido) = @anio_consulta
    JOIN dbo.Producto pr ON pr.producto_id = dp.producto_id
    JOIN dbo.Marca m ON m.marca_id = pr.marca_id
    GROUP BY m.marca_id, MONTH(p.fecha_pedido)
)
SELECT
    marca_id = m.marca_id,
    marca = m.nombre,
    mes = mm.mes,
    nombre_mes = CHOOSE(mm.mes, N'Enero', N'Febrero', N'Marzo', N'Abril', N'Mayo', N'Junio', N'Julio', N'Agosto', N'Septiembre', N'Octubre', N'Noviembre', N'Diciembre'),
    ventas = CAST(COALESCE(v.ventas, 0) AS DECIMAL(12,2)),
    cantidad_pedidos = COALESCE(v.pedidos, 0)
FROM dbo.Marca m
CROSS JOIN Meses mm
LEFT JOIN VentasMarca v
    ON v.marca_id = m.marca_id AND v.mes = mm.mes
ORDER BY m.marca_id, mm.mes;

PRINT N'=== CONSULTA INDEPENDIENTE R4: evolución mensual (12 meses) ===';
;WITH Meses AS
(
    SELECT mes = 1
    UNION ALL
    SELECT mes + 1 FROM Meses WHERE mes < 12
),
VentasMes AS
(
    SELECT
        mes = MONTH(p.fecha_pedido),
        ventas = SUM(dp.subtotal_linea),
        pedidos = COUNT(DISTINCT p.pedido_id)
    FROM dbo.Pedido p
    JOIN dbo.DetallePedido dp ON dp.pedido_id = p.pedido_id
    WHERE p.estado_actual <> N'Cancelado'
      AND YEAR(p.fecha_pedido) = @anio_consulta
    GROUP BY MONTH(p.fecha_pedido)
)
SELECT
    mes = mm.mes,
    nombre_mes = CHOOSE(mm.mes, N'Enero', N'Febrero', N'Marzo', N'Abril', N'Mayo', N'Junio', N'Julio', N'Agosto', N'Septiembre', N'Octubre', N'Noviembre', N'Diciembre'),
    ventas = CAST(COALESCE(v.ventas, 0) AS DECIMAL(12,2)),
    cantidad_pedidos = COALESCE(v.pedidos, 0),
    ticket_promedio = CAST(CAST(COALESCE(v.ventas, 0) AS DECIMAL(19,4)) / NULLIF(COALESCE(v.pedidos, 0), 0) AS DECIMAL(19,4))
FROM Meses mm
LEFT JOIN VentasMes v ON v.mes = mm.mes
ORDER BY mm.mes;

PRINT N'=== CONSULTA INDEPENDIENTE R5a: Top 10 productos por unidades ===';
;WITH Ventas AS
(
    SELECT
        dp.producto_id,
        unidades = SUM(dp.cantidad),
        ingresos = SUM(dp.subtotal_linea)
    FROM dbo.DetallePedido dp
    JOIN dbo.Pedido p
        ON p.pedido_id = dp.pedido_id
       AND p.estado_actual <> N'Cancelado'
       AND (@anio_consulta IS NULL OR YEAR(p.fecha_pedido) = @anio_consulta)
    GROUP BY dp.producto_id
),
Ranked AS
(
    SELECT
        pr.producto_id, sku = pr.sku, producto = pr.nombre,
        marca = m.nombre, categoria = cat.nombre,
        v.unidades, v.ingresos,
        ranking = DENSE_RANK() OVER (ORDER BY v.unidades DESC, pr.producto_id)
    FROM Ventas v
    JOIN dbo.Producto pr ON pr.producto_id = v.producto_id
    JOIN dbo.Marca m ON m.marca_id = pr.marca_id
    JOIN dbo.Categoria cat ON cat.categoria_id = pr.categoria_id
)
SELECT TOP (10) ranking, producto_id, sku, producto, marca, categoria, unidades, ingresos = CAST(ingresos AS DECIMAL(12,2))
FROM Ranked
ORDER BY ranking, producto_id;

PRINT N'=== CONSULTA INDEPENDIENTE R5b: Top 10 productos por ingresos ===';
;WITH Ventas AS
(
    SELECT
        dp.producto_id,
        unidades = SUM(dp.cantidad),
        ingresos = SUM(dp.subtotal_linea)
    FROM dbo.DetallePedido dp
    JOIN dbo.Pedido p
        ON p.pedido_id = dp.pedido_id
       AND p.estado_actual <> N'Cancelado'
       AND (@anio_consulta IS NULL OR YEAR(p.fecha_pedido) = @anio_consulta)
    GROUP BY dp.producto_id
),
Ranked AS
(
    SELECT
        pr.producto_id, sku = pr.sku, producto = pr.nombre,
        marca = m.nombre, categoria = cat.nombre,
        v.unidades, v.ingresos,
        ranking = DENSE_RANK() OVER (ORDER BY v.ingresos DESC, pr.producto_id)
    FROM Ventas v
    JOIN dbo.Producto pr ON pr.producto_id = v.producto_id
    JOIN dbo.Marca m ON m.marca_id = pr.marca_id
    JOIN dbo.Categoria cat ON cat.categoria_id = pr.categoria_id
)
SELECT TOP (10) ranking, producto_id, sku, producto, marca, categoria, unidades, ingresos = CAST(ingresos AS DECIMAL(12,2))
FROM Ranked
ORDER BY ranking, producto_id;

PRINT N'=== CONSULTA INDEPENDIENTE R6: inventario critico ===';
SELECT
    producto_id, sku, nombre, marca, categoria, existencia, stock_minimo,
    unidades_faltantes, unidades_sugeridas_reposicion, costo_actual, costo_estimado_reposicion
FROM dbo.vw_inventario_critico
ORDER BY unidades_faltantes DESC, existencia ASC, producto_id;

PRINT N'=== CONSULTA INDEPENDIENTE R7a: rentabilidad por producto 2026 ===';
SELECT
    producto_id = pr.producto_id,
    sku = pr.sku,
    producto = pr.nombre,
    marca = m.nombre,
    categoria = cat.nombre,
    ingresos = CAST(SUM(dp.subtotal_linea) AS DECIMAL(12,2)),
    costo_historico = CAST(SUM(dp.cantidad * dp.costo_unitario_historico) AS DECIMAL(12,2)),
    utilidad_bruta = CAST(SUM(dp.subtotal_linea) - SUM(dp.cantidad * dp.costo_unitario_historico) AS DECIMAL(12,2)),
    margen_pct =
        CASE WHEN SUM(dp.subtotal_linea) = 0 THEN NULL
             ELSE CAST((SUM(dp.subtotal_linea) - SUM(dp.cantidad * dp.costo_unitario_historico)) * 100.0
                       / NULLIF(SUM(dp.subtotal_linea), 0) AS DECIMAL(14,4))
        END
FROM dbo.DetallePedido dp
JOIN dbo.Pedido p
    ON p.pedido_id = dp.pedido_id
   AND p.estado_actual <> N'Cancelado'
   AND (@anio_consulta IS NULL OR YEAR(p.fecha_pedido) = @anio_consulta)
JOIN dbo.Producto pr ON pr.producto_id = dp.producto_id
JOIN dbo.Marca m ON m.marca_id = pr.marca_id
JOIN dbo.Categoria cat ON cat.categoria_id = pr.categoria_id
GROUP BY pr.producto_id, pr.sku, pr.nombre, m.nombre, cat.nombre
ORDER BY utilidad_bruta DESC, pr.producto_id;

PRINT N'=== CONSULTA INDEPENDIENTE R7b: rentabilidad por categoria 2026 ===';
SELECT
    categoria_id = cat.categoria_id,
    categoria = cat.nombre,
    ingresos = CAST(SUM(dp.subtotal_linea) AS DECIMAL(12,2)),
    costo_historico = CAST(SUM(dp.cantidad * dp.costo_unitario_historico) AS DECIMAL(12,2)),
    utilidad_bruta = CAST(SUM(dp.subtotal_linea) - SUM(dp.cantidad * dp.costo_unitario_historico) AS DECIMAL(12,2)),
    margen_pct =
        CASE WHEN SUM(dp.subtotal_linea) = 0 THEN NULL
             ELSE CAST((SUM(dp.subtotal_linea) - SUM(dp.cantidad * dp.costo_unitario_historico)) * 100.0
                       / NULLIF(SUM(dp.subtotal_linea), 0) AS DECIMAL(14,4))
        END
FROM dbo.DetallePedido dp
JOIN dbo.Pedido p
    ON p.pedido_id = dp.pedido_id
   AND p.estado_actual <> N'Cancelado'
   AND (@anio_consulta IS NULL OR YEAR(p.fecha_pedido) = @anio_consulta)
JOIN dbo.Producto pr ON pr.producto_id = dp.producto_id
JOIN dbo.Categoria cat ON cat.categoria_id = pr.categoria_id
GROUP BY cat.categoria_id, cat.nombre
ORDER BY utilidad_bruta DESC, cat.categoria_id;

PRINT N'=== CONSULTA INDEPENDIENTE R8: clientes sin compras (2026, NOT EXISTS) ===';
SELECT
    cliente_id = cl.cliente_id,
    nombre_completo = cl.nombre_completo,
    correo = u.correo,
    fecha_registro = cl.fecha_registro,
    activo = cl.activo
FROM dbo.Cliente cl
JOIN dbo.Usuario u ON u.usuario_id = cl.usuario_id
WHERE NOT EXISTS
(
    SELECT 1
    FROM dbo.Pedido p
    WHERE p.cliente_id = cl.cliente_id
      AND p.estado_actual <> N'Cancelado'
      AND (@desde_consulta IS NULL OR p.fecha_pedido >= @desde_consulta)
      AND (@hasta_consulta IS NULL OR p.fecha_pedido <= @hasta_consulta)
)
ORDER BY cl.cliente_id;

PRINT N'=== CONSULTA INDEPENDIENTE R9: comparacion temporal mensual con LAG ===';
;WITH Meses AS
(
    SELECT mes = 1
    UNION ALL
    SELECT mes + 1 FROM Meses WHERE mes < 12
),
VentasMes AS
(
    SELECT
        mes = MONTH(p.fecha_pedido),
        ventas = SUM(dp.subtotal_linea)
    FROM dbo.Pedido p
    JOIN dbo.DetallePedido dp ON dp.pedido_id = p.pedido_id
    WHERE p.estado_actual <> N'Cancelado'
      AND YEAR(p.fecha_pedido) = @anio_consulta
    GROUP BY MONTH(p.fecha_pedido)
),
Base AS
(
    SELECT
        mm.mes,
        ventas = CAST(COALESCE(v.ventas, 0) AS DECIMAL(12,2))
    FROM Meses mm
    LEFT JOIN VentasMes v ON v.mes = mm.mes
),
ConLag AS
(
    SELECT
        mes,
        ventas,
        ventas_mes_anterior = LAG(ventas) OVER (ORDER BY mes)
    FROM Base
)
SELECT
    mes,
    nombre_mes = CHOOSE(mes, N'Enero', N'Febrero', N'Marzo', N'Abril', N'Mayo', N'Junio', N'Julio', N'Agosto', N'Septiembre', N'Octubre', N'Noviembre', N'Diciembre'),
    ventas,
    ventas_mes_anterior,
    variacion_absoluta = CAST(ventas - ventas_mes_anterior AS DECIMAL(12,2)),
    variacion_porcentual =
        CASE WHEN ventas_mes_anterior IS NULL OR ventas_mes_anterior = 0 THEN NULL
             ELSE CAST((ventas - ventas_mes_anterior) * 100.0 / ventas_mes_anterior AS DECIMAL(14,4))
        END
FROM ConLag
ORDER BY mes;

PRINT N'=== CONSULTA INDEPENDIENTE R10: resumen de pedidos parametrizado ===';
SELECT
    pedido_id = p.pedido_id,
    fecha_pedido = p.fecha_pedido,
    estado_actual = p.estado_actual,
    cliente_id = cl.cliente_id,
    cliente = cl.nombre_completo,
    zona_envio = z.nombre,
    cantidad_lineas = COUNT(dp.detalle_pedido_id),
    unidades = COALESCE(SUM(dp.cantidad), 0),
    subtotal = p.subtotal,
    descuento_total = p.descuento_total,
    costo_envio = p.costo_envio,
    total = p.total
FROM dbo.Pedido p
JOIN dbo.Cliente cl ON cl.cliente_id = p.cliente_id
JOIN dbo.ZonaEnvio z ON z.zona_id = p.zona_envio_id
LEFT JOIN dbo.DetallePedido dp ON dp.pedido_id = p.pedido_id
WHERE (@estado_consulta IS NULL OR p.estado_actual = @estado_consulta)
  AND (@desde_consulta IS NULL OR p.fecha_pedido >= @desde_consulta)
  AND (@hasta_consulta IS NULL OR p.fecha_pedido <= @hasta_consulta)
  AND (@cliente_consulta IS NULL OR p.cliente_id = @cliente_consulta)
GROUP BY p.pedido_id, p.fecha_pedido, p.estado_actual,
         cl.cliente_id, cl.nombre_completo, z.nombre,
         p.subtotal, p.descuento_total, p.costo_envio, p.total
ORDER BY p.fecha_pedido DESC, p.pedido_id DESC;

PRINT N'=== BLOQUE INDEPENDIENTE R1–R10 COMPLETADO (solo lectura) ===';
GO
