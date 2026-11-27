# VÓRTEX — Contrato de integración (lo define el orquestador; los workers NO lo modifican)

Raíz del frontend: `Proyecto2_VORTEX/frontend/`. Spec completa: `docs/WORKER_SPEC.md` (léela entera).
Sin build: ES modules nativos + import map. Se sirve con `python3 -m http.server` desde `frontend/`.

## 0. Propiedad de archivos (un dueño por archivo — no toques archivos ajenos)

| Worker | Archivos |
|---|---|
| W1 Shell/CSS | `index.html`, `css/tokens.css`, `css/app.css` |
| W2 ASCII + portadas | `js/ascii_vortex.js`, `js/covers.js` |
| W3 Galería 3D | `js/three_gallery.js` |
| W4 Datos + App | `js/data_adapter.js`, `js/app.js` |

Si necesitás algo de otro archivo, NO lo edites: anotalo en tu informe final.

## 1. index.html (W1)

- `<head>`: Google Fonts `Oswald:wght@500;600`, `Newsreader:ital,opsz,wght@0,6..72,400;0,6..72,500;1,6..72,400`, `DM+Mono:wght@400;500`, `&display=swap`. Links a `css/tokens.css`, `css/app.css`.
- Import map:
  ```html
  <script type="importmap">{"imports":{"three":"https://cdn.jsdelivr.net/npm/three@0.160.0/build/three.module.js"}}</script>
  <script type="module" src="js/app.js"></script>
  ```
- `<svg>` oculto con `<filter id="grain">` (feTurbulence fractalNoise 0.82 / 3 octavas / stitch) + `<div class="grain" aria-hidden="true">` fijo (pointer-events none, z 999, multiply, opacity .11).
- Modo actual: `body[data-mode="hero|gallery|list|page"]` (lo pone app.js). CSS muestra/oculta secciones según ese atributo. `#gallery` permanece montado debajo de `#page` (la ficha es una capa encima del pasillo, z 25, fondo `--page`, scroll propio).

### IDs y clases obligatorios (app.js depende de ellos — respetar exactamente)

```
header.nav
  a.nav-logo[data-route="inicio"]                       "✦ VÓRTEX"
  nav.nav-links > a[data-route="inicio|pasillo|catalogo|ofertas|admin"]   (admin: .nav-admin, hidden por defecto)
  form#nav-search > input#nav-search-input[placeholder="Buscar juegos, keys, SKU..."] + kbd "⌘K"
  span.nav-currency "₡ CRC"
  button#btn-account[aria-label="Cuenta / Biblioteca"]   (ícono SVG inline)
  button#btn-favs[aria-label="Favoritos"]
  button#btn-cart[aria-label="Carrito"] > span#cart-badge.badge  "0"

main
  section#hero-ascii
    .hero-top (bloque --cobalt): .kicker, h1.hero-headline, p.hero-sub,
        button#cta-gallery "Entrar al pasillo 3D"  (blanco sobre cobalto)
        button#cta-list    "Explorar catálogo"      (contorno blanco)
    .hero-horizon (curva cobalto→crema, SVG o border-radius + .halftone-bg)
    .hero-vortex  > canvas#ascii-canvas   (contenedor position:relative; altura ~ 70vh desktop / 60vh móvil)
        botones bajo el canvas: button#cta-3d "EXPLORAR EN 3D →", button#cta-catalog "VER CATÁLOGO LISTA"
    section.hero-metrics  → 3-4 tarjetas .metric-card con SVG de circuito en --cobalt-15, ✦ en --cobalt
        (ej: "6 CATEGORÍAS", "CLAVES VERIFICADAS", "STOCK REAL SQL", "CRC · SIN €")
    .hero-categories → 6 chips/botones a[data-category="Game Keys"|...] con las 6 categorías exactas
    footer.site-footer (fondo --cobalt, texto blanco)

  section#gallery
    div#gallery-canvas-host   (100vw × 100vh, Three.js monta aquí su canvas)
    div.gui (z 20, pointer-events:none; hijos interactivos pointer-events:auto)
      button#gal-prev "←"  button#gal-next "→"   (circulares 50u, borde 1.5px cobalto, left 27u top 262u, apiladas)
      p#gal-hint.hint     (DM Mono, arriba-derecha)
      div.gal-title-block: span.kicker "ESTÁS RECORRIENDO", h2.gal-title "CATÁLOGO VÓRTEX" (Oswald 600, scaleX(.855)), a#gal-see-all "VER TODO EL CATÁLOGO →"
      div.view-toggle (abajo-derecha): button[data-view="gallery"] "GALERÍA 3D" | button[data-view="list"] "LISTA"  (.is-on = activo)
    div#gallery-pill.pill-open (hidden) "ABRIR FICHA"   (position:fixed; lo posiciona three_gallery.js con left/top)
    div#gallery-fallback (hidden) mensaje si no hay WebGL

  section#list
    header.list-head: h2 "EXPLORAR CLAVES", div.view-toggle (igual que arriba, mismas data-view)
    form#list-filters
      input#f-q (texto/SKU), select#f-category, select#f-brand, select#f-platform, select#f-region,
      input#f-price-min[type=number], input#f-price-max[type=number], button#f-reset[type=button]
    p#list-count
    div#list-grid   (app.js inyecta article.card)

  section#page   (ficha)
    div.page-inner (grid 2 columnas)
      aside.page-left (sticky): div#page-cover.page-cover (marco crema 10w; app.js inserta canvas/img),
        span#page-stock.stock-badge, span#page-rating, button#page-back "Volver al pasillo"
      div.page-right (.page-reveal → app.js añade .is-visible para fade .15s)
        span#page-badges, h1#page-title, p#page-brand, p#page-desc,
        div.price-row: span#page-price, s#page-price-old, span#page-discount.badge-signal
        p.fiscal-note "Entrega digital inmediata tras confirmación y envío"
        div#page-options  (app.js inyecta grupos de chips: Plataforma, Región, Tipo, Entrega)
        div.buy-row: div.stepper (button#qty-minus "−", output#qty-value "1", button#qty-plus "+"), button#btn-add "AÑADIR AL CARRITO"
        p#page-msg (mensajes de validación/éxito, aria-live="polite")
        div#page-accordions (app.js inyecta 4 details/summary o button+panel; animación 0.3s)
    section.page-related.halftone-bg (fondo #E8DAC0): h3 "EXPLORAR LA COLECCIÓN", div#page-related-grid (4 cards)

aside.drawer#cart-drawer[aria-hidden]  (387w, z 40, translateX(101%) → .is-open translateX(0), 0.45s cubic-bezier(.1,.85,.2,1))
  header: h2 "TU CARRITO", button#cart-close
  ul#cart-lines
  div.cart-summary: form#promo-form > input#promo-input + button; p#promo-msg;
     select#ship-zone (opciones las llena app.js); dl: dd#sum-subtotal, dd#sum-discount, dd#sum-shipping, dd#sum-total
     button#btn-checkout "IR AL CHECKOUT →"; p#checkout-msg
div#drawer-scrim (z 39, click cierra)
div#toast (aria-live)
```

### Clases que W1 debe estilar (app.js las genera)
- `article.card` > `.card-cover` (canvas/img 3:4) `.card-badges` `.card-title` `.card-brand` `.card-meta` `.card-stock` `.card-rating` `.card-price` (+ `s.card-price-old`). Hover: `.halftone-bg` look.
- `.badge` (DM Mono, borde --cobalt-35), `.badge-demo` (texto "DEMO · ENTREGA SIMULADA", cobalto sólido), `.badge-signal` (--signal), `.stock-badge.is-low` (--signal).
- `.chip-group` > `.chip-label` + `button.chip` (`.is-on` = fondo --chip-on, texto #F7EFE0; `[disabled]`).
- `.accordion` > `button.acc-head[aria-expanded]` + `div.acc-panel` (animar grid-template-rows 0fr→1fr 0.3s).
- `li.cart-line` > `.cart-thumb` `.cart-info` `.stepper` `button.cart-remove`.
- `div.flyer` (position:fixed, z 50, overflow hidden, contiene un canvas/img a 100%).
- `.ascii-tooltip` (lo crea ascii_vortex.js; fondo --page, borde 1.5px --cobalt, DM Mono) — W1 lo estila también por si acaso, W2 pone estilos inline mínimos.
- Unidades: `--u` y `--w` y breakpoint móvil EXACTOS de la spec §2.1; `max(11px, …)` en todo texto; botones ≥ 24px; `prefers-reduced-motion`.

## 2. Formato de datos (W4 lo implementa en data_adapter.js; todos lo consumen)

```js
// Product (espejo de vista SQL vw_catalogo_productos)
{
  id: 'P001', nombre: 'Ashfall: Última Ceniza', marca: 'CAPCOM',
  categoria: 'Game Keys' | 'Gift Cards' | 'Skins' | 'DLC' | 'Cuentas Demo' | 'Monedas',
  tipo: 'Game Key' | 'Gift Card' | 'Skin (Simulada)' | 'Cuenta Demo (Ficticia)',
  es_demo: boolean,                 // true para Skins y Cuentas Demo → badge DEMO · ENTREGA SIMULADA
  descripcion, requisitos,          // strings
  precio: 14500, precio_anterior: 18000|null, descuento_pct: 19|null,   // CRC enteros
  stock: 12, stock_minimo: 5, rating: 4.8, resenas_count: 14,
  imagen_url: null,                 // null → portada procedural
  destacado: boolean, en_oferta: boolean,
  acento: '#0038A8',                // semilla visual opcional para la portada
  variantes: [{ sku: 'VX-STM-ASH-GL', plataforma: 'Steam'|'Xbox'|'PlayStation'|'Epic', region: 'GLOBAL'|'LATAM'|'NA', precio, stock }],
  // plataforma/region/sku de la variante por defecto, duplicados para conveniencia:
  plataforma, region, sku
}
```

## 3. API de módulos (firmas exactas)

### js/data_adapter.js (W4)
```js
export const CATEGORIES = ['Game Keys','Gift Cards','Skins','DLC','Cuentas Demo','Monedas'];
export function formatCRC(n)            // 14500 → "₡14.500"  (punto como separador de miles, sin decimales)
export async function fetchCatalog(filters = {})   // {q, categoria, marca, plataforma, region, precioMin, precioMax, soloOfertas} → Product[]   (≙ sp_buscar_productos)
export async function fetchProductDetail(id)       // → Product & { resenas:[{autor, estrellas, comentario, fecha}], relacionados: Product[] }  (≙ sp_obtener_producto)
export async function fetchFacets()                 // → {marcas:[], plataformas:[], regiones:[], precioMin, precioMax}
export async function fetchCart()                   // → Cart
export async function addToCart(sku, qty)           // → Cart | throws Error(msg) si excede stock  (≙ sp_carrito_agregar)
export async function updateCartLine(sku, qty)      // → Cart   (≙ sp_carrito_actualizar)
export async function removeFromCart(sku)           // → Cart   (≙ sp_carrito_eliminar)
export async function applyPromo(code)              // → Cart (con promo) | throws   (≙ sp_validar_promocion)  códigos mock: VORTEX10 (10%), BIENVENIDA (₡2.000), no combinables
export async function fetchShippingZones()          // → [{id:'DIGITAL',nombre:'Digital',tarifa:0},{id:'GAM',nombre:'GAM (Tarjeta física simulada)',tarifa:2500},{id:'RESTO',nombre:'Resto del país',tarifa:4000}]
export async function setShippingZone(zoneId)       // → Cart
export async function confirmCheckout(payload)      // {direccionId, metodoPago, zonaEnvio} → {pedidoId, estado:'Confirmado', total} | throws  (≙ sp_checkout_confirmar; mock valida stock atómicamente: todo o nada)
// Cart = { lineas:[{sku, productId, nombre, marca, plataforma, region, precio_unit, cantidad, stock, es_demo}], subtotal, descuento, envio, total, promo:{code,label}|null, zona }
```
Mock: 12 productos ficticios (nombres inventados, sin marcas reales de juegos salvo publishers genéricos/ficticios), cubrir las 6 categorías, 3+ con stock ≤ 3, 3+ en oferta, precios en CRC. Persistir carrito en `localStorage` (clave `vortex.cart`). Latencia simulada 80–200 ms. Comentar en cada función qué SP / server fn de Leptos la reemplaza.

### js/covers.js (W2)
```js
export function renderCover(product, { width = 680, height = 915 } = {}) // → HTMLCanvasElement (cacheado por product.id+size)
export function coverDataURL(product, opts)                              // → string (toDataURL del anterior)
```
Portada risograph/halftone: fondo crema o cobalto según categoría, título Oswald, marca Newsreader, ícono geométrico, trama de puntos, badge plataforma (DM Mono) y "rareza", badge `DEMO · ENTREGA SIMULADA` si `es_demo`, descuento en --signal si `descuento_pct`. Esperar `document.fonts.ready` no es responsabilidad de covers (app.js lo hace antes de usarlo).

### js/ascii_vortex.js (W2)
```js
export function initAsciiVortex(canvas, {
  reducedMotion = false,
  nodes = [ {key:'Game Keys', label:'[01] GAME KEYS'}, {key:'Gift Cards', label:'[02] GIFT CARDS'}, {key:'Skins', label:'[03] SKINS & DEMO'} ],
  getPreview = (key) => null,   // → {nombre, precio:'₡14.500', plataforma, coverCanvas?} para el tooltip
  onJump = (key) => {},         // botón del tooltip "IR AL PASILLO →"
}) // → { pause(), resume(), destroy() }
```
Crea su tooltip `.ascii-tooltip` dentro de `canvas.parentElement`. Usa ResizeObserver, devicePixelRatio, requestAnimationFrame; pausa con IntersectionObserver / `document.hidden`.

### js/three_gallery.js (W3)
```js
import * as THREE from 'three';
import { renderCover } from './covers.js';
export function initGallery(host, {
  products,                       // Product[] — se repiten round-robin para llenar 36 + 24 slots
  pillEl, hintEl,                 // #gallery-pill, #gal-hint
  reducedMotion = false,
  onOpen = (product, rect) => {}, // segundo clic en portada enfocada; rect = DOMRect proyectado de la portada en pantalla
  onFocusChange = (product|null) => {},
}) // → { next(), prev(), goToCategory(cat), unfocus(), setActive(bool) /* pausa render+listeners cuando no está visible */, resize(), dispose() }
```
La galería gestiona hint (textos de spec §5.2) y pill. Teclado (←/→/Esc) solo cuando `setActive(true)`. Si WebGL falla, lanza Error (app.js muestra `#gallery-fallback`).

### js/app.js (W4)
Router por hash: `#inicio` → hero, `#pasillo` → gallery, `#catalogo` → list, `#ofertas` → list con soloOfertas, `#ficha/<id>` → page, `#admin` → toast "Panel admin: requiere rol administrador (backend)". Pone `body.dataset.mode`. Inicializa ascii, galería (lazy al entrar por primera vez), lista con filtros reales (debounce 200 ms), ficha (chips de variantes que cambian sku/precio/stock; stepper topeado a stock; acordeones; reseñas; relacionados), flyer WAAPI 300 ms `cubic-bezier(.25,.75,.25,1)` desde `rect` hasta `#page-cover`, reveal de `.page-right` y `.page-related` tras 500 ms (0 ms con reduced motion), drawer (abrir/cerrar, Esc, scrim, stepper, eliminar, promo, zona envío, checkout → toast con pedidoId), badge del carrito, ⌘K/Ctrl+K enfoca búsqueda (enviar → #catalogo con q). Espera `document.fonts.ready` antes de portadas.
