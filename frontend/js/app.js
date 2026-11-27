/**
 * VÓRTEX · `frontend/js/app.js` (W4) — orquestador de la interfaz.
 *
 * Responsabilidades (docs/CONTRACT.md §3 "js/app.js" + WORKER_SPEC §5):
 *  · Router por hash: #inicio · #pasillo · #catalogo · #ofertas · #ficha/<id> · #acceso · #cuenta · #admin
 *  · body[data-mode] = hero | gallery | list | page | auth | account | admin
 *  · Hero ASCII (initAsciiVortex) con vista previa de producto real y salto por categoría
 *  · Galería 3D (initGallery) en carga diferida, tolerante a fallos de WebGL
 *  · Vista lista con filtros reales (debounce 200 ms) y tarjetas con portada procedural
 *  · Ficha de producto: chips de variante, stepper topeado a stock, acordeones, relacionados
 *  · Flyer WAAPI 300 ms desde la portada 3D hasta #page-cover
 *  · Drawer de carrito: líneas, promo, zona de envío, totales y checkout con toast
 *  · Sesión Fase 2: detectBackend/fetchMe (defensivos), syncAuthUI, vistas auth/cuenta/admin
 *
 * Los módulos de W2/W3 se importan de forma DINÁMICA: si uno falla, la app sigue
 * funcionando (lista, ficha y carrito) en lugar de caerse completa.
 * Igual con las vistas Fase 2 (account_views.js / admin_views.js, de fe-adapter-views):
 * se importan dinámicamente y con import defensivo de data_adapter.js, porque ese
 * módulo se actualiza en paralelo contra docs/BACKEND_CONTRACT.md §3.2.
 * Todo acceso al DOM es defensivo: si falta un elemento del contrato se avisa por
 * consola y se continúa, nunca se lanza una excepción por un nodo ausente.
 */

import {
  CATEGORIES,
  PLATFORMS,
  REGIONS,
  TIPOS,
  formatCRC,
  fetchCatalog,
  fetchProductDetail,
  fetchFacets,
  fetchCart,
  fetchAddresses,
  addToCart,
  updateCartLine,
  removeFromCart,
  applyPromo,
  fetchShippingZones,
  setShippingZone,
  confirmCheckout,
} from './data_adapter.js';

/* ══════════════════════════════════════════════════════════════════════════
   Helpers defensivos Fase 2 (data_adapter se actualiza en paralelo)
   ══════════════════════════════════════════════════════════════════════════ */

/**
 * Namespace de data_adapter.js resuelto dinámicamente (mismo módulo cacheado del
 * import estático). NO usamos import estático para los helpers nuevos
 * (detectBackend / fetchMe / getCurrentUser / isApiMode / authLogout) porque, si
 * fe-adapter-views aún no los publica, un named-import ausente rompería TODO
 * app.js en carga. Así, si no existe, simplemente no está disponible.
 * @type {Promise<object>|null}
 */
let adapterExtrasPromise = null;
function adapterExtras() {
  if (!adapterExtrasPromise) {
    adapterExtrasPromise = import('./data_adapter.js').catch((error) => {
      console.warn(`${TAG} import defensivo de data_adapter.js falló; modo mock completo.`, error);
      return {};
    });
  }
  return adapterExtrasPromise;
}

/* ══════════════════════════════════════════════════════════════════════════
   Utilidades defensivas
   ══════════════════════════════════════════════════════════════════════════ */

const TAG = '[vortex]';

/** warning único por selector ausente (no spamea la consola). */
const warned = new Set();
function warnMissing(sel) {
  if (warned.has(sel)) return;
  warned.add(sel);
  console.warn(`${TAG} Falta el elemento "${sel}" en index.html (contrato §1). Se omite esa parte de la UI.`);
}

/** getElementById defensivo. */
function byId(id) {
  const el = document.getElementById(id);
  if (!el) warnMissing(`#${id}`);
  return el;
}

/** querySelectorAll sin ruido. */
function qsa(sel) {
  return Array.from(document.querySelectorAll(sel));
}

/** Asigna textContent si el nodo existe. */
function setText(el, value) {
  if (el) el.textContent = value == null ? '' : String(value);
}

/** Estado de mensajes (W1: #page-msg/#promo-msg/#checkout-msg usan .is-error/.is-ok). */
function setMsg(el, texto, kind = 'ok') {
  if (!el) return;
  el.textContent = texto || '';
  el.classList.toggle('is-error', kind === 'error');
  el.classList.toggle('is-ok', kind === 'ok');
  el.dataset.state = kind;
}

/**
 * Igual que setMsg pero permite insertar enlaces de navegación rápida
 * (p. ej. "ir a #acceso" o "Mis Pedidos") sin usar innerHTML con datos variables.
 * @param {Element|null} el
 * @param {string} texto
 * @param {string} kind 'ok' | 'error'
 * @param {Array<{href:string, text:string}>} enlaces
 */
function setMsgConEnlaces(el, texto, kind, enlaces = []) {
  if (!el) return;
  el.innerHTML = '';
  el.appendChild(document.createTextNode(texto));
  for (const enlace of enlaces) {
    if (!enlace || !enlace.href || !enlace.text) continue;
    el.appendChild(document.createTextNode(' '));
    const a = document.createElement('a');
    a.href = enlace.href;
    a.textContent = enlace.text;
    el.appendChild(a);
  }
  el.classList.toggle('is-error', kind === 'error');
  el.classList.toggle('is-ok', kind === 'ok');
  el.dataset.state = kind;
}

/** Verdadero si el usuario pidió motion reducido. */
const reducedMotionMedia = window.matchMedia ? window.matchMedia('(prefers-reduced-motion: reduce)') : null;
function prefersReducedMotion() {
  return Boolean(reducedMotionMedia && reducedMotionMedia.matches);
}

/** Primer valor seguro de una lista. */
function first(list) {
  return Array.isArray(list) && list.length ? list[0] : null;
}

/** Normaliza texto para comparar: minúsculas y sin diacríticos. */
function normalizarTexto(texto) {
  return String(texto ?? '')
    .trim()
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '');
}

/** Espera `document.fonts.ready` (las portadas usan Oswald/Newsreader/DM Mono). */
async function fontsReady() {
  try {
    if (!document.fonts || !document.fonts.ready) return;
    await Promise.race([document.fonts.ready, new Promise((r) => setTimeout(r, 3500))]);
  } catch (error) {
    console.warn(`${TAG} document.fonts.ready falló; se usan las fuentes disponibles.`, error);
  }
}

/** Portada procedural (W2) clonada: la caché de covers comparte el canvas original. */
function coverNode(product, width, height) {
  const canvas = document.createElement('canvas');
  try {
    if (typeof window.__vortexRenderCover !== 'function') return canvas;
    const src = window.__vortexRenderCover(product, { width, height });
    if (!src || !src.width) return canvas;
    canvas.width = src.width;
    canvas.height = src.height;
    canvas.getContext('2d').drawImage(src, 0, 0);
    canvas.setAttribute('role', 'img');
    canvas.setAttribute('aria-label', `Portada de ${product && product.nombre ? product.nombre : 'producto'}`);
  } catch (error) {
    console.warn(`${TAG} No se pudo dibujar la portada procedural de ${product && product.id}; se usa un marco vacío.`, error);
  }
  return canvas;
}

/* ══════════════════════════════════════════════════════════════════════════
   Estado de la aplicación
   ══════════════════════════════════════════════════════════════════════════ */

const state = {
  /** @type {object[]|null} catálogo completo cacheado (ascii, miniaturas, relacionados) */
  catalog: null,
  /** @type {object|null} carrito actual (contrato Cart §3) */
  cart: null,
  /** @type {object|null} facetas para los selects */
  facets: null,
  /** @type {object[]} direcciones activas del cliente (checkout de envío físico) */
  addresses: [],
  /** @type {{id:string, nombre:string, tarifa:number, zona_id:number|null}[]} zonas reales de envío */
  zones: [],
  /** @type {object|null} producto abierto en la ficha */
  product: null,
  /** @type {{plataforma:string, region:string, tipo:string, entrega:string}} selección de chips */
  selection: null,
  /** @type {number} cantidad del stepper de la ficha */
  qty: 1,
  /** @type {any} instancia de la galería 3D */
  gallery: null,
  /** @type {Promise|boolean|any} guard de inicialización de la galería */
  galleryState: 'idle',
  /** @type {any} instancia del vórtice ASCII */
  ascii: null,
  /** @type {object|null} intención de filtros al navegar al catálogo */
  intent: null,
  /** @type {string|null} nombre del tipo pendiente de resolver a `tipo_producto_id` */
  pendingTipo: null,
  /** @type {Function|null} callback a ejecutar al terminar de pintar la ruta */
  afterRoute: null,
  /** @type {{product:object, rect:object|null}|null} flyer pendiente desde la galería */
  pendingFlyer: null,
  /** @type {string} ruta previa (para #page-back) */
  prevRoute: 'inicio',
  /** @type {number} token para descartar renders viejos */
  listToken: 0,
  /** @type {number} temporizador del debounce de filtros */
  listTimer: 0,
  /** @type {number} generación de la ficha (evita reveals de fichas viejas) */
  pageToken: 0,
  /** @type {boolean} */
  booted: false,
  /* ── Fase 2: sesión y modo backend ── */
  /** @type {object|null} usuario autenticado ({ usuario_id, cliente_id, correo, rol, ... }) */
  user: null,
  /** @type {boolean} true si detectBackend() confirmó backend API (/api/health) */
  apiMode: false,
};

/* ══════════════════════════════════════════════════════════════════════════
   Router (hash)
   ══════════════════════════════════════════════════════════════════════════ */

/** @returns {{name:string, param:string}} ruta normalizada del hash. */
function parseHash() {
  const raw = String(location.hash || '').replace(/^#\/?/, '');
  const partes = raw.split('/').filter((p) => p !== '');
  const name = (partes.shift() || 'inicio').toLowerCase();
  return { name, param: partes.join('/') };
}

/** Define `body[data-mode]` (hero | gallery | list | page | auth | account | admin). */
function setMode(mode) {
  if (document.body.dataset.mode !== mode) document.body.dataset.mode = mode;
}

/** Marca el enlace de navegación activo. */
function markNav(name) {
  qsa('.nav-links a[data-route]').forEach((a) => {
    const on = a.dataset.route === name;
    if (on) a.setAttribute('aria-current', 'true');
    else a.removeAttribute('aria-current');
  });
}

/**
 * Navega y, opcionalmente, ejecuta un callback cuando la ruta terminó de pintarse.
 * @param {string} hash
 * @param {Function|null} after
 */
function navigate(hash, after = null) {
  state.afterRoute = typeof after === 'function' ? after : null;
  const target = hash.startsWith('#') ? hash : `#${hash}`;
  if (location.hash === target) {
    renderRoute();
  } else {
    location.hash = target; // dispara hashchange → renderRoute
  }
}

/** Entrada única de render por ruta. */
async function renderRoute() {
  const { name, param } = parseHash();
  const after = state.afterRoute;
  state.afterRoute = null;

  try {
    switch (name) {
      case 'pasillo':
        markNav('pasillo');
        setMode('gallery');
        markViewToggle('gallery'); // sincroniza el toggle GALERÍA 3D / LISTA al navegar por hash
        state.prevRoute = 'pasillo';
        await ensureGallery();
        state.gallery && state.gallery.setActive(true);
        break;

      case 'catalogo':
      case 'ofertas':
        markNav(name === 'ofertas' ? 'ofertas' : 'catalogo');
        setMode('list');
        markViewToggle('list'); // sincroniza el toggle GALERÍA 3D / LISTA al navegar por hash
        state.prevRoute = name;
        if (state.gallery) state.gallery.setActive(false);
        applyIntent();
        await renderList();
        break;

      case 'ficha':
        markNav('catalogo');
        setMode('page');
        markViewToggle('gallery'); // la ficha sale de la galería 3D: el toggle vuelve a GALERÍA 3D
        if (state.gallery) state.gallery.setActive(false);
        await renderFicha(param);
        break;

      case 'admin':
        markNav('admin');
        if (state.user && state.user.rol === 'ADMIN') {
          setMode('admin');
          state.prevRoute = 'admin';
          if (state.gallery) state.gallery.setActive(false);
          await mountAdminRoute();
        } else if (!state.apiMode) {
          /* modo mock sin backend: aviso informativo sin expulsar al usuario */
          console.info(`${TAG} #admin: en modo mock requiere login demo de administrador en #acceso.`);
          showToast('Panel admin: iniciá sesión como administrador en #acceso (modo mock o backend).');
          setMode('hero');
        } else {
          showToast('Acceso restringido: iniciá sesión como administrador en #acceso');
          navigate('#acceso');
        }
        break;

      case 'acceso':
        markNav('acceso');
        setMode('auth');
        state.prevRoute = 'acceso';
        if (state.gallery) state.gallery.setActive(false);
        await mountAuthRoute();
        break;

      case 'cuenta':
        markNav('cuenta');
        if (state.apiMode && !state.user) {
          showToast('Iniciá sesión para ver tu cuenta y tu biblioteca digital.');
          navigate('#acceso');
          break;
        }
        setMode('account');
        state.prevRoute = 'cuenta';
        if (state.gallery) state.gallery.setActive(false);
        await mountAccountRoute();
        break;

      case 'inicio':
      default:
        markNav('inicio');
        setMode('hero');
        state.prevRoute = 'inicio';
        if (state.gallery) state.gallery.setActive(false);
        break;
    }
  } catch (error) {
    console.error(`${TAG} Fallo al renderizar la ruta "#${name}".`, error);
    showToast('No pudimos cargar esta vista. Probá de nuevo.');
    setMode('hero');
  }

  if (typeof after === 'function') {
    try {
      after();
    } catch (error) {
      console.error(`${TAG} Error en el callback posterior a la ruta.`, error);
    }
  }
}

const FILTER_IDS = [
  'f-q',
  'f-price-min',
  'f-price-max',
  'f-type',
  'f-category',
  'f-brand',
  'f-platform',
  'f-region',
];

/** IDs de los selects de filtro (Tipo y Categoría son campos DISTINTOS). */
const FILTER_SELECT_IDS = ['f-type', 'f-category', 'f-brand', 'f-platform', 'f-region'];

/** Vacía todos los filtros de la vista lista. */
function resetFilters() {
  for (const id of FILTER_IDS) {
    const el = byId(id);
    if (el) el.value = '';
  }
}

/** Nombre del tipo a partir de su `tipo_producto_id` (facetas reales). */
function nombreTipoDesdeId(tipoId) {
  const tipos = Array.isArray(state.facets?.tipos) ? state.facets.tipos : [];
  const fila = tipos.find((t) => String(typeof t === 'string' ? '' : t?.tipo_producto_id ?? t?.id) === String(tipoId));
  return typeof fila === 'object' && fila ? String(fila.nombre ?? '') : '';
}

/** Alias legados del mock → nombre canónico de `dbo.TipoProducto`. */
const ALIAS_TIPO_FILTRO = {
  'game key': 'game keys',
  'gift card': 'gift cards',
  'skin (simulada)': 'skins',
  skin: 'skins',
  'cuenta demo (ficticia)': 'cuentas demo',
  'cuenta demo': 'cuentas demo',
  moneda: 'monedas',
};

/**
 * Resuelve (SINCRÓNICO) el `tipo_producto_id` a partir del NOMBRE del tipo,
 * usando las facetas ya cargadas en `state.facets.tipos`.
 *
 * @param {string|null} nombre
 * @returns {string} ID como string ('' si no se resuelve)
 */
function resolverTipoIdSync(nombre) {
  const buscado = normalizarTexto(nombre);
  if (!buscado) return '';
  const tipos = Array.isArray(state.facets?.tipos) ? state.facets.tipos : [];
  const objetivo = ALIAS_TIPO_FILTRO[buscado] ?? buscado;
  const fila = tipos.find((t) => normalizarTexto(typeof t === 'string' ? t : t?.nombre) === objetivo);
  const id = typeof fila === 'object' && fila ? fila.tipo_producto_id ?? fila.id : null;
  return id == null ? '' : String(id);
}

/**
 * Resuelve el `tipo_producto_id` real (SQL Server) a partir del NOMBRE del tipo.
 * Si las facetas todavía no están cargadas, las pide una vez.
 *
 * @param {string|null} nombre
 * @returns {Promise<string>} ID como string ('' si no se resuelve)
 */
async function resolverTipoId(nombre) {
  const directo = resolverTipoIdSync(nombre);
  if (directo) return directo;
  if (!Array.isArray(state.facets?.tipos) || !state.facets.tipos.length) {
    try {
      state.facets = await fetchFacets();
    } catch (error) {
      console.warn(`${TAG} fetchFacets() falló al resolver el tipo "${nombre}".`, error);
    }
  }
  return resolverTipoIdSync(nombre);
}

/**
 * Aplica el tipo pendiente en `#f-type` en cuanto las opciones existan.
 * Se llama al final de `fillFilterOptions()` y desde `applyIntent()`.
 */
async function aplicarTipoPendiente() {
  const select = byId('f-type');
  const nombre = state.pendingTipo;
  if (!select || nombre == null) return;
  const id = await resolverTipoId(nombre);
  if (!id) {
    console.warn(`${TAG} No se pudo resolver el tipo "${nombre}" a un tipo_producto_id.`);
    state.pendingTipo = null;
    return;
  }
  // El select ya tiene las opciones: se selecciona el ID real.
  select.value = id;
  if (select.value !== id) {
    /* las opciones aún no incluyen ese ID (facetas sin ese tipo): se agrega */
    const opt = document.createElement('option');
    opt.value = id;
    opt.textContent = nombreTipoDesdeId(id) || String(nombre);
    select.appendChild(opt);
    select.value = id;
  }
  state.pendingTipo = null;
}

/**
 * Aplica la intención de filtros pendiente (búsqueda del nav, chips del hero,
 * enlaces de navegación). `reset: true` limpia el resto antes de aplicar.
 *
 * Fix 1: un atajo de TIPO (Game Keys / Gift Cards / Skins / Cuentas Demo…) se
 * resuelve a `tipo_producto_id` y se selecciona en `#f-type`, NUNCA en
 * `#f-category` (que es la categoría real de `dbo.Categoria`).
 */
function applyIntent() {
  const intent = state.intent;
  state.intent = null;
  if (!intent) return;
  if (intent.reset) resetFilters();
  if (intent.q != null) {
    const input = byId('f-q');
    if (input) input.value = String(intent.q);
  }
  if (intent.categoria_id != null || intent.categoria != null) {
    const select = byId('f-category');
    if (select) select.value = String(intent.categoria_id ?? intent.categoria);
  }
  if (intent.tipo_producto_id != null) {
    const select = byId('f-type');
    if (select) select.value = String(intent.tipo_producto_id);
    state.pendingTipo = null;
  } else if (intent.tipo != null || intent.tipo_producto != null) {
    /* el valor del select es el `tipo_producto_id`: se resuelve desde el nombre */
    const nombre = String(intent.tipo ?? intent.tipo_producto);
    const id = resolverTipoIdSync(nombre);
    const select = byId('f-type');
    if (id && select) {
      select.value = id;
      state.pendingTipo = null;
    } else {
      state.pendingTipo = nombre;
      aplicarTipoPendiente();
    }
  }
}


/* ══════════════════════════════════════════════════════════════════════════
   Toast
   ══════════════════════════════════════════════════════════════════════════ */

let toastTimer = 0;
/** Muestra un aviso efímero en #toast (.is-visible, convención de W1). */
function showToast(mensaje, ms = 4200) {
  const toast = byId('toast');
  if (!toast) return;
  toast.textContent = mensaje;
  toast.classList.add('is-visible');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toast.classList.remove('is-visible'), ms);
}

/* ══════════════════════════════════════════════════════════════════════════
   Carga de datos
   ══════════════════════════════════════════════════════════════════════════ */

/** Catálogo completo (una sola vez; sirve para ascii, miniaturas y relacionados). */
async function ensureCatalog() {
  if (state.catalog) return state.catalog;
  try {
    state.catalog = await fetchCatalog({});
  } catch (error) {
    console.error(`${TAG} fetchCatalog() falló.`, error);
    state.catalog = [];
    showToast('No pudimos cargar el catálogo.');
  }
  return state.catalog;
}

/** Refresca el carrito y todos sus indicadores visuales. */
async function refreshCart({ render = true } = {}) {
  try {
    state.cart = await fetchCart();
  } catch (error) {
    console.error(`${TAG} fetchCart() falló.`, error);
    return state.cart;
  }
  if (render) renderCart();
  return state.cart;
}

/* ══════════════════════════════════════════════════════════════════════════
   SESIÓN FASE 2 · syncAuthUI, mount de vistas auth/cuenta/admin
   (account_views.js / admin_views.js de fe-adapter-views, import dinámico)
   ══════════════════════════════════════════════════════════════════════════ */

/** @returns {boolean} true si hay sesión con rol administrador. */
function isAdmin() {
  return Boolean(state.user && state.user.rol === 'ADMIN');
}

/** Iniciales para el pill del header ("Valeria Rodríguez" → "VR"). */
function inicialesDe(user) {
  const fuente = String((user && (user.nombre_completo || user.correo)) || '').trim();
  if (!fuente) return 'US';
  const partes = fuente.split(/[\s@.]+/).filter(Boolean);
  const dos = partes.slice(0, 2).map((p) => p.charAt(0).toUpperCase());
  return (dos.join('') || 'US').slice(0, 3);
}

/**
 * Sincroniza el header con la sesión: enlace Admin (solo ADMIN), pill de
 * usuario/rol junto al botón de cuenta y tooltip del propio botón.
 */
function syncAuthUI() {
  const user = state.user;

  const adminLink = document.querySelector('a.nav-admin[data-route="admin"]');
  if (adminLink) adminLink.hidden = !isAdmin();

  const pill = byId('nav-user-pill');
  if (pill) {
    if (user) {
      const rol = user.rol === 'ADMIN' ? 'ADM' : user.rol === 'CLIENTE' ? 'CLI' : String(user.rol || '').slice(0, 3).toUpperCase();
      pill.textContent = `${inicialesDe(user)}·${rol}`;
      pill.hidden = false;
    } else {
      pill.textContent = '';
      pill.hidden = true;
    }
  }

  const btn = byId('btn-account');
  if (btn) {
    if (user) {
      const quien = user.nombre_completo || user.correo || 'usuario';
      btn.title = `Cuenta: ${quien} · rol ${user.rol || 'CLIENTE'}`;
      btn.setAttribute('aria-label', `Cuenta de ${quien} (rol ${user.rol || 'CLIENTE'})`);
    } else {
      btn.title = 'Cuenta / Biblioteca — iniciá sesión';
      btn.setAttribute('aria-label', 'Cuenta / Biblioteca (iniciar sesión)');
    }
  }
}

/**
 * Detecta el backend una sola vez (data_adapter cachea la promesa) y restaura la
 * sesión con fetchMe si hay cookie/token vigente. Todo defensivo: si los helpers
 * nuevos aún no existen (fe-adapter-views trabajando en paralelo), seguimos en mock.
 */
async function initAuthState() {
  const da = await adapterExtras();
  try {
    if (typeof da.detectBackend === 'function') await da.detectBackend();
  } catch (error) {
    console.warn(`${TAG} detectBackend() falló; se asume modo mock.`, error);
  }
  state.apiMode = typeof da.isApiMode === 'function' ? Boolean(da.isApiMode()) : false;

  try {
    if (typeof da.getCurrentUser === 'function') state.user = da.getCurrentUser() || null;
  } catch (error) {
    console.warn(`${TAG} getCurrentUser() falló.`, error);
  }
  if (!state.user && typeof da.fetchMe === 'function') {
    try {
      state.user = (await da.fetchMe()) || null;
    } catch (error) {
      state.user = null;
      console.info(`${TAG} fetchMe() sin sesión vigente (o backend ausente).`, error);
    }
  }
  syncAuthUI();
}

/** Fallback editorial si un módulo de vistas Fase 2 no está disponible. */
function mountFallback(host, mensaje) {
  if (!host) return;
  host.innerHTML = '';
  const box = document.createElement('div');
  box.className = 'vx-card vx-alert is-error';
  box.setAttribute('role', 'alert');
  box.textContent = mensaje;
  host.appendChild(box);
}

/** #acceso: monta mountAuthView(container, { onAuthSuccess, showToast }). */
async function mountAuthRoute() {
  const host = byId('auth-mount');
  if (!host) return;
  try {
    const mod = await import('./account_views.js');
    if (!mod || typeof mod.mountAuthView !== 'function') throw new Error('mountAuthView no exportado');
    await mod.mountAuthView(host, { onAuthSuccess, showToast });
  } catch (error) {
    console.error(`${TAG} account_views.js (mountAuthView) no disponible.`, error);
    mountFallback(host, 'El módulo de acceso (account_views.js) todavía no está disponible. La tienda funciona con normalidad.');
  }
}

/** #cuenta: monta mountAccountView(container, { onLogout, onNavigate, showToast }). */
async function mountAccountRoute() {
  const host = byId('account-mount');
  if (!host) return;
  try {
    const mod = await import('./account_views.js');
    if (!mod || typeof mod.mountAccountView !== 'function') throw new Error('mountAccountView no exportado');
    await mod.mountAccountView(host, {
      onLogout,
      onNavigate: (hash) => navigate(hash),
      showToast,
    });
  } catch (error) {
    console.error(`${TAG} account_views.js (mountAccountView) no disponible.`, error);
    mountFallback(host, 'El módulo de Mi Cuenta (account_views.js) todavía no está disponible.');
  }
}

/** #admin (solo ADMIN): monta mountAdminView(container, { onNavigate, showToast }). */
async function mountAdminRoute() {
  const host = byId('admin-mount');
  if (!host) return;
  try {
    const mod = await import('./admin_views.js');
    if (!mod || typeof mod.mountAdminView !== 'function') throw new Error('mountAdminView no exportado');
    await mod.mountAdminView(host, {
      onNavigate: (hash) => navigate(hash),
      showToast,
    });
  } catch (error) {
    console.error(`${TAG} admin_views.js (mountAdminView) no disponible.`, error);
    mountFallback(host, 'El módulo del Panel Administrativo (admin_views.js) todavía no está disponible.');
  }
}

/**
 * Callback que ejecuta account_views.js tras login/registro exitoso.
 * Sincroniza el header, refresca el carrito (ahora con sesión) y navega:
 * si estaba comprando vuelve a esa ruta; si no, #admin para ADMIN o #cuenta.
 * @param {object|null} user
 */
async function onAuthSuccess(user) {
  state.user = user || null;
  const da = await adapterExtras();
  if (!state.user && typeof da.getCurrentUser === 'function') {
    try {
      state.user = da.getCurrentUser() || null;
    } catch (error) {
      console.warn(`${TAG} getCurrentUser() falló tras el login.`, error);
    }
  }
  syncAuthUI();
  // Fix 2: la sesión cambió → hay que recargar las direcciones activas.
  state.addresses = [];
  try {
    await refreshCart();
  } catch (error) {
    console.warn(`${TAG} refreshCart() tras login falló.`, error);
  }
  syncCheckoutAddressUI({ force: true });

  const previa = state.prevRoute;
  const estabaComprando = previa === 'pasillo' || previa === 'catalogo' || previa === 'ofertas';
  if (estabaComprando) {
    navigate(`#${previa}`);
    showToast(`Sesión iniciada: ${state.user ? state.user.correo || state.user.nombre_completo || '' : ''}`.trim());
    return;
  }
  if (isAdmin()) navigate('#admin');
  else navigate('#cuenta');
  showToast(`Sesión iniciada: ${state.user ? state.user.correo || state.user.nombre_completo || '' : ''}`.trim());
}

/**
 * Callback que ejecuta account_views.js tras el logout (ya llamó a authLogout()).
 * Sincroniza el header, refresca el carrito (vuelve al modo anónimo) y navega a #inicio.
 */
async function onLogout() {
  state.user = null;
  // Fix 2: sin sesión no hay direcciones de entrega física.
  state.addresses = [];
  syncAuthUI();
  try {
    await refreshCart();
  } catch (error) {
    console.warn(`${TAG} refreshCart() tras logout falló.`, error);
  }
  syncCheckoutAddressUI();
  navigate('#inicio');
  showToast('Sesión cerrada. Tu carrito quedó guardado en el servidor.');
}

/* ══════════════════════════════════════════════════════════════════════════
   HERO · Vórtice ASCII
   ══════════════════════════════════════════════════════════════════════════ */

/** Primer producto de una categoría (para el tooltip del vórtice). */
function previewForCategory(key) {
  const catalogo = state.catalog || [];
  const categorias = key === 'Skins' ? ['Skins', 'Cuentas Demo'] : [key];
  const producto = catalogo.find((p) => categorias.includes(p.categoria));
  if (!producto) return null;
  const variante = first(producto.variantes) || producto;
  return {
    nombre: producto.nombre,
    precio: formatCRC(variante.precio != null ? variante.precio : producto.precio),
    plataforma: variante.plataforma || producto.plataforma || 'Steam',
    es_demo: Boolean(producto.es_demo),
    coverCanvas: coverNode(producto, 136, 183),
  };
}

/** Inicializa el vórtice ASCII de W2 con datos reales del catálogo. */
async function initAscii() {
  const canvas = byId('ascii-canvas');
  if (!canvas) return;
  try {
    const mod = await import('./ascii_vortex.js');
    if (!mod || typeof mod.initAsciiVortex !== 'function') throw new Error('initAsciiVortex no exportado');
    state.ascii = mod.initAsciiVortex(canvas, {
      reducedMotion: prefersReducedMotion(),
      getPreview: previewForCategory,
      onJump: (key) => {
        /* atajo de TIPO del Hero ASCII ([01] GAME KEYS, [02] GIFT CARDS,
           [03] SKINS & DEMO…): se resuelve a `tipo_producto_id` y se marca para
           que al entrar al catálogo quede seleccionado #f-type (NO #f-category). */
        state.intent = { reset: true, tipo: key };
        navigate('#pasillo', () => {
          const galeria = state.gallery;
          if (galeria && typeof galeria.goToCategory === 'function' && !galeria.goToCategory(key)) {
            showToast(`No encontramos portadas de ${key} en el pasillo.`);
          }
        });
      },
    });
  } catch (error) {
    console.error(`${TAG} No se pudo iniciar el vórtice ASCII (ascii_vortex.js). El resto de la tienda sigue funcionando.`, error);
    canvas.setAttribute('data-failed', 'true');
  }
}

/* ══════════════════════════════════════════════════════════════════════════
   PASILLO 3D · galería (carga diferida, tolerante a fallos)
   ══════════════════════════════════════════════════════════════════════════ */

/** Muestra el mensaje de respaldo si WebGL no está disponible. */
function showGalleryFallback() {
  const fallback = byId('gallery-fallback');
  if (fallback) fallback.hidden = false;
}

/** Crea la galería la primera vez que se visita #pasillo. */
async function ensureGallery() {
  if (state.gallery) return state.gallery;
  if (state.galleryState === 'loading' || state.galleryState === 'failed') return null;
  state.galleryState = 'loading';

  const host = byId('gallery-canvas-host');
  if (!host) {
    state.galleryState = 'failed';
    return null;
  }

  try {
    const productos = await ensureCatalog();
    const mod = await import('./three_gallery.js');
    if (!mod || typeof mod.initGallery !== 'function') throw new Error('initGallery no exportado');
    state.gallery = mod.initGallery(host, {
      products: productos,
      pillEl: byId('gallery-pill'),
      hintEl: byId('gal-hint'),
      reducedMotion: prefersReducedMotion(),
      onOpen: (product, rect) => handleGalleryOpen(product, rect),
      onFocusChange: (product) => {
        if (product) document.body.dataset.focus = 'true';
        else delete document.body.dataset.focus;
      },
    });
    state.galleryState = 'ready';
  } catch (error) {
    state.galleryState = 'failed';
    console.error(`${TAG} La galería 3D no pudo iniciarse (WebGL).`, error);
    showGalleryFallback();
    state.gallery = null;
  }
  return state.gallery;
}

/**
 * Segundo clic en una portada enfocada: crea el flyer, navega a la ficha y anima.
 * @param {object} product
 * @param {DOMRect|object|null} rect caja proyectada de la portada 3D en pantalla
 */
function handleGalleryOpen(product, rect) {
  if (!product || !product.id) return;
  state.pendingFlyer = {
    product,
    rect: rect && Number.isFinite(rect.left) ? { left: rect.left, top: rect.top, width: rect.width, height: rect.height } : null,
  };
  const target = `#ficha/${product.id}`;
  if (location.hash === target) renderFicha(product.id);
  else location.hash = target;
}

/* ══════════════════════════════════════════════════════════════════════════
   Vista LISTA · filtros + tarjetas
   ══════════════════════════════════════════════════════════════════════════ */

/**
 * Rellena los selects de filtros con las facetas REALES de SQL Server.
 *
 * Fix 1: Tipo (`#f-type`) y Categoría (`#f-category`) son campos distintos —
 * el valor de la opción es el ID real (`tipo_producto_id` / `categoria_id`).
 */
async function fillFilterOptions() {
  const selectTipo = byId('f-type');
  const selectCat = byId('f-category');
  const selectMarca = byId('f-brand');
  const selectPlat = byId('f-platform');
  const selectReg = byId('f-region');

  /**
   * Llena un select conservando la selección previa.
   * @param {HTMLSelectElement|null} select
   * @param {Array<{value:string,label:string}>} opciones
   * @param {string} etiquetaTodas texto de la opción "todas"
   */
  const llenar = (select, opciones, etiquetaTodas) => {
    if (!select) return;
    const actual = select.value;
    select.innerHTML = '';
    const todas = document.createElement('option');
    todas.value = '';
    todas.textContent = etiquetaTodas;
    select.appendChild(todas);
    for (const opcion of opciones) {
      const opt = document.createElement('option');
      opt.value = opcion.value;
      opt.textContent = opcion.label;
      select.appendChild(opt);
    }
    if (actual && opciones.some((o) => o.value === actual)) select.value = actual;
  };

  /** Convierte facetas `[{ id, nombre }]` en `[{ value, label }]`. */
  const opcionesDe = (lista, campoId) =>
    (Array.isArray(lista) ? lista : [])
      .map((item) => {
        if (item == null) return null;
        if (typeof item === 'string') return { value: item, label: item };
        const label = String(item.nombre ?? item.codigo ?? '').trim();
        const id = item[campoId] ?? item.id;
        if (!label) return null;
        return { value: id == null ? label : String(id), label };
      })
      .filter(Boolean);

  /** Convierte una lista de nombres sueltos en `[{ value, label }]`. */
  const opcionesDeNombres = (lista) =>
    (Array.isArray(lista) ? lista : [])
      .map((n) => (typeof n === 'string' ? n : n?.nombre ?? ''))
      .filter(Boolean)
      .map((n) => ({ value: n, label: n }));

  try {
    state.facets = await fetchFacets();
  } catch (error) {
    console.error(`${TAG} fetchFacets() falló; se usan facetas locales.`, error);
    state.facets = null;
  }
  const facetas = state.facets || {};

  /* ── Tipo: filas reales de dbo.TipoProducto (value = tipo_producto_id) ── */
  const tiposEstructurados = opcionesDe(facetas.tipos, 'tipo_producto_id');
  // fallback mock/offline: nombres de CATEGORIES cuando no hay IDs reales
  llenar(selectTipo, tiposEstructurados.length ? tiposEstructurados : opcionesDeNombres(CATEGORIES), 'Todos');

  /* ── Categoría: las 10 filas reales de dbo.Categoria (value = categoria_id) ── */
  const categoriasEstructuradas = opcionesDe(facetas.categorias, 'categoria_id');
  llenar(
    selectCat,
    categoriasEstructuradas.length
      ? categoriasEstructuradas
      : opcionesDeNombres(facetas.categoriasNombres || facetas.categorias || []),
    'Todas',
  );

  /* ── Marca, plataforma y región desde facetas reales ── */
  llenar(selectMarca, opcionesDeNombres(facetas.marcas), 'Todas');
  llenar(
    selectPlat,
    opcionesDeNombres(facetas.plataformas && facetas.plataformas.length ? facetas.plataformas : PLATFORMS),
    'Todas',
  );
  llenar(selectReg, opcionesDeNombres(facetas.regiones && facetas.regiones.length ? facetas.regiones : REGIONS), 'Todas');

  const min = byId('f-price-min');
  const max = byId('f-price-max');
  if (min && facetas.precioMin) min.placeholder = `Mín ${facetas.precioMin}`;
  if (max && facetas.precioMax) max.placeholder = `Máx ${facetas.precioMax}`;

  // Si había un tipo pendiente (atajo del hero), ahora que existen las opciones
  // se selecciona su `tipo_producto_id` real.
  if (state.pendingTipo) await aplicarTipoPendiente();
}

/**
 * Lee el estado actual de los filtros del DOM.
 *
 * Fix 1: `#f-type` se envía como `tipo_producto_id` cuando el valor es numérico
 * (IDs reales de SQL Server) o como `tipo_producto` cuando es texto (fallback
 * mock). `#f-category` se envía como `categoria_id` (numérico) o `categoria`
 * (texto). Nunca se manda un nombre de TipoProducto como `categoria`.
 */
function readFilters() {
  const val = (id) => {
    const el = byId(id);
    return el ? el.value : '';
  };
  const tipoValor = String(val('f-type') || '').trim();
  const categoriaValor = String(val('f-category') || '').trim();
  const esId = (v) => /^\d+$/.test(v) && Number(v) > 0;

  return {
    q: String(val('f-q') || '').trim(),
    ...(esId(tipoValor) ? { tipo_producto_id: Number(tipoValor) } : tipoValor ? { tipo_producto: tipoValor } : {}),
    ...(esId(categoriaValor)
      ? { categoria_id: Number(categoriaValor) }
      : categoriaValor
        ? { categoria: categoriaValor }
        : {}),
    marca: val('f-brand'),
    plataforma: val('f-platform'),
    region: val('f-region'),
    precioMin: val('f-price-min'),
    precioMax: val('f-price-max'),
    soloOfertas: parseHash().name === 'ofertas',
  };
}

/** Programa un render de la lista con debounce de 200 ms. */
function scheduleListRender() {
  clearTimeout(state.listTimer);
  state.listTimer = setTimeout(() => {
    renderList();
  }, 200);
}

/** Texto de conteo de resultados. */
function countLabel(n) {
  if (n === 0) return 'Sin resultados con estos filtros';
  if (n === 1) return '1 producto encontrado';
  return `${n} productos encontrados`;
}

/** Construye una tarjeta (article.card) para la grilla o los relacionados. */
function buildCard(product, { compact = false } = {}) {
  const card = document.createElement('article');
  card.className = 'card';
  card.tabIndex = 0;
  card.setAttribute('role', 'link');
  card.setAttribute('aria-label', `Ver la ficha de ${product.nombre}`);
  card.dataset.id = product.id;

  const variante = first(product.variantes) || product;
  const plataforma = product.plataforma || variante.plataforma || '';
  const region = product.region || variante.region || '';
  const stock = Number.isFinite(product.stock) ? product.stock : Number(variante.stock) || 0;
  const precio = Number.isFinite(variante.precio) ? variante.precio : product.precio;

  /* portada 3:4 */
  const cover = document.createElement('div');
  cover.className = 'card-cover';
  cover.appendChild(coverNode(product, compact ? 300 : 420, compact ? 400 : 560));

  /* badges */
  const badges = document.createElement('div');
  badges.className = 'card-badges';
  const badgeTipo = document.createElement('span');
  badgeTipo.className = 'badge';
  badgeTipo.textContent = product.tipo || product.categoria || '';
  badges.appendChild(badgeTipo);
  if (plataforma || region) {
    const badgeVar = document.createElement('span');
    badgeVar.className = 'badge';
    badgeVar.textContent = [plataforma, region].filter(Boolean).join(' · ');
    badges.appendChild(badgeVar);
  }
  if (product.es_demo) {
    const badgeDemo = document.createElement('span');
    badgeDemo.className = 'badge-demo';
    badgeDemo.textContent = 'DEMO · ENTREGA SIMULADA';
    badges.appendChild(badgeDemo);
  }
  if (product.en_oferta && product.descuento_pct) {
    const badgeDesc = document.createElement('span');
    badgeDesc.className = 'badge-signal';
    badgeDesc.textContent = `−${product.descuento_pct}%`;
    badges.appendChild(badgeDesc);
  }
  cover.appendChild(badges);

  /* textos */
  const title = document.createElement('h3');
  title.className = 'card-title';
  title.textContent = product.nombre;

  const brand = document.createElement('p');
  brand.className = 'card-brand';
  brand.textContent = product.marca || '';

  const meta = document.createElement('p');
  meta.className = 'card-meta';
  meta.textContent = product.categoria || '';

  const stockEl = document.createElement('p');
  stockEl.className = 'card-stock';
  if (stock <= 0) {
    stockEl.textContent = 'Sin unidades';
    stockEl.classList.add('is-low');
  } else if (stock <= 3) {
    stockEl.textContent = `Últimas ${stock} unidades`;
    stockEl.classList.add('is-low');
  } else {
    stockEl.textContent = `En stock: ${stock} unidades`;
  }

  const rating = document.createElement('p');
  rating.className = 'card-rating';
  rating.textContent = `★ ${Number(product.rating || 0).toFixed(1)} · ${product.resenas_count || 0} reseñas`;

  const priceRow = document.createElement('p');
  priceRow.className = 'card-price';
  priceRow.appendChild(document.createTextNode(formatCRC(precio)));
  if (product.precio_anterior) {
    const old = document.createElement('s');
    old.className = 'card-price-old';
    old.textContent = formatCRC(product.precio_anterior);
    priceRow.appendChild(old);
  }

  card.append(cover, title, brand, meta, stockEl, rating, priceRow);

  const abrir = () => {
    navigate(`#ficha/${product.id}`);
  };
  card.addEventListener('click', (e) => {
    /* si el usuario clickeó un enlace interno, respetarlo */
    if (e.target instanceof Element && e.target.closest('a')) return;
    abrir();
  });
  card.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' || e.key === ' ') {
      e.preventDefault();
      abrir();
    }
  });

  return card;
}

/** Renderiza la grilla de la vista lista con los filtros actuales. */
async function renderList() {
  const grid = byId('list-grid');
  const count = byId('list-count');
  const vacio = {
    q: '',
    marca: '',
    plataforma: '',
    region: '',
    precioMin: '',
    precioMax: '',
    soloOfertas: false,
  };
  const filtros = grid ? readFilters() : vacio;

  const token = ++state.listToken;
  if (grid) grid.setAttribute('aria-busy', 'true');

  let productos = [];
  try {
    productos = await fetchCatalog(filtros);
  } catch (error) {
    console.error(`${TAG} fetchCatalog(${JSON.stringify(filtros)}) falló.`, error);
    setText(count, 'No pudimos consultar el catálogo');
    if (grid) {
      grid.innerHTML = '';
      grid.removeAttribute('aria-busy');
    }
    return;
  }
  if (token !== state.listToken) return; // llegó tarde: hay un render más nuevo

  if (count) {
    const total = (state.catalog || []).length;
    const soloOfertas = filtros.soloOfertas;
    setText(
      count,
      total && !Object.values(filtros).some((v) => v !== '' && v !== false && v !== undefined)
        ? `${countLabel(productos.length)} · ${soloOfertas ? 'solo ofertas' : 'catálogo completo'}`
        : countLabel(productos.length),
    );
  }

  if (!grid) return;
  grid.innerHTML = '';
  grid.removeAttribute('aria-busy');
  if (productos.length === 0) {
    const p = document.createElement('p');
    p.className = 'list-empty';
    p.textContent = 'No hay productos que coincidan. Probá limpiar los filtros.';
    grid.appendChild(p);
    return;
  }
  const frag = document.createDocumentFragment();
  for (const producto of productos) frag.appendChild(buildCard(producto));
  grid.appendChild(frag);
}

/* ══════════════════════════════════════════════════════════════════════════
   FICHA DE PRODUCTO
   ══════════════════════════════════════════════════════════════════════════ */

/** Texto del badge de stock según unidades reales. */
function stockLabel(stock) {
  const n = Number(stock) || 0;
  if (n <= 0) return { texto: 'Agotado · sin unidades', low: true };
  if (n <= 3) return { texto: `Últimas ${n} unidades`, low: true };
  return { texto: `En stock: ${n} unidades`, low: false };
}

/** Devuelve la variante que corresponde a la selección de chips. */
function variantFor(producto, seleccion) {
  if (!producto || !Array.isArray(producto.variantes)) return null;
  return (
    producto.variantes.find((v) => v.plataforma === seleccion.plataforma && v.region === seleccion.region) ||
    first(producto.variantes)
  );
}

/** Construye un grupo de chips: label + botones. */
function chipGroup(label, opciones, { onPick, isOn, isDisabled }) {
  const grupo = document.createElement('div');
  grupo.className = 'chip-group';
  const lab = document.createElement('span');
  lab.className = 'chip-label';
  lab.textContent = label;
  grupo.appendChild(lab);

  for (const opcion of opciones) {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'chip';
    btn.textContent = opcion.label;
    btn.dataset.value = opcion.value;
    const on = isOn(opcion.value);
    if (on) {
      btn.classList.add('is-on');
      btn.setAttribute('aria-pressed', 'true');
    }
    const off = isDisabled(opcion.value);
    if (off) {
      btn.disabled = true;
      btn.setAttribute('aria-disabled', 'true');
    }
    btn.addEventListener('click', () => {
      if (btn.disabled) return;
      onPick(opcion.value);
    });
    grupo.appendChild(btn);
  }
  return grupo;
}

/** Render de los 4 grupos de chips: Plataforma, Región, Tipo y Entrega. */
function renderOptions(producto) {
  const host = byId('page-options');
  if (!host) return;
  host.innerHTML = '';

  const seleccion = state.selection;
  const variantes = Array.isArray(producto.variantes) ? producto.variantes : [];

  const reRender = () => renderOptions(producto);

  /* Plataforma: deshabilitada solo si NINGUNA variante usa esa plataforma.
     Si la combinación plataforma+región no existe, al elegirla se ajusta la región
     a la primera disponible de esa plataforma (así PSN·LATAM sigue siendo alcanzable). */
  host.appendChild(
    chipGroup(
      'Plataforma',
      PLATFORMS.map((p) => ({ value: p, label: p })),
      {
        isOn: (v) => v === seleccion.plataforma,
        isDisabled: (v) => !variantes.some((x) => x.plataforma === v),
        onPick: (v) => {
          seleccion.plataforma = v;
          const mismaRegion = variantes.find((x) => x.plataforma === v && x.region === seleccion.region);
          const cualquiera = mismaRegion || variantes.find((x) => x.plataforma === v);
          if (cualquiera) seleccion.region = cualquiera.region;
          applyVariantSelection(producto);
          reRender();
        },
      },
    ),
  );

  /* Región: mismo criterio. Si no hay variante de la región para la plataforma
     activa, se elige esa región en la primera plataforma que la ofrezca. */
  host.appendChild(
    chipGroup('Región', REGIONS.map((r) => ({ value: r, label: r })), {
      isOn: (v) => v === seleccion.region,
      isDisabled: (v) => !variantes.some((x) => x.region === v),
      onPick: (v) => {
        seleccion.region = v;
        const mismaPlataforma = variantes.find((x) => x.region === v && x.plataforma === seleccion.plataforma);
        const cualquiera = mismaPlataforma || variantes.find((x) => x.region === v);
        if (cualquiera) seleccion.plataforma = cualquiera.plataforma;
        applyVariantSelection(producto);
        reRender();
      },
    }),
  );

  /* Tipo: solo el del producto activo habilitado */
  const tipos = TIPOS.includes(producto.tipo) ? TIPOS : [...TIPOS, producto.tipo].filter(Boolean);
  host.appendChild(
    chipGroup(
      'Tipo',
      tipos.map((t) => ({ value: t, label: t })),
      {
        isOn: (v) => v === (producto.tipo || seleccion.tipo),
        isDisabled: (v) => v !== producto.tipo,
        onPick: () => {},
      },
    ),
  );

  /* Entrega: Digital ₡0 o tarjeta física simulada (tarifa según zona del carrito) */
  host.appendChild(
    chipGroup(
      'Entrega',
      [
        { value: 'DIGITAL', label: 'Digital (₡0)' },
        { value: 'FISICA', label: 'Tarjeta Física Simulada (Tarifa por zona)' },
      ],
      {
        isOn: (v) => v === seleccion.entrega,
        isDisabled: () => false,
        onPick: (v) => {
          seleccion.entrega = v;
          renderOptions(producto);
          setMsg(
            byId('page-msg'),
            v === 'FISICA'
              ? 'Tarjeta física simulada: la tarifa se calcula según la zona de entrega elegida en el carrito.'
              : 'Entrega digital: código reservado al confirmar y revelado al pasar a Enviado.',
            'ok',
          );
        },
      },
    ),
  );
}

/** Sincroniza sku, precio, stock y stepper con la variante elegida. */
function applyVariantSelection(producto) {
  const variante = variantFor(producto, state.selection);
  if (!variante) return;

  setText(byId('page-price'), formatCRC(variante.precio));

  const stock = stockLabel(variante.stock);
  const stockEl = byId('page-stock');
  if (stockEl) {
    stockEl.textContent = stock.texto;
    stockEl.classList.toggle('is-low', stock.low);
  }

  /* badges dependen de la variante activa */
  const badges = byId('page-badges');
  if (badges) {
    badges.innerHTML = '';
    const mk = (clase, texto) => {
      const span = document.createElement('span');
      span.className = clase;
      span.textContent = texto;
      badges.appendChild(span);
    };
    mk('badge', producto.categoria || '');
    mk('badge', producto.tipo || '');
    mk('badge', `${variante.plataforma} · ${variante.region}`);
    mk('badge', variante.sku);
    if (producto.es_demo) mk('badge-demo', 'DEMO · ENTREGA SIMULADA');
  }

  /* stepper topeado al stock de la variante activa */
  const max = Math.max(0, Number(variante.stock) || 0);
  state.qty = max === 0 ? 1 : Math.min(Math.max(1, state.qty), max);
  updateStepper(max);

  const old = byId('page-price-old');
  const desc = byId('page-discount');
  if (producto.en_oferta && producto.precio_anterior) {
    setText(old, formatCRC(producto.precio_anterior));
    setText(desc, producto.descuento_pct ? `−${producto.descuento_pct}%` : 'OFERTA');
  } else {
    setText(old, '');
    setText(desc, '');
  }
}

/** Refresca el control de cantidad y el estado del botón de compra. */
function updateStepper(max, maxOverride) {
  const limite = Number.isFinite(maxOverride) ? maxOverride : max;
  const valor = byId('qty-value');
  setText(valor, String(state.qty));

  const menos = byId('qty-minus');
  const mas = byId('qty-plus');
  const agregar = byId('btn-add');
  const sinStock = !(limite > 0);

  if (menos) menos.disabled = sinStock || state.qty <= 1;
  if (mas) mas.disabled = sinStock || state.qty >= limite;
  if (agregar) {
    agregar.disabled = sinStock;
    agregar.setAttribute('aria-disabled', sinStock ? 'true' : 'false');
  }
}

/** Pinta los 4 acordeones de la ficha. */
function renderAccordions(producto, variante) {
  const host = byId('page-accordions');
  if (!host) return;
  host.innerHTML = '';

  const demoNota = producto.es_demo
    ? ' Este artículo es una DEMO: la entrega es simulada y no otorga acceso a servicios externos.'
    : '';

  const bloques = [
    {
      titulo: 'Activación y Requisitos',
      lineas: [
        producto.requisitos || 'Requisitos no especificados.',
        `Plataforma de este SKU: ${variante.plataforma} · Región ${variante.region}.`,
        `SKU ${variante.sku}. La activación se realiza en la plataforma correspondiente con tu cuenta VÓRTEX.${demoNota}`,
      ],
    },
    {
      titulo: 'Reserva y Entrega de Claves',
      lineas: [
        'Al confirmar el pedido el código se RESERVA y el stock se descuenta en el servidor.',
        'El código se revela en tu biblioteca únicamente cuando el pedido pasa al estado Enviado.',
        'Entrega digital inmediata tras confirmación y envío. No se envía nada por correo postal.',
      ],
    },
    {
      titulo: 'Política de Cancelación',
      lineas: [
        'Podés cancelar el pedido antes de que pase a Enviado, sin penalidad.',
        'La cancelación devuelve el stock reservado una única vez (reintegro único, no acumulable).',
        'Una vez revelado el código no se aceptan cancelaciones: la clave ya es de tu propiedad.',
      ],
    },
    {
      titulo: 'Reseñas de Clientes (1–5 estrellas)',
      lineas: [
        'Solo pueden reseñar clientes con compra confirmada del producto (compradores verificados).',
        'Cada cliente puede publicar una única reseña por producto; puede editarla pero no duplicarla.',
        'Las estrellas van de 1 a 5; el promedio de la ficha se recalcula con las reseñas vigentes.',
        ...(producto.resenas || []).slice(0, 3).map(
          (r) => `${'★'.repeat(Math.max(1, Math.min(5, r.estrellas)))} ${r.autor} · ${r.fecha}: “${r.comentario}”`,
        ),
      ],
    },
  ];

  for (const bloque of bloques) {
    const wrap = document.createElement('div');
    wrap.className = 'accordion';

    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'acc-head';
    btn.setAttribute('aria-expanded', 'false');
    btn.textContent = bloque.titulo;

    const panel = document.createElement('div');
    panel.className = 'acc-panel';
    panel.hidden = false;
    const inner = document.createElement('div');
    const ul = document.createElement('ul');
    for (const linea of bloque.lineas) {
      const li = document.createElement('li');
      li.textContent = linea;
      ul.appendChild(li);
    }
    inner.appendChild(ul);
    panel.appendChild(inner);

    btn.addEventListener('click', () => {
      const abierto = btn.getAttribute('aria-expanded') === 'true';
      btn.setAttribute('aria-expanded', abierto ? 'false' : 'true');
      wrap.classList.toggle('is-open', !abierto);
    });

    wrap.append(btn, panel);
    host.appendChild(wrap);
  }
}

/** Pinta los 4 relacionados en la banda inferior. */
function renderRelated(producto) {
  const grid = byId('page-related-grid');
  if (!grid) return;
  grid.innerHTML = '';
  const relacionados = Array.isArray(producto.relacionados) ? producto.relacionados.slice(0, 4) : [];
  if (relacionados.length === 0) return;
  const frag = document.createDocumentFragment();
  for (const p of relacionados) frag.appendChild(buildCard(p, { compact: true }));
  grid.appendChild(frag);
}

/** Revela la columna derecha y la banda de relacionados (500 ms; 0 con reduced motion). */
function revealPage(gen) {
  const delay = prefersReducedMotion() ? 0 : 500;
  setTimeout(() => {
    if (gen !== state.pageToken) return;
    qsa('#page .page-reveal, #page .page-right, #page .page-related').forEach((el) => el.classList.add('is-visible'));
  }, delay);
}

/**
 * Crea el flyer y lo anima desde la portada 3D hasta la caja de #page-cover.
 * WAAPI 300 ms con cubic-bezier(.25,.75,.25,1); 0 ms con reduced motion.
 */
async function runFlyer(pending, producto) {
  const destino = byId('page-cover');
  if (!destino) return;
  if (prefersReducedMotion()) return; // 0 ms: sin flyer
  const from = pending.rect;
  const toRect = destino.getBoundingClientRect();
  if (!from || !from.width || !from.height || !toRect.width) return;

  const padding = destino.clientWidth ? Math.max(0, (destino.offsetWidth - destino.clientWidth) / 2) : 0;
  const destinoBox = {
    left: toRect.left + padding,
    top: toRect.top + padding,
    width: Math.max(1, toRect.width - padding * 2),
    height: Math.max(1, toRect.height - padding * 2),
  };

  const flyer = document.createElement('div');
  flyer.className = 'flyer';
  flyer.setAttribute('aria-hidden', 'true');
  flyer.style.left = `${from.left}px`;
  flyer.style.top = `${from.top}px`;
  flyer.style.width = `${from.width}px`;
  flyer.style.height = `${from.height}px`;
  flyer.appendChild(coverNode(producto, 420, 560));
  document.body.appendChild(flyer);

  const frames = [
    { left: `${from.left}px`, top: `${from.top}px`, width: `${from.width}px`, height: `${from.height}px`, opacity: 1 },
    {
      left: `${destinoBox.left}px`,
      top: `${destinoBox.top}px`,
      width: `${destinoBox.width}px`,
      height: `${destinoBox.height}px`,
      opacity: 1,
    },
  ];

  try {
    const anim = flyer.animate(frames, {
      duration: 300,
      easing: 'cubic-bezier(.25,.75,.25,1)',
      fill: 'forwards',
    });
    await anim.finished.catch(() => {});
  } catch (error) {
    console.warn(`${TAG} WAAPI no disponible para el flyer; se omite la animación.`, error);
  } finally {
    flyer.remove();
  }
}

/** Render completo de la ficha de producto. */
async function renderFicha(id) {
  const gen = ++state.pageToken;
  const productoId = String(id || '').trim();

  /* estado de revelado: se oculta antes de repintar */
  qsa('#page .page-reveal, #page .page-right, #page .page-related').forEach((el) => el.classList.remove('is-visible'));

  if (!productoId) {
    showToast('Ficha no encontrada. Volviendo al catálogo.');
    navigate('#catalogo');
    return;
  }

  let producto;
  try {
    producto = await fetchProductDetail(productoId);
  } catch (error) {
    console.error(`${TAG} fetchProductDetail("${productoId}") falló.`, error);
    showToast('No encontramos ese producto. Volviendo al catálogo.');
    navigate('#catalogo');
    return;
  }
  if (gen !== state.pageToken) return;

  state.product = producto;
  const variante = first(producto.variantes) || producto;
  state.selection = {
    plataforma: variante.plataforma || 'Steam',
    region: variante.region || 'GLOBAL',
    tipo: producto.tipo,
    entrega: 'DIGITAL',
  };
  state.qty = 1;

  /* ── columna izquierda ── */
  const coverHost = byId('page-cover');
  if (coverHost) {
    coverHost.innerHTML = '';
    coverHost.appendChild(coverNode(producto, 680, 915));
  }

  const stockEl = byId('page-stock');
  if (stockEl) {
    const stock = stockLabel(variante.stock);
    stockEl.textContent = stock.texto;
    stockEl.classList.toggle('is-low', stock.low);
  }

  setText(byId('page-rating'), `★ ${Number(producto.rating || 0).toFixed(1)} · ${producto.resenas_count || 0} reseñas`);

  /* ── columna derecha ── */
  setText(byId('page-title'), producto.nombre);
  setText(byId('page-brand'), producto.marca || '');
  setText(byId('page-desc'), producto.descripcion || '');

  applyVariantSelection(producto);
  renderOptions(producto);
  renderAccordions(producto, variante);
  renderRelated(producto);

  setMsg(byId('page-msg'), '', 'ok');
  updateStepper(Math.max(0, Number(variante.stock) || 0));

  /* ── flyer (si venimos de la galería) ── */
  const pending = state.pendingFlyer;
  state.pendingFlyer = null;
  if (pending && pending.product && pending.product.id === producto.id) {
    await runFlyer(pending, producto);
    if (gen !== state.pageToken) return;
  }

  revealPage(gen);
}

/* ══════════════════════════════════════════════════════════════════════════
   DRAWER DE CARRITO
   ══════════════════════════════════════════════════════════════════════════ */

/** Abre/cierra el drawer y su scrim (convención .is-open de W1). */
function setDrawer(open) {
  const drawer = byId('cart-drawer');
  const scrim = byId('drawer-scrim');
  if (drawer) {
    drawer.classList.toggle('is-open', open);
    drawer.setAttribute('aria-hidden', open ? 'false' : 'true');
  }
  if (scrim) scrim.classList.toggle('is-open', open);
  if (open) {
    refreshCart();
    // Fix 2: al abrir el drawer se sincroniza el bloque de dirección física.
    syncCheckoutAddressUI();
    const close = byId('cart-close');
    if (close) setTimeout(() => close.focus({ preventScroll: true }), 120);
  }
}

/** @returns {boolean} true si el drawer está abierto. */
function drawerOpen() {
  const drawer = byId('cart-drawer');
  return Boolean(drawer && drawer.classList.contains('is-open'));
}

/** Actualiza #cart-badge con el total de unidades. */
function renderCartBadge(cart) {
  const badge = byId('cart-badge');
  if (!badge) return;
  const total = (cart && Array.isArray(cart.lineas) ? cart.lineas : []).reduce((s, l) => s + (Number(l.cantidad) || 0), 0);
  badge.textContent = String(total);
  badge.classList.toggle('is-empty', total === 0);
}

/** Busca el producto de una línea del carrito (para la miniatura). */
function productForLine(linea) {
  const catalogo = state.catalog || [];
  return catalogo.find((p) => p.id === linea.productId) || null;
}

/** Construye una línea del carrito (li.cart-line). */
function buildCartLine(linea) {
  const li = document.createElement('li');
  li.className = 'cart-line';
  li.dataset.sku = linea.sku;

  const thumb = document.createElement('div');
  thumb.className = 'cart-thumb';
  const producto = productForLine(linea);
  if (producto) thumb.appendChild(coverNode(producto, 112, 149));

  const info = document.createElement('div');
  info.className = 'cart-info';
  const nombre = document.createElement('strong');
  nombre.textContent = linea.nombre;
  const meta = document.createElement('small');
  meta.className = 'cart-meta';
  meta.textContent = [linea.plataforma, linea.region, formatCRC(linea.precio_unit)].filter(Boolean).join(' · ');
  const sku = document.createElement('small');
  sku.textContent = linea.sku;
  info.append(nombre, meta, sku);
  if (linea.es_demo) {
    const demo = document.createElement('small');
    demo.className = 'cart-demo';
    demo.textContent = 'DEMO · ENTREGA SIMULADA';
    info.appendChild(demo);
  }

  /* stepper de la línea, topeado al stock real */
  const stepper = document.createElement('div');
  stepper.className = 'stepper';
  const menos = document.createElement('button');
  menos.type = 'button';
  menos.textContent = '−';
  menos.setAttribute('aria-label', `Restar una unidad de ${linea.nombre}`);
  menos.disabled = linea.cantidad <= 1;
  const out = document.createElement('output');
  out.textContent = String(linea.cantidad);
  out.setAttribute('aria-live', 'polite');
  const mas = document.createElement('button');
  mas.type = 'button';
  mas.textContent = '+';
  mas.setAttribute('aria-label', `Sumar una unidad de ${linea.nombre}`);
  mas.disabled = linea.cantidad >= (Number(linea.stock) || 0);

  const cambiar = async (delta) => {
    const nueva = linea.cantidad + delta;
    try {
      if (nueva <= 0) state.cart = await removeFromCart(linea.sku);
      else state.cart = await updateCartLine(linea.sku, nueva);
      renderCart();
      renderCartBadge(state.cart);
    } catch (error) {
      console.warn(`${TAG} updateCartLine(${linea.sku}, ${nueva}) rechazado.`, error);
      setMsg(byId('checkout-msg'), error.message || 'No pudimos actualizar la cantidad.', 'error');
    }
  };

  menos.addEventListener('click', () => cambiar(-1));
  mas.addEventListener('click', () => cambiar(1));
  stepper.append(menos, out, mas);

  const quitar = document.createElement('button');
  quitar.type = 'button';
  quitar.className = 'cart-remove';
  quitar.textContent = '✕';
  quitar.setAttribute('aria-label', `Quitar ${linea.nombre} del carrito`);
  quitar.addEventListener('click', async () => {
    try {
      state.cart = await removeFromCart(linea.sku);
      renderCart();
      renderCartBadge(state.cart);
      setMsg(byId('checkout-msg'), `${linea.nombre} salió del carrito.`, 'ok');
    } catch (error) {
      console.error(`${TAG} removeFromCart(${linea.sku}) falló.`, error);
      setMsg(byId('checkout-msg'), 'No pudimos quitar ese artículo.', 'error');
    }
  });

  li.append(thumb, info, stepper, quitar);
  return li;
}

/** Pinta el drawer completo con el carrito actual. */
function renderCart() {
  const cart = state.cart || { lineas: [], subtotal: 0, descuento: 0, envio: 0, total: 0, promo: null, zona: 'DIGITAL' };
  renderCartBadge(cart);

  const lista = byId('cart-lines');
  if (lista) {
    lista.innerHTML = '';
    if (!cart.lineas.length) {
      const vacio = document.createElement('li');
      vacio.className = 'cart-empty';
      vacio.textContent = 'Tu carrito está vacío. Entrá al pasillo o al catálogo para elegir una clave.';
      lista.appendChild(vacio);
    } else {
      const frag = document.createDocumentFragment();
      for (const linea of cart.lineas) frag.appendChild(buildCartLine(linea));
      lista.appendChild(frag);
    }
  }

  setText(byId('sum-subtotal'), formatCRC(cart.subtotal || 0));
  setText(byId('sum-discount'), cart.descuento ? `−${formatCRC(cart.descuento)}` : formatCRC(0));
  setText(byId('sum-shipping'), cart.envio ? formatCRC(cart.envio) : '₡0');
  setText(byId('sum-total'), formatCRC(Math.max(0, cart.total || 0)));

  const zona = byId('ship-zone');
  if (zona && cart.zona) zona.value = cart.zona;

  const promoMsg = byId('promo-msg');
  if (cart.promo) setMsg(promoMsg, `Promo ${cart.promo.code} aplicada (${cart.promo.label}). No combinable con otros códigos.`, 'ok');
  else if (promoMsg && promoMsg.classList.contains('is-ok') && promoMsg.textContent) setMsg(promoMsg, '', 'ok');

  const checkout = byId('btn-checkout');
  if (checkout) {
    checkout.disabled = !cart.lineas.length;
    checkout.setAttribute('aria-disabled', cart.lineas.length ? 'false' : 'true');
  }

  // Fix 2: el bloque de dirección depende de la zona y de la sesión.
  syncCheckoutAddressUI();
}

/** Llena #ship-zone con las zonas reales del backend mock. */
async function fillShippingZones() {
  const select = byId('ship-zone');
  if (!select) return;
  try {
    const zonas = await fetchShippingZones();
    state.zones = Array.isArray(zonas) ? zonas : [];
    select.innerHTML = '';
    for (const z of zonas) {
      const opt = document.createElement('option');
      opt.value = z.id;
      opt.textContent = z.nombre;
      select.appendChild(opt);
    }
    if (state.cart && state.cart.zona) select.value = state.cart.zona;
  } catch (error) {
    console.error(`${TAG} fetchShippingZones() falló.`, error);
    state.zones = [];
  }
}

/* ── Fix 2 · Dirección de entrega física en el drawer ────────────────────── */

/**
 * Devuelve la zona seleccionada en `#ship-zone` (o la del carrito) junto con su
 * fila real de `sp_listar_zonas_envio`.
 * @returns {{codigo:string, fila:object|null, esFisica:boolean}}
 */
function zonaSeleccionada() {
  const select = byId('ship-zone');
  const valor = String((select && select.value) || state.cart?.zona || 'DIGITAL');
  const zonas = Array.isArray(state.zones) ? state.zones : [];
  const fila = zonas.find((z) => String(z.id) === valor) || null;
  const codigo = String(fila?.id ?? valor).toUpperCase();
  // Física = no es DIGITAL y tiene tarifa > 0; o el código no es DIGITAL/1.
  const esFisica =
    fila != null
      ? codigo !== 'DIGITAL' && Number(fila.tarifa) > 0
      : codigo !== 'DIGITAL' && codigo !== '1' && codigo !== '';
  return { codigo, fila, esFisica };
}

/**
 * Sincroniza el bloque de dirección de entrega física del drawer:
 *  · zona digital (o sin sesión en modo mock) → oculta `#checkout-addr-wrap`.
 *  · zona física con sesión → muestra el bloque y carga las direcciones activas.
 *  · con direcciones → muestra `#checkout-direccion` y preselecciona la principal.
 *  · sin direcciones → muestra `#checkout-addr-empty` con el enlace a `#cuenta`.
 *
 * @param {{force?: boolean}} [opts] `force` recarga las direcciones del backend
 */
async function syncCheckoutAddressUI({ force = false } = {}) {
  const wrap = byId('checkout-addr-wrap');
  const selectDir = byId('checkout-direccion');
  const vacio = byId('checkout-addr-empty');
  if (!wrap && !selectDir) return;

  const { esFisica } = zonaSeleccionada();
  // En modo mock la sesión es el login demo; en modo API, la cookie/JWT.
  const haySesion = Boolean(state.user);

  // Zona digital, o sin sesión → no hay dirección de entrega que elegir.
  if (!esFisica || !haySesion) {
    if (wrap) wrap.hidden = true;
    return;
  }
  if (wrap) wrap.hidden = false;

  // Carga perezosa de las direcciones activas del cliente (una vez por sesión
  // y cada vez que se fuerza tras un login o una zona física).
  if (force || !Array.isArray(state.addresses) || state.addresses.length === 0) {
    try {
      const lista = await fetchAddresses();
      state.addresses = (Array.isArray(lista) ? lista : []).filter((d) => d && d.activo !== false);
    } catch (error) {
      console.warn(`${TAG} fetchAddresses() falló; no se pueden listar direcciones.`, error);
      state.addresses = Array.isArray(state.addresses) ? state.addresses : [];
    }
  }
  const activas = Array.isArray(state.addresses) ? state.addresses.filter((d) => d && d.activo !== false) : [];

  if (activas.length === 0) {
    if (selectDir) {
      selectDir.innerHTML = '';
      selectDir.hidden = true;
    }
    if (vacio) vacio.hidden = false;
    const enlace = byId('checkout-addr-link');
    if (enlace && !enlace.dataset.bound) {
      enlace.dataset.bound = 'true';
      enlace.addEventListener('click', (e) => {
        e.preventDefault();
        setDrawer(false);
        navigate('#cuenta');
      });
    }
    return;
  }

  if (selectDir) {
    const previo = selectDir.value;
    selectDir.innerHTML = '';
    for (const d of activas) {
      const opt = document.createElement('option');
      opt.value = String(d.direccion_id ?? d.id);
      const etiqueta = d.etiqueta || 'Dirección';
      const zona = [d.provincia, d.canton].filter(Boolean).join(', ');
      opt.textContent = zona ? `${etiqueta} · ${zona}` : etiqueta;
      if (d.es_principal) opt.textContent += ' (Principal)';
      selectDir.appendChild(opt);
    }
    // Preselección: la principal, o la primera activa; respeta una elección previa.
    const principal = activas.find((d) => d.es_principal === true) || activas[0];
    const valores = activas.map((d) => String(d.direccion_id ?? d.id));
    selectDir.value = previo && valores.includes(previo) ? previo : String(principal.direccion_id ?? principal.id);
    selectDir.hidden = false;
  }
  if (vacio) vacio.hidden = true;
}

/* ══════════════════════════════════════════════════════════════════════════
   Handlers estáticos (nav, hero, toggles, teclado, drawer, ficha)
   ══════════════════════════════════════════════════════════════════════════ */

/** Marca los toggles .view-toggle según la vista activa. */
function markViewToggle(vista) {
  qsa('.view-toggle button[data-view]').forEach((btn) => {
    const on = btn.dataset.view === vista;
    btn.classList.toggle('is-on', on);
    if (on) btn.setAttribute('aria-pressed', 'true');
    else btn.removeAttribute('aria-pressed');
  });
}

/** Registra todos los listeners de UI una sola vez. */
function bindStaticHandlers() {
  /* ── Hero: CTAs y categorías ── */
  const irPasillo = () => navigate('#pasillo');
  const irCatalogo = (intent = null) => {
    state.intent = intent;
    if (parseHash().name === 'catalogo') {
      applyIntent();
      renderList();
    } else {
      navigate('#catalogo');
    }
  };

  ['cta-gallery', 'cta-3d'].forEach((id) => {
    const btn = byId(id);
    if (btn) btn.addEventListener('click', irPasillo);
  });
  ['cta-list', 'cta-catalog'].forEach((id) => {
    const btn = byId(id);
    if (btn) btn.addEventListener('click', () => irCatalogo({ reset: true }));
  });
  qsa('a[data-category]').forEach((a) => {
    a.addEventListener('click', (e) => {
      e.preventDefault();
      /* atajo de TIPO del hero (Game Keys / Skins…): filtra por #f-type, no por
         #f-category (que es la categoría real de dbo.Categoria). */
      irCatalogo({ reset: true, tipo: a.dataset.category });
    });
  });

  /* ── Toggle GALERÍA 3D / LISTA ── */
  qsa('.view-toggle button[data-view]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const vista = btn.dataset.view;
      if (vista === 'gallery') {
        markViewToggle('gallery');
        navigate('#pasillo');
      } else {
        markViewToggle('list');
        navigate('#catalogo');
      }
    });
  });

  /* ── Búsqueda del nav (submit → #catalogo con q) ── */
  const searchForm = byId('nav-search');
  const searchInput = byId('nav-search-input');
  if (searchForm) {
    searchForm.addEventListener('submit', (e) => {
      e.preventDefault();
      const q = searchInput ? searchInput.value.trim() : '';
      if (!q) {
        irCatalogo();
        return;
      }
      irCatalogo({ q });
    });
  }

  /* ⌘K / Ctrl+K enfoca la búsqueda; Esc la abandona */
  document.addEventListener('keydown', (e) => {
    const esBusqueda = e.key === 'k' || e.key === 'K';
    if (esBusqueda && (e.metaKey || e.ctrlKey)) {
      e.preventDefault();
      if (searchInput) {
        searchInput.focus();
        searchInput.select();
      }
    }
  });

  /* ── Cuenta: con sesión → #cuenta; sin sesión → #acceso ── */
  const cuenta = byId('btn-account');
  if (cuenta) cuenta.addEventListener('click', () => navigate(state.user ? '#cuenta' : '#acceso'));
  const favs = byId('btn-favs');
  if (favs) favs.addEventListener('click', () => showToast('Favoritos: requiere sesión de cliente (backend).'));

  /* ── Carrito: abrir drawer ── */
  const btnCart = byId('btn-cart');
  if (btnCart) btnCart.addEventListener('click', () => setDrawer(!drawerOpen()));

  const btnClose = byId('cart-close');
  if (btnClose) btnClose.addEventListener('click', () => setDrawer(false));

  const scrim = byId('drawer-scrim');
  if (scrim) scrim.addEventListener('click', () => setDrawer(false));

  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && drawerOpen()) setDrawer(false);
  });

  /* ── Vista lista: filtros con debounce 200 ms ── */
  const filtros = byId('list-filters');
  if (filtros) {
    filtros.addEventListener('input', scheduleListRender);
    filtros.addEventListener('change', scheduleListRender);
    filtros.addEventListener('submit', (e) => {
      e.preventDefault();
      scheduleListRender();
    });
  }
  FILTER_SELECT_IDS.forEach((id) => {
    const select = byId(id);
    if (select) select.addEventListener('change', scheduleListRender);
  });
  const reset = byId('f-reset');
  if (reset) {
    reset.addEventListener('click', () => {
      const ids = ['f-q', 'f-price-min', 'f-price-max'];
      for (const id of ids) {
        const el = byId(id);
        if (el) el.value = '';
      }
      for (const id of FILTER_SELECT_IDS) {
        const el = byId(id);
        if (el) el.value = '';
      }
      renderList();
      showToast('Filtros limpiados.');
    });
  }

  /* ── Ficha: stepper y añadir al carrito ── */
  const menos = byId('qty-minus');
  if (menos) {
    menos.addEventListener('click', () => {
      const limite = botonAddLimite();
      state.qty = Math.max(1, state.qty - 1);
      updateStepper(limite);
    });
  }
  const mas = byId('qty-plus');
  if (mas) {
    mas.addEventListener('click', () => {
      const limite = botonAddLimite();
      if (state.qty < limite) state.qty += 1;
      updateStepper(limite);
    });
  }
  const add = byId('btn-add');
  if (add) add.addEventListener('click', onAddToCart);

  const back = byId('page-back');
  if (back) back.addEventListener('click', onPageBack);

  /* ── Drawer: promo, zona y checkout ── */
  const promoForm = byId('promo-form');
  if (promoForm) {
    promoForm.addEventListener('submit', async (e) => {
      e.preventDefault();
      const input = byId('promo-input');
      const code = input ? input.value.trim() : '';
      const msg = byId('promo-msg');
      if (!code) {
        setMsg(msg, 'Ingresá un código (VORTEX10 o BIENVENIDA).', 'error');
        return;
      }
      try {
        state.cart = await applyPromo(code);
        renderCart();
        renderCartBadge(state.cart);
        if (input) input.value = '';
      } catch (error) {
        setMsg(msg, error.message || 'Código promocional no válido.', 'error');
      }
    });
  }

  const zona = byId('ship-zone');
  if (zona) {
    zona.addEventListener('change', async () => {
      try {
        state.cart = await setShippingZone(zona.value);
        renderCart();
      } catch (error) {
        console.error(`${TAG} setShippingZone("${zona.value}") falló.`, error);
        setMsg(byId('checkout-msg'), 'No pudimos cambiar la zona de entrega.', 'error');
      }
      // Fix 2: al pasar de digital a física (o al revés) se recalcula el bloque
      // de dirección del drawer.
      syncCheckoutAddressUI();
    });
  }

  const checkout = byId('btn-checkout');
  if (checkout) checkout.addEventListener('click', onCheckout);

  /* ── Enlaces internos del nav: el router ya escucha hashchange ── */
  qsa('a[data-route]').forEach((a) => {
    a.addEventListener('click', () => {
      if (drawerOpen()) setDrawer(false);
      /* entrar al catálogo desde el nav parte de un conjunto de filtros limpio */
      const ruta = a.dataset.route;
      if (ruta !== 'catalogo' && ruta !== 'ofertas') return;
      state.intent = { reset: true };
      /* si ya estamos en esa ruta el hash no cambia: aplicamos el reset acá mismo */
      if (parseHash().name === ruta) {
        applyIntent();
        renderList();
      }
    });
  });
}

/** Límite del stepper de la ficha según la variante activa. */
function botonAddLimite() {
  const producto = state.product;
  if (!producto) return 0;
  const variante = variantFor(producto, state.selection || {});
  return Math.max(0, Number(variante && variante.stock) || 0);
}

/** AÑADIR AL CARRITO con validación de stock del lado del "backend" mock. */
async function onAddToCart() {
  const producto = state.product;
  const msg = byId('page-msg');
  if (!producto) {
    setMsg(msg, 'No hay un producto cargado en esta ficha.', 'error');
    return;
  }
  const variante = variantFor(producto, state.selection || {});
  if (!variante) {
    setMsg(msg, 'Elegí una plataforma y una región disponibles.', 'error');
    return;
  }
  if (variante.stock <= 0) {
    setMsg(msg, `Sin stock para ${variante.sku}. Probá otra plataforma o región.`, 'error');
    return;
  }

  const btn = byId('btn-add');
  if (btn) btn.disabled = true;
  setMsg(msg, 'Agregando al carrito…', 'ok');

  try {
    state.cart = await addToCart(variante.sku, Math.max(1, state.qty));
    renderCart();
    renderCartBadge(state.cart);
    const cantidad = state.qty;
    setMsg(
      msg,
      `${cantidad} × ${producto.nombre} (${variante.plataforma} · ${variante.region}) agregado al carrito.`,
      'ok',
    );
    showToast(`Carrito: ${variante.sku} · ${cantidad} unidad(es).`);
    state.qty = 1;
    applyVariantSelection(producto);
    renderOptions(producto);
  } catch (error) {
    setMsg(msg, error.message || 'No pudimos agregar ese artículo.', 'error');
  } finally {
    const limite = botonAddLimite();
    if (btn) btn.disabled = limite <= 0;
    updateStepper(limite);
  }
}

/**
 * Volver desde la ficha: si veníamos de la lista/ofertas usamos history.back()
 * (el hash anterior ya es #catalogo/#ofertas); si no, al pasillo 3D.
 */
function onPageBack() {
  const anterior = state.prevRoute;
  const desdeLista = anterior === 'catalogo' || anterior === 'ofertas';
  const puedeAtras = typeof history.length === 'number' && history.length > 1;

  if (desdeLista && puedeAtras) {
    history.back(); // regresa al hash de lista sin re-renderizar de más
  } else if (desdeLista) {
    navigate('#catalogo');
  } else {
    navigate('#pasillo');
  }

  if (state.gallery && typeof state.gallery.unfocus === 'function') {
    try {
      state.gallery.unfocus();
    } catch (error) {
      console.warn(`${TAG} gallery.unfocus() falló.`, error);
    }
  }
}

/** IR AL CHECKOUT: valida todas las líneas en el "backend" y confirma el pedido. */
async function onCheckout() {
  const msg = byId('checkout-msg');
  const btn = byId('btn-checkout');
  const cart = state.cart;
  if (!cart || !cart.lineas.length) {
    setMsg(msg, 'Tu carrito está vacío.', 'error');
    return;
  }

  /* Fix 2: la dirección solo aplica a la entrega física; la zona decide el
     `tipo_entrega` y el `zona_envio_id` reales. */
  const { esFisica, codigo: zonaCodigo, fila: zonaFila } = zonaSeleccionada();
  const direccionId = esFisica ? Number(byId('checkout-direccion')?.value || 0) || null : null;

  if (esFisica && state.apiMode && !direccionId) {
    const sinDirecciones = !Array.isArray(state.addresses) || state.addresses.length === 0;
    if (sinDirecciones) {
      setMsgConEnlaces(
        msg,
        'Para la entrega física necesitás registrar una dirección activa.',
        'error',
        [{ href: '#cuenta', text: 'Agregar dirección en Mi Cuenta →' }],
      );
      showToast('Registrá una dirección de entrega en Mi Cuenta.');
      return;
    }
  }

  if (btn) btn.disabled = true;
  setMsg(msg, 'Confirmando pedido…', 'ok');

  try {
    const resultado = await confirmCheckout({
      direccion_id: esFisica ? direccionId : null,
      direccionId: esFisica ? direccionId : null,
      zona_envio_id: zonaFila?.zona_id ?? null,
      zonaEnvio: zonaCodigo || cart.zona || 'DIGITAL',
      tipo_entrega: esFisica ? 'FisicoSimulado' : 'Digital',
      metodoPago: 'SINPE_MOVIL',
      metodo_pago_id: 1,
      codigoPromocion: cart.promo ? cart.promo.code : undefined,
    });
    const texto = `Pedido ${resultado.pedidoId} confirmado · ${resultado.estado} · total ${formatCRC(resultado.total)}. Los códigos quedan reservados y se revelan al pasar a Enviado.`;
    if (state.apiMode) {
      /* backend real: acceso rápido a Mis Pedidos / comprobante imprimible en #cuenta */
      setMsgConEnlaces(msg, texto, 'ok', [
        { href: '#cuenta', text: 'Ver Mis Pedidos e Imprimir PDF →' },
      ]);
    } else {
      setMsg(msg, texto, 'ok');
    }
    showToast(`Pedido ${resultado.pedidoId} confirmado · ${formatCRC(resultado.total)}`);
    await refreshCart();
    renderCart();
  } catch (error) {
    const mensaje = String((error && error.message) || '');
    const requiereSesion =
      (error && Number(error.status) === 401) || /sesi[oó]n|autentic|inici. s|401|login/i.test(mensaje);
    if (requiereSesion) {
      setMsgConEnlaces(
        msg,
        'Para confirmar el pedido necesitás una sesión activa como cliente.',
        'error',
        [{ href: '#acceso', text: 'Iniciar sesión en #acceso →' }],
      );
      showToast('Tu carrito se confirma con sesión: iniciá sesión en #acceso.');
    } else {
      setMsg(msg, mensaje || 'No pudimos confirmar el pedido.', 'error');
      showToast('No pudimos confirmar el pedido.');
    }
  } finally {
    if (btn) btn.disabled = !(state.cart && state.cart.lineas.length);
  }
}

/* ══════════════════════════════════════════════════════════════════════════
   Arranque
   ══════════════════════════════════════════════════════════════════════════ */

async function boot() {
  if (state.booted) return;
  state.booted = true;

  /* las portadas procedurales necesitan las fuentes cargadas (Oswald/Newsreader/DM Mono) */
  await fontsReady();

  /* portada procedural de W2 vía import dinámico (si falla, quedan marcos vacíos) */
  try {
    const covers = await import('./covers.js');
    if (covers && typeof covers.renderCover === 'function') {
      window.__vortexRenderCover = covers.renderCover;
      window.__vortexCoverDataURL = covers.coverDataURL;
    }
  } catch (error) {
    console.error(`${TAG} covers.js no cargó; las portadas quedarán vacías.`, error);
  }

  /* Fase 2: detectar backend (/api/health, cacheado en data_adapter) y restaurar
     la sesión (fetchMe con cookie/token). Sincroniza el header (Admin/pill). */
  await initAuthState();

  await ensureCatalog();
  await fillFilterOptions();
  await initAscii();
  bindStaticHandlers();
  await fillShippingZones();
  await refreshCart();
  syncAuthUI();

  /* estado inicial de toggles/tarjetas */
  const ruta = parseHash().name;
  markViewToggle(ruta === 'pasillo' || ruta === 'ficha' ? 'gallery' : 'list');
  document.body.dataset.ready = 'true';

  /* primera pintura */
  await renderRoute();

  /* el router reacciona a la navegación por hash */
  window.addEventListener('hashchange', () => renderRoute());

  /* reduced motion: los módulos ya se inicializaron con el valor; si cambia, avisamos */
  if (reducedMotionMedia && typeof reducedMotionMedia.addEventListener === 'function') {
    reducedMotionMedia.addEventListener('change', () => {
      console.info(`${TAG} Cambió prefers-reduced-motion; recargá para aplicar el nuevo modo por completo.`);
    });
  }
}

/* En ES modules el script es diferido, pero por las dudas esperamos el DOM. */
if (document.readyState === 'loading') {
  document.addEventListener('DOMContentLoaded', boot, { once: true });
} else {
  boot();
}

/* API mínima para depuración desde la consola (no forma parte del contrato). */
window.vortex = {
  state,
  navigate,
  renderRoute,
  showToast,
  refreshCart,
};
