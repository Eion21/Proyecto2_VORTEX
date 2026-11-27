/* ============================================================================
   VÓRTEX — sql/03_procedimientos.sql  (Worker S3: Procs & Triggers)
   Motor destino : Microsoft SQL Server 2022 · Base de datos: VortexDB
   Contrato      : docs/SQL_CONTRACT.md §4 (ES LEY) — nombres de tablas,
                   columnas, CHECK y firmas EXACTAS de los 29 procedimientos
                   (+6 de soporte del apartado "Soporte de Autenticación,
                   Administración y Direcciones" → 35 en total, BLOQUE 7B).
   ----------------------------------------------------------------------------
   REGLAS DE ORO DE ESTE SCRIPT
   1. 100 % parametrizado: CERO SQL dinámico (no se usa EXEC(), EXEC(@sql),
      sp_executesql ni concatenación de predicados). Todo filtro opcional se
      resuelve con la forma "(@param IS NULL OR columna = @param)", de modo
      que el plan se parametriza y no hay superficie de inyección.
   2. Validación estricta de entradas con THROW descriptivo (códigos
      50001..50099, catálogo completo en el bloque "CATÁLOGO DE ERRORES").
   3. Operaciones multi-tabla SIEMPRE transaccionales:
      SET XACT_ABORT ON; BEGIN TRY BEGIN TRAN; ... COMMIT; y en el CATCH
      IF @@TRANCOUNT > 0 ROLLBACK TRAN; THROW;  (nunca se deja una
      transacción abierta ni se silencia el error).
   4. Se consultan las TABLAS BASE (no las vistas): este script se ejecuta
      ANTES de sql/04_vistas.sql, así que dbo.vw_catalogo_disponible y
      dbo.vw_biblioteca_digital_cliente todavía no existen. Por eso
      dbo.sp_buscar_productos y dbo.sp_biblioteca_digital_cliente replican
      exactamente la lógica/proyección de esas vistas contra las tablas.
   5. Integridad financiera (§1.3 del contrato): toda venta congela
      precio/costo históricos y el descuento se prorratea POR UNIDAD de modo
      que  SUM(DetallePedido.subtotal_linea) = Pedido.subtotal -
      Pedido.descuento_total  al céntimo exacto, sin montos negativos.
   6. Permisos: al final del script se otorga EXECUTE sobre cada SP al rol
      rl_vortex_app (§1.5). NO se otorgan permisos directos sobre tablas.
   ----------------------------------------------------------------------------
   CATÁLOGO DE ERRORES (THROW 500XX)
     50001 Stock insuficiente para completar el pedido.            (§4)
     50002 No hay suficientes códigos digitales disponibles.       (§4)
     50003 El carrito está vacío.                                  (§4)
     50004 Cliente inexistente o inactivo.
     50005 Dirección inválida, inactiva o de otro cliente.
     50006 Zona de envío inexistente o inactiva.
     50007 Método de pago inexistente o inactivo.
     50008 Promoción inexistente, inactiva o fuera de vigencia.
     50009 Parámetro obligatorio/inválido (validación genérica).
     50010 Producto inexistente, inactivo o no disponible.
     50011 Cantidad no válida (debe ser un entero > 0).
     50012 Pedido inexistente.
     50013 Transición de estado no permitida por el grafo del contrato.
     50020 El pedido ya fue cancelado y su inventario ya fue reintegrado. (§4)
     50021 No se permite cancelar un pedido que ya fue enviado/entregado. (§4)
     50030 La operación dejaría la existencia en negativo.          (§4)
     50031 Tipo de movimiento de inventario no válido.
     50032 Signo de movimiento incompatible con el tipo.
     50033 El producto no tiene fila de inventario.
     50040 El cliente no tiene una compra Enviada/Entregada del producto. (§4)
     50041 El cliente ya reseñó este producto (reseña duplicada).   (§4)
     50042 La calificación debe estar entre 1 y 5.
     50050 Acción CRUD no reconocida.
     50051 Nombre de catálogo duplicado.
     50052 Registro referenciado inexistente.
     50053 SKU duplicado.
     50054 El correo ya está registrado.
     50055 password_hash inválido: se exige un hash seguro, nunca texto plano.
     50056 Rango de precios / paginación inválidos.
     50057 El pedido no tiene líneas o totales inconsistentes.
     50060 No se puede completar la operación sin un usuario válido.
   ----------------------------------------------------------------------------
   NOTA SOBRE FIRMAS: el contrato §4 fija el ORDEN EXACTO de los parámetros y
   algunas firmas intercalan parámetros opcionales (con DEFAULT) antes de otros
   obligatorios (p. ej. sp_crear_producto, sp_direccion_crear,
   sp_registrar_movimiento_inventario). SQL Server lo permite, pero en esos SPs
   la llamada DEBE usar parámetros con nombre (@param = valor), porque no se
   admiten posicionales después del primer opcional omitido. Los GRANT y los
   wrappers de este script ya lo hacen así.

   INVENTARIO DE PROCEDIMIENTOS (35 — contrato §4)
     Catálogos/CRUD : sp_marca_crud, sp_categoria_crud, sp_crear_producto,
                      sp_actualizar_producto, sp_desactivar_producto,
                      sp_registrar_cliente, sp_cliente_actualizar,
                      sp_listar_direcciones, sp_direccion_crear
     Catálogo       : sp_buscar_productos, sp_obtener_producto,
                      sp_facetas_catalogo, sp_listar_zonas_envio
     Carrito        : sp_carrito_obtener, sp_carrito_agregar,
                      sp_carrito_actualizar, sp_carrito_eliminar,
                      sp_carrito_zona_envio, sp_validar_promocion,
                      sp_carrito_aplicar_promocion
     Transacciones  : sp_confirmar_pedido, sp_checkout_confirmar,
                      sp_cambiar_estado_pedido, sp_cancelar_pedido,
                      sp_registrar_movimiento_inventario, sp_crear_resena
     Consultas      : sp_listar_pedidos_cliente, sp_obtener_detalle_pedido,
                      sp_biblioteca_digital_cliente
     Soporte (7B)   : sp_usuario_obtener_por_correo, sp_cliente_listar,
                      sp_admin_listar_productos,
                      sp_listar_movimientos_inventario, sp_auditoria_listar,
                      sp_direccion_gestionar
                     (los 29 primeros son los de §4; los 6 de 7B se anexan al
                      final, antes del BLOQUE 8 de permisos)
   Codificación: UTF-8 (SSMS o sqlcmd -f 65001). Ejecutar después de
   01_esquema.sql y 02_datos.sql, antes de 04_vistas.sql.
============================================================================ */

IF DB_ID(N'VortexDB') IS NULL
BEGIN
    ;THROW 50099, N'La base de datos VortexDB no existe. Ejecute primero sql/01_esquema.sql.', 1;
END
GO

USE VortexDB;
GO

-- ----------------------------------------------------------------------------
-- Opciones de sesión obligatorias (contrato, encabezado del §4).
--   * ANSI_NULLS / QUOTED_IDENTIFIER quedan CAPTURADAS en cada módulo creado
--     a continuación (requisito de los índices filtrados y de las vistas
--     futuras sobre dbo.CodigoDigital).
--   * ARITHABORT / ANSI_WARNINGS / CONCAT_NULL_YIELDS_NULL / NUMERIC_ROUNDABORT
--     son los SET requeridos para poder escribir en tablas que tienen índices
--     filtrados (IX_CodigoDigital_Disponible).
-- ----------------------------------------------------------------------------
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO

SET NOCOUNT ON;
GO

/* ============================================================================
   BLOQUE 1 · CATÁLOGOS (Marca y Categoría) — patrón CRUD con @accion
   ----------------------------------------------------------------------------
   Acciones soportadas (case-insensitive, se normalizan a mayúsculas):
     CREAR       → inserta y devuelve el ID por el parámetro OUTPUT
     ACTUALIZAR  → actualiza sólo los campos provistos (COALESCE)
     DESACTIVAR  → baja LÓGICA (activo = 0); el contrato prohíbe borrado físico
     LISTAR      → resultset de catálogo con conteo de productos asociados
     OBTENER     → resultset de un registro puntual
============================================================================ */

-- ----------------------------------------------------------------------------
-- dbo.sp_marca_crud
--   @accion NVARCHAR(15), @marca_id INT = NULL OUTPUT, @nombre NVARCHAR(80),
--   @pais NVARCHAR(60) = NULL, @activo BIT = 1
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_marca_crud
    @accion   NVARCHAR(15),
    @marca_id INT = NULL OUTPUT,
    @nombre   NVARCHAR(80) = NULL,
    @pais     NVARCHAR(60) = NULL,
    @activo   BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @accion_norm  NVARCHAR(15) = UPPER(LTRIM(RTRIM(ISNULL(@accion, N''))));
    DECLARE @nombre_norm  NVARCHAR(80) = NULLIF(LTRIM(RTRIM(ISNULL(@nombre, N''))), N'');
    DECLARE @pais_norm    NVARCHAR(60) = NULLIF(LTRIM(RTRIM(ISNULL(@pais, N''))), N'');
    DECLARE @nombre_existente NVARCHAR(80);

    IF @accion_norm NOT IN (N'CREAR', N'ACTUALIZAR', N'DESACTIVAR', N'LISTAR', N'OBTENER')
        THROW 50050, N'Acción no válida para sp_marca_crud. Use CREAR, ACTUALIZAR, DESACTIVAR, LISTAR u OBTENER.', 1;

    -- ------------------------------------------------------------------
    -- CREAR
    -- ------------------------------------------------------------------
    IF @accion_norm = N'CREAR'
    BEGIN
        IF @nombre_norm IS NULL
            THROW 50009, N'El nombre de la marca es obligatorio (no puede ser NULL ni vacío).', 1;

        IF EXISTS (SELECT 1 FROM dbo.Marca WHERE nombre = @nombre_norm)
            THROW 50051, N'Ya existe una marca con ese nombre (UQ_Marca_nombre).', 1;

        BEGIN TRY
            BEGIN TRAN;

            INSERT INTO dbo.Marca (nombre, pais)
            VALUES (@nombre_norm, @pais_norm);

            SET @marca_id = CAST(SCOPE_IDENTITY() AS INT);

            COMMIT TRAN;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK TRAN;
            IF ERROR_NUMBER() IN (2601, 2627)
                THROW 50051, N'Ya existe una marca con ese nombre (UQ_Marca_nombre).', 1;
            THROW;
        END CATCH

        SELECT marca_id, nombre, pais, activo, CAST(0 AS INT) AS total_productos
        FROM dbo.Marca
        WHERE marca_id = @marca_id;
        RETURN;
    END;

    -- ------------------------------------------------------------------
    -- ACTUALIZAR / DESACTIVAR / OBTENER requieren un ID válido y existente
    -- ------------------------------------------------------------------
    IF @accion_norm IN (N'ACTUALIZAR', N'DESACTIVAR', N'OBTENER')
    BEGIN
        IF @marca_id IS NULL OR @marca_id <= 0
            THROW 50009, N'@marca_id es obligatorio (entero > 0) para ACTUALIZAR, DESACTIVAR u OBTENER.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.Marca WHERE marca_id = @marca_id)
            THROW 50052, N'La marca indicada no existe.', 1;
    END;

    -- ------------------------------------------------------------------
    -- ACTUALIZAR
    -- ------------------------------------------------------------------
    IF @accion_norm = N'ACTUALIZAR'
    BEGIN
        IF @nombre_norm IS NOT NULL
        BEGIN
            SELECT @nombre_existente = nombre
            FROM dbo.Marca
            WHERE nombre = @nombre_norm
              AND marca_id <> @marca_id;

            IF @nombre_existente IS NOT NULL
                THROW 50051, N'Ya existe otra marca con ese nombre (UQ_Marca_nombre).', 1;
        END;

        BEGIN TRY
            BEGIN TRAN;

            UPDATE dbo.Marca
            SET nombre = COALESCE(@nombre_norm, nombre),
                pais   = COALESCE(@pais_norm, pais),
                activo = COALESCE(@activo, activo)
            WHERE marca_id = @marca_id;

            COMMIT TRAN;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK TRAN;
            IF ERROR_NUMBER() IN (2601, 2627)
                THROW 50051, N'Ya existe otra marca con ese nombre (UQ_Marca_nombre).', 1;
            THROW;
        END CATCH

        SELECT marca_id, nombre, pais, activo
        FROM dbo.Marca
        WHERE marca_id = @marca_id;
        RETURN;
    END;

    -- ------------------------------------------------------------------
    -- DESACTIVAR (baja lógica; nunca DELETE por la política ON DELETE NO ACTION)
    -- ------------------------------------------------------------------
    IF @accion_norm = N'DESACTIVAR'
    BEGIN
        UPDATE dbo.Marca
        SET activo = 0
        WHERE marca_id = @marca_id;

        SELECT marca_id, nombre, pais, activo,
               N'Baja lógica aplicada: los productos existentes conservan la referencia.' AS observacion
        FROM dbo.Marca
        WHERE marca_id = @marca_id;
        RETURN;
    END;

    -- ------------------------------------------------------------------
    -- OBTENER
    -- ------------------------------------------------------------------
    IF @accion_norm = N'OBTENER'
    BEGIN
        SELECT m.marca_id,
               m.nombre,
               m.pais,
               m.activo,
               CAST(COUNT(p.producto_id) AS INT) AS total_productos
        FROM dbo.Marca AS m
        LEFT JOIN dbo.Producto AS p ON p.marca_id = m.marca_id
        WHERE m.marca_id = @marca_id
        GROUP BY m.marca_id, m.nombre, m.pais, m.activo;
        RETURN;
    END;

    -- ------------------------------------------------------------------
    -- LISTAR
    -- ------------------------------------------------------------------
    SELECT m.marca_id,
           m.nombre,
           m.pais,
           m.activo,
           CAST(COUNT(p.producto_id) AS INT) AS total_productos
    FROM dbo.Marca AS m
    LEFT JOIN dbo.Producto AS p ON p.marca_id = m.marca_id
    GROUP BY m.marca_id, m.nombre, m.pais, m.activo
    ORDER BY m.nombre;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_categoria_crud
--   @accion NVARCHAR(15), @categoria_id INT = NULL OUTPUT, @nombre NVARCHAR(80),
--   @descripcion NVARCHAR(250) = NULL, @activo BIT = 1
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_categoria_crud
    @accion      NVARCHAR(15),
    @categoria_id INT = NULL OUTPUT,
    @nombre      NVARCHAR(80) = NULL,
    @descripcion NVARCHAR(250) = NULL,
    @activo      BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @accion_norm NVARCHAR(15)  = UPPER(LTRIM(RTRIM(ISNULL(@accion, N''))));
    DECLARE @nombre_norm NVARCHAR(80)  = NULLIF(LTRIM(RTRIM(ISNULL(@nombre, N''))), N'');
    DECLARE @desc_norm   NVARCHAR(250) = NULLIF(LTRIM(RTRIM(ISNULL(@descripcion, N''))), N'');

    IF @accion_norm NOT IN (N'CREAR', N'ACTUALIZAR', N'DESACTIVAR', N'LISTAR', N'OBTENER')
        THROW 50050, N'Acción no válida para sp_categoria_crud. Use CREAR, ACTUALIZAR, DESACTIVAR, LISTAR u OBTENER.', 1;

    IF @accion_norm = N'CREAR'
    BEGIN
        IF @nombre_norm IS NULL
            THROW 50009, N'El nombre de la categoría es obligatorio (no puede ser NULL ni vacío).', 1;

        IF EXISTS (SELECT 1 FROM dbo.Categoria WHERE nombre = @nombre_norm)
            THROW 50051, N'Ya existe una categoría con ese nombre (UQ_Categoria_nombre).', 1;

        BEGIN TRY
            BEGIN TRAN;

            INSERT INTO dbo.Categoria (nombre, descripcion)
            VALUES (@nombre_norm, @desc_norm);

            SET @categoria_id = CAST(SCOPE_IDENTITY() AS INT);

            COMMIT TRAN;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK TRAN;
            IF ERROR_NUMBER() IN (2601, 2627)
                THROW 50051, N'Ya existe una categoría con ese nombre (UQ_Categoria_nombre).', 1;
            THROW;
        END CATCH

        SELECT categoria_id, nombre, descripcion, activo, CAST(0 AS INT) AS total_productos
        FROM dbo.Categoria
        WHERE categoria_id = @categoria_id;
        RETURN;
    END;

    IF @accion_norm IN (N'ACTUALIZAR', N'DESACTIVAR', N'OBTENER')
    BEGIN
        IF @categoria_id IS NULL OR @categoria_id <= 0
            THROW 50009, N'@categoria_id es obligatorio (entero > 0) para ACTUALIZAR, DESACTIVAR u OBTENER.', 1;

        IF NOT EXISTS (SELECT 1 FROM dbo.Categoria WHERE categoria_id = @categoria_id)
            THROW 50052, N'La categoría indicada no existe.', 1;
    END;

    IF @accion_norm = N'ACTUALIZAR'
    BEGIN
        IF @nombre_norm IS NOT NULL
           AND EXISTS (SELECT 1 FROM dbo.Categoria
                       WHERE nombre = @nombre_norm AND categoria_id <> @categoria_id)
            THROW 50051, N'Ya existe otra categoría con ese nombre (UQ_Categoria_nombre).', 1;

        BEGIN TRY
            BEGIN TRAN;

            UPDATE dbo.Categoria
            SET nombre      = COALESCE(@nombre_norm, nombre),
                descripcion = COALESCE(@desc_norm, descripcion),
                activo      = COALESCE(@activo, activo)
            WHERE categoria_id = @categoria_id;

            COMMIT TRAN;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK TRAN;
            IF ERROR_NUMBER() IN (2601, 2627)
                THROW 50051, N'Ya existe otra categoría con ese nombre (UQ_Categoria_nombre).', 1;
            THROW;
        END CATCH

        SELECT categoria_id, nombre, descripcion, activo
        FROM dbo.Categoria
        WHERE categoria_id = @categoria_id;
        RETURN;
    END;

    IF @accion_norm = N'DESACTIVAR'
    BEGIN
        UPDATE dbo.Categoria
        SET activo = 0
        WHERE categoria_id = @categoria_id;

        SELECT categoria_id, nombre, descripcion, activo,
               N'Baja lógica aplicada: los productos existentes conservan la referencia.' AS observacion
        FROM dbo.Categoria
        WHERE categoria_id = @categoria_id;
        RETURN;
    END;

    IF @accion_norm = N'OBTENER'
    BEGIN
        SELECT c.categoria_id,
               c.nombre,
               c.descripcion,
               c.activo,
               CAST(COUNT(p.producto_id) AS INT) AS total_productos
        FROM dbo.Categoria AS c
        LEFT JOIN dbo.Producto AS p ON p.categoria_id = c.categoria_id
        WHERE c.categoria_id = @categoria_id
        GROUP BY c.categoria_id, c.nombre, c.descripcion, c.activo;
        RETURN;
    END;

    SELECT c.categoria_id,
           c.nombre,
           c.descripcion,
           c.activo,
           CAST(COUNT(p.producto_id) AS INT) AS total_productos
    FROM dbo.Categoria AS c
    LEFT JOIN dbo.Producto AS p ON p.categoria_id = c.categoria_id
    GROUP BY c.categoria_id, c.nombre, c.descripcion, c.activo
    ORDER BY c.nombre;
END;
GO

/* ============================================================================
   BLOQUE 2 · PRODUCTOS
   ----------------------------------------------------------------------------
   Alta, actualización y baja lógica del producto. Toda alta crea SIEMPRE su
   fila 1:1 en dbo.Inventario (PK = FK) para que la conciliación
   SUM(MovimientoInventario.cantidad * signo) = Inventario.existencia se cumpla
   desde el primer instante.
============================================================================ */

-- ----------------------------------------------------------------------------
-- dbo.sp_crear_producto
--   Crea Producto + Inventario + (ImagenProducto opcional) +
--   (MovimientoInventario 'Entrada' si @existencia_inicial > 0), TODO en una
--   sola transacción. Devuelve @nuevo_producto_id por parámetro OUTPUT.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_crear_producto
    @sku              NVARCHAR(40),
    @nombre           NVARCHAR(160),
    @descripcion      NVARCHAR(1000),
    @requisitos       NVARCHAR(500) = NULL,
    @marca_id         INT,
    @categoria_id     INT,
    @tipo_producto_id INT,
    @juego_id         INT = NULL,
    @plataforma_id    INT,
    @region_id        INT,
    @precio_actual    DECIMAL(12,2),
    @precio_anterior  DECIMAL(12,2) = NULL,
    @costo_actual     DECIMAL(12,2),
    @existencia_inicial INT = 0,
    @stock_minimo     INT = 3,
    @destacado        BIT = 0,
    @imagen_url       NVARCHAR(500) = NULL,
    @usuario_id       INT = 1,
    @nuevo_producto_id INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @sku_norm    NVARCHAR(40)   = NULLIF(LTRIM(RTRIM(ISNULL(@sku, N''))), N'');
    DECLARE @nombre_norm NVARCHAR(160)  = NULLIF(LTRIM(RTRIM(ISNULL(@nombre, N''))), N'');
    DECLARE @desc_norm   NVARCHAR(1000) = NULLIF(LTRIM(RTRIM(ISNULL(@descripcion, N''))), N'');
    DECLARE @requisitos_norm NVARCHAR(500) = NULLIF(LTRIM(RTRIM(ISNULL(@requisitos, N''))), N'');
    DECLARE @imagen_norm NVARCHAR(500)  = NULLIF(LTRIM(RTRIM(ISNULL(@imagen_url, N''))), N'');
    DECLARE @existencia  INT = ISNULL(@existencia_inicial, 0);
    DECLARE @minimo      INT = ISNULL(@stock_minimo, 3);

    -- ------------------------- validaciones de entrada ----------------------
    IF @sku_norm IS NULL
        THROW 50009, N'El SKU es obligatorio.', 1;
    IF @nombre_norm IS NULL
        THROW 50009, N'El nombre del producto es obligatorio.', 1;
    IF @desc_norm IS NULL
        THROW 50009, N'La descripción del producto es obligatoria.', 1;
    IF @marca_id IS NULL OR @marca_id <= 0
        THROW 50009, N'@marca_id es obligatorio (entero > 0).', 1;
    IF @categoria_id IS NULL OR @categoria_id <= 0
        THROW 50009, N'@categoria_id es obligatorio (entero > 0).', 1;
    IF @tipo_producto_id IS NULL OR @tipo_producto_id <= 0
        THROW 50009, N'@tipo_producto_id es obligatorio (entero > 0).', 1;
    IF @plataforma_id IS NULL OR @plataforma_id <= 0
        THROW 50009, N'@plataforma_id es obligatorio (entero > 0).', 1;
    IF @region_id IS NULL OR @region_id <= 0
        THROW 50009, N'@region_id es obligatorio (entero > 0).', 1;
    IF @precio_actual IS NULL OR @precio_actual <= 0
        THROW 50009, N'@precio_actual es obligatorio y debe ser > 0 (CK_Producto_precio_actual).', 1;
    IF @precio_anterior IS NOT NULL AND @precio_anterior <= 0
        THROW 50009, N'@precio_anterior debe ser > 0 cuando se informa (CK_Producto_precio_anterior).', 1;
    IF @costo_actual IS NULL OR @costo_actual < 0
        THROW 50009, N'@costo_actual es obligatorio y debe ser >= 0 (CK_Producto_costo_actual).', 1;
    IF @existencia < 0
        THROW 50011, N'@existencia_inicial no puede ser negativa.', 1;
    IF @minimo < 0
        THROW 50011, N'@stock_minimo no puede ser negativo (CK_Inventario_stock_minimo).', 1;

    -- --------------------------- integridad referencial ---------------------
    IF NOT EXISTS (SELECT 1 FROM dbo.Marca WHERE marca_id = @marca_id AND activo = 1)
        THROW 50052, N'La marca indicada no existe o está inactiva.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Categoria WHERE categoria_id = @categoria_id AND activo = 1)
        THROW 50052, N'La categoría indicada no existe o está inactiva.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.TipoProducto WHERE tipo_producto_id = @tipo_producto_id AND activo = 1)
        THROW 50052, N'El tipo de producto indicado no existe o está inactivo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Plataforma WHERE plataforma_id = @plataforma_id AND activo = 1)
        THROW 50052, N'La plataforma indicada no existe o está inactiva.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.RegionActivacion WHERE region_id = @region_id AND activo = 1)
        THROW 50052, N'La región de activación indicada no existe o está inactiva.', 1;
    IF @juego_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Juego WHERE juego_id = @juego_id)
        THROW 50052, N'El juego indicado no existe.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE usuario_id = ISNULL(@usuario_id, 1))
        THROW 50060, N'El usuario que registra la operación no existe.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Producto WHERE sku = @sku_norm)
        THROW 50053, N'Ya existe un producto con ese SKU (UQ_Producto_sku).', 1;

    -- ------------------------------- transacción ----------------------------
    BEGIN TRY
        BEGIN TRAN;

        INSERT INTO dbo.Producto
        (
            sku, nombre, descripcion, requisitos, marca_id, categoria_id,
            tipo_producto_id, juego_id, plataforma_id, region_id,
            precio_actual, precio_anterior, costo_actual, destacado, activo
        )
        VALUES
        (
            @sku_norm, @nombre_norm, @desc_norm, @requisitos_norm, @marca_id, @categoria_id,
            @tipo_producto_id, @juego_id, @plataforma_id, @region_id,
            @precio_actual, @precio_anterior, @costo_actual, ISNULL(@destacado, 0), 1
        );

        SET @nuevo_producto_id = CAST(SCOPE_IDENTITY() AS INT);

        -- 1:1 con Inventario (PK = FK): la fila debe existir SIEMPRE.
        INSERT INTO dbo.Inventario (producto_id, existencia, stock_minimo, fecha_actualizacion)
        VALUES (@nuevo_producto_id, @existencia, @minimo, SYSUTCDATETIME());

        -- Imagen principal opcional (orden = 1 es la principal según UQ).
        IF @imagen_norm IS NOT NULL
        BEGIN
            INSERT INTO dbo.ImagenProducto (producto_id, url, orden)
            VALUES (@nuevo_producto_id, @imagen_norm, 1);
        END;

        -- Carga inicial de stock: SOLO si hay unidades, para que el kardex
        -- concilie exactamente (0 unidades => 0 movimientos, existencia 0).
        IF @existencia > 0
        BEGIN
            INSERT INTO dbo.MovimientoInventario
                (producto_id, tipo, signo, cantidad, usuario_id, pedido_id, motivo)
            VALUES
                (@nuevo_producto_id, N'Entrada', 1, @existencia, @usuario_id, NULL,
                 N'Carga inicial de inventario al crear el producto');
        END;

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        IF ERROR_NUMBER() IN (2601, 2627)
            THROW 50053, N'Ya existe un producto con ese SKU (UQ_Producto_sku).', 1;
        THROW;
    END CATCH

    SELECT p.producto_id,
           p.sku,
           p.nombre,
           p.precio_actual,
           p.costo_actual,
           i.existencia,
           i.stock_minimo,
           p.activo
    FROM dbo.Producto AS p
    INNER JOIN dbo.Inventario AS i ON i.producto_id = p.producto_id
    WHERE p.producto_id = @nuevo_producto_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_actualizar_producto
--   Actualiza sólo los campos provistos y SIEMPRE fija
--   SESSION_CONTEXT(N'usuario_id') antes del UPDATE: el trigger de auditoría
--   dbo.trg_auditoria_precio_producto (sql/05_triggers.sql) lee ese valor para
--   registrar quién cambió el precio.
--   Nota: @precio_anterior = NULL significa "no modificar" (no se puede
--   blanquear a NULL por esta vía, coherente con COALESCE).
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_actualizar_producto
    @producto_id     INT,
    @nombre          NVARCHAR(160) = NULL,
    @descripcion     NVARCHAR(1000) = NULL,
    @precio_actual   DECIMAL(12,2) = NULL,
    @precio_anterior DECIMAL(12,2) = NULL,
    @costo_actual    DECIMAL(12,2) = NULL,
    @stock_minimo    INT = NULL,
    @destacado       BIT = NULL,
    @activo          BIT = NULL,
    @usuario_id      INT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @nombre_norm NVARCHAR(160)  = NULLIF(LTRIM(RTRIM(ISNULL(@nombre, N''))), N'');
    DECLARE @desc_norm   NVARCHAR(1000) = NULLIF(LTRIM(RTRIM(ISNULL(@descripcion, N''))), N'');
    DECLARE @usuario_efectivo INT = ISNULL(@usuario_id, 1);

    IF @producto_id IS NULL OR @producto_id <= 0
        THROW 50009, N'@producto_id es obligatorio (entero > 0).', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Producto WHERE producto_id = @producto_id)
        THROW 50010, N'El producto indicado no existe.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE usuario_id = @usuario_efectivo)
        THROW 50060, N'El usuario que registra la operación no existe.', 1;

    IF @precio_actual IS NOT NULL AND @precio_actual <= 0
        THROW 50009, N'@precio_actual debe ser > 0 (CK_Producto_precio_actual).', 1;
    IF @precio_anterior IS NOT NULL AND @precio_anterior <= 0
        THROW 50009, N'@precio_anterior debe ser > 0 cuando se informa.', 1;
    IF @costo_actual IS NOT NULL AND @costo_actual < 0
        THROW 50009, N'@costo_actual debe ser >= 0 (CK_Producto_costo_actual).', 1;
    IF @stock_minimo IS NOT NULL AND @stock_minimo < 0
        THROW 50011, N'@stock_minimo no puede ser negativo.', 1;

    -- El contexto de sesión DEBE fijarse ANTES del UPDATE (lo lee el trigger).
    EXEC sys.sp_set_session_context @key = N'usuario_id', @value = @usuario_efectivo;

    BEGIN TRY
        BEGIN TRAN;

        UPDATE dbo.Producto
        SET nombre          = COALESCE(@nombre_norm, nombre),
            descripcion     = COALESCE(@desc_norm, descripcion),
            precio_actual   = COALESCE(@precio_actual, precio_actual),
            precio_anterior = COALESCE(@precio_anterior, precio_anterior),
            costo_actual    = COALESCE(@costo_actual, costo_actual),
            destacado       = COALESCE(@destacado, destacado),
            activo          = COALESCE(@activo, activo)
        WHERE producto_id = @producto_id;

        IF @stock_minimo IS NOT NULL
        BEGIN
            UPDATE dbo.Inventario
            SET stock_minimo = @stock_minimo,
                fecha_actualizacion = SYSUTCDATETIME()
            WHERE producto_id = @producto_id;
        END;

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH

    SELECT p.producto_id,
           p.sku,
           p.nombre,
           p.descripcion,
           p.precio_actual,
           p.precio_anterior,
           p.costo_actual,
           p.destacado,
           p.activo,
           i.existencia,
           i.stock_minimo
    FROM dbo.Producto AS p
    INNER JOIN dbo.Inventario AS i ON i.producto_id = p.producto_id
    WHERE p.producto_id = @producto_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_desactivar_producto
--   Baja LÓGICA del producto (activo = 0). No borra: las FK son
--   ON DELETE NO ACTION y el histórico de ventas debe sobrevivir.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_desactivar_producto
    @producto_id INT,
    @usuario_id  INT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @producto_id IS NULL OR @producto_id <= 0
        THROW 50009, N'@producto_id es obligatorio (entero > 0).', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Producto WHERE producto_id = @producto_id)
        THROW 50010, N'El producto indicado no existe.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE usuario_id = ISNULL(@usuario_id, 1))
        THROW 50060, N'El usuario que registra la operación no existe.', 1;

    UPDATE dbo.Producto
    SET activo = 0
    WHERE producto_id = @producto_id;

    SELECT p.producto_id,
           p.sku,
           p.nombre,
           p.activo,
           i.existencia,
           CAST(CASE WHEN EXISTS (
                    SELECT 1
                    FROM dbo.DetallePedido AS dp
                    WHERE dp.producto_id = p.producto_id
                ) THEN 1 ELSE 0 END AS BIT) AS tiene_ventas_historicas
    FROM dbo.Producto AS p
    LEFT JOIN dbo.Inventario AS i ON i.producto_id = p.producto_id
    WHERE p.producto_id = @producto_id;
END;
GO

/* ============================================================================
   BLOQUE 3 · CLIENTES Y DIRECCIONES
   ----------------------------------------------------------------------------
   El alta de cliente es una transacción de 3 tablas (Usuario → Cliente →
   Carrito) porque el cliente SIEMPRE debe tener su carrito 1:1
   (UQ_Carrito_cliente) y su usuario de acceso con rol CLIENTE.
============================================================================ */

-- ----------------------------------------------------------------------------
-- dbo.sp_registrar_cliente
--   @correo NVARCHAR(150), @password_hash NVARCHAR(255),
--   @nombre_completo NVARCHAR(120), @telefono NVARCHAR(30) = NULL,
--   @nuevo_cliente_id INT OUTPUT, @nuevo_usuario_id INT = NULL OUTPUT
--   El hash debe ser un hash seguro (Argon2id/bcrypt/scrypt), NUNCA texto plano.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_registrar_cliente
    @correo           NVARCHAR(150),
    @password_hash    NVARCHAR(255),
    @nombre_completo  NVARCHAR(120),
    @telefono         NVARCHAR(30) = NULL,
    @nuevo_cliente_id INT = NULL OUTPUT,
    @nuevo_usuario_id INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @correo_norm   NVARCHAR(150) = NULLIF(LTRIM(RTRIM(ISNULL(@correo, N''))), N'');
    DECLARE @hash_norm     NVARCHAR(255) = NULLIF(LTRIM(RTRIM(ISNULL(@password_hash, N''))), N'');
    DECLARE @nombre_norm   NVARCHAR(120) = NULLIF(LTRIM(RTRIM(ISNULL(@nombre_completo, N''))), N'');
    DECLARE @telefono_norm NVARCHAR(30)  = NULLIF(LTRIM(RTRIM(ISNULL(@telefono, N''))), N'');
    DECLARE @rol_cliente   INT;

    -- ------------------------------ validaciones ----------------------------
    IF @correo_norm IS NULL
        THROW 50009, N'El correo es obligatorio.', 1;
    IF @correo_norm NOT LIKE N'%_@_%._%'
        THROW 50009, N'El formato del correo no es válido (se espera usuario@dominio.tld).', 1;
    IF @nombre_norm IS NULL
        THROW 50009, N'El nombre completo es obligatorio.', 1;

    -- Hash no plano: longitud mínima del CHECK (LEN >= 20) + formato de hash.
    IF @hash_norm IS NULL OR LEN(@hash_norm) < 20
        THROW 50055, N'password_hash inválido: se exige un hash seguro de al menos 20 caracteres (nunca texto plano).', 1;
    IF @hash_norm NOT LIKE N'$%'
        THROW 50055, N'password_hash inválido: se exige un hash con formato Argon2id/bcrypt (debe iniciar con "$"), nunca texto plano.', 1;
    IF @hash_norm = @correo_norm OR @hash_norm = @nombre_norm OR @hash_norm LIKE N'% %'
        THROW 50055, N'password_hash inválido: parece texto plano. Se exige un hash seguro Argon2id/bcrypt.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Usuario WHERE correo = @correo_norm)
        THROW 50054, N'El correo ya está registrado (UQ_Usuario_correo).', 1;

    SELECT @rol_cliente = rol_id
    FROM dbo.Rol
    WHERE nombre = N'CLIENTE';

    IF @rol_cliente IS NULL
        THROW 50052, N'El rol CLIENTE no existe en dbo.Rol. Ejecute primero sql/02_datos.sql.', 1;

    BEGIN TRY
        BEGIN TRAN;

        INSERT INTO dbo.Usuario (correo, password_hash, rol_id, activo)
        VALUES (@correo_norm, @hash_norm, @rol_cliente, 1);

        SET @nuevo_usuario_id = CAST(SCOPE_IDENTITY() AS INT);

        INSERT INTO dbo.Cliente (usuario_id, nombre_completo, telefono, activo)
        VALUES (@nuevo_usuario_id, @nombre_norm, @telefono_norm, 1);

        SET @nuevo_cliente_id = CAST(SCOPE_IDENTITY() AS INT);

        -- Carrito 1:1 obligatorio (zona por defecto 1 = DIGITAL, tarifa 0).
        INSERT INTO dbo.Carrito (cliente_id, zona_envio_id, promocion_id, fecha_actualizacion)
        VALUES (@nuevo_cliente_id, 1, NULL, SYSUTCDATETIME());

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        IF ERROR_NUMBER() IN (2601, 2627)
            THROW 50054, N'El correo ya está registrado (UQ_Usuario_correo).', 1;
        THROW;
    END CATCH

    SELECT c.cliente_id,
           u.usuario_id,
           u.correo,
           c.nombre_completo,
           c.telefono,
           c.activo,
           u.fecha_creacion,
           c.fecha_registro
    FROM dbo.Cliente AS c
    INNER JOIN dbo.Usuario AS u ON u.usuario_id = c.usuario_id
    WHERE c.cliente_id = @nuevo_cliente_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_cliente_actualizar
--   @cliente_id INT, @nombre_completo NVARCHAR(120), @telefono NVARCHAR(30) = NULL,
--   @activo BIT = 1
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_cliente_actualizar
    @cliente_id      INT,
    @nombre_completo NVARCHAR(120),
    @telefono        NVARCHAR(30) = NULL,
    @activo          BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @nombre_norm   NVARCHAR(120) = NULLIF(LTRIM(RTRIM(ISNULL(@nombre_completo, N''))), N'');
    DECLARE @telefono_norm NVARCHAR(30)  = NULLIF(LTRIM(RTRIM(ISNULL(@telefono, N''))), N'');

    IF @cliente_id IS NULL OR @cliente_id <= 0
        THROW 50009, N'@cliente_id es obligatorio (entero > 0).', 1;
    IF @nombre_norm IS NULL
        THROW 50009, N'@nombre_completo es obligatorio.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Cliente WHERE cliente_id = @cliente_id)
        THROW 50052, N'El cliente indicado no existe.', 1;

    BEGIN TRY
        BEGIN TRAN;

        UPDATE dbo.Cliente
        SET nombre_completo = @nombre_norm,
            telefono        = COALESCE(@telefono_norm, telefono),
            activo          = COALESCE(@activo, activo)
        WHERE cliente_id = @cliente_id;

        -- Coherencia de seguridad: dar de baja al cliente desactiva su acceso.
        IF @activo = 0
        BEGIN
            UPDATE dbo.Usuario
            SET activo = 0
            WHERE usuario_id = (SELECT usuario_id FROM dbo.Cliente WHERE cliente_id = @cliente_id);
        END;

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH

    SELECT c.cliente_id,
           c.usuario_id,
           u.correo,
           c.nombre_completo,
           c.telefono,
           c.activo,
           u.activo AS usuario_activo
    FROM dbo.Cliente AS c
    INNER JOIN dbo.Usuario AS u ON u.usuario_id = c.usuario_id
    WHERE c.cliente_id = @cliente_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_listar_direcciones
--   @cliente_id INT — direcciones activas del cliente con zona y tarifa.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_listar_direcciones
    @cliente_id INT
AS
BEGIN
    SET NOCOUNT ON;

    IF @cliente_id IS NULL OR @cliente_id <= 0
        THROW 50009, N'@cliente_id es obligatorio (entero > 0).', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Cliente WHERE cliente_id = @cliente_id)
        THROW 50052, N'El cliente indicado no existe.', 1;

    SELECT d.direccion_id,
           d.cliente_id,
           d.etiqueta,
           d.provincia,
           d.canton,
           d.detalle,
           d.zona_envio_id,
           z.codigo  AS zona_codigo,
           z.nombre  AS zona_nombre,
           z.tarifa  AS tarifa_envio,
           d.es_principal,
           d.activo
    FROM dbo.Direccion AS d
    INNER JOIN dbo.ZonaEnvio AS z ON z.zona_id = d.zona_envio_id
    WHERE d.cliente_id = @cliente_id
      AND d.activo = 1
    ORDER BY d.es_principal DESC, d.direccion_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_direccion_crear
--   @cliente_id INT, @etiqueta NVARCHAR(60), @provincia NVARCHAR(60),
--   @canton NVARCHAR(80), @detalle NVARCHAR(255), @zona_envio_id INT,
--   @es_principal BIT = 0, @nueva_direccion_id INT OUTPUT
--   Si @es_principal = 1 se desmarca la anterior DENTRO de la transacción
--   (sólo puede haber una principal activa por cliente).
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_direccion_crear
    @cliente_id         INT,
    @etiqueta           NVARCHAR(60) = NULL,
    @provincia          NVARCHAR(60),
    @canton             NVARCHAR(80),
    @detalle            NVARCHAR(255),
    @zona_envio_id      INT,
    @es_principal       BIT = 0,
    @nueva_direccion_id INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @etiqueta_norm  NVARCHAR(60)  = NULLIF(LTRIM(RTRIM(ISNULL(@etiqueta, N''))), N'');
    DECLARE @provincia_norm NVARCHAR(60)  = NULLIF(LTRIM(RTRIM(ISNULL(@provincia, N''))), N'');
    DECLARE @canton_norm    NVARCHAR(80)  = NULLIF(LTRIM(RTRIM(ISNULL(@canton, N''))), N'');
    DECLARE @detalle_norm   NVARCHAR(255) = NULLIF(LTRIM(RTRIM(ISNULL(@detalle, N''))), N'');

    IF @cliente_id IS NULL OR @cliente_id <= 0
        THROW 50009, N'@cliente_id es obligatorio (entero > 0).', 1;
    IF @provincia_norm IS NULL
        THROW 50009, N'La provincia es obligatoria.', 1;
    IF @canton_norm IS NULL
        THROW 50009, N'El cantón es obligatorio.', 1;
    IF @detalle_norm IS NULL
        THROW 50009, N'El detalle de la dirección es obligatorio.', 1;
    IF @zona_envio_id IS NULL OR @zona_envio_id <= 0
        THROW 50009, N'@zona_envio_id es obligatorio (entero > 0).', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Cliente WHERE cliente_id = @cliente_id)
        THROW 50052, N'El cliente indicado no existe.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.ZonaEnvio WHERE zona_id = @zona_envio_id AND activo = 1)
        THROW 50006, N'La zona de envío indicada no existe o está inactiva.', 1;

    BEGIN TRY
        BEGIN TRAN;

        IF @es_principal = 1
        BEGIN
            UPDATE dbo.Direccion
            SET es_principal = 0
            WHERE cliente_id = @cliente_id
              AND es_principal = 1;
        END;

        INSERT INTO dbo.Direccion
            (cliente_id, etiqueta, provincia, canton, detalle, zona_envio_id, es_principal, activo)
        VALUES
            (@cliente_id,
             COALESCE(@etiqueta_norm, N'Principal'),
             @provincia_norm,
             @canton_norm,
             @detalle_norm,
             @zona_envio_id,
             ISNULL(@es_principal, 0),
             1);

        SET @nueva_direccion_id = CAST(SCOPE_IDENTITY() AS INT);

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH

    SELECT d.direccion_id,
           d.cliente_id,
           d.etiqueta,
           d.provincia,
           d.canton,
           d.detalle,
           d.zona_envio_id,
           z.codigo AS zona_codigo,
           z.tarifa AS tarifa_envio,
           d.es_principal,
           d.activo
    FROM dbo.Direccion AS d
    INNER JOIN dbo.ZonaEnvio AS z ON z.zona_id = d.zona_envio_id
    WHERE d.direccion_id = @nueva_direccion_id;
END;
GO
/* ============================================================================
   BLOQUE 4 · BÚSQUEDA Y CATÁLOGO (alineado con frontend/js/data_adapter.js)
   ----------------------------------------------------------------------------
   OJO: este script se ejecuta ANTES de sql/04_vistas.sql, así que estas
   consultas NO pueden referenciar dbo.vw_catalogo_disponible: se replican sus
   JOIN/agregados contra las TABLAS BASE (Marca, Categoria, TipoProducto,
   Plataforma, RegionActivacion, Inventario, Resena, ImagenProducto).
============================================================================ */

-- ----------------------------------------------------------------------------
-- dbo.sp_buscar_productos
--   Todos los filtros son OPCIONALES y se combinan con AND lógico usando la
--   forma "(@param IS NULL OR columna = @param)" (100 % parametrizado, CERO
--   SQL dinámico). Permite filtrar por id o por nombre/código de catálogo.
--   @q busca en nombre, SKU, marca, categoría, tipo y requisitos.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_buscar_productos
    @q                 NVARCHAR(120) = NULL,
    @categoria_id      INT = NULL,
    @categoria_nombre  NVARCHAR(80) = NULL,
    @tipo_producto     NVARCHAR(40) = NULL,
    @marca_id          INT = NULL,
    @marca_nombre      NVARCHAR(80) = NULL,
    @plataforma_id     INT = NULL,
    @plataforma_nombre NVARCHAR(40) = NULL,
    @region_id         INT = NULL,
    @region_codigo     NVARCHAR(20) = NULL,
    @precio_min        DECIMAL(12,2) = NULL,
    @precio_max        DECIMAL(12,2) = NULL,
    @solo_ofertas      BIT = 0,
    @solo_destacados   BIT = 0
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @q_norm          NVARCHAR(124) = NULLIF(LTRIM(RTRIM(ISNULL(@q, N''))), N'');
    DECLARE @categoria_norm  NVARCHAR(80)  = NULLIF(LTRIM(RTRIM(ISNULL(@categoria_nombre, N''))), N'');
    DECLARE @tipo_norm       NVARCHAR(40)  = NULLIF(LTRIM(RTRIM(ISNULL(@tipo_producto, N''))), N'');
    DECLARE @marca_norm      NVARCHAR(80)  = NULLIF(LTRIM(RTRIM(ISNULL(@marca_nombre, N''))), N'');
    DECLARE @plataforma_norm NVARCHAR(40)  = NULLIF(LTRIM(RTRIM(ISNULL(@plataforma_nombre, N''))), N'');
    DECLARE @region_norm     NVARCHAR(20)  = NULLIF(LTRIM(RTRIM(ISNULL(@region_codigo, N''))), N'');
    DECLARE @patron          NVARCHAR(126) = NULL;

    IF @categoria_id IS NOT NULL AND @categoria_id <= 0
        THROW 50009, N'@categoria_id debe ser un entero > 0 cuando se informa.', 1;
    IF @marca_id IS NOT NULL AND @marca_id <= 0
        THROW 50009, N'@marca_id debe ser un entero > 0 cuando se informa.', 1;
    IF @plataforma_id IS NOT NULL AND @plataforma_id <= 0
        THROW 50009, N'@plataforma_id debe ser un entero > 0 cuando se informa.', 1;
    IF @region_id IS NOT NULL AND @region_id <= 0
        THROW 50009, N'@region_id debe ser un entero > 0 cuando se informa.', 1;
    IF @precio_min IS NOT NULL AND @precio_min < 0
        THROW 50056, N'@precio_min no puede ser negativo.', 1;
    IF @precio_max IS NOT NULL AND @precio_max < 0
        THROW 50056, N'@precio_max no puede ser negativo.', 1;
    IF @precio_min IS NOT NULL AND @precio_max IS NOT NULL AND @precio_min > @precio_max
        THROW 50056, N'Rango de precios inválido: @precio_min no puede ser mayor que @precio_max.', 1;

    IF @q_norm IS NOT NULL
        SET @patron = N'%' + @q_norm + N'%';

    SELECT
        p.producto_id,
        p.sku,
        p.nombre,
        p.descripcion,
        p.requisitos,
        p.marca_id,
        m.nombre                AS marca,
        p.categoria_id,
        c.nombre                AS categoria,
        p.tipo_producto_id,
        tp.nombre               AS tipo_producto,
        tp.es_simulado,
        tp.requiere_codigo,
        p.plataforma_id,
        pla.nombre              AS plataforma,
        p.region_id,
        reg.codigo              AS region,
        p.precio_actual,
        p.precio_anterior,
        p.costo_actual,
        p.destacado,
        inv.existencia,
        inv.stock_minimo,
        ISNULL(rs.calificacion_promedio, CAST(0 AS DECIMAL(3,2))) AS calificacion_promedio,
        ISNULL(rs.total_resenas, 0)                               AS total_resenas,
        img.url                 AS imagen_principal,
        CAST(CASE WHEN p.precio_anterior IS NOT NULL AND p.precio_anterior > p.precio_actual
                  THEN 1 ELSE 0 END AS BIT)                       AS en_oferta,
        CAST(CASE WHEN p.precio_anterior IS NOT NULL AND p.precio_anterior > p.precio_actual
                  THEN (100 * (p.precio_anterior - p.precio_actual)) / p.precio_anterior
                  ELSE 0 END AS DECIMAL(5,2))                     AS descuento_pct
    FROM dbo.Producto AS p
    INNER JOIN dbo.Marca            AS m   ON m.marca_id          = p.marca_id
    INNER JOIN dbo.Categoria        AS c   ON c.categoria_id      = p.categoria_id
    INNER JOIN dbo.TipoProducto     AS tp  ON tp.tipo_producto_id = p.tipo_producto_id
    INNER JOIN dbo.Plataforma       AS pla ON pla.plataforma_id   = p.plataforma_id
    INNER JOIN dbo.RegionActivacion AS reg ON reg.region_id       = p.region_id
    INNER JOIN dbo.Inventario       AS inv ON inv.producto_id     = p.producto_id
    LEFT JOIN
    (
        SELECT producto_id,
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
    WHERE p.activo = 1
      AND (@q_norm IS NULL
           OR p.nombre LIKE @patron
           OR p.sku LIKE @patron
           OR m.nombre LIKE @patron
           OR c.nombre LIKE @patron
           OR tp.nombre LIKE @patron
           OR (p.requisitos IS NOT NULL AND p.requisitos LIKE @patron))
      AND (@categoria_id IS NULL OR p.categoria_id = @categoria_id)
      AND (@categoria_norm IS NULL OR c.nombre = @categoria_norm)
      AND (@tipo_norm IS NULL OR tp.nombre = @tipo_norm)
      AND (@marca_id IS NULL OR p.marca_id = @marca_id)
      AND (@marca_norm IS NULL OR m.nombre = @marca_norm)
      AND (@plataforma_id IS NULL OR p.plataforma_id = @plataforma_id)
      AND (@plataforma_norm IS NULL OR pla.nombre = @plataforma_norm)
      AND (@region_id IS NULL OR p.region_id = @region_id)
      AND (@region_norm IS NULL OR reg.codigo = @region_norm)
      AND (@precio_min IS NULL OR p.precio_actual >= @precio_min)
      AND (@precio_max IS NULL OR p.precio_actual <= @precio_max)
      AND (ISNULL(@solo_ofertas, 0) = 0
           OR (p.precio_anterior IS NOT NULL AND p.precio_anterior > p.precio_actual))
      AND (ISNULL(@solo_destacados, 0) = 0 OR p.destacado = 1)
    ORDER BY p.destacado DESC,
             ISNULL(rs.calificacion_promedio, 0) DESC,
             p.precio_actual ASC,
             p.producto_id ASC;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_obtener_producto
--   @producto_id INT = NULL, @sku NVARCHAR(40) = NULL
--   Devuelve 3 RESULTSETS (contrato §4):
--     1) el producto (con agregados de reseñas e imagen principal)
--     2) las reseñas del producto (autor = nombre del cliente)
--     3) 4 productos relacionados (misma categoría o misma marca)
--   Se debe informar exactamente uno de @producto_id / @sku.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_obtener_producto
    @producto_id INT = NULL,
    @sku         NVARCHAR(40) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @sku_norm          NVARCHAR(40) = NULLIF(LTRIM(RTRIM(ISNULL(@sku, N''))), N'');
    DECLARE @producto_efectivo INT = NULL;

    IF @producto_id IS NULL AND @sku_norm IS NULL
        THROW 50009, N'Debe informar @producto_id o @sku para obtener el producto.', 1;
    IF @producto_id IS NOT NULL AND @producto_id <= 0
        THROW 50009, N'@producto_id debe ser un entero > 0.', 1;

    IF @producto_id IS NOT NULL
    BEGIN
        IF @sku_norm IS NOT NULL
        BEGIN
            -- Si llegan ambos, el SKU actúa como verificación de coherencia.
            IF NOT EXISTS (SELECT 1 FROM dbo.Producto
                           WHERE producto_id = @producto_id AND sku = @sku_norm)
                THROW 50009, N'@producto_id y @sku no corresponden al mismo producto.', 1;
        END;

        SET @producto_efectivo = @producto_id;
    END
    ELSE
    BEGIN
        SELECT @producto_efectivo = producto_id
        FROM dbo.Producto
        WHERE sku = @sku_norm;

        IF @producto_efectivo IS NULL
            THROW 50010, N'No existe un producto con el SKU indicado.', 1;
    END;

    IF NOT EXISTS (SELECT 1 FROM dbo.Producto WHERE producto_id = @producto_efectivo)
        THROW 50010, N'El producto indicado no existe.', 1;

    /* ---------------- RESULTSET 1: ficha del producto ---------------- */
    SELECT
        p.producto_id,
        p.sku,
        p.nombre,
        p.descripcion,
        p.requisitos,
        p.marca_id,
        m.nombre                AS marca,
        p.categoria_id,
        c.nombre                AS categoria,
        p.tipo_producto_id,
        tp.nombre               AS tipo_producto,
        tp.es_simulado,
        tp.requiere_codigo,
        p.juego_id,
        j.titulo                AS juego,
        p.plataforma_id,
        pla.nombre              AS plataforma,
        p.region_id,
        reg.codigo              AS region,
        p.precio_actual,
        p.precio_anterior,
        p.costo_actual,
        p.destacado,
        p.activo,
        p.fecha_creacion,
        inv.existencia,
        inv.stock_minimo,
        ISNULL(rs.calificacion_promedio, CAST(0 AS DECIMAL(3,2))) AS calificacion_promedio,
        ISNULL(rs.total_resenas, 0)                               AS total_resenas,
        img.url                 AS imagen_principal,
        CAST(CASE WHEN p.precio_anterior IS NOT NULL AND p.precio_anterior > p.precio_actual
                  THEN 1 ELSE 0 END AS BIT)                       AS en_oferta,
        CAST(CASE WHEN p.precio_anterior IS NOT NULL AND p.precio_anterior > p.precio_actual
                  THEN (100 * (p.precio_anterior - p.precio_actual)) / p.precio_anterior
                  ELSE 0 END AS DECIMAL(5,2))                     AS descuento_pct
    FROM dbo.Producto AS p
    INNER JOIN dbo.Marca            AS m   ON m.marca_id          = p.marca_id
    INNER JOIN dbo.Categoria        AS c   ON c.categoria_id      = p.categoria_id
    INNER JOIN dbo.TipoProducto     AS tp  ON tp.tipo_producto_id = p.tipo_producto_id
    INNER JOIN dbo.Plataforma       AS pla ON pla.plataforma_id   = p.plataforma_id
    INNER JOIN dbo.RegionActivacion AS reg ON reg.region_id       = p.region_id
    INNER JOIN dbo.Inventario       AS inv ON inv.producto_id     = p.producto_id
    LEFT JOIN dbo.Juego             AS j   ON j.juego_id          = p.juego_id
    LEFT JOIN
    (
        SELECT producto_id,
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
    WHERE p.producto_id = @producto_efectivo;

    /* ---------------- RESULTSET 2: reseñas del producto ---------------- */
    SELECT r.resena_id,
           r.producto_id,
           r.cliente_id,
           cl.nombre_completo AS autor,
           r.calificacion,
           r.comentario,
           r.fecha
    FROM dbo.Resena AS r
    INNER JOIN dbo.Cliente AS cl ON cl.cliente_id = r.cliente_id
    WHERE r.producto_id = @producto_efectivo
    ORDER BY r.fecha DESC, r.resena_id DESC;

    /* ---------------- RESULTSET 3: 4 productos relacionados ---------------- */
    SELECT TOP (4)
        p.producto_id,
        p.sku,
        p.nombre,
        m.nombre            AS marca,
        c.nombre            AS categoria,
        tp.nombre           AS tipo_producto,
        tp.es_simulado,
        tp.requiere_codigo,
        pla.nombre          AS plataforma,
        reg.codigo          AS region,
        p.precio_actual,
        p.precio_anterior,
        p.destacado,
        inv.existencia,
        ISNULL(rs.calificacion_promedio, CAST(0 AS DECIMAL(3,2))) AS calificacion_promedio,
        ISNULL(rs.total_resenas, 0)                               AS total_resenas,
        img.url             AS imagen_principal
    FROM dbo.Producto AS p
    INNER JOIN dbo.Marca            AS m   ON m.marca_id          = p.marca_id
    INNER JOIN dbo.Categoria        AS c   ON c.categoria_id      = p.categoria_id
    INNER JOIN dbo.TipoProducto     AS tp  ON tp.tipo_producto_id = p.tipo_producto_id
    INNER JOIN dbo.Plataforma       AS pla ON pla.plataforma_id   = p.plataforma_id
    INNER JOIN dbo.RegionActivacion AS reg ON reg.region_id       = p.region_id
    INNER JOIN dbo.Inventario       AS inv ON inv.producto_id     = p.producto_id
    INNER JOIN dbo.Producto         AS base ON base.producto_id   = @producto_efectivo
    LEFT JOIN
    (
        SELECT producto_id,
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
    WHERE p.activo = 1
      AND p.producto_id <> base.producto_id
      AND (p.categoria_id = base.categoria_id OR p.marca_id = base.marca_id)
    ORDER BY CASE WHEN p.categoria_id = base.categoria_id THEN 0 ELSE 1 END,
             CASE WHEN p.marca_id = base.marca_id THEN 0 ELSE 1 END,
             p.destacado DESC,
             p.producto_id ASC;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_facetas_catalogo
--   Sin parámetros. Devuelve 6 RESULTSETS para construir los filtros del
--   catálogo (los 5 catálogos + el rango de precios vigente).
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_facetas_catalogo
AS
BEGIN
    SET NOCOUNT ON;

    /* 1) Marcas con productos activos */
    SELECT m.marca_id,
           m.nombre,
           CAST(COUNT(p.producto_id) AS INT) AS total_productos
    FROM dbo.Marca AS m
    INNER JOIN dbo.Producto AS p ON p.marca_id = m.marca_id AND p.activo = 1
    WHERE m.activo = 1
    GROUP BY m.marca_id, m.nombre
    ORDER BY m.nombre;

    /* 2) Categorías con productos activos */
    SELECT c.categoria_id,
           c.nombre,
           CAST(COUNT(p.producto_id) AS INT) AS total_productos
    FROM dbo.Categoria AS c
    INNER JOIN dbo.Producto AS p ON p.categoria_id = c.categoria_id AND p.activo = 1
    WHERE c.activo = 1
    GROUP BY c.categoria_id, c.nombre
    ORDER BY c.nombre;

    /* 3) Tipos de producto con productos activos */
    SELECT tp.tipo_producto_id,
           tp.nombre,
           tp.es_simulado,
           tp.requiere_codigo,
           CAST(COUNT(p.producto_id) AS INT) AS total_productos
    FROM dbo.TipoProducto AS tp
    INNER JOIN dbo.Producto AS p ON p.tipo_producto_id = tp.tipo_producto_id AND p.activo = 1
    WHERE tp.activo = 1
    GROUP BY tp.tipo_producto_id, tp.nombre, tp.es_simulado, tp.requiere_codigo
    ORDER BY tp.nombre;

    /* 4) Plataformas con productos activos */
    SELECT pla.plataforma_id,
           pla.nombre,
           CAST(COUNT(p.producto_id) AS INT) AS total_productos
    FROM dbo.Plataforma AS pla
    INNER JOIN dbo.Producto AS p ON p.plataforma_id = pla.plataforma_id AND p.activo = 1
    WHERE pla.activo = 1
    GROUP BY pla.plataforma_id, pla.nombre
    ORDER BY pla.nombre;

    /* 5) Regiones de activación con productos activos */
    SELECT reg.region_id,
           reg.codigo,
           reg.descripcion,
           CAST(COUNT(p.producto_id) AS INT) AS total_productos
    FROM dbo.RegionActivacion AS reg
    INNER JOIN dbo.Producto AS p ON p.region_id = reg.region_id AND p.activo = 1
    WHERE reg.activo = 1
    GROUP BY reg.region_id, reg.codigo, reg.descripcion
    ORDER BY reg.codigo;

    /* 6) Rango de precios del catálogo activo (para los inputs del frontend) */
    SELECT ISNULL(MIN(precio_actual), CAST(0 AS DECIMAL(12,2))) AS precio_min,
           ISNULL(MAX(precio_actual), CAST(0 AS DECIMAL(12,2))) AS precio_max,
           CAST(COUNT(*) AS INT)                                AS total_productos
    FROM dbo.Producto
    WHERE activo = 1;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_listar_zonas_envio
--   Catálogo de zonas de envío activas con su tarifa (DIGITAL = ₡0).
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_listar_zonas_envio
AS
BEGIN
    SET NOCOUNT ON;

    SELECT zona_id,
           codigo,
           nombre,
           tarifa,
           activo
    FROM dbo.ZonaEnvio
    WHERE activo = 1
    ORDER BY tarifa ASC, zona_id ASC;
END;
GO
/* ============================================================================
   BLOQUE 5 · CARRITO, PROMOCIONES Y ENVÍO
   ----------------------------------------------------------------------------
   Reglas del contrato (§4):
     * 1 carrito por cliente (UQ_Carrito_cliente) y 1 línea por producto
       (UQ_DetalleCarrito_carrito_producto): agregar el mismo producto SUMA
       cantidades en la misma línea.
     * UNA sola promoción por carrito/pedido: aplicar otra REEMPLAZA la anterior
       y @codigo = NULL la quita (nunca se acumulan).
     * El envío se calcula SIEMPRE con la tarifa vigente de dbo.ZonaEnvio; con
       el carrito vacío el envío es 0.
     * El descuento nunca supera el subtotal (no hay totales negativos).
============================================================================ */

-- ----------------------------------------------------------------------------
-- dbo.sp_carrito_obtener
--   @cliente_id INT
--   RESULTSET 1: líneas del carrito (precio vigente + datos del producto).
--   RESULTSET 2: resumen (subtotal, descuento, envío, total y promo aplicada).
--   Si el cliente no tiene carrito se crea (defensivo) dentro de la transacción.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_carrito_obtener
    @cliente_id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @carrito_id   INT;
    DECLARE @zona_id      INT;
    DECLARE @promocion_id INT;
    DECLARE @subtotal     DECIMAL(12,2) = 0;
    DECLARE @descuento    DECIMAL(12,2) = 0;
    DECLARE @envio        DECIMAL(12,2) = 0;
    DECLARE @lineas_count INT = 0;

    IF @cliente_id IS NULL OR @cliente_id <= 0
        THROW 50009, N'@cliente_id es obligatorio (entero > 0).', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Cliente WHERE cliente_id = @cliente_id)
        THROW 50004, N'El cliente indicado no existe.', 1;

    SELECT @carrito_id   = carrito_id,
           @zona_id      = zona_envio_id,
           @promocion_id = promocion_id
    FROM dbo.Carrito
    WHERE cliente_id = @cliente_id;

    IF @carrito_id IS NULL
    BEGIN
        BEGIN TRY
            BEGIN TRAN;

            INSERT INTO dbo.Carrito (cliente_id, zona_envio_id, promocion_id, fecha_actualizacion)
            VALUES (@cliente_id, 1, NULL, SYSUTCDATETIME());

            SET @carrito_id = CAST(SCOPE_IDENTITY() AS INT);
            SET @zona_id = 1;

            COMMIT TRAN;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK TRAN;
            THROW;
        END CATCH
    END;

    -- ------------------------------ líneas ----------------------------------
    SELECT dc.detalle_carrito_id,
           dc.carrito_id,
           dc.producto_id,
           p.sku,
           p.nombre,
           m.nombre                 AS marca,
           c.nombre                 AS categoria,
           tp.nombre                AS tipo_producto,
           tp.es_simulado,
           tp.requiere_codigo,
           pla.nombre               AS plataforma,
           reg.codigo               AS region,
           p.precio_actual          AS precio_unitario,
           p.precio_anterior,
           dc.cantidad,
           CAST(dc.cantidad * p.precio_actual AS DECIMAL(12,2)) AS subtotal_linea,
           inv.existencia,
           inv.stock_minimo,
           p.activo                 AS producto_activo,
           CAST(CASE WHEN dc.cantidad <= inv.existencia THEN 1 ELSE 0 END AS BIT) AS stock_suficiente,
           img.url                  AS imagen_principal,
           dc.fecha_agregado
    FROM dbo.DetalleCarrito AS dc
    INNER JOIN dbo.Producto         AS p   ON p.producto_id       = dc.producto_id
    INNER JOIN dbo.Marca            AS m   ON m.marca_id          = p.marca_id
    INNER JOIN dbo.Categoria        AS c   ON c.categoria_id      = p.categoria_id
    INNER JOIN dbo.TipoProducto     AS tp  ON tp.tipo_producto_id = p.tipo_producto_id
    INNER JOIN dbo.Plataforma       AS pla ON pla.plataforma_id   = p.plataforma_id
    INNER JOIN dbo.RegionActivacion AS reg ON reg.region_id       = p.region_id
    INNER JOIN dbo.Inventario       AS inv ON inv.producto_id     = p.producto_id
    LEFT JOIN
    (
        SELECT producto_id, url
        FROM dbo.ImagenProducto
        WHERE orden = 1
    ) AS img ON img.producto_id = p.producto_id
    WHERE dc.carrito_id = @carrito_id
    ORDER BY dc.detalle_carrito_id;

    -- ------------------------------ resumen ---------------------------------
    SELECT @lineas_count = COUNT(*),
           @subtotal     = ISNULL(CAST(SUM(CAST(dc.cantidad * p.precio_actual AS DECIMAL(12,2))) AS DECIMAL(12,2)), 0)
    FROM dbo.DetalleCarrito AS dc
    INNER JOIN dbo.Producto AS p ON p.producto_id = dc.producto_id
    WHERE dc.carrito_id = @carrito_id;

    -- Tarifa de envío vigente (0 cuando el carrito está vacío)
    SELECT @envio = CAST(z.tarifa AS DECIMAL(12,2))
    FROM dbo.ZonaEnvio AS z
    WHERE z.zona_id = @zona_id;

    SET @envio = CASE WHEN @lineas_count = 0 THEN CAST(0 AS DECIMAL(12,2))
                      ELSE ISNULL(@envio, CAST(0 AS DECIMAL(12,2))) END;

    -- Descuento de la promoción aplicada (sólo si sigue vigente y activa)
    SELECT @descuento = CAST(CASE
                                WHEN pr.tipo_descuento = N'Porcentaje'
                                    THEN @subtotal * pr.valor / 100.0
                                ELSE pr.valor
                             END AS DECIMAL(12,2))
    FROM dbo.Promocion AS pr
    WHERE pr.promocion_id = @promocion_id
      AND pr.activo = 1
      AND SYSUTCDATETIME() BETWEEN pr.fecha_inicio AND pr.fecha_fin;

    SET @descuento = ISNULL(@descuento, CAST(0 AS DECIMAL(12,2)));

    -- Blindaje: el descuento nunca supera el subtotal (sin totales negativos)
    IF @descuento > @subtotal SET @descuento = @subtotal;
    IF @descuento < 0 SET @descuento = 0;

    SELECT c.carrito_id,
           c.cliente_id,
           c.zona_envio_id,
           z.codigo                    AS zona_codigo,
           z.nombre                    AS zona_nombre,
           @envio                      AS costo_envio,
           c.promocion_id,
           pr.codigo                   AS promo_codigo,
           pr.descripcion              AS promo_descripcion,
           pr.tipo_descuento           AS promo_tipo,
           pr.valor                    AS promo_valor,
           @lineas_count               AS total_lineas,
           ISNULL(SUM(dc.cantidad), 0) AS total_unidades,
           @subtotal                   AS subtotal,
           @descuento                  AS descuento,
           @envio                      AS envio,
           CAST(@subtotal - @descuento + @envio AS DECIMAL(12,2)) AS total,
           c.fecha_actualizacion
    FROM dbo.Carrito AS c
    INNER JOIN dbo.ZonaEnvio AS z ON z.zona_id = c.zona_envio_id
    LEFT JOIN dbo.Promocion AS pr ON pr.promocion_id = c.promocion_id
    LEFT JOIN dbo.DetalleCarrito AS dc ON dc.carrito_id = c.carrito_id
    WHERE c.carrito_id = @carrito_id
    GROUP BY c.carrito_id, c.cliente_id, c.zona_envio_id, z.codigo, z.nombre,
             c.promocion_id, pr.codigo, pr.descripcion, pr.tipo_descuento, pr.valor,
             c.fecha_actualizacion;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_carrito_agregar
--   @cliente_id INT, @producto_id INT, @cantidad INT
--   Valida producto ACTIVO y stock disponible: la cantidad TOTAL de la línea
--   no puede superar Inventario.existencia. Si la línea ya existe, SUMA.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_carrito_agregar
    @cliente_id  INT,
    @producto_id INT,
    @cantidad    INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @carrito_id      INT;
    DECLARE @existencia      INT;
    DECLARE @producto_activo BIT;
    DECLARE @en_carrito      INT = 0;
    DECLARE @total_linea     INT;

    IF @cliente_id IS NULL OR @cliente_id <= 0
        THROW 50009, N'@cliente_id es obligatorio (entero > 0).', 1;
    IF @producto_id IS NULL OR @producto_id <= 0
        THROW 50009, N'@producto_id es obligatorio (entero > 0).', 1;
    IF @cantidad IS NULL OR @cantidad <= 0
        THROW 50011, N'@cantidad debe ser un entero mayor que 0.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Cliente WHERE cliente_id = @cliente_id)
        THROW 50004, N'El cliente indicado no existe.', 1;

    SELECT @producto_activo = p.activo,
           @existencia      = i.existencia
    FROM dbo.Producto AS p
    LEFT JOIN dbo.Inventario AS i ON i.producto_id = p.producto_id
    WHERE p.producto_id = @producto_id;

    IF @producto_activo IS NULL
        THROW 50010, N'El producto indicado no existe.', 1;
    IF @producto_activo = 0
        THROW 50010, N'El producto está inactivo y no puede agregarse al carrito.', 1;
    IF @existencia IS NULL
        THROW 50033, N'El producto no tiene fila de inventario.', 1;

    BEGIN TRY
        BEGIN TRAN;

        SELECT @carrito_id = carrito_id
        FROM dbo.Carrito WITH (UPDLOCK, ROWLOCK)
        WHERE cliente_id = @cliente_id;

        IF @carrito_id IS NULL
        BEGIN
            INSERT INTO dbo.Carrito (cliente_id, zona_envio_id, promocion_id, fecha_actualizacion)
            VALUES (@cliente_id, 1, NULL, SYSUTCDATETIME());

            SET @carrito_id = CAST(SCOPE_IDENTITY() AS INT);
        END;

        SELECT @en_carrito = ISNULL(cantidad, 0)
        FROM dbo.DetalleCarrito WITH (UPDLOCK, ROWLOCK)
        WHERE carrito_id = @carrito_id
          AND producto_id = @producto_id;

        SET @total_linea = ISNULL(@en_carrito, 0) + @cantidad;

        IF @total_linea > @existencia
            THROW 50014, N'Stock insuficiente: la cantidad total en el carrito no puede superar la existencia disponible.', 1;

        IF EXISTS (SELECT 1 FROM dbo.DetalleCarrito
                   WHERE carrito_id = @carrito_id AND producto_id = @producto_id)
        BEGIN
            UPDATE dbo.DetalleCarrito
            SET cantidad = @total_linea
            WHERE carrito_id = @carrito_id
              AND producto_id = @producto_id;
        END
        ELSE
        BEGIN
            INSERT INTO dbo.DetalleCarrito (carrito_id, producto_id, cantidad, fecha_agregado)
            VALUES (@carrito_id, @producto_id, @total_linea, SYSUTCDATETIME());
        END;

        UPDATE dbo.Carrito
        SET fecha_actualizacion = SYSUTCDATETIME()
        WHERE carrito_id = @carrito_id;

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        IF ERROR_NUMBER() IN (2601, 2627)
            THROW 50014, N'La línea del carrito cambió mientras se actualizaba. Vuelva a intentar.', 1;
        THROW;
    END CATCH

    EXEC dbo.sp_carrito_obtener @cliente_id = @cliente_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_carrito_actualizar
--   @cliente_id INT, @producto_id INT, @cantidad INT
--   Si @cantidad = 0 (o negativo) ELIMINA la línea (contrato §4).
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_carrito_actualizar
    @cliente_id  INT,
    @producto_id INT,
    @cantidad    INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @carrito_id   INT;
    DECLARE @existencia   INT;
    DECLARE @existe_linea BIT = 0;

    IF @cliente_id IS NULL OR @cliente_id <= 0
        THROW 50009, N'@cliente_id es obligatorio (entero > 0).', 1;
    IF @producto_id IS NULL OR @producto_id <= 0
        THROW 50009, N'@producto_id es obligatorio (entero > 0).', 1;
    IF @cantidad IS NULL
        THROW 50011, N'@cantidad es obligatoria (0 elimina la línea).', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Cliente WHERE cliente_id = @cliente_id)
        THROW 50004, N'El cliente indicado no existe.', 1;

    SELECT @carrito_id = carrito_id FROM dbo.Carrito WHERE cliente_id = @cliente_id;
    IF @carrito_id IS NULL
        THROW 50009, N'El cliente no tiene carrito registrado. Use sp_carrito_agregar para crearlo.', 1;

    IF @cantidad > 0
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.Producto WHERE producto_id = @producto_id AND activo = 1)
            THROW 50010, N'El producto indicado no existe o está inactivo.', 1;

        SELECT @existencia = existencia
        FROM dbo.Inventario
        WHERE producto_id = @producto_id;

        IF @existencia IS NULL
            THROW 50033, N'El producto no tiene fila de inventario.', 1;
        IF @cantidad > @existencia
            THROW 50014, N'Stock insuficiente: la cantidad solicitada supera la existencia disponible.', 1;
    END;

    BEGIN TRY
        BEGIN TRAN;

        SELECT @existe_linea = CAST(CASE WHEN EXISTS (
                                    SELECT 1 FROM dbo.DetalleCarrito WITH (UPDLOCK, ROWLOCK)
                                    WHERE carrito_id = @carrito_id
                                      AND producto_id = @producto_id
                                ) THEN 1 ELSE 0 END AS BIT);

        IF @existe_linea = 1
        BEGIN
            IF @cantidad <= 0
            BEGIN
                DELETE FROM dbo.DetalleCarrito
                WHERE carrito_id = @carrito_id
                  AND producto_id = @producto_id;
            END
            ELSE
            BEGIN
                UPDATE dbo.DetalleCarrito
                SET cantidad = @cantidad
                WHERE carrito_id = @carrito_id
                  AND producto_id = @producto_id;
            END;
        END;

        UPDATE dbo.Carrito
        SET fecha_actualizacion = SYSUTCDATETIME()
        WHERE carrito_id = @carrito_id;

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH

    EXEC dbo.sp_carrito_obtener @cliente_id = @cliente_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_carrito_eliminar
--   @cliente_id INT, @producto_id INT
--   Idempotente: si la línea no existe no es un error (el carrito queda igual).
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_carrito_eliminar
    @cliente_id  INT,
    @producto_id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @carrito_id INT;

    IF @cliente_id IS NULL OR @cliente_id <= 0
        THROW 50009, N'@cliente_id es obligatorio (entero > 0).', 1;
    IF @producto_id IS NULL OR @producto_id <= 0
        THROW 50009, N'@producto_id es obligatorio (entero > 0).', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Cliente WHERE cliente_id = @cliente_id)
        THROW 50004, N'El cliente indicado no existe.', 1;

    SELECT @carrito_id = carrito_id FROM dbo.Carrito WHERE cliente_id = @cliente_id;
    IF @carrito_id IS NULL
    BEGIN
        -- Sin carrito no hay nada que eliminar: se devuelve el estado actual.
        EXEC dbo.sp_carrito_obtener @cliente_id = @cliente_id;
        RETURN;
    END;

    BEGIN TRY
        BEGIN TRAN;

        DELETE FROM dbo.DetalleCarrito
        WHERE carrito_id = @carrito_id
          AND producto_id = @producto_id;

        UPDATE dbo.Carrito
        SET fecha_actualizacion = SYSUTCDATETIME()
        WHERE carrito_id = @carrito_id;

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH

    EXEC dbo.sp_carrito_obtener @cliente_id = @cliente_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_carrito_zona_envio
--   @cliente_id INT, @zona_envio_id INT — fija la zona de envío del carrito.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_carrito_zona_envio
    @cliente_id    INT,
    @zona_envio_id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @carrito_id INT;

    IF @cliente_id IS NULL OR @cliente_id <= 0
        THROW 50009, N'@cliente_id es obligatorio (entero > 0).', 1;
    IF @zona_envio_id IS NULL OR @zona_envio_id <= 0
        THROW 50009, N'@zona_envio_id es obligatorio (entero > 0).', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Cliente WHERE cliente_id = @cliente_id)
        THROW 50004, N'El cliente indicado no existe.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.ZonaEnvio WHERE zona_id = @zona_envio_id AND activo = 1)
        THROW 50006, N'La zona de envío indicada no existe o está inactiva.', 1;

    BEGIN TRY
        BEGIN TRAN;

        SELECT @carrito_id = carrito_id
        FROM dbo.Carrito WITH (UPDLOCK, ROWLOCK)
        WHERE cliente_id = @cliente_id;

        IF @carrito_id IS NULL
        BEGIN
            INSERT INTO dbo.Carrito (cliente_id, zona_envio_id, promocion_id, fecha_actualizacion)
            VALUES (@cliente_id, @zona_envio_id, NULL, SYSUTCDATETIME());

            SET @carrito_id = CAST(SCOPE_IDENTITY() AS INT);
        END
        ELSE
        BEGIN
            UPDATE dbo.Carrito
            SET zona_envio_id       = @zona_envio_id,
                fecha_actualizacion = SYSUTCDATETIME()
            WHERE carrito_id = @carrito_id;
        END;

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH

    EXEC dbo.sp_carrito_obtener @cliente_id = @cliente_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_validar_promocion
--   @codigo NVARCHAR(40), @subtotal DECIMAL(12,2) = NULL
--   Valida existencia, activo = 1 y vigencia (SYSUTCDATETIME() BETWEEN
--   fecha_inicio AND fecha_fin). Devuelve la promoción y el descuento
--   calculado, que NUNCA es mayor que el subtotal informado.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_validar_promocion
    @codigo   NVARCHAR(40),
    @subtotal DECIMAL(12,2) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @codigo_norm NVARCHAR(40) = NULLIF(LTRIM(RTRIM(ISNULL(@codigo, N''))), N'');
    DECLARE @base         DECIMAL(12,2) = ISNULL(@subtotal, CAST(0 AS DECIMAL(12,2)));
    DECLARE @descuento    DECIMAL(12,2) = 0;

    IF @codigo_norm IS NULL
        THROW 50009, N'El código de promoción es obligatorio.', 1;
    IF @base < 0
        THROW 50056, N'El subtotal no puede ser negativo.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Promocion WHERE codigo = @codigo_norm)
        THROW 50008, N'La promoción indicada no existe.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Promocion WHERE codigo = @codigo_norm AND activo = 1)
        THROW 50008, N'La promoción indicada está inactiva.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Promocion
                   WHERE codigo = @codigo_norm
                     AND activo = 1
                     AND SYSUTCDATETIME() BETWEEN fecha_inicio AND fecha_fin)
        THROW 50008, N'La promoción indicada está fuera de su ventana de vigencia.', 1;

    SELECT @descuento = CAST(CASE
                                WHEN pr.tipo_descuento = N'Porcentaje'
                                    THEN @base * pr.valor / 100.0
                                ELSE pr.valor
                             END AS DECIMAL(12,2))
    FROM dbo.Promocion AS pr
    WHERE pr.codigo = @codigo_norm
      AND pr.activo = 1
      AND SYSUTCDATETIME() BETWEEN pr.fecha_inicio AND pr.fecha_fin;

    SET @descuento = ISNULL(@descuento, CAST(0 AS DECIMAL(12,2)));

    -- Blindaje financiero: 0 <= descuento <= subtotal
    IF @descuento > @base SET @descuento = @base;
    IF @descuento < 0 SET @descuento = 0;

    SELECT pr.promocion_id,
           pr.codigo,
           pr.descripcion,
           pr.tipo_descuento,
           pr.valor,
           pr.fecha_inicio,
           pr.fecha_fin,
           pr.activo,
           CAST(1 AS BIT) AS es_valida,
           @base          AS subtotal,
           @descuento     AS descuento,
           CAST(@base - @descuento AS DECIMAL(12,2)) AS total_con_descuento
    FROM dbo.Promocion AS pr
    WHERE pr.codigo = @codigo_norm;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_carrito_aplicar_promocion
--   @cliente_id INT, @codigo NVARCHAR(40) = NULL
--   Regla explícita del contrato: 1 sola promoción por carrito. Aplicar una
--   nueva REEMPLAZA la anterior; @codigo = NULL (o vacío) la QUITA.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_carrito_aplicar_promocion
    @cliente_id INT,
    @codigo     NVARCHAR(40) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @codigo_norm  NVARCHAR(40) = NULLIF(LTRIM(RTRIM(ISNULL(@codigo, N''))), N'');
    DECLARE @carrito_id   INT;
    DECLARE @promocion_id INT = NULL;

    IF @cliente_id IS NULL OR @cliente_id <= 0
        THROW 50009, N'@cliente_id es obligatorio (entero > 0).', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Cliente WHERE cliente_id = @cliente_id)
        THROW 50004, N'El cliente indicado no existe.', 1;

    IF @codigo_norm IS NOT NULL
    BEGIN
        SELECT @promocion_id = promocion_id
        FROM dbo.Promocion
        WHERE codigo = @codigo_norm
          AND activo = 1
          AND SYSUTCDATETIME() BETWEEN fecha_inicio AND fecha_fin;

        IF @promocion_id IS NULL
            THROW 50008, N'La promoción no existe, está inactiva o fuera de vigencia. Use sp_validar_promocion para el detalle.', 1;
    END;

    BEGIN TRY
        BEGIN TRAN;

        SELECT @carrito_id = carrito_id
        FROM dbo.Carrito WITH (UPDLOCK, ROWLOCK)
        WHERE cliente_id = @cliente_id;

        IF @carrito_id IS NULL
        BEGIN
            INSERT INTO dbo.Carrito (cliente_id, zona_envio_id, promocion_id, fecha_actualizacion)
            VALUES (@cliente_id, 1, @promocion_id, SYSUTCDATETIME());

            SET @carrito_id = CAST(SCOPE_IDENTITY() AS INT);
        END
        ELSE
        BEGIN
            -- Reemplazo atómico: se pisa la promoción anterior (1 por carrito).
            UPDATE dbo.Carrito
            SET promocion_id        = @promocion_id,
                fecha_actualizacion = SYSUTCDATETIME()
            WHERE carrito_id = @carrito_id;
        END;

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH

    EXEC dbo.sp_carrito_obtener @cliente_id = @cliente_id;
END;
GO
/* ============================================================================
   BLOQUE 6 · TRANSACCIONES CRÍTICAS DE COMPRA, ESTADOS, CANCELACIÓN,
              INVENTARIO Y RESEÑAS
   ----------------------------------------------------------------------------
   Todas estas rutinas siguen el mismo patrón obligatorio:
      SET XACT_ABORT ON;
      BEGIN TRY
          BEGIN TRAN;
              ... (validaciones + escrituras atómicas) ...
          COMMIT TRAN;
      END TRY
      BEGIN CATCH
          IF @@TRANCOUNT > 0 ROLLBACK TRAN;
          THROW;
      END CATCH
   Nunca se deja una transacción abierta ni se silencia un error: el THROW sin
   argumentos re-lanza el error original sin perder número ni mensaje.

   OJO (índice filtrado): dbo.CodigoDigital tiene el índice filtrado
   IX_CodigoDigital_Disponible (WHERE estado = N'Disponible'). SQL Server exige
   ciertos SET en TIEMPO DE EJECUCIÓN para poder modificar una tabla con índice
   filtrado; por eso los SPs que tocan CodigoDigital fijan explícitamente
   ARITHABORT ON / ANSI_WARNINGS ON / NUMERIC_ROUNDABORT OFF /
   CONCAT_NULL_YIELDS_NULL ON (ANSI_NULLS y QUOTED_IDENTIFIER quedan capturados
   como ON al crear el módulo). Así funciona aunque el driver abra la conexión
   con ARITHABORT OFF (default de ODBC).
============================================================================ */

-- ----------------------------------------------------------------------------
-- dbo.sp_confirmar_pedido  —— SP MÁS CRÍTICO DEL PROYECTO
--
--   @cliente_id INT, @direccion_id INT = NULL, @zona_envio_id INT = NULL,
--   @metodo_pago_id INT = 1, @codigo_promocion NVARCHAR(40) = NULL,
--   @usuario_id INT = NULL, @delay_segundos INT = 0,
--   @nuevo_pedido_id INT OUTPUT
--
--   FLUJO ATÓMICO (todo o nada):
--     1. Valida cliente / carrito no vacío / dirección / zona / método de pago.
--     2. Fija SESSION_CONTEXT(N'usuario_id') (lo leen los triggers de auditoría).
--     3. Bloquea dbo.Inventario WITH (UPDLOCK, ROWLOCK) en ORDEN ASCENDENTE de
--        producto_id: el orden es determinista y común a todas las sesiones, así
--        que dos compras concurrentes que tocan los mismos productos piden los
--        locks en el mismo orden y NO pueden formar un ciclo (antideadlock).
--     4. Si @delay_segundos > 0 espera con WAITFOR DELAY (prueba de concurrencia
--        de sql/07_prueba_concurrencia_sesiones.sql). El DELAY se construye con
--        DATEADD(SECOND, @delay_segundos, CAST('00:00:00' AS TIME)) — jamás
--        concatenando texto: CERO SQL dinámico.
--     5. Valida existencia de TODAS las líneas y disponibilidad de
--        CodigoDigital de las líneas que requieren código, ANTES de escribir.
--     6. Prorratea el descuento POR UNIDAD al céntimo (regla financiera §1.3).
--        Clave: subtotal_linea = cantidad * (precio - desc_unitario) no pierde
--        precisión (ambos factores ya son DECIMAL(12,2)), por lo que
--        SUM(subtotal_linea) = SUM(cantidad*precio) - SUM(cantidad*desc_unit)
--        = Pedido.subtotal - Pedido.descuento_total EXACTO y sin negativos.
--     7. Pedido (Confirmado) + DetallePedido (precios/costos históricos),
--        descuenta Inventario e inserta MovimientoInventario (Salida, signo -1).
--     8. Reserva CodigoDigital con un CURSOR LOCAL FAST_FORWARD (sólo las líneas
--        que requieren código) usando
--            UPDATE TOP (@cantidad) cd ... FROM dbo.CodigoDigital AS cd
--            WITH (UPDLOCK, READPAST) WHERE estado = N'Disponible'
--        forma idiomática y 100 % segura ante concurrencia en SQL Server:
--        READPAST salta las filas ya bloqueadas por otra transacción y UPDLOCK
--        las reserva para ésta hasta el COMMIT/ROLLBACK.
--     9. PagoSimulado (Aprobado), Envio, HistorialEstadoPedido (Pendiente →
--        Confirmado), limpia DetalleCarrito y Carrito.promocion_id.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_confirmar_pedido
    @cliente_id       INT,
    @direccion_id     INT = NULL,
    @zona_envio_id    INT = NULL,
    @metodo_pago_id   INT = 1,
    @codigo_promocion NVARCHAR(40) = NULL,
    @usuario_id       INT = NULL,
    @delay_segundos   INT = 0,
    @nuevo_pedido_id  INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET ARITHABORT ON;
    SET ANSI_WARNINGS ON;
    SET NUMERIC_ROUNDABORT OFF;
    SET CONCAT_NULL_YIELDS_NULL ON;

    /* ----------------------------- variables ------------------------------- */
    DECLARE @carrito_id       INT;
    DECLARE @zona_carrito     INT;
    DECLARE @promo_carrito    INT;
    DECLARE @zona_efectiva    INT;
    DECLARE @zona_codigo      NVARCHAR(20);
    DECLARE @tarifa           DECIMAL(12,2) = 0;
    DECLARE @usuario_efectivo INT;
    DECLARE @promocion_id     INT = NULL;
    DECLARE @promo_tipo       NVARCHAR(20);
    DECLARE @promo_valor      DECIMAL(12,2);
    DECLARE @codigo_norm      NVARCHAR(40) = NULLIF(LTRIM(RTRIM(ISNULL(@codigo_promocion, N''))), N'');
    DECLARE @subtotal         DECIMAL(12,2) = 0;
    DECLARE @subtotal_cents   BIGINT = 0;
    DECLARE @descuento_total  DECIMAL(12,2) = 0;
    DECLARE @descuento_cents  BIGINT = 0;
    DECLARE @usado_cents      BIGINT = 0;
    DECLARE @restante_cents   BIGINT = 0;
    DECLARE @limite_cents     BIGINT = 1000000000;  -- techo de seguridad (₡10.000.000)
    DECLARE @total            DECIMAL(12,2) = 0;
    DECLARE @lineas_count     INT = 0;
    DECLARE @pid              INT;
    DECLARE @pid_sel          INT;
    DECLARE @q_sel            INT;
    DECLARE @existencia       INT;
    DECLARE @faltantes        INT;
    DECLARE @tipo_entrega     NVARCHAR(20);
    DECLARE @codigo_seguim    NVARCHAR(60);
    DECLARE @referencia_pago  NVARCHAR(80);
    DECLARE @estado_anterior  NVARCHAR(20) = N'Pendiente';
    DECLARE @espera CHAR(8);
    DECLARE @guard            INT = 0;
    DECLARE @ultimo_pid       INT = 0;

    /* líneas del pedido (instantánea de precio/costo VIGENTES) */
    DECLARE @lineas TABLE
    (
        producto_id        INT NOT NULL PRIMARY KEY,
        cantidad           INT NOT NULL,
        precio_unitario    DECIMAL(12,2) NOT NULL,
        costo_unitario     DECIMAL(12,2) NOT NULL,
        requiere_codigo    BIT NOT NULL,
        existencia         INT NULL,
        precio_cents       BIGINT NOT NULL DEFAULT (0),
        base_cents         BIGINT NOT NULL DEFAULT (0),
        resto              BIGINT NOT NULL DEFAULT (0),
        descuento_unitario DECIMAL(12,2) NOT NULL DEFAULT (0)
    );

    /* --------------------- validaciones previas (sin locks) ---------------- */
    IF @cliente_id IS NULL OR @cliente_id <= 0
        THROW 50009, N'@cliente_id es obligatorio (entero > 0).', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Cliente WHERE cliente_id = @cliente_id AND activo = 1)
        THROW 50004, N'El cliente indicado no existe o está inactivo.', 1;

    IF @metodo_pago_id IS NULL OR @metodo_pago_id <= 0
        THROW 50009, N'@metodo_pago_id es obligatorio (entero > 0).', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.MetodoPago WHERE metodo_pago_id = @metodo_pago_id AND activo = 1)
        THROW 50007, N'El método de pago indicado no existe o está inactivo.', 1;

    IF @delay_segundos IS NOT NULL AND (@delay_segundos < 0 OR @delay_segundos > 120)
        THROW 50009, N'@delay_segundos debe estar entre 0 y 120 segundos.', 1;

    SELECT @usuario_efectivo = COALESCE(@usuario_id, c.usuario_id)
    FROM dbo.Cliente AS c
    WHERE c.cliente_id = @cliente_id;

    IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE usuario_id = @usuario_efectivo)
        THROW 50060, N'El usuario que confirma el pedido no existe.', 1;

    SELECT @carrito_id     = carrito_id,
           @zona_carrito   = zona_envio_id,
           @promo_carrito  = promocion_id
    FROM dbo.Carrito
    WHERE cliente_id = @cliente_id;

    IF @carrito_id IS NULL
        THROW 50003, N'El cliente no tiene carrito registrado: no hay nada que confirmar.', 1;

    SELECT @lineas_count = COUNT(*) FROM dbo.DetalleCarrito WHERE carrito_id = @carrito_id;
    IF @lineas_count = 0
        THROW 50003, N'El carrito está vacío: agregue productos antes de confirmar el pedido.', 1;

    SET @zona_efectiva = COALESCE(NULLIF(@zona_envio_id, 0), @zona_carrito);

    SELECT @zona_codigo = z.codigo,
           @tarifa      = CAST(z.tarifa AS DECIMAL(12,2))
    FROM dbo.ZonaEnvio AS z
    WHERE z.zona_id = @zona_efectiva
      AND z.activo = 1;

    IF @zona_codigo IS NULL
        THROW 50006, N'La zona de envío indicada no existe o está inactiva.', 1;

    IF @direccion_id IS NOT NULL
    BEGIN
        IF @direccion_id <= 0
            THROW 50009, N'@direccion_id debe ser un entero > 0.', 1;

        IF NOT EXISTS (SELECT 1
                       FROM dbo.Direccion
                       WHERE direccion_id = @direccion_id
                         AND cliente_id = @cliente_id
                         AND activo = 1)
            THROW 50005, N'La dirección indicada no existe, está inactiva o no pertenece al cliente.', 1;
    END
    ELSE IF @zona_codigo <> N'DIGITAL'
    BEGIN
        THROW 50005, N'La entrega física simulada requiere una dirección de envío del cliente.', 1;
    END;

    SET @tipo_entrega = CASE WHEN @zona_codigo = N'DIGITAL' THEN N'Digital' ELSE N'FisicoSimulado' END;

    /* promoción: el código explícito manda; si no, la que ya tenía el carrito */
    IF @codigo_norm IS NOT NULL
    BEGIN
        SELECT @promocion_id = pr.promocion_id,
               @promo_tipo   = pr.tipo_descuento,
               @promo_valor  = pr.valor
        FROM dbo.Promocion AS pr
        WHERE pr.codigo = @codigo_norm
          AND pr.activo = 1
          AND SYSUTCDATETIME() BETWEEN pr.fecha_inicio AND pr.fecha_fin;

        IF @promocion_id IS NULL
            THROW 50008, N'La promoción indicada no existe, está inactiva o fuera de vigencia.', 1;
    END
    ELSE IF @promo_carrito IS NOT NULL
    BEGIN
        SELECT @promocion_id = pr.promocion_id,
               @promo_tipo   = pr.tipo_descuento,
               @promo_valor  = pr.valor
        FROM dbo.Promocion AS pr
        WHERE pr.promocion_id = @promo_carrito
          AND pr.activo = 1
          AND SYSUTCDATETIME() BETWEEN pr.fecha_inicio AND pr.fecha_fin;
    END;

    /* =========================== TRANSACCIÓN ============================== */
    BEGIN TRY
        BEGIN TRAN;

        /* 1) SESSION_CONTEXT para los triggers de auditoría ----------------- */
        EXEC sys.sp_set_session_context @key = N'usuario_id', @value = @usuario_efectivo;

        /* 2) Instantánea de las líneas (precio y costo VIGENTES) ----------- */
        INSERT INTO @lineas (producto_id, cantidad, precio_unitario, costo_unitario, requiere_codigo)
        SELECT dc.producto_id,
               dc.cantidad,
               p.precio_actual,
               p.costo_actual,
               tp.requiere_codigo
        FROM dbo.DetalleCarrito AS dc
        INNER JOIN dbo.Producto     AS p  ON p.producto_id       = dc.producto_id
        INNER JOIN dbo.TipoProducto AS tp ON tp.tipo_producto_id = p.tipo_producto_id
        WHERE dc.carrito_id = @carrito_id;

        IF NOT EXISTS (SELECT 1 FROM @lineas)
            THROW 50003, N'El carrito está vacío: no hay líneas para confirmar.', 1;

        IF EXISTS (SELECT 1
                   FROM dbo.DetalleCarrito AS dc
                   INNER JOIN dbo.Producto AS p ON p.producto_id = dc.producto_id
                   WHERE dc.carrito_id = @carrito_id
                     AND p.activo = 0)
            THROW 50010, N'El carrito contiene un producto inactivo. Retírelo antes de confirmar el pedido.', 1;

        /* 3) Bloqueo de inventario EN ORDEN ASCENDENTE de producto_id -------
              Se recorre la lista ordenada y se toma UPDLOCK+ROWLOCK fila por
              fila: el orden idéntico en todas las sesiones elimina la
              posibilidad de interbloqueo (deadlock) por orden de adquisición. */
        SET @ultimo_pid = 0;

        WHILE 1 = 1
        BEGIN
            SET @pid = NULL;

            SELECT @pid = MIN(l.producto_id)
            FROM @lineas AS l
            WHERE l.producto_id > @ultimo_pid;

            IF @pid IS NULL BREAK;

            SET @existencia = NULL;

            SELECT @existencia = inv.existencia
            FROM dbo.Inventario AS inv WITH (UPDLOCK, ROWLOCK)
            WHERE inv.producto_id = @pid;

            IF @existencia IS NULL
                THROW 50033, N'Un producto del carrito no tiene fila de inventario.', 1;

            UPDATE @lineas
            SET existencia = @existencia
            WHERE producto_id = @pid;

            SET @ultimo_pid = @pid;
        END;

        /* 4) Espera controlada (demostración de concurrencia) -------------- */
        IF ISNULL(@delay_segundos, 0) > 0
        BEGIN
            SET @espera = CONVERT(CHAR(8), DATEADD(SECOND, @delay_segundos, CAST('00:00:00' AS TIME(0))), 108);
            WAITFOR DELAY @espera;
        END;

        /* 5) Stock de TODAS las líneas ANTES de descontar ------------------ */
        SET @faltantes = NULL;

        SELECT TOP (1) @faltantes = l.cantidad - l.existencia
        FROM @lineas AS l
        WHERE l.cantidad > l.existencia
        ORDER BY l.producto_id;

        IF @faltantes IS NOT NULL
            THROW 50001, N'Stock insuficiente para completar el pedido.', 1;

        /* 5b) Códigos digitales disponibles (antes de escribir) -------------
              UPDLOCK + HOLDLOCK serializa el rango de claves Disponibles del
              producto hasta el COMMIT: dos pedidos concurrentes no pueden
              contar las mismas claves y sobrevender.                        */
        IF EXISTS
        (
            SELECT 1
            FROM @lineas AS l
            WHERE l.requiere_codigo = 1
              AND l.cantidad >
                  (
                      SELECT COUNT(*)
                      FROM dbo.CodigoDigital AS cd WITH (UPDLOCK, HOLDLOCK)
                      WHERE cd.producto_id = l.producto_id
                        AND cd.estado = N'Disponible'
                  )
        )
            THROW 50002, N'No hay suficientes códigos digitales disponibles.', 1;

        /* 6) Totales y prorrateo EXACTO del descuento por unidad ------------
              Se trabaja en CENTAVOS ENTEROS con BIGINT (aritmética exacta, sin
              divisiones DECIMAL de escala impredecible). Como S = subtotal_cents
              y por construcción precio_cents_i <= S y D <= S, el producto
              D * precio_cents_i <= S^2 se mantiene dentro de BIGINT en todo el
              rango comercial razonable (se valida con @limite_cents).          */
        SELECT @subtotal = CAST(ISNULL(SUM(CAST(l.cantidad * l.precio_unitario AS DECIMAL(12,2))), 0) AS DECIMAL(12,2))
        FROM @lineas AS l;

        SET @subtotal_cents = CAST(ROUND(@subtotal * 100.0, 0) AS BIGINT);
        IF @subtotal_cents < 0 SET @subtotal_cents = 0;

        IF @subtotal_cents > @limite_cents
            THROW 50057, N'El importe del pedido excede el límite soportado por el cálculo financiero (₡10.000.000).', 1;

        /* descuento objetivo en centavos: nunca mayor que el subtotal */
        IF @promocion_id IS NOT NULL AND @subtotal_cents > 0
        BEGIN
            IF @promo_tipo = N'Porcentaje'
                SET @descuento_cents = CAST(FLOOR(CAST(@subtotal_cents AS DECIMAL(19,4)) * @promo_valor / 100.0) AS BIGINT);
            ELSE
                SET @descuento_cents = CAST(ROUND(@promo_valor * 100.0, 0) AS BIGINT);
        END
        ELSE
        BEGIN
            SET @descuento_cents = 0;
        END;

        IF @descuento_cents > @subtotal_cents SET @descuento_cents = @subtotal_cents;
        IF @descuento_cents < 0 SET @descuento_cents = 0;

        /* 6a) Centavos de cada precio unitario (precio_unitario es DECIMAL(12,2),
               así que *100 es siempre un entero exacto).                      */
        UPDATE @lineas
        SET precio_cents = CAST(ROUND(precio_unitario * 100.0, 0) AS BIGINT);

        /* 6b) Reparto proporcional al precio unitario, con división ENTERA
               exacta: base_cents_i = (D * precio_cents_i) DIV S  y
               resto_i = (D * precio_cents_i) - base_cents_i * S.
               El resto (no la fracción) sirve para ordenar el reparto de los
               centavos sobrantes: todos los denominadores son S, comparables. */
        UPDATE @lineas
        SET base_cents = CASE WHEN @subtotal_cents > 0 AND @descuento_cents > 0
                              THEN (@descuento_cents * precio_cents) / @subtotal_cents
                              ELSE 0
                         END,
            resto = CASE WHEN @subtotal_cents > 0 AND @descuento_cents > 0
                         THEN (@descuento_cents * precio_cents)
                              - ((@descuento_cents * precio_cents) / @subtotal_cents) * @subtotal_cents
                         ELSE 0
                    END;

        UPDATE @lineas
        SET descuento_unitario = CAST(base_cents AS DECIMAL(19,2)) / 100.0;

        /* 6c) Reparto del remanente de centavos (método del mayor resto).
               Sólo se incrementa una línea mientras su descuento unitario siga
               siendo MENOR que su precio unitario, de modo que
               subtotal_linea = cantidad * (precio - descuento) nunca sea negativo.
               El remanente se consume en múltiplos de la cantidad de la línea. */
        SELECT @usado_cents = ISNULL(SUM(l.cantidad * CAST(ROUND(l.descuento_unitario * 100.0, 0) AS BIGINT)), 0)
        FROM @lineas AS l;

        SET @restante_cents = @descuento_cents - @usado_cents;
        SET @guard = 0;

        WHILE @restante_cents > 0 AND @guard < 1000
        BEGIN
            SET @guard += 1;
            SET @pid_sel = NULL;
            SET @q_sel = NULL;

            SELECT TOP (1) @pid_sel = l.producto_id,
                           @q_sel   = l.cantidad
            FROM @lineas AS l
            WHERE l.cantidad <= @restante_cents
              AND CAST(ROUND(l.descuento_unitario * 100.0, 0) AS BIGINT) < l.precio_cents
            ORDER BY l.resto DESC, l.cantidad ASC, l.producto_id ASC;

            IF @pid_sel IS NULL BREAK;

            UPDATE @lineas
            SET descuento_unitario = descuento_unitario + 0.01,
                resto              = resto - 1
            WHERE producto_id = @pid_sel;

            SET @restante_cents -= @q_sel;
        END;

        /* 6d) Totales DEFINITIVOS derivados de los descuentos POR UNIDAD:
               Pedido.descuento_total = SUM(cantidad * descuento_unitario) y
               SUM(subtotal_linea)   = subtotal - descuento_total  (al céntimo),
               porque subtotal_linea = CAST(cantidad*(precio-desc) AS DECIMAL(12,2))
               y cantidad*(precio-desc) no pierde precisión al tener ambos
               factores 2 decimales.                                           */
        SELECT @descuento_total = CAST(ISNULL(SUM(CAST(l.cantidad * l.descuento_unitario AS DECIMAL(12,2))), 0) AS DECIMAL(12,2))
        FROM @lineas AS l;

        IF @descuento_total > @subtotal SET @descuento_total = @subtotal;
        IF @descuento_total < 0 SET @descuento_total = 0;

        SET @total = CAST(@subtotal - @descuento_total + @tarifa AS DECIMAL(12,2));
        IF @total < 0 SET @total = 0;

        /* 7) Pedido + DetallePedido (precios y costos HISTÓRICOS) ----------- */
        INSERT INTO dbo.Pedido
            (cliente_id, direccion_id, zona_envio_id, promocion_id, estado_actual,
             subtotal, descuento_total, costo_envio, total, inventario_devuelto)
        VALUES
            (@cliente_id, @direccion_id, @zona_efectiva, @promocion_id, N'Confirmado',
             @subtotal, @descuento_total, @tarifa, @total, 0);

        SET @nuevo_pedido_id = CAST(SCOPE_IDENTITY() AS INT);

        INSERT INTO dbo.DetallePedido
            (pedido_id, producto_id, cantidad, precio_unitario_historico,
             costo_unitario_historico, descuento_unitario_historico, subtotal_linea)
        SELECT @nuevo_pedido_id,
               l.producto_id,
               l.cantidad,
               l.precio_unitario,
               l.costo_unitario,
               l.descuento_unitario,
               CAST(l.cantidad * (l.precio_unitario - l.descuento_unitario) AS DECIMAL(12,2))
        FROM @lineas AS l;

        /* 8) Descuento de inventario + kardex (Salida, signo -1) ------------ */
        UPDATE inv
        SET existencia          = inv.existencia - l.cantidad,
            fecha_actualizacion = SYSUTCDATETIME()
        FROM dbo.Inventario AS inv
        INNER JOIN @lineas AS l ON l.producto_id = inv.producto_id;

        INSERT INTO dbo.MovimientoInventario
            (producto_id, tipo, signo, cantidad, usuario_id, pedido_id, motivo)
        SELECT l.producto_id, N'Salida', -1, l.cantidad, @usuario_efectivo,
               @nuevo_pedido_id, N'Salida por confirmación de pedido'
        FROM @lineas AS l;

        /* 9) Reserva de códigos digitales -----------------------------------
              Cursor LOCAL FAST_FORWARD sobre las líneas que requieren código
              (sólo esas filas del pedido). El UPDATE TOP (@qty) con
              UPDLOCK+READPAST es la forma idiomática y segura ante
              concurrencia: no puede asignar la misma clave a dos pedidos.  */
        DECLARE @prod_codigo INT;
        DECLARE @qty_codigo  INT;
        DECLARE @dp_id       INT;
        DECLARE @filas_cod   INT;

        DECLARE cur_codigos CURSOR LOCAL FAST_FORWARD FOR
            SELECT l.producto_id, l.cantidad
            FROM @lineas AS l
            WHERE l.requiere_codigo = 1
            ORDER BY l.producto_id;

        OPEN cur_codigos;

        FETCH NEXT FROM cur_codigos INTO @prod_codigo, @qty_codigo;

        WHILE @@FETCH_STATUS = 0
        BEGIN
            SET @dp_id = NULL;

            SELECT @dp_id = dp.detalle_pedido_id
            FROM dbo.DetallePedido AS dp
            WHERE dp.pedido_id = @nuevo_pedido_id
              AND dp.producto_id = @prod_codigo;

            IF @dp_id IS NULL
                THROW 50057, N'No se encontró la línea de detalle para reservar el código digital.', 1;

            UPDATE TOP (@qty_codigo) cd
            SET estado            = N'Reservado',
                detalle_pedido_id = @dp_id,
                fecha_asignacion  = SYSUTCDATETIME()
            FROM dbo.CodigoDigital AS cd WITH (UPDLOCK, READPAST)
            WHERE cd.producto_id = @prod_codigo
              AND cd.estado = N'Disponible';

            SET @filas_cod = @@ROWCOUNT;

            IF @filas_cod <> @qty_codigo
                THROW 50002, N'No hay suficientes códigos digitales disponibles.', 1;

            FETCH NEXT FROM cur_codigos INTO @prod_codigo, @qty_codigo;
        END;

        CLOSE cur_codigos;
        DEALLOCATE cur_codigos;

        /* 10) Pago simulado aprobado --------------------------------------- */
        SET @referencia_pago = CONCAT(
                N'REF-',
                CAST(@nuevo_pedido_id AS NVARCHAR(12)),
                N'-',
                RIGHT(CONVERT(NVARCHAR(30), ABS(CHECKSUM(NEWID()))), 8));

        INSERT INTO dbo.PagoSimulado (pedido_id, metodo_pago_id, monto, estado, referencia)
        VALUES (@nuevo_pedido_id, @metodo_pago_id, @total, N'Aprobado', @referencia_pago);

        /* 11) Envío (Digital si zona DIGITAL, si no FisicoSimulado) -------- */
        SET @codigo_seguim = CONCAT(
                N'VX-',
                CAST(@nuevo_pedido_id AS NVARCHAR(12)),
                N'-',
                RIGHT(CONVERT(NVARCHAR(30), ABS(CHECKSUM(NEWID()))), 10));

        INSERT INTO dbo.Envio (pedido_id, tipo_entrega, estado, codigo_seguimiento)
        VALUES (@nuevo_pedido_id, @tipo_entrega, N'Pendiente', @codigo_seguim);

        /* 12) Historial: Pendiente → Confirmado ---------------------------- */
        INSERT INTO dbo.HistorialEstadoPedido
            (pedido_id, estado_anterior, estado_nuevo, usuario_id, observacion)
        VALUES (@nuevo_pedido_id, @estado_anterior, N'Confirmado', @usuario_efectivo,
                N'Pedido confirmado y stock reservado');

        /* 13) Carrito vacío y sin promoción -------------------------------- */
        DELETE FROM dbo.DetalleCarrito WHERE carrito_id = @carrito_id;

        UPDATE dbo.Carrito
        SET promocion_id        = NULL,
            zona_envio_id       = @zona_efectiva,
            fecha_actualizacion = SYSUTCDATETIME()
        WHERE carrito_id = @carrito_id;

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        /* Limpieza defensiva del cursor (si se abrió y el error ocurrió dentro
           del WHILE, quedaría abierto hasta el final del batch). */
        IF CURSOR_STATUS('local', 'cur_codigos') IN (0, 1)
        BEGIN
            BEGIN TRY
                CLOSE cur_codigos;
            END TRY
            BEGIN CATCH
                /* el cursor ya no está abierto */
            END CATCH
        END;

        IF CURSOR_STATUS('local', 'cur_codigos') IN (0, 1, -1)
        BEGIN
            BEGIN TRY
                DEALLOCATE cur_codigos;
            END TRY
            BEGIN CATCH
                /* el cursor ya fue liberado */
            END CATCH
        END;

        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH

    /* ------------------- resultset de confirmación ------------------------ */
    SELECT p.pedido_id,
           p.cliente_id,
           p.estado_actual,
           p.subtotal,
           p.descuento_total,
           p.costo_envio,
           p.total,
           p.fecha_pedido,
           e.tipo_entrega,
           e.estado       AS estado_envio,
           e.codigo_seguimiento,
           pg.estado      AS estado_pago,
           pg.referencia  AS referencia_pago
    FROM dbo.Pedido AS p
    LEFT JOIN dbo.Envio        AS e  ON e.pedido_id  = p.pedido_id
    LEFT JOIN dbo.PagoSimulado AS pg ON pg.pedido_id = p.pedido_id
    WHERE p.pedido_id = @nuevo_pedido_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_checkout_confirmar
--   Wrapper 1:1 de compatibilidad con frontend/js/data_adapter.js
--   (confirmCheckout ≙ sp_checkout_confirmar). No duplica lógica: delega TODO
--   en dbo.sp_confirmar_pedido y sólo propaga el parámetro OUTPUT.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_checkout_confirmar
    @cliente_id       INT,
    @direccion_id     INT = NULL,
    @zona_envio_id    INT = NULL,
    @metodo_pago_id   INT = 1,
    @codigo_promocion NVARCHAR(40) = NULL,
    @usuario_id       INT = NULL,
    @nuevo_pedido_id  INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    EXEC dbo.sp_confirmar_pedido
         @cliente_id       = @cliente_id,
         @direccion_id     = @direccion_id,
         @zona_envio_id    = @zona_envio_id,
         @metodo_pago_id   = @metodo_pago_id,
         @codigo_promocion = @codigo_promocion,
         @usuario_id       = @usuario_id,
         @delay_segundos   = 0,
         @nuevo_pedido_id  = @nuevo_pedido_id OUTPUT;
END;
GO
-- ----------------------------------------------------------------------------
-- dbo.sp_cambiar_estado_pedido
--   @pedido_id INT, @estado_nuevo NVARCHAR(20), @usuario_id INT,
--   @observacion NVARCHAR(255) = NULL
--
--   Grafo EXACTO del contrato §4 (cualquier otro par → THROW 50013):
--     Pendiente      → Confirmado | Cancelado
--     Confirmado     → En preparacion | Cancelado
--     En preparacion → Enviado | Cancelado
--     Enviado        → Entregado
--     Cancelado y Entregado son TERMINALES.
--   Si @estado_nuevo = N'Cancelado' se DELEGA en dbo.sp_cancelar_pedido: es el
--   único camino válido, así nunca se cancela sin reintegrar inventario.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_cambiar_estado_pedido
    @pedido_id    INT,
    @estado_nuevo NVARCHAR(20),
    @usuario_id   INT,
    @observacion  NVARCHAR(255) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET ARITHABORT ON;
    SET ANSI_WARNINGS ON;
    SET NUMERIC_ROUNDABORT OFF;
    SET CONCAT_NULL_YIELDS_NULL ON;

    DECLARE @estado_norm   NVARCHAR(20)  = NULLIF(LTRIM(RTRIM(ISNULL(@estado_nuevo, N''))), N'');
    DECLARE @obs_norm      NVARCHAR(255) = NULLIF(LTRIM(RTRIM(ISNULL(@observacion, N''))), N'');
    DECLARE @estado_actual NVARCHAR(20);
    DECLARE @transicion_ok BIT = 0;
    DECLARE @filas_envio   INT;

    IF @pedido_id IS NULL OR @pedido_id <= 0
        THROW 50009, N'@pedido_id es obligatorio (entero > 0).', 1;
    IF @estado_norm IS NULL
        THROW 50009, N'@estado_nuevo es obligatorio.', 1;
    IF @usuario_id IS NULL OR @usuario_id <= 0
        THROW 50009, N'@usuario_id es obligatorio (entero > 0).', 1;

    IF @estado_norm NOT IN (N'Pendiente', N'Confirmado', N'En preparacion',
                            N'Enviado', N'Entregado', N'Cancelado')
        THROW 50013, N'Estado no reconocido. Use Pendiente, Confirmado, En preparacion, Enviado, Entregado o Cancelado.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE usuario_id = @usuario_id)
        THROW 50060, N'El usuario que cambia el estado no existe.', 1;

    SELECT @estado_actual = estado_actual
    FROM dbo.Pedido
    WHERE pedido_id = @pedido_id;

    IF @estado_actual IS NULL
        THROW 50012, N'El pedido indicado no existe.', 1;

    /* ---------------------- validación del grafo -------------------------- */
    IF @estado_actual = N'Pendiente'      AND @estado_norm IN (N'Confirmado', N'Cancelado')     SET @transicion_ok = 1;
    IF @estado_actual = N'Confirmado'     AND @estado_norm IN (N'En preparacion', N'Cancelado') SET @transicion_ok = 1;
    IF @estado_actual = N'En preparacion' AND @estado_norm IN (N'Enviado', N'Cancelado')        SET @transicion_ok = 1;
    IF @estado_actual = N'Enviado'        AND @estado_norm = N'Entregado'                       SET @transicion_ok = 1;

    IF @transicion_ok = 0
        THROW 50013, N'Transición de estado no permitida por el grafo del pedido (Pendiente→Confirmado|Cancelado, Confirmado→En preparacion|Cancelado, En preparacion→Enviado|Cancelado, Enviado→Entregado).', 1;

    /* ------------------- cancelación: único camino válido ----------------- */
    IF @estado_norm = N'Cancelado'
    BEGIN
        EXEC dbo.sp_cancelar_pedido
             @pedido_id  = @pedido_id,
             @usuario_id = @usuario_id,
             @motivo     = @obs_norm;
        RETURN;
    END;

    BEGIN TRY
        BEGIN TRAN;

        /* Bloqueo del pedido: dos cambios de estado no pueden pisarse. */
        SELECT @estado_actual = estado_actual
        FROM dbo.Pedido WITH (UPDLOCK, ROWLOCK)
        WHERE pedido_id = @pedido_id;

        IF @estado_actual IS NULL
            THROW 50012, N'El pedido indicado no existe.', 1;

        -- Re-validación del grafo con el pedido ya bloqueado.
        SET @transicion_ok = 0;
        IF @estado_actual = N'Pendiente'      AND @estado_norm = N'Confirmado'     SET @transicion_ok = 1;
        IF @estado_actual = N'Confirmado'     AND @estado_norm = N'En preparacion' SET @transicion_ok = 1;
        IF @estado_actual = N'En preparacion' AND @estado_norm = N'Enviado'        SET @transicion_ok = 1;
        IF @estado_actual = N'Enviado'        AND @estado_norm = N'Entregado'      SET @transicion_ok = 1;

        IF @transicion_ok = 0
            THROW 50013, N'El pedido cambió de estado mientras se procesaba la solicitud. Vuelva a consultar su estado actual.', 1;

        -- SESSION_CONTEXT: lo lee dbo.trg_auditoria_estado_pedido.
        EXEC sys.sp_set_session_context @key = N'usuario_id', @value = @usuario_id;

        UPDATE dbo.Pedido
        SET estado_actual = @estado_norm
        WHERE pedido_id = @pedido_id;

        /* Al pasar a Enviado: códigos Reservado → Entregado y Envío → Enviado */
        IF @estado_norm = N'Enviado'
        BEGIN
            UPDATE cd
            SET estado           = N'Entregado',
                fecha_asignacion = SYSUTCDATETIME()
            FROM dbo.CodigoDigital AS cd
            INNER JOIN dbo.DetallePedido AS dp ON dp.detalle_pedido_id = cd.detalle_pedido_id
            WHERE dp.pedido_id = @pedido_id
              AND cd.estado = N'Reservado';

            UPDATE dbo.Envio
            SET estado      = N'Enviado',
                fecha_envio = SYSUTCDATETIME()
            WHERE pedido_id = @pedido_id;

            SET @filas_envio = @@ROWCOUNT;
            IF @filas_envio = 0
                THROW 50012, N'El pedido no tiene registro de envío asociado.', 1;
        END;

        /* Al pasar a Entregado: Envío → Entregado -------------------------- */
        IF @estado_norm = N'Entregado'
        BEGIN
            UPDATE dbo.Envio
            SET estado        = N'Entregado',
                fecha_entrega = SYSUTCDATETIME()
            WHERE pedido_id = @pedido_id;

            SET @filas_envio = @@ROWCOUNT;
            IF @filas_envio = 0
                THROW 50012, N'El pedido no tiene registro de envío asociado.', 1;
        END;

        INSERT INTO dbo.HistorialEstadoPedido
            (pedido_id, estado_anterior, estado_nuevo, usuario_id, observacion)
        VALUES (@pedido_id, @estado_actual, @estado_norm, @usuario_id,
                COALESCE(@obs_norm, N'Cambio de estado del pedido'));

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH

    SELECT p.pedido_id,
           p.estado_actual,
           p.total,
           e.estado       AS estado_envio,
           e.fecha_envio,
           e.fecha_entrega,
           h.estado_anterior,
           h.estado_nuevo,
           h.fecha_cambio
    FROM dbo.Pedido AS p
    LEFT JOIN dbo.Envio AS e ON e.pedido_id = p.pedido_id
    LEFT JOIN dbo.HistorialEstadoPedido AS h
           ON h.pedido_id = p.pedido_id
          AND h.historial_id = (SELECT MAX(h2.historial_id)
                                FROM dbo.HistorialEstadoPedido AS h2
                                WHERE h2.pedido_id = p.pedido_id)
    WHERE p.pedido_id = @pedido_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_cancelar_pedido
--   @pedido_id INT, @usuario_id INT, @motivo NVARCHAR(255) = N'Cancelación solicitada'
--   Reintegra inventario, libera códigos, reembolsa el pago y cancela el envío.
--   Idempotencia defensiva: THROW 50020 si ya estaba cancelado/devuelto y
--   THROW 50021 si el pedido ya salió (Enviado/Entregado).
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_cancelar_pedido
    @pedido_id  INT,
    @usuario_id INT,
    @motivo     NVARCHAR(255) = N'Cancelación solicitada'
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET ARITHABORT ON;
    SET ANSI_WARNINGS ON;
    SET NUMERIC_ROUNDABORT OFF;
    SET CONCAT_NULL_YIELDS_NULL ON;

    DECLARE @estado_actual       NVARCHAR(20);
    DECLARE @inventario_devuelto BIT;
    DECLARE @motivo_norm         NVARCHAR(255);

    SET @motivo_norm = COALESCE(NULLIF(LTRIM(RTRIM(ISNULL(@motivo, N''))), N''), N'Cancelación solicitada');

    IF @pedido_id IS NULL OR @pedido_id <= 0
        THROW 50009, N'@pedido_id es obligatorio (entero > 0).', 1;
    IF @usuario_id IS NULL OR @usuario_id <= 0
        THROW 50009, N'@usuario_id es obligatorio (entero > 0).', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE usuario_id = @usuario_id)
        THROW 50060, N'El usuario que cancela el pedido no existe.', 1;

    BEGIN TRY
        BEGIN TRAN;

        SELECT @estado_actual       = estado_actual,
               @inventario_devuelto = inventario_devuelto
        FROM dbo.Pedido WITH (UPDLOCK, ROWLOCK)
        WHERE pedido_id = @pedido_id;

        IF @estado_actual IS NULL
            THROW 50012, N'El pedido indicado no existe.', 1;

        IF @estado_actual = N'Cancelado' OR @inventario_devuelto = 1
            THROW 50020, N'El pedido ya fue cancelado y su inventario ya fue reintegrado.', 1;

        IF @estado_actual NOT IN (N'Pendiente', N'Confirmado', N'En preparacion')
            THROW 50021, N'No se permite cancelar un pedido que ya fue enviado o entregado.', 1;

        -- SESSION_CONTEXT antes de tocar dbo.Pedido (trigger de auditoría).
        EXEC sys.sp_set_session_context @key = N'usuario_id', @value = @usuario_id;

        UPDATE dbo.Pedido
        SET estado_actual       = N'Cancelado',
            inventario_devuelto = 1
        WHERE pedido_id = @pedido_id;

        /* 1) Devolución de inventario (una fila por producto) ---------------- */
        UPDATE inv
        SET existencia          = inv.existencia + dev.cantidad,
            fecha_actualizacion = SYSUTCDATETIME()
        FROM dbo.Inventario AS inv
        INNER JOIN
        (
            SELECT dp.producto_id, SUM(dp.cantidad) AS cantidad
            FROM dbo.DetallePedido AS dp
            WHERE dp.pedido_id = @pedido_id
            GROUP BY dp.producto_id
        ) AS dev ON dev.producto_id = inv.producto_id;

        /* 2) Kardex de devolución (Devolucion, signo +1) --------------------- */
        INSERT INTO dbo.MovimientoInventario
            (producto_id, tipo, signo, cantidad, usuario_id, pedido_id, motivo)
        SELECT dp.producto_id, N'Devolucion', 1, SUM(dp.cantidad), @usuario_id, @pedido_id,
               LEFT(CONCAT(N'Devolución por cancelación: ', @motivo_norm), 255)
        FROM dbo.DetallePedido AS dp
        WHERE dp.pedido_id = @pedido_id
        GROUP BY dp.producto_id;

        /* 3) Liberación de códigos digitales reservados ---------------------- */
        UPDATE cd
        SET estado            = N'Disponible',
            detalle_pedido_id = NULL,
            fecha_asignacion  = NULL
        FROM dbo.CodigoDigital AS cd
        INNER JOIN dbo.DetallePedido AS dp ON dp.detalle_pedido_id = cd.detalle_pedido_id
        WHERE dp.pedido_id = @pedido_id
          AND cd.estado = N'Reservado';

        /* 4) Reembolso del pago simulado ------------------------------------ */
        UPDATE dbo.PagoSimulado
        SET estado = N'Reembolsado'
        WHERE pedido_id = @pedido_id
          AND estado = N'Aprobado';

        /* 5) Envío cancelado ------------------------------------------------ */
        UPDATE dbo.Envio
        SET estado = N'Cancelado'
        WHERE pedido_id = @pedido_id;

        /* 6) Historial de estados ------------------------------------------- */
        INSERT INTO dbo.HistorialEstadoPedido
            (pedido_id, estado_anterior, estado_nuevo, usuario_id, observacion)
        VALUES (@pedido_id, @estado_actual, N'Cancelado', @usuario_id, @motivo_norm);

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH

    SELECT p.pedido_id,
           p.estado_actual,
           p.inventario_devuelto,
           p.total,
           pg.estado AS estado_pago,
           e.estado  AS estado_envio,
           N'Inventario reintegrado, códigos liberados y pago reembolsado.' AS detalle
    FROM dbo.Pedido AS p
    LEFT JOIN dbo.PagoSimulado AS pg ON pg.pedido_id = p.pedido_id
    LEFT JOIN dbo.Envio        AS e  ON e.pedido_id  = p.pedido_id
    WHERE p.pedido_id = @pedido_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_registrar_movimiento_inventario
--   @producto_id INT, @tipo NVARCHAR(20), @cantidad INT, @signo SMALLINT = NULL,
--   @usuario_id INT, @motivo NVARCHAR(255)
--   Tipos y signo (CHECK CK_MovimientoInventario_tipo_signo):
--     Entrada / Devolucion → +1      Salida → -1      Ajuste → +1 o -1
--   Impide dejar existencia < 0 con THROW 50030.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_registrar_movimiento_inventario
    @producto_id INT,
    @tipo        NVARCHAR(20),
    @cantidad    INT,
    @signo       SMALLINT = NULL,
    @usuario_id  INT,
    @motivo      NVARCHAR(255)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @tipo_norm      NVARCHAR(20)  = NULLIF(LTRIM(RTRIM(ISNULL(@tipo, N''))), N'');
    DECLARE @motivo_norm    NVARCHAR(255) = NULLIF(LTRIM(RTRIM(ISNULL(@motivo, N''))), N'');
    DECLARE @signo_efectivo SMALLINT;
    DECLARE @existencia     INT;
    DECLARE @nueva          INT;

    IF @producto_id IS NULL OR @producto_id <= 0
        THROW 50009, N'@producto_id es obligatorio (entero > 0).', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Producto WHERE producto_id = @producto_id)
        THROW 50010, N'El producto indicado no existe.', 1;
    IF @tipo_norm NOT IN (N'Entrada', N'Salida', N'Ajuste', N'Devolucion')
        THROW 50031, N'Tipo de movimiento no válido. Use Entrada, Salida, Ajuste o Devolucion.', 1;
    IF @cantidad IS NULL OR @cantidad <= 0
        THROW 50011, N'@cantidad debe ser un entero mayor que 0 (CK_MovimientoInventario_cantidad).', 1;
    IF @usuario_id IS NULL OR @usuario_id <= 0
        THROW 50009, N'@usuario_id es obligatorio (entero > 0).', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Usuario WHERE usuario_id = @usuario_id)
        THROW 50060, N'El usuario que registra el movimiento no existe.', 1;
    IF @motivo_norm IS NULL
        THROW 50009, N'El motivo del movimiento es obligatorio.', 1;

    SET @signo_efectivo = COALESCE(@signo, CASE WHEN @tipo_norm = N'Salida' THEN -1 ELSE 1 END);

    IF @signo_efectivo NOT IN (1, -1)
        THROW 50032, N'El signo debe ser 1 (entrada) o -1 (salida).', 1;
    IF @tipo_norm IN (N'Entrada', N'Devolucion') AND @signo_efectivo <> 1
        THROW 50032, N'Los movimientos de Entrada y Devolucion sólo admiten signo +1.', 1;
    IF @tipo_norm = N'Salida' AND @signo_efectivo <> -1
        THROW 50032, N'Los movimientos de Salida sólo admiten signo -1.', 1;

    BEGIN TRY
        BEGIN TRAN;

        SELECT @existencia = existencia
        FROM dbo.Inventario WITH (UPDLOCK, ROWLOCK)
        WHERE producto_id = @producto_id;

        IF @existencia IS NULL
            THROW 50033, N'El producto no tiene fila de inventario.', 1;

        SET @nueva = @existencia + (@signo_efectivo * @cantidad);

        IF @nueva < 0
            THROW 50030, N'La operación dejaría la existencia en negativo (CK_Inventario_existencia).', 1;

        UPDATE dbo.Inventario
        SET existencia          = @nueva,
            fecha_actualizacion = SYSUTCDATETIME()
        WHERE producto_id = @producto_id;

        INSERT INTO dbo.MovimientoInventario
            (producto_id, tipo, signo, cantidad, usuario_id, pedido_id, motivo)
        VALUES (@producto_id, @tipo_norm, @signo_efectivo, @cantidad, @usuario_id, NULL, @motivo_norm);

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        THROW;
    END CATCH

    SELECT i.producto_id,
           i.existencia,
           @signo_efectivo          AS signo,
           @cantidad                AS cantidad,
           @tipo_norm               AS tipo,
           CAST(@existencia AS INT) AS existencia_anterior,
           i.fecha_actualizacion
    FROM dbo.Inventario AS i
    WHERE i.producto_id = @producto_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_crear_resena
--   @producto_id INT, @cliente_id INT, @calificacion TINYINT, @comentario NVARCHAR(600)
--   Sólo puede reseñar quien COMPRÓ el producto y cuyo pedido llegó a
--   Enviado/Entregado (THROW 50040). Una reseña por (producto, cliente):
--   el SP lo valida (THROW 50041) y UQ_Resena_producto_cliente lo garantiza.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_crear_resena
    @producto_id  INT,
    @cliente_id   INT,
    @calificacion TINYINT,
    @comentario   NVARCHAR(600)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @comentario_norm NVARCHAR(600) = NULLIF(LTRIM(RTRIM(ISNULL(@comentario, N''))), N'');
    DECLARE @resena_id INT;

    IF @producto_id IS NULL OR @producto_id <= 0
        THROW 50009, N'@producto_id es obligatorio (entero > 0).', 1;
    IF @cliente_id IS NULL OR @cliente_id <= 0
        THROW 50009, N'@cliente_id es obligatorio (entero > 0).', 1;
    IF @calificacion IS NULL OR @calificacion < 1 OR @calificacion > 5
        THROW 50042, N'La calificación debe estar entre 1 y 5 estrellas.', 1;
    IF @comentario_norm IS NULL
        THROW 50009, N'El comentario de la reseña es obligatorio.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Producto WHERE producto_id = @producto_id)
        THROW 50010, N'El producto indicado no existe.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Cliente WHERE cliente_id = @cliente_id)
        THROW 50004, N'El cliente indicado no existe.', 1;

    /* Compra verificada: el pedido debe estar Enviado o Entregado. */
    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.Pedido AS p
        INNER JOIN dbo.DetallePedido AS dp ON dp.pedido_id = p.pedido_id
        WHERE p.cliente_id = @cliente_id
          AND dp.producto_id = @producto_id
          AND p.estado_actual IN (N'Enviado', N'Entregado')
    )
        THROW 50040, N'Sólo puede reseñar este producto un cliente con una compra en estado Enviado o Entregado.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Resena WHERE producto_id = @producto_id AND cliente_id = @cliente_id)
        THROW 50041, N'El cliente ya reseñó este producto (UQ_Resena_producto_cliente).', 1;

    BEGIN TRY
        BEGIN TRAN;

        INSERT INTO dbo.Resena (producto_id, cliente_id, calificacion, comentario)
        VALUES (@producto_id, @cliente_id, @calificacion, @comentario_norm);

        SET @resena_id = CAST(SCOPE_IDENTITY() AS INT);

        COMMIT TRAN;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        IF ERROR_NUMBER() IN (2601, 2627)
            THROW 50041, N'El cliente ya reseñó este producto (UQ_Resena_producto_cliente).', 1;
        THROW;
    END CATCH

    SELECT r.resena_id,
           r.producto_id,
           r.cliente_id,
           r.calificacion,
           r.comentario,
           r.fecha,
           agg.calificacion_promedio,
           agg.total_resenas
    FROM dbo.Resena AS r
    CROSS JOIN
    (
        SELECT CAST(AVG(CAST(calificacion AS DECIMAL(3,2))) AS DECIMAL(3,2)) AS calificacion_promedio,
               CAST(COUNT(*) AS INT) AS total_resenas
        FROM dbo.Resena
        WHERE producto_id = @producto_id
    ) AS agg
    WHERE r.resena_id = @resena_id;
END;
GO
/* ============================================================================
   BLOQUE 7 · CONSULTAS DE PEDIDOS Y BIBLIOTECA DIGITAL DEL CLIENTE
   ----------------------------------------------------------------------------
   OJO: dbo.vw_biblioteca_digital_cliente se crea en sql/04_vistas.sql, que se
   ejecuta DESPUÉS de este script. Por eso sp_biblioteca_digital_cliente replica
   su lógica contra las TABLAS BASE (y así 03 compila sin depender de 04):
     Pedido → DetallePedido → Producto → Plataforma → RegionActivacion →
     CodigoDigital  WHERE estado_actual IN (Enviado, Entregado)
                      AND CodigoDigital.estado = N'Entregado'
============================================================================ */

-- ----------------------------------------------------------------------------
-- dbo.sp_listar_pedidos_cliente
--   @cliente_id INT — devuelve 2 resultsets: encabezados de pedido y líneas.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_listar_pedidos_cliente
    @cliente_id INT
AS
BEGIN
    SET NOCOUNT ON;

    IF @cliente_id IS NULL OR @cliente_id <= 0
        THROW 50009, N'@cliente_id es obligatorio (entero > 0).', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Cliente WHERE cliente_id = @cliente_id)
        THROW 50004, N'El cliente indicado no existe.', 1;

    /* RESULTSET 1: encabezados de pedido */
    SELECT p.pedido_id,
           p.cliente_id,
           p.estado_actual,
           p.subtotal,
           p.descuento_total,
           p.costo_envio,
           p.total,
           p.inventario_devuelto,
           p.fecha_pedido,
           pr.codigo                               AS promo_codigo,
           z.codigo                                AS zona_codigo,
           z.nombre                                AS zona_nombre,
           e.tipo_entrega,
           e.estado                                AS estado_envio,
           e.codigo_seguimiento,
           e.fecha_envio,
           e.fecha_entrega,
           pg.estado                               AS estado_pago,
           pg.referencia                           AS referencia_pago,
           CAST(COUNT(dp.detalle_pedido_id) AS INT) AS cantidad_lineas,
           CAST(ISNULL(SUM(dp.cantidad), 0) AS INT) AS total_unidades
    FROM dbo.Pedido AS p
    INNER JOIN dbo.ZonaEnvio AS z ON z.zona_id = p.zona_envio_id
    LEFT JOIN dbo.Promocion AS pr ON pr.promocion_id = p.promocion_id
    LEFT JOIN dbo.Envio AS e ON e.pedido_id = p.pedido_id
    LEFT JOIN dbo.PagoSimulado AS pg ON pg.pedido_id = p.pedido_id
    LEFT JOIN dbo.DetallePedido AS dp ON dp.pedido_id = p.pedido_id
    WHERE p.cliente_id = @cliente_id
    GROUP BY p.pedido_id, p.cliente_id, p.estado_actual, p.subtotal, p.descuento_total,
             p.costo_envio, p.total, p.inventario_devuelto, p.fecha_pedido,
             pr.codigo, z.codigo, z.nombre, e.tipo_entrega, e.estado,
             e.codigo_seguimiento, e.fecha_envio, e.fecha_entrega,
             pg.estado, pg.referencia
    ORDER BY p.fecha_pedido DESC, p.pedido_id DESC;

    /* RESULTSET 2: líneas de todos los pedidos del cliente */
    SELECT dp.pedido_id,
           dp.detalle_pedido_id,
           dp.producto_id,
           pr.sku,
           pr.nombre           AS producto_nombre,
           m.nombre            AS marca,
           c.nombre            AS categoria,
           tp.nombre           AS tipo_producto,
           tp.es_simulado,
           tp.requiere_codigo,
           pla.nombre          AS plataforma,
           reg.codigo          AS region,
           dp.cantidad,
           dp.precio_unitario_historico,
           dp.costo_unitario_historico,
           dp.descuento_unitario_historico,
           dp.subtotal_linea
    FROM dbo.Pedido AS p
    INNER JOIN dbo.DetallePedido AS dp ON dp.pedido_id = p.pedido_id
    INNER JOIN dbo.Producto AS pr ON pr.producto_id = dp.producto_id
    INNER JOIN dbo.Marca AS m ON m.marca_id = pr.marca_id
    INNER JOIN dbo.Categoria AS c ON c.categoria_id = pr.categoria_id
    INNER JOIN dbo.TipoProducto AS tp ON tp.tipo_producto_id = pr.tipo_producto_id
    INNER JOIN dbo.Plataforma AS pla ON pla.plataforma_id = pr.plataforma_id
    INNER JOIN dbo.RegionActivacion AS reg ON reg.region_id = pr.region_id
    WHERE p.cliente_id = @cliente_id
    ORDER BY p.fecha_pedido DESC, p.pedido_id DESC, dp.detalle_pedido_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_obtener_detalle_pedido
--   @pedido_id INT — 3 resultsets: encabezado, líneas (+códigos) e historial.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_obtener_detalle_pedido
    @pedido_id INT
AS
BEGIN
    SET NOCOUNT ON;

    IF @pedido_id IS NULL OR @pedido_id <= 0
        THROW 50009, N'@pedido_id es obligatorio (entero > 0).', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Pedido WHERE pedido_id = @pedido_id)
        THROW 50012, N'El pedido indicado no existe.', 1;

    /* RESULTSET 1: encabezado */
    SELECT p.pedido_id,
           p.cliente_id,
           cl.nombre_completo AS cliente,
           u.correo           AS cliente_correo,
           p.direccion_id,
           dir.etiqueta       AS direccion_etiqueta,
           dir.provincia,
           dir.canton,
           dir.detalle        AS direccion_detalle,
           p.zona_envio_id,
           z.codigo           AS zona_codigo,
           z.nombre           AS zona_nombre,
           z.tarifa           AS zona_tarifa,
           p.promocion_id,
           pr.codigo          AS promo_codigo,
           pr.descripcion     AS promo_descripcion,
           pr.tipo_descuento  AS promo_tipo,
           pr.valor           AS promo_valor,
           p.estado_actual,
           p.subtotal,
           p.descuento_total,
           p.costo_envio,
           p.total,
           p.inventario_devuelto,
           p.fecha_pedido,
           e.tipo_entrega,
           e.estado           AS estado_envio,
           e.codigo_seguimiento,
           e.fecha_envio,
           e.fecha_entrega,
           pg.metodo_pago_id,
           mp.nombre          AS metodo_pago,
           pg.monto           AS monto_pagado,
           pg.estado          AS estado_pago,
           pg.referencia      AS referencia_pago,
           pg.fecha_pago
    FROM dbo.Pedido AS p
    INNER JOIN dbo.Cliente AS cl ON cl.cliente_id = p.cliente_id
    INNER JOIN dbo.Usuario AS u ON u.usuario_id = cl.usuario_id
    INNER JOIN dbo.ZonaEnvio AS z ON z.zona_id = p.zona_envio_id
    LEFT JOIN dbo.Direccion AS dir ON dir.direccion_id = p.direccion_id
    LEFT JOIN dbo.Promocion AS pr ON pr.promocion_id = p.promocion_id
    LEFT JOIN dbo.Envio AS e ON e.pedido_id = p.pedido_id
    LEFT JOIN dbo.PagoSimulado AS pg ON pg.pedido_id = p.pedido_id
    LEFT JOIN dbo.MetodoPago AS mp ON mp.metodo_pago_id = pg.metodo_pago_id
    WHERE p.pedido_id = @pedido_id;

    /* RESULTSET 2: líneas + códigos (se revelan sólo cuando están Entregado) */
    SELECT dp.detalle_pedido_id,
           dp.pedido_id,
           dp.producto_id,
           pr.sku,
           pr.nombre           AS producto_nombre,
           m.nombre            AS marca,
           c.nombre            AS categoria,
           tp.nombre           AS tipo_producto,
           tp.es_simulado,
           tp.requiere_codigo,
           pla.nombre          AS plataforma,
           reg.codigo          AS region,
           dp.cantidad,
           dp.precio_unitario_historico,
           dp.costo_unitario_historico,
           dp.descuento_unitario_historico,
           dp.subtotal_linea,
           cd.codigo_id,
           cd.codigo_protegido,
           cd.estado           AS estado_codigo,
           cd.fecha_asignacion
    FROM dbo.DetallePedido AS dp
    INNER JOIN dbo.Producto AS pr ON pr.producto_id = dp.producto_id
    INNER JOIN dbo.Marca AS m ON m.marca_id = pr.marca_id
    INNER JOIN dbo.Categoria AS c ON c.categoria_id = pr.categoria_id
    INNER JOIN dbo.TipoProducto AS tp ON tp.tipo_producto_id = pr.tipo_producto_id
    INNER JOIN dbo.Plataforma AS pla ON pla.plataforma_id = pr.plataforma_id
    INNER JOIN dbo.RegionActivacion AS reg ON reg.region_id = pr.region_id
    LEFT JOIN dbo.CodigoDigital AS cd ON cd.detalle_pedido_id = dp.detalle_pedido_id
    WHERE dp.pedido_id = @pedido_id
    ORDER BY dp.detalle_pedido_id, cd.codigo_id;

    /* RESULTSET 3: historial de estados */
    SELECT h.historial_id,
           h.pedido_id,
           h.estado_anterior,
           h.estado_nuevo,
           h.usuario_id,
           u.correo AS usuario_correo,
           h.observacion,
           h.fecha_cambio
    FROM dbo.HistorialEstadoPedido AS h
    INNER JOIN dbo.Usuario AS u ON u.usuario_id = h.usuario_id
    WHERE h.pedido_id = @pedido_id
    ORDER BY h.fecha_cambio, h.historial_id;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_biblioteca_digital_cliente
--   @cliente_id INT
--   Lógica EQUIVALENTE a dbo.vw_biblioteca_digital_cliente (04_vistas.sql) pero
--   contra tablas base, para que este script compile sin depender de 04:
--     pedido en (Enviado, Entregado) Y código en estado Entregado.
--   El código se reserva al confirmar y se REVELA al pasar el pedido a Enviado.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_biblioteca_digital_cliente
    @cliente_id INT
AS
BEGIN
    SET NOCOUNT ON;

    IF @cliente_id IS NULL OR @cliente_id <= 0
        THROW 50009, N'@cliente_id es obligatorio (entero > 0).', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Cliente WHERE cliente_id = @cliente_id)
        THROW 50004, N'El cliente indicado no existe.', 1;

    SELECT p.cliente_id,
           p.pedido_id,
           p.fecha_pedido,
           p.estado_actual,
           pr.producto_id,
           pr.sku,
           pr.nombre  AS producto_nombre,
           pla.nombre AS plataforma,
           reg.codigo AS region,
           cd.codigo_id,
           cd.codigo_protegido,
           cd.fecha_asignacion
    FROM dbo.Pedido AS p
    INNER JOIN dbo.DetallePedido AS dp ON dp.pedido_id = p.pedido_id
    INNER JOIN dbo.Producto AS pr ON pr.producto_id = dp.producto_id
    INNER JOIN dbo.Plataforma AS pla ON pla.plataforma_id = pr.plataforma_id
    INNER JOIN dbo.RegionActivacion AS reg ON reg.region_id = pr.region_id
    INNER JOIN dbo.CodigoDigital AS cd ON cd.detalle_pedido_id = dp.detalle_pedido_id
    WHERE p.cliente_id = @cliente_id
      AND p.estado_actual IN (N'Enviado', N'Entregado')
      AND cd.estado = N'Entregado'
    ORDER BY p.fecha_pedido DESC, p.pedido_id DESC, pr.producto_id, cd.codigo_id;
END;
GO

/* ============================================================================
   BLOQUE 7B · SOPORTE DE AUTENTICACIÓN, ADMINISTRACIÓN Y DIRECCIONES
   ----------------------------------------------------------------------------
   Seis procedimientos de soporte que consume el backend y que el contrato
   (docs/SQL_CONTRACT.md §4, apartado "Soporte de Autenticación, Administración
   y Direcciones") anexa al final de este script SIN alterar los 29 anteriores:
     1) sp_usuario_obtener_por_correo    — login y GET /api/auth/me
     2) sp_cliente_listar                — GET /api/admin/clients
     3) sp_admin_listar_productos        — GET /api/admin/products
     4) sp_listar_movimientos_inventario — GET /api/admin/inventory/movements
     5) sp_auditoria_listar              — GET /api/admin/audit
     6) sp_direccion_gestionar           — PUT/DELETE /api/auth/addresses/:id
   Total del script: 29 (BLOQUES 1–7) + 6 (BLOQUE 7B) = 35 procedimientos.

   Mismas reglas de oro del encabezado: 100 % parametrizado (CERO SQL
   dinámico), filtros opcionales con la forma "(@param IS NULL OR columna =
   @param)", ninguna sentencia UPDATE con alias a la izquierda del SET y
   ninguna expresión dentro de EXEC. Los SPs de sólo lectura no abren
   transacción; sp_direccion_gestionar sí la abre porque desmarcar la
   dirección principal y actualizar la fila deben ser atómicos.
============================================================================ */

-- ----------------------------------------------------------------------------
-- dbo.sp_usuario_obtener_por_correo
--   @correo NVARCHAR(150) = NULL, @usuario_id INT = NULL
--   Credenciales para el login: devuelve el hash almacenado (nunca la
--   contraseña en claro) y el perfil asociado. Se debe informar al menos uno
--   de los dos parámetros (THROW 50009 si ambos llegan NULL).
--   cliente_id / nombre_completo / telefono quedan NULL para un ADMIN sin fila
--   en dbo.Cliente. Si el usuario no existe se devuelve un resultset VACÍO
--   (el backend traduce eso a 401, por eso este SP no lanza error).
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_usuario_obtener_por_correo
    @correo     NVARCHAR(150) = NULL,
    @usuario_id INT           = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @correo_norm NVARCHAR(150) = NULLIF(LTRIM(RTRIM(ISNULL(@correo, N''))), N'');

    IF @correo_norm IS NULL AND @usuario_id IS NULL
        THROW 50009, N'Debe informar @correo o @usuario_id en sp_usuario_obtener_por_correo.', 1;

    IF @usuario_id IS NOT NULL AND @usuario_id <= 0
        THROW 50009, N'@usuario_id debe ser un entero > 0 cuando se informa.', 1;

    SELECT u.usuario_id,
           u.correo,
           u.password_hash,
           u.rol_id,
           r.nombre        AS rol,
           u.activo,
           u.fecha_creacion,
           c.cliente_id,
           c.nombre_completo,
           c.telefono
    FROM dbo.Usuario AS u
    INNER JOIN dbo.Rol AS r ON r.rol_id = u.rol_id
    LEFT JOIN dbo.Cliente AS c ON c.usuario_id = u.usuario_id
    WHERE (@correo_norm IS NULL OR u.correo = @correo_norm)
      AND (@usuario_id IS NULL OR u.usuario_id = @usuario_id);
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_cliente_listar
--   @q NVARCHAR(120) = NULL, @activo BIT = NULL
--   Listado administrativo de clientes con su agregado comercial. Los pedidos
--   CANCELADOS no cuentan ni en total_pedidos ni en total_gastado (regla de
--   negocio: un pedido cancelado reintegra inventario y no es venta).
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_cliente_listar
    @q      NVARCHAR(120) = NULL,
    @activo BIT           = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @q_norm  NVARCHAR(120) = NULLIF(LTRIM(RTRIM(ISNULL(@q, N''))), N'');
    DECLARE @patron  NVARCHAR(126) = NULL;

    IF @q_norm IS NOT NULL
        SET @patron = N'%' + @q_norm + N'%';

    SELECT c.cliente_id,
           c.usuario_id,
           u.correo,
           c.nombre_completo,
           c.telefono,
           c.activo,
           c.fecha_registro,
           ISNULL(agg.total_pedidos, 0)               AS total_pedidos,
           ISNULL(agg.total_gastado, CAST(0 AS DECIMAL(12,2))) AS total_gastado
    FROM dbo.Cliente AS c
    INNER JOIN dbo.Usuario AS u ON u.usuario_id = c.usuario_id
    LEFT JOIN
    (
        SELECT p.cliente_id,
               CAST(COUNT(p.pedido_id) AS INT)                AS total_pedidos,
               CAST(ISNULL(SUM(p.total), 0) AS DECIMAL(12,2)) AS total_gastado
        FROM dbo.Pedido AS p
        WHERE p.estado_actual <> N'Cancelado'
        GROUP BY p.cliente_id
    ) AS agg ON agg.cliente_id = c.cliente_id
    WHERE (@q_norm IS NULL
           OR c.nombre_completo LIKE @patron
           OR u.correo LIKE @patron
           OR (c.telefono IS NOT NULL AND c.telefono LIKE @patron))
      AND (@activo IS NULL OR c.activo = @activo)
    ORDER BY c.nombre_completo ASC, c.cliente_id ASC;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_admin_listar_productos
--   @q NVARCHAR(120) = NULL, @activo BIT = NULL,
--   @categoria_id INT = NULL, @marca_id INT = NULL
--   Catálogo COMPLETO para el panel: incluye productos inactivos (a diferencia
--   de sp_buscar_productos, que sirve a la tienda y filtra activo = 1).
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_admin_listar_productos
    @q            NVARCHAR(120) = NULL,
    @activo       BIT           = NULL,
    @categoria_id INT           = NULL,
    @marca_id     INT           = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @q_norm  NVARCHAR(120) = NULLIF(LTRIM(RTRIM(ISNULL(@q, N''))), N'');
    DECLARE @patron  NVARCHAR(126) = NULL;

    IF @categoria_id IS NOT NULL AND @categoria_id <= 0
        THROW 50009, N'@categoria_id debe ser un entero > 0 cuando se informa.', 1;
    IF @marca_id IS NOT NULL AND @marca_id <= 0
        THROW 50009, N'@marca_id debe ser un entero > 0 cuando se informa.', 1;

    IF @q_norm IS NOT NULL
        SET @patron = N'%' + @q_norm + N'%';

    SELECT p.producto_id,
           p.sku,
           p.nombre,
           p.descripcion,
           p.requisitos,
           p.marca_id,
           m.nombre    AS marca,
           p.categoria_id,
           c.nombre    AS categoria,
           p.tipo_producto_id,
           tp.nombre   AS tipo_producto,
           tp.es_simulado,
           tp.requiere_codigo,
           p.plataforma_id,
           pla.nombre  AS plataforma,
           p.region_id,
           reg.codigo  AS region,
           p.precio_actual,
           p.precio_anterior,
           p.costo_actual,
           p.destacado,
           p.activo,
           ISNULL(inv.existencia, 0)   AS existencia,
           ISNULL(inv.stock_minimo, 0) AS stock_minimo,
           p.fecha_creacion
    FROM dbo.Producto AS p
    INNER JOIN dbo.Marca            AS m   ON m.marca_id          = p.marca_id
    INNER JOIN dbo.Categoria        AS c   ON c.categoria_id      = p.categoria_id
    INNER JOIN dbo.TipoProducto     AS tp  ON tp.tipo_producto_id = p.tipo_producto_id
    INNER JOIN dbo.Plataforma       AS pla ON pla.plataforma_id   = p.plataforma_id
    INNER JOIN dbo.RegionActivacion AS reg ON reg.region_id       = p.region_id
    LEFT JOIN dbo.Inventario        AS inv ON inv.producto_id     = p.producto_id
    WHERE (@q_norm IS NULL
           OR p.nombre LIKE @patron
           OR p.sku LIKE @patron
           OR m.nombre LIKE @patron
           OR c.nombre LIKE @patron
           OR tp.nombre LIKE @patron)
      AND (@activo IS NULL OR p.activo = @activo)
      AND (@categoria_id IS NULL OR p.categoria_id = @categoria_id)
      AND (@marca_id IS NULL OR p.marca_id = @marca_id)
    ORDER BY p.producto_id ASC;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_listar_movimientos_inventario
--   @producto_id INT = NULL, @tipo NVARCHAR(20) = NULL, @top INT = 100
--   Kardex para el panel de inventario: TOP (@top) movimientos más recientes,
--   con SKU/nombre del producto y el correo del usuario que los registró.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_listar_movimientos_inventario
    @producto_id INT           = NULL,
    @tipo        NVARCHAR(20)  = NULL,
    @top         INT           = 100
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @tipo_norm NVARCHAR(20) = NULLIF(LTRIM(RTRIM(ISNULL(@tipo, N''))), N'');

    IF @producto_id IS NOT NULL AND @producto_id <= 0
        THROW 50009, N'@producto_id debe ser un entero > 0 cuando se informa.', 1;
    IF @top IS NULL OR @top <= 0
        THROW 50009, N'@top debe ser un entero > 0 (por defecto 100).', 1;
    IF @tipo_norm IS NOT NULL
       AND @tipo_norm NOT IN (N'Entrada', N'Salida', N'Ajuste', N'Devolucion')
        THROW 50031, N'Tipo de movimiento no válido. Use Entrada, Salida, Ajuste o Devolucion.', 1;

    SELECT TOP (@top)
           mi.movimiento_id,
           mi.producto_id,
           p.sku,
           p.nombre    AS producto_nombre,
           mi.tipo,
           mi.signo,
           mi.cantidad,
           mi.usuario_id,
           u.correo    AS usuario_correo,
           mi.pedido_id,
           mi.motivo,
           mi.fecha
    FROM dbo.MovimientoInventario AS mi
    INNER JOIN dbo.Producto AS p ON p.producto_id = mi.producto_id
    INNER JOIN dbo.Usuario  AS u ON u.usuario_id  = mi.usuario_id
    WHERE (@producto_id IS NULL OR mi.producto_id = @producto_id)
      AND (@tipo_norm IS NULL OR mi.tipo = @tipo_norm)
    ORDER BY mi.fecha DESC, mi.movimiento_id DESC;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_auditoria_listar
--   @tipo NVARCHAR(20) = N'ambas', @top INT = 100
--   Auditoría generada por los triggers de sql/05_triggers.sql:
--     1) @tipo IN (N'precios', N'ambas') → resultset de auditoría de precios.
--     2) @tipo IN (N'estados', N'ambas') → resultset de auditoría de estados.
--   Con N'ambas' se devuelven DOS resultsets en ese orden.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_auditoria_listar
    @tipo NVARCHAR(20) = N'ambas',
    @top  INT          = 100
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @tipo_norm NVARCHAR(20) = NULLIF(LTRIM(RTRIM(ISNULL(@tipo, N''))), N'');

    IF @tipo_norm IS NULL OR @tipo_norm NOT IN (N'precios', N'estados', N'ambas')
        THROW 50009, N'@tipo inválido. Use N''precios'', N''estados'' o N''ambas''.', 1;
    IF @top IS NULL OR @top <= 0
        THROW 50009, N'@top debe ser un entero > 0 (por defecto 100).', 1;

    /* RESULTSET 1: cambios de precio (trg_auditoria_precio_producto) */
    IF @tipo_norm IN (N'precios', N'ambas')
    BEGIN
        SELECT TOP (@top)
               ap.auditoria_precio_id,
               ap.producto_id,
               p.sku,
               p.nombre    AS producto_nombre,
               ap.precio_anterior,
               ap.precio_nuevo,
               ap.usuario_id,
               u.correo    AS usuario_correo,
               ap.fecha_cambio
        FROM dbo.AuditoriaPrecioProducto AS ap
        INNER JOIN dbo.Producto AS p ON p.producto_id = ap.producto_id
        INNER JOIN dbo.Usuario  AS u ON u.usuario_id  = ap.usuario_id
        ORDER BY ap.fecha_cambio DESC, ap.auditoria_precio_id DESC;
    END;

    /* RESULTSET 2: cambios de estado (trg_auditoria_estado_pedido) */
    IF @tipo_norm IN (N'estados', N'ambas')
    BEGIN
        SELECT TOP (@top)
               ae.auditoria_estado_id,
               ae.pedido_id,
               cl.nombre_completo AS cliente_nombre,
               ae.estado_anterior,
               ae.estado_nuevo,
               ae.usuario_id,
               u.correo           AS usuario_correo,
               ae.fecha_cambio
        FROM dbo.AuditoriaEstadoPedido AS ae
        INNER JOIN dbo.Pedido  AS pd ON pd.pedido_id  = ae.pedido_id
        INNER JOIN dbo.Cliente AS cl ON cl.cliente_id = pd.cliente_id
        INNER JOIN dbo.Usuario AS u  ON u.usuario_id  = ae.usuario_id
        ORDER BY ae.fecha_cambio DESC, ae.auditoria_estado_id DESC;
    END;
END;
GO

-- ----------------------------------------------------------------------------
-- dbo.sp_direccion_gestionar
--   @accion NVARCHAR(15), @direccion_id INT, @cliente_id INT,
--   @etiqueta NVARCHAR(60) = NULL, @provincia NVARCHAR(60) = NULL,
--   @canton NVARCHAR(80) = NULL, @detalle NVARCHAR(255) = NULL,
--   @zona_envio_id INT = NULL, @es_principal BIT = NULL
--   Acciones N'ACTUALIZAR' y N'DESACTIVAR' sobre una dirección del PROPIO
--   cliente (se valida la propiedad, THROW 50005 si es de otro cliente).
--     * ACTUALIZAR: sólo modifica los campos informados; con @es_principal = 1
--       desmarca las demás direcciones del cliente DENTRO de la transacción
--       (sólo puede haber una principal activa por cliente).
--     * DESACTIVAR: baja lógica (activo = 0, es_principal = 0); es idempotente.
--   Devuelve la dirección resultante con los datos de su zona de envío.
-- ----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_direccion_gestionar
    @accion        NVARCHAR(15),
    @direccion_id  INT,
    @cliente_id    INT,
    @etiqueta      NVARCHAR(60)  = NULL,
    @provincia     NVARCHAR(60)  = NULL,
    @canton        NVARCHAR(80)  = NULL,
    @detalle       NVARCHAR(255) = NULL,
    @zona_envio_id INT           = NULL,
    @es_principal  BIT           = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @accion_norm    NVARCHAR(15)  = UPPER(LTRIM(RTRIM(ISNULL(@accion, N''))));
    DECLARE @etiqueta_norm  NVARCHAR(60)  = NULLIF(LTRIM(RTRIM(ISNULL(@etiqueta, N''))), N'');
    DECLARE @provincia_norm NVARCHAR(60)  = NULLIF(LTRIM(RTRIM(ISNULL(@provincia, N''))), N'');
    DECLARE @canton_norm    NVARCHAR(80)  = NULLIF(LTRIM(RTRIM(ISNULL(@canton, N''))), N'');
    DECLARE @detalle_norm   NVARCHAR(255) = NULLIF(LTRIM(RTRIM(ISNULL(@detalle, N''))), N'');
    DECLARE @activo_actual  BIT;

    IF @accion_norm NOT IN (N'ACTUALIZAR', N'DESACTIVAR')
        THROW 50050, N'Acción no válida para sp_direccion_gestionar. Use ACTUALIZAR o DESACTIVAR.', 1;
    IF @direccion_id IS NULL OR @direccion_id <= 0
        THROW 50009, N'@direccion_id es obligatorio (entero > 0).', 1;
    IF @cliente_id IS NULL OR @cliente_id <= 0
        THROW 50009, N'@cliente_id es obligatorio (entero > 0).', 1;

    SELECT @activo_actual = d.activo
    FROM dbo.Direccion AS d
    WHERE d.direccion_id = @direccion_id
      AND d.cliente_id = @cliente_id;

    IF @activo_actual IS NULL
        THROW 50005, N'La dirección no existe, está inactiva o pertenece a otro cliente.', 1;

    IF @accion_norm = N'ACTUALIZAR'
    BEGIN
        IF @etiqueta_norm IS NULL
           AND @provincia_norm IS NULL
           AND @canton_norm IS NULL
           AND @detalle_norm IS NULL
           AND @zona_envio_id IS NULL
           AND @es_principal IS NULL
            THROW 50009, N'No hay nada que actualizar: informe al menos un campo de la dirección.', 1;

        IF @activo_actual = 0
            THROW 50005, N'La dirección está inactiva: no se puede actualizar una dirección dada de baja.', 1;

        IF @zona_envio_id IS NOT NULL AND @zona_envio_id <= 0
            THROW 50009, N'@zona_envio_id debe ser un entero > 0 cuando se informa.', 1;
        IF @zona_envio_id IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM dbo.ZonaEnvio WHERE zona_id = @zona_envio_id AND activo = 1)
            THROW 50006, N'La zona de envío indicada no existe o está inactiva.', 1;

        BEGIN TRY
            BEGIN TRAN;

            IF @es_principal = 1
            BEGIN
                UPDATE dbo.Direccion
                SET es_principal = 0
                WHERE cliente_id = @cliente_id
                  AND direccion_id <> @direccion_id
                  AND es_principal = 1;
            END;

            UPDATE dbo.Direccion
            SET etiqueta      = COALESCE(@etiqueta_norm, etiqueta),
                provincia     = COALESCE(@provincia_norm, provincia),
                canton        = COALESCE(@canton_norm, canton),
                detalle       = COALESCE(@detalle_norm, detalle),
                zona_envio_id = COALESCE(@zona_envio_id, zona_envio_id),
                es_principal  = COALESCE(@es_principal, es_principal)
            WHERE direccion_id = @direccion_id
              AND cliente_id = @cliente_id;

            COMMIT TRAN;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK TRAN;
            THROW;
        END CATCH
    END
    ELSE
    BEGIN
        /* DESACTIVAR: baja lógica idempotente (nunca borra la fila). */
        UPDATE dbo.Direccion
        SET activo       = 0,
            es_principal = 0
        WHERE direccion_id = @direccion_id
          AND cliente_id = @cliente_id;
    END;

    SELECT d.direccion_id,
           d.cliente_id,
           d.etiqueta,
           d.provincia,
           d.canton,
           d.detalle,
           d.zona_envio_id,
           z.codigo   AS zona_codigo,
           z.nombre   AS zona_nombre,
           z.tarifa   AS tarifa_envio,
           d.es_principal,
           d.activo
    FROM dbo.Direccion AS d
    INNER JOIN dbo.ZonaEnvio AS z ON z.zona_id = d.zona_envio_id
    WHERE d.direccion_id = @direccion_id
      AND d.cliente_id = @cliente_id;
END;
GO

/* ============================================================================
   BLOQUE 8 · PERMISOS DE MÍNIMO PRIVILEGIO (contrato §1.5)
   ----------------------------------------------------------------------------
   La aplicación accede EXCLUSIVAMENTE por procedimientos almacenados: se
   otorga EXECUTE sobre cada SP al rol rl_vortex_app (creado en 01_esquema.sql)
   y NO se otorgan permisos directos sobre las tablas base.
============================================================================ */

GRANT EXECUTE ON dbo.sp_marca_crud                      TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_categoria_crud                  TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_crear_producto                  TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_actualizar_producto             TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_desactivar_producto             TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_registrar_cliente               TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_cliente_actualizar              TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_listar_direcciones              TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_direccion_crear                 TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_buscar_productos                TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_obtener_producto                TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_facetas_catalogo                TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_listar_zonas_envio              TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_carrito_obtener                 TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_carrito_agregar                 TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_carrito_actualizar              TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_carrito_eliminar                TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_carrito_zona_envio              TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_validar_promocion               TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_carrito_aplicar_promocion       TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_confirmar_pedido                TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_checkout_confirmar              TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_cambiar_estado_pedido           TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_cancelar_pedido                 TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_registrar_movimiento_inventario TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_crear_resena                    TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_listar_pedidos_cliente          TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_obtener_detalle_pedido          TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_biblioteca_digital_cliente      TO rl_vortex_app;
-- BLOQUE 7B · soporte de autenticación, administración y direcciones (6)
GRANT EXECUTE ON dbo.sp_usuario_obtener_por_correo      TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_cliente_listar                  TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_admin_listar_productos          TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_listar_movimientos_inventario   TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_auditoria_listar                TO rl_vortex_app;
GRANT EXECUTE ON dbo.sp_direccion_gestionar             TO rl_vortex_app;
GO

PRINT N'03_procedimientos.sql: 35 procedimientos creados y EXECUTE otorgado a rl_vortex_app.';
GO
