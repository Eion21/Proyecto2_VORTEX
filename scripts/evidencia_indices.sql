/* ============================================================================
   VÓRTEX — scripts/evidencia_indices.sql
   ----------------------------------------------------------------------------
   PROPÓSITO
     Generar la EVIDENCIA de impacto de rendimiento de los 6 índices no
     agrupados obligatorios de docs/SQL_CONTRACT.md §1.4, para la documentación
     técnica del Proyecto II de Bases de Datos.

     Para cada índice se ejecuta DOS VECES la MISMA consulta representativa:
       1) con el índice disponible  -> el optimizador debería resolver por
          Seek (o por Scan acotado del índice) y leer pocas páginas;
       2) con WITH (INDEX(0))       -> fuerza el acceso a la tabla base
          (clustered index scan / heap), que es el escenario "sin índice".
     Con SET STATISTICS IO ON, SQL Server publica en la pestaña "Mensajes" la
     tabla de lecturas lógicas por objeto (logical reads, physical reads,
     read-ahead reads). La comparación de "logical reads" entre ambos bloques
     es el número que se cita como evidencia.

   CÓMO EJECUTARLA (sqlcmd, como sa, contra VortexDB ya cargada)
     docker exec -i vortex-mssql /opt/mssql-tools18/bin/sqlcmd \
       -S localhost -U sa -P "<SA_PASSWORD>" -C -I -b -f 65001 \
       < scripts/evidencia_indices.sql

   NOTAS
     - Cero dependencias de la aplicación: sólo tablas y datos semilla.
     - Es de SÓLO LECTURA: no inserta, no actualiza, no borra y no abre
       transacción, así que puede repetirse sin alterar la demo.
     - Los valores de los filtros (categoria_id = 5, marca_id = 1,
       producto_id = 1, estado N'Entregado', año 2026) existen en los datos
       semilla de sql/02_datos.sql.
     - Nota sobre el índice FILTRADO (IX_CodigoDigital_Disponible): el hint
       WITH (INDEX(0)) puede ser IGNORADO por el optimizador cuando una
       condición del WHERE sólo es resoluble por el índice filtrado. Si el
       segundo bloque muestra las mismas lecturas que el primero, el hint no se
       aplicó; se deja la consulta tal cual para no falsear la medición.
     - Codificación: UTF-8.
============================================================================ */

USE VortexDB;
GO

SET NOCOUNT ON;
GO

/* ============================================================================
   1/6 · IX_Producto_Filtros
   Clave (activo, categoria_id, marca_id, tipo_producto_id, precio_actual)
   INCLUDE (nombre, sku, plataforma_id, region_id)
   ----------------------------------------------------------------------------
   Consulta representativa: filtros combinados de catálogo (facetas) + rango
   de precio. La proyección queda CUBIERTA por el INCLUDE, de modo que con
   índice no debería aparecer Key Lookup sobre dbo.Producto.
   ----------------------------------------------------------------------------
   Nota sobre los datos semilla: los 5 productos de la categoría 5
   ("Cosméticos y Skins") pertenecen todos al tipo 3 y a las marcas 2, 6, 8, 9
   y 10, así que la combinación (categoria_id = 5, marca_id = 1,
   tipo_producto_id = 1) no devuelve filas. La comparación sigue siendo válida
   como medición de ACCESO: el bloque sin índice recorre la tabla base completa
   y el bloque con índice resuelve por Seek del predicado igualmente. Para
   medir con filas devueltas, cambiá el filtro por la combinación que sí existe
   en los datos semilla:
       WHERE activo = 1 AND categoria_id = 5 AND marca_id = 2
         AND tipo_producto_id = 3 AND precio_actual BETWEEN 3500 AND 26000;
   (devuelve VX-SKN-NUC-STM-GL, precio 4500.00).
============================================================================ */
PRINT N'════ IX_Producto_Filtros : CON índice ════';
GO
SET STATISTICS IO ON;
SELECT producto_id, nombre, sku, plataforma_id, region_id
FROM dbo.Producto
WHERE activo = 1
  AND categoria_id = 5
  AND marca_id = 1
  AND tipo_producto_id = 1
  AND precio_actual BETWEEN 3500 AND 26000;
SET STATISTICS IO OFF;
GO

PRINT N'════ IX_Producto_Filtros : SIN índice (INDEX(0)) ════';
GO
SET STATISTICS IO ON;
SELECT producto_id, nombre, sku, plataforma_id, region_id
FROM dbo.Producto WITH (INDEX(0))
WHERE activo = 1
  AND categoria_id = 5
  AND marca_id = 1
  AND tipo_producto_id = 1
  AND precio_actual BETWEEN 3500 AND 26000;
SET STATISTICS IO OFF;
GO

/* ============================================================================
   2/6 · IX_Pedido_Fecha_Estado
   Clave (estado_actual, fecha_pedido) INCLUDE (cliente_id, total)
   ----------------------------------------------------------------------------
   Consulta representativa: pedidos de un estado en un rango de fechas
   (base de los reportes R4/R9/R10 y de dbo.vw_resumen_comercial).
============================================================================ */
PRINT N'════ IX_Pedido_Fecha_Estado : CON índice ════';
GO
SET STATISTICS IO ON;
SELECT pedido_id, cliente_id, total
FROM dbo.Pedido
WHERE estado_actual = N'Entregado'
  AND fecha_pedido >= '2026-01-01'
  AND fecha_pedido < '2026-12-31';
SET STATISTICS IO OFF;
GO

PRINT N'════ IX_Pedido_Fecha_Estado : SIN índice (INDEX(0)) ════';
GO
SET STATISTICS IO ON;
SELECT pedido_id, cliente_id, total
FROM dbo.Pedido WITH (INDEX(0))
WHERE estado_actual = N'Entregado'
  AND fecha_pedido >= '2026-01-01'
  AND fecha_pedido < '2026-12-31';
SET STATISTICS IO OFF;
GO

/* ============================================================================
   3/6 · IX_DetallePedido_Producto
   Clave (producto_id) INCLUDE (pedido_id, cantidad, precio_unitario_historico,
   costo_unitario_historico, subtotal_linea)
   ----------------------------------------------------------------------------
   Consulta representativa: todas las líneas vendidas de un producto, con las
   columnas históricas que usan los reportes de ventas y rentabilidad
   (R1/R2/R3/R5/R7). Es el patrón exacto del INCLUDE: no requiere Key Lookup.
============================================================================ */
PRINT N'════ IX_DetallePedido_Producto : CON índice ════';
GO
SET STATISTICS IO ON;
SELECT pedido_id, cantidad, precio_unitario_historico
FROM dbo.DetallePedido
WHERE producto_id = 1;
SET STATISTICS IO OFF;
GO

PRINT N'════ IX_DetallePedido_Producto : SIN índice (INDEX(0)) ════';
GO
SET STATISTICS IO ON;
SELECT pedido_id, cantidad, precio_unitario_historico
FROM dbo.DetallePedido WITH (INDEX(0))
WHERE producto_id = 1;
SET STATISTICS IO OFF;
GO

/* ============================================================================
   4/6 · IX_CodigoDigital_Disponible  (ÍNDICE FILTRADO, WHERE estado = N'Disponible')
   Clave (producto_id, estado)
   ----------------------------------------------------------------------------
   Consulta representativa: reserva de claves disponibles de un producto, el
   camino caliente de dbo.sp_confirmar_pedido (UPDLOCK, READPAST) y de
   dbo.sp_cambiar_estado_pedido.
   ----------------------------------------------------------------------------
   AVISO: WITH (INDEX(0)) sobre una consulta cuya condición encaja con el
   filtro del índice puede ser IGNORADO por el optimizador; en ese caso los dos
   bloques mostrarán lecturas parecidas. Se deja la consulta tal cual para no
   inducir una medición artificial.
============================================================================ */
PRINT N'════ IX_CodigoDigital_Disponible : CON índice ════';
GO
SET STATISTICS IO ON;
SELECT TOP (20) codigo_id, producto_id
FROM dbo.CodigoDigital
WHERE estado = N'Disponible'
  AND producto_id = 1;
SET STATISTICS IO OFF;
GO

PRINT N'════ IX_CodigoDigital_Disponible : SIN índice (INDEX(0)) ════';
GO
SET STATISTICS IO ON;
SELECT TOP (20) codigo_id, producto_id
FROM dbo.CodigoDigital WITH (INDEX(0))
WHERE estado = N'Disponible'
  AND producto_id = 1;
SET STATISTICS IO OFF;
GO

/* ============================================================================
   5/6 · IX_MovimientoInventario_Producto_Fecha
   Clave (producto_id, fecha DESC)
   ----------------------------------------------------------------------------
   Consulta representativa: kardex de un producto (últimos movimientos primero),
   usada por R6 y por las auditorías de inventario. Con el índice, las hojas se
   recorren en orden DESC de fecha: se evita el Sort y el Scan completo de la
   bitácora.
============================================================================ */
PRINT N'════ IX_MovimientoInventario_Producto_Fecha : CON índice ════';
GO
SET STATISTICS IO ON;
SELECT TOP (50) movimiento_id, fecha
FROM dbo.MovimientoInventario
WHERE producto_id = 1
ORDER BY fecha DESC;
SET STATISTICS IO OFF;
GO

PRINT N'════ IX_MovimientoInventario_Producto_Fecha : SIN índice (INDEX(0)) ════';
GO
SET STATISTICS IO ON;
SELECT TOP (50) movimiento_id, fecha
FROM dbo.MovimientoInventario WITH (INDEX(0))
WHERE producto_id = 1
ORDER BY fecha DESC;
SET STATISTICS IO OFF;
GO

/* ============================================================================
   6/6 · IX_Resena_Producto
   Clave (producto_id) INCLUDE (calificacion)
   ----------------------------------------------------------------------------
   Consulta representativa: reseñas de un producto y cálculo de
   calificacion_promedio / total_resenas de dbo.vw_catalogo_disponible y de
   dbo.sp_obtener_producto. El INCLUDE (calificacion) cubre el AVG/COUNT.
============================================================================ */
PRINT N'════ IX_Resena_Producto : CON índice ════';
GO
SET STATISTICS IO ON;
SELECT resena_id, calificacion
FROM dbo.Resena
WHERE producto_id = 1;
SET STATISTICS IO OFF;
GO

PRINT N'════ IX_Resena_Producto : SIN índice (INDEX(0)) ════';
GO
SET STATISTICS IO ON;
SELECT resena_id, calificacion
FROM dbo.Resena WITH (INDEX(0))
WHERE producto_id = 1;
SET STATISTICS IO OFF;
GO

PRINT N'=== FIN EVIDENCIA DE ÍNDICES ===';
GO
