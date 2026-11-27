/* ============================================================================
   VÓRTEX — sql/05_triggers.sql  (Worker S3: Procs & Triggers)
   Motor destino : Microsoft SQL Server 2022 · Base de datos: VortexDB
   Contrato      : docs/SQL_CONTRACT.md §5 (ES LEY).
   ----------------------------------------------------------------------------
   TRIGGERS MULTI-FILA (100 % basados en conjuntos)
   Los dos triggers están escritos con JOIN entre INSERTED y DELETED: nunca usan
   variables escalares ni cursores, por lo que funcionan igual con un UPDATE de
   1 fila o con un UPDATE masivo de N filas (un trigger que asume "una sola fila"
   es el error clásico de auditoría en SQL Server: pierde eventos o los duplica).
   Ambos leen el usuario responsable desde SESSION_CONTEXT(N'usuario_id'), que
   los SPs de sql/03_procedimientos.sql fijan ANTES de cada UPDATE, con
   COALESCE(TRY_CAST(...), 1) como respaldo (usuario_id 1 = ADMIN semilla).
   ----------------------------------------------------------------------------
   ORDEN DE EJECUCIÓN: este script se ejecuta DESPUÉS de 01, 02, 03 y 04
   (y antes de 06). Los triggers afectan a dbo.Producto y dbo.Pedido, cuyas
   columnas ya existen desde 01_esquema.sql.
   Codificación: UTF-8 (SSMS o sqlcmd -f 65001).
============================================================================ */

IF DB_ID(N'VortexDB') IS NULL
BEGIN
    ;THROW 50098, N'La base de datos VortexDB no existe. Ejecute primero sql/01_esquema.sql.', 1;
END
GO

USE VortexDB;
GO

-- Opciones capturadas en cada módulo (obligatorias para tablas con índices
-- filtrados, como dbo.CodigoDigital, y para las vistas que se crean antes).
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
   1) dbo.trg_auditoria_precio_producto  (ON dbo.Producto AFTER UPDATE)
   ----------------------------------------------------------------------------
   Registra en dbo.AuditoriaPrecioProducto cada cambio REAL de precio_actual.

   Detalles de implementación que importan:
     * SET NOCOUNT ON como primera sentencia del cuerpo (evita que los
       "n rows affected" rompan a los clientes que encadenan resultsets).
     * IF UPDATE(precio_actual): sólo se evalúa el resto cuando la columna de
       precio figura en la lista SET del UPDATE; si el UPDATE toca únicamente
       nombre/activo, el trigger no hace trabajo alguno.
     * JOIN INSERTED i ON i.producto_id = d.id: 100 % multi-fila (conjuntos),
       sin variables ni cursores. Un UPDATE masivo de precios genera exactamente
       una fila de auditoría por producto modificado.
     * i.precio_actual <> d.precio_actual: descarta los UPDATE que escriben el
       mismo valor (no hay "cambio" que auditar).
     * usuario_id = COALESCE(TRY_CAST(SESSION_CONTEXT(N'usuario_id') AS INT), 1)
       con TRY_CAST porque SESSION_CONTEXT devuelve sql_variant: si nadie fijó el
       contexto (o quedó un valor no numérico) cae al usuario 1 (ADMIN semilla),
       en lugar de romper la transacción del llamador.
============================================================================ */
CREATE OR ALTER TRIGGER dbo.trg_auditoria_precio_producto
ON dbo.Producto
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF UPDATE(precio_actual)
    BEGIN
        INSERT INTO dbo.AuditoriaPrecioProducto
            (producto_id, precio_anterior, precio_nuevo, usuario_id)
        SELECT d.producto_id,
               d.precio_actual,
               i.precio_actual,
               COALESCE(TRY_CAST(SESSION_CONTEXT(N'usuario_id') AS INT), 1)
        FROM INSERTED AS i
        INNER JOIN DELETED AS d ON d.producto_id = i.producto_id
        WHERE i.precio_actual <> d.precio_actual;
    END;
END;
GO

/* ============================================================================
   2) dbo.trg_auditoria_estado_pedido  (ON dbo.Pedido AFTER UPDATE)
   ----------------------------------------------------------------------------
   Registra en dbo.AuditoriaEstadoPedido cada cambio REAL de estado_actual.

   Notas:
     * estado_anterior/estado_nuevo son NOT NULL en la tabla de auditoría, y el
       filtro i.estado_actual <> d.estado_actual garantiza que ambos difieren
       (ambas columnas del pedido son NOT NULL, así que no puede colarse NULL).
     * Multi-fila con JOIN INSERTED/DELETED: un UPDATE que cambie el estado de
       N pedidos a la vez deja N filas de auditoría, una por pedido.
     * El trigger NO modifica dbo.Pedido (no hay recursión): sólo INSERTA en la
       tabla de auditoría. La base no tiene RECURSIVE_TRIGGERS activado por
       defecto, pero aun estando activo no habría recursión porque el INSERT va
       a otra tabla.
     * usuario_id = COALESCE(TRY_CAST(SESSION_CONTEXT(N'usuario_id') AS INT), 1).
============================================================================ */
CREATE OR ALTER TRIGGER dbo.trg_auditoria_estado_pedido
ON dbo.Pedido
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF UPDATE(estado_actual)
    BEGIN
        INSERT INTO dbo.AuditoriaEstadoPedido
            (pedido_id, estado_anterior, estado_nuevo, usuario_id)
        SELECT d.pedido_id,
               d.estado_actual,
               i.estado_actual,
               COALESCE(TRY_CAST(SESSION_CONTEXT(N'usuario_id') AS INT), 1)
        FROM INSERTED AS i
        INNER JOIN DELETED AS d ON d.pedido_id = i.pedido_id
        WHERE i.estado_actual <> d.estado_actual;
    END;
END;
GO

/* ============================================================================
   VERIFICACIÓN DE LOS DOS TRIGGERS
   ----------------------------------------------------------------------------
   Se confirma que ambos existen y que están habilitados. Es informativo:
   si algo faltara, la salida lo mostrará con existe = 0.
============================================================================ */
SELECT t.name                          AS trigger_name,
       OBJECT_NAME(t.parent_id)        AS tabla,
       t.is_disabled,
       t.is_instead_of_trigger,
       CASE WHEN t.is_disabled = 0 AND t.is_instead_of_trigger = 0
            THEN CAST(1 AS BIT) ELSE CAST(0 AS BIT) END AS activo_after_trigger
FROM sys.triggers AS t
WHERE t.name IN (N'trg_auditoria_precio_producto', N'trg_auditoria_estado_pedido')
ORDER BY t.name;
GO

PRINT N'05_triggers.sql: 2 triggers de auditoría multi-fila creados (Producto y Pedido).';
GO
