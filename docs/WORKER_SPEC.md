# WORKER SPEC — VÓRTEX (Marketplace Gamer Digital · Estética Risograph + ASCII Interactivo + Galería 3D)

Construí el frontend interactivo de **VÓRTEX**, una tienda de claves digitales, gift cards, skins y cuentas de demostración ficticias, diseñada para integrarse con un backend en **Rust + Leptos + Axum + Microsoft SQL Server**.

Entregá primero un prototipo funcional autocontenido (`index.html` + módulos JS/CSS limpios, sin pasos de compilación obligatorios para previsualización, pero estructurados para montarse como islas/componentes en Leptos) que cumpla con **todas** las especificaciones visuales, de interacción y de contrato de datos descritas abajo.

---

## 1. Sistema de Diseño, Paleta y Texturas (Obligatorio)

### 1.1 Tokens de color (`tokens.css`)
Usar estrictamente la estética editorial **cobalto sobre papel crema cálido** (inspirada en impresión risograph):

| Token | Valor | Uso |
|---|---|---|
| `--paper` / `--wall` | `#F1E4CD` | Fondo principal, paredes del pasillo 3D y niebla WebGL |
| `--page` | `#F7EFE0` | Fondo de ficha de producto, vista lista y superficies elevadas |
| `--floor` | `#E5D3B3` | Piso del pasillo 3D y bandas secundarias |
| `--cobalt` / `--ink` | `#0038A8` | Bloque Hero superior, Footer, tipografía principal, botones primarios y estado activo |
| `--cobalt-deep` | `#00267A` | Hover de botones cobalto y textos de máximo contraste |
| `--cobalt-60` | `rgba(0, 56, 168, 0.62)` | Textos secundarios, descripciones y metadatos |
| `--cobalt-35` | `rgba(0, 56, 168, 0.35)` | Bordes de chips, inputs y divisores |
| `--cobalt-15` | `rgba(0, 56, 168, 0.15)` | Líneas decorativas tipo circuito/plano en tarjetas y líneas sutiles |
| `--chip-on` | `#0038A8` | Fondo de chip seleccionado (con texto `#F7EFE0`) |
| `--drawer` | `#EADCC3` | Fondo del panel lateral del carrito |
| `--signal` | `#C83E2B` | Uso restringido: alertas de stock crítico, errores de validación y badges de descuento |
| `--white` | `#FFFFFF` | Texto sobre bloques `--cobalt` y detalles de contraste |

### 1.2 Granulado (Film Grain) y Semitonos (Halftone)
- **Capa de grano global:** Agregar un overlay fijo a pantalla completa (`pointer-events: none`, `z-index: 999`, `mix-blend-mode: multiply`, `opacity: 0.11`) usando un filtro SVG `<feTurbulence type="fractalNoise" baseFrequency="0.82" numOctaves="3" stitchTiles="stitch" />`.
- **Trama de semitonos CSS:** Definir una clase utilitaria `.halftone-bg` con `radial-gradient(circle, rgba(0, 56, 168, 0.22) 1.1px, transparent 1.1px)` y `background-size: 6px 6px` para fondos de tarjetas en hover, separadores de sección y transiciones entre el bloque `--cobalt` y `--paper`.
- **Líneas de circuito/plano:** En las tarjetas de beneficios o métricas (bloque informativo debajo del Hero), incluir patrones SVG sutiles en `--cobalt-15` con remates circulares pequeños y el ornamento de estrella de 4 puntas (`✦`) en `--cobalt`.
- **Texturas 3D con grano:** Las texturas procedurales generadas en `<canvas>` para las paredes y el piso de Three.js deben incluir ruido granulado sutil + semitonos suaves para mantener coherencia con el DOM.

### 1.3 Tipografía (Google Fonts con `font-display: swap`)
- **Display condensada:** `Oswald` (500, 600) — Títulos grandes (`VÓRTEX`, `EXPLORAR CLAVES`, título del producto, `TU CARRITO`, botones CTA).
- **Editorial / Cuerpo:** `Newsreader` (400, 500 y 400 italic) — Logo, navegación, subtítulos, descripciones, nombres de estudios/publishers, etiquetas en la pared 3D y acordeones.
- **Mono técnica:** `DM Mono` (400, 500) — Kickers, SKUs, plataformas (`STEAM`, `XBOX`), regiones (`GLOBAL`, `LATAM`), precios, chips, pills, badges de stock y el arte ASCII interactivo.

---

## 2. Arquitectura de Pantallas y Flujo

La aplicación tiene **dos modos principales** accesibles desde el inicio y desde la barra fija superior:
1. **Landing / Intro ASCII (`#hero-ascii`)**: Portada editorial con bloque superior azul cobalto (`--cobalt`) y horizonte curvo hacia crema (`--paper`) con un **Vórtice ASCII interactivo**. Incluye botón principal **"EXPLORAR EN 3D →"** (lleva al pasillo WebGL) y **"VER CATÁLOGO LISTA"** (lleva a la vista de grilla filtrable).
2. **Pasillo 3D Curvo (`#gallery` — Three.js)** + **Vista Lista (`#list`)** + **Ficha de Producto (`#page`)** + **Drawer de Carrito (`aside.drawer`)**.

### 2.1 Escala y Responsividad
- UI de Galería y Nav en escritorio (`1440 × 900`): unidad `--u = min(100vw / 1440, 100vh / 900)`.
- Ficha de producto, Lista y Drawer: unidad `--w = 100vw / 1440`.
- **Tamaños mínimos obligatorios:** Ningún texto menor a `11px` (`max(11px, ...)`). Todo botón o elemento táctil mínimo `24px × 24px`.
- **Breakpoint móvil/compacto:** `(max-width: 819px), (orientation: portrait) and (max-width: 1100px), (orientation: landscape) and (max-height: 500px)` → `--u` y `--w` pasan a `1px`, con layout adaptado en `px`.
- **Reduced motion (`prefers-reduced-motion: reduce`):** Desactivar animaciones CSS, congelar el vórtice ASCII en un frame estático interactivo solo por clic, y poner en `0ms` las transiciones de cámara y *flyer*.

---

## 3. Componente 1: Hero con Elementos ASCII Interactivos (`ascii_vortex.js`)

Implementar un `<canvas>` interactivo a 60 fps dentro del Hero inicial que dibuje un **vórtice concéntrico punteado/ASCII** en `--cobalt` sobre `--paper` (evocando la espiral de la referencia visual):

- **Grilla de caracteres:** Celdas de `10px × 14px` en `DM Mono`. Densidad mapeada a la rampa: `" .·:-=+*#%@"`.
- **Forma base:** Espiral logarítmica/concéntrica con anillos de densidad variable y ruido tipo semitono en el borde exterior. En el centro, una silueta mínima o ícono de llave/portal en `--cobalt-deep`.
- **Interacción Hover (mouse / touch move):**
  - Radio de influencia de `130px` alrededor del cursor.
  - Los caracteres dentro del radio sufren una fuerza tangencial (remolino) y repulsión suave, aumentando su peso visual y permutando momentáneamente hacia glifos técnicos y fragmentos de claves (`01`, `X9`, `KEY`, `///`, `<>`).
- **Interacción Click:**
  - Al hacer clic en cualquier punto del canvas, emitir una **onda expansiva circular (shockwave)** que recorre la matriz ASCII durante `700ms` invirtiendo localmente el contraste (efecto pulso de semitono).
  - Si se hace clic en los nodos destacados del vórtice (3 puntos interactivos señalados con micro-etiquetas `DM Mono`: `[01] GAME KEYS`, `[02] GIFT CARDS`, `[03] SKINS & DEMO`), mostrar un tooltip flotante con vista previa del ítem y botón directo para saltar a esa sección en el pasillo 3D.
- **Texto del Hero (bloque `--cobalt` superior):**
  - Kicker: `TIENDA DE CLAVES DIGITALES · SQL SERVER EDITION`
  - Headline: `El precio primero. Tu clave, verificada.`
  - Subtítulo (corregido para cumplir reglas transaccionales): `Cada ficha muestra plataforma, región y stock real antes de pagar. Los códigos se reservan al confirmar tu pedido y se revelan en tu biblioteca al pasar a Enviado.`
  - CTAs: `Entrar al pasillo 3D` (botón blanco sobre cobalto) y `Explorar catálogo` (botón contorno blanco).

---

## 4. Componente 2: Pasillo 3D Curvo de Juegos y Códigos (`three_gallery.js`)

Usar **Three.js `0.160.0`** vía ES module import map (`https://cdn.jsdelivr.net/npm/three@0.160.0/build/three.module.js`), respetando las mecánicas y geometría exactas de la referencia Zestwell adaptadas a la paleta VÓRTEX:

### 4.1 Escena, Renderer y Cámara
- Renderer: `antialias: true`, `pixelRatio = min(devicePixelRatio, 2)`, `outputColorSpace = THREE.SRGBColorSpace`, sin tone mapping.
- `scene.background = new THREE.Color('#F1E4CD')`, niebla lineal `THREE.Fog('#F1E4CD', 10, 46)`.
- `PerspectiveCamera(fov, aspect, 0.05, 100)`: FOV vertical `56°` en paisaje (`width >= height`), `70°` en vertical.
- Materiales `MeshBasicMaterial` con texturas procedurales `<canvas>` con degradado crema/arena + grano sutil:
  - **Pared exterior:** `CylinderGeometry(18, 18, 6.2, 160)` (`BackSide`, `y = 3.1`), degradado vertical `#E7D8BE → #F3E8D4 → #DFCCA9`.
  - **Pilar interior:** `CylinderGeometry(12.2, 12.2, 6.2, 120)` (`FrontSide`, `y = 3.1`), degradado `#EBDEC6 → #F7EFE0 → #E3D1B0`.
  - **Piso:** `CircleGeometry(18, 160)` rotado `-90°` en X, degradado radial `#DECAA6 → #E8D7B9 → #E2CEAC` con leve ruido granulado.
  - **Techo:** `CircleGeometry(18, 160)` en `#F5EBDA` (`BackSide`, `y = 6.2`).

### 4.2 Carátulas / Tarjetas 3D en las Paredes
- Dimensiones de cada obra/juego: `PW = 1.36m`, `PH = 1.83m`, centro en `PY = 1.95m`.
- **Pared exterior (derecha):** 36 posiciones en ángulos `s * 2π / 36`, radio `17.98`, mirando al origen.
- **Pared interior (izquierda):** 24 posiciones en ángulos `(k + 0.5) * 2π / 24`, radio `12.22`, mirando hacia afuera.
- **Capas por grupo (orden local Z):**
  1. **Halo suave:** plano `2.1*PW × 1.75*PH` en `z = 0.005` con gradiente radial crema/blanco (`0.9` alpha → `0`).
  2. **Sombra proyectada:** plano `1.25*PW × 1.18*PH` en `(0.05, PY - 0.06, 0.01)` con gradiente `rgba(0, 38, 122, 0.16)` (sombra teñida de cobalto).
  3. **Marco:** caja `(PW + 0.07) × (PH + 0.07) × 0.06` en `#0038A8` (azul cobalto) o `#C9B48F` (marco papel/madera clara según categoría), centrada en `(0, PY, 0.045)`.
  4. **Portada del producto:** plano `PW × PH` en `z = 0.077`. Generar portadas procedurales de alta nitidez en `<canvas>` con estética risograph/halftone (título, ícono geométrico, trama de puntos, badge de plataforma y rareza) si no se provee URL de imagen externa, o cargar `imagen_url` con `crossOrigin = "anonymous"`.
  5. **Ficha de pared (Label):** plano `0.92 × 0.37` alineado al borde izquierdo debajo de la portada (`y = PY - PH/2 - 0.42`, `z = 0.02`), canvas `640 × 260` en `#0038A8`:
     - Línea 1 (`Newsreader 500 54px`): Publisher / Marca (ej. `VALVE`, `CAPCOM`).
     - Línea 2 (`Newsreader italic 400 50px`): Nombre del producto (ej. `Ashfall: Última Ceniza`).
     - Línea 3 (`DM Mono 400 28px`, 70% alpha): `STEAM · GLOBAL · ₡14.500` (o `DEMO · CUENTA FICTICIA`).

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
  - Al pasar el mouse sobre la carátula enfocada, mostrar pill flotante `#0038A8` con texto blanco `DM Mono`: **`ABRIR FICHA`**.
  - `Esc`, clic fuera, scroll o arrastre regresan a la pose de caminata (`0.95s`).
- **Apertura de Ficha (Segundo clic en carátula enfocada):**
  - Crear un `div.flyer` en el bounding box proyectado de la portada 3D y animarlo con Web Animations API (`300ms`, `cubic-bezier(.25,.75,.25,1)`) hasta el contenedor izquierdo de `#page`.
  - Mostrar columna derecha, fila meta y banda **"EXPLORAR COLECCIÓN"** con fade (`0.15s`) después de un retardo corto (`450ms–600ms` para sensación ágil, o `1000ms` si se desea replicar exactamente Zestwell).

---

## 5. DOM, Ficha de Producto, Lista y Carrito

### 5.1 Header fijo (`header.nav`, `58u` alto, `z-index: 30`)
- **Izquierda:** Logo `✦ VÓRTEX` (`Newsreader 500 21u`) + enlaces: `Inicio`, `Pasillo 3D`, `Catálogo`, `Ofertas`, `Admin` (visible según rol).
- **Derecha:** Buscador pill (`Buscar juegos, keys, SKU...` + `⌘K`), selector de moneda fijo (`₡ CRC`), ícono de Cuenta/Biblioteca, ícono de Favoritos y botón **Carrito** con badge circular `--cobalt` con conteo.

### 5.2 Overlay UI de Galería (`.gui`, `z-index: 20`)
- **Flechas circulares** (`50u`, borde `1.5px --cobalt`) a la izquierda (`left: 27u, top: 262u`).
- **Hint superior/derecho** en `DM Mono`: `"SCROLL O ARRASTRÁ PARA CAMINAR"` / `"CLIC EN UNA PORTADA PARA ACERCARTE"` (cambia en foco a `"CLIC PARA ABRIR FICHA"` / `"ESC PARA VOLVER"`).
- **Toggle pill** (`GALERÍA 3D` | `LISTA`) en esquina inferior derecha.
- **Bloque inferior izquierdo:** Kicker `"ESTÁS RECORRIENDO"`, titular condensado gigante `Oswald 600` **`CATÁLOGO VÓRTEX`** (`scaleX(0.855)`) y enlace subrayado `"VER TODO EL CATÁLOGO →"`.

### 5.3 Ficha de Producto (`section#page`)
- **Columna izquierda (sticky):** Portada con marco crema (`10w`), badge de disponibilidad real (`En stock: 12 unidades` o `Últimas 3 unidades` en `--signal`), calificación promedio (`★ 4.8 · 14 reseñas`) y botón `Volver al pasillo`.
- **Columna derecha:**
  - Título (`Oswald 600 46w`), Publisher/Marca (`Newsreader italic 19w`), Descripción, Precio (`₡14.500` + precio tachado y `%` si hay promoción vigente), nota fiscal (`Entrega digital inmediata tras confirmación y envío`).
  - **Chips de atributos / opciones:**
    - `Plataforma`: `Steam`, `Xbox`, `PlayStation`, `Epic`
    - `Región`: `GLOBAL`, `LATAM`, `NA`
    - `Tipo`: `Game Key`, `Gift Card`, `Skin (Simulada)`, `Cuenta Demo (Ficticia)`
    - `Entrega`: `Digital (₡0)` / `Tarjeta Física Simulada (Tarifa por zona)`
  - **Fila de compra:** Stepper de cantidad (`− 1 +`, topeado al stock real) + botón `AÑADIR AL CARRITO` (`--cobalt`, `50w` alto).
  - **Acordeones animados (`0.3s`):** `Activación y Requisitos`, `Reserva y Entrega de Claves`, `Política de Cancelación`, `Reseñas de Clientes (1–5 estrellas)`.
- **Banda inferior (`#E8DAC0` con semitonos):** `"EXPLORAR LA COLECCIÓN"` con 4 tarjetas relacionadas.

### 5.4 Vista Lista (`section#list`)
- Filtros reales listos para conectar a `sp_buscar_productos`: búsqueda por texto/SKU, filtro por **Categoría**, **Marca**, **Plataforma**, **Región** y **Rango de precio**.
- Grilla de tarjetas con imagen, badge de tipo/plataforma/región, stock, calificación y precio.

### 5.5 Drawer de Carrito (`aside.drawer`, `387w`, `z-index: 40`)
- Desliza desde la derecha (`translateX(101%) → 0` en `0.45s cubic-bezier(.1,.85,.2,1)`).
- Lista ítems con miniatura, plataforma/región, stepper de cantidad y botón eliminar.
- Muestra subtotal, campo de código promocional, cálculo de envío y botón `IR AL CHECKOUT →`.

---

## 6. Reglas de Integración con Rust + Leptos + SQL Server (No romper)

- **Separación de datos:** No incrustar lógica de negocio crítica (cálculo final de stock, asignación de claves o validación definitiva de promociones) como fuente de verdad en el cliente. Definir un módulo `data_adapter.js` con funciones async limpias (`fetchCatalog(filters)`, `fetchProductDetail(id)`, `addToCart(sku, qty)`, `confirmCheckout(payload)`) que usen datos mock coherentes (mínimo 9–12 productos gamer variados con `CRC`, plataforma, región y stock) en modo standalone, y que se reemplacen 1-a-1 por Server Functions de Leptos / endpoints de Axum que invocan procedimientos almacenados en SQL Server.
- **Consistencia de categorías:** Usar exactamente las mismas etiquetas en Hero, Pasillo 3D, Lista y Filtros: `Game Keys`, `Gift Cards`, `Skins`, `DLC`, `Cuentas Demo`, `Monedas`.
- **Aviso explícito en Cuentas Demo y Skins:** Toda tarjeta o ficha de tipo `Cuenta Demo` o `Skin` debe renderizar un badge visible `DEMO · ENTREGA SIMULADA`.

---

## 7. Checklist de Aceptación

- [ ] Paleta estricta crema `#F1E4CD` + cobalto `#0038A8`, sin residuos de modo oscuro ni euros (`€`).
- [ ] Overlay de granulado SVG y tramas de semitonos visibles sin afectar legibilidad ni clics (`pointer-events: none`).
- [ ] Hero ASCII responde a hover (remolino + glifos de clave) y clic (shockwave + nodos interactivos) a 60 fps.
- [ ] Pasillo 3D WebGL muestra portadas en ambas paredes con fichas tipográficas debajo, caminata con inercia de `~0.8s`, enfoque en `0.95s` y pill `ABRIR FICHA`.
- [ ] Transición *flyer* (`300ms`) de portada 3D a Ficha de Producto funcionando y Drawer de carrito deslizable (`0.45s`) con badge actualizado.
- [ ] Toggle `GALERÍA 3D / LISTA` operativo; en móvil (`390px`) y escritorio (`1440px–2560px`) sin desbordamientos, texto `≥ 11px` y botones `≥ 24px`.
