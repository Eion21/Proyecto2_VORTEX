/* ============================================================================
   VÓRTEX — sql/07_pruebas.sql (Worker S4 · Reportes & Pruebas)
   ----------------------------------------------------------------------------
   Batería automatizada T1..T12 que se ejecuta justo después de
   01_esquema.sql .. 06_reportes.sql.
   Contrato: docs/SQL_CONTRACT.md §6 (ES LEY). No modificar.

   Cómo ejecutarla:
     - SSMS: abrir y ejecutar el archivo completo (F5), mensajes en la pestaña
       "Mensajes".
     - sqlcmd: sqlcmd -S <servidor> -E -i sql/07_pruebas.sql -b -f 65001
       (-b aborta ante el primer fallo; las aserciones usan THROW 510XX).

   Convención de aserciones estrictas:
     IF <condicion_inesperada>
     BEGIN
         ;THROW 510XX, N'FALLO PRUEBA TXX: <descripcion>', 1;
     END

   Escenarios:
     T1  Compra exitosa + biblioteca digital (Reservado -> Entregado al Enviar)
     T2  Compra fallida por falta de existencias (50001 + ROLLBACK total)
     T3  Pedido de 2 lineas (una con stock, otra sin) -> falla atomica
     T4  Cancelacion e idempotencia (reintegro exacto; 2a cancelacion = 50020)
     T5  Transiciones de estado invalidas rechazadas por THROW
     T6  Actualizacion de precio sin alterar precio historico + auditoria
     T7  Inserciones duplicadas rechazadas por la BD (2627/2601/50041)
     T8  Triggers de auditoria MULTI-FILA (3 precios + 2 estados en 1 statement)
     T9  Verificacion de reportes: SP vs consulta independiente (igualdad al centavo)
     T10 Concurrencia (referencia a 07_prueba_concurrencia_sesiones.sql) + cero sobreventa
     T11 Seguridad: EXECUTE AS USER = 'vortex_app_user'
     T12 Indices: SET STATISTICS IO ON sobre los 6 indices no agrupados

   Datos de prueba: 2 clientes dedicados (prueba.a@vortex.test /
   prueba.b@vortex.test) + 1 producto dedicado (SKU VX-TEST-CONC-01, desactivado
   al final). Los pedidos de prueba legales quedan cancelados con reintegro
   completo de inventario; el pedido de T1 queda Enviado (es una compra real).
   Codificacion: UTF-8 (SSMS o sqlcmd -f 65001).
============================================================================ */

IF DB_ID(N'VortexDB') IS NULL
BEGIN
    ;THROW 51000, N'La base de datos VortexDB no existe. Ejecute primero 01_esquema.sql .. 06_reportes.sql.', 1;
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
   PREPARACIÓN GLOBAL (clientes de prueba + contexto en tabla temporal)
============================================================================ */
SET NOCOUNT ON;

IF OBJECT_ID(N'tempdb..#prueba_ctx') IS NOT NULL DROP TABLE #prueba_ctx;
CREATE TABLE #prueba_ctx (clave NVARCHAR(40) NOT NULL PRIMARY KEY, valor_int INT NOT NULL);

DECLARE @cli INT = NULL;
DECLARE @usr INT = NULL;

IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE correo = N'prueba.a@vortex.test')
BEGIN
    EXEC dbo.sp_registrar_cliente
        @correo            = N'prueba.a@vortex.test',
        @password_hash     = N'$argon2id$v=19$m=65536,t=3,p=1$cHJ1ZWJhYQ$0123456789abcdef0123456789abcdef0123456789',
        @nombre_completo   = N'CLIENTE PRUEBA A (07_pruebas)',
        @telefono          = N'0000-0000',
        @nuevo_cliente_id  = @cli OUTPUT,
        @nuevo_usuario_id  = @usr OUTPUT;
END;
SELECT @cli = cl.cliente_id
FROM dbo.Cliente cl
JOIN dbo.Usuario u ON u.usuario_id = cl.usuario_id
WHERE u.correo = N'prueba.a@vortex.test';
IF @cli IS NULL
BEGIN
    ;THROW 51000, N'FALLO PREPARACIÓN: no se pudo crear/ubicar el CLIENTE PRUEBA A.', 1;
END;
INSERT INTO #prueba_ctx (clave, valor_int) VALUES (N'cliente_a', @cli);

SET @cli = NULL;
SET @usr = NULL;
IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE correo = N'prueba.b@vortex.test')
BEGIN
    EXEC dbo.sp_registrar_cliente
        @correo            = N'prueba.b@vortex.test',
        @password_hash     = N'$argon2id$v=19$m=65536,t=3,p=1$cHJ1ZWJhYg$9876543210fedcba9876543210fedcba9876543210',
        @nombre_completo   = N'CLIENTE PRUEBA B (07_pruebas)',
        @telefono          = N'0000-0001',
        @nuevo_cliente_id  = @cli OUTPUT,
        @nuevo_usuario_id  = @usr OUTPUT;
END;
SELECT @cli = cl.cliente_id
FROM dbo.Cliente cl
JOIN dbo.Usuario u ON u.usuario_id = cl.usuario_id
WHERE u.correo = N'prueba.b@vortex.test';
IF @cli IS NULL
BEGIN
    ;THROW 51000, N'FALLO PREPARACIÓN: no se pudo crear/ubicar el CLIENTE PRUEBA B.', 1;
END;
INSERT INTO #prueba_ctx (clave, valor_int) VALUES (N'cliente_b', @cli);

-- Carritos de prueba vacíos y sin promoción
DELETE dc
FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id
WHERE ca.cliente_id IN (SELECT valor_int FROM #prueba_ctx WHERE clave IN (N'cliente_a', N'cliente_b'));

UPDATE ca SET promocion_id = NULL
FROM dbo.Carrito ca
WHERE ca.cliente_id IN (SELECT valor_int FROM #prueba_ctx WHERE clave IN (N'cliente_a', N'cliente_b'));

PRINT N'=== PREPARACIÓN GLOBAL LISTA: clientes de prueba A/B creados, carritos vacíos ===';
GO

/* ============================================================================
   T1 — COMPRA EXITOSA + BIBLIOTECA DIGITAL
============================================================================ */
PRINT N'--- T1: COMPRA EXITOSA (carrito + confirmar) y revelado de código en biblioteca ---';
GO
SET NOCOUNT ON;
DECLARE @cliente INT = (SELECT valor_int FROM #prueba_ctx WHERE clave = N'cliente_a');
DECLARE @producto INT, @stock_antes INT, @cod_disp_antes INT, @pedidos_antes INT;
DECLARE @pedido_nuevo INT, @detalle_linea INT, @codigo_id INT, @biblioteca_antes INT, @biblioteca_despues INT;

-- Producto de catálogo con código digital y stock (los productos requiere_codigo=1
-- satisfacen COUNT(CodigoDigital Disponible) = Inventario.existencia).
SELECT TOP (1) @producto = v.producto_id
FROM dbo.vw_catalogo_disponible v
WHERE v.requiere_codigo = 1 AND v.existencia >= 1
ORDER BY v.producto_id;
IF @producto IS NULL
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1 (setup): no hay producto requiere_codigo=1 con existencia >= 1.', 1;
END;

SELECT @stock_antes     = existencia FROM dbo.Inventario WHERE producto_id = @producto;
SELECT @cod_disp_antes  = COUNT(*) FROM dbo.CodigoDigital WHERE producto_id = @producto AND estado = N'Disponible';
SELECT @pedidos_antes   = COUNT(*) FROM dbo.Pedido;
SELECT @biblioteca_antes = COUNT(*) FROM dbo.vw_biblioteca_digital_cliente WHERE cliente_id = @cliente AND producto_id = @producto;
IF @cod_disp_antes < 1
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1 (setup): el producto elegido no tiene códigos Disponible.', 1;
END;

-- Vaciar carrito del cliente de prueba
DELETE dc FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id WHERE ca.cliente_id = @cliente;

EXEC dbo.sp_carrito_agregar @cliente_id = @cliente, @producto_id = @producto, @cantidad = 1;
EXEC dbo.sp_confirmar_pedido
    @cliente_id = @cliente,
    @zona_envio_id = 1,
    @metodo_pago_id = 1,
    @usuario_id = 1,
    @nuevo_pedido_id = @pedido_nuevo OUTPUT;

IF @pedido_nuevo IS NULL
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1: sp_confirmar_pedido no devolvió @nuevo_pedido_id.', 1;
END;
IF NOT EXISTS (SELECT 1 FROM dbo.Pedido WHERE pedido_id = @pedido_nuevo AND cliente_id = @cliente AND estado_actual = N'Confirmado')
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1: el pedido nuevo no existe o no quedó en Confirmado.', 1;
END;
IF (SELECT COUNT(*) FROM dbo.Pedido) <> @pedidos_antes + 1
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1: la cantidad de pedidos no aumentó exactamente en 1.', 1;
END;
IF (SELECT existencia FROM dbo.Inventario WHERE producto_id = @producto) <> @stock_antes - 1
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1: Inventario.existencia no se descontó exactamente en 1.', 1;
END;
IF (SELECT COUNT(*) FROM dbo.CodigoDigital WHERE producto_id = @producto AND estado = N'Disponible') <> @cod_disp_antes - 1
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1: la cantidad de códigos Disponible no se descontó en 1.', 1;
END;
IF NOT EXISTS (SELECT 1
               FROM dbo.CodigoDigital cd
               JOIN dbo.DetallePedido dp ON dp.detalle_pedido_id = cd.detalle_pedido_id
               WHERE dp.pedido_id = @pedido_nuevo AND dp.producto_id = @producto AND cd.estado = N'Reservado')
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1: no hay CodigoDigital Reservado ligado a la línea del pedido.', 1;
END;
IF NOT EXISTS (SELECT 1
               FROM dbo.MovimientoInventario mi
               WHERE mi.producto_id = @producto AND mi.pedido_id = @pedido_nuevo
                 AND mi.tipo = N'Salida' AND mi.signo = -1 AND mi.cantidad = 1)
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1: no se registró MovimientoInventario Salida (signo -1) del pedido.', 1;
END;
SELECT @detalle_linea = dp.detalle_pedido_id
FROM dbo.DetallePedido dp
WHERE dp.pedido_id = @pedido_nuevo AND dp.producto_id = @producto;
SELECT @codigo_id = MIN(cd.codigo_id)
FROM dbo.CodigoDigital cd
WHERE cd.detalle_pedido_id = @detalle_linea AND cd.estado = N'Reservado';
IF @codigo_id IS NULL
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1: no se pudo ubicar el código reservado para verificar la biblioteca.', 1;
END;
-- Mientras el pedido NO está Enviado/Entregado, el código NO puede verse en la biblioteca.
SELECT @biblioteca_despues = COUNT(*)
FROM dbo.vw_biblioteca_digital_cliente
WHERE cliente_id = @cliente AND producto_id = @producto;
IF @biblioteca_despues <> @biblioteca_antes
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1: el código aparece en la biblioteca antes de que el pedido esté Enviado.', 1;
END;

-- Avanzar el pedido: Confirmado -> En preparacion -> Enviado
EXEC dbo.sp_cambiar_estado_pedido @pedido_id = @pedido_nuevo, @estado_nuevo = N'En preparacion', @usuario_id = 1, @observacion = N'PRUEBA T1: a En preparacion';
EXEC dbo.sp_cambiar_estado_pedido @pedido_id = @pedido_nuevo, @estado_nuevo = N'Enviado', @usuario_id = 1, @observacion = N'PRUEBA T1: a Enviado';

IF NOT EXISTS (SELECT 1 FROM dbo.CodigoDigital WHERE codigo_id = @codigo_id AND estado = N'Entregado')
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1: el código reservado no pasó a Entregado al Enviar el pedido.', 1;
END;
IF (SELECT COUNT(*) FROM dbo.vw_biblioteca_digital_cliente WHERE cliente_id = @cliente AND producto_id = @producto) <> @biblioteca_antes + 1
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1: el código NO aparece en vw_biblioteca_digital_cliente tras Enviar.', 1;
END;
IF NOT EXISTS (SELECT 1 FROM dbo.Envio WHERE pedido_id = @pedido_nuevo AND estado = N'Enviado' AND fecha_envio IS NOT NULL)
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1: el Envio no quedó en Enviado con fecha_envio.', 1;
END;
IF NOT EXISTS (SELECT 1
               FROM dbo.HistorialEstadoPedido h
               WHERE h.pedido_id = @pedido_nuevo AND h.estado_anterior = N'Confirmado' AND h.estado_nuevo = N'En preparacion')
    OR NOT EXISTS (SELECT 1
                   FROM dbo.HistorialEstadoPedido h
                   WHERE h.pedido_id = @pedido_nuevo AND h.estado_anterior = N'En preparacion' AND h.estado_nuevo = N'Enviado')
BEGIN
    ;THROW 51001, N'FALLO PRUEBA T1: faltan entradas de HistorialEstadoPedido (En preparacion / Enviado).', 1;
END;

PRINT N'T1 APROBADA: compra exitosa, inventario/código reservado, y el código se revela en la biblioteca al Enviar.';
GO

/* ============================================================================
   T2 — COMPRA FALLIDA POR FALTA DE EXISTENCIAS (50001 + ROLLBACK TOTAL)
============================================================================ */
PRINT N'--- T2: COMPRA FALLIDA POR FALTA DE EXISTENCIAS (error 50001 + ROLLBACK total) ---';
GO
SET NOCOUNT ON;
DECLARE @cliente INT = (SELECT valor_int FROM #prueba_ctx WHERE clave = N'cliente_b');
DECLARE @producto INT, @cantidad INT, @pedidos_antes INT, @stock_antes INT;
DECLARE @ped_dummy INT;

-- El producto más escaso del catálogo; se piden existencia + 1000 unidades.
SELECT TOP (1) @producto = v.producto_id
FROM dbo.vw_catalogo_disponible v
ORDER BY v.existencia ASC, v.producto_id;
SELECT @cantidad = existencia + 1000 FROM dbo.Inventario WHERE producto_id = @producto;
SELECT @pedidos_antes = COUNT(*) FROM dbo.Pedido;
SELECT @stock_antes = existencia FROM dbo.Inventario WHERE producto_id = @producto;

-- Vaciar carrito y forzar la línea (si sp_carrito_agregar valida stock, la
-- forzamos directo para probar la transacción de confirmación).
DELETE dc FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id WHERE ca.cliente_id = @cliente;
BEGIN TRY
    EXEC dbo.sp_carrito_agregar @cliente_id = @cliente, @producto_id = @producto, @cantidad = @cantidad;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() NOT BETWEEN 50000 AND 50099 AND ERROR_NUMBER() NOT IN (2627, 2601)
    BEGIN
        ;THROW;
    END;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF NOT EXISTS (SELECT 1 FROM dbo.Carrito WHERE cliente_id = @cliente)
        INSERT INTO dbo.Carrito (cliente_id, zona_envio_id) VALUES (@cliente, 1);
    IF NOT EXISTS (SELECT 1
                   FROM dbo.DetalleCarrito dc
                   JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id
                   WHERE ca.cliente_id = @cliente AND dc.producto_id = @producto)
        INSERT INTO dbo.DetalleCarrito (carrito_id, producto_id, cantidad)
        SELECT carrito_id, @producto, @cantidad FROM dbo.Carrito WHERE cliente_id = @cliente;
END CATCH;

BEGIN TRY
    EXEC dbo.sp_confirmar_pedido
        @cliente_id = @cliente,
        @zona_envio_id = 1,
        @metodo_pago_id = 1,
        @usuario_id = 1,
        @nuevo_pedido_id = @ped_dummy OUTPUT;
    ;THROW 51002, N'FALLO PRUEBA T2: sp_confirmar_pedido debió fallar por falta de existencias.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() = 51002
    BEGIN
        ;THROW;
    END;
    IF ERROR_NUMBER() <> 50001
    BEGIN
        PRINT N'T2: error inesperado ' + CAST(ERROR_NUMBER() AS NVARCHAR(20)) + N' — ' + ERROR_MESSAGE();
        ;THROW;
    END;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;

IF (SELECT COUNT(*) FROM dbo.Pedido) <> @pedidos_antes
BEGIN
    ;THROW 51002, N'FALLO PRUEBA T2: la compra fallida creó pedidos (ROLLBACK total incumplido).', 1;
END;
IF (SELECT existencia FROM dbo.Inventario WHERE producto_id = @producto) <> @stock_antes
BEGIN
    ;THROW 51002, N'FALLO PRUEBA T2: el stock cambió tras la compra fallida (ROLLBACK total incumplido).', 1;
END;

-- Limpieza: dejar el carrito vacío
DELETE dc FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id WHERE ca.cliente_id = @cliente;

PRINT N'T2 APROBADA: error 50001 capturado y ROLLBACK total (0 pedidos creados, stock intacto).';
GO

/* ============================================================================
   T3 — PEDIDO DE DOS LÍNEAS (una con stock, otra sin) -> FALLA ATÓMICA
============================================================================ */
PRINT N'--- T3: PEDIDO CON 2 LÍNEAS (producto 2 con stock + producto 10 sin stock) -> falla atómica ---';
GO
SET NOCOUNT ON;
DECLARE @cliente INT = (SELECT valor_int FROM #prueba_ctx WHERE clave = N'cliente_a');
DECLARE @prod_ok INT = 2;         -- producto con stock suficiente
DECLARE @prod_mal INT = 10;       -- producto sin stock (se piden 99 unidades)
DECLARE @stock_ok_antes INT, @stock_mal_antes INT, @pedidos_antes INT;
DECLARE @ped_dummy INT;

-- Guarda: si el producto 10 tuviera 99+ unidades, elegir otro sin stock.
IF (SELECT existencia FROM dbo.Inventario WHERE producto_id = @prod_mal) >= 99
BEGIN
    SELECT TOP (1) @prod_mal = v.producto_id
    FROM dbo.vw_catalogo_disponible v
    WHERE v.producto_id <> @prod_ok AND v.existencia < 99
    ORDER BY v.producto_id;
    IF @prod_mal IS NULL
    BEGIN
        ;THROW 51003, N'FALLO PRUEBA T3 (setup): no hay producto con existencia < 99 para forzar la falla.', 1;
    END;
END;
IF (SELECT existencia FROM dbo.Inventario WHERE producto_id = @prod_ok) < 1
BEGIN
    ;THROW 51003, N'FALLO PRUEBA T3 (setup): el producto 2 no tiene stock >= 1.', 1;
END;

SELECT @stock_ok_antes = existencia FROM dbo.Inventario WHERE producto_id = @prod_ok;
SELECT @stock_mal_antes = existencia FROM dbo.Inventario WHERE producto_id = @prod_mal;
SELECT @pedidos_antes = COUNT(*) FROM dbo.Pedido;

-- Vaciar carrito y armar las 2 líneas
DELETE dc FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id WHERE ca.cliente_id = @cliente;
EXEC dbo.sp_carrito_agregar @cliente_id = @cliente, @producto_id = @prod_ok, @cantidad = 1;

-- Línea imposible: si el SP la rechaza al agregar, se fuerza directo en la BD.
BEGIN TRY
    EXEC dbo.sp_carrito_agregar @cliente_id = @cliente, @producto_id = @prod_mal, @cantidad = 99;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() NOT BETWEEN 50000 AND 50099 AND ERROR_NUMBER() NOT IN (2627, 2601)
    BEGIN
        ;THROW;
    END;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF NOT EXISTS (SELECT 1 FROM dbo.Carrito WHERE cliente_id = @cliente)
        INSERT INTO dbo.Carrito (cliente_id, zona_envio_id) VALUES (@cliente, 1);
    IF NOT EXISTS (SELECT 1
                   FROM dbo.DetalleCarrito dc
                   JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id
                   WHERE ca.cliente_id = @cliente AND dc.producto_id = @prod_mal)
        INSERT INTO dbo.DetalleCarrito (carrito_id, producto_id, cantidad)
        SELECT carrito_id, @prod_mal, 99 FROM dbo.Carrito WHERE cliente_id = @cliente;
END CATCH;

IF (SELECT COUNT(DISTINCT dc.producto_id)
    FROM dbo.DetalleCarrito dc
    JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id
    WHERE ca.cliente_id = @cliente) <> 2
BEGIN
    ;THROW 51003, N'FALLO PRUEBA T3 (setup): el carrito no quedó con 2 líneas.', 1;
END;

BEGIN TRY
    EXEC dbo.sp_confirmar_pedido
        @cliente_id = @cliente,
        @zona_envio_id = 1,
        @metodo_pago_id = 1,
        @usuario_id = 1,
        @nuevo_pedido_id = @ped_dummy OUTPUT;
    ;THROW 51003, N'FALLO PRUEBA T3: sp_confirmar_pedido debió fallar por la línea sin stock.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() = 51003
    BEGIN
        ;THROW;
    END;
    IF ERROR_NUMBER() <> 50001
    BEGIN
        PRINT N'T3: error inesperado ' + CAST(ERROR_NUMBER() AS NVARCHAR(20)) + N' — ' + ERROR_MESSAGE();
        ;THROW;
    END;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;

-- El producto que SÍ tenía stock debe quedar 100 % intacto.
IF (SELECT existencia FROM dbo.Inventario WHERE producto_id = @prod_ok) <> @stock_ok_antes
BEGIN
    ;THROW 51003, N'FALLO PRUEBA T3: el stock del producto con stock suficiente NO permaneció intacto.', 1;
END;
IF (SELECT existencia FROM dbo.Inventario WHERE producto_id = @prod_mal) <> @stock_mal_antes
BEGIN
    ;THROW 51003, N'FALLO PRUEBA T3: el stock del producto sin stock cambió inesperadamente.', 1;
END;
IF (SELECT COUNT(*) FROM dbo.Pedido) <> @pedidos_antes
BEGIN
    ;THROW 51003, N'FALLO PRUEBA T3: la falla atómica creó pedidos.', 1;
END;

-- Limpieza: vaciar el carrito
DELETE dc FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id WHERE ca.cliente_id = @cliente;

PRINT N'T3 APROBADA: pedido de 2 líneas rechazado (50001) y stock del producto válido intacto.';
GO

/* ============================================================================
   T4 — CANCELACIÓN E IDEMPOTENCIA (reintegro exacto; 2a cancelación = 50020)
============================================================================ */
PRINT N'--- T4: CANCELACIÓN con reintegro exacto + idempotencia (segunda cancelación = 50020) ---';
GO
SET NOCOUNT ON;
DECLARE @cliente INT = (SELECT valor_int FROM #prueba_ctx WHERE clave = N'cliente_a');
DECLARE @producto INT, @stock_pre INT, @cod_disp_pre INT;
DECLARE @pedido_id INT, @detalle_linea INT, @codigo_id INT;
DECLARE @devoluciones_antes INT;

SELECT TOP (1) @producto = v.producto_id
FROM dbo.vw_catalogo_disponible v
WHERE v.requiere_codigo = 1 AND v.existencia >= 1
ORDER BY v.existencia DESC, v.producto_id;
IF @producto IS NULL
BEGIN
    ;THROW 51004, N'FALLO PRUEBA T4 (setup): no hay producto requiere_codigo=1 con existencia >= 1.', 1;
END;

-- Vaciar carrito, comprar 1 unidad
DELETE dc FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id WHERE ca.cliente_id = @cliente;
EXEC dbo.sp_carrito_agregar @cliente_id = @cliente, @producto_id = @producto, @cantidad = 1;

SELECT @stock_pre = existencia FROM dbo.Inventario WHERE producto_id = @producto;
SELECT @cod_disp_pre = COUNT(*) FROM dbo.CodigoDigital WHERE producto_id = @producto AND estado = N'Disponible';

EXEC dbo.sp_confirmar_pedido
    @cliente_id = @cliente,
    @zona_envio_id = 1,
    @metodo_pago_id = 1,
    @usuario_id = 1,
    @nuevo_pedido_id = @pedido_id OUTPUT;
IF @pedido_id IS NULL
BEGIN
    ;THROW 51004, N'FALLO PRUEBA T4: no se pudo crear el pedido de prueba.', 1;
END;

-- Ubicar el código reservado (antes de cancelar)
SELECT @detalle_linea = dp.detalle_pedido_id
FROM dbo.DetallePedido dp
WHERE dp.pedido_id = @pedido_id AND dp.producto_id = @producto;
SELECT @codigo_id = MIN(cd.codigo_id)
FROM dbo.CodigoDigital cd
WHERE cd.detalle_pedido_id = @detalle_linea AND cd.estado = N'Reservado';
IF @codigo_id IS NULL
BEGIN
    ;THROW 51004, N'FALLO PRUEBA T4: no hay código Reservado en el pedido a cancelar.', 1;
END;

-- Cancelar
EXEC dbo.sp_cancelar_pedido @pedido_id = @pedido_id, @usuario_id = 1, @motivo = N'PRUEBA T4: cancelación con reintegro';

IF NOT EXISTS (SELECT 1 FROM dbo.Pedido WHERE pedido_id = @pedido_id AND estado_actual = N'Cancelado' AND inventario_devuelto = 1)
BEGIN
    ;THROW 51004, N'FALLO PRUEBA T4: el pedido no quedó Cancelado con inventario_devuelto = 1.', 1;
END;
IF (SELECT existencia FROM dbo.Inventario WHERE producto_id = @producto) <> @stock_pre
BEGIN
    ;THROW 51004, N'FALLO PRUEBA T4: el reintegro de Inventario no es exacto (no volvió al stock original).', 1;
END;
IF (SELECT COUNT(*) FROM dbo.CodigoDigital WHERE producto_id = @producto AND estado = N'Disponible') <> @cod_disp_pre
BEGIN
    ;THROW 51004, N'FALLO PRUEBA T4: los códigos Disponible no volvieron al valor original.', 1;
END;
IF NOT EXISTS (SELECT 1 FROM dbo.CodigoDigital WHERE codigo_id = @codigo_id AND estado = N'Disponible' AND detalle_pedido_id IS NULL AND fecha_asignacion IS NULL)
BEGIN
    ;THROW 51004, N'FALLO PRUEBA T4: el código no volvió a Disponible (detalle_pedido_id y fecha_asignacion deben quedar NULL).', 1;
END;
IF NOT EXISTS (SELECT 1
               FROM dbo.MovimientoInventario mi
               WHERE mi.pedido_id = @pedido_id AND mi.producto_id = @producto
                 AND mi.tipo = N'Devolucion' AND mi.signo = 1 AND mi.cantidad = 1)
BEGIN
    ;THROW 51004, N'FALLO PRUEBA T4: no se registró MovimientoInventario Devolucion (signo +1).', 1;
END;
IF NOT EXISTS (SELECT 1 FROM dbo.PagoSimulado WHERE pedido_id = @pedido_id AND estado = N'Reembolsado')
BEGIN
    ;THROW 51004, N'FALLO PRUEBA T4: el PagoSimulado no quedó Reembolsado.', 1;
END;
IF NOT EXISTS (SELECT 1 FROM dbo.Envio WHERE pedido_id = @pedido_id AND estado = N'Cancelado')
BEGIN
    ;THROW 51004, N'FALLO PRUEBA T4: el Envio no quedó Cancelado.', 1;
END;
IF NOT EXISTS (SELECT 1 FROM dbo.HistorialEstadoPedido WHERE pedido_id = @pedido_id AND estado_nuevo = N'Cancelado')
BEGIN
    ;THROW 51004, N'FALLO PRUEBA T4: no hay entrada de HistorialEstadoPedido hacia Cancelado.', 1;
END;

-- IDEMPOTENCIA: intentar cancelar por segunda vez (debe fallar con 50020)
SELECT @devoluciones_antes = COUNT(*)
FROM dbo.MovimientoInventario
WHERE pedido_id = @pedido_id AND tipo = N'Devolucion';
BEGIN TRY
    EXEC dbo.sp_cancelar_pedido @pedido_id = @pedido_id, @usuario_id = 1, @motivo = N'PRUEBA T4: segunda cancelación';
    ;THROW 51004, N'FALLO PRUEBA T4: la segunda cancelación debió fallar con error 50020.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() = 51004
    BEGIN
        ;THROW;
    END;
    IF ERROR_NUMBER() <> 50020
    BEGIN
        PRINT N'T4: error inesperado ' + CAST(ERROR_NUMBER() AS NVARCHAR(20)) + N' — ' + ERROR_MESSAGE();
        ;THROW;
    END;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;

IF (SELECT COUNT(*) FROM dbo.MovimientoInventario WHERE pedido_id = @pedido_id AND tipo = N'Devolucion') <> @devoluciones_antes
BEGIN
    ;THROW 51004, N'FALLO PRUEBA T4: el stock/movimientos se devolvieron DOS veces (no idempotente).', 1;
END;
IF (SELECT existencia FROM dbo.Inventario WHERE producto_id = @producto) <> @stock_pre
BEGIN
    ;THROW 51004, N'FALLO PRUEBA T4: el inventario se reintegró dos veces.', 1;
END;

INSERT INTO #prueba_ctx (clave, valor_int) VALUES (N'pedido_t4', @pedido_id);

PRINT N'T4 APROBADA: cancelación con reintegro exacto y segunda cancelación rechazada con 50020.';
GO

/* ============================================================================
   T5 — TRANSICIONES DE ESTADO INVÁLIDAS (Confirmado->Entregado, Cancelado->Confirmado)
============================================================================ */
PRINT N'--- T5: TRANSICIONES DE ESTADO INVÁLIDAS rechazadas por THROW ---';
GO
SET NOCOUNT ON;
DECLARE @cliente INT = (SELECT valor_int FROM #prueba_ctx WHERE clave = N'cliente_b');
DECLARE @producto INT, @pedido5 INT, @pedido4 INT;
SELECT @pedido4 = valor_int FROM #prueba_ctx WHERE clave = N'pedido_t4';
IF @pedido4 IS NULL
BEGIN
    ;THROW 51005, N'FALLO PRUEBA T5 (setup): no se encontró el pedido cancelado de T4.', 1;
END;

-- Pedido de prueba en Confirmado
SELECT TOP (1) @producto = v.producto_id
FROM dbo.vw_catalogo_disponible v
WHERE v.existencia >= 1
ORDER BY v.producto_id;
DELETE dc FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id WHERE ca.cliente_id = @cliente;
EXEC dbo.sp_carrito_agregar @cliente_id = @cliente, @producto_id = @producto, @cantidad = 1;
EXEC dbo.sp_confirmar_pedido
    @cliente_id = @cliente,
    @zona_envio_id = 1,
    @metodo_pago_id = 1,
    @usuario_id = 1,
    @nuevo_pedido_id = @pedido5 OUTPUT;
IF @pedido5 IS NULL
BEGIN
    ;THROW 51005, N'FALLO PRUEBA T5 (setup): no se pudo crear el pedido en Confirmado.', 1;
END;

-- Caso 1: Confirmado -> Entregado (salta Enviado) DEBE fallar
BEGIN TRY
    EXEC dbo.sp_cambiar_estado_pedido @pedido_id = @pedido5, @estado_nuevo = N'Entregado', @usuario_id = 1, @observacion = N'PRUEBA T5 caso 1';
    ;THROW 51005, N'FALLO PRUEBA T5: Confirmado -> Entregado (saltando Enviado) debió ser rechazado.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() = 51005
    BEGIN
        ;THROW;
    END;
    IF ERROR_NUMBER() NOT BETWEEN 50000 AND 50099
    BEGIN
        PRINT N'T5: error inesperado ' + CAST(ERROR_NUMBER() AS NVARCHAR(20)) + N' — ' + ERROR_MESSAGE();
        ;THROW;
    END;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
IF NOT EXISTS (SELECT 1 FROM dbo.Pedido WHERE pedido_id = @pedido5 AND estado_actual = N'Confirmado')
BEGIN
    ;THROW 51005, N'FALLO PRUEBA T5: el estado del pedido cambió pese a la transición inválida.', 1;
END;

-- Caso 2: Cancelado -> Confirmado DEBE fallar (Cancelado es terminal)
BEGIN TRY
    EXEC dbo.sp_cambiar_estado_pedido @pedido_id = @pedido4, @estado_nuevo = N'Confirmado', @usuario_id = 1, @observacion = N'PRUEBA T5 caso 2';
    ;THROW 51005, N'FALLO PRUEBA T5: Cancelado -> Confirmado debió ser rechazado.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() = 51005
    BEGIN
        ;THROW;
    END;
    IF ERROR_NUMBER() NOT BETWEEN 50000 AND 50099
    BEGIN
        PRINT N'T5: error inesperado ' + CAST(ERROR_NUMBER() AS NVARCHAR(20)) + N' — ' + ERROR_MESSAGE();
        ;THROW;
    END;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
IF NOT EXISTS (SELECT 1 FROM dbo.Pedido WHERE pedido_id = @pedido4 AND estado_actual = N'Cancelado' AND inventario_devuelto = 1)
BEGIN
    ;THROW 51005, N'FALLO PRUEBA T5: el pedido cancelado cambió de estado pese a ser terminal.', 1;
END;

-- Limpieza: cancelar legalmente el pedido de T5 (reintegro de inventario)
EXEC dbo.sp_cancelar_pedido @pedido_id = @pedido5, @usuario_id = 1, @motivo = N'PRUEBA T5: limpieza del pedido de prueba';

PRINT N'T5 APROBADA: Confirmado->Entregado y Cancelado->Confirmado rechazados por THROW.';
GO

/* ============================================================================
   T6 — ACTUALIZACIÓN DE PRECIO SIN ALTERAR EL PRECIO HISTÓRICO + AUDITORÍA
============================================================================ */
PRINT N'--- T6: sp_actualizar_producto cambia precio_actual SIN tocar precios históricos; AuditoriaPrecioProducto registra ---';
GO
SET NOCOUNT ON;
DECLARE @producto INT, @precio_old DECIMAL(12,2);
DECLARE @hist_sum_antes DECIMAL(38,2), @hist_cnt_antes INT;
DECLARE @audit_max INT;

SELECT TOP (1) @producto = dp.producto_id
FROM dbo.DetallePedido dp
GROUP BY dp.producto_id
ORDER BY COUNT(*) DESC, dp.producto_id;
IF @producto IS NULL
BEGIN
    ;THROW 51006, N'FALLO PRUEBA T6 (setup): no hay pedidos con líneas para probar el precio histórico.', 1;
END;

SELECT @precio_old = precio_actual FROM dbo.Producto WHERE producto_id = @producto;
SELECT @hist_sum_antes = ISNULL(SUM(precio_unitario_historico), 0),
       @hist_cnt_antes = COUNT(*)
FROM dbo.DetallePedido
WHERE producto_id = @producto;
SELECT @audit_max = ISNULL(MAX(auditoria_precio_id), 0)
FROM dbo.AuditoriaPrecioProducto
WHERE producto_id = @producto;

DECLARE @precio_new DECIMAL(12,2) = @precio_old + 100.00;
EXEC dbo.sp_actualizar_producto
    @producto_id = @producto,
    @precio_actual = @precio_new,
    @usuario_id = 2;

IF (SELECT precio_actual FROM dbo.Producto WHERE producto_id = @producto) <> @precio_old + 100.00
BEGIN
    ;THROW 51006, N'FALLO PRUEBA T6: precio_actual no fue actualizado (+100).', 1;
END;
IF NOT EXISTS (SELECT 1
               FROM dbo.AuditoriaPrecioProducto
               WHERE auditoria_precio_id > @audit_max
                 AND producto_id = @producto
                 AND precio_anterior = @precio_old
                 AND precio_nuevo = @precio_old + 100.00
                 AND usuario_id = 2)
BEGIN
    ;THROW 51006, N'FALLO PRUEBA T6: AuditoriaPrecioProducto no registró el cambio con usuario_id = 2.', 1;
END;
IF (SELECT ISNULL(SUM(precio_unitario_historico), 0) FROM dbo.DetallePedido WHERE producto_id = @producto) <> @hist_sum_antes
   OR (SELECT COUNT(*) FROM dbo.DetallePedido WHERE producto_id = @producto) <> @hist_cnt_antes
BEGIN
    ;THROW 51006, N'FALLO PRUEBA T6: los precio_unitario_historico de pedidos anteriores cambiaron.', 1;
END;

-- Restaurar el precio original
EXEC dbo.sp_actualizar_producto
    @producto_id = @producto,
    @precio_actual = @precio_old,
    @usuario_id = 2;
IF (SELECT precio_actual FROM dbo.Producto WHERE producto_id = @producto) <> @precio_old
BEGIN
    ;THROW 51006, N'FALLO PRUEBA T6: el precio original no fue restaurado.', 1;
END;
IF (SELECT ISNULL(SUM(precio_unitario_historico), 0) FROM dbo.DetallePedido WHERE producto_id = @producto) <> @hist_sum_antes
   OR (SELECT COUNT(*) FROM dbo.DetallePedido WHERE producto_id = @producto) <> @hist_cnt_antes
BEGIN
    ;THROW 51006, N'FALLO PRUEBA T6: los precios históricos cambiaron durante la restauración.', 1;
END;

PRINT N'T6 APROBADA: precio_actual actualizado y restaurado; históricos intactos; auditoría registrada.';
GO

/* ============================================================================
   T7 — INSERCIONES DUPLICADAS RECHAZADAS POR LA BD (2627/2601 o 50041)
============================================================================ */
PRINT N'--- T7: DUPLICADOS rechazados por la BD (SKU, correo, reseña) ---';
GO
SET NOCOUNT ON;
DECLARE @prod INT, @cli INT, @conteo_antes INT;

-- 7.1 SKU duplicado en dbo.Producto
SELECT @conteo_antes = COUNT(*) FROM dbo.Producto;
BEGIN TRY
    INSERT INTO dbo.Producto (sku, nombre, descripcion, marca_id, categoria_id, tipo_producto_id,
                              juego_id, plataforma_id, region_id, precio_actual, costo_actual)
    SELECT sku, nombre, descripcion, marca_id, categoria_id, tipo_producto_id,
           juego_id, plataforma_id, region_id, precio_actual, costo_actual
    FROM dbo.Producto WHERE producto_id = 1;
    ;THROW 51007, N'FALLO PRUEBA T7: el SKU duplicado fue aceptado por la BD.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() = 51007
    BEGIN
        ;THROW;
    END;
    IF ERROR_NUMBER() NOT IN (2627, 2601)
    BEGIN
        PRINT N'T7 (SKU): error inesperado ' + CAST(ERROR_NUMBER() AS NVARCHAR(20)) + N' — ' + ERROR_MESSAGE();
        ;THROW;
    END;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
IF (SELECT COUNT(*) FROM dbo.Producto) <> @conteo_antes
BEGIN
    ;THROW 51007, N'FALLO PRUEBA T7: se insertó un producto con SKU duplicado.', 1;
END;

-- 7.2 Correo duplicado en dbo.Usuario
SELECT @conteo_antes = COUNT(*) FROM dbo.Usuario;
BEGIN TRY
    INSERT INTO dbo.Usuario (correo, password_hash, rol_id)
    SELECT N'admin@vortex.cr', password_hash, rol_id
    FROM dbo.Usuario WHERE usuario_id = 1;
    ;THROW 51007, N'FALLO PRUEBA T7: el correo duplicado fue aceptado por la BD.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() = 51007
    BEGIN
        ;THROW;
    END;
    IF ERROR_NUMBER() NOT IN (2627, 2601)
    BEGIN
        PRINT N'T7 (correo): error inesperado ' + CAST(ERROR_NUMBER() AS NVARCHAR(20)) + N' — ' + ERROR_MESSAGE();
        ;THROW;
    END;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
IF (SELECT COUNT(*) FROM dbo.Usuario) <> @conteo_antes
BEGIN
    ;THROW 51007, N'FALLO PRUEBA T7: se insertó un Usuario con correo duplicado.', 1;
END;

-- 7.3 Reseña duplicada (UNIQUE producto_id, cliente_id) vía sp_crear_resena -> 50041
SELECT TOP (1) @prod = producto_id, @cli = cliente_id
FROM dbo.Resena
ORDER BY resena_id;
IF @prod IS NULL
BEGIN
    ;THROW 51007, N'FALLO PRUEBA T7 (setup): no hay reseñas semilla para probar el duplicado.', 1;
END;
SELECT @conteo_antes = COUNT(*) FROM dbo.Resena;
BEGIN TRY
    EXEC dbo.sp_crear_resena @producto_id = @prod, @cliente_id = @cli, @calificacion = 5, @comentario = N'PRUEBA T7: intento de reseña duplicada.';
    ;THROW 51007, N'FALLO PRUEBA T7: la reseña duplicada fue aceptada.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() = 51007
    BEGIN
        ;THROW;
    END;
    IF ERROR_NUMBER() NOT IN (50041, 2627, 2601)
    BEGIN
        PRINT N'T7 (reseña): error inesperado ' + CAST(ERROR_NUMBER() AS NVARCHAR(20)) + N' — ' + ERROR_MESSAGE();
        ;THROW;
    END;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;
IF (SELECT COUNT(*) FROM dbo.Resena) <> @conteo_antes
BEGIN
    ;THROW 51007, N'FALLO PRUEBA T7: se insertó una reseña duplicada.', 1;
END;

PRINT N'T7 APROBADA: SKU, correo y reseña duplicados rechazados por la BD (2627/2601/50041).';
GO

/* ============================================================================
   T8 — TRIGGERS DE AUDITORÍA MULTI-FILA (3 precios + 2 estados en 1 statement)
============================================================================ */
PRINT N'--- T8: TRIGGERS MULTI-FILA (UPDATE de 3 precios y UPDATE de 2 pedidos en un solo statement) ---';
GO
SET NOCOUNT ON;
DECLARE @p13 DECIMAL(12,2), @p14 DECIMAL(12,2), @p15 DECIMAL(12,2);
DECLARE @aud_antes INT, @aud_antes_u2 INT, @filas INT;
DECLARE @cliente_a INT, @cliente_b INT, @prod_a INT, @prod_b INT, @ped_a INT, @ped_b INT;
DECLARE @est_antes INT;

SELECT @p13 = precio_actual FROM dbo.Producto WHERE producto_id = 13;
SELECT @p14 = precio_actual FROM dbo.Producto WHERE producto_id = 14;
SELECT @p15 = precio_actual FROM dbo.Producto WHERE producto_id = 15;
IF @p13 IS NULL OR @p14 IS NULL OR @p15 IS NULL
BEGIN
    ;THROW 51008, N'FALLO PRUEBA T8 (setup): los productos semilla 13/14/15 no existen.', 1;
END;

SELECT @aud_antes = COUNT(*) FROM dbo.AuditoriaPrecioProducto;
SELECT @aud_antes_u2 = COUNT(*) FROM dbo.AuditoriaPrecioProducto WHERE usuario_id = 2;

-- 8.1 UPDATE multi-fila de precios (3 filas en UN solo statement)
EXEC sys.sp_set_session_context @key = N'usuario_id', @value = 2;
UPDATE dbo.Producto SET precio_actual = precio_actual + 100.00 WHERE producto_id IN (13, 14, 15);
SET @filas = @@ROWCOUNT;
IF @filas <> 3
BEGIN
    ;THROW 51008, N'FALLO PRUEBA T8: el UPDATE de precios no afectó exactamente 3 filas.', 1;
END;
IF (SELECT COUNT(*) FROM dbo.AuditoriaPrecioProducto) <> @aud_antes + 3
BEGIN
    ;THROW 51008, N'FALLO PRUEBA T8: trg_auditoria_precio_producto no sumó exactamente 3 filas.', 1;
END;
IF (SELECT COUNT(*) FROM dbo.AuditoriaPrecioProducto WHERE usuario_id = 2) <> @aud_antes_u2 + 3
BEGIN
    ;THROW 51008, N'FALLO PRUEBA T8: las 3 filas de auditoría no tienen usuario_id = 2 (SESSION_CONTEXT).', 1;
END;

-- Restaurar precios originales (genera 3 filas de auditoría más; no afecta aserciones previas)
UPDATE dbo.Producto SET precio_actual = @p13 WHERE producto_id = 13;
UPDATE dbo.Producto SET precio_actual = @p14 WHERE producto_id = 14;
UPDATE dbo.Producto SET precio_actual = @p15 WHERE producto_id = 15;
IF (SELECT precio_actual FROM dbo.Producto WHERE producto_id = 13) <> @p13
   OR (SELECT precio_actual FROM dbo.Producto WHERE producto_id = 14) <> @p14
   OR (SELECT precio_actual FROM dbo.Producto WHERE producto_id = 15) <> @p15
BEGIN
    ;THROW 51008, N'FALLO PRUEBA T8: los precios originales de 13/14/15 no fueron restaurados.', 1;
END;

-- 8.2 UPDATE multi-fila de estados de pedido (2 pedidos de prueba en UN statement)
SELECT @cliente_a = valor_int FROM #prueba_ctx WHERE clave = N'cliente_a';
SELECT @cliente_b = valor_int FROM #prueba_ctx WHERE clave = N'cliente_b';

DELETE dc FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id WHERE ca.cliente_id = @cliente_a;
SELECT TOP (1) @prod_a = v.producto_id FROM dbo.vw_catalogo_disponible v WHERE v.existencia >= 1 ORDER BY v.producto_id;
EXEC dbo.sp_carrito_agregar @cliente_id = @cliente_a, @producto_id = @prod_a, @cantidad = 1;
EXEC dbo.sp_confirmar_pedido
    @cliente_id = @cliente_a, @zona_envio_id = 1, @metodo_pago_id = 1, @usuario_id = 1,
    @nuevo_pedido_id = @ped_a OUTPUT;

DELETE dc FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id WHERE ca.cliente_id = @cliente_b;
SELECT TOP (1) @prod_b = v.producto_id FROM dbo.vw_catalogo_disponible v WHERE v.existencia >= 1 ORDER BY v.producto_id;
EXEC dbo.sp_carrito_agregar @cliente_id = @cliente_b, @producto_id = @prod_b, @cantidad = 1;
EXEC dbo.sp_confirmar_pedido
    @cliente_id = @cliente_b, @zona_envio_id = 1, @metodo_pago_id = 1, @usuario_id = 1,
    @nuevo_pedido_id = @ped_b OUTPUT;

IF @ped_a IS NULL OR @ped_b IS NULL
BEGIN
    ;THROW 51008, N'FALLO PRUEBA T8 (setup): no se pudieron crear los 2 pedidos de prueba.', 1;
END;

SELECT @est_antes = COUNT(*) FROM dbo.AuditoriaEstadoPedido;
EXEC sys.sp_set_session_context @key = N'usuario_id', @value = 2;
UPDATE dbo.Pedido SET estado_actual = N'En preparacion' WHERE pedido_id IN (@ped_a, @ped_b);
SET @filas = @@ROWCOUNT;
IF @filas <> 2
BEGIN
    ;THROW 51008, N'FALLO PRUEBA T8: el UPDATE de pedidos no afectó exactamente 2 filas.', 1;
END;
IF (SELECT COUNT(*) FROM dbo.AuditoriaEstadoPedido) <> @est_antes + 2
BEGIN
    ;THROW 51008, N'FALLO PRUEBA T8: trg_auditoria_estado_pedido no sumó exactamente 2 filas.', 1;
END;
IF (SELECT COUNT(*)
    FROM dbo.AuditoriaEstadoPedido
    WHERE pedido_id IN (@ped_a, @ped_b)
      AND estado_anterior = N'Confirmado'
      AND estado_nuevo = N'En preparacion'
      AND usuario_id = 2) <> 2
BEGIN
    ;THROW 51008, N'FALLO PRUEBA T8: las 2 filas de auditoría no corresponden a los 2 pedidos con usuario_id = 2.', 1;
END;

-- Limpieza: cancelar legalmente los 2 pedidos de prueba (reintegro de inventario)
EXEC dbo.sp_cancelar_pedido @pedido_id = @ped_a, @usuario_id = 1, @motivo = N'PRUEBA T8: limpieza pedido A';
EXEC dbo.sp_cancelar_pedido @pedido_id = @ped_b, @usuario_id = 1, @motivo = N'PRUEBA T8: limpieza pedido B';
IF EXISTS (SELECT 1 FROM dbo.Pedido WHERE pedido_id IN (@ped_a, @ped_b) AND (estado_actual <> N'Cancelado' OR inventario_devuelto = 0))
BEGIN
    ;THROW 51008, N'FALLO PRUEBA T8 (limpieza): los pedidos de prueba no quedaron cancelados con reintegro.', 1;
END;

PRINT N'T8 APROBADA: triggers multi-fila registraron exactamente 3 y 2 filas en un solo statement.';
GO

/* ============================================================================
   T9 — VERIFICACIÓN DE REPORTES: SP vs CONSULTA INDEPENDIENTE (al céntimo)
============================================================================ */
PRINT N'--- T9: REPORTES R1/R4/R7 (SP) vs consultas independientes excluyendo cancelados, igualdad exacta ---';
GO
SET NOCOUNT ON;
DECLARE @anio INT = 2026;

-- ===== R1 =====
DECLARE @r1_sp TABLE (ranking INT, cliente_id INT, nombre_completo NVARCHAR(120), monto_comprado DECIMAL(12,2), cantidad_pedidos INT, productos_distintos INT);
DECLARE @r1_sql TABLE (ranking INT, cliente_id INT, nombre_completo NVARCHAR(120), monto_comprado DECIMAL(12,2), cantidad_pedidos INT, productos_distintos INT);
INSERT INTO @r1_sp (ranking, cliente_id, nombre_completo, monto_comprado, cantidad_pedidos, productos_distintos)
EXEC dbo.sp_reporte_r1 @anio = @anio, @top = 5, @pedidos_minimos = 1;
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
       AND YEAR(p.fecha_pedido) = @anio
    JOIN dbo.DetallePedido dp ON dp.pedido_id = p.pedido_id
    GROUP BY cl.cliente_id, cl.nombre_completo
    HAVING COUNT(DISTINCT p.pedido_id) >= 1
)
INSERT INTO @r1_sql (ranking, cliente_id, nombre_completo, monto_comprado, cantidad_pedidos, productos_distintos)
SELECT TOP (5)
    ranking = DENSE_RANK() OVER (ORDER BY monto_comprado DESC, cliente_id),
    cliente_id, nombre_completo, monto_comprado, cantidad_pedidos, productos_distintos
FROM Compras;
IF EXISTS (SELECT ranking, cliente_id, nombre_completo, monto_comprado, cantidad_pedidos, productos_distintos FROM @r1_sp
           EXCEPT
           SELECT ranking, cliente_id, nombre_completo, monto_comprado, cantidad_pedidos, productos_distintos FROM @r1_sql)
   OR EXISTS (SELECT ranking, cliente_id, nombre_completo, monto_comprado, cantidad_pedidos, productos_distintos FROM @r1_sql
           EXCEPT
           SELECT ranking, cliente_id, nombre_completo, monto_comprado, cantidad_pedidos, productos_distintos FROM @r1_sp)
BEGIN
    ;THROW 51009, N'FALLO PRUEBA T9: sp_reporte_r1 NO coincide con la consulta independiente (al céntimo).', 1;
END;
IF (SELECT COUNT(*) FROM @r1_sp) = 0
BEGIN
    ;THROW 51009, N'FALLO PRUEBA T9: sp_reporte_r1 no devolvió filas para 2026.', 1;
END;

-- ===== R4 =====
DECLARE @r4_sp TABLE (mes INT, nombre_mes NVARCHAR(20), ventas DECIMAL(12,2), cantidad_pedidos INT, ticket_promedio DECIMAL(19,4));
DECLARE @r4_sql TABLE (mes INT, nombre_mes NVARCHAR(20), ventas DECIMAL(12,2), cantidad_pedidos INT, ticket_promedio DECIMAL(19,4));
INSERT INTO @r4_sp (mes, nombre_mes, ventas, cantidad_pedidos, ticket_promedio)
EXEC dbo.sp_reporte_r4 @anio = @anio;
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
      AND YEAR(p.fecha_pedido) = @anio
    GROUP BY MONTH(p.fecha_pedido)
)
INSERT INTO @r4_sql (mes, nombre_mes, ventas, cantidad_pedidos, ticket_promedio)
SELECT
    mes = mm.mes,
    nombre_mes = CHOOSE(mm.mes, N'Enero', N'Febrero', N'Marzo', N'Abril', N'Mayo', N'Junio', N'Julio', N'Agosto', N'Septiembre', N'Octubre', N'Noviembre', N'Diciembre'),
    ventas = CAST(COALESCE(v.ventas, 0) AS DECIMAL(12,2)),
    cantidad_pedidos = COALESCE(v.pedidos, 0),
    ticket_promedio = CAST(CAST(COALESCE(v.ventas, 0) AS DECIMAL(19,4)) / NULLIF(COALESCE(v.pedidos, 0), 0) AS DECIMAL(19,4))
FROM Meses mm
LEFT JOIN VentasMes v ON v.mes = mm.mes;
IF (SELECT COUNT(*) FROM @r4_sp) <> 12
BEGIN
    ;THROW 51009, N'FALLO PRUEBA T9: sp_reporte_r4 no devolvió los 12 meses.', 1;
END;
IF EXISTS (SELECT mes, nombre_mes, ventas, cantidad_pedidos, ticket_promedio FROM @r4_sp
           EXCEPT
           SELECT mes, nombre_mes, ventas, cantidad_pedidos, ticket_promedio FROM @r4_sql)
   OR EXISTS (SELECT mes, nombre_mes, ventas, cantidad_pedidos, ticket_promedio FROM @r4_sql
           EXCEPT
           SELECT mes, nombre_mes, ventas, cantidad_pedidos, ticket_promedio FROM @r4_sp)
BEGIN
    ;THROW 51009, N'FALLO PRUEBA T9: sp_reporte_r4 NO coincide con la consulta independiente (al céntimo).', 1;
END;

-- ===== R7 (por producto) =====
DECLARE @r7_sp TABLE (producto_id INT, sku NVARCHAR(40), producto NVARCHAR(160), marca NVARCHAR(80), categoria NVARCHAR(80), ingresos DECIMAL(12,2), costo_historico DECIMAL(12,2), utilidad_bruta DECIMAL(12,2), margen_pct DECIMAL(14,4));
DECLARE @r7_sql TABLE (producto_id INT, sku NVARCHAR(40), producto NVARCHAR(160), marca NVARCHAR(80), categoria NVARCHAR(80), ingresos DECIMAL(12,2), costo_historico DECIMAL(12,2), utilidad_bruta DECIMAL(12,2), margen_pct DECIMAL(14,4));
INSERT INTO @r7_sp (producto_id, sku, producto, marca, categoria, ingresos, costo_historico, utilidad_bruta, margen_pct)
EXEC dbo.sp_reporte_r7 @agrupar_por = N'producto', @anio = @anio;
INSERT INTO @r7_sql (producto_id, sku, producto, marca, categoria, ingresos, costo_historico, utilidad_bruta, margen_pct)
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
   AND YEAR(p.fecha_pedido) = @anio
JOIN dbo.Producto pr ON pr.producto_id = dp.producto_id
JOIN dbo.Marca m ON m.marca_id = pr.marca_id
JOIN dbo.Categoria cat ON cat.categoria_id = pr.categoria_id
GROUP BY pr.producto_id, pr.sku, pr.nombre, m.nombre, cat.nombre;
IF EXISTS (SELECT producto_id, sku, producto, marca, categoria, ingresos, costo_historico, utilidad_bruta, margen_pct FROM @r7_sp
           EXCEPT
           SELECT producto_id, sku, producto, marca, categoria, ingresos, costo_historico, utilidad_bruta, margen_pct FROM @r7_sql)
   OR EXISTS (SELECT producto_id, sku, producto, marca, categoria, ingresos, costo_historico, utilidad_bruta, margen_pct FROM @r7_sql
           EXCEPT
           SELECT producto_id, sku, producto, marca, categoria, ingresos, costo_historico, utilidad_bruta, margen_pct FROM @r7_sp)
BEGIN
    ;THROW 51009, N'FALLO PRUEBA T9: sp_reporte_r7 NO coincide con la consulta independiente (al céntimo).', 1;
END;

PRINT N'T9 APROBADA: R1, R4 y R7 coinciden exactamente (al céntimo) con las consultas independientes.';
GO

/* ============================================================================
   T10 — CONCURRENCIA: cero sobreventa comprando 2 veces la última unidad
============================================================================ */
PRINT N'--- T10: CONCURRENCIA secuencial: 2 compras de la última unidad -> solo 1 exitosa, cero sobreventa ---';
PRINT N'    (la versión con 2 SESIONES SIMULTÁNEAS está en sql/07_prueba_concurrencia_sesiones.sql)';
GO
SET NOCOUNT ON;
DECLARE @cliente_a INT, @cliente_b INT, @prod INT, @ped INT, @pedidos_con_prod_antes INT, @salidas_antes INT;
DECLARE @ped_dummy INT;

SELECT @cliente_a = valor_int FROM #prueba_ctx WHERE clave = N'cliente_a';
SELECT @cliente_b = valor_int FROM #prueba_ctx WHERE clave = N'cliente_b';

-- Producto dedicado de prueba con EXACTAMENTE 1 unidad (tipo Monedas: no requiere código)
IF NOT EXISTS (SELECT 1 FROM dbo.Producto WHERE sku = N'VX-TEST-CONC-01')
BEGIN
    EXEC dbo.sp_crear_producto
        @sku = N'VX-TEST-CONC-01',
        @nombre = N'PRODUCTO PRUEBA CONCURRENCIA T10',
        @descripcion = N'Producto creado por 07_pruebas.sql para demostrar cero sobreventa (stock = 1).',
        @marca_id = 4,
        @categoria_id = 8,
        @tipo_producto_id = 6,
        @plataforma_id = 6,
        @region_id = 1,
        @precio_actual = 5000.00,
        @costo_actual = 2500.00,
        @existencia_inicial = 1,
        @stock_minimo = 0,
        @usuario_id = 1;
END;
SELECT @prod = producto_id FROM dbo.Producto WHERE sku = N'VX-TEST-CONC-01';
IF @prod IS NULL
BEGIN
    ;THROW 51010, N'FALLO PRUEBA T10 (setup): no se pudo crear/ubicar el producto VX-TEST-CONC-01.', 1;
END;
-- Normalizar la existencia a exactamente 1 con movimientos auditados
DECLARE @exist INT = (SELECT existencia FROM dbo.Inventario WHERE producto_id = @prod);
IF @exist IS NULL
BEGIN
    ;THROW 51010, N'FALLO PRUEBA T10 (setup): el producto de prueba no tiene fila de Inventario.', 1;
END;
IF @exist > 1
BEGIN
    DECLARE @delta INT = @exist - 1;
    EXEC dbo.sp_registrar_movimiento_inventario @producto_id = @prod, @tipo = N'Salida', @cantidad = @delta, @usuario_id = 1, @motivo = N'PRUEBA T10: normalización de stock a 1';
END;
IF @exist < 1
BEGIN
    DECLARE @delta2 INT = 1 - @exist;
    EXEC dbo.sp_registrar_movimiento_inventario @producto_id = @prod, @tipo = N'Entrada', @cantidad = @delta2, @usuario_id = 1, @motivo = N'PRUEBA T10: normalización de stock a 1';
END;
IF (SELECT existencia FROM dbo.Inventario WHERE producto_id = @prod) <> 1
BEGIN
    ;THROW 51010, N'FALLO PRUEBA T10 (setup): el producto de prueba no quedó con existencia = 1.', 1;
END;

SELECT @pedidos_con_prod_antes = COUNT(DISTINCT dp.pedido_id)
FROM dbo.DetallePedido dp
JOIN dbo.Pedido p ON p.pedido_id = dp.pedido_id
WHERE dp.producto_id = @prod AND p.estado_actual <> N'Cancelado';

-- Cliente A compra la última unidad -> éxito
DELETE dc FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id WHERE ca.cliente_id = @cliente_a;
EXEC dbo.sp_carrito_agregar @cliente_id = @cliente_a, @producto_id = @prod, @cantidad = 1;
EXEC dbo.sp_confirmar_pedido
    @cliente_id = @cliente_a, @zona_envio_id = 1, @metodo_pago_id = 1, @usuario_id = 1,
    @nuevo_pedido_id = @ped OUTPUT;
IF @ped IS NULL OR (SELECT existencia FROM dbo.Inventario WHERE producto_id = @prod) <> 0
BEGIN
    ;THROW 51010, N'FALLO PRUEBA T10: la primera compra de la última unidad debió prosperar y dejar stock en 0.', 1;
END;

-- Cliente B intenta comprar la misma unidad -> 50001
DELETE dc FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id WHERE ca.cliente_id = @cliente_b;
BEGIN TRY
    EXEC dbo.sp_carrito_agregar @cliente_id = @cliente_b, @producto_id = @prod, @cantidad = 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() NOT BETWEEN 50000 AND 50099 AND ERROR_NUMBER() NOT IN (2627, 2601)
    BEGIN
        ;THROW;
    END;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF NOT EXISTS (SELECT 1 FROM dbo.Carrito WHERE cliente_id = @cliente_b)
        INSERT INTO dbo.Carrito (cliente_id, zona_envio_id) VALUES (@cliente_b, 1);
    IF NOT EXISTS (SELECT 1
                   FROM dbo.DetalleCarrito dc
                   JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id
                   WHERE ca.cliente_id = @cliente_b AND dc.producto_id = @prod)
        INSERT INTO dbo.DetalleCarrito (carrito_id, producto_id, cantidad)
        SELECT carrito_id, @prod, 1 FROM dbo.Carrito WHERE cliente_id = @cliente_b;
END CATCH;

BEGIN TRY
    EXEC dbo.sp_confirmar_pedido
        @cliente_id = @cliente_b, @zona_envio_id = 1, @metodo_pago_id = 1, @usuario_id = 1,
        @nuevo_pedido_id = @ped_dummy OUTPUT;
    ;THROW 51010, N'FALLO PRUEBA T10: la segunda compra de la última unidad debió fallar (50001).', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() = 51010
    BEGIN
        ;THROW;
    END;
    IF ERROR_NUMBER() <> 50001
    BEGIN
        PRINT N'T10: error inesperado ' + CAST(ERROR_NUMBER() AS NVARCHAR(20)) + N' — ' + ERROR_MESSAGE();
        ;THROW;
    END;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
END CATCH;

-- Verificación de cero sobreventa
IF (SELECT existencia FROM dbo.Inventario WHERE producto_id = @prod) <> 0
BEGIN
    ;THROW 51010, N'FALLO PRUEBA T10: la existencia no quedó en 0 (hubo sobreventa o reintegro indebido).', 1;
END;
IF (SELECT existencia FROM dbo.Inventario WHERE producto_id = @prod) < 0
BEGIN
    ;THROW 51010, N'FALLO PRUEBA T10: existencia negativa (sobreventa).', 1;
END;
IF (SELECT COUNT(DISTINCT dp.pedido_id)
    FROM dbo.DetallePedido dp
    JOIN dbo.Pedido p ON p.pedido_id = dp.pedido_id
    WHERE dp.producto_id = @prod AND p.estado_actual <> N'Cancelado') <> @pedidos_con_prod_antes + 1
BEGIN
    ;THROW 51010, N'FALLO PRUEBA T10: se creó más de un pedido válido para la última unidad.', 1;
END;

-- Limpieza: vaciar carritos y desactivar el producto de prueba
DELETE dc FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id
WHERE ca.cliente_id IN (@cliente_a, @cliente_b);
EXEC dbo.sp_desactivar_producto @producto_id = @prod, @usuario_id = 1;

PRINT N'T10 APROBADA: solo 1 compra exitosa; la segunda falló con 50001; existencia = 0, cero sobreventa.';
GO

/* ============================================================================
   T11 — SEGURIDAD: EXECUTE AS USER = 'vortex_app_user'
============================================================================ */
PRINT N'--- T11: SEGURIDAD (vortex_app_user puede vistas/SPs, NO tablas base) ---';
GO
SET NOCOUNT ON;
BEGIN TRY
    EXECUTE AS USER = N'vortex_app_user';

    -- 11.1 SÍ puede SELECT de la vista de catálogo
    IF HAS_PERMS_BY_NAME(N'dbo.vw_catalogo_disponible', N'OBJECT', N'SELECT') <> 1
    BEGIN
        ;THROW 51011, N'FALLO PRUEBA T11: vortex_app_user NO tiene SELECT sobre dbo.vw_catalogo_disponible.', 1;
    END;
    DECLARE @prod INT;
    SELECT TOP (1) @prod = producto_id FROM dbo.vw_catalogo_disponible;
    IF @prod IS NULL
    BEGIN
        ;THROW 51011, N'FALLO PRUEBA T11: la vista de catálogo no devolvió filas para vortex_app_user.', 1;
    END;

    -- 11.2 SÍ puede EXEC sp_listar_zonas_envio
    IF HAS_PERMS_BY_NAME(N'dbo.sp_listar_zonas_envio', N'OBJECT', N'EXECUTE') <> 1
    BEGIN
        ;THROW 51011, N'FALLO PRUEBA T11: vortex_app_user NO tiene EXECUTE sobre dbo.sp_listar_zonas_envio.', 1;
    END;
    EXEC dbo.sp_listar_zonas_envio;

    -- 11.3 NO puede SELECT directo sobre dbo.Usuario (debe ser rechazado: 229/230)
    BEGIN TRY
        DECLARE @x INT;
        SELECT TOP (1) @x = usuario_id FROM dbo.Usuario;
        ;THROW 51011, N'FALLO PRUEBA T11: un SELECT directo sobre dbo.Usuario fue permitido a vortex_app_user.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() = 51011
        BEGIN
            ;THROW;
        END;
        IF ERROR_NUMBER() NOT IN (229, 230)
        BEGIN
            PRINT N'T11: error inesperado ' + CAST(ERROR_NUMBER() AS NVARCHAR(20)) + N' — ' + ERROR_MESSAGE();
            ;THROW;
        END;
    END CATCH;

    REVERT;
END TRY
BEGIN CATCH
    -- Revertir SIEMPRE el contexto de suplantación antes de propagar el error
    IF USER_NAME() = N'vortex_app_user' REVERT;
    ;THROW;
END CATCH;

PRINT N'T11 APROBADA: vortex_app_user lee la vista y ejecuta el SP; el SELECT directo a dbo.Usuario es rechazado.';
GO

/* ============================================================================
   T12 — ÍNDICES: SET STATISTICS IO ON ejercitando los 6 índices no agrupados
============================================================================ */
PRINT N'--- T12: ÍNDICES (SET STATISTICS IO ON sobre los 6 índices no agrupados) ---';
GO
SET NOCOUNT ON;

-- Aserción: los 6 índices no agrupados del contrato §1.4 deben existir
DECLARE @idx_ok INT = (SELECT COUNT(DISTINCT si.name)
                       FROM sys.indexes si
                       WHERE si.name IN (
                           N'IX_Producto_Filtros',
                           N'IX_Pedido_Fecha_Estado',
                           N'IX_DetallePedido_Producto',
                           N'IX_CodigoDigital_Disponible',
                           N'IX_MovimientoInventario_Producto_Fecha',
                           N'IX_Resena_Producto'));
IF @idx_ok <> 6
BEGIN
    ;THROW 51012, N'FALLO PRUEBA T12: no están presentes los 6 índices no agrupados del contrato §1.4.', 1;
END;

SET STATISTICS IO ON;

-- (1) IX_Producto_Filtros: activo + categoría + marca + rango de precio
SELECT producto_id, sku, nombre, precio_actual
FROM dbo.Producto
WHERE activo = 1 AND categoria_id = 1 AND marca_id = 1
  AND precio_actual BETWEEN 1000 AND 50000;

-- (2) IX_Pedido_Fecha_Estado: estado + rango de fecha
SELECT pedido_id, cliente_id, fecha_pedido, total
FROM dbo.Pedido
WHERE estado_actual = N'Entregado'
  AND fecha_pedido >= '20260101';

-- (3) IX_DetallePedido_Producto: líneas por producto
SELECT pedido_id, cantidad, precio_unitario_historico, costo_unitario_historico, subtotal_linea
FROM dbo.DetallePedido
WHERE producto_id = 1;

-- (4) IX_CodigoDigital_Disponible (índice FILTRADO): códigos disponibles por producto
SELECT codigo_id, codigo_protegido, producto_id
FROM dbo.CodigoDigital
WHERE producto_id = 1 AND estado = N'Disponible';

-- (5) IX_MovimientoInventario_Producto_Fecha: kardex por producto
SELECT movimiento_id, tipo, signo, cantidad, fecha, motivo
FROM dbo.MovimientoInventario
WHERE producto_id = 1 AND fecha >= '20260101'
ORDER BY fecha DESC;

-- (6) IX_Resena_Producto: reseñas por producto
SELECT resena_id, cliente_id, calificacion, comentario
FROM dbo.Resena
WHERE producto_id = 1;

SET STATISTICS IO OFF;

PRINT N'T12 APROBADA: las 6 consultas representativas se ejecutaron con STATISTICS IO (revisar lecturas en Mensajes).';
GO

/* ============================================================================
   CIERRE: limpieza final y mensaje global
============================================================================ */
SET NOCOUNT ON;

DELETE dc
FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id
WHERE ca.cliente_id IN (SELECT valor_int FROM #prueba_ctx WHERE clave IN (N'cliente_a', N'cliente_b'));

DROP TABLE #prueba_ctx;

PRINT N'=== TODAS LAS PRUEBAS (T1–T12) APROBADAS ===';
GO
