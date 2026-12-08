# API REST de directores (TEC_PELICULAS)

1. Tener la base TEC_PELICULAS en SQL Server, con TCP/IP habilitado.
2. Poner su usuario y clave en `.env`.
3. Ejecutar `cargo run`.

| Método | Ruta | Acción |
|---|---|---|
| GET | /api/directores | Listar |
| GET | /api/directores/1 | Obtener uno |
| POST | /api/directores | Crear |
| PUT | /api/directores/1 | Actualizar |
| DELETE | /api/directores/1 | Eliminar |

Cuerpo para POST (en PUT no se necesita IdDirector):

    { "IdDirector": 100, "Nombre": "Guillermo del Toro", "Pais": "México" }
