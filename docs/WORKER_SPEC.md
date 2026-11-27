# WORKER SPEC — VÓRTEX (Marketplace Gamer Digital · Estética Arcade / Item Shop + ASCII Interactivo + Galería 3D)

Construí el frontend interactivo de **VÓRTEX**, una tienda de claves digitales, gift cards, skins y cuentas de demostración ficticias, diseñada para integrarse con un backend en **Rust + Axum + Microsoft SQL Server** (Tiberius 0.12 + bb8; modo dual `mocks ↔ API` en `data_adapter.js`).

Entregá primero un prototipo funcional autocontenido (`index.html` + módulos JS/CSS limpios, sin pasos de compilación obligatorios para previsualización, servido por el `ServeDir` de Axum en `http://127.0.0.1:3000`) que cumpla con **todas** las especificaciones visuales, de interacción y de contrato de datos descritas abajo.

---

## ADENDA — ESTADO FINAL (Fase 3 · tema Arcade / Item Shop)

> **REEMPLAZO DE TEMA:** la identidad visual **risograph crema/cobalto** (Oswald/Newsreader) de la especificación original quedó **REEMPLAZADA** por la identidad final **Dirección B — Arcade / Item Shop**. Las secciones §1 a §7 fueron actualizadas en el lugar para reflejar el código real (`frontend/css/tokens.css`, `frontend/js/ascii_vortex.js`, `frontend/js/three_gallery.js`, `frontend/js/covers.js`). De la tipografía original solo sobrevive **DM Mono**. Sin euros: la moneda es exclusivamente **₡ CRC**.

- **Paleta arcade (`tokens.css`):** `--bg/--wall #0A0E1A` · `--surface/--page #111A2E` · `--surface-2/--drawer #17233D` · `--line/--border #2B3A5C` · `--ink/--white #F2F5FF` · `--muted/--ink-60 #8C97AD` · `--cyan #00E5FF` (texto sobre cyan `--on-cyan #04121A`) · `--magenta #FF2D7A` (texto blanco) · `--yellow #FFD84D` (texto `--on-yellow #0A0E1A`) · sombras duras `--hard: 4px 4px 0 #000` y `--hard-sm: 3px 3px 0 #000`.
- **Filtros separados y dinámicos desde SQL Server:** `#f-type` (**Tipo**, `tipo_producto_id`, los 6 registros de `dbo.TipoProducto`) y `#f-category` (**Categoría**, `categoria_id`, los 10 registros de `dbo.Categoria`), más Marca, Plataforma, Región y rango de precio, todos poblados desde las facetas de `GET /api/catalog` (`sp_facetas_catalogo`). Los enlaces del Hero ASCII (`[01] GAME KEYS`, `[02] GIFT CARDS`, `[03] SKINS & DEMO`) y las pills filtran por `tipo_producto_id` vía `#f-type`.
- **Checkout físico simulado:** las zonas con tarifa mayor a cero (`GAM` / `Resto del País`) muestran `#checkout-direccion` en el drawer, poblado desde `dbo.Direccion` (direcciones activas del cliente) con preselección automática de `es_principal`; sin direcciones muestra el aviso con el enlace **"Agregar dirección en Mi Cuenta →"**. El payload de `POST /api/checkout` incluye `direccion_id` (entero) y `tipo_entrega` (`'Digital'` | `'FisicoSimulado'`); el backend (`routes/shop.rs`) tiene respaldo seguro: si falta `direccion_id` toma la dirección principal activa vía `sp_listar_direcciones`, y si no hay ninguna deja pasar el error 400 real de `sp_confirmar_pedido`.
- **Backend confirmado:** 28 tablas 3FN · 40 FK `ON DELETE NO ACTION` + borrado lógico `activo BIT` · 6 índices no agrupados justificados · 4 vistas · **45 SPs** (35 en `sql/03_procedimientos.sql`, incluidos los 6 de soporte del Bloque 7B, + 10 reportes `sp_reporte_r1..r10` en `sql/06_reportes.sql`) · 2 triggers multi-fila con `SESSION_CONTEXT`. Rust: **Axum 0.7 + Tiberius 0.12 + bb8**, Argon2id real (+ hashes semilla demo `VortexDemo!2026`), JWT en cookie `HttpOnly` + `Authorization: Bearer`, extractores `AuthUser`/`AdminUser`/`OptionalAuthUser`, **42/42 pruebas `cargo test`**, `Cache-Control: no-cache` para `.js`/`.css` estáticos y `ServeDir` que sirve el frontend unificado en `http://127.0.0.1:3000`.
- **Frontend Fase 2/3:** modo dual `detectBackend()` (si `/api/health` responde, modo API; si no, mocks standalone sin romper nada); vistas `#acceso` (login/registro + botones demo Admin/Cliente), `#cuenta` (perfil, direcciones, pedidos con Imprimir/PDF/Cancelar/Reseñas y Biblioteca Digital que revela códigos solo en `Enviado`/`Entregado`) y `#admin` (8 pestañas, gráficos SVG R4/R9, export CSV autenticado).
- **Credenciales demo:** `admin@vortex.cr` y `valeria.rodriguez@ejemplo.cr`, clave `VortexDemo!2026` (verificables con la suite de pruebas de `backend/src/auth.rs` sobre los hashes semilla de `02_datos.sql`).

---

## 1. Sistema de Diseño, Paleta y Texturas (Obligatorio)

### 1.1 Tokens de color (`tokens.css`)
Usar estrictamente la estética final **Arcade / Item Shop: navy profundo con cian neón, magenta de alerta y amarillo de descuento** (Dirección B; reemplaza a la risograph crema/cobalto original):

| Token | Valor | Uso |
|---|---|---|
| `--bg` / `--wall` | `#0A0E1A` | Fondo principal, paredes del pasillo 3D y niebla WebGL |
| `--surface` / `--page` | `#111A2E` | Fondo de ficha de producto, vista lista y superficies elevadas |
| `--surface-2` / `--drawer` | `#17233D` | Superficies secundarias y fondo del panel lateral del carrito |
| `--floor` | `#0C1222` | Piso del pasillo 3D |
| `--band` | `#111A2E` | Banda de relacionados (contrato §1) |
| `--line` / `--border` | `#2B3A5C` | Bordes de chips, inputs y divisores |
| `--ink` / `--white` | `#F2F5FF` | Tipografía principal y texto sobre bloques oscuros |
| `--muted` / `--ink-60` | `#8C97AD` | Textos secundarios, descripciones y metadatos |
| `--ink-35` | `rgba(140, 151, 173, 0.35)` | Textos terciarios y placeholders |
| `--ink-15` | `rgba(43, 58, 92, 0.55)` | Líneas decorativas tipo circuito/plano en tarjetas |
| `--cyan` | `#00E5FF` | Bloque Hero superior, Footer, enlaces, botones primarios y estado activo |
| `--on-cyan` | `#04121A` | Texto obligatorio sobre `--cyan` |
| `--chip-on` | `var(--cyan)` | Fondo de chip seleccionado (con texto `--on-cyan #04121A`) |
| `--magenta` | `#FF2D7A` | Uso restringido: errores, alertas, badge de carrito, peligro (texto blanco) |
| `--yellow` | `#FFD84D` | Descuentos, stock bajo y focus ring (texto `--on-yellow #0A0E1A`) |
| `--hard` / `--hard-sm` | `4px 4px 0 #000` / `3px 3px 0 #000` | Sombras duras negras (grande / pequeña) |

Alias de compatibilidad (selectores legacy sin romper contraste): `--paper: var(--bg)`, `--cobalt: var(--cyan)`, `--cobalt-deep: #33ECFF` (hover cian), `--cobalt-60: var(--muted)`, `--cobalt-35: var(--line)`, `--cobalt-15: var(--ink-15)`, `--signal: var(--magenta)`.

### 1.2 Granulado (Film Grain) y Semitonos (Halftone)
- **Capa de grano global:** Overlay fijo a pantalla completa (`pointer-events: none`, `z-index: 999`, `mix-blend-mode: screen`, `opacity: 0.06`) con filtro SVG `<feTurbulence type="fractalNoise" baseFrequency="0.82" numOctaves="3" stitchTiles="stitch" />` + `<feColorMatrix type="saturate" values="0">` (definido en `index.html`, aplicado por `.grain` en `app.css`).
- **Trama de semitonos CSS:** Clase utilitaria `.halftone-bg` con `radial-gradient(circle, rgba(0, 229, 255, 0.14) 1.1px, transparent 1.1px)` y `background-size: 6px 6px` para fondos de tarjetas en hover, separadores de sección y transiciones entre `--surface` y `--bg`.
- **Líneas de circuito/plano:** En las tarjetas de beneficios o métricas (bloque informativo debajo del Hero), incluir patrones SVG sutiles en `--ink-15` (`rgba(43, 58, 92, 0.55)`) con remates circulares pequeños y el ornamento de estrella de 4 puntas (`✦`) en `--cyan`.
- **Texturas 3D con grano:** Las texturas procedurales generadas en `<canvas>` para paredes, piso y techo de Three.js ya integran degradados navy (`#080C16 → #111A2E → #0A0E1A`, `#0D1528 → #17233D → #0A0E1A`, piso `#0A0E1A → #080C16`, techo `#070B14`) con ruido granulado y niebla del tema arcade.

### 1.3 Tipografía (Google Fonts con `font-display: swap`)
- **Display condensada:** `Barlow Condensed` (600, 700 y italics 600/700) — Títulos grandes (`VÓRTEX`, `EXPLORAR CLAVES`, título del producto, `TU CARRITO`, botones CTA), portadas de `covers.js` y fichas de pared de `three_gallery.js`.
- **UI / Cuerpo:** `Chakra Petch` (400, 600, 700) — Logo, navegación, subtítulos, descripciones, acordeones, formularios de `#acceso`/`#cuenta`/`#admin` y cuerpos de tarjeta.
- **Mono técnica:** `DM Mono` (400, 500) — Kickers, SKUs, plataformas (`STEAM`, `XBOX`), regiones (`GLOBAL`, `LATAM`), precios, chips, pills `ABRIR FICHA`, badges de stock, etiquetas 3D y el arte ASCII interactivo.

---

## 2. Arquitectura de Pantallas y Flujo

La aplicación tiene **dos modos principales** accesibles desde el inicio y desde la barra fija superior:
1. **Landing / Intro ASCII (`#hero-ascii`)**: Portada arcade con bloque superior cian (`--cyan`, texto `--on-cyan #04121A`) sobre navy (`--bg #0A0E1A`) y horizonte curvo, con un **Vórtice ASCII interactivo**. Incluye botón principal **"EXPLORAR EN 3D →"** (lleva al pasillo WebGL) y **"VER CATÁLOGO LISTA"** (lleva a la vista de grilla filtrable).
2. **Pasillo 3D Curvo (`#gallery` — Three.js)** + **Vista Lista (`#list`)** + **Ficha de Producto (`#page`)** + **Drawer de Carrito (`aside.drawer`)**.

### 2.1 Escala y Responsividad
- UI de Galería y Nav en escritorio (`1440 × 900`): unidad `--u = min(100vw / 1440, 100vh / 900)`.
- Ficha de producto, Lista y Drawer: unidad `--w = 100vw / 1440`.
- **Tamaños mínimos obligatorios:** Ningún texto menor a `11px` (`max(11px, ...)`). Todo botón o elemento táctil mínimo `24px × 24px`.
- **Breakpoint móvil/compacto:** `(max-width: 819px), (orientation: portrait) and (max-width: 1100px), (orientation: landscape) and (max-height: 500px)` → `--u` y `--w` pasan a `1px`, con layout adaptado en `px`.
- **Reduced motion (`prefers-reduced-motion: reduce`):** Desactivar animaciones CSS, congelar el vórtice ASCII en un frame estático interactivo solo por clic, y poner en `0ms` las transiciones de cámara y *flyer*.

---

## 3. Componente 1: Hero con Elementos ASCII Interactivos (`ascii_vortex.js`)

Implementar un `<canvas>` interactivo a 60 fps dentro del Hero inicial que dibuje un **vórtice concéntrico punteado/ASCII** en `--cyan #00E5FF` sobre `--bg #0A0E1A` (así está implementado en `ascii_vortex.js`: espiral cian, borde exterior desvanecido a `--line #2B3A5C`, nodos y shockwave en `--yellow #FFD84D`, hover en `--magenta #FF2D7A`, tooltip con fondo `--surface #111A2E`):

- **Grilla de caracteres:** Celdas de `10px × 14px` en `DM Mono`. Densidad mapeada a la rampa: `" .·:-=+*#%@"`.
- **Forma base:** Espiral logarítmica/concéntrica con anillos de densidad variable y ruido tipo semitono en el borde exterior. En el centro, la silueta mínima / ícono de llave o portal en acento `--yellow`.
- **Interacción Hover (mouse / touch move):**
  - Radio de influencia de `130px` alrededor del cursor.
  - Los caracteres dentro del radio sufren una fuerza tangencial (remolino) y repulsión suave, aumentando su peso visual y permutando momentáneamente hacia glifos técnicos y fragmentos de claves (`01`, `X9`, `KEY`, `///`, `<>`).
- **Interacción Click:**
  - Al hacer clic en cualquier punto del canvas, emitir una **onda expansiva circular (shockwave)** que recorre la matriz ASCII durante `700ms` invirtiendo localmente el contraste (efecto pulso de semitono).
  - Si se hace clic en los nodos destacados del vórtice (3 puntos interactivos señalados con micro-etiquetas `DM Mono`: `[01] GAME KEYS`, `[02] GIFT CARDS`, `[03] SKINS & DEMO`), mostrar un tooltip flotante con vista previa del ítem y botón directo para saltar a esa sección en el pasillo 3D.
- **Texto del Hero (bloque `--cyan` superior, texto `--on-cyan #04121A`):**
  - Kicker: `TIENDA DE CLAVES DIGITALES · SQL SERVER EDITION`
  - Headline: `El precio primero. Tu clave, verificada.`
  - Subtítulo (corregido para cumplir reglas transaccionales): `Cada ficha muestra plataforma, región y stock real antes de pagar. Los códigos se reservan al confirmar tu pedido y se revelan en tu biblioteca al pasar a Enviado.`
  - CTAs: `Entrar al pasillo 3D` (botón navy sólido con texto cian sobre el bloque cian) y `Explorar catálogo` (botón contorno navy). Los CTAs bajo el canvas (`EXPLORAR EN 3D →`, `VER CATÁLOGO LISTA`) van en cian con sombra dura (`--hard-sm`).

---

## 4. Componente 2: Pasillo 3D Curvo de Juegos y Códigos (`three_gallery.js`)

Usar **Three.js `0.160.0`** vía ES module import map (`https://cdn.jsdelivr.net/npm/three@0.160.0/build/three.module.js`), respetando las mecánicas y geometría exactas de la referencia Zestwell adaptadas a la paleta VÓRTEX:

### 4.1 Escena, Renderer y Cámara
- Renderer: `antialias: true`, `pixelRatio = min(devicePixelRatio, 2)`, `outputColorSpace = THREE.SRGBColorSpace`, sin tone mapping.
- `scene.background = new THREE.Color('#0A0E1A')`, niebla lineal `THREE.Fog('#0A0E1A', 10, 46)`.
- `PerspectiveCamera(fov, aspect, 0.05, 100)`: FOV vertical `56°` en paisaje (`width >= height`), `70°` en vertical.
- Materiales `MeshBasicMaterial` con texturas procedurales `<canvas>` con degradados navy + grano sutil:
  - **Pared exterior:** `CylinderGeometry(18, 18, 6.2, 160)` (`BackSide`, `y = 3.1`), degradado vertical `#080C16 → #111A2E → #0A0E1A`.
  - **Pilar interior:** `CylinderGeometry(12.2, 12.2, 6.2, 120)` (`FrontSide`, `y = 3.1`), degradado `#0D1528 → #17233D → #0A0E1A`.
  - **Piso:** `CircleGeometry(18, 160)` rotado `-90°` en X, degradado radial `#0A0E1A → #080C16` con leve ruido granulado.
  - **Techo:** `CircleGeometry(18, 160)` en `#070B14` (`BackSide`, `y = 6.2`).

### 4.2 Carátulas / Tarjetas 3D en las Paredes
- Dimensiones de cada obra/juego: `PW = 1.36m`, `PH = 1.83m`, centro en `PY = 1.95m`.
- **Pared exterior (derecha):** 36 posiciones en ángulos `s * 2π / 36`, radio `17.98`, mirando al origen.
- **Pared interior (izquierda):** 24 posiciones en ángulos `(k + 0.5) * 2π / 24`, radio `12.22`, mirando hacia afuera.
- **Capas por grupo (orden local Z):**
  1. **Halo suave:** plano `2.1*PW × 1.75*PH` en `z = 0.005` con gradiente radial cian `rgba(0, 229, 255, 0.14 → 0.08 → 0.03 → 0)` (opacidad de material `0.85`).
  2. **Sombra proyectada:** plano `1.25*PW × 1.18*PH` en `(0.05, PY - 0.06, 0.01)` con gradiente negro suave `rgba(0, 0, 0, 0.65 → 0.30 → 0)`.
  3. **Marco:** caja `(PW + 0.07) × (PH + 0.07) × 0.06`, centrada en `(0, PY, 0.045)`: `#00E5FF` (estándar), `#FF2D7A` (ofertas / Skins) o `#FFD84D` (destacados y Gift Cards).
  4. **Portada del producto:** plano `PW × PH` en `z = 0.077`. Generar portadas procedurales de alta nitidez en `<canvas>` con estética arcade/halftone (título, ícono geométrico, trama de puntos, badge de plataforma y rareza; `covers.js` usa `Barlow Condensed`/`Chakra Petch` + `DM Mono`) si no se provee URL de imagen externa, o cargar `imagen_url` con `crossOrigin = "anonymous"`.
  5. **Ficha de pared (Label):** plano `0.92 × 0.37` alineado al borde izquierdo debajo de la portada (`y = PY - PH/2 - 0.42`, `z = 0.02`), canvas `640 × 260` con panel `#111A2E`, borde superior de 4px cian y hairlines `#2B3A5C`:
     - Línea 1 (`Chakra Petch`/`Barlow Condensed 600 54px`, `#8C97AD`): Publisher / Marca (ej. `VALVE`, `CAPCOM`).
     - Línea 2 (`Barlow Condensed italic 600 50px`, `#F2F5FF`): Nombre del producto (ej. `Ashfall: Última Ceniza`).
     - Línea 3 (`DM Mono 400 28px`, 90% alpha): `STEAM · GLOBAL · ₡14.500` en `#FFD84D`, o `DEMO · CUENTA FICTICIA` en `#FF2D7A`.

### 4.3 Controles, Física de Cámara y Transiciones (Exactos)
- **Caminata:**
  - Rueda del mouse: `target += -deltaY * 0.0016` (multiplicar por `33` en modo línea).
  - Arrastre (> 6px): `0.0022 rad/px` escritorio (`0.0042` móvil).
  - Botones `← / →` y flechas del teclado: avanzan/retroceden en pasos de `2π / 36`.
  - Suavizado exponencial por frame: `th += (target - th) * (1 - Math.exp(-dt / 0.36))` (~0.8s de inercia).
- **Pose de cámara:**
  - Walk desktop: `r = 15.6, yaw = -0.30, y = 1.92, pitch = -0.12`.
  - Focus pared exterior: `r = 18 - 4.26, yaw = +π/2, y = PY - 0.52, pitch = 0`.
  - Focus pared interior: `r = 12.2 + 4.26, yaw = -π/2, y = PY - 0.52, pitch = 0`.
- **Enfoque (Click en carátula):**
  - Raycast sobre los planos de portada. Glide de `0.95s` con easings desfasados: `th` quartic ease-out, `yaw` quadratic ease-out, `r/y/pitch` cubic ease-out.
  - Al pasar el mouse sobre la carátula enfocada, mostrar pill flotante cian (`--cyan #00E5FF`, texto `--on-cyan #04121A`, `DM Mono`, sombra dura) con el texto **`ABRIR FICHA`**.
  - `Esc`, clic fuera, scroll o arrastre regresan a la pose de caminata (`0.95s`).
- **Apertura de Ficha (Segundo clic en carátula enfocada):**
  - Crear un `div.flyer` en el bounding box proyectado de la portada 3D y animarlo con Web Animations API (`300ms`, `cubic-bezier(.25,.75,.25,1)`) hasta el contenedor izquierdo de `#page`.
  - Mostrar columna derecha, fila meta y banda **"EXPLORAR COLECCIÓN"** con fade (`0.15s`) después de un retardo corto (`450ms–600ms` para sensación ágil, o `1000ms` si se desea replicar exactamente Zestwell).

---

## 5. DOM, Ficha de Producto, Lista y Carrito

### 5.1 Header fijo (`header.nav`, `58u` alto, `z-index: 30`)
- **Izquierda:** Logo `✦ VÓRTEX` (`Barlow Condensed 700 21u`) + enlaces: `Inicio`, `Pasillo 3D`, `Catálogo`, `Ofertas`, `Cuenta`, `Admin` (visible según rol).
- **Derecha:** Buscador pill (`Buscar juegos, keys, SKU...` + `⌘K`), selector de moneda fijo (`₡ CRC`), ícono de Cuenta/Biblioteca, ícono de Favoritos y botón **Carrito** con badge circular `--magenta` (texto blanco) con conteo.

### 5.2 Overlay UI de Galería (`.gui`, `z-index: 20`)
- **Flechas circulares** (`50u`, borde `1.5px --cyan`) a la izquierda (`left: 27u, top: 262u`).
- **Hint superior/derecho** en `DM Mono`: `"SCROLL O ARRASTRÁ PARA CAMINAR"` / `"CLIC EN UNA PORTADA PARA ACERCARTE"` (cambia en foco a `"CLIC PARA ABRIR FICHA"` / `"ESC PARA VOLVER"`).
- **Toggle pill** (`GALERÍA 3D` | `LISTA`) en esquina inferior derecha.
- **Bloque inferior izquierdo:** Kicker `"ESTÁS RECORRIENDO"`, titular condensado gigante `Barlow Condensed 700` **`CATÁLOGO VÓRTEX`** y enlace subrayado `"VER TODO EL CATÁLOGO →"`.

### 5.3 Ficha de Producto (`section#page`)
- **Columna izquierda (sticky):** Portada con marco arcade (borde superior cian de 4px, `10w`), badge de disponibilidad real (`En stock: 12 unidades` o `Últimas 3 unidades` en `--magenta`), calificación promedio (`★ 4.8 · 14 reseñas`) y botón `Volver al pasillo`.
- **Columna derecha:**
  - Título (`Barlow Condensed 700 46w`), Publisher/Marca (`Barlow Condensed italic 19w`), Descripción, Precio (`₡14.500` + precio tachado y `%` si hay promoción vigente), nota fiscal (`Entrega digital inmediata tras confirmación y envío`).
  - **Chips de atributos / opciones:**
    - `Plataforma`: `Steam`, `Xbox`, `PlayStation`, `Epic`
    - `Región`: `GLOBAL`, `LATAM`, `NA`
    - `Tipo`: `Game Key`, `Gift Card`, `Skin (Simulada)`, `Cuenta Demo (Ficticia)`
    - `Entrega`: `Digital (₡0)` / `Tarjeta Física Simulada (Tarifa por zona)`
  - **Fila de compra:** Stepper de cantidad (`− 1 +`, topeado al stock real) + botón `AÑADIR AL CARRITO` (`--cyan` con texto `--on-cyan` y sombra dura, `50w` alto).
  - **Acordeones animados (`0.3s`):** `Activación y Requisitos`, `Reserva y Entrega de Claves`, `Política de Cancelación`, `Reseñas de Clientes (1–5 estrellas)`.
- **Banda inferior (`--band #111A2E` con semitonos cian):** `"EXPLORAR LA COLECCIÓN"` con 4 tarjetas relacionadas.

### 5.4 Vista Lista (`section#list`)
- Filtros reales conectados a `sp_buscar_productos` vía `GET /api/catalog` (con mocks coherentes en modo standalone), **todos poblados dinámicamente desde las facetas de `/api/catalog`** (`sp_facetas_catalogo`):
  - `#f-q`: búsqueda por texto/SKU.
  - `#f-type` — **Tipo** (filtro separado, por `tipo_producto_id`): exactamente los 6 registros de `dbo.TipoProducto` — `Game Keys`, `Gift Cards`, `Skins`, `DLC`, `Cuentas Demo`, `Monedas`.
  - `#f-category` — **Categoría** (filtro separado, por `categoria_id`): los 10 registros de `dbo.Categoria` (género real) — `Acción y Aventura`, `Thriller Narrativo`, `Simulación y Estrategia`, `Tarjetas de Saldo`, `Cosméticos y Skins`, `Expansiones y Pases`, `Cuentas de Demostración`, `Moneda Virtual`, `RPG y Fantasía`, `Indie y Cooperativo`.
  - `#f-brand` (**Marca**), `#f-platform` (**Plataforma**), `#f-region` (**Región**) y `#f-price-min` / `#f-price-max` (**rango de precio**).
- Los enlaces rápidos del Hero ASCII (`[01] GAME KEYS`, `[02] GIFT CARDS`, `[03] SKINS & DEMO`) y las pills de categoría filtran por `tipo_producto_id` vía `#f-type`.
- Grilla de tarjetas con imagen, badge de tipo/plataforma/región, stock, calificación y precio.

### 5.5 Drawer de Carrito (`aside.drawer`, `387w`, `z-index: 40`)
- Desliza desde la derecha (`translateX(101%) → 0` en `0.45s cubic-bezier(.1,.85,.2,1)`); fondo `--drawer #17233D`.
- Lista ítems con miniatura, plataforma/región, stepper de cantidad y botón eliminar.
- Muestra subtotal, campo de código promocional, cálculo de envío y botón `IR AL CHECKOUT →`.
- **Checkout físico simulado:** al elegir una zona con tarifa mayor a cero (`GAM` o `Resto del País`), el drawer muestra `#checkout-direccion` dentro de `#checkout-addr-wrap`, poblado desde `dbo.Direccion` (direcciones activas del cliente) con preselección automática de la dirección `es_principal`; si el cliente no tiene direcciones activas muestra `#checkout-addr-empty` con el enlace `#checkout-addr-link` **"Agregar dirección en Mi Cuenta →"**. El payload de `POST /api/checkout` incluye `direccion_id` (entero) y `tipo_entrega` (`'Digital'` | `'FisicoSimulado'`); el backend (`routes/shop.rs`) tiene respaldo seguro: si es física y falta `direccion_id`, toma la dirección principal activa vía `sp_listar_direcciones`, y si no hay ninguna deja pasar el error 400 real de `sp_confirmar_pedido`.

---

## 6. Reglas de Integración con Rust (Axum) + SQL Server (No romper)

- **Separación de datos:** No incrustar lógica de negocio crítica (cálculo final de stock, asignación de claves o validación definitiva de promociones) como fuente de verdad en el cliente. Definir un módulo `data_adapter.js` con funciones async limpias (`fetchCatalog(filters)`, `fetchProductDetail(id)`, `addToCart(sku, qty)`, `confirmCheckout(payload)`) que usen datos mock coherentes (mínimo 9–12 productos gamer variados con `CRC`, plataforma, región y stock) en modo standalone, y que en modo API se reemplacen 1-a-1 por endpoints de Axum + Tiberius que invocan procedimientos almacenados en SQL Server (modo dual con `detectBackend()` / `isApiMode()`).
- **Consistencia de tipos (categorías de producto):** Usar exactamente las mismas etiquetas en Hero, Pasillo 3D, Lista y Filtros — los 6 registros de `dbo.TipoProducto`, filtrados por `tipo_producto_id` vía `#f-type`: `Game Keys`, `Gift Cards`, `Skins`, `DLC`, `Cuentas Demo`, `Monedas`.
- **Categorías reales de género (`dbo.Categoria`):** La vista lista expone además las 10 categorías de género, filtradas por `categoria_id` vía `#f-category`: `Acción y Aventura`, `Thriller Narrativo`, `Simulación y Estrategia`, `Tarjetas de Saldo`, `Cosméticos y Skins`, `Expansiones y Pases`, `Cuentas de Demostración`, `Moneda Virtual`, `RPG y Fantasía`, `Indie y Cooperativo`.
- **Aviso explícito en Cuentas Demo y Skins:** Toda tarjeta o ficha de tipo `Cuenta Demo` o `Skin` debe renderizar un badge visible `DEMO · ENTREGA SIMULADA`.

---

## 7. Checklist de Aceptación

- [ ] Paleta estricta Arcade `#0A0E1A` + `#00E5FF` (acentos `#FF2D7A` / `#FFD84D`), moneda exclusiva `₡ CRC`, sin residuos de la paleta risograph ni de euros.
- [ ] Overlay de granulado SVG y tramas de semitonos visibles sin afectar legibilidad ni clics (`pointer-events: none`).
- [ ] Hero ASCII responde a hover (remolino + glifos de clave) y clic (shockwave + nodos interactivos) a 60 fps.
- [ ] Pasillo 3D WebGL muestra portadas en ambas paredes con fichas tipográficas debajo, caminata con inercia de `~0.8s`, enfoque en `0.95s` y pill `ABRIR FICHA`.
- [ ] Transición *flyer* (`300ms`) de portada 3D a Ficha de Producto funcionando y Drawer de carrito deslizable (`0.45s`) con badge actualizado.
- [ ] Toggle `GALERÍA 3D / LISTA` operativo; en móvil (`390px`) y escritorio (`1440px–2560px`) sin desbordamientos, texto `≥ 11px` y botones `≥ 24px`.
