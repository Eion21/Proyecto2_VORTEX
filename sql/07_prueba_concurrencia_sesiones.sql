/* ============================================================================
   VÓRTEX — sql/07_prueba_concurrencia_sesiones.sql (Worker S4 · Reportes & Pruebas)
   ----------------------------------------------------------------------------
   GUÍA EJECUTABLE de concurrencia controlada: DOS SESIONES compiten por la
   ÚLTIMA UNIDAD de un producto. Demuestra CERO SOBREVENTA gracias a los
   UPDLOCK, ROWLOCK que dbo.sp_confirmar_pedido toma sobre dbo.Inventario.

   Contrato: docs/SQL_CONTRACT.md §6 (ES LEY). No modificar.

   CÓMO EJECUTARLA (SSMS, 2 ventanas conectadas a VortexDB):
     Ventana A (sesión A) y Ventana B (sesión B).
     1) En la VENTANA A: ejecute el bloque "PASO 0 (PREPARACIÓN)".
     2) En la VENTANA A: ejecute el bloque "SESIÓN A" (retiene UPDLOCK, ROWLOCK
        durante 8 segundos con @delay_segundos = 8).
     3) 2 segundos después (mientras la Sesión A sigue corriendo), en la
        VENTANA B: ejecute el bloque "SESIÓN B". Verá que queda ESPERANDO el
        bloqueo de fila y, al confirmarse la Sesión A, recibe el error 50001
        de stock insuficiente (la capturamos e imprimimos el resultado).
     4) En cualquier ventana: ejecute el bloque "PASO FINAL (VERIFICACIÓN)".

   Notas:
     - El producto de prueba es el SKU VX-TEST-CONC-01 (tipo Monedas: no
       requiere CodigoDigital; la contienda es puramente de Inventario).
       Se crea en el PASO 0 y se comparte con sql/07_pruebas.sql (T10).
     - Si la Sesión A falla antes del paso 3, la Sesión B puede completar su
       compra (no hay bloqueo que atravesar). Ejecute el PASO 0 de nuevo y
       repita; el PASO 0 re-normaliza la existencia a 1.
     - Codificación: UTF-8 (SSMS o sqlcmd -f 65001).
============================================================================ */

IF DB_ID(N'VortexDB') IS NULL
BEGIN
    ;THROW 52000, N'La base de datos VortexDB no existe. Ejecute primero 01_esquema.sql .. 06_reportes.sql.', 1;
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
   PASO 0 (PREPARACIÓN): producto con stock = 1 y 2 clientes con ese producto
   en su carrito. Ejecutar UNA vez (recomendado: VENTANA A).
============================================================================ */
PRINT N'=== PASO 0: PREPARACIÓN (producto con existencia = 1 + 2 carritos) ===';
GO
SET NOCOUNT ON;

-- 0.1 Producto de prueba con 1 sola unidad (idempotente: si ya existe se reutiliza)
IF NOT EXISTS (SELECT 1 FROM dbo.Producto WHERE sku = N'VX-TEST-CONC-01')
BEGIN
    EXEC dbo.sp_crear_producto
        @sku = N'VX-TEST-CONC-01',
        @nombre = N'PRODUCTO PRUEBA CONCURRENCIA (2 SESIONES)',
        @descripcion = N'Producto creado por 07_prueba_concurrencia_sesiones.sql: existe UNA sola unidad para la demostración de cero sobreventa.',
        @marca_id = 4,           -- VÓRTEX
        @categoria_id = 8,       -- Moneda Virtual
        @tipo_producto_id = 6,   -- Monedas (no requiere código digital)
        @plataforma_id = 6,      -- PC
        @region_id = 1,          -- GLOBAL
        @precio_actual = 5000.00,
        @costo_actual = 2500.00,
        @existencia_inicial = 1,
        @stock_minimo = 0,
        @usuario_id = 1;
END;

DECLARE @prod INT = (SELECT producto_id FROM dbo.Producto WHERE sku = N'VX-TEST-CONC-01');
IF @prod IS NULL
BEGIN
    ;THROW 52001, N'FALLO PASO 0: no se pudo crear/ubicar el producto VX-TEST-CONC-01.', 1;
END;

-- 0.2 Reactivar el producto si una ejecución previa de pruebas lo desactivó
UPDATE dbo.Producto SET activo = 1 WHERE sku = N'VX-TEST-CONC-01';

-- 0.3 Normalizar la existencia a EXACTAMENTE 1 con movimientos auditados
DECLARE @exist INT = (SELECT existencia FROM dbo.Inventario WHERE producto_id = @prod);
IF @exist IS NULL
BEGIN
    ;THROW 52001, N'FALLO PASO 0: el producto de prueba no tiene fila de Inventario.', 1;
END;
IF @exist > 1
BEGIN
    DECLARE @delta INT = @exist - 1;
    EXEC dbo.sp_registrar_movimiento_inventario @producto_id = @prod, @tipo = N'Salida', @cantidad = @delta, @usuario_id = 1, @motivo = N'PASO 0 concurrencia: normalización de stock a 1';
END;
IF @exist < 1
BEGIN
    DECLARE @delta2 INT = 1 - @exist;
    EXEC dbo.sp_registrar_movimiento_inventario @producto_id = @prod, @tipo = N'Entrada', @cantidad = @delta2, @usuario_id = 1, @motivo = N'PASO 0 concurrencia: normalización de stock a 1';
END;

IF (SELECT existencia FROM dbo.Inventario WHERE producto_id = @prod) <> 1
BEGIN
    ;THROW 52001, N'FALLO PASO 0: la existencia del producto de prueba no quedó en 1.', 1;
END;

-- 0.4 Asegurar los DOS clientes de prueba
DECLARE @cli INT = NULL, @usr INT = NULL;

IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE correo = N'prueba.a@vortex.test')
BEGIN
    EXEC dbo.sp_registrar_cliente
        @correo = N'prueba.a@vortex.test',
        @password_hash = N'$argon2id$v=19$m=65536,t=3,p=1$cHJ1ZWJhYQ$0123456789abcdef0123456789abcdef0123456789',
        @nombre_completo = N'CLIENTE PRUEBA A (concurrencia)',
        @telefono = N'0000-0000',
        @nuevo_cliente_id = @cli OUTPUT,
        @nuevo_usuario_id = @usr OUTPUT;
END;
SELECT @cli = cl.cliente_id FROM dbo.Cliente cl JOIN dbo.Usuario u ON u.usuario_id = cl.usuario_id WHERE u.correo = N'prueba.a@vortex.test';
IF @cli IS NULL
BEGIN
    ;THROW 52001, N'FALLO PASO 0: no se pudo crear/ubicar el CLIENTE PRUEBA A.', 1;
END;

SET @cli = NULL;
SET @usr = NULL;
IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE correo = N'prueba.b@vortex.test')
BEGIN
    EXEC dbo.sp_registrar_cliente
        @correo = N'prueba.b@vortex.test',
        @password_hash = N'$argon2id$v=19$m=65536,t=3,p=1$cHJ1ZWJhYg$9876543210fedcba9876543210fedcba9876543210',
        @nombre_completo = N'CLIENTE PRUEBA B (concurrencia)',
        @telefono = N'0000-0001',
        @nuevo_cliente_id = @cli OUTPUT,
        @nuevo_usuario_id = @usr OUTPUT;
END;

-- 0.5 Carrito de cada cliente con EXACTAMENTE 1 unidad del producto
DECLARE @cliente_a INT = (SELECT cl.cliente_id FROM dbo.Cliente cl JOIN dbo.Usuario u ON u.usuario_id = cl.usuario_id WHERE u.correo = N'prueba.a@vortex.test');
DECLARE @cliente_b INT = (SELECT cl.cliente_id FROM dbo.Cliente cl JOIN dbo.Usuario u ON u.usuario_id = cl.usuario_id WHERE u.correo = N'prueba.b@vortex.test');
IF @cliente_a IS NULL OR @cliente_b IS NULL
BEGIN
    ;THROW 52001, N'FALLO PASO 0: los dos clientes de prueba no están disponibles.', 1;
END;

DELETE dc
FROM dbo.DetalleCarrito dc
JOIN dbo.Carrito ca ON ca.carrito_id = dc.carrito_id
WHERE ca.cliente_id IN (@cliente_a, @cliente_b);

UPDATE ca SET promocion_id = NULL
FROM dbo.Carrito ca
WHERE ca.cliente_id IN (@cliente_a, @cliente_b);

EXEC dbo.sp_carrito_agregar @cliente_id = @cliente_a, @producto_id = @prod, @cantidad = 1;
EXEC dbo.sp_carrito_agregar @cliente_id = @cliente_b, @producto_id = @prod, @cantidad = 1;

PRINT N'PASO 0 COMPLETADO:';
PRINT N'  producto_id = ' + CAST(@prod AS NVARCHAR(20)) + N' (SKU VX-TEST-CONC-01) con existencia = 1';
PRINT N'  cliente A (prueba.a@vortex.test) con 1 unidad en el carrito';
PRINT N'  cliente B (prueba.b@vortex.test) con 1 unidad en el carrito';
PRINT N'  -> Continúe YA con el bloque SESIÓN A en esta misma ventana.';
GO

/* ============================================================================
   SESIÓN A (VENTANA A): confirma el pedido reteniendo UPDLOCK, ROWLOCK
   durante 8 segundos (@delay_segundos = 8).
============================================================================ */
PRINT N'=== SESIÓN A: confirmando pedido (retiene UPDLOCK, ROWLOCK por 8 s) ===';
GO
SET NOCOUNT ON;
DECLARE @cliente_a INT = (SELECT cl.cliente_id FROM dbo.Cliente cl JOIN dbo.Usuario u ON u.usuario_id = cl.usuario_id WHERE u.correo = N'prueba.a@vortex.test');
DECLARE @pedido_a INT;

EXEC dbo.sp_confirmar_pedido
    @cliente_id = @cliente_a,
    @zona_envio_id = 1,          -- DIGITAL (₡0)
    @metodo_pago_id = 1,         -- Tarjeta Simulada
    @usuario_id = 1,
    @delay_segundos = 8,         -- ventanita para que la SESIÓN B compita
    @nuevo_pedido_id = @pedido_a OUTPUT;

PRINT N'SESIÓN A: pedido confirmado con la última unidad, pedido_id = ' + CAST(@pedido_a AS NVARCHAR(20));
PRINT N'SESIÓN A: finalizó. Ejecute ahora el PASO FINAL (VERIFICACIÓN).';
GO

/* ============================================================================
   SESIÓN B (VENTANA B): ejecutar ~2 segundos después de iniciar la SESIÓN A.
   Intenta comprar la MISMA última unidad. Quedará esperando el bloqueo de fila
   (UPDLOCK, ROWLOCK de la Sesión A) y al confirmarse A recibirá el error
   50001 (stock insuficiente). El error se captura: la demostración imprime
   el veredicto y el script NO se detiene.
============================================================================ */
PRINT N'=== SESIÓN B: intentando comprar la MISMA última unidad (debe esperar y fallar con 50001) ===';
GO
SET NOCOUNT ON;
DECLARE @cliente_b INT = (SELECT cl.cliente_id FROM dbo.Cliente cl JOIN dbo.Usuario u ON u.usuario_id = cl.usuario_id WHERE u.correo = N'prueba.b@vortex.test');
DECLARE @pedido_b INT;

BEGIN TRY
    EXEC dbo.sp_confirmar_pedido
        @cliente_id = @cliente_b,
        @zona_envio_id = 1,
        @metodo_pago_id = 1,
        @usuario_id = 1,
        @delay_segundos = 0,
        @nuevo_pedido_id = @pedido_b OUTPUT;

    -- Si llegamos aquí, la segunda compra PROSPERÓ: eso sería sobreventa.
    ;THROW 52002, N'FALLO SESIÓN B: la segunda compra PROSPERÓ y habría sobreventa.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() = 52002
    BEGIN
        ;THROW;
    END;
    IF ERROR_NUMBER() <> 50001
    BEGIN
        PRINT N'SESIÓN B: error inesperado ' + CAST(ERROR_NUMBER() AS NVARCHAR(20)) + N' — ' + ERROR_MESSAGE();
        ;THROW;
    END;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    PRINT N'SESIÓN B: BLOQUEADA correctamente por stock insuficiente (error 50001) tras esperar el UPDLOCK de la Sesión A.';
END CATCH;
GO

/* ============================================================================
   PASO FINAL (VERIFICACIÓN): ejecutar en CUALQUIER ventana tras terminar A y B.
   Aserciones: solo 1 pedido creado, existencia = 0 (nunca -1), cero sobreventa.
============================================================================ */
PRINT N'=== PASO FINAL: VERIFICACIÓN DE CERO SOBREVENTA ===';
GO
SET NOCOUNT ON;
DECLARE @prod INT = (SELECT producto_id FROM dbo.Producto WHERE sku = N'VX-TEST-CONC-01');
IF @prod IS NULL
BEGIN
    ;THROW 52003, N'FALLO PASO FINAL: no existe el producto de prueba VX-TEST-CONC-01.', 1;
END;

DECLARE @existencia INT = (SELECT existencia FROM dbo.Inventario WHERE producto_id = @prod);
DECLARE @pedidos_ganadores INT =
    (SELECT COUNT(DISTINCT dp.pedido_id)
     FROM dbo.DetallePedido dp
     JOIN dbo.Pedido p ON p.pedido_id = dp.pedido_id
     WHERE dp.producto_id = @prod AND p.estado_actual <> N'Cancelado' AND p.fecha_pedido >= DATEADD(SECOND, -60, SYSUTCDATETIME()));
DECLARE @salidas_totales INT =
    (SELECT ISNULL(SUM(mi.cantidad * mi.signo * -1), 0)
     FROM dbo.MovimientoInventario mi
     WHERE mi.producto_id = @prod AND mi.tipo = N'Salida' AND mi.fecha >= DATEADD(SECOND, -60, SYSUTCDATETIME()));

IF @existencia < 0
BEGIN
    ;THROW 52003, N'FALLO PASO FINAL: existencia NEGATIVA (hubo sobreventa).', 1;
END;
IF @existencia <> 0
BEGIN
    ;THROW 52003, N'FALLO PASO FINAL: la existencia no quedó en 0 (debe ser 0 tras vender la única unidad).', 1;
END;
IF @pedidos_ganadores <> 1
BEGIN
    ;THROW 52003, N'FALLO PASO FINAL: se crearon pedidos válidos distintos de 1 para la única unidad.', 1;
END;
IF @salidas_totales <> 1
BEGIN
    ;THROW 52003, N'FALLO PASO FINAL: la cantidad total en movimientos de Salida no es exactamente 1.', 1;
END;

PRINT N'PASO FINAL VERIFICADO:';
PRINT N'  existencia = ' + CAST(@existencia AS NVARCHAR(10)) + N' (0 = vendida la única unidad, NUNCA -1)';
PRINT N'  pedidos válidos con el producto = ' + CAST(@pedidos_ganadores AS NVARCHAR(10));
PRINT N'  unidades en movimientos de Salida = ' + CAST(@salidas_totales AS NVARCHAR(10));
PRINT N'=== CONCURRENCIA OK: SOLO 1 PEDIDO, EXISTENCIA = 0, CERO SOBREVENTA (UPDLOCK, ROWLOCK) ===';
GO
