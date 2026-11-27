# VÓRTEX — Contrato de integración (lo define el orquestador; los workers NO lo modifican)

Raíz del frontend: `Proyecto2_VORTEX/frontend/`. Spec completa: `docs/WORKER_SPEC.md` (léela entera).
Sin build: ES modules nativos + import map. Se sirve con `python3 -m http.server` desde `frontend/` (standalone) o con el `ServeDir` de Axum en `http://127.0.0.1:3000`.

## ADENDA — ESTADO FINAL (tema Arcade / Item Shop)

> El tema **risograph crema/cobalto** quedó **REEMPLAZADO** por **Arcade / Item Shop**: navy `#0A0E1A`, superficies `#111A2E` / `#17233D`, línea `#2B3A5C`, texto `#F2F5FF`, cian `#00E5FF`, magenta `#FF2D7A`, amarillo `#FFD84D`, sombras duras `4px/3px 4px/3px 0 #000`; fuentes **Barlow Condensed / Chakra Petch / DM Mono**; moneda exclusiva **₡ CRC** (sin euros). La sección §1 y las firmas de §3 reflejan el estado real del código.

## 0. Propiedad de archivos (un dueño por archivo — no toques archivos ajenos)

| Worker | Archivos |
|---|---|
| W1 Shell/CSS | `index.html`, `css/tokens.css`, `css/app.css` |
| W2 ASCII + portadas | `js/ascii_vortex.js`, `js/covers.js` |
| W3 Galería 3D | `js/three_gallery.js` |
| W4 Datos + App | `js/data_adapter.js`, `js/app.js` |
| W5 Vistas Cuenta/Admin (Fase 2) | `js/account_views.js`, `js/admin_views.js` — dueño: `fe-adapter-views` (ver `docs/BACKEND_CONTRACT.md` §0) |

Recursos estáticos (`.js`/`.css`) pueden pedirse con cache-buster `?v=arcade2`: el `ServeDir` de Axum resuelve la ruta sin el query string y el middleware les aplica `Cache-Control: no-cache` (ver `backend/src/main.rs`, `wants_no_cache`).

Si necesitás algo de otro archivo, NO lo edites: anotalo en tu informe final.

## 1. index.html (W1)

- `<head>`: Google Fonts `Barlow+Condensed:ital,wght@0,600;0,700;1,600;1,700`, `Chakra+Petch:wght@400;600;700`, `DM+Mono:wght@400;500`, `&display=swap`. Links a `css/tokens.css`, `css/app.css`.
- Import map:
  ```html
  <script type="importmap">{"imports":{"three":"https://cdn.jsdelivr.net/npm/three@0.160.0/build/three.module.js"}}</script>
  <script type="module" src="js/app.js"></script>
  ```
- `<svg>` oculto con `<filter id="grain">` (feTurbulence fractalNoise 0.82 / 3 octavas / stitch + feColorMatrix saturate 0) + `<div class="grain" aria-hidden="true">` fijo (pointer-events none, z 999, `mix-blend-mode: screen`, opacity .06).
- Modo actual: `body[data-mode="hero|gallery|list|page|auth|account|admin"]` (lo pone app.js). CSS muestra/oculta secciones según ese atributo. `#gallery` permanece montado debajo de `#page` (la ficha es una capa encima del pasillo, z 25, fondo `--page`, scroll propio).
- Paleta final: Arcade / Item Shop (`--bg #0A0E1A`, `--surface #111A2E`, `--surface-2/--drawer #17233D`, `--line #2B3A5C`, `--ink #F2F5FF`, `--cyan #00E5FF`, `--magenta #FF2D7A`, `--yellow #FFD84D`, sombras duras `--hard/--hard-sm`).

### IDs y clases obligatorios (app.js depende de ellos — respetar exactamente)

```
header.nav
  a.nav-logo[data-route="inicio"]                       "✦ VÓRTEX"
  nav.nav-links > a[data-route="inicio|pasillo|catalogo|ofertas|cuenta|admin"]   (admin: .nav-admin, hidden por defecto)
  form#nav-search > input#nav-search-input[placeholder="Buscar juegos, keys, SKU..."] + kbd "⌘K"
  span.nav-currency "₡ CRC"
  button#btn-account[aria-label="Cuenta / Biblioteca"]   (ícono SVG inline)
  button#btn-favs[aria-label="Favoritos"]
  button#btn-cart[aria-label="Carrito"] > span#cart-badge.badge  "0"

main
  section#hero-ascii
    .hero-top (bloque --cyan, texto --on-cyan #04121A): .kicker, h1.hero-headline, p.hero-sub,
        button#cta-gallery "Entrar al pasillo 3D"  (navy sólido sobre cian)
        button#cta-list    "Explorar catálogo"      (contorno navy)
    .hero-horizon (curva cian→navy, SVG o border-radius + .halftone-bg)
    .hero-vortex  > canvas#ascii-canvas   (contenedor position:relative; altura ~ 70vh desktop / 60vh móvil)
        botones bajo el canvas: button#cta-3d "EXPLORAR EN 3D →", button#cta-catalog "VER CATÁLOGO LISTA"
    section.hero-metrics  → 4 tarjetas .metric-card con SVG de circuito en --ink-15, ✦ en --cyan
        (reales: "6 CATEGORÍAS", "CLAVES VERIFICADAS", "STOCK REAL SQL", "CRC · MONEDA LOCAL")
    .hero-categories → 6 pills/botones a[data-category="Game Keys"|...] con las 6 categorías exactas (filtran por tipo_producto_id vía #f-type)
    footer.site-footer (fondo --cyan, texto --on-cyan)

  section#gallery
    div#gallery-canvas-host   (100vw × 100vh, Three.js monta aquí su canvas)
    div.gui (z 20, pointer-events:none; hijos interactivos pointer-events:auto)
      button#gal-prev "←"  button#gal-next "→"   (circulares 50u, borde 1.5px --cyan, left 27u top 262u, apiladas)
      p#gal-hint.hint     (DM Mono, arriba-derecha)
      div.gal-title-block: span.kicker "ESTÁS RECORRIENDO", h2.gal-title "CATÁLOGO VÓRTEX" (Barlow Condensed 700), a#gal-see-all "VER TODO EL CATÁLOGO →"
      div.view-toggle (abajo-derecha): button[data-view="gallery"] "GALERÍA 3D" | button[data-view="list"] "LISTA"  (.is-on = activo)
    div#gallery-pill.pill-open (hidden) "ABRIR FICHA"   (position:fixed; lo posiciona three_gallery.js con left/top)
    div#gallery-fallback (hidden) mensaje si no hay WebGL

  section#list
    header.list-head: h2 "EXPLORAR CLAVES", div.view-toggle (igual que arriba, mismas data-view)
    form#list-filters
      input#f-q (texto/SKU), select#f-type (Tipo · tipo_producto_id, 6 de dbo.TipoProducto),
      select#f-category (Categoría · categoria_id, 10 de dbo.Categoria), select#f-brand, select#f-platform, select#f-region,
      input#f-price-min[type=number], input#f-price-max[type=number], button#f-reset[type=button]
    p#list-count
    div#list-grid   (app.js inyecta article.card)

  section#page   (ficha)
    div.page-inner (grid 2 columnas)
      aside.page-left (sticky): div#page-cover.page-cover (marco arcade con borde superior cian 4px, 10w; app.js inserta canvas/img),
        span#page-stock.stock-badge, span#page-rating, button#page-back "Volver al pasillo"
      div.page-right (.page-reveal → app.js añade .is-visible para fade .15s)
        span#page-badges, h1#page-title, p#page-brand, p#page-desc,
        div.price-row: span#page-price, s#page-price-old, span#page-discount.badge-signal
        p.fiscal-note "Entrega digital inmediata tras confirmación y envío"
        div#page-options  (app.js inyecta grupos de chips: Plataforma, Región, Tipo, Entrega)
        div.buy-row: div.stepper (button#qty-minus "−", output#qty-value "1", button#qty-plus "+"), button#btn-add "AÑADIR AL CARRITO"
        p#page-msg (mensajes de validación/éxito, aria-live="polite")
        div#page-accordions (app.js inyecta 4 details/summary o button+panel; animación 0.3s)
    section.page-related.halftone-bg (fondo --band #111A2E): h3 "EXPLORAR LA COLECCIÓN", div#page-related-grid (4 cards)

aside.drawer#cart-drawer[aria-hidden]  (387w, z 40, translateX(101%) → .is-open translateX(0), 0.45s cubic-bezier(.1,.85,.2,1))
  header: h2 "TU CARRITO", button#cart-close
  ul#cart-lines
  div.cart-summary: form#promo-form > input#promo-input + button; p#promo-msg;
     select#ship-zone (opciones las llena app.js); dl: dd#sum-subtotal, dd#sum-discount, dd#sum-shipping, dd#sum-total
     div#checkout-addr-wrap.ship-addr-wrap (hidden; app.js lo muestra si la zona elegida tiene tarifa > 0: GAM / Resto del País)
       label.ship-field > select#checkout-direccion (poblado con las direcciones activas del cliente desde dbo.Direccion; preselección automática de es_principal)
     div#checkout-addr-empty.vx-alert.is-error (hidden): aviso sin direcciones + a#checkout-addr-link "Agregar dirección en Mi Cuenta →" (href="#cuenta")
     button#btn-checkout "IR AL CHECKOUT →"; p#checkout-msg
div#drawer-scrim (z 39, click cierra)
div#toast (aria-live)

Secciones Fase 2/3 (montadas por account_views.js / admin_views.js):
  section#acceso > div#auth-mount.vx-shell      (monta mountAuthView: login/registro + botones demo Admin/Cliente)
  section#cuenta > div#account-mount.vx-shell   (monta mountAccountView: perfil, direcciones, pedidos, reseñas, Biblioteca Digital)
  section#admin > div#admin-mount.vx-shell      (monta mountAdminView: 8 pestañas, R1–R10)
```

### Clases que W1 debe estilar (app.js las genera)
- `article.card` > `.card-cover` (canvas/img 3:4) `.card-badges` `.card-title` `.card-brand` `.card-meta` `.card-stock` `.card-rating` `.card-price` (+ `s.card-price-old`). Hover: `.halftone-bg` look.
- `.badge` (DM Mono, borde --line), `.badge-demo` (texto "DEMO · ENTREGA SIMULADA", cian sólido con --hard-sm), `.badge-signal` (--yellow, texto --on-yellow), `.stock-badge.is-low` (--magenta).
- `.chip-group` > `.chip-label` + `button.chip` (`.is-on` = fondo --chip-on, texto --on-cyan #04121A; `[disabled]`).
- `.accordion` > `button.acc-head[aria-expanded]` + `div.acc-panel` (animar grid-template-rows 0fr→1fr 0.3s).
- `li.cart-line` > `.cart-thumb` `.cart-info` `.stepper` `button.cart-remove`.
- `div.flyer` (position:fixed, z 50, overflow hidden, contiene un canvas/img a 100%).
- `.ascii-tooltip` (lo crea ascii_vortex.js; fondo --surface #111A2E, borde 1.5px --cyan, DM Mono, sombra dura) — W1 lo estila también por si acaso, W2 pone estilos inline mínimos.
- Unidades: `--u` y `--w` y breakpoint móvil EXACTOS de la spec §2.1; `max(11px, …)` en todo texto; botones ≥ 24px; `prefers-reduced-motion`.

## 2. Formato de datos (W4 lo implementa en data_adapter.js; todos lo consumen)

```js
// Product (espejo de la fila de Producto en modo API; ver BACKEND_CONTRACT §3.2)
{
  id: 'P001', producto_id: 1, nombre: 'Ashfall: Última Ceniza', marca: 'CAPCOM',
  tipo_producto_id: 1,               // dbo.TipoProducto (1..6) — filtra #f-type
  categoria: 'Game Keys' | 'Gift Cards' | 'Skins' | 'DLC' | 'Cuentas Demo' | 'Monedas',   // = tipo_producto (consistencia Hero/Pasillo/Filtros)
  categoria_id: 1,                   // dbo.Categoria (1..10) — filtra #f-category
  categoria_genero: 'Acción y Aventura', // género real de dbo.Categoria
  tipo: 'Game Key' | 'Gift Card' | 'Skin (Simulada)' | 'Cuenta Demo (Ficticia)',
  es_demo: boolean,                  // true para Skins y Cuentas Demo → badge DEMO · ENTREGA SIMULADA
  descripcion, requisitos,           // strings
  precio: 14500, precio_anterior: 18000|null, descuento_pct: 19|null,   // CRC enteros
  stock: 12, stock_minimo: 5, rating: 4.8, resenas_count: 14,
  imagen_url: null,                  // null → portada procedural
  destacado: boolean, en_oferta: boolean,
  acento: '#00E5FF',                 // semilla visual opcional para la portada
  variantes: [{ sku: 'VX-STM-ASH-GL', plataforma: 'Steam'|'Xbox'|'PlayStation'|'Epic', region: 'GLOBAL'|'LATAM'|'NA', precio, stock }],
  // plataforma/region/sku de la variante por defecto, duplicados para conveniencia:
  plataforma, region, sku
}
```

## 3. API de módulos (firmas exactas)

### js/data_adapter.js (W4)
```js
export const CATEGORIES = ['Game Keys','Gift Cards','Skins','DLC','Cuentas Demo','Monedas'];
export function formatCRC(n)            // 14500 → "₡14.500"  (punto como separador de miles, sin decimales; moneda exclusiva ₡ CRC)

// ── Modo dual (Fase 2/3): elige mocks standalone o API Rust real ──
export async function detectBackend()   // una vez al arrancar: GET /api/health (timeout 1500 ms, cacheado en promesa)
export function isApiMode()             // true si detectBackend() encontró el backend Rust (/api/*); false → mocks

export async function fetchCatalog(filters = {})   // {q, tipo, tipoId|tipoId (tipo_producto_id), categoriaId (categoria_id), marca, plataforma, region, precioMin, precioMax, soloOfertas} → Product[]   (≙ sp_buscar_productos)
export async function fetchProductDetail(id)       // → Product & { resenas:[{autor, estrellas, comentario, fecha}], relacionados: Product[] }  (≙ sp_obtener_producto)
export async function fetchFacets()                 // → {marcas:[], categorias:[{categoria_id,nombre}], tipos:[{tipo_producto_id,nombre}], plataformas:[], regiones:[], precioMin, precioMax}  (≙ sp_facetas_catalogo; alimenta #f-type y #f-category)
export async function fetchCart()                   // → Cart
export async function addToCart(sku, qty)           // → Cart | throws Error(msg) si excede stock  (≙ sp_carrito_agregar)
export async function updateCartLine(sku, qty)      // → Cart   (≙ sp_carrito_actualizar)
export async function removeFromCart(sku)           // → Cart   (≙ sp_carrito_eliminar)
export async function applyPromo(code)              // → Cart (con promo) | throws   (≙ sp_carrito_aplicar_promocion)  códigos mock: VORTEX10 (10%), BIENVENIDA (₡2.000), no combinables
export async function fetchShippingZones()          // → [{id:'DIGITAL',nombre:'Digital',tarifa:0},{id:'GAM',nombre:'GAM (Tarjeta física simulada)',tarifa:2500},{id:'RESTO',nombre:'Resto del país',tarifa:4000}]  (≙ sp_listar_zonas_envio)
export async function setShippingZone(zoneId)       // → Cart
export async function confirmCheckout(payload)      // {direccion_id: number|null, tipo_entrega: 'Digital'|'FisicoSimulado', zona_envio_id, metodo_pago_id, codigo_promocion?} → {pedidoId, estado:'Confirmado', total} | throws  (≙ sp_confirmar_pedido; mock valida stock atómicamente: todo o nada)
// Cart = { lineas:[{sku, productId, nombre, marca, plataforma, region, precio_unit, cantidad, stock, es_demo}], subtotal, descuento, envio, total, promo:{code,label}|null, zona }

// ── Cuenta, pedidos, biblioteca y admin (Fase 2/3) ──
export async function getCurrentUser()              // → user | null (sesión en cookie HttpOnly o Bearer en sessionStorage['vortex.token'])
export async function authLogin(correo, password)   // → { token, user }   (POST /api/auth/login; mock: admin@vortex.cr / valeria.rodriguez@ejemplo.cr con VortexDemo!2026)
export async function authRegister(payload)         // → { token, user }   (POST /api/auth/register)
export async function authLogout()                  // → { ok: true }
export async function fetchMe()                     // → { user, direcciones }   (GET /api/auth/me)
export async function updateProfile(payload)        // → { user }   (PUT /api/auth/me)
export async function fetchAddresses()              // → { direcciones }   (GET /api/auth/addresses; alimenta #checkout-direccion)
export async function createAddress(payload)        // → { direccion_id, ... }
export async function updateAddress(id, payload)    // → { direccion }
export async function deleteAddress(id)             // → { ok: true }
export async function fetchMyOrders()               // → { pedidos }   (GET /api/account/orders)
export async function fetchOrderDetail(id)          // → { pedido, lineas, historial }
export async function cancelOrder(id, motivo)       // → { ok, estado:'Cancelado' }
export async function fetchLibrary()                // → { items }   (GET /api/account/library; códigos revelados solo en Enviado/Entregado)
export async function createReview(productId, calificacion, comentario)  // → { resena }
export function getOrderPrintUrl(id)                // → URL del comprobante imprimible (GET /api/account/orders/:id/print)
export async function adminFetchSummary()           // (GET /api/admin/summary)
export async function adminFetchBrands() / adminSaveBrand(payload) / adminDeleteBrand(id)
export async function adminFetchCategories() / adminSaveCategory(payload) / adminDeleteCategory(id)
export async function adminFetchProducts(params) / adminCreateProduct(payload) / adminUpdateProduct(id, payload) / adminDeactivateProduct(id)
export async function adminFetchClients(params) / adminUpdateClient(id, payload)
export async function adminFetchCriticalInventory() / adminFetchMovements(params) / adminCreateMovement(payload)
export async function adminFetchOrders(params) / adminChangeOrderStatus(id, estado_nuevo, observacion)
export async function adminFetchAudit(tipo, top)
export async function adminFetchReport(reportId, params)   // r1..r10
export function adminReportCsvUrl(reportId, params)        // → URL CSV autenticada (/api/reports/:id/csv)
```
Modo dual: si `isApiMode() === false` todas estas funciones conservan 100 % de comportamiento mock (12 productos ficticios, cubrir las 6 categorías, 3+ con stock ≤ 3, 3+ en oferta, precios en CRC) sin romper nada. Persistir carrito en `localStorage` (clave `vortex.cart`). Latencia simulada 80–200 ms. Comentar en cada función qué endpoint / SP la reemplaza.

### js/covers.js (W2)
```js
export function renderCover(product, { width = 680, height = 915 } = {}) // → HTMLCanvasElement (cacheado por product.id+size)
export function coverDataURL(product, opts)                              // → string (toDataURL del anterior)
```
Portada arcade/halftone (código real en covers.js): fondos navy `#0A0E1A` / `#111A2E` con acentos `#00E5FF` / `#FF2D7A` / `#FFD84D` según categoría y rareza, título y marca en `Barlow Condensed`/`Chakra Petch`, ícono geométrico, trama de puntos, badge plataforma (DM Mono) y "rareza", badge `DEMO · ENTREGA SIMULADA` si `es_demo`, descuento en `--yellow` si `descuento_pct`. Esperar `document.fonts.ready` no es responsabilidad de covers (app.js lo hace antes de usarlo).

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
Router por hash: `#inicio` → hero, `#pasillo` → gallery, `#catalogo` → list, `#ofertas` → list con soloOfertas, `#ficha/<id>` → page, `#acceso`/`#cuenta` → account_views (Fase 2), `#admin` → admin_views (si hay sesión ADMIN; si no, toast "requiere rol administrador"). Pone `body.dataset.mode`. Inicializa ascii, galería (lazy al entrar por primera vez), lista con filtros reales **separados por Tipo (`#f-type` / `tipo_producto_id`) y Categoría (`#f-category` / `categoria_id`)** + Marca/Plataforma/Región/precio (debounce 200 ms), ficha (chips de variantes que cambian sku/precio/stock; stepper topeado a stock; acordeones; reseñas; relacionados), flyer WAAPI 300 ms `cubic-bezier(.25,.75,.25,1)` desde `rect` hasta `#page-cover`, reveal de `.page-right` y `.page-related` tras 500 ms (0 ms con reduced motion), drawer (abrir/cerrar, Esc, scrim, stepper, eliminar, promo, zona envío, **`#checkout-direccion` si la zona tiene tarifa > 0** — poblado desde `dbo.Direccion` con preselección de `es_principal` y aviso con `#checkout-addr-link` si no hay; checkout → payload con `direccion_id` + `tipo_entrega` → toast con pedidoId), badge del carrito, ⌘K/Ctrl+K enfoca búsqueda (enviar → #catalogo con q). Espera `document.fonts.ready` antes de portadas.

### js/account_views.js y js/admin_views.js (W5 · Fase 2)
```js
// account_views.js
export async function mountAuthView(container, { onAuthSuccess, showToast })     // → #acceso: login/registro + botones demo (admin@vortex.cr / valeria.rodriguez@ejemplo.cr, clave VortexDemo!2026)
export async function mountAccountView(container, { onLogout, onNavigate, showToast }) // → #cuenta: perfil, direcciones, pedidos (Imprimir/PDF, Cancelar, Reseñas) y Biblioteca Digital (códigos revelados solo en Enviado/Entregado)

// admin_views.js
export async function mountAdminView(container, { onNavigate, showToast })      // → #admin: 8 pestañas (Resumen & Alertas, Productos, Marcas y Categorías, Inventario, Pedidos, Clientes, Auditoría, Reportes R1–R10) con gráficos SVG puros R4/R9 y Exportar CSV autenticado
```
Nota de paleta: ambas vistas usan los tokens arcade (`--bg #0A0E1A`, `--surface #111A2E`, `--surface-2 #17233D`, `--line #2B3A5C`, `--cyan #00E5FF`, `--magenta #FF2D7A`, `--yellow #FFD84D`) y DM Mono para kickers/tablas.
