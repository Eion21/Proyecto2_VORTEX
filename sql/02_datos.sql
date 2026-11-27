/* ==========================================================================
   VORTEX - Proyecto 2 Bases de Datos | SQL Server 2022
   sql/02_datos.sql  (worker S2 - Seed Data)
   --------------------------------------------------------------------------
   Datos 100 % ficticios y deterministicos. IDs congelados del contrato
   docs/SQL_CONTRACT.md seccion 2. Todos los montos derivados (Pedido, Pago,
   Inventario, CodigoDigital) se calculan por conjuntos dentro del mismo batch
   y el bloque final de aserciones revierte todo si algo no concilia.
   Ejecutar DESPUES de sql/01_esquema.sql.
   ========================================================================== */

USE VortexDB;
GO

SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO

PRINT N'=== VORTEX :: carga de datos semilla (02_datos.sql) ===';
GO

BEGIN TRY
    BEGIN TRANSACTION;

    /* -- 0. Guarda de idempotencia --------------------------------------
       Los IDs semilla estan congelados porque IDENTITY empieza en 1, asi
       que este script exige una base recien creada por sql/01_esquema.sql. */
    DECLARE @filas_preexistentes INT =
        (SELECT COUNT(*) FROM dbo.Rol) + (SELECT COUNT(*) FROM dbo.Producto);
    IF @filas_preexistentes > 0
        BEGIN
            ;THROW 51100, N'02_datos.sql requiere una base vacia: ejecute 01_esquema.sql antes (los IDs semilla estan congelados).', 1;
        END;

    /* ── 1. Roles (ID 1 = ADMIN, 2 = CLIENTE) ────────────────────────── */
    INSERT INTO dbo.Rol (nombre, descripcion) VALUES
        (N'ADMIN',   N'Acceso total: catalogo, inventario, pedidos, reportes y auditoria.'),
        (N'CLIENTE', N'Compra en la tienda, administra su carrito, direcciones y biblioteca digital.');

    /* ── 2. Usuarios (1..2 ADMIN, 3..22 CLIENTE) ──────────────────────── */
    /* password_hash simulado con formato Argon2id (>= 60 caracteres, nunca texto plano) */
    INSERT INTO dbo.Usuario (correo, password_hash, rol_id, activo, fecha_creacion) VALUES
        (N'admin@vortex.cr', N'$argon2id$v=19$m=65536,t=3,p=1$25f43b1486ad95a1$dc90cf07de907ccc64636ceddb38e552', 1, 1, CAST(N'2026-01-02 08:11:00' AS DATETIME2(0))),
        (N'ops@vortex.cr', N'$argon2id$v=19$m=65536,t=3,p=1$1c142b2d01aa34e9$dbc4579ae2b3ab293213f42bb852706e', 1, 1, CAST(N'2026-01-02 08:12:00' AS DATETIME2(0))),
        (N'valeria.rodriguez@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$006fee7c2c0dfb8a$a92b3b591161beb06d79105e967ab2f0', 2, 1, CAST(N'2026-01-02 09:01:00' AS DATETIME2(0))),
        (N'mauricio.quesada@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$4c1aa179fdbe6290$156aa6c2167fcd7920afee30a56e546b', 2, 1, CAST(N'2026-01-02 09:02:00' AS DATETIME2(0))),
        (N'karla.montero@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$16745c339934e65b$8218ba0e95a8ff4cf25ba2072eb99ba1', 2, 1, CAST(N'2026-01-02 09:03:00' AS DATETIME2(0))),
        (N'diego.alfaro@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$0309aac1a3a285f9$ed5f81a89734d4b9633981ea16ab28bb', 2, 1, CAST(N'2026-01-02 09:04:00' AS DATETIME2(0))),
        (N'paola.vega@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$e007f1ba2bec68d4$8f689054a8255200a779cb5363a4657f', 2, 1, CAST(N'2026-01-02 09:05:00' AS DATETIME2(0))),
        (N'esteban.cordero@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$1639a3e8b91fa2b5$757963ea024a62ee850262922054527f', 2, 1, CAST(N'2026-01-02 09:06:00' AS DATETIME2(0))),
        (N'andrea.salas@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$081ed8f164445916$935c45f197c5fa1038f2ed8ff78aaaf6', 2, 1, CAST(N'2026-01-02 09:07:00' AS DATETIME2(0))),
        (N'federico.zuniga@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$1d7c24d63ae231cb$8a513db2195d79d70caa51920252b644', 2, 1, CAST(N'2026-01-02 09:08:00' AS DATETIME2(0))),
        (N'josep.solano@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$af3a188122f22e09$1a32b692c98081393ee86493ef2b40db', 2, 1, CAST(N'2026-01-02 09:09:00' AS DATETIME2(0))),
        (N'mariaf.rojas@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$998562e17fe7d328$fb1df9492d78483f6868456a5360ee7e', 2, 1, CAST(N'2026-01-02 09:10:00' AS DATETIME2(0))),
        (N'luisd.araya@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$4493c2e971d05519$1bf661c98e80651e20234bf57d2b79ec', 2, 1, CAST(N'2026-01-02 09:11:00' AS DATETIME2(0))),
        (N'sofia.cambronero@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$e6102722ca98e210$0b56e4947214908e05b2322497dd9070', 2, 1, CAST(N'2026-01-02 09:12:00' AS DATETIME2(0))),
        (N'andres.fallas@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$c91f419401ac7de2$df54e123270040b9c80fb4f8643029db', 2, 1, CAST(N'2026-01-02 09:13:00' AS DATETIME2(0))),
        (N'gabriela.urena@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$32174f3699821fa5$7e6dc128cfaeefb0501c65d7dd7928d1', 2, 1, CAST(N'2026-01-02 09:14:00' AS DATETIME2(0))),
        (N'oscar.jimenez@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$9832b8d0089076ed$6ab00c468a3ceddd927b3b1f9722aeed', 2, 1, CAST(N'2026-01-02 09:15:00' AS DATETIME2(0))),
        (N'melissa.chacon@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$3e62eeac552b781a$db6fe1ea684e915a7076d91300240a0e', 2, 1, CAST(N'2026-01-02 09:16:00' AS DATETIME2(0))),
        (N'rodrigo.villalobos@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$22760de0c11a5782$643e7b6a5f6c2cf76f6dab41c3bc99fd', 2, 1, CAST(N'2026-01-02 09:17:00' AS DATETIME2(0))),
        (N'daniela.campos@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$65ea41e0d5a7e5f4$6acc059d17334e83ad18ae2e06bff243', 2, 1, CAST(N'2026-01-02 09:18:00' AS DATETIME2(0))),
        (N'jorge.segura@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$b1e410f9a1f661e8$9ca50fe06e196e1276a3e7c353b85752', 2, 1, CAST(N'2026-01-02 09:19:00' AS DATETIME2(0))),
        (N'priscilla.mora@ejemplo.cr', N'$argon2id$v=19$m=65536,t=3,p=1$b00bf644d4d6e770$6a3710c9c405295d63ae7a09554a3803', 2, 1, CAST(N'2026-01-02 09:20:00' AS DATETIME2(0)));

    /* ── 3. Clientes (1..20 -> usuario_id 3..22, ficticios costarricenses) ── */
    INSERT INTO dbo.Cliente (usuario_id, nombre_completo, telefono, activo, fecha_registro) VALUES
        (3, N'Valeria Rodríguez Solano', N'8412-5567', 1, CAST(N'2026-01-03 10:01:00' AS DATETIME2(0))),
        (4, N'Mauricio Quesada Vargas', N'8723-1198', 1, CAST(N'2026-01-03 10:02:00' AS DATETIME2(0))),
        (5, N'Karla Montero Jiménez', N'8345-7721', 1, CAST(N'2026-01-03 10:03:00' AS DATETIME2(0))),
        (6, N'Diego Alfaro Brenes', N'8891-4432', 1, CAST(N'2026-01-03 10:04:00' AS DATETIME2(0))),
        (7, N'Paola Vega Chaves', N'8576-2204', 1, CAST(N'2026-01-03 10:05:00' AS DATETIME2(0))),
        (8, N'Esteban Cordero Rojas', N'8765-3311', 1, CAST(N'2026-01-03 10:06:00' AS DATETIME2(0))),
        (9, N'Andrea Salas Murillo', N'8401-9987', 1, CAST(N'2026-01-03 10:07:00' AS DATETIME2(0))),
        (10, N'Federico Zúñiga Arguedas', N'8620-4478', 1, CAST(N'2026-01-03 10:08:00' AS DATETIME2(0))),
        (11, N'José Pablo Solano Mora', N'8311-7766', 1, CAST(N'2026-01-03 10:09:00' AS DATETIME2(0))),
        (12, N'María Fernanda Rojas Castro', N'8954-1123', 1, CAST(N'2026-01-03 10:10:00' AS DATETIME2(0))),
        (13, N'Luis Diego Araya Peña', N'8487-6630', 1, CAST(N'2026-01-03 10:11:00' AS DATETIME2(0))),
        (14, N'Sofía Cambronero Ruiz', N'8790-2255', 1, CAST(N'2026-01-03 10:12:00' AS DATETIME2(0))),
        (15, N'Andrés Fallas Céspedes', N'8604-3397', 1, CAST(N'2026-01-03 10:13:00' AS DATETIME2(0))),
        (16, N'Gabriela Ureña Badilla', N'8423-8811', 1, CAST(N'2026-01-03 10:14:00' AS DATETIME2(0))),
        (17, N'Óscar Emilio Jiménez Vega', N'8755-9042', 1, CAST(N'2026-01-03 10:15:00' AS DATETIME2(0))),
        (18, N'Melissa Chacón Serrano', N'8338-7712', 1, CAST(N'2026-01-03 10:16:00' AS DATETIME2(0))),
        (19, N'Rodrigo Villalobos Cruz', N'8812-4456', 1, CAST(N'2026-01-03 10:17:00' AS DATETIME2(0))),
        (20, N'Daniela Campos Herrera', N'8477-3321', 1, CAST(N'2026-01-03 10:18:00' AS DATETIME2(0))),
        (21, N'Jorge Andrés Segura Mora', N'8690-5514', 1, CAST(N'2026-01-03 10:19:00' AS DATETIME2(0))),
        (22, N'Priscilla Mora Salazar', N'8523-6644', 1, CAST(N'2026-01-03 10:20:00' AS DATETIME2(0)));

    /* ── 4. Zonas de envio (1 = DIGITAL 0, 2 = GAM 2500, 3 = RESTO 4000) ── */
    INSERT INTO dbo.ZonaEnvio (codigo, nombre, tarifa, activo) VALUES
        (N'DIGITAL', N'Digital (₡0)',   CAST(0.00    AS DECIMAL(12,2)), 1),
        (N'GAM',     N'GAM',             CAST(2500.00 AS DECIMAL(12,2)), 1),
        (N'RESTO',   N'Resto del País',  CAST(4000.00 AS DECIMAL(12,2)), 1);

    /* ── 5. Direcciones (1..20 principales + 21..28 secundarias) ───────── */
    INSERT INTO dbo.Direccion (cliente_id, etiqueta, provincia, canton, detalle, zona_envio_id, es_principal, activo) VALUES
        (1, N'Principal', N'San José', N'San José', N'Casa de dos plantas color crema, 200 m norte del parque Central, frente a la pulpería El Trébol.', 2, 1, 1),
        (2, N'Principal', N'Heredia', N'Heredia', N'Condominio Los Cafetales, casa 14, portón negro, segundo callejón a mano derecha.', 2, 1, 1),
        (3, N'Principal', N'Alajuela', N'Alajuela', N'Apartamento 3B del edificio azul, 150 m sur de la iglesia del Carmen.', 2, 1, 1),
        (4, N'Principal', N'Cartago', N'Cartago', N'Casa esquinera con rejas blancas, 300 m este de la Basílica, calle sin salida.', 2, 1, 1),
        (5, N'Principal', N'San José', N'Escazú', N'Residencial Altos del Este, torre B, apartamento 902; dejar con el guarda si no hay respuesta.', 2, 1, 1),
        (6, N'Principal', N'Puntarenas', N'Puntarenas', N'Casa de madera con techo de zinc, 100 m del muelle principal, junto al taller mecánico.', 3, 1, 1),
        (7, N'Principal', N'Guanacaste', N'Liberia', N'Finca La Esperanza, portón de tubo a 2 km de la plaza de deportes, entrada de lastre.', 3, 1, 1),
        (8, N'Principal', N'Limón', N'Limón', N'Casa rosada frente a la escuela central, segundo piso, escalera exterior.', 3, 1, 1),
        (9, N'Principal', N'San José', N'Desamparados', N'Villa Nueva, calle Los Almendros, casa 27, rótulo azul sobre el portón.', 2, 1, 1),
        (10, N'Principal', N'Heredia', N'Barva', N'Barrio Santa Lucía, 75 m oeste del salón comunal, casa con balcón de madera.', 2, 1, 1),
        (11, N'Principal', N'Alajuela', N'Grecia', N'Urbanización El Carretero, lote 18, frente a la cancha de fútbol.', 2, 1, 1),
        (12, N'Principal', N'Puntarenas', N'Quepos', N'Cabinas Mar Abierto, apartamento 2, camino de lastre 400 m al sur del supermercado.', 3, 1, 1),
        (13, N'Principal', N'San José', N'Moravia', N'Casa gris con portón verde, 50 m norte del centro educativo, calle 3.', 2, 1, 1),
        (14, N'Principal', N'Cartago', N'Tres Ríos', N'Condominio Ribera, casa 7, entrada por la calle lateral del taller.', 2, 1, 1),
        (15, N'Principal', N'Guanacaste', N'Nicoya', N'Casa de esquina con pared celeste, 200 m oeste del parque, contiguo a la soda Doña Rosa.', 3, 1, 1),
        (16, N'Principal', N'Limón', N'Guápiles', N'Barrio San Isidro, casa 12, 300 m este del puente del río, portón blanco.', 3, 1, 1),
        (17, N'Principal', N'Heredia', N'Santo Domingo', N'Calle Los Ángeles, casa 5, frente a la panadería La Espiga.', 2, 1, 1),
        (18, N'Principal', N'San José', N'Goicoechea', N'Apartamento 8 del edificio mostaza, 100 m sur del parque de Guadalupe.', 2, 1, 1),
        (19, N'Principal', N'Alajuela', N'San Ramón', N'Residencial Las Brisas, casa 22, portón negro con números dorados.', 2, 1, 1),
        (20, N'Principal', N'Puntarenas', N'Esparza', N'Casa blanca con techo rojo, 150 m este de la escuela, junto a la tapia de ladrillo.', 3, 1, 1),
        (2, N'Oficina', N'San José', N'San José', N'Oficina 4 del edificio Meridiano, piso 3, avenida central; recibir de 8 a 17 h.', 2, 0, 1),
        (5, N'Casa de mamá', N'Guanacaste', N'Santa Cruz', N'Casa de tejado naranja, 300 m norte de la escuela de Santa Cruz, portón corredizo.', 3, 0, 1),
        (9, N'Trabajo', N'Puntarenas', N'Puntarenas', N'Soda El Puerto, planta alta, 50 m del muelle, preguntar por don Rodrigo.', 3, 0, 1),
        (11, N'Bodega', N'San José', N'Alajuelita', N'Bodega 6 del grupo industrial, calle 4, portón metálico con rótulo B-6.', 2, 0, 1),
        (6, N'Oficina', N'San José', N'San José', N'Coworking Vórtice, módulo 12, tercer piso, entrada por la escalera del pasaje.', 2, 0, 1),
        (7, N'Casa de campo', N'Guanacaste', N'Bagaces', N'Finca El Ocotal, 1,5 km al este de la plaza, casa con corredor de madera.', 3, 0, 1),
        (12, N'Apartamento', N'San José', N'Tibás', N'Torre Íbice, apartamento 15 C, sonar en recepción antes de subir.', 2, 0, 1),
        (15, N'Taller', N'Cartago', N'Paraíso', N'Taller mecánico Los Pinos, 200 m oeste del cementerio central, portón azul.', 2, 0, 1);

    /* ── 6. Metodos de pago simulados ─────────────────────────────────── */
    INSERT INTO dbo.MetodoPago (nombre, activo) VALUES
        (N'Tarjeta Simulada', 1),
        (N'SINPE Simulado', 1),
        (N'Saldo VÓRTEX', 1);

    /* ── 7. Marcas (10 exactas del contrato, IDs 1..10) ────────────────── */
    INSERT INTO dbo.Marca (nombre, pais, activo) VALUES
        (N'NORTHFALL STUDIO', N'Canadá', 1),
        (N'ESTUDIO MARGEN', N'Costa Rica', 1),
        (N'ÓRBITA NUEVE', N'España', 1),
        (N'VÓRTEX', N'Costa Rica', 1),
        (N'ARCADIA COSTA', N'Costa Rica', 1),
        (N'NIEBLA LABS', N'Uruguay', 1),
        (N'MERIDIANO', N'Colombia', 1),
        (N'SOLARIS INTERACTIVE', N'Islandia', 1),
        (N'BRUMA DIGITAL', N'Argentina', 1),
        (N'KRONOS FORGE', N'Polonia', 1);

    /* ── 8. Categorias (10 exactas del contrato, IDs 1..10) ────────────── */
    INSERT INTO dbo.Categoria (nombre, descripcion, activo) VALUES
        (N'Acción y Aventura', N'Claves de juego con campanas de accion, exploracion y combate en tercera persona.', 1),
        (N'Thriller Narrativo', N'Historias guiadas con decisiones persistentes y finales cruzados.', 1),
        (N'Simulación y Estrategia', N'Gestión de recursos, logística y planificación por turnos o en tiempo real.', 1),
        (N'Tarjetas de Saldo', N'Gift cards y saldo canjeable dentro de la tienda VÓRTEX y sus alianzas.', 1),
        (N'Cosméticos y Skins', N'Aspectos cosméticos simulados para armas, personajes y naves.', 1),
        (N'Expansiones y Pases', N'DLC, pases de temporada y capítulos adicionales de los juegos base.', 1),
        (N'Cuentas de Demostración', N'Cuentas demo ficticias de acceso temporal con entrega simulada.', 1),
        (N'Moneda Virtual', N'Packs de monedas, fichas, gemas y créditos de las billeteras de los juegos.', 1),
        (N'RPG y Fantasía', N'Rol, progresión por equipamiento y mundos de fantasía.', 1),
        (N'Indie y Cooperativo', N'Títulos independientes y experiencias cooperativas de sesiones cortas.', 1);

    /* ── 9. Tipos de producto (6 exactos: es_simulado / requiere_codigo) ─ */
    INSERT INTO dbo.TipoProducto (nombre, es_simulado, requiere_codigo, activo) VALUES
        (N'Game Keys', 0, 1, 1),
        (N'Gift Cards', 0, 1, 1),
        (N'Skins', 1, 0, 1),
        (N'DLC', 0, 1, 1),
        (N'Cuentas Demo', 1, 0, 1),
        (N'Monedas', 0, 0, 1);

    /* ── 10. Plataformas (6 exactas) ───────────────────────────────────── */
    INSERT INTO dbo.Plataforma (nombre, activo) VALUES
        (N'Steam', 1),
        (N'Xbox', 1),
        (N'PlayStation', 1),
        (N'Epic', 1),
        (N'Nintendo', 1),
        (N'PC', 1);

    /* ── 11. Regiones de activacion (4 exactas) ────────────────────────── */
    INSERT INTO dbo.RegionActivacion (codigo, descripcion, activo) VALUES
        (N'GLOBAL', N'Activación mundial, sin restricción de país.', 1),
        (N'LATAM', N'Latinoamérica: Costa Rica, México, Colombia, Chile y Argentina.', 1),
        (N'NA', N'Norteamérica: Estados Unidos y Canadá.', 1),
        (N'EU', N'Unión Europea, Reino Unido y Suiza.', 1);

    /* ── 12. Juegos ficticios (20) ─────────────────────────────────────── */
    INSERT INTO dbo.Juego (titulo, marca_id, anio_lanzamiento, clasificacion, activo) VALUES
        (N'Ashfall: Última Ceniza', 1, 2024, N'T', 1),
        (N'Ashfall: Ceniza Eterna', 1, 2026, N'T', 1),
        (N'Cauce Roto', 2, 2025, N'M', 1),
        (N'Cauce Roto: Delta Hundido', 2, 2026, N'M', 1),
        (N'Órbita 9', 3, 2023, N'E', 1),
        (N'Órbita 9: Anillo Exterior', 3, 2026, N'E', 1),
        (N'Niebla', 6, 2024, N'T', 1),
        (N'Niebla: El Archivo de la Niebla', 6, 2026, N'T', 1),
        (N'Meridiano Cero', 7, 2025, N'T', 1),
        (N'Meridiano: Temporada Mediodía', 7, 2026, N'T', 1),
        (N'Arcadia Salón', 5, 2024, N'E', 1),
        (N'Arcadia Costa: Torneo de Salón', 5, 2026, N'E', 1),
        (N'Solaris Drift', 8, 2025, N'E', 1),
        (N'Solaris Drift: Cinturón Exterior', 8, 2026, N'E', 1),
        (N'Bruma Profunda', 9, 2024, N'M', 1),
        (N'Bruma: Cámara Sellada', 9, 2026, N'M', 1),
        (N'Kronos Forge', 10, 2023, N'T', 1),
        (N'Kronos Forge: Yunque Roto', 10, 2026, N'T', 1),
        (N'Vórtice Arena', 4, 2025, N'E', 1),
        (N'Vórtice: Salón de Pruebas', 4, 2026, N'E', 1);

    /* ── 13. Productos (50) ──────────────────────────────────────────────
       IDs 1..12 = espejo exacto de frontend/js/data_adapter.js
       (SKU, nombre, marca, precio_actual, precio_anterior, stock_minimo).
       costo_actual siempre < precio_actual. */
    INSERT INTO dbo.Producto (sku, nombre, descripcion, requisitos, marca_id, categoria_id,
                             tipo_producto_id, juego_id, plataforma_id, region_id,
                             precio_actual, precio_anterior, costo_actual, destacado, activo) VALUES
        (N'VX-ASH-STEAM-GL', N'Ashfall: Última Ceniza', N'Clave de activación para la campaña completa de Ashfall, incluye el mapa de ceniza y el modo cooperativo de cuatro jugadores.', N'Cuenta NORTHFALL, conexión a internet y cliente actualizado al parche 1.4.', 1, 1, 1, 1, 1, 1, CAST(14500.00 AS DECIMAL(12,2)), CAST(18000.00 AS DECIMAL(12,2)), CAST(9800.00 AS DECIMAL(12,2)), 1, 1),
        (N'VX-CAU-STEAM-GL', N'Cauce Roto', N'Thriller de navegación fluvial en un delta inundado: 12 capítulos, decisiones persistentes y finales cruzados.', N'Cuenta MARGEN, 40 GB de espacio libre y conexión permanente para el modo historia.', 2, 2, 1, 3, 1, 1, CAST(22900.00 AS DECIMAL(12,2)), NULL, CAST(16400.00 AS DECIMAL(12,2)), 1, 1),
        (N'VX-ORB-STM-GL', N'Órbita 9: Protocolo Ceniza', N'Simulador orbital de gestión de estaciones: repará el anillo exterior antes de que la ceniza alcance el núcleo.', N'Cuenta ÓRBITA NUEVE, GPU compatible con DirectX 12 y 24 GB libres.', 3, 3, 1, 5, 1, 1, CAST(18900.00 AS DECIMAL(12,2)), CAST(24000.00 AS DECIMAL(12,2)), CAST(12700.00 AS DECIMAL(12,2)), 1, 1),
        (N'VX-GC25-GL', N'Saldo VÓRTEX ₡25.000', N'Tarjeta de saldo VÓRTEX por ₡25.000 para comprar claves, DLC y monedas dentro de la tienda. No expira.', N'Se canjea en tu cuenta VÓRTEX. El saldo no es reembolsable ni transferible.', 4, 4, 2, NULL, 1, 1, CAST(25000.00 AS DECIMAL(12,2)), NULL, CAST(21000.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-AC15-XBX-GL', N'Tarjeta Arcadia Costa ₡15.000', N'Gift card de Arcadia Costa para la temporada de salón: sirve para pases, cosméticos y monedas del evento.', N'Canje únicamente en la región de la variante comprada. Válida por 12 meses.', 5, 4, 2, NULL, 2, 1, CAST(13500.00 AS DECIMAL(12,2)), CAST(15000.00 AS DECIMAL(12,2)), CAST(11200.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-SKN-NUC-STM-GL', N'Skin: Núcleo Cobalto — Rifle R-9', N'Aspecto cosmético simulado para el rifle R-9 con acabado risograph y trama de semitonos animada.', N'Producto de demostración: no entrega un ítem real, se muestra en el inventario de la cuenta demo.', 2, 5, 3, 3, 1, 1, CAST(4500.00 AS DECIMAL(12,2)), NULL, CAST(2100.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-SKN-FAN-STM-GL', N'Skin: Semitono Fantasma — Set Completo', N'Set de skins simuladas para arma, mochila y tarjeta de jugador con paleta crema y cobalto.', N'Producto de demostración: la entrega es simulada y se marca con el badge DEMO.', 6, 5, 3, 15, 1, 1, CAST(7200.00 AS DECIMAL(12,2)), CAST(9000.00 AS DECIMAL(12,2)), CAST(4300.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-DLC-NIE-STM-GL', N'DLC: El Archivo de la Niebla', N'Expansión narrativa de tres horas con dos mapas nuevos, un jefe opcional y banda sonora extendida.', N'Requiere el juego base Niebla (v1.2 o superior) y 8 GB libres.', 6, 6, 4, 8, 1, 1, CAST(8900.00 AS DECIMAL(12,2)), NULL, CAST(6100.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-DLC-MER-STM-GL', N'DLC: Temporada Meridiano', N'Pase de temporada con 30 niveles de recompensas, dos operadores y acceso al modo torneo del mediodía.', N'Requiere el juego base y progreso guardado en la misma cuenta.', 7, 6, 4, 10, 1, 1, CAST(13500.00 AS DECIMAL(12,2)), CAST(17000.00 AS DECIMAL(12,2)), CAST(9400.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-DEMO-IN7-STM-GL', N'Cuenta Demo: Perfil Iniciado · 7 días', N'Cuenta de demostración ficticia con 7 días de acceso simulado, un perfil iniciado y tres claves de prueba.', N'Producto de demostración: no entrega credenciales reales ni acceso a servicios externos.', 4, 7, 5, NULL, 1, 1, CAST(3500.00 AS DECIMAL(12,2)), NULL, CAST(1400.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-DEMO-BIB-STM-GL', N'Cuenta Demo: Biblioteca Compartida', N'Cuenta demo ficticia compartida con seis claves simuladas de la colección para pruebas de integración.', N'Producto de demostración: la entrega es simulada y se marca con el badge DEMO.', 4, 7, 5, NULL, 1, 1, CAST(5900.00 AS DECIMAL(12,2)), NULL, CAST(3200.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-COIN-1200-GL', N'Monedas VÓRTEX · Pack 1.200', N'1.200 monedas VÓRTEX acreditadas en tu billetera virtual para cosméticos, pases y sobres de temporada.', N'Acreditación inmediata en la cuenta VÓRTEX. Las monedas no se convierten a dinero.', 4, 8, 6, 19, 1, 1, CAST(5000.00 AS DECIMAL(12,2)), NULL, CAST(3100.00 AS DECIMAL(12,2)), 1, 1),
        (N'VX-BRU-STM-GL', N'Bruma Profunda', N'Thriller de niebla y memoria: una radio, un faro apagado y diez noches para reconstruir lo que pasó.', N'Cuenta BRUMA, 32 GB libres y conexión a internet para el guardado en la nube.', 9, 2, 1, 15, 1, 1, CAST(17500.00 AS DECIMAL(12,2)), CAST(21000.00 AS DECIMAL(12,2)), CAST(12300.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-BRU-EPC-LATAM', N'Bruma Profunda · Edición LATAM', N'Edición regional LATAM de Bruma Profunda con los dos capítulos extra de la cámara sellada.', N'Cuenta BRUMA y región de activación LATAM; no requiere VPN.', 9, 2, 1, 15, 4, 2, CAST(15900.00 AS DECIMAL(12,2)), NULL, CAST(11400.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-SOL-STM-GL', N'Solaris Drift', N'Carreras orbitales por el cinturón exterior: inercia realista, derrapes en gravedad cero y modo cooperativo.', N'Cuenta SOLARIS, GPU de 6 GB y 18 GB libres.', 8, 3, 1, 13, 1, 1, CAST(19900.00 AS DECIMAL(12,2)), CAST(23500.00 AS DECIMAL(12,2)), CAST(14100.00 AS DECIMAL(12,2)), 1, 1),
        (N'VX-SOL-PSN-EU', N'Solaris Drift · EU', N'Variante europea de Solaris Drift para PlayStation, con el paquete de circuitos de invierno.', N'Cuenta PlayStation Network con región europea y 18 GB libres.', 8, 3, 1, 13, 3, 4, CAST(21500.00 AS DECIMAL(12,2)), NULL, CAST(15200.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-KRO-XBX-NA', N'Kronos Forge', N'RPG de forja y asedio: cada arma que forjás queda en el mundo persistente de otros jugadores.', N'Cuenta KRONOS, Xbox Live y 60 GB libres.', 10, 9, 1, 17, 2, 3, CAST(24500.00 AS DECIMAL(12,2)), CAST(27500.00 AS DECIMAL(12,2)), CAST(17600.00 AS DECIMAL(12,2)), 1, 1),
        (N'VX-KRO-STM-GL', N'Kronos Forge · Steam', N'La forja completa de Kronos Forge en Steam con el yunque cooperativo desbloqueado desde el inicio.', N'Cuenta KRONOS, Steam y 60 GB libres.', 10, 9, 1, 17, 1, 1, CAST(22900.00 AS DECIMAL(12,2)), NULL, CAST(16400.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-BRU-DLC-STM-GL', N'DLC: Bruma · Cámara Sellada', N'Expansión de Bruma Profunda con dos mapas nuevos, un faro habitable y final alternativo documentado.', N'Requiere Bruma Profunda instalado y 12 GB libres.', 9, 6, 4, 16, 1, 1, CAST(7900.00 AS DECIMAL(12,2)), NULL, CAST(5200.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-KRO-DLC-STM-EU', N'DLC: Kronos · Yunque Roto', N'Capítulo adicional de Kronos Forge: tres jefes, un martillo legendario y la forja maldita del norte.', N'Requiere Kronos Forge y progreso guardado en la misma cuenta.', 10, 6, 4, 18, 1, 4, CAST(9500.00 AS DECIMAL(12,2)), CAST(11000.00 AS DECIMAL(12,2)), CAST(6400.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-SOL-DLC-XBX-NA', N'DLC: Solaris · Cinturón Exterior', N'Paquete de circuitos del cinturón exterior con tres pistas nuevas y modo contrarreloj semanal.', N'Requiere Solaris Drift y Xbox Live.', 8, 6, 4, 14, 2, 3, CAST(8400.00 AS DECIMAL(12,2)), NULL, CAST(5600.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-ASH-XBX-GL', N'Ashfall: Última Ceniza · Xbox', N'La campaña completa de Ashfall en Xbox con el mapa de ceniza y el cooperativo de cuatro jugadores.', N'Cuenta NORTHFALL, Xbox Live y 55 GB libres.', 1, 1, 1, 1, 2, 1, CAST(15200.00 AS DECIMAL(12,2)), NULL, CAST(10600.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-ASH-PSN-LATAM', N'Ashfall: Última Ceniza · PSN LATAM', N'Variante LATAM para PlayStation de Ashfall, con textos y voces en español neutro.', N'Cuenta PlayStation Network región LATAM y 55 GB libres.', 1, 1, 1, 1, 3, 2, CAST(15900.00 AS DECIMAL(12,2)), NULL, CAST(11200.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-ASH2-STM-GL', N'Ashfall: Ceniza Eterna', N'Secuela directa de Ashfall: el mapa de ceniza crece en tiempo real y las decisiones del primer juego se importan.', N'Cuenta NORTHFALL, guardado de Ashfall: Última Ceniza y 70 GB libres.', 1, 1, 1, 2, 1, 1, CAST(26500.00 AS DECIMAL(12,2)), CAST(29900.00 AS DECIMAL(12,2)), CAST(19100.00 AS DECIMAL(12,2)), 1, 1),
        (N'VX-ASH2-XBX-NA', N'Ashfall: Ceniza Eterna · NA', N'Ceniza Eterna para Xbox en región norteamericana, con el pase de temporada incluido.', N'Cuenta NORTHFALL, Xbox Live región NA y 70 GB libres.', 1, 1, 1, 2, 2, 3, CAST(27900.00 AS DECIMAL(12,2)), NULL, CAST(20200.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-CAU2-STM-GL', N'Cauce Roto: Delta Hundido', N'Continuación de Cauce Roto: el delta se inunda de noche y cada capítulo tiene dos salidas posibles.', N'Cuenta MARGEN, guardado de Cauce Roto y 45 GB libres.', 2, 2, 1, 4, 1, 1, CAST(24900.00 AS DECIMAL(12,2)), NULL, CAST(17900.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-CAU-EPC-EU', N'Cauce Roto · EU', N'Edición europea de Cauce Roto con los comentarios del estudio y la banda sonora extendida.', N'Cuenta Epic Games, región europea y 40 GB libres.', 2, 2, 1, 3, 4, 4, CAST(21900.00 AS DECIMAL(12,2)), NULL, CAST(15800.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-MER-STM-GL', N'Meridiano Cero', N'Acción táctica de mediodía: asaltos de ocho minutos, reloj real y progresión por escuadrón.', N'Cuenta MERIDIANO, 48 GB libres y conexión permanente.', 7, 1, 1, 9, 1, 1, CAST(18500.00 AS DECIMAL(12,2)), CAST(21500.00 AS DECIMAL(12,2)), CAST(13100.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-MER-PSN-LATAM', N'Meridiano Cero · PSN LATAM', N'Meridiano Cero para PlayStation en región LATAM con el paquete de operadores locales.', N'Cuenta PlayStation Network región LATAM y 48 GB libres.', 7, 1, 1, 9, 3, 2, CAST(17500.00 AS DECIMAL(12,2)), NULL, CAST(12400.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-ARC-STM-GL', N'Arcadia Salón', N'Cooperativo de salón para cuatro jugadores: minijuegos de cartas, dardos y dominó con reglas propias.', N'Cuenta ARCADIA y 12 GB libres; no requiere conexión permanente.', 5, 10, 1, 11, 1, 1, CAST(12500.00 AS DECIMAL(12,2)), CAST(14900.00 AS DECIMAL(12,2)), CAST(8900.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-ARC-NSW-GL', N'Arcadia Salón · Nintendo', N'Arcadia Salón para Nintendo con mandos divididos y modo de sobremesa para cuatro jugadores.', N'Cuenta Nintendo y 8 GB libres en la consola.', 5, 10, 1, 11, 5, 1, CAST(13900.00 AS DECIMAL(12,2)), NULL, CAST(9900.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-ARC2-STM-GL', N'Arcadia Costa: Torneo de Salón', N'Torneo de salón con dieciséis reglas regionales, tabla de posiciones y modo espectador.', N'Cuenta ARCADIA, guardado de Arcadia Salón y 14 GB libres.', 5, 10, 1, 12, 1, 1, CAST(14500.00 AS DECIMAL(12,2)), NULL, CAST(10400.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-NIE-STM-GL', N'Niebla', N'Terror narrativo en un pueblo costero: la niebla avanza cada noche y reescribe los recuerdos del pueblo.', N'Cuenta NIEBLA, 36 GB libres y audio recomendado con auriculares.', 6, 2, 1, 7, 1, 1, CAST(16500.00 AS DECIMAL(12,2)), CAST(19500.00 AS DECIMAL(12,2)), CAST(11800.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-NIE-NSW-EU', N'Niebla · Nintendo EU', N'Niebla para Nintendo en región europea, con el capítulo extra del faro incluido.', N'Cuenta Nintendo región europea y 20 GB libres.', 6, 2, 1, 7, 5, 4, CAST(17900.00 AS DECIMAL(12,2)), NULL, CAST(12900.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-VOR-STM-GL', N'Vórtice Arena', N'Arena cooperativa de oleadas con modificadores semanales y tabla de tiempos por escuadrón.', N'Cuenta VÓRTEX y 22 GB libres; se juega sin conexión salvo en el modo clasificatorio.', 4, 10, 1, 19, 1, 1, CAST(11500.00 AS DECIMAL(12,2)), NULL, CAST(8100.00 AS DECIMAL(12,2)), 1, 1),
        (N'VX-VOR-PSN-GL', N'Vórtice Arena · PlayStation', N'Vórtice Arena para PlayStation con trofeos adicionales y el modo de sala compartida.', N'Cuenta PlayStation Network y 22 GB libres.', 4, 10, 1, 19, 3, 1, CAST(12200.00 AS DECIMAL(12,2)), NULL, CAST(8500.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-ORB-XBX-NA', N'Órbita 9 · Xbox NA', N'Órbita 9 para Xbox en región norteamericana con el módulo de gestión avanzada desbloqueado.', N'Cuenta ÓRBITA NUEVE, Xbox Live y 24 GB libres.', 3, 3, 1, 5, 2, 3, CAST(20500.00 AS DECIMAL(12,2)), NULL, CAST(14700.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-ORB2-STM-GL', N'Órbita 9: Anillo Exterior', N'Expansión independiente de Órbita 9 centrada en el anillo exterior y la logística de oxígeno.', N'Cuenta ÓRBITA NUEVE, guardado de Órbita 9 y 30 GB libres.', 3, 3, 1, 6, 1, 1, CAST(21500.00 AS DECIMAL(12,2)), CAST(24900.00 AS DECIMAL(12,2)), CAST(15400.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-GC50-GL', N'Saldo VÓRTEX ₡50.000', N'Tarjeta de saldo VÓRTEX por ₡50.000, ideal para pases de temporada y packs de monedas grandes.', N'Se canjea en tu cuenta VÓRTEX. El saldo no es reembolsable ni transferible.', 4, 4, 2, NULL, 1, 1, CAST(50000.00 AS DECIMAL(12,2)), NULL, CAST(42000.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-GC10-LATAM', N'Saldo VÓRTEX ₡10.000', N'Tarjeta de saldo VÓRTEX por ₡10.000 para compras pequeñas dentro de la tienda.', N'Se canjea en tu cuenta VÓRTEX. Válida para la región LATAM.', 4, 4, 2, NULL, 1, 2, CAST(10000.00 AS DECIMAL(12,2)), NULL, CAST(8400.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-GC25-LATAM', N'Saldo VÓRTEX ₡25.000 · LATAM', N'Saldo VÓRTEX de ₡25.000 con activación exclusiva para la región LATAM.', N'Se canjea en tu cuenta VÓRTEX, región LATAM.', 4, 4, 2, NULL, 1, 2, CAST(25000.00 AS DECIMAL(12,2)), NULL, CAST(21000.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-ACS20-XBX-EU', N'Tarjeta Arcadia Costa ₡20.000 · EU', N'Gift card europea de Arcadia Costa con saldo para pases, cosméticos y entradas al torneo de salón.', N'Canje únicamente en cuentas de la región europea. Válida por 12 meses.', 5, 4, 2, NULL, 2, 4, CAST(18500.00 AS DECIMAL(12,2)), CAST(21000.00 AS DECIMAL(12,2)), CAST(15500.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-MER-GC15-GL', N'Tarjeta Meridiano ₡15.000', N'Tarjeta de saldo Meridiano para operadores, pases y sobres de la temporada del mediodía.', N'Canje en la cuenta Meridiano. El saldo no es transferible.', 7, 4, 2, NULL, 4, 1, CAST(15000.00 AS DECIMAL(12,2)), NULL, CAST(12600.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-SKN-BRU-STM-GL', N'Skin: Bruma Sellada — Capa', N'Capa cosmética simulada con la textura de niebla líquida del faro y borde luminoso.', N'Producto de demostración: la entrega es simulada y se muestra en la cuenta demo.', 9, 5, 3, 15, 1, 1, CAST(3900.00 AS DECIMAL(12,2)), NULL, CAST(1800.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-SKN-SOL-PSN-EU', N'Skin: Solaris Cometa — Nave', N'Aspecto simulado para la nave cometa de Solaris Drift con estela de semitonos.', N'Producto de demostración: requiere Solaris Drift para visualizarse.', 8, 5, 3, 13, 3, 4, CAST(5400.00 AS DECIMAL(12,2)), CAST(6500.00 AS DECIMAL(12,2)), CAST(3100.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-SKN-KRO-PC-NA', N'Skin: Yunque Roto — Martillo', N'Martillo cosmético simulado con vetas de hierro fundido y chispas anaranjadas.', N'Producto de demostración: requiere Kronos Forge para visualizarse en la forja.', 10, 5, 3, 17, 6, 3, CAST(6200.00 AS DECIMAL(12,2)), NULL, CAST(3600.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-DEMO-ORB-STM-GL', N'Cuenta Demo: Órbita 9 · 72 horas', N'Cuenta demo ficticia de Órbita 9 con 72 horas de acceso simulado y el anillo exterior desbloqueado.', N'Producto de demostración: no entrega credenciales reales ni acceso a servicios externos.', 3, 7, 5, 5, 1, 1, CAST(2900.00 AS DECIMAL(12,2)), NULL, CAST(1100.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-DEMO-SOL-EPC-GL', N'Cuenta Demo: Solaris Drift · 72 horas', N'Cuenta demo ficticia de Solaris Drift con tres circuitos habilitados y perfil precargado.', N'Producto de demostración: la entrega es simulada y se marca con el badge DEMO.', 8, 7, 5, 13, 4, 1, CAST(3200.00 AS DECIMAL(12,2)), NULL, CAST(1300.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-COIN-5000-GL', N'Monedas VÓRTEX · Pack 5.000', N'5.000 monedas VÓRTEX acreditadas de inmediato para cosméticos, pases y sobres de temporada.', N'Acreditación inmediata en la cuenta VÓRTEX. Las monedas no se convierten a dinero.', 4, 8, 6, NULL, 1, 1, CAST(18500.00 AS DECIMAL(12,2)), CAST(21000.00 AS DECIMAL(12,2)), CAST(14200.00 AS DECIMAL(12,2)), 0, 1),
        (N'VX-COIN-BRU-800-GL', N'Gemas Bruma · Pack 800', N'800 gemas de Bruma Profunda para desbloquear capítulos, cosméticos y el faro habitable.', N'Se acreditan en la cuenta BRUMA del jugador; no se convierten a dinero.', 9, 8, 6, 15, 1, 1, CAST(6900.00 AS DECIMAL(12,2)), NULL, CAST(4800.00 AS DECIMAL(12,2)), 0, 1);

    /* ── 14. Imagenes de producto (>= 50; una principal por producto) ───── */
    INSERT INTO dbo.ImagenProducto (producto_id, url, orden) VALUES
        (1, N'img/productos/vx-ash-steam-gl-01.webp', 1),
        (1, N'img/productos/vx-ash-steam-gl-02.webp', 2),
        (2, N'img/productos/vx-cau-steam-gl-01.webp', 1),
        (2, N'img/productos/vx-cau-steam-gl-02.webp', 2),
        (3, N'img/productos/vx-orb-stm-gl-01.webp', 1),
        (3, N'img/productos/vx-orb-stm-gl-02.webp', 2),
        (4, N'img/productos/vx-gc25-gl-01.webp', 1),
        (4, N'img/productos/vx-gc25-gl-02.webp', 2),
        (5, N'img/productos/vx-ac15-xbx-gl-01.webp', 1),
        (5, N'img/productos/vx-ac15-xbx-gl-02.webp', 2),
        (6, N'img/productos/vx-skn-nuc-stm-gl-01.webp', 1),
        (6, N'img/productos/vx-skn-nuc-stm-gl-02.webp', 2),
        (7, N'img/productos/vx-skn-fan-stm-gl-01.webp', 1),
        (7, N'img/productos/vx-skn-fan-stm-gl-02.webp', 2),
        (8, N'img/productos/vx-dlc-nie-stm-gl-01.webp', 1),
        (8, N'img/productos/vx-dlc-nie-stm-gl-02.webp', 2),
        (9, N'img/productos/vx-dlc-mer-stm-gl-01.webp', 1),
        (9, N'img/productos/vx-dlc-mer-stm-gl-02.webp', 2),
        (10, N'img/productos/vx-demo-in7-stm-gl-01.webp', 1),
        (10, N'img/productos/vx-demo-in7-stm-gl-02.webp', 2),
        (11, N'img/productos/vx-demo-bib-stm-gl-01.webp', 1),
        (11, N'img/productos/vx-demo-bib-stm-gl-02.webp', 2),
        (12, N'img/productos/vx-coin-1200-gl-01.webp', 1),
        (12, N'img/productos/vx-coin-1200-gl-02.webp', 2),
        (13, N'img/productos/vx-bru-stm-gl-01.webp', 1),
        (14, N'img/productos/vx-bru-epc-latam-01.webp', 1),
        (15, N'img/productos/vx-sol-stm-gl-01.webp', 1),
        (16, N'img/productos/vx-sol-psn-eu-01.webp', 1),
        (17, N'img/productos/vx-kro-xbx-na-01.webp', 1),
        (18, N'img/productos/vx-kro-stm-gl-01.webp', 1),
        (19, N'img/productos/vx-bru-dlc-stm-gl-01.webp', 1),
        (20, N'img/productos/vx-kro-dlc-stm-eu-01.webp', 1),
        (21, N'img/productos/vx-sol-dlc-xbx-na-01.webp', 1),
        (22, N'img/productos/vx-ash-xbx-gl-01.webp', 1),
        (23, N'img/productos/vx-ash-psn-latam-01.webp', 1),
        (24, N'img/productos/vx-ash2-stm-gl-01.webp', 1),
        (25, N'img/productos/vx-ash2-xbx-na-01.webp', 1),
        (26, N'img/productos/vx-cau2-stm-gl-01.webp', 1),
        (27, N'img/productos/vx-cau-epc-eu-01.webp', 1),
        (28, N'img/productos/vx-mer-stm-gl-01.webp', 1),
        (29, N'img/productos/vx-mer-psn-latam-01.webp', 1),
        (30, N'img/productos/vx-arc-stm-gl-01.webp', 1),
        (31, N'img/productos/vx-arc-nsw-gl-01.webp', 1),
        (32, N'img/productos/vx-arc2-stm-gl-01.webp', 1),
        (33, N'img/productos/vx-nie-stm-gl-01.webp', 1),
        (34, N'img/productos/vx-nie-nsw-eu-01.webp', 1),
        (35, N'img/productos/vx-vor-stm-gl-01.webp', 1),
        (36, N'img/productos/vx-vor-psn-gl-01.webp', 1),
        (37, N'img/productos/vx-orb-xbx-na-01.webp', 1),
        (38, N'img/productos/vx-orb2-stm-gl-01.webp', 1),
        (39, N'img/productos/vx-gc50-gl-01.webp', 1),
        (40, N'img/productos/vx-gc10-latam-01.webp', 1),
        (41, N'img/productos/vx-gc25-latam-01.webp', 1),
        (42, N'img/productos/vx-acs20-xbx-eu-01.webp', 1),
        (43, N'img/productos/vx-mer-gc15-gl-01.webp', 1),
        (44, N'img/productos/vx-skn-bru-stm-gl-01.webp', 1),
        (45, N'img/productos/vx-skn-sol-psn-eu-01.webp', 1),
        (46, N'img/productos/vx-skn-kro-pc-na-01.webp', 1),
        (47, N'img/productos/vx-demo-orb-stm-gl-01.webp', 1),
        (48, N'img/productos/vx-demo-sol-epc-gl-01.webp', 1),
        (49, N'img/productos/vx-coin-5000-gl-01.webp', 1),
        (50, N'img/productos/vx-coin-bru-800-gl-01.webp', 1);

    /* ── 15. Promociones (5: 3 vigentes 2026-2027, 2 vencidas de 2025) ──── */
    INSERT INTO dbo.Promocion (codigo, descripcion, tipo_descuento, valor, fecha_inicio, fecha_fin, activo) VALUES
        (N'VORTEX10', N'10 % de descuento en el total de mercancía, aplicable a todo el catálogo activo.', N'Porcentaje', CAST(10.00 AS DECIMAL(12,2)), CAST(N'2026-01-01 00:00:00' AS DATETIME2(0)), CAST(N'2027-12-31 23:59:59' AS DATETIME2(0)), 1),
        (N'BIENVENIDA', N'₡2.000 de descuento para la primera compra de clientes nuevos.', N'MontoFijo', CAST(2000.00 AS DECIMAL(12,2)), CAST(N'2026-01-01 00:00:00' AS DATETIME2(0)), CAST(N'2027-12-31 23:59:59' AS DATETIME2(0)), 1),
        (N'GAMER15', N'15 % de descuento en claves de juego y DLC durante la temporada gamer.', N'Porcentaje', CAST(15.00 AS DECIMAL(12,2)), CAST(N'2026-01-01 00:00:00' AS DATETIME2(0)), CAST(N'2027-12-31 23:59:59' AS DATETIME2(0)), 1),
        (N'VERANO2025', N'20 % de descuento de temporada seca sobre gift cards (campaña vencida).', N'Porcentaje', CAST(20.00 AS DECIMAL(12,2)), CAST(N'2025-01-01 00:00:00' AS DATETIME2(0)), CAST(N'2025-03-31 23:59:59' AS DATETIME2(0)), 1),
        (N'CYBER2025', N'₡3.500 de descuento en el cyber lunes de 2025 (campaña vencida y desactivada).', N'MontoFijo', CAST(3500.00 AS DECIMAL(12,2)), CAST(N'2025-11-01 00:00:00' AS DATETIME2(0)), CAST(N'2025-11-30 23:59:59' AS DATETIME2(0)), 0);

    /* ── 16. Carritos (uno por cliente 1..20; 18..20 con items demo) ───── */
    INSERT INTO dbo.Carrito (cliente_id, zona_envio_id, promocion_id, fecha_actualizacion) VALUES
        (1, 2, NULL, CAST(N'2026-11-21 11:00:00' AS DATETIME2(0))),
        (2, 2, NULL, CAST(N'2026-11-22 12:00:00' AS DATETIME2(0))),
        (3, 2, NULL, CAST(N'2026-11-23 13:00:00' AS DATETIME2(0))),
        (4, 2, NULL, CAST(N'2026-11-24 14:00:00' AS DATETIME2(0))),
        (5, 2, NULL, CAST(N'2026-11-25 15:00:00' AS DATETIME2(0))),
        (6, 3, NULL, CAST(N'2026-11-26 16:00:00' AS DATETIME2(0))),
        (7, 3, NULL, CAST(N'2026-11-27 17:00:00' AS DATETIME2(0))),
        (8, 3, NULL, CAST(N'2026-11-28 18:00:00' AS DATETIME2(0))),
        (9, 2, NULL, CAST(N'2026-11-20 10:00:00' AS DATETIME2(0))),
        (10, 2, NULL, CAST(N'2026-11-21 11:00:00' AS DATETIME2(0))),
        (11, 2, NULL, CAST(N'2026-11-22 12:00:00' AS DATETIME2(0))),
        (12, 3, NULL, CAST(N'2026-11-23 13:00:00' AS DATETIME2(0))),
        (13, 2, NULL, CAST(N'2026-11-24 14:00:00' AS DATETIME2(0))),
        (14, 2, NULL, CAST(N'2026-11-25 15:00:00' AS DATETIME2(0))),
        (15, 3, NULL, CAST(N'2026-11-26 16:00:00' AS DATETIME2(0))),
        (16, 3, NULL, CAST(N'2026-11-27 17:00:00' AS DATETIME2(0))),
        (17, 2, NULL, CAST(N'2026-11-28 18:00:00' AS DATETIME2(0))),
        (18, 2, NULL, CAST(N'2026-11-20 10:00:00' AS DATETIME2(0))),
        (19, 2, 3, CAST(N'2026-11-21 11:00:00' AS DATETIME2(0))),
        (20, 3, 1, CAST(N'2026-11-22 12:00:00' AS DATETIME2(0)));

    /* ── 17. Items de carrito de ejemplo (clientes 18, 19 y 20) ─────────── */
    INSERT INTO dbo.DetalleCarrito (carrito_id, producto_id, cantidad, fecha_agregado) VALUES
        (18, 6, 1, CAST(N'2026-11-20 12:30:00' AS DATETIME2(0))),
        (18, 12, 2, CAST(N'2026-11-20 13:30:00' AS DATETIME2(0))),
        (19, 1, 1, CAST(N'2026-11-21 14:30:00' AS DATETIME2(0))),
        (19, 3, 1, CAST(N'2026-11-21 15:30:00' AS DATETIME2(0))),
        (19, 44, 2, CAST(N'2026-11-21 16:30:00' AS DATETIME2(0))),
        (20, 39, 1, CAST(N'2026-11-22 17:30:00' AS DATETIME2(0))),
        (20, 30, 3, CAST(N'2026-11-22 18:30:00' AS DATETIME2(0)));

    /* ── 18. Pedidos (36) ────────────────────────────────────────────────
       - clientes 1..17 con >= 2 pedidos; clientes 18..20 SIN pedidos (R8).
       - 2026, enero a noviembre. 3 pedidos Cancelado con inventario_devuelto=1.
       subtotal/descuento_total/costo_envio/total se recalculan por conjuntos
       mas abajo desde DetallePedido + ZonaEnvio: aqui van en 0. */
    INSERT INTO dbo.Pedido (cliente_id, direccion_id, zona_envio_id, promocion_id, estado_actual,
                            subtotal, descuento_total, costo_envio, total, inventario_devuelto, fecha_pedido) VALUES
        (1, 1, 2, 1, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-01-08 10:15:00' AS DATETIME2(0))),
        (1, NULL, 1, NULL, N'Enviado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-06-17 19:40:00' AS DATETIME2(0))),
        (2, 2, 2, NULL, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-01-22 13:05:00' AS DATETIME2(0))),
        (2, 2, 2, 2, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-07-03 09:30:00' AS DATETIME2(0))),
        (3, 3, 2, NULL, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-02-05 16:20:00' AS DATETIME2(0))),
        (3, NULL, 1, 1, N'En preparacion', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-08-19 11:50:00' AS DATETIME2(0))),
        (4, 4, 2, NULL, N'Cancelado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 1, CAST(N'2026-02-27 20:10:00' AS DATETIME2(0))),
        (4, 4, 2, NULL, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-09-09 14:45:00' AS DATETIME2(0))),
        (5, 5, 2, 3, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-03-12 08:55:00' AS DATETIME2(0))),
        (5, NULL, 1, NULL, N'Enviado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-10-14 21:05:00' AS DATETIME2(0))),
        (6, 6, 3, NULL, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-03-25 12:35:00' AS DATETIME2(0))),
        (6, 6, 3, NULL, N'Confirmado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-10-28 17:25:00' AS DATETIME2(0))),
        (7, 7, 3, 1, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-04-07 15:10:00' AS DATETIME2(0))),
        (7, 7, 2, NULL, N'Enviado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-11-05 10:40:00' AS DATETIME2(0))),
        (8, 8, 3, NULL, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-04-21 18:00:00' AS DATETIME2(0))),
        (8, 8, 2, 3, N'En preparacion', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-11-12 13:15:00' AS DATETIME2(0))),
        (9, 9, 2, NULL, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-05-06 09:20:00' AS DATETIME2(0))),
        (9, 9, 2, NULL, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-07-22 16:55:00' AS DATETIME2(0))),
        (10, 10, 2, NULL, N'Cancelado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 1, CAST(N'2026-05-19 11:30:00' AS DATETIME2(0))),
        (10, 10, 2, 2, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-08-04 20:45:00' AS DATETIME2(0))),
        (11, 11, 2, NULL, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-06-02 14:05:00' AS DATETIME2(0))),
        (11, NULL, 1, NULL, N'Enviado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-09-23 19:15:00' AS DATETIME2(0))),
        (12, 12, 3, NULL, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-06-24 10:25:00' AS DATETIME2(0))),
        (12, 12, 3, 1, N'Confirmado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-11-18 21:35:00' AS DATETIME2(0))),
        (13, 13, 2, 3, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-07-09 12:50:00' AS DATETIME2(0))),
        (13, 13, 2, NULL, N'Enviado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-10-02 08:40:00' AS DATETIME2(0))),
        (14, 14, 2, NULL, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-07-30 17:05:00' AS DATETIME2(0))),
        (14, NULL, 1, NULL, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-11-24 15:20:00' AS DATETIME2(0))),
        (15, 15, 3, 1, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-08-11 13:45:00' AS DATETIME2(0))),
        (15, 15, 3, NULL, N'Enviado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-09-16 18:30:00' AS DATETIME2(0))),
        (16, 16, 2, NULL, N'Cancelado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 1, CAST(N'2026-08-26 10:10:00' AS DATETIME2(0))),
        (16, 16, 2, 2, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-10-07 20:25:00' AS DATETIME2(0))),
        (17, 17, 2, NULL, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-09-01 09:55:00' AS DATETIME2(0))),
        (17, NULL, 1, 3, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-10-20 16:40:00' AS DATETIME2(0))),
        (1, NULL, 1, NULL, N'Entregado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-02-11 11:45:00' AS DATETIME2(0))),
        (2, 2, 2, NULL, N'Confirmado', CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), 0, CAST(N'2026-11-26 19:35:00' AS DATETIME2(0)));

    /* ── 19. Lineas de pedido (1..8 por pedido; precios y costos historicos) ── */
    INSERT INTO dbo.DetallePedido (pedido_id, producto_id, cantidad, precio_unitario_historico,
                                   costo_unitario_historico, descuento_unitario_historico, subtotal_linea) VALUES
        (1, 11, 1, CAST(5900.00 AS DECIMAL(12,2)), CAST(3200.00 AS DECIMAL(12,2)), CAST(590.00 AS DECIMAL(12,2)), CAST(5310.00 AS DECIMAL(12,2))),
        (1, 1, 1, CAST(14100.00 AS DECIMAL(12,2)), CAST(9550.00 AS DECIMAL(12,2)), CAST(1410.00 AS DECIMAL(12,2)), CAST(12690.00 AS DECIMAL(12,2))),
        (1, 36, 3, CAST(12200.00 AS DECIMAL(12,2)), CAST(8500.00 AS DECIMAL(12,2)), CAST(1220.00 AS DECIMAL(12,2)), CAST(32940.00 AS DECIMAL(12,2))),
        (2, 18, 3, CAST(22900.00 AS DECIMAL(12,2)), CAST(16400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(68700.00 AS DECIMAL(12,2))),
        (2, 28, 2, CAST(18500.00 AS DECIMAL(12,2)), CAST(13100.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(37000.00 AS DECIMAL(12,2))),
        (3, 25, 3, CAST(27900.00 AS DECIMAL(12,2)), CAST(20200.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(83700.00 AS DECIMAL(12,2))),
        (3, 39, 3, CAST(49600.00 AS DECIMAL(12,2)), CAST(41750.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(148800.00 AS DECIMAL(12,2))),
        (3, 30, 2, CAST(12500.00 AS DECIMAL(12,2)), CAST(8900.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(25000.00 AS DECIMAL(12,2))),
        (3, 37, 2, CAST(20500.00 AS DECIMAL(12,2)), CAST(14700.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(41000.00 AS DECIMAL(12,2))),
        (4, 32, 3, CAST(14500.00 AS DECIMAL(12,2)), CAST(10400.00 AS DECIMAL(12,2)), CAST(333.00 AS DECIMAL(12,2)), CAST(42501.00 AS DECIMAL(12,2))),
        (4, 26, 3, CAST(24900.00 AS DECIMAL(12,2)), CAST(17900.00 AS DECIMAL(12,2)), CAST(333.00 AS DECIMAL(12,2)), CAST(73701.00 AS DECIMAL(12,2))),
        (5, 39, 1, CAST(50000.00 AS DECIMAL(12,2)), CAST(42000.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(50000.00 AS DECIMAL(12,2))),
        (5, 3, 3, CAST(18900.00 AS DECIMAL(12,2)), CAST(12700.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(56700.00 AS DECIMAL(12,2))),
        (5, 22, 1, CAST(15200.00 AS DECIMAL(12,2)), CAST(10600.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(15200.00 AS DECIMAL(12,2))),
        (5, 41, 1, CAST(25000.00 AS DECIMAL(12,2)), CAST(21000.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(25000.00 AS DECIMAL(12,2))),
        (5, 46, 3, CAST(6200.00 AS DECIMAL(12,2)), CAST(3600.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(18600.00 AS DECIMAL(12,2))),
        (6, 46, 3, CAST(6200.00 AS DECIMAL(12,2)), CAST(3600.00 AS DECIMAL(12,2)), CAST(620.00 AS DECIMAL(12,2)), CAST(16740.00 AS DECIMAL(12,2))),
        (6, 47, 2, CAST(2900.00 AS DECIMAL(12,2)), CAST(1100.00 AS DECIMAL(12,2)), CAST(290.00 AS DECIMAL(12,2)), CAST(5220.00 AS DECIMAL(12,2))),
        (6, 18, 1, CAST(22900.00 AS DECIMAL(12,2)), CAST(16400.00 AS DECIMAL(12,2)), CAST(2290.00 AS DECIMAL(12,2)), CAST(20610.00 AS DECIMAL(12,2))),
        (7, 1, 3, CAST(14500.00 AS DECIMAL(12,2)), CAST(9800.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(43500.00 AS DECIMAL(12,2))),
        (7, 4, 3, CAST(25000.00 AS DECIMAL(12,2)), CAST(21000.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(75000.00 AS DECIMAL(12,2))),
        (8, 10, 1, CAST(3500.00 AS DECIMAL(12,2)), CAST(1400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(3500.00 AS DECIMAL(12,2))),
        (8, 29, 3, CAST(17500.00 AS DECIMAL(12,2)), CAST(12400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(52500.00 AS DECIMAL(12,2))),
        (8, 4, 3, CAST(25000.00 AS DECIMAL(12,2)), CAST(21000.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(75000.00 AS DECIMAL(12,2))),
        (8, 33, 1, CAST(16500.00 AS DECIMAL(12,2)), CAST(11800.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(16500.00 AS DECIMAL(12,2))),
        (8, 47, 3, CAST(2900.00 AS DECIMAL(12,2)), CAST(1100.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(8700.00 AS DECIMAL(12,2))),
        (8, 50, 3, CAST(6900.00 AS DECIMAL(12,2)), CAST(4800.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(20700.00 AS DECIMAL(12,2))),
        (9, 17, 3, CAST(24500.00 AS DECIMAL(12,2)), CAST(17600.00 AS DECIMAL(12,2)), CAST(3675.00 AS DECIMAL(12,2)), CAST(62475.00 AS DECIMAL(12,2))),
        (9, 30, 3, CAST(12500.00 AS DECIMAL(12,2)), CAST(8900.00 AS DECIMAL(12,2)), CAST(1875.00 AS DECIMAL(12,2)), CAST(31875.00 AS DECIMAL(12,2))),
        (9, 1, 2, CAST(14500.00 AS DECIMAL(12,2)), CAST(9800.00 AS DECIMAL(12,2)), CAST(2175.00 AS DECIMAL(12,2)), CAST(24650.00 AS DECIMAL(12,2))),
        (9, 20, 2, CAST(9500.00 AS DECIMAL(12,2)), CAST(6400.00 AS DECIMAL(12,2)), CAST(1425.00 AS DECIMAL(12,2)), CAST(16150.00 AS DECIMAL(12,2))),
        (10, 24, 1, CAST(26500.00 AS DECIMAL(12,2)), CAST(19100.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(26500.00 AS DECIMAL(12,2))),
        (10, 17, 1, CAST(24500.00 AS DECIMAL(12,2)), CAST(17600.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(24500.00 AS DECIMAL(12,2))),
        (10, 18, 1, CAST(22900.00 AS DECIMAL(12,2)), CAST(16400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(22900.00 AS DECIMAL(12,2))),
        (10, 35, 1, CAST(11500.00 AS DECIMAL(12,2)), CAST(8100.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(11500.00 AS DECIMAL(12,2))),
        (10, 10, 3, CAST(3500.00 AS DECIMAL(12,2)), CAST(1400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(10500.00 AS DECIMAL(12,2))),
        (10, 44, 2, CAST(3900.00 AS DECIMAL(12,2)), CAST(1800.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(7800.00 AS DECIMAL(12,2))),
        (10, 25, 2, CAST(27900.00 AS DECIMAL(12,2)), CAST(20200.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(55800.00 AS DECIMAL(12,2))),
        (11, 31, 2, CAST(13900.00 AS DECIMAL(12,2)), CAST(9900.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(27800.00 AS DECIMAL(12,2))),
        (11, 38, 3, CAST(21500.00 AS DECIMAL(12,2)), CAST(15400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(64500.00 AS DECIMAL(12,2))),
        (12, 38, 1, CAST(21500.00 AS DECIMAL(12,2)), CAST(15400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(21500.00 AS DECIMAL(12,2))),
        (12, 43, 3, CAST(15000.00 AS DECIMAL(12,2)), CAST(12600.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(45000.00 AS DECIMAL(12,2))),
        (12, 16, 3, CAST(21500.00 AS DECIMAL(12,2)), CAST(15200.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(64500.00 AS DECIMAL(12,2))),
        (13, 45, 1, CAST(5400.00 AS DECIMAL(12,2)), CAST(3100.00 AS DECIMAL(12,2)), CAST(540.00 AS DECIMAL(12,2)), CAST(4860.00 AS DECIMAL(12,2))),
        (13, 46, 3, CAST(6200.00 AS DECIMAL(12,2)), CAST(3600.00 AS DECIMAL(12,2)), CAST(620.00 AS DECIMAL(12,2)), CAST(16740.00 AS DECIMAL(12,2))),
        (13, 9, 2, CAST(13500.00 AS DECIMAL(12,2)), CAST(9400.00 AS DECIMAL(12,2)), CAST(1350.00 AS DECIMAL(12,2)), CAST(24300.00 AS DECIMAL(12,2))),
        (13, 42, 3, CAST(18500.00 AS DECIMAL(12,2)), CAST(15500.00 AS DECIMAL(12,2)), CAST(1850.00 AS DECIMAL(12,2)), CAST(49950.00 AS DECIMAL(12,2))),
        (13, 33, 2, CAST(16500.00 AS DECIMAL(12,2)), CAST(11800.00 AS DECIMAL(12,2)), CAST(1650.00 AS DECIMAL(12,2)), CAST(29700.00 AS DECIMAL(12,2))),
        (13, 14, 2, CAST(15900.00 AS DECIMAL(12,2)), CAST(11400.00 AS DECIMAL(12,2)), CAST(1590.00 AS DECIMAL(12,2)), CAST(28620.00 AS DECIMAL(12,2))),
        (13, 7, 3, CAST(7200.00 AS DECIMAL(12,2)), CAST(4300.00 AS DECIMAL(12,2)), CAST(720.00 AS DECIMAL(12,2)), CAST(19440.00 AS DECIMAL(12,2))),
        (13, 4, 1, CAST(25000.00 AS DECIMAL(12,2)), CAST(21000.00 AS DECIMAL(12,2)), CAST(2500.00 AS DECIMAL(12,2)), CAST(22500.00 AS DECIMAL(12,2))),
        (14, 2, 3, CAST(22900.00 AS DECIMAL(12,2)), CAST(16400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(68700.00 AS DECIMAL(12,2))),
        (14, 12, 3, CAST(5000.00 AS DECIMAL(12,2)), CAST(3100.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(15000.00 AS DECIMAL(12,2))),
        (15, 9, 2, CAST(13500.00 AS DECIMAL(12,2)), CAST(9400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(27000.00 AS DECIMAL(12,2))),
        (15, 13, 3, CAST(17500.00 AS DECIMAL(12,2)), CAST(12300.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(52500.00 AS DECIMAL(12,2))),
        (15, 12, 2, CAST(5000.00 AS DECIMAL(12,2)), CAST(3100.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(10000.00 AS DECIMAL(12,2))),
        (16, 16, 3, CAST(21500.00 AS DECIMAL(12,2)), CAST(15200.00 AS DECIMAL(12,2)), CAST(3225.00 AS DECIMAL(12,2)), CAST(54825.00 AS DECIMAL(12,2))),
        (16, 18, 2, CAST(22900.00 AS DECIMAL(12,2)), CAST(16400.00 AS DECIMAL(12,2)), CAST(3435.00 AS DECIMAL(12,2)), CAST(38930.00 AS DECIMAL(12,2))),
        (16, 27, 2, CAST(21900.00 AS DECIMAL(12,2)), CAST(15800.00 AS DECIMAL(12,2)), CAST(3285.00 AS DECIMAL(12,2)), CAST(37230.00 AS DECIMAL(12,2))),
        (16, 38, 1, CAST(21500.00 AS DECIMAL(12,2)), CAST(15400.00 AS DECIMAL(12,2)), CAST(3225.00 AS DECIMAL(12,2)), CAST(18275.00 AS DECIMAL(12,2))),
        (17, 23, 1, CAST(15900.00 AS DECIMAL(12,2)), CAST(11200.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(15900.00 AS DECIMAL(12,2))),
        (17, 29, 2, CAST(17500.00 AS DECIMAL(12,2)), CAST(12400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(35000.00 AS DECIMAL(12,2))),
        (17, 20, 2, CAST(9500.00 AS DECIMAL(12,2)), CAST(6400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(19000.00 AS DECIMAL(12,2))),
        (17, 43, 2, CAST(15000.00 AS DECIMAL(12,2)), CAST(12600.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(30000.00 AS DECIMAL(12,2))),
        (17, 50, 1, CAST(6900.00 AS DECIMAL(12,2)), CAST(4800.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(6900.00 AS DECIMAL(12,2))),
        (18, 30, 1, CAST(12500.00 AS DECIMAL(12,2)), CAST(8900.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(12500.00 AS DECIMAL(12,2))),
        (19, 37, 1, CAST(20500.00 AS DECIMAL(12,2)), CAST(14700.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(20500.00 AS DECIMAL(12,2))),
        (19, 50, 1, CAST(6900.00 AS DECIMAL(12,2)), CAST(4800.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(6900.00 AS DECIMAL(12,2))),
        (19, 26, 2, CAST(24900.00 AS DECIMAL(12,2)), CAST(17900.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(49800.00 AS DECIMAL(12,2))),
        (20, 44, 1, CAST(3900.00 AS DECIMAL(12,2)), CAST(1800.00 AS DECIMAL(12,2)), CAST(200.00 AS DECIMAL(12,2)), CAST(3700.00 AS DECIMAL(12,2))),
        (20, 27, 1, CAST(21900.00 AS DECIMAL(12,2)), CAST(15800.00 AS DECIMAL(12,2)), CAST(200.00 AS DECIMAL(12,2)), CAST(21700.00 AS DECIMAL(12,2))),
        (20, 32, 3, CAST(14500.00 AS DECIMAL(12,2)), CAST(10400.00 AS DECIMAL(12,2)), CAST(200.00 AS DECIMAL(12,2)), CAST(42900.00 AS DECIMAL(12,2))),
        (20, 21, 1, CAST(8400.00 AS DECIMAL(12,2)), CAST(5600.00 AS DECIMAL(12,2)), CAST(200.00 AS DECIMAL(12,2)), CAST(8200.00 AS DECIMAL(12,2))),
        (20, 16, 2, CAST(21500.00 AS DECIMAL(12,2)), CAST(15200.00 AS DECIMAL(12,2)), CAST(200.00 AS DECIMAL(12,2)), CAST(42600.00 AS DECIMAL(12,2))),
        (20, 49, 2, CAST(18500.00 AS DECIMAL(12,2)), CAST(14200.00 AS DECIMAL(12,2)), CAST(200.00 AS DECIMAL(12,2)), CAST(36600.00 AS DECIMAL(12,2))),
        (21, 1, 1, CAST(14500.00 AS DECIMAL(12,2)), CAST(9800.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(14500.00 AS DECIMAL(12,2))),
        (21, 43, 3, CAST(15000.00 AS DECIMAL(12,2)), CAST(12600.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(45000.00 AS DECIMAL(12,2))),
        (21, 14, 3, CAST(15900.00 AS DECIMAL(12,2)), CAST(11400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(47700.00 AS DECIMAL(12,2))),
        (21, 39, 2, CAST(50000.00 AS DECIMAL(12,2)), CAST(42000.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(100000.00 AS DECIMAL(12,2))),
        (22, 8, 2, CAST(8900.00 AS DECIMAL(12,2)), CAST(6100.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(17800.00 AS DECIMAL(12,2))),
        (22, 40, 3, CAST(10000.00 AS DECIMAL(12,2)), CAST(8400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(30000.00 AS DECIMAL(12,2))),
        (23, 15, 3, CAST(19900.00 AS DECIMAL(12,2)), CAST(14100.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(59700.00 AS DECIMAL(12,2))),
        (23, 43, 2, CAST(15000.00 AS DECIMAL(12,2)), CAST(12600.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(30000.00 AS DECIMAL(12,2))),
        (23, 32, 3, CAST(14500.00 AS DECIMAL(12,2)), CAST(10400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(43500.00 AS DECIMAL(12,2))),
        (24, 22, 1, CAST(15200.00 AS DECIMAL(12,2)), CAST(10600.00 AS DECIMAL(12,2)), CAST(1520.00 AS DECIMAL(12,2)), CAST(13680.00 AS DECIMAL(12,2))),
        (24, 6, 3, CAST(4500.00 AS DECIMAL(12,2)), CAST(2100.00 AS DECIMAL(12,2)), CAST(450.00 AS DECIMAL(12,2)), CAST(12150.00 AS DECIMAL(12,2))),
        (24, 7, 3, CAST(7200.00 AS DECIMAL(12,2)), CAST(4300.00 AS DECIMAL(12,2)), CAST(720.00 AS DECIMAL(12,2)), CAST(19440.00 AS DECIMAL(12,2))),
        (24, 46, 2, CAST(6200.00 AS DECIMAL(12,2)), CAST(3600.00 AS DECIMAL(12,2)), CAST(620.00 AS DECIMAL(12,2)), CAST(11160.00 AS DECIMAL(12,2))),
        (24, 1, 2, CAST(14500.00 AS DECIMAL(12,2)), CAST(9800.00 AS DECIMAL(12,2)), CAST(1450.00 AS DECIMAL(12,2)), CAST(26100.00 AS DECIMAL(12,2))),
        (25, 29, 1, CAST(17500.00 AS DECIMAL(12,2)), CAST(12400.00 AS DECIMAL(12,2)), CAST(2625.00 AS DECIMAL(12,2)), CAST(14875.00 AS DECIMAL(12,2))),
        (25, 42, 3, CAST(18500.00 AS DECIMAL(12,2)), CAST(15500.00 AS DECIMAL(12,2)), CAST(2775.00 AS DECIMAL(12,2)), CAST(47175.00 AS DECIMAL(12,2))),
        (25, 13, 3, CAST(17500.00 AS DECIMAL(12,2)), CAST(12300.00 AS DECIMAL(12,2)), CAST(2625.00 AS DECIMAL(12,2)), CAST(44625.00 AS DECIMAL(12,2))),
        (25, 46, 3, CAST(6200.00 AS DECIMAL(12,2)), CAST(3600.00 AS DECIMAL(12,2)), CAST(930.00 AS DECIMAL(12,2)), CAST(15810.00 AS DECIMAL(12,2))),
        (25, 15, 3, CAST(19900.00 AS DECIMAL(12,2)), CAST(14100.00 AS DECIMAL(12,2)), CAST(2985.00 AS DECIMAL(12,2)), CAST(50745.00 AS DECIMAL(12,2))),
        (25, 4, 2, CAST(25000.00 AS DECIMAL(12,2)), CAST(21000.00 AS DECIMAL(12,2)), CAST(3750.00 AS DECIMAL(12,2)), CAST(42500.00 AS DECIMAL(12,2))),
        (26, 36, 1, CAST(12200.00 AS DECIMAL(12,2)), CAST(8500.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(12200.00 AS DECIMAL(12,2))),
        (26, 2, 3, CAST(22900.00 AS DECIMAL(12,2)), CAST(16400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(68700.00 AS DECIMAL(12,2))),
        (26, 15, 2, CAST(19900.00 AS DECIMAL(12,2)), CAST(14100.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(39800.00 AS DECIMAL(12,2))),
        (27, 43, 2, CAST(15000.00 AS DECIMAL(12,2)), CAST(12600.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(30000.00 AS DECIMAL(12,2))),
        (27, 49, 2, CAST(18500.00 AS DECIMAL(12,2)), CAST(14200.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(37000.00 AS DECIMAL(12,2))),
        (28, 50, 3, CAST(6900.00 AS DECIMAL(12,2)), CAST(4800.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(20700.00 AS DECIMAL(12,2))),
        (29, 7, 1, CAST(7200.00 AS DECIMAL(12,2)), CAST(4300.00 AS DECIMAL(12,2)), CAST(720.00 AS DECIMAL(12,2)), CAST(6480.00 AS DECIMAL(12,2))),
        (29, 41, 1, CAST(25000.00 AS DECIMAL(12,2)), CAST(21000.00 AS DECIMAL(12,2)), CAST(2500.00 AS DECIMAL(12,2)), CAST(22500.00 AS DECIMAL(12,2))),
        (29, 44, 2, CAST(3900.00 AS DECIMAL(12,2)), CAST(1800.00 AS DECIMAL(12,2)), CAST(390.00 AS DECIMAL(12,2)), CAST(7020.00 AS DECIMAL(12,2))),
        (29, 13, 2, CAST(17500.00 AS DECIMAL(12,2)), CAST(12300.00 AS DECIMAL(12,2)), CAST(1750.00 AS DECIMAL(12,2)), CAST(31500.00 AS DECIMAL(12,2))),
        (30, 14, 1, CAST(15900.00 AS DECIMAL(12,2)), CAST(11400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(15900.00 AS DECIMAL(12,2))),
        (30, 42, 3, CAST(18500.00 AS DECIMAL(12,2)), CAST(15500.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(55500.00 AS DECIMAL(12,2))),
        (31, 21, 2, CAST(8400.00 AS DECIMAL(12,2)), CAST(5600.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(16800.00 AS DECIMAL(12,2))),
        (31, 19, 3, CAST(7900.00 AS DECIMAL(12,2)), CAST(5200.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(23700.00 AS DECIMAL(12,2))),
        (31, 12, 1, CAST(5000.00 AS DECIMAL(12,2)), CAST(3100.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(5000.00 AS DECIMAL(12,2))),
        (31, 13, 3, CAST(17500.00 AS DECIMAL(12,2)), CAST(12300.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(52500.00 AS DECIMAL(12,2))),
        (32, 28, 1, CAST(18500.00 AS DECIMAL(12,2)), CAST(13100.00 AS DECIMAL(12,2)), CAST(400.00 AS DECIMAL(12,2)), CAST(18100.00 AS DECIMAL(12,2))),
        (32, 34, 2, CAST(17900.00 AS DECIMAL(12,2)), CAST(12900.00 AS DECIMAL(12,2)), CAST(400.00 AS DECIMAL(12,2)), CAST(35000.00 AS DECIMAL(12,2))),
        (32, 1, 2, CAST(14500.00 AS DECIMAL(12,2)), CAST(9800.00 AS DECIMAL(12,2)), CAST(400.00 AS DECIMAL(12,2)), CAST(28200.00 AS DECIMAL(12,2))),
        (33, 35, 1, CAST(11500.00 AS DECIMAL(12,2)), CAST(8100.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(11500.00 AS DECIMAL(12,2))),
        (33, 37, 3, CAST(20500.00 AS DECIMAL(12,2)), CAST(14700.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(61500.00 AS DECIMAL(12,2))),
        (33, 46, 3, CAST(6200.00 AS DECIMAL(12,2)), CAST(3600.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(18600.00 AS DECIMAL(12,2))),
        (33, 25, 2, CAST(27900.00 AS DECIMAL(12,2)), CAST(20200.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(55800.00 AS DECIMAL(12,2))),
        (33, 22, 3, CAST(15200.00 AS DECIMAL(12,2)), CAST(10600.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(45600.00 AS DECIMAL(12,2))),
        (34, 42, 2, CAST(18500.00 AS DECIMAL(12,2)), CAST(15500.00 AS DECIMAL(12,2)), CAST(2775.00 AS DECIMAL(12,2)), CAST(31450.00 AS DECIMAL(12,2))),
        (34, 37, 1, CAST(20500.00 AS DECIMAL(12,2)), CAST(14700.00 AS DECIMAL(12,2)), CAST(3075.00 AS DECIMAL(12,2)), CAST(17425.00 AS DECIMAL(12,2))),
        (35, 49, 3, CAST(18500.00 AS DECIMAL(12,2)), CAST(14200.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(55500.00 AS DECIMAL(12,2))),
        (35, 40, 3, CAST(10000.00 AS DECIMAL(12,2)), CAST(8400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(30000.00 AS DECIMAL(12,2))),
        (35, 41, 2, CAST(25000.00 AS DECIMAL(12,2)), CAST(21000.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(50000.00 AS DECIMAL(12,2))),
        (36, 6, 2, CAST(4800.00 AS DECIMAL(12,2)), CAST(2220.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(9600.00 AS DECIMAL(12,2))),
        (36, 21, 1, CAST(8400.00 AS DECIMAL(12,2)), CAST(5600.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(8400.00 AS DECIMAL(12,2))),
        (36, 14, 1, CAST(15900.00 AS DECIMAL(12,2)), CAST(11400.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(15900.00 AS DECIMAL(12,2))),
        (36, 27, 1, CAST(21900.00 AS DECIMAL(12,2)), CAST(15800.00 AS DECIMAL(12,2)), CAST(0.00 AS DECIMAL(12,2)), CAST(21900.00 AS DECIMAL(12,2)));

    /* ── 20. Recalculo por conjuntos de los totales del pedido ───────────
       subtotal          = SUM(cantidad * precio_unitario_historico)
       descuento_total   = SUM(cantidad * descuento_unitario_historico)
       costo_envio       = tarifa de la zona de envio
       total             = (subtotal - descuento_total) + costo_envio
       subtotal_linea ya quedo = cantidad * (precio_historico - descuento_historico). */
    UPDATE p
       SET subtotal        = d.subtotal,
           descuento_total = d.descuento_total,
           costo_envio     = z.tarifa,
           total           = (d.subtotal - d.descuento_total) + z.tarifa
      FROM dbo.Pedido p
      JOIN (SELECT dp.pedido_id,
                   SUM(CAST(dp.cantidad AS DECIMAL(12,2)) * dp.precio_unitario_historico)    AS subtotal,
                   SUM(CAST(dp.cantidad AS DECIMAL(12,2)) * dp.descuento_unitario_historico) AS descuento_total
              FROM dbo.DetallePedido dp
             GROUP BY dp.pedido_id) d ON d.pedido_id = p.pedido_id
      JOIN dbo.ZonaEnvio z ON z.zona_id = p.zona_envio_id;

    /* Verificacion inmediata linea a linea (inmutabilidad del calculo). */
    DECLARE @lineas_incoherentes INT = (
        SELECT COUNT(*)
          FROM dbo.DetallePedido
         WHERE subtotal_linea <> CAST(cantidad * (precio_unitario_historico - descuento_unitario_historico) AS DECIMAL(12,2)));
    IF @lineas_incoherentes > 0
        BEGIN
            ;THROW 51101, N'DetallePedido.subtotal_linea no coincide con cantidad x (precio - descuento).', 1;
        END;

    /* ── 21. Historial de estados (secuencia coherente por pedido) ──────── */
    INSERT INTO dbo.HistorialEstadoPedido (pedido_id, estado_anterior, estado_nuevo, usuario_id, observacion, fecha_cambio) VALUES
        (1, NULL, N'Pendiente', 3, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-01-08 10:15:00' AS DATETIME2(0))),
        (1, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-01-08 11:15:00' AS DATETIME2(0))),
        (1, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-01-08 15:15:00' AS DATETIME2(0))),
        (1, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-01-09 12:15:00' AS DATETIME2(0))),
        (1, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-01-11 12:15:00' AS DATETIME2(0))),
        (2, NULL, N'Pendiente', 3, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-06-17 19:40:00' AS DATETIME2(0))),
        (2, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-06-17 20:40:00' AS DATETIME2(0))),
        (2, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-06-18 01:40:00' AS DATETIME2(0))),
        (2, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-06-18 21:40:00' AS DATETIME2(0))),
        (3, NULL, N'Pendiente', 4, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-01-22 13:05:00' AS DATETIME2(0))),
        (3, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-01-22 14:05:00' AS DATETIME2(0))),
        (3, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-01-22 18:05:00' AS DATETIME2(0))),
        (3, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-01-23 15:05:00' AS DATETIME2(0))),
        (3, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-01-25 15:05:00' AS DATETIME2(0))),
        (4, NULL, N'Pendiente', 4, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-07-03 09:30:00' AS DATETIME2(0))),
        (4, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-07-03 10:30:00' AS DATETIME2(0))),
        (4, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-07-03 14:30:00' AS DATETIME2(0))),
        (4, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-07-04 11:30:00' AS DATETIME2(0))),
        (4, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-07-06 11:30:00' AS DATETIME2(0))),
        (5, NULL, N'Pendiente', 5, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-02-05 16:20:00' AS DATETIME2(0))),
        (5, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-02-05 17:20:00' AS DATETIME2(0))),
        (5, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-02-05 21:20:00' AS DATETIME2(0))),
        (5, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-02-06 18:20:00' AS DATETIME2(0))),
        (5, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-02-08 18:20:00' AS DATETIME2(0))),
        (6, NULL, N'Pendiente', 5, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-08-19 11:50:00' AS DATETIME2(0))),
        (6, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-08-19 12:50:00' AS DATETIME2(0))),
        (6, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-08-19 16:50:00' AS DATETIME2(0))),
        (7, NULL, N'Pendiente', 6, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-02-27 20:10:00' AS DATETIME2(0))),
        (7, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-02-27 22:10:00' AS DATETIME2(0))),
        (7, 'Confirmado', N'Cancelado', 1, N'Cancelacion solicitada: se reintegra inventario y se reembolsa el pago.', CAST(N'2026-02-28 16:10:00' AS DATETIME2(0))),
        (8, NULL, N'Pendiente', 6, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-09-09 14:45:00' AS DATETIME2(0))),
        (8, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-09-09 15:45:00' AS DATETIME2(0))),
        (8, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-09-09 19:45:00' AS DATETIME2(0))),
        (8, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-09-10 16:45:00' AS DATETIME2(0))),
        (8, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-09-12 16:45:00' AS DATETIME2(0))),
        (9, NULL, N'Pendiente', 7, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-03-12 08:55:00' AS DATETIME2(0))),
        (9, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-03-12 09:55:00' AS DATETIME2(0))),
        (9, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-03-12 13:55:00' AS DATETIME2(0))),
        (9, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-03-13 10:55:00' AS DATETIME2(0))),
        (9, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-03-15 10:55:00' AS DATETIME2(0))),
        (10, NULL, N'Pendiente', 7, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-10-14 21:05:00' AS DATETIME2(0))),
        (10, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-10-14 22:05:00' AS DATETIME2(0))),
        (10, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-10-15 03:05:00' AS DATETIME2(0))),
        (10, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-10-15 23:05:00' AS DATETIME2(0))),
        (11, NULL, N'Pendiente', 8, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-03-25 12:35:00' AS DATETIME2(0))),
        (11, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-03-25 13:35:00' AS DATETIME2(0))),
        (11, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-03-25 17:35:00' AS DATETIME2(0))),
        (11, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-03-26 14:35:00' AS DATETIME2(0))),
        (11, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-03-28 14:35:00' AS DATETIME2(0))),
        (12, NULL, N'Pendiente', 8, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-10-28 17:25:00' AS DATETIME2(0))),
        (12, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-10-28 18:25:00' AS DATETIME2(0))),
        (13, NULL, N'Pendiente', 9, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-04-07 15:10:00' AS DATETIME2(0))),
        (13, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-04-07 16:10:00' AS DATETIME2(0))),
        (13, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-04-07 20:10:00' AS DATETIME2(0))),
        (13, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-04-08 17:10:00' AS DATETIME2(0))),
        (13, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-04-10 17:10:00' AS DATETIME2(0))),
        (14, NULL, N'Pendiente', 9, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-11-05 10:40:00' AS DATETIME2(0))),
        (14, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-11-05 11:40:00' AS DATETIME2(0))),
        (14, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-11-05 16:40:00' AS DATETIME2(0))),
        (14, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-11-06 12:40:00' AS DATETIME2(0))),
        (15, NULL, N'Pendiente', 10, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-04-21 18:00:00' AS DATETIME2(0))),
        (15, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-04-21 19:00:00' AS DATETIME2(0))),
        (15, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-04-21 23:00:00' AS DATETIME2(0))),
        (15, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-04-22 20:00:00' AS DATETIME2(0))),
        (15, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-04-24 20:00:00' AS DATETIME2(0))),
        (16, NULL, N'Pendiente', 10, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-11-12 13:15:00' AS DATETIME2(0))),
        (16, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-11-12 14:15:00' AS DATETIME2(0))),
        (16, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-11-12 18:15:00' AS DATETIME2(0))),
        (17, NULL, N'Pendiente', 11, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-05-06 09:20:00' AS DATETIME2(0))),
        (17, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-05-06 10:20:00' AS DATETIME2(0))),
        (17, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-05-06 14:20:00' AS DATETIME2(0))),
        (17, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-05-07 11:20:00' AS DATETIME2(0))),
        (17, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-05-09 11:20:00' AS DATETIME2(0))),
        (18, NULL, N'Pendiente', 11, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-07-22 16:55:00' AS DATETIME2(0))),
        (18, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-07-22 17:55:00' AS DATETIME2(0))),
        (18, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-07-22 21:55:00' AS DATETIME2(0))),
        (18, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-07-23 18:55:00' AS DATETIME2(0))),
        (18, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-07-25 18:55:00' AS DATETIME2(0))),
        (19, NULL, N'Pendiente', 12, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-05-19 11:30:00' AS DATETIME2(0))),
        (19, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-05-19 13:30:00' AS DATETIME2(0))),
        (19, 'Confirmado', N'Cancelado', 1, N'Cancelacion solicitada: se reintegra inventario y se reembolsa el pago.', CAST(N'2026-05-20 07:30:00' AS DATETIME2(0))),
        (20, NULL, N'Pendiente', 12, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-08-04 20:45:00' AS DATETIME2(0))),
        (20, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-08-04 21:45:00' AS DATETIME2(0))),
        (20, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-08-05 01:45:00' AS DATETIME2(0))),
        (20, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-08-05 22:45:00' AS DATETIME2(0))),
        (20, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-08-07 22:45:00' AS DATETIME2(0))),
        (21, NULL, N'Pendiente', 13, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-06-02 14:05:00' AS DATETIME2(0))),
        (21, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-06-02 15:05:00' AS DATETIME2(0))),
        (21, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-06-02 19:05:00' AS DATETIME2(0))),
        (21, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-06-03 16:05:00' AS DATETIME2(0))),
        (21, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-06-05 16:05:00' AS DATETIME2(0))),
        (22, NULL, N'Pendiente', 13, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-09-23 19:15:00' AS DATETIME2(0))),
        (22, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-09-23 20:15:00' AS DATETIME2(0))),
        (22, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-09-24 01:15:00' AS DATETIME2(0))),
        (22, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-09-24 21:15:00' AS DATETIME2(0))),
        (23, NULL, N'Pendiente', 14, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-06-24 10:25:00' AS DATETIME2(0))),
        (23, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-06-24 11:25:00' AS DATETIME2(0))),
        (23, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-06-24 15:25:00' AS DATETIME2(0))),
        (23, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-06-25 12:25:00' AS DATETIME2(0))),
        (23, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-06-27 12:25:00' AS DATETIME2(0))),
        (24, NULL, N'Pendiente', 14, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-11-18 21:35:00' AS DATETIME2(0))),
        (24, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-11-18 22:35:00' AS DATETIME2(0))),
        (25, NULL, N'Pendiente', 15, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-07-09 12:50:00' AS DATETIME2(0))),
        (25, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-07-09 13:50:00' AS DATETIME2(0))),
        (25, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-07-09 17:50:00' AS DATETIME2(0))),
        (25, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-07-10 14:50:00' AS DATETIME2(0))),
        (25, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-07-12 14:50:00' AS DATETIME2(0))),
        (26, NULL, N'Pendiente', 15, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-10-02 08:40:00' AS DATETIME2(0))),
        (26, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-10-02 09:40:00' AS DATETIME2(0))),
        (26, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-10-02 14:40:00' AS DATETIME2(0))),
        (26, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-10-03 10:40:00' AS DATETIME2(0))),
        (27, NULL, N'Pendiente', 16, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-07-30 17:05:00' AS DATETIME2(0))),
        (27, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-07-30 18:05:00' AS DATETIME2(0))),
        (27, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-07-30 22:05:00' AS DATETIME2(0))),
        (27, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-07-31 19:05:00' AS DATETIME2(0))),
        (27, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-08-02 19:05:00' AS DATETIME2(0))),
        (28, NULL, N'Pendiente', 16, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-11-24 15:20:00' AS DATETIME2(0))),
        (28, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-11-24 16:20:00' AS DATETIME2(0))),
        (28, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-11-24 20:20:00' AS DATETIME2(0))),
        (28, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-11-25 17:20:00' AS DATETIME2(0))),
        (28, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-11-27 17:20:00' AS DATETIME2(0))),
        (29, NULL, N'Pendiente', 17, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-08-11 13:45:00' AS DATETIME2(0))),
        (29, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-08-11 14:45:00' AS DATETIME2(0))),
        (29, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-08-11 18:45:00' AS DATETIME2(0))),
        (29, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-08-12 15:45:00' AS DATETIME2(0))),
        (29, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-08-14 15:45:00' AS DATETIME2(0))),
        (30, NULL, N'Pendiente', 17, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-09-16 18:30:00' AS DATETIME2(0))),
        (30, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-09-16 19:30:00' AS DATETIME2(0))),
        (30, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-09-17 00:30:00' AS DATETIME2(0))),
        (30, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-09-17 20:30:00' AS DATETIME2(0))),
        (31, NULL, N'Pendiente', 18, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-08-26 10:10:00' AS DATETIME2(0))),
        (31, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-08-26 12:10:00' AS DATETIME2(0))),
        (31, 'Confirmado', N'Cancelado', 1, N'Cancelacion solicitada: se reintegra inventario y se reembolsa el pago.', CAST(N'2026-08-27 06:10:00' AS DATETIME2(0))),
        (32, NULL, N'Pendiente', 18, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-10-07 20:25:00' AS DATETIME2(0))),
        (32, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-10-07 21:25:00' AS DATETIME2(0))),
        (32, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-10-08 01:25:00' AS DATETIME2(0))),
        (32, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-10-08 22:25:00' AS DATETIME2(0))),
        (32, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-10-10 22:25:00' AS DATETIME2(0))),
        (33, NULL, N'Pendiente', 19, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-09-01 09:55:00' AS DATETIME2(0))),
        (33, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-09-01 10:55:00' AS DATETIME2(0))),
        (33, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-09-01 14:55:00' AS DATETIME2(0))),
        (33, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-09-02 11:55:00' AS DATETIME2(0))),
        (33, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-09-04 11:55:00' AS DATETIME2(0))),
        (34, NULL, N'Pendiente', 19, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-10-20 16:40:00' AS DATETIME2(0))),
        (34, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-10-20 17:40:00' AS DATETIME2(0))),
        (34, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-10-20 21:40:00' AS DATETIME2(0))),
        (34, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-10-21 18:40:00' AS DATETIME2(0))),
        (34, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-10-23 18:40:00' AS DATETIME2(0))),
        (35, NULL, N'Pendiente', 3, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-02-11 11:45:00' AS DATETIME2(0))),
        (35, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-02-11 12:45:00' AS DATETIME2(0))),
        (35, 'Confirmado', N'En preparacion', 1, N'Bodega prepara los activos digitales del pedido.', CAST(N'2026-02-11 16:45:00' AS DATETIME2(0))),
        (35, 'En preparacion', N'Enviado', 2, N'Codigos asignados y correo de entrega enviado.', CAST(N'2026-02-12 13:45:00' AS DATETIME2(0))),
        (35, 'Enviado', N'Entregado', 2, N'Cliente confirma la recepcion; pedido cerrado.', CAST(N'2026-02-14 13:45:00' AS DATETIME2(0))),
        (36, NULL, N'Pendiente', 4, N'Pedido creado desde el carrito del cliente.', CAST(N'2026-11-26 19:35:00' AS DATETIME2(0))),
        (36, 'Pendiente', N'Confirmado', 2, N'Pago simulado aprobado; stock reservado.', CAST(N'2026-11-26 20:35:00' AS DATETIME2(0)));

    /* ── 22. Pagos simulados (Aprobado / Reembolsado en cancelados) ─────── */
    INSERT INTO dbo.PagoSimulado (pedido_id, metodo_pago_id, monto, estado, referencia, fecha_pago)
    SELECT p.pedido_id,
           CAST((p.pedido_id % 3) + 1 AS INT)               AS metodo_pago_id,
           p.total                                          AS monto,
           CASE WHEN p.estado_actual = N'Cancelado' THEN N'Reembolsado' ELSE N'Aprobado' END AS estado,
           N'PAGO-' + RIGHT(N'000000' + CONVERT(NVARCHAR(10), p.pedido_id), 6) + N'-VX' AS referencia,
           DATEADD(MINUTE, 6, p.fecha_pedido)               AS fecha_pago
      FROM dbo.Pedido p;

    /* ── 23. Envios (Digital si zona 1, FisicoSimulado si no) ───────────── */
    INSERT INTO dbo.Envio (pedido_id, tipo_entrega, estado, codigo_seguimiento, fecha_envio, fecha_entrega)
    SELECT p.pedido_id,
           CASE WHEN z.codigo = N'DIGITAL' THEN N'Digital' ELSE N'FisicoSimulado' END,
           CASE p.estado_actual
                WHEN N'Pendiente'     THEN N'Pendiente'
                WHEN N'Confirmado'    THEN N'Pendiente'
                WHEN N'En preparacion' THEN N'Preparando'
                WHEN N'Enviado'       THEN N'Enviado'
                WHEN N'Entregado'     THEN N'Entregado'
                ELSE N'Cancelado' END,
           N'VX-' + CASE WHEN z.codigo = N'DIGITAL' THEN N'DIG' ELSE N'FIS' END + N'-'
                 + RIGHT(N'000000' + CONVERT(NVARCHAR(10), p.pedido_id), 6),
           CASE p.estado_actual
                WHEN N'Enviado'   THEN DATEADD(HOUR, 26, p.fecha_pedido)
                WHEN N'Entregado' THEN DATEADD(HOUR, 26, p.fecha_pedido)
                ELSE NULL END,
           CASE p.estado_actual
                WHEN N'Entregado' THEN DATEADD(HOUR, 74, p.fecha_pedido)
                ELSE NULL END
      FROM dbo.Pedido p
      JOIN dbo.ZonaEnvio z ON z.zona_id = p.zona_envio_id;

    /* ── 24. Movimientos de inventario ──────────────────────────────────
       a) Entrada inicial por producto, calculada para que el saldo final
          despues de salidas, devoluciones y ajustes sea el stock objetivo
          (los 12 primeros productos cuadran con data_adapter.js).
       b) Salida por cada linea de DetallePedido (incluye los 3 cancelados).
       c) Devolucion por cada linea de los 3 pedidos Cancelado.
       d) Ajustes auditados con motivo (positivos y negativos). */

    -- a) Entrada inicial (50 movimientos)
    INSERT INTO dbo.MovimientoInventario (producto_id, tipo, signo, cantidad, usuario_id, pedido_id, motivo, fecha)
    VALUES
        (1, N'Entrada', 1, 20, 1, NULL, N'Carga inicial de inventario para VX-ASH-STEAM-GL (lote 2026-01).', CAST(N'2026-01-05 08:01:00' AS DATETIME2(0))),
        (2, N'Entrada', 1, 27, 1, NULL, N'Carga inicial de inventario para VX-CAU-STEAM-GL (lote 2026-01).', CAST(N'2026-01-05 08:02:00' AS DATETIME2(0))),
        (3, N'Entrada', 1, 5, 1, NULL, N'Carga inicial de inventario para VX-ORB-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:03:00' AS DATETIME2(0))),
        (4, N'Entrada', 1, 46, 1, NULL, N'Carga inicial de inventario para VX-GC25-GL (lote 2026-01).', CAST(N'2026-01-05 08:04:00' AS DATETIME2(0))),
        (5, N'Entrada', 1, 5, 1, NULL, N'Carga inicial de inventario para VX-AC15-XBX-GL (lote 2026-01).', CAST(N'2026-01-05 08:05:00' AS DATETIME2(0))),
        (6, N'Entrada', 1, 11, 1, NULL, N'Carga inicial de inventario para VX-SKN-NUC-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:06:00' AS DATETIME2(0))),
        (7, N'Entrada', 1, 10, 1, NULL, N'Carga inicial de inventario para VX-SKN-FAN-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:07:00' AS DATETIME2(0))),
        (8, N'Entrada', 1, 17, 1, NULL, N'Carga inicial de inventario para VX-DLC-NIE-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:08:00' AS DATETIME2(0))),
        (9, N'Entrada', 1, 13, 1, NULL, N'Carga inicial de inventario para VX-DLC-MER-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:09:00' AS DATETIME2(0))),
        (10, N'Entrada', 1, 5, 1, NULL, N'Carga inicial de inventario para VX-DEMO-IN7-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:10:00' AS DATETIME2(0))),
        (11, N'Entrada', 1, 5, 1, NULL, N'Carga inicial de inventario para VX-DEMO-BIB-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:11:00' AS DATETIME2(0))),
        (12, N'Entrada', 1, 40, 1, NULL, N'Carga inicial de inventario para VX-COIN-1200-GL (lote 2026-01).', CAST(N'2026-01-05 08:12:00' AS DATETIME2(0))),
        (13, N'Entrada', 1, 22, 1, NULL, N'Carga inicial de inventario para VX-BRU-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:13:00' AS DATETIME2(0))),
        (14, N'Entrada', 1, 18, 1, NULL, N'Carga inicial de inventario para VX-BRU-EPC-LATAM (lote 2026-01).', CAST(N'2026-01-05 08:14:00' AS DATETIME2(0))),
        (15, N'Entrada', 1, 26, 1, NULL, N'Carga inicial de inventario para VX-SOL-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:15:00' AS DATETIME2(0))),
        (16, N'Entrada', 1, 15, 1, NULL, N'Carga inicial de inventario para VX-SOL-PSN-EU (lote 2026-01).', CAST(N'2026-01-05 08:16:00' AS DATETIME2(0))),
        (17, N'Entrada', 1, 26, 1, NULL, N'Carga inicial de inventario para VX-KRO-XBX-NA (lote 2026-01).', CAST(N'2026-01-05 08:17:00' AS DATETIME2(0))),
        (18, N'Entrada', 1, 18, 1, NULL, N'Carga inicial de inventario para VX-KRO-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:18:00' AS DATETIME2(0))),
        (19, N'Entrada', 1, 6, 1, NULL, N'Carga inicial de inventario para VX-BRU-DLC-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:19:00' AS DATETIME2(0))),
        (20, N'Entrada', 1, 6, 1, NULL, N'Carga inicial de inventario para VX-KRO-DLC-STM-EU (lote 2026-01).', CAST(N'2026-01-05 08:20:00' AS DATETIME2(0))),
        (21, N'Entrada', 1, 14, 1, NULL, N'Carga inicial de inventario para VX-SOL-DLC-XBX-NA (lote 2026-01).', CAST(N'2026-01-05 08:21:00' AS DATETIME2(0))),
        (22, N'Entrada', 1, 10, 1, NULL, N'Carga inicial de inventario para VX-ASH-XBX-GL (lote 2026-01).', CAST(N'2026-01-05 08:22:00' AS DATETIME2(0))),
        (23, N'Entrada', 1, 6, 1, NULL, N'Carga inicial de inventario para VX-ASH-PSN-LATAM (lote 2026-01).', CAST(N'2026-01-05 08:23:00' AS DATETIME2(0))),
        (24, N'Entrada', 1, 17, 1, NULL, N'Carga inicial de inventario para VX-ASH2-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:24:00' AS DATETIME2(0))),
        (25, N'Entrada', 1, 11, 1, NULL, N'Carga inicial de inventario para VX-ASH2-XBX-NA (lote 2026-01).', CAST(N'2026-01-05 08:25:00' AS DATETIME2(0))),
        (26, N'Entrada', 1, 13, 1, NULL, N'Carga inicial de inventario para VX-CAU2-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:26:00' AS DATETIME2(0))),
        (27, N'Entrada', 1, 17, 1, NULL, N'Carga inicial de inventario para VX-CAU-EPC-EU (lote 2026-01).', CAST(N'2026-01-05 08:27:00' AS DATETIME2(0))),
        (28, N'Entrada', 1, 22, 1, NULL, N'Carga inicial de inventario para VX-MER-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:28:00' AS DATETIME2(0))),
        (29, N'Entrada', 1, 12, 1, NULL, N'Carga inicial de inventario para VX-MER-PSN-LATAM (lote 2026-01).', CAST(N'2026-01-05 08:29:00' AS DATETIME2(0))),
        (30, N'Entrada', 1, 30, 1, NULL, N'Carga inicial de inventario para VX-ARC-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:30:00' AS DATETIME2(0))),
        (31, N'Entrada', 1, 10, 1, NULL, N'Carga inicial de inventario para VX-ARC-NSW-GL (lote 2026-01).', CAST(N'2026-01-05 08:31:00' AS DATETIME2(0))),
        (32, N'Entrada', 1, 20, 1, NULL, N'Carga inicial de inventario para VX-ARC2-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:32:00' AS DATETIME2(0))),
        (33, N'Entrada', 1, 21, 1, NULL, N'Carga inicial de inventario para VX-NIE-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:33:00' AS DATETIME2(0))),
        (34, N'Entrada', 1, 5, 1, NULL, N'Carga inicial de inventario para VX-NIE-NSW-EU (lote 2026-01).', CAST(N'2026-01-05 08:34:00' AS DATETIME2(0))),
        (35, N'Entrada', 1, 28, 1, NULL, N'Carga inicial de inventario para VX-VOR-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:35:00' AS DATETIME2(0))),
        (36, N'Entrada', 1, 13, 1, NULL, N'Carga inicial de inventario para VX-VOR-PSN-GL (lote 2026-01).', CAST(N'2026-01-05 08:36:00' AS DATETIME2(0))),
        (37, N'Entrada', 1, 11, 1, NULL, N'Carga inicial de inventario para VX-ORB-XBX-NA (lote 2026-01).', CAST(N'2026-01-05 08:37:00' AS DATETIME2(0))),
        (38, N'Entrada', 1, 17, 1, NULL, N'Carga inicial de inventario para VX-ORB2-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:38:00' AS DATETIME2(0))),
        (39, N'Entrada', 1, 46, 1, NULL, N'Carga inicial de inventario para VX-GC50-GL (lote 2026-01).', CAST(N'2026-01-05 08:39:00' AS DATETIME2(0))),
        (40, N'Entrada', 1, 58, 1, NULL, N'Carga inicial de inventario para VX-GC10-LATAM (lote 2026-01).', CAST(N'2026-01-05 08:40:00' AS DATETIME2(0))),
        (41, N'Entrada', 1, 9, 1, NULL, N'Carga inicial de inventario para VX-GC25-LATAM (lote 2026-01).', CAST(N'2026-01-05 08:41:00' AS DATETIME2(0))),
        (42, N'Entrada', 1, 29, 1, NULL, N'Carga inicial de inventario para VX-ACS20-XBX-EU (lote 2026-01).', CAST(N'2026-01-05 08:42:00' AS DATETIME2(0))),
        (43, N'Entrada', 1, 19, 1, NULL, N'Carga inicial de inventario para VX-MER-GC15-GL (lote 2026-01).', CAST(N'2026-01-05 08:43:00' AS DATETIME2(0))),
        (44, N'Entrada', 1, 10, 1, NULL, N'Carga inicial de inventario para VX-SKN-BRU-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:44:00' AS DATETIME2(0))),
        (45, N'Entrada', 1, 15, 1, NULL, N'Carga inicial de inventario para VX-SKN-SOL-PSN-EU (lote 2026-01).', CAST(N'2026-01-05 08:45:00' AS DATETIME2(0))),
        (46, N'Entrada', 1, 23, 1, NULL, N'Carga inicial de inventario para VX-SKN-KRO-PC-NA (lote 2026-01).', CAST(N'2026-01-05 08:46:00' AS DATETIME2(0))),
        (47, N'Entrada', 1, 6, 1, NULL, N'Carga inicial de inventario para VX-DEMO-ORB-STM-GL (lote 2026-01).', CAST(N'2026-01-05 08:47:00' AS DATETIME2(0))),
        (48, N'Entrada', 1, 4, 1, NULL, N'Carga inicial de inventario para VX-DEMO-SOL-EPC-GL (lote 2026-01).', CAST(N'2026-01-05 08:48:00' AS DATETIME2(0))),
        (49, N'Entrada', 1, 22, 1, NULL, N'Carga inicial de inventario para VX-COIN-5000-GL (lote 2026-01).', CAST(N'2026-01-05 08:49:00' AS DATETIME2(0))),
        (50, N'Entrada', 1, 16, 1, NULL, N'Carga inicial de inventario para VX-COIN-BRU-800-GL (lote 2026-01).', CAST(N'2026-01-05 08:50:00' AS DATETIME2(0)));

    -- b) Salida por cada linea de pedido (signo = -1)
    INSERT INTO dbo.MovimientoInventario (producto_id, tipo, signo, cantidad, usuario_id, pedido_id, motivo, fecha)
    SELECT dp.producto_id, N'Salida', -1, dp.cantidad, 2, dp.pedido_id,
           N'Reserva por confirmacion del pedido #' + CONVERT(NVARCHAR(10), dp.pedido_id) + N'.',
           DATEADD(MINUTE, 5, p.fecha_pedido)
      FROM dbo.DetallePedido dp
      JOIN dbo.Pedido p ON p.pedido_id = dp.pedido_id;

    -- c) Devolucion por cada linea de los pedidos Cancelado (signo = +1)
    INSERT INTO dbo.MovimientoInventario (producto_id, tipo, signo, cantidad, usuario_id, pedido_id, motivo, fecha)
    SELECT dp.producto_id, N'Devolucion', 1, dp.cantidad, 1, dp.pedido_id,
           N'Reintegro de inventario por cancelacion del pedido #' + CONVERT(NVARCHAR(10), dp.pedido_id) + N'.',
           DATEADD(HOUR, 20, p.fecha_pedido)
      FROM dbo.DetallePedido dp
      JOIN dbo.Pedido p ON p.pedido_id = dp.pedido_id
     WHERE p.estado_actual = N'Cancelado'
       AND p.inventario_devuelto = 1;

    -- d) Ajustes auditados (>= 6, con signo positivo y negativo)
    INSERT INTO dbo.MovimientoInventario (producto_id, tipo, signo, cantidad, usuario_id, pedido_id, motivo, fecha)
    VALUES
        (5, N'Ajuste', 1, 4, 1, NULL, N'Reconteo de bodega: se encontraron 4 tarjetas extra del lote AC15.', CAST(N'2026-01-15 09:00:00' AS DATETIME2(0))),
        (18, N'Ajuste', -1, 2, 2, NULL, N'Tarjetas dañadas por humedad durante el traslado interno.', CAST(N'2026-02-18 10:30:00' AS DATETIME2(0))),
        (22, N'Ajuste', 1, 3, 1, NULL, N'Reposición manual autorizada por compras para cubrir preventa.', CAST(N'2026-03-09 15:10:00' AS DATETIME2(0))),
        (33, N'Ajuste', -1, 1, 2, NULL, N'Clave duplicada en el lote de carga: se retira de inventario.', CAST(N'2026-04-14 11:25:00' AS DATETIME2(0))),
        (39, N'Ajuste', 1, 5, 1, NULL, N'Ingreso de un lote de gift cards impresas para el salón.', CAST(N'2026-05-21 08:45:00' AS DATETIME2(0))),
        (44, N'Ajuste', -1, 4, 2, NULL, N'Ajuste por error de digitación en la entrada del lote de skins.', CAST(N'2026-06-11 17:35:00' AS DATETIME2(0))),
        (49, N'Ajuste', 1, 6, 1, NULL, N'Ajuste positivo por devolución de un mayorista no registrada.', CAST(N'2026-09-03 12:15:00' AS DATETIME2(0))),
        (12, N'Ajuste', -1, 2, 2, NULL, N'Ajuste por sobregiro detectado en el conteo cíclico de monedas.', CAST(N'2026-10-27 16:05:00' AS DATETIME2(0)));

    /* ── 25. Inventario: existencia = SUM(cantidad * signo) ───────────────
       Se inserta en 0 con el stock_minimo del catalogo y se actualiza
       desde los movimientos: la conciliacion nunca puede descuadrar. */
    INSERT INTO dbo.Inventario (producto_id, existencia, stock_minimo, fecha_actualizacion)
    VALUES
        (1, 0, 5, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (2, 0, 4, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (3, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (4, 0, 10, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (5, 0, 5, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (6, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (7, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (8, 0, 4, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (9, 0, 5, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (10, 0, 2, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (11, 0, 2, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (12, 0, 8, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (13, 0, 4, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (14, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (15, 0, 4, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (16, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (17, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (18, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (19, 0, 4, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (20, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (21, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (22, 0, 4, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (23, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (24, 0, 4, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (25, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (26, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (27, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (28, 0, 4, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (29, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (30, 0, 5, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (31, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (32, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (33, 0, 4, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (34, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (35, 0, 5, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (36, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (37, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (38, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (39, 0, 8, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (40, 0, 8, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (41, 0, 6, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (42, 0, 4, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (43, 0, 4, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (44, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (45, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (46, 0, 3, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (47, 0, 2, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (48, 0, 2, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (49, 0, 5, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0))),
        (50, 0, 4, CAST(N'2026-01-05 08:00:00' AS DATETIME2(0)));

    UPDATE i
       SET existencia         = m.existencia,
           fecha_actualizacion = SYSUTCDATETIME()
      FROM dbo.Inventario i
      JOIN (SELECT producto_id, SUM(cantidad * signo) AS existencia
              FROM dbo.MovimientoInventario
             GROUP BY producto_id) m ON m.producto_id = i.producto_id;

    /* ── 26. Codigos digitales SOLO para productos con requiere_codigo = 1 ──
       - Reservado : lineas de pedidos Confirmado / En preparacion (detalle_pedido_id)
       - Entregado : lineas de pedidos Enviado / Entregado (detalle_pedido_id)
       - Disponible: exactamente Inventario.existencia por producto (sin pedido)
       Numeracion determinista con tally (hasta 1200) + ROW_NUMBER; codigo unico por producto. */
    ;WITH Tally AS (
        SELECT TOP (1200) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
          FROM (SELECT TOP (40) object_id FROM sys.all_objects ORDER BY object_id) a
         CROSS JOIN (SELECT TOP (40) object_id FROM sys.all_objects ORDER BY object_id) b
    ), Asignacion AS (
        -- Codigos Reservado
        SELECT dp.producto_id,
               dp.detalle_pedido_id,
               CAST(t.n AS INT) AS n,
               CAST(N'Reservado' AS NVARCHAR(20)) AS estado,
               p.fecha_pedido AS fecha_ref
          FROM dbo.DetallePedido dp
          JOIN dbo.Pedido p                ON p.pedido_id = dp.pedido_id
          JOIN dbo.Producto pr             ON pr.producto_id = dp.producto_id
          JOIN dbo.TipoProducto tp         ON tp.tipo_producto_id = pr.tipo_producto_id
          JOIN Tally t                     ON t.n <= dp.cantidad
         WHERE tp.requiere_codigo = 1
           AND p.estado_actual IN (N'Confirmado', N'En preparacion')
        UNION ALL
        -- Codigos Entregado
        SELECT dp.producto_id,
               dp.detalle_pedido_id,
               CAST(t.n AS INT) AS n,
               CAST(N'Entregado' AS NVARCHAR(20)) AS estado,
               p.fecha_pedido AS fecha_ref
          FROM dbo.DetallePedido dp
          JOIN dbo.Pedido p                ON p.pedido_id = dp.pedido_id
          JOIN dbo.Producto pr             ON pr.producto_id = dp.producto_id
          JOIN dbo.TipoProducto tp         ON tp.tipo_producto_id = pr.tipo_producto_id
          JOIN Tally t                     ON t.n <= dp.cantidad
         WHERE tp.requiere_codigo = 1
           AND p.estado_actual IN (N'Enviado', N'Entregado')
        UNION ALL
        -- Codigos Disponibles = existencia
        SELECT pr.producto_id,
               CAST(NULL AS INT) AS detalle_pedido_id,
               CAST(t.n AS INT)  AS n,
               CAST(N'Disponible' AS NVARCHAR(20)) AS estado,
               CAST(NULL AS DATETIME2) AS fecha_ref
          FROM dbo.Producto pr
          JOIN dbo.TipoProducto tp ON tp.tipo_producto_id = pr.tipo_producto_id
          JOIN dbo.Inventario i    ON i.producto_id = pr.producto_id
          JOIN Tally t             ON t.n <= i.existencia
         WHERE tp.requiere_codigo = 1
    ), Numerado AS (
        SELECT producto_id, detalle_pedido_id, estado, fecha_ref,
               ROW_NUMBER() OVER (PARTITION BY producto_id
                                ORDER BY CASE estado WHEN N'Reservado'  THEN 1
                                                     WHEN N'Entregado'  THEN 2
                                                     ELSE 3 END,
                                         detalle_pedido_id, n) AS seq
          FROM Asignacion
    )
    INSERT INTO dbo.CodigoDigital (producto_id, codigo_protegido, estado, detalle_pedido_id, fecha_creacion, fecha_asignacion)
    SELECT producto_id,
           N'VX-KEY-' + RIGHT(N'000' + CONVERT(NVARCHAR(10), producto_id), 3)
                      + N'-' + RIGHT(N'000000' + CONVERT(NVARCHAR(10), seq), 6)
                      + N'-' + RIGHT(N'000000' + CONVERT(NVARCHAR(10), (producto_id * 7919 + seq * 104729) % 1000000), 6)
                      + N'-VX',
           estado,
           detalle_pedido_id,
           CASE WHEN fecha_ref IS NULL THEN DATEADD(DAY, -150, SYSUTCDATETIME())
                ELSE fecha_ref END,
           CASE WHEN estado = N'Disponible' THEN NULL
                WHEN estado = N'Entregado'  THEN DATEADD(HOUR, 26, fecha_ref)
                ELSE NULL END
      FROM Numerado;

    /* ── 27. Resenas: solo pares (producto, cliente) con pedido Enviado o
       Entregado de ese producto (compra verificada), sin duplicados. ──── */
    INSERT INTO dbo.Resena (producto_id, cliente_id, calificacion, comentario, fecha) VALUES
        (1, 1, 5, N'El código venía protegido y se copió sin espacios; activó a la primera.', CAST(N'2026-01-13 00:15:00' AS DATETIME2(0))),
        (1, 16, 3, N'El producto cumple, aunque el correo de confirmación tardó un par de minutos.', CAST(N'2026-10-13 03:25:00' AS DATETIME2(0))),
        (3, 3, 5, N'El código venía protegido y se copió sin espacios; activó a la primera.', CAST(N'2026-02-11 16:20:00' AS DATETIME2(0))),
        (4, 13, 3, N'El envío físico simulado tardó dos días más de lo previsto, pero llegó bien.', CAST(N'2026-07-16 05:50:00' AS DATETIME2(0))),
        (8, 11, 4, N'Buen soporte: me explicaron la diferencia entre la variante GLOBAL y LATAM.', CAST(N'2026-09-29 05:15:00' AS DATETIME2(0))),
        (10, 4, 4, N'Región NA funcionó perfecto desde Costa Rica, tal como decía la ficha.', CAST(N'2026-09-17 17:45:00' AS DATETIME2(0))),
        (12, 7, 4, N'Buen precio en colones y el stock era el que decía la ficha. La entrega digital fue inmediata.', CAST(N'2026-11-12 06:40:00' AS DATETIME2(0))),
        (13, 13, 5, N'El código venía protegido y se copió sin espacios; activó a la primera.', CAST(N'2026-07-19 01:50:00' AS DATETIME2(0))),
        (14, 11, 4, N'Entrega simulada bien marcada como DEMO; no esperaba un ítem real y así quedó claro.', CAST(N'2026-06-12 20:05:00' AS DATETIME2(0))),
        (15, 13, 4, N'Compré dos variantes de región distinta sin problema; el SKU de cada una quedó clarísimo.', CAST(N'2026-07-20 11:50:00' AS DATETIME2(0))),
        (18, 1, 4, N'Me equivoqué de plataforma y el cambio fue rápido, sin cobro extra.', CAST(N'2026-06-27 11:40:00' AS DATETIME2(0))),
        (20, 9, 4, N'Sin problemas con el reembolso del pedido cancelado: quedó en el historial.', CAST(N'2026-05-18 18:20:00' AS DATETIME2(0))),
        (22, 17, 5, N'Buen precio en colones y el stock era el que decía la ficha. La entrega digital fue inmediata.', CAST(N'2026-09-14 11:55:00' AS DATETIME2(0))),
        (25, 2, 5, N'Cancelé antes del envío y me reintegraron el stock una sola vez, sin enredos.', CAST(N'2026-02-05 08:05:00' AS DATETIME2(0))),
        (26, 2, 4, N'El código venía protegido y se copió sin espacios; activó a la primera.', CAST(N'2026-07-17 21:30:00' AS DATETIME2(0))),
        (28, 16, 4, N'La cuenta demo cumplió para probar el cooperativo con el grupo.', CAST(N'2026-10-23 01:25:00' AS DATETIME2(0))),
        (29, 13, 5, N'El código venía protegido y se copió sin espacios; activó a la primera.', CAST(N'2026-07-25 10:50:00' AS DATETIME2(0))),
        (30, 9, 5, N'Buen precio en colones y el stock era el que decía la ficha. La entrega digital fue inmediata.', CAST(N'2026-08-08 07:55:00' AS DATETIME2(0))),
        (32, 10, 5, N'Región NA funcionó perfecto desde Costa Rica, tal como decía la ficha.', CAST(N'2026-08-22 04:45:00' AS DATETIME2(0))),
        (33, 7, 5, N'Precio de oferta real, no inflado antes del descuento. Se agradece.', CAST(N'2026-04-25 16:10:00' AS DATETIME2(0))),
        (35, 17, 5, N'Compré dos variantes de región distinta sin problema; el SKU de cada una quedó clarísimo.', CAST(N'2026-09-20 03:55:00' AS DATETIME2(0))),
        (37, 2, 5, N'Sin problemas con el reembolso del pedido cancelado: quedó en el historial.', CAST(N'2026-02-11 00:05:00' AS DATETIME2(0))),
        (39, 2, 4, N'Buen soporte: me explicaron la diferencia entre la variante GLOBAL y LATAM.', CAST(N'2026-02-11 17:05:00' AS DATETIME2(0))),
        (40, 1, 3, N'El envío físico simulado tardó dos días más de lo previsto, pero llegó bien.', CAST(N'2026-03-04 08:45:00' AS DATETIME2(0))),
        (41, 3, 5, N'Pagué con SINPE simulado y el pedido quedó Confirmado al instante.', CAST(N'2026-02-27 06:20:00' AS DATETIME2(0))),
        (42, 13, 4, N'Buen soporte: me explicaron la diferencia entre la variante GLOBAL y LATAM.', CAST(N'2026-07-31 19:50:00' AS DATETIME2(0))),
        (43, 9, 5, N'Compré dos variantes de región distinta sin problema; el SKU de cada una quedó clarísimo.', CAST(N'2026-05-29 09:20:00' AS DATETIME2(0))),
        (43, 14, 5, N'Buen precio en colones y el stock era el que decía la ficha. La entrega digital fue inmediata.', CAST(N'2026-08-23 10:05:00' AS DATETIME2(0))),
        (44, 15, 4, N'Buen soporte: me explicaron la diferencia entre la variante GLOBAL y LATAM.', CAST(N'2026-09-04 23:45:00' AS DATETIME2(0))),
        (46, 7, 3, N'El envío físico simulado tardó dos días más de lo previsto, pero llegó bien.', CAST(N'2026-05-02 18:10:00' AS DATETIME2(0)));

    /* ══════════════════════════════════════════════════════════════════════
       BLOQUE FINAL DE ASERCIONES (IF ... THROW).
       Si algo no concilia, el batch completo se revierte: la base nunca queda
       a medias. Los conteos se calculan en variables para que cada regla sea
       explicita y auditable.
       ══════════════════════════════════════════════════════════════════════ */

    DECLARE @n_marcas          INT,
            @n_categorias      INT,
            @n_tipos           INT,
            @n_plataformas     INT,
            @n_regiones        INT,
            @n_juegos          INT,
            @n_productos       INT,
            @n_imagenes        INT,
            @n_clientes        INT,
            @n_direcciones     INT,
            @n_pedidos         INT,
            @n_promociones     INT,
            @n_resenas         INT,
            @n_movimientos     INT,
            @n_codigos         INT,
            @n_carritos        INT,
            @n_pagos           INT,
            @n_envios          INT,
            @n_cancelados      INT,
            @n_meses           INT,
            @n_max_lineas      INT,
            @n_criticos        INT,
            @n_totales_malos   INT,
            @n_lineas_malos    INT,
            @n_inv_negativo    INT,
            @n_inv_descuadre   INT,
            @n_inv_sin_fila    INT,
            @n_cod_malos       INT,
            @n_cod_sobran      INT,
            @n_cod_sin_detalle INT,
            @n_cod_linea       INT,
            @n_cod_cancelados  INT,
            @n_res_invalidas   INT,
            @n_res_duplicadas  INT,
            @n_res_rango       INT,
            @n_pago_estado     INT,
            @n_envio_tipo      INT,
            @n_hist_roto       INT,
            @n_precios_malos   INT,
            @n_hash_invalidos  INT,
            @n_admin           INT,
            @n_cliente_rol     INT,
            @n_mapa_clientes   INT,
            @n_sin_direccion   INT;

    -- (1) Conteos minimos exigidos por el contrato (§2 y §6)
    SELECT @n_marcas      = COUNT(*) FROM dbo.Marca;
    SELECT @n_categorias  = COUNT(*) FROM dbo.Categoria;
    SELECT @n_tipos       = COUNT(*) FROM dbo.TipoProducto;
    SELECT @n_plataformas = COUNT(*) FROM dbo.Plataforma;
    SELECT @n_regiones    = COUNT(*) FROM dbo.RegionActivacion;
    SELECT @n_juegos      = COUNT(*) FROM dbo.Juego;
    SELECT @n_productos   = COUNT(*) FROM dbo.Producto;
    SELECT @n_imagenes    = COUNT(*) FROM dbo.ImagenProducto;
    SELECT @n_clientes    = COUNT(*) FROM dbo.Cliente;
    SELECT @n_direcciones = COUNT(*) FROM dbo.Direccion;
    SELECT @n_pedidos     = COUNT(*) FROM dbo.Pedido;
    SELECT @n_promociones = COUNT(*) FROM dbo.Promocion;
    SELECT @n_resenas     = COUNT(*) FROM dbo.Resena;
    SELECT @n_movimientos = COUNT(*) FROM dbo.MovimientoInventario;
    SELECT @n_codigos     = COUNT(*) FROM dbo.CodigoDigital;
    SELECT @n_carritos    = COUNT(*) FROM dbo.Carrito;
    SELECT @n_pagos       = COUNT(*) FROM dbo.PagoSimulado;
    SELECT @n_envios      = COUNT(*) FROM dbo.Envio;

    IF @n_marcas < 10
        BEGIN
            ;THROW 51110, N'Conteo invalido: se esperaban al menos 10 marcas.', 1;
        END;
    IF @n_categorias < 10
        BEGIN
            ;THROW 51111, N'Conteo invalido: se esperaban al menos 10 categorias.', 1;
        END;
    IF @n_tipos < 6
        BEGIN
            ;THROW 51112, N'Conteo invalido: se esperaban al menos 6 tipos de producto.', 1;
        END;
    IF @n_plataformas < 6
        BEGIN
            ;THROW 51113, N'Conteo invalido: se esperaban al menos 6 plataformas.', 1;
        END;
    IF @n_regiones < 4
        BEGIN
            ;THROW 51114, N'Conteo invalido: se esperaban al menos 4 regiones de activacion.', 1;
        END;
    IF @n_juegos < 15
        BEGIN
            ;THROW 51115, N'Conteo invalido: se esperaban al menos 15 juegos.', 1;
        END;
    IF @n_productos < 50
        BEGIN
            ;THROW 51116, N'Conteo invalido: se esperaban al menos 50 productos.', 1;
        END;
    IF @n_imagenes < 50
        BEGIN
            ;THROW 51117, N'Conteo invalido: se esperaba al menos una imagen por producto.', 1;
        END;
    IF @n_clientes < 20
        BEGIN
            ;THROW 51118, N'Conteo invalido: se esperaban al menos 20 clientes.', 1;
        END;
    IF @n_direcciones < 25
        BEGIN
            ;THROW 51119, N'Conteo invalido: se esperaban al menos 25 direcciones.', 1;
        END;
    IF @n_pedidos < 30
        BEGIN
            ;THROW 51120, N'Conteo invalido: se esperaban al menos 30 pedidos.', 1;
        END;
    IF @n_promociones < 5
        BEGIN
            ;THROW 51121, N'Conteo invalido: se esperaban al menos 5 promociones.', 1;
        END;
    IF @n_resenas < 20
        BEGIN
            ;THROW 51122, N'Conteo invalido: se esperaban al menos 20 resenas.', 1;
        END;
    IF @n_movimientos < 30
        BEGIN
            ;THROW 51123, N'Conteo invalido: se esperaban al menos 30 movimientos de inventario.', 1;
        END;
    IF @n_codigos < 30
        BEGIN
            ;THROW 51124, N'Conteo invalido: se esperaba un lote de codigos digitales generado.', 1;
        END;
    IF @n_carritos <> 20
        BEGIN
            ;THROW 51125, N'Se esperaba exactamente un carrito por cada uno de los 20 clientes.', 1;
        END;

    -- (2) Pedidos: 3 cancelados, clientes 18..20 sin compras, clientes 1..17 con 2+
    SELECT @n_cancelados = COUNT(*) FROM dbo.Pedido WHERE estado_actual = N'Cancelado';
    IF @n_cancelados <> 3
        BEGIN
            ;THROW 51130, N'Se esperaban exactamente 3 pedidos en estado Cancelado.', 1;
        END;
    DECLARE @cancelados_sin_devolucion INT = (
        SELECT COUNT(*) FROM dbo.Pedido
         WHERE estado_actual = N'Cancelado' AND inventario_devuelto <> 1);
    IF @cancelados_sin_devolucion > 0
        BEGIN
            ;THROW 51131, N'Todo pedido Cancelado debe tener inventario_devuelto = 1.', 1;
        END;
    DECLARE @pedidos_clientes_sin_compras INT = (
        SELECT COUNT(*) FROM dbo.Pedido WHERE cliente_id BETWEEN 18 AND 20);
    IF @pedidos_clientes_sin_compras > 0
        BEGIN
            ;THROW 51132, N'Los clientes 18..20 deben quedar sin pedidos para el reporte R8.', 1;
        END;
    DECLARE @clientes_con_pocos_pedidos INT = (
        SELECT COUNT(*)
          FROM dbo.Cliente c
         WHERE c.cliente_id BETWEEN 1 AND 17
           AND (SELECT COUNT(*) FROM dbo.Pedido p WHERE p.cliente_id = c.cliente_id) < 2);
    IF @clientes_con_pocos_pedidos > 0
        BEGIN
            ;THROW 51133, N'Cada cliente 1..17 debe tener al menos 2 pedidos.', 1;
        END;
    SELECT @n_meses = COUNT(DISTINCT MONTH(fecha_pedido))
      FROM dbo.Pedido
     WHERE YEAR(fecha_pedido) = 2026;
    IF @n_meses < 10
        BEGIN
            ;THROW 51134, N'Los pedidos deben cubrir al menos 10 meses distintos de 2026.', 1;
        END;
    SELECT @n_max_lineas = MAX(n)
      FROM (SELECT COUNT(*) AS n FROM dbo.DetallePedido GROUP BY pedido_id) x;
    IF @n_max_lineas > 8
        BEGIN
            ;THROW 51135, N'Ningun pedido puede tener mas de 8 lineas de detalle.', 1;
        END;
    IF @n_max_lineas < 7
        BEGIN
            ;THROW 51136, N'Debe existir al menos un pedido de 7 u 8 lineas.', 1;
        END;

    -- (3) Totales de pedido = detalle + zona de envio (conciliacion al centimo)
    SELECT @n_totales_malos = COUNT(*)
      FROM dbo.Pedido p
      JOIN (SELECT dp.pedido_id,
                   SUM(CAST(dp.cantidad AS DECIMAL(12,2)) * dp.precio_unitario_historico)    AS subtotal,
                   SUM(CAST(dp.cantidad AS DECIMAL(12,2)) * dp.descuento_unitario_historico) AS descuento
              FROM dbo.DetallePedido dp
             GROUP BY dp.pedido_id) d ON d.pedido_id = p.pedido_id
      JOIN dbo.ZonaEnvio z ON z.zona_id = p.zona_envio_id
     WHERE p.subtotal        <> d.subtotal
        OR p.descuento_total <> d.descuento
        OR p.costo_envio     <> z.tarifa
        OR p.total           <> (d.subtotal - d.descuento) + z.tarifa;
    IF @n_totales_malos > 0
        BEGIN
            ;THROW 51140, N'Pedido: subtotal/descuento_total/costo_envio/total no concilian con DetallePedido.', 1;
        END;
    SELECT @n_lineas_malos = COUNT(*)
      FROM dbo.DetallePedido
     WHERE subtotal_linea <> CAST(cantidad * (precio_unitario_historico - descuento_unitario_historico) AS DECIMAL(12,2));
    IF @n_lineas_malos > 0
        BEGIN
            ;THROW 51141, N'DetallePedido.subtotal_linea no concilia con cantidad x (precio - descuento).', 1;
        END;

    -- (4) Inventario: nunca negativo y siempre igual a la suma de movimientos
    SELECT @n_inv_negativo = COUNT(*) FROM dbo.Inventario WHERE existencia < 0;
    IF @n_inv_negativo > 0
        BEGIN
            ;THROW 51150, N'Inventario con existencia negativa.', 1;
        END;
    SELECT @n_inv_descuadre = COUNT(*)
      FROM dbo.Inventario i
      LEFT JOIN (SELECT producto_id, SUM(cantidad * signo) AS saldo
                   FROM dbo.MovimientoInventario
                  GROUP BY producto_id) m ON m.producto_id = i.producto_id
     WHERE i.existencia <> ISNULL(m.saldo, 0);
    IF @n_inv_descuadre > 0
        BEGIN
            ;THROW 51151, N'Inventario.existencia no coincide con SUM(cantidad * signo) de MovimientoInventario.', 1;
        END;
    SELECT @n_inv_sin_fila = COUNT(*)
      FROM dbo.Producto p
     WHERE NOT EXISTS (SELECT 1 FROM dbo.Inventario i WHERE i.producto_id = p.producto_id);
    IF @n_inv_sin_fila > 0
        BEGIN
            ;THROW 51152, N'Todo producto debe tener su fila de Inventario.', 1;
        END;
    SELECT @n_criticos = COUNT(*)
      FROM dbo.Inventario i
     WHERE i.existencia <= i.stock_minimo;
    IF @n_criticos < 6
        BEGIN
            ;THROW 51153, N'Se esperaban al menos 6 productos criticos (existencia <= stock_minimo) para R6.', 1;
        END;

    -- (5) Codigos digitales: Disponible = existencia en productos con requiere_codigo = 1
    SELECT @n_cod_malos = COUNT(*)
      FROM dbo.Producto pr
      JOIN dbo.TipoProducto tp ON tp.tipo_producto_id = pr.tipo_producto_id
      JOIN dbo.Inventario i    ON i.producto_id = pr.producto_id
     WHERE tp.requiere_codigo = 1
       AND i.existencia <> (SELECT COUNT(*)
                              FROM dbo.CodigoDigital cd
                             WHERE cd.producto_id = pr.producto_id
                               AND cd.estado = N'Disponible'
                               AND cd.detalle_pedido_id IS NULL);
    IF @n_cod_malos > 0
        BEGIN
            ;THROW 51160, N'CodigoDigital: los codigos Disponible no coinciden con Inventario.existencia.', 1;
        END;
    SELECT @n_cod_sobran = COUNT(*)
      FROM dbo.CodigoDigital cd
      JOIN dbo.Producto pr     ON pr.producto_id = cd.producto_id
      JOIN dbo.TipoProducto tp ON tp.tipo_producto_id = pr.tipo_producto_id
     WHERE tp.requiere_codigo = 0;
    IF @n_cod_sobran > 0
        BEGIN
            ;THROW 51161, N'No debe haber codigos digitales para productos que no los requieren.', 1;
        END;
    SELECT @n_cod_sin_detalle = COUNT(*)
      FROM dbo.CodigoDigital
     WHERE estado IN (N'Reservado', N'Entregado')
       AND detalle_pedido_id IS NULL;
    IF @n_cod_sin_detalle > 0
        BEGIN
            ;THROW 51162, N'Todo codigo Reservado o Entregado debe estar vinculado a un detalle de pedido.', 1;
        END;
    SELECT @n_cod_linea = COUNT(*)
      FROM dbo.DetallePedido dp
      JOIN dbo.Pedido p        ON p.pedido_id = dp.pedido_id
      JOIN dbo.Producto pr     ON pr.producto_id = dp.producto_id
      JOIN dbo.TipoProducto tp ON tp.tipo_producto_id = pr.tipo_producto_id
     WHERE tp.requiere_codigo = 1
       AND p.estado_actual IN (N'Confirmado', N'En preparacion', N'Enviado', N'Entregado')
       AND (SELECT COUNT(*)
              FROM dbo.CodigoDigital cd
             WHERE cd.detalle_pedido_id = dp.detalle_pedido_id) <> dp.cantidad;
    IF @n_cod_linea > 0
        BEGIN
            ;THROW 51163, N'Cada linea con requiere_codigo = 1 debe tener exactamente cantidad codigos asignados.', 1;
        END;
    SELECT @n_cod_cancelados = COUNT(*)
      FROM dbo.DetallePedido dp
      JOIN dbo.Pedido p        ON p.pedido_id = dp.pedido_id
      JOIN dbo.Producto pr     ON pr.producto_id = dp.producto_id
      JOIN dbo.TipoProducto tp ON tp.tipo_producto_id = pr.tipo_producto_id
     WHERE tp.requiere_codigo = 1
       AND p.estado_actual = N'Cancelado'
       AND EXISTS (SELECT 1 FROM dbo.CodigoDigital cd WHERE cd.detalle_pedido_id = dp.detalle_pedido_id);
    IF @n_cod_cancelados > 0
        BEGIN
            ;THROW 51164, N'Un pedido Cancelado no debe retener codigos digitales asignados.', 1;
        END;

    -- (6) Resenas: compra verificada, sin duplicados y calificacion 1..5
    SELECT @n_res_invalidas = COUNT(*)
      FROM dbo.Resena r
     WHERE NOT EXISTS (SELECT 1
                         FROM dbo.Pedido p
                         JOIN dbo.DetallePedido dp ON dp.pedido_id = p.pedido_id
                        WHERE p.cliente_id  = r.cliente_id
                          AND dp.producto_id = r.producto_id
                          AND p.estado_actual IN (N'Enviado', N'Entregado'));
    IF @n_res_invalidas > 0
        BEGIN
            ;THROW 51170, N'Existe una resena de un cliente sin pedido Enviado/Entregado de ese producto.', 1;
        END;
    SELECT @n_res_duplicadas = COUNT(*)
      FROM (SELECT producto_id, cliente_id
              FROM dbo.Resena
             GROUP BY producto_id, cliente_id
            HAVING COUNT(*) > 1) x;
    IF @n_res_duplicadas > 0
        BEGIN
            ;THROW 51171, N'Resenas duplicadas para el mismo producto y cliente.', 1;
        END;
    SELECT @n_res_rango = COUNT(*) FROM dbo.Resena WHERE calificacion < 1 OR calificacion > 5;
    IF @n_res_rango > 0
        BEGIN
            ;THROW 51172, N'Calificacion de resena fuera del rango 1..5.', 1;
        END;

    -- (7) Pagos, envios e historial: uno por pedido y estado coherente
    IF @n_pagos <> @n_pedidos
        BEGIN
            ;THROW 51180, N'Debe existir exactamente un pago simulado por pedido.', 1;
        END;
    SELECT @n_pago_estado = COUNT(*)
      FROM dbo.Pedido p
      JOIN dbo.PagoSimulado ps ON ps.pedido_id = p.pedido_id
     WHERE (p.estado_actual =  N'Cancelado' AND ps.estado <> N'Reembolsado')
        OR (p.estado_actual <> N'Cancelado' AND ps.estado <> N'Aprobado');
    IF @n_pago_estado > 0
        BEGIN
            ;THROW 51181, N'Estado de PagoSimulado incoherente con el estado del pedido.', 1;
        END;
    IF @n_envios <> @n_pedidos
        BEGIN
            ;THROW 51182, N'Debe existir exactamente un envio por pedido.', 1;
        END;
    SELECT @n_envio_tipo = COUNT(*)
      FROM dbo.Envio e
      JOIN dbo.Pedido p    ON p.pedido_id = e.pedido_id
      JOIN dbo.ZonaEnvio z ON z.zona_id = p.zona_envio_id
     WHERE (z.codigo =  N'DIGITAL' AND e.tipo_entrega <> N'Digital')
        OR (z.codigo <> N'DIGITAL' AND e.tipo_entrega <> N'FisicoSimulado');
    IF @n_envio_tipo > 0
        BEGIN
            ;THROW 51183, N'Tipo de entrega incoherente con la zona de envio del pedido.', 1;
        END;
    SELECT @n_hist_roto = COUNT(*)
      FROM dbo.HistorialEstadoPedido h
      JOIN dbo.Pedido p ON p.pedido_id = h.pedido_id
     WHERE h.estado_nuevo = N'Cancelado'
       AND p.estado_actual <> N'Cancelado';
    IF @n_hist_roto > 0
        BEGIN
            ;THROW 51184, N'Historial incoherente: transiciones a Cancelado sin pedido cancelado.', 1;
        END;

    -- (8) Catalogo, usuarios y direcciones consistentes
    SELECT @n_precios_malos = COUNT(*)
      FROM dbo.Producto
     WHERE precio_actual <= 0
        OR costo_actual < 0
        OR costo_actual >= precio_actual
        OR (precio_anterior IS NOT NULL AND precio_anterior <= 0);
    IF @n_precios_malos > 0
        BEGIN
            ;THROW 51190, N'Producto con precio/costo invalido (se exige 0 <= costo_actual < precio_actual).', 1;
        END;
    SELECT @n_hash_invalidos = COUNT(*)
      FROM dbo.Usuario
     WHERE LEN(password_hash) < 60
        OR password_hash NOT LIKE N'$argon2id$%'
        OR LOWER(password_hash) LIKE N'%password%';
    IF @n_hash_invalidos > 0
        BEGIN
            ;THROW 51192, N'Usuario con password_hash invalido: se exige hash Argon2id simulado de 60+ caracteres, nunca texto plano.', 1;
        END;
    SELECT @n_admin = COUNT(*) FROM dbo.Usuario WHERE rol_id = 1;
    IF @n_admin <> 2
        BEGIN
            ;THROW 51193, N'Los usuarios 1 y 2 deben ser los unicos con rol ADMIN.', 1;
        END;
    SELECT @n_cliente_rol = COUNT(*) FROM dbo.Usuario WHERE rol_id = 2;
    IF @n_cliente_rol <> 20
        BEGIN
            ;THROW 51194, N'Se esperaban exactamente 20 usuarios con rol CLIENTE.', 1;
        END;
    SELECT @n_mapa_clientes = COUNT(*) FROM dbo.Cliente WHERE usuario_id <> cliente_id + 2;
    IF @n_mapa_clientes > 0
        BEGIN
            ;THROW 51195, N'Los clientes 1..20 deben apuntar a usuario_id 3..22.', 1;
        END;
    SELECT @n_sin_direccion = COUNT(*)
      FROM dbo.Cliente c
     WHERE NOT EXISTS (SELECT 1
                         FROM dbo.Direccion d
                        WHERE d.cliente_id = c.cliente_id
                          AND d.es_principal = 1);
    IF @n_sin_direccion > 0
        BEGIN
            ;THROW 51196, N'Todo cliente debe tener una direccion principal.', 1;
        END;

    PRINT N'Aserciones de integridad superadas.';
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;
    PRINT N'ERROR en 02_datos.sql: ' + ERROR_MESSAGE();
    THROW;
END CATCH
GO

/* ==========================================================================
   RESUMEN DE LA CARGA (ejecutar libremente para verificar)
   ========================================================================== */
SET NOCOUNT ON;

SELECT N'Rol' AS entidad, COUNT(*) AS filas FROM dbo.Rol
UNION ALL SELECT N'Usuario',              COUNT(*) FROM dbo.Usuario
UNION ALL SELECT N'Cliente',              COUNT(*) FROM dbo.Cliente
UNION ALL SELECT N'ZonaEnvio',            COUNT(*) FROM dbo.ZonaEnvio
UNION ALL SELECT N'Direccion',            COUNT(*) FROM dbo.Direccion
UNION ALL SELECT N'MetodoPago',           COUNT(*) FROM dbo.MetodoPago
UNION ALL SELECT N'Marca',                COUNT(*) FROM dbo.Marca
UNION ALL SELECT N'Categoria',            COUNT(*) FROM dbo.Categoria
UNION ALL SELECT N'TipoProducto',         COUNT(*) FROM dbo.TipoProducto
UNION ALL SELECT N'Plataforma',           COUNT(*) FROM dbo.Plataforma
UNION ALL SELECT N'RegionActivacion',     COUNT(*) FROM dbo.RegionActivacion
UNION ALL SELECT N'Juego',                COUNT(*) FROM dbo.Juego
UNION ALL SELECT N'Producto',             COUNT(*) FROM dbo.Producto
UNION ALL SELECT N'ImagenProducto',       COUNT(*) FROM dbo.ImagenProducto
UNION ALL SELECT N'Promocion',            COUNT(*) FROM dbo.Promocion
UNION ALL SELECT N'Carrito',              COUNT(*) FROM dbo.Carrito
UNION ALL SELECT N'DetalleCarrito',       COUNT(*) FROM dbo.DetalleCarrito
UNION ALL SELECT N'Pedido',               COUNT(*) FROM dbo.Pedido
UNION ALL SELECT N'DetallePedido',        COUNT(*) FROM dbo.DetallePedido
UNION ALL SELECT N'HistorialEstadoPedido',COUNT(*) FROM dbo.HistorialEstadoPedido
UNION ALL SELECT N'PagoSimulado',         COUNT(*) FROM dbo.PagoSimulado
UNION ALL SELECT N'Envio',                COUNT(*) FROM dbo.Envio
UNION ALL SELECT N'MovimientoInventario', COUNT(*) FROM dbo.MovimientoInventario
UNION ALL SELECT N'Inventario',           COUNT(*) FROM dbo.Inventario
UNION ALL SELECT N'CodigoDigital',        COUNT(*) FROM dbo.CodigoDigital
UNION ALL SELECT N'Resena',               COUNT(*) FROM dbo.Resena
ORDER BY entidad;
GO

SELECT TOP (12) p.producto_id, p.sku, p.nombre, p.precio_actual, p.precio_anterior,
       i.existencia, i.stock_minimo
  FROM dbo.Producto p
  JOIN dbo.Inventario i ON i.producto_id = p.producto_id
 WHERE p.producto_id <= 12
 ORDER BY p.producto_id;
GO

SELECT i.producto_id, p.sku, i.existencia, i.stock_minimo
  FROM dbo.Inventario i
  JOIN dbo.Producto p ON p.producto_id = i.producto_id
 WHERE i.existencia <= i.stock_minimo
 ORDER BY i.producto_id;
GO

SELECT p.estado_actual, COUNT(*) AS pedidos, SUM(p.total) AS total_colones
  FROM dbo.Pedido p
 GROUP BY p.estado_actual
 ORDER BY p.estado_actual;
GO

PRINT N'=== 02_datos.sql completado: VORTEX poblada y conciliada ===';
GO
