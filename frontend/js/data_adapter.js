/**
 * VÓRTEX · `frontend/js/data_adapter.js` (W4 + Fase 2)
 *
 * Capa de datos del frontend con MODO DUAL automático:
 *  · `isApiMode() === false` → mocks coherentes (12 productos ficticios,
 *    carrito en localStorage, promociones, envío y checkout atómico). Es el
 *    modo standalone (`python3 -m http.server`), intacto desde la Fase 1.
 *  · `isApiMode() === true` → habla con el backend Rust/Axum (`/api/*`) que
 *    invoca los procedimientos almacenados de SQL Server. La autodetección la
 *    hace `detectBackend()` con `GET /api/health` (timeout 1500 ms) una sola vez.
 *
 * Contrato: docs/CONTRACT.md §2/§3 (Product / Cart / API) y
 *           docs/BACKEND_CONTRACT.md §2/§3.2 (endpoints y mapeo SQL → Product).
 * Reglas: no hay lógica de negocio crítica acá; el mock SOLO simula al backend,
 * la fuente de verdad es SQL Server. Los mensajes de error del backend se
 * propagan EXACTOS (Axum responde `{ "error": "..." }` con el `THROW` de SQL Server).
 *
 * No usa DOM: es importable desde Node (tests) y desde el navegador.
 */

/* ══════════════════════════════════════════════════════════════════════════
   Constantes del catálogo (etiquetas exactas de la spec §6)
   ══════════════════════════════════════════════════════════════════════════ */

/** Categorías EXACTAS usadas en Hero, Pasillo, Lista y Filtros.
 *  @type {string[]} */
export const CATEGORIES = ['Game Keys', 'Gift Cards', 'Skins', 'DLC', 'Cuentas Demo', 'Monedas'];

/**
 * Tipos de producto mock con los MISMOS IDs que `dbo.TipoProducto`
 * (`sql/02_datos.sql` §9): 1 Game Keys … 6 Monedas.
 * @type {{tipo_producto_id:number,nombre:string,es_simulado:boolean,requiere_codigo:boolean}[]}
 */
export const MOCK_TIPOS = [
  { tipo_producto_id: 1, nombre: 'Game Keys', es_simulado: false, requiere_codigo: true },
  { tipo_producto_id: 2, nombre: 'Gift Cards', es_simulado: false, requiere_codigo: true },
  { tipo_producto_id: 3, nombre: 'Skins', es_simulado: true, requiere_codigo: false },
  { tipo_producto_id: 4, nombre: 'DLC', es_simulado: false, requiere_codigo: true },
  { tipo_producto_id: 5, nombre: 'Cuentas Demo', es_simulado: true, requiere_codigo: false },
  { tipo_producto_id: 6, nombre: 'Monedas', es_simulado: false, requiere_codigo: false },
];

/**
 * Categorías mock con los MISMOS IDs que `dbo.Categoria`
 * (`sql/02_datos.sql` §8): las 10 filas reales, IDs 1..10.
 * @type {{categoria_id:number,nombre:string}[]}
 */
export const MOCK_CATEGORIAS = [
  { categoria_id: 1, nombre: 'Acción y Aventura' },
  { categoria_id: 2, nombre: 'Thriller Narrativo' },
  { categoria_id: 3, nombre: 'Simulación y Estrategia' },
  { categoria_id: 4, nombre: 'Tarjetas de Saldo' },
  { categoria_id: 5, nombre: 'Cosméticos y Skins' },
  { categoria_id: 6, nombre: 'Expansiones y Pases' },
  { categoria_id: 7, nombre: 'Cuentas de Demostración' },
  { categoria_id: 8, nombre: 'Moneda Virtual' },
  { categoria_id: 9, nombre: 'RPG y Fantasía' },
  { categoria_id: 10, nombre: 'Indie y Cooperativo' },
];

/**
 * Categoría real (`dbo.Categoria`, IDs 1..10) que corresponde a cada tipo en el
 * mock, espejo de las filas de `dbo.Producto` de `sql/02_datos.sql`.
 * `categoria` del mock sigue siendo el tipo (Game Keys, Skins…) porque es lo que
 * consumen el hero, el pasillo 3D y las portadas; la categoría de género va en
 * `categoria_genero` + `categoria_id`.
 */
const CATEGORIA_POR_TIPO_MOCK = {
  'Game Keys': 1, // Acción y Aventura
  'Gift Cards': 4, // Tarjetas de Saldo
  Skins: 5, // Cosméticos y Skins
  DLC: 6, // Expansiones y Pases
  'Cuentas Demo': 7, // Cuentas de Demostración
  Monedas: 8, // Moneda Virtual
};

/** Variaciones de categoría para que el mock no caiga siempre en la misma. */
const CATEGORIA_OVERRIDE_MOCK = {
  P002: 2, // Thriller Narrativo
  P003: 3, // Simulación y Estrategia
  P007: 9, // RPG y Fantasía
  P011: 10, // Indie y Cooperativo
};

/** Nombre del tipo mock a partir de su ID (1..6). */
function nombreTipoMock(tipoId) {
  const id = enteroPositivo(tipoId);
  if (!id) return '';
  const fila = MOCK_TIPOS.find((t) => t.tipo_producto_id === id);
  return fila ? fila.nombre : '';
}

/** Nombre de la categoría mock a partir de su ID (1..10). */
function nombreCategoriaMock(categoriaId) {
  const id = enteroPositivo(categoriaId);
  if (!id) return '';
  const fila = MOCK_CATEGORIAS.find((c) => c.categoria_id === id);
  return fila ? fila.nombre : '';
}

/** Alias legados de `producto.tipo` → nombre de `dbo.TipoProducto`. */
const ALIAS_TIPO_MOCK = {
  'game key': 'Game Keys',
  'gift card': 'Gift Cards',
  'skin (simulada)': 'Skins',
  skin: 'Skins',
  dlc: 'DLC',
  'cuenta demo (ficticia)': 'Cuentas Demo',
  'cuenta demo': 'Cuentas Demo',
  monedas: 'Monedas',
};

/**
 * ID del tipo mock (1..6) a partir de un nombre: acepta el nombre real de
 * `dbo.TipoProducto` (`'Game Keys'`) o el alias legado del mock (`'Game Key'`).
 * @param {string} nombre
 * @returns {number|null}
 */
function idTipoMock(nombre) {
  const buscado = normalizar(nombre).trim();
  if (!buscado) return null;
  const canonico = ALIAS_TIPO_MOCK[buscado] ?? textoLimpio(nombre);
  const fila = MOCK_TIPOS.find((t) => normalizar(t.nombre) === normalizar(canonico));
  return fila ? fila.tipo_producto_id : null;
}

/** Plataformas soportadas por las variantes (columna `plataforma` en SQL). */
export const PLATFORMS = ['Steam', 'Xbox', 'PlayStation', 'Epic'];

/** Regiones comerciales soportadas (columna `region` en SQL). */
export const REGIONS = ['GLOBAL', 'LATAM', 'NA'];

/** Tipos de entrega. Incluye los 4 del contrato §2 más los de DLC / Monedas. */
export const TIPOS = [
  'Game Key',
  'Gift Card',
  'Skin (Simulada)',
  'Cuenta Demo (Ficticia)',
  'DLC',
  'Monedas',
];

/** Métodos de pago mock aceptados por el checkout. */
export const PAYMENT_METHODS = ['SINPE_MOVIL', 'TARJETA_CRC', 'EFECTIVO_CONTRAENTREGA'];

/** Zonas de envío mock (idénticas al catálogo de `sp_listar_zonas_envio`). */
const ZONAS_ENVIO = [
  { id: 'DIGITAL', nombre: 'Digital', tarifa: 0 },
  { id: 'GAM', nombre: 'GAM (Tarjeta física simulada)', tarifa: 2500 },
  { id: 'RESTO', nombre: 'Resto del país', tarifa: 4000 },
];

/* Las direcciones mock viven en `direccionesDeMock()` (más abajo), que es la
   fuente mutable que refleja `sp_listar_direcciones` con los IDs reales. */

/** Clave de persistencia del carrito en `localStorage`. */
const CART_KEY = 'vortex.cart';

/** Latencia simulada del backend (ms). Spec §3: 80–200 ms. */
const LATENCIA_MIN = 80;
const LATENCIA_MAX = 200;

/* ══════════════════════════════════════════════════════════════════════════
   MODO DUAL — backend Rust/Axum (`docs/BACKEND_CONTRACT.md` §3.2)
   ══════════════════════════════════════════════════════════════════════════ */

/** Prefijo de la API (mismo origen: Axum sirve el frontend estático). */
const API_BASE = '';

/** Timeout de la autodetección `GET /api/health` (contrato §3.2: 1500 ms). */
const HEALTH_TIMEOUT_MS = 1500;

/** Clave del token JWT (además de la cookie HttpOnly `vortex_token`). */
const TOKEN_KEY = 'vortex.token';

/** Clave de la sesión demo en modo mock (`window`/`sessionStorage`). */
const DEMO_USER_KEY = 'vortex.user';

/** Mensaje único de "necesitás sesión" (incluye la guía a #acceso). */
const MSG_SIN_SESION = 'Iniciá sesión en #acceso para usar el carrito y completar tu compra.';

/**
 * Estado interno del adaptador (fuera de los mocks para no mezclar realidades).
 * @type {{
 *   apiMode: boolean,
 *   detectada: Promise<boolean>|null,
 *   user: object|null,
 *   authListeners: Set<Function>,
 *   catalogoIndex: Map<string, object>,
 *   facetas: object|null,
 *   zonas: object[],
 *   direcciones: object[]|null,
 * }}
 */
const api = {
  apiMode: false,
  detectada: null,
  user: null,
  authListeners: new Set(),
  /** índice sku → { producto_id, precio, stock, ... } para mapear el carrito */
  catalogoIndex: new Map(),
  facetas: null,
  zonas: [],
  direcciones: null,
};

/* ── Almacenamiento de sesión (sessionStorage con fallback en memoria) ── */

const memoriaSesion = new Map();

/** Lee una clave de `sessionStorage` (o del fallback en memoria). */
function sesionGet(key) {
  try {
    const ss = globalThis.sessionStorage;
    if (ss) return ss.getItem(key);
  } catch (error) {
    /* ignore: almacenamiento bloqueado */
  }
  return memoriaSesion.has(key) ? memoriaSesion.get(key) : null;
}

/** Escribe una clave en `sessionStorage` (o en el fallback en memoria). */
function sesionSet(key, value) {
  try {
    const ss = globalThis.sessionStorage;
    if (ss) {
      ss.setItem(key, value);
      return;
    }
  } catch (error) {
    /* ignore: almacenamiento bloqueado */
  }
  memoriaSesion.set(key, value);
}

/** Borra una clave de `sessionStorage` (y del fallback). */
function sesionDel(key) {
  try {
    const ss = globalThis.sessionStorage;
    if (ss) ss.removeItem(key);
  } catch (error) {
    /* ignore: almacenamiento bloqueado */
  }
  memoriaSesion.delete(key);
}

/** Error HTTP con `status` para que la UI distinga 401 / 403 / 409. */
function apiError(status, message, code) {
  const error = new Error(message || `Error ${status} del backend.`);
  error.status = status;
  if (code) error.code = code;
  return error;
}

/** Construye la URL absoluta (mismo origen) de un endpoint `/api/...`. */
function apiUrl(path, params) {
  const base = /^https?:/i.test(path) ? path : `${API_BASE}${path}`;
  if (!params) return base;
  const qs = new URLSearchParams();
  for (const [clave, valor] of Object.entries(params)) {
    if (valor === undefined || valor === null || valor === '') continue;
    qs.set(clave, String(valor));
  }
  const cadena = qs.toString();
  return cadena ? `${base}${base.includes('?') ? '&' : '?'}${cadena}` : base;
}

/** Extrae el mensaje EXACTO de error que devuelve Axum/SQL Server. */
async function leerMensajeError(res) {
  try {
    const texto = await res.text();
    if (texto) {
      try {
        const datos = JSON.parse(texto);
        const mensaje = datos?.error ?? datos?.message ?? datos?.detail;
        if (typeof mensaje === 'string' && mensaje.trim()) return mensaje;
      } catch (error) {
        /* no era JSON: se usa el texto plano (recortado) */
      }
      const limpio = texto.replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ').trim();
      if (limpio) return limpio.slice(0, 400);
    }
  } catch (error) {
    /* ignore: cuerpo ilegible */
  }
  return res.statusText || `Error ${res.status}`;
}

/**
 * Petición JSON a la API con cookie HttpOnly + `Authorization: Bearer`.
 * Propaga SIEMPRE el mensaje `{ error }` del backend tal cual (sin reescribir).
 *
 * @param {string} path ruta `/api/...`
 * @param {{method?:string, body?:any, params?:object, raw?:boolean, timeout?:number}} [opts]
 * @returns {Promise<any>}
 */
async function apiFetch(path, opts = {}) {
  const { method = 'GET', body, params, raw = false, headers } = opts;
  if (typeof globalThis.fetch !== 'function') {
    throw apiError(0, 'Este navegador no soporta fetch; la API no está disponible.', 'NO_FETCH');
  }
  const url = apiUrl(path, params);
  const cabeceras = { Accept: raw ? 'text/html,application/json' : 'application/json', ...(headers || {}) };
  if (body !== undefined && body !== null) cabeceras['Content-Type'] = 'application/json';

  const token = sesionGet(TOKEN_KEY);
  if (token) cabeceras.Authorization = `Bearer ${token}`;

  let res;
  try {
    res = await fetch(url, {
      method,
      credentials: 'include',
      headers: cabeceras,
      body: body === undefined || body === null ? undefined : JSON.stringify(body),
      cache: 'no-store',
    });
  } catch (error) {
    throw apiError(0, `No pudimos conectar con el backend: ${error?.message || error}.`, 'NETWORK');
  }

  if (res.status === 401) {
    // la sesión venció: se limpia para no quedar con un usuario fantasma
    api.user = null;
    sesionDel(TOKEN_KEY);
    sesionDel(DEMO_USER_KEY);
    notificarAuth(null);
  }

  if (!res.ok) {
    throw apiError(res.status, await leerMensajeError(res));
  }

  if (raw) {
    return { texto: await res.text(), headers: res.headers, status: res.status };
  }
  if (res.status === 204) return null;
  const tipo = res.headers.get('content-type') || '';
  if (!tipo.includes('json')) {
    const texto = await res.text();
    return texto ? { mensaje: texto } : null;
  }
  try {
    return await res.json();
  } catch (error) {
    return null;
  }
}

/** Avisa a todos los suscriptores de `onAuthChange` del usuario actual. */
function notificarAuth(user) {
  api.user = user || null;
  for (const listener of api.authListeners) {
    try {
      listener(api.user);
    } catch (error) {
      console.warn('[data_adapter] onAuthChange listener falló.', error);
    }
  }
}

/* ══════════════════════════════════════════════════════════════════════════
   Helpers internos
   ══════════════════════════════════════════════════════════════════════════ */

/** Simula la latencia de red/DB del backend. */
function delay() {
  const ms = LATENCIA_MIN + Math.random() * (LATENCIA_MIN === LATENCIA_MAX ? 0 : LATENCIA_MAX - LATENCIA_MIN);
  return new Promise((resolve) => setTimeout(resolve, ms));
}

/** Normaliza para búsqueda: minúsculas y sin diacríticos ("VÓRTEX" → "vortex"). */
function normalizar(texto) {
  return String(texto ?? '')
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '');
}

/** Clon profundo simple (los Product solo contienen JSON). */
function clone(value) {
  return JSON.parse(JSON.stringify(value));
}

/** Porcentaje de descuento coherente entre `precio` y `precio_anterior`. */
function pct(precio, anterior) {
  return Math.round((1 - precio / anterior) * 100);
}

/**
 * Acceso tolerante a `localStorage`: si no existe (Node/SSR) o falla
 * (modo privado, cuota), cae a un almacén en memoria para no romper la app.
 */
const memoriaFallback = new Map();
function storageGet(key) {
  try {
    const ls = globalThis.localStorage;
    if (ls) return ls.getItem(key);
  } catch (error) {
    /* ignore: almacenamiento bloqueado */
  }
  return memoriaFallback.has(key) ? memoriaFallback.get(key) : null;
}
function storageSet(key, value) {
  try {
    const ls = globalThis.localStorage;
    if (ls) {
      ls.setItem(key, value);
      return;
    }
  } catch (error) {
    /* ignore: almacenamiento bloqueado */
  }
  memoriaFallback.set(key, value);
}

/* ══════════════════════════════════════════════════════════════════════════
   Autodetección del backend + mapeo SQL → Product (§3.2 del contrato backend)
   ══════════════════════════════════════════════════════════════════════════ */

/**
 * Detecta el backend una sola vez (promesa cacheada): `GET /api/health` con
 * timeout de 1500 ms. Si responde 200 se activa el modo API; si falla (sin
 * backend, `python3 -m http.server`, sin conexión) queda el modo mock.
 *
 * @returns {Promise<boolean>} `true` si hay backend
 */
export function detectBackend() {
  if (api.detectada) return api.detectada;
  api.detectada = (async () => {
    if (typeof globalThis.fetch !== 'function') {
      api.apiMode = false;
      return false;
    }
    const control = typeof AbortController === 'function' ? new AbortController() : null;
    const temporizador = setTimeout(() => {
      if (control) control.abort();
    }, HEALTH_TIMEOUT_MS);
    try {
      const res = await fetch(apiUrl('/api/health'), {
        method: 'GET',
        headers: { Accept: 'application/json' },
        credentials: 'include',
        cache: 'no-store',
        signal: control ? control.signal : undefined,
      });
      api.apiMode = res.ok;
      return api.apiMode;
    } catch (error) {
      api.apiMode = false;
      return false;
    } finally {
      clearTimeout(temporizador);
    }
  })();
  return api.detectada;
}

/** @returns {boolean} `true` si `detectBackend()` encontró el backend Rust. */
export function isApiMode() {
  return api.apiMode;
}

/** Permite forzar el modo (tests / depuración desde la consola). */
export function _setApiMode(activo) {
  api.apiMode = Boolean(activo);
  api.detectada = Promise.resolve(api.apiMode);
  return api.apiMode;
}

/** Redondea a entero CRC (los DECIMAL(12,2) de SQL llegan como float). */
function crc(valor) {
  return Math.round(Number(valor) || 0);
}

/** Convierte BIT de SQL Server (0/1/true/false/"1") a boolean real. */
function booleano(valor) {
  if (typeof valor === 'boolean') return valor;
  if (typeof valor === 'number') return valor !== 0;
  const texto = String(valor ?? '').trim().toLowerCase();
  return texto === '1' || texto === 'true' || texto === 'si' || texto === 'sí';
}

/** Porcentaje de descuento de una fila SQL (o calculado si viene en 0). */
function descuentoDeFila(fila) {
  const directo = Number(fila?.descuento_pct);
  if (Number.isFinite(directo) && directo > 0) return Math.round(directo);
  const actual = Number(fila?.precio_actual ?? fila?.precio);
  const anterior = Number(fila?.precio_anterior);
  if (Number.isFinite(actual) && Number.isFinite(anterior) && anterior > actual) {
    return pct(actual, anterior);
  }
  return null;
}

/**
 * Normaliza una fila SQL (`sp_buscar_productos` / `sp_obtener_producto`) al
 * objeto `Product` del contrato §3.2 del BACKEND_CONTRACT.
 *
 * Clave del mapeo: `categoria` ← `tipo_producto` para conservar EXACTAMENTE las
 * 6 categorías del pasillo 3D / portadas / hero, y `categoria_genero` ← la
 * categoría real de la BD (`Acción y Aventura`, etc.).
 *
 * @param {object} fila fila JSON devuelta por Axum
 * @returns {object} Product
 */
function normalizarProducto(fila) {
  if (!fila || typeof fila !== 'object') return null;
  const productoId = Number(fila.producto_id ?? fila.id);
  const tipoProducto = fila.tipo_producto ?? fila.tipo ?? '';
  const precio = crc(fila.precio_actual ?? fila.precio);
  const precioAnteriorNum = fila.precio_anterior == null ? null : Number(fila.precio_anterior);
  const precioAnterior = Number.isFinite(precioAnteriorNum) && precioAnteriorNum > 0 ? crc(precioAnteriorNum) : null;
  const descuento = descuentoDeFila(fila);
  const variante = {
    sku: fila.sku ?? null,
    producto_id: Number.isFinite(productoId) ? productoId : null,
    plataforma: fila.plataforma ?? null,
    region: fila.region ?? null,
    precio,
    stock: crc(fila.existencia ?? fila.stock),
  };
  const enOferta =
    fila.en_oferta != null ? booleano(fila.en_oferta) : Boolean(precioAnterior && precioAnterior > precio);

  return {
    // ── identidad ────────────────────────────────────────────────────────
    id: String(Number.isFinite(productoId) ? productoId : fila.sku ?? ''),
    producto_id: Number.isFinite(productoId) ? productoId : null,
    sku: fila.sku ?? null,
    // ── catálogo ─────────────────────────────────────────────────────────
    nombre: fila.nombre ?? '',
    marca: fila.marca ?? '',
    /** 6 categorías exactas del frontend (`Game Keys`, `Skins`, …) */
    categoria: tipoProducto,
    /** categoría real de SQL (`Acción y Aventura`, `Tarjetas de Saldo`, …) */
    categoria_genero: fila.categoria ?? null,
    categoria_id: fila.categoria_id ?? null,
    tipo: tipoProducto,
    es_demo: booleano(fila.es_simulado),
    requiere_codigo: fila.requiere_codigo == null ? null : booleano(fila.requiere_codigo),
    descripcion: fila.descripcion ?? '',
    requisitos: fila.requisitos ?? '',
    // ── economía ─────────────────────────────────────────────────────────
    precio,
    precio_anterior: precioAnterior,
    descuento_pct: descuento,
    costo: fila.costo_actual == null ? null : crc(fila.costo_actual),
    stock: crc(fila.existencia ?? fila.stock),
    stock_minimo: crc(fila.stock_minimo),
    rating: Number(fila.calificacion_promedio ?? fila.rating ?? 0) || 0,
    resenas_count: crc(fila.total_resenas ?? fila.resenas_count),
    // ── entrega y presentación ───────────────────────────────────────────
    imagen_url: fila.imagen_principal ?? fila.imagen_url ?? null,
    destacado: booleano(fila.destacado),
    en_oferta: enOferta,
    activo: fila.activo == null ? true : booleano(fila.activo),
    acento: fila.acento ?? null,
    // ── variantes (una fila SQL = una variante; el detalle puede traer más) ─
    variantes: [variante],
    // ── conveniencia de la variante por defecto ──────────────────────────
    plataforma: variante.plataforma,
    region: variante.region,
    variante_actual: { ...variante },
  };
}

/**
 * Agrupa filas SQL en productos: una fila es una variante, así que las filas
 * del mismo `producto_id` se fusionan en un Product con varias variantes.
 *
 * @param {object[]} filas
 * @returns {object[]} Product[]
 */
function normalizarFilas(filas) {
  const porProducto = new Map();
  for (const fila of Array.isArray(filas) ? filas : []) {
    const producto = normalizarProducto(fila);
    if (!producto || !producto.id) continue;
    const previo = porProducto.get(producto.id);
    if (!previo) {
      porProducto.set(producto.id, producto);
      continue;
    }
    const variante = producto.variantes[0];
    if (variante && !previo.variantes.some((v) => v.sku === variante.sku)) {
      previo.variantes.push(variante);
    }
    // la primera variante manda en precio/stock de la tarjeta
    previo.variantes.sort((a, b) => b.stock - a.stock || a.precio - b.precio);
    const defecto = previo.variantes[0];
    previo.plataforma = defecto.plataforma;
    previo.region = defecto.region;
    previo.sku = previo.sku ?? defecto.sku;
    previo.precio = defecto.precio;
    previo.stock = defecto.stock;
    previo.variante_actual = { ...defecto };
  }
  return [...porProducto.values()];
}

/** Indexa los productos del catálogo por SKU para mapear `sku` → `producto_id`. */
function indexarCatalogo(productos) {
  for (const producto of Array.isArray(productos) ? productos : []) {
    for (const variante of producto.variantes || []) {
      if (variante && variante.sku) {
        api.catalogoIndex.set(variante.sku, {
          producto_id: variante.producto_id ?? producto.producto_id,
          precio: variante.precio,
          stock: variante.stock,
          nombre: producto.nombre,
          marca: producto.marca,
          plataforma: variante.plataforma,
          region: variante.region,
          es_demo: producto.es_demo,
          productId: producto.id,
        });
      }
    }
  }
}

/**
 * Resuelve el `producto_id` numérico de un SKU usando el catálogo cacheado.
 * Si el índice está vacío (primera llamada), carga el catálogo una vez.
 *
 * @param {string} sku
 * @returns {Promise<number>}
 */
async function productoIdDeSku(sku) {
  const clave = String(sku ?? '').trim();
  if (!clave) throw apiError(400, 'Falta el SKU del artículo.', 'SKU_REQUERIDO');
  if (!api.catalogoIndex.has(clave)) {
    try {
      const datos = await apiFetch('/api/catalog', { params: { q: clave } });
      indexarCatalogo(normalizarFilas(datos?.productos));
    } catch (error) {
      /* se intenta igual con el índice actual */
    }
  }
  const encontrado = api.catalogoIndex.get(clave);
  if (encontrado && Number.isFinite(Number(encontrado.producto_id))) return Number(encontrado.producto_id);
  const numerico = Number(clave);
  if (Number.isFinite(numerico) && numerico > 0) return numerico;
  throw apiError(404, `No encontramos el SKU ${clave} en el catálogo.`, 'SKU_DESCONOCIDO');
}

/** Zona de envío real por código (`DIGITAL`, `GAM`, `RESTO`). */
async function zonaIdDeCodigo(codigo) {
  const buscado = String(codigo ?? '').trim().toUpperCase();
  if (!buscado) return null;
  if (!api.zonas.length) {
    try {
      await fetchShippingZones();
    } catch (error) {
      /* ignore: se resuelve por código */
    }
  }
  const zona = api.zonas.find((z) => String(z.codigo || z.id).toUpperCase() === buscado);
  return zona ? Number(zona.zona_id ?? zona.id) : null;
}

/**
 * Normaliza el carrito que devuelve Axum (`{ carrito: {...} }`) al `Cart` del
 * contrato §3 del CONTRACT.md (lineas con `sku`, `productId`, `precio_unit`…).
 *
 * @param {object|null} carrito
 * @returns {object} Cart
 */
function normalizarCarrito(carrito) {
  const crudo = carrito || {};
  const lineasCrudas = Array.isArray(crudo.lineas) ? crudo.lineas : [];
  const lineas = lineasCrudas.map((l) => {
    const productoId = Number(l.producto_id ?? l.productId ?? 0);
    const sku = l.sku ?? (Number.isFinite(productoId) ? String(productoId) : null);
    const indice = api.catalogoIndex.get(sku) || {};
    return {
      sku,
      productId: String(Number.isFinite(productoId) ? productoId : indice.productId ?? ''),
      producto_id: Number.isFinite(productoId) ? productoId : null,
      nombre: l.nombre ?? indice.nombre ?? '',
      marca: l.marca ?? indice.marca ?? '',
      plataforma: l.plataforma ?? indice.plataforma ?? null,
      region: l.region ?? indice.region ?? null,
      precio_unit: crc(l.precio_unitario ?? l.precio_unit),
      cantidad: crc(l.cantidad),
      stock: crc(l.existencia ?? l.stock),
      es_demo: booleano(l.es_simulado ?? l.es_demo ?? indice.es_demo),
      stock_suficiente: l.stock_suficiente == null ? null : booleano(l.stock_suficiente),
    };
  });

  const subtotal = crc(crudo.subtotal);
  const descuento = crc(crudo.descuento);
  const envio = crc(crudo.envio ?? crudo.costo_envio);
  const total = crudo.total == null ? Math.max(0, subtotal - descuento + envio) : crc(crudo.total);

  const promo = crudo.promo_codigo || crudo.promo?.code
    ? {
        code: crudo.promo_codigo ?? crudo.promo?.code,
        label:
          crudo.promo_descripcion ??
          crudo.promo?.label ??
          (descuento > 0 ? `−${formatCRC(descuento)}` : 'Promoción aplicada'),
        descripcion: crudo.promo_descripcion ?? null,
      }
    : null;

  const zonaCodigo = crudo.zona_codigo ?? crudo.zona ?? 'DIGITAL';

  return {
    carrito_id: crudo.carrito_id ?? null,
    lineas,
    subtotal,
    descuento,
    envio,
    total,
    promo,
    zona: zonaCodigo,
    zona_id: crudo.zona_envio_id ?? null,
    zona_nombre: crudo.zona_nombre ?? null,
  };
}

/** Extrae `carrito` de la respuesta y lo normaliza. */
function carritoDeRespuesta(datos) {
  if (!datos) return normalizarCarrito(null);
  return normalizarCarrito(datos.carrito ?? datos);
}

/** Usuario "demo" del modo mock (login local sin backend). */
function usuarioDemo(correo, nombre, rol) {
  return {
    usuario_id: rol === 'ADMIN' ? 1 : 21,
    cliente_id: rol === 'ADMIN' ? null : 21,
    correo,
    nombre_completo: nombre,
    telefono: null,
    rol,
    demo: true,
  };
}

/** Usuarios demo aceptados en modo mock (mismas credenciales que el backend). */
const DEMO_CREDENCIALES = {
  'admin@vortex.cr': usuarioDemo('admin@vortex.cr', 'Administrador VÓRTEX', 'ADMIN'),
  'valeria.rodriguez@ejemplo.cr': usuarioDemo('valeria.rodriguez@ejemplo.cr', 'Valeria Rodríguez', 'CLIENTE'),
};

/** Valida una contraseña demo (mock: `VortexDemo!2026` para las dos cuentas). */
const DEMO_PASSWORD = 'VortexDemo!2026';

/* ══════════════════════════════════════════════════════════════════════════
   Datos mock — 12 productos ficticios (nombres y publishers inventados)
   ══════════════════════════════════════════════════════════════════════════ */

/**
 * Catálogo semilla (espejo de `vw_catalogo_productos`).
 * La variante 0 es la variante por defecto y se duplica en los campos
 * `plataforma`, `region`, `sku`, `precio` y `stock` del producto.
 */
const RAW_PRODUCTS = [
  {
    id: 'P001',
    nombre: 'Ashfall: Última Ceniza',
    marca: 'NORTHFALL STUDIO',
    categoria: 'Game Keys',
    tipo: 'Game Key',
    es_demo: false,
    descripcion:
      'Clave de activación para la campaña completa de Ashfall, incluye el mapa de ceniza y el modo cooperativo de cuatro jugadores.',
    requisitos: 'Cuenta NORTHFALL, conexión a internet y cliente actualizado al parche 1.4.',
    precio: 14500,
    precio_anterior: 18000,
    descuento_pct: pct(14500, 18000),
    stock_minimo: 5,
    rating: 4.8,
    resenas_count: 14,
    imagen_url: null,
    destacado: true,
    en_oferta: true,
    acento: '#00E5FF',
    variantes: [
      { sku: 'VX-ASH-STEAM-GL', plataforma: 'Steam', region: 'GLOBAL', precio: 14500, stock: 12 },
      { sku: 'VX-ASH-XBOX-GL', plataforma: 'Xbox', region: 'GLOBAL', precio: 15200, stock: 5 },
      { sku: 'VX-ASH-PSN-LATAM', plataforma: 'PlayStation', region: 'LATAM', precio: 15900, stock: 8 },
      { sku: 'VX-ASH-EPIC-NA', plataforma: 'Epic', region: 'NA', precio: 14800, stock: 0 },
    ],
  },
  {
    id: 'P002',
    nombre: 'Cauce Roto',
    marca: 'ESTUDIO MARGEN',
    categoria: 'Game Keys',
    tipo: 'Game Key',
    es_demo: false,
    descripcion:
      'Thriller de navegación fluvial en un delta inundado: 12 capítulos, decisiones persistentes y finales cruzados.',
    requisitos: 'Cuenta MARGEN, 40 GB de espacio libre y conexión permanente para el modo historia.',
    precio: 22900,
    precio_anterior: null,
    descuento_pct: null,
    stock_minimo: 4,
    rating: 4.5,
    resenas_count: 32,
    imagen_url: null,
    destacado: true,
    en_oferta: false,
    acento: '#0E5A4C',
    variantes: [
      { sku: 'VX-CAU-STEAM-GL', plataforma: 'Steam', region: 'GLOBAL', precio: 22900, stock: 21 },
      { sku: 'VX-CAU-EPIC-GL', plataforma: 'Epic', region: 'GLOBAL', precio: 22500, stock: 9 },
      { sku: 'VX-CAU-STEAM-LATAM', plataforma: 'Steam', region: 'LATAM', precio: 19900, stock: 14 },
    ],
  },
  {
    id: 'P003',
    nombre: 'Órbita 9: Protocolo Ceniza',
    marca: 'ÓRBITA NUEVE',
    categoria: 'Game Keys',
    tipo: 'Game Key',
    es_demo: false,
    descripcion:
      'Simulador orbital de gestión de estaciones: repará el anillo exterior antes de que la ceniza alcance el núcleo.',
    requisitos: 'Cuenta ÓRBITA NUEVE, GPU compatible con DirectX 12 y 24 GB libres.',
    precio: 18900,
    precio_anterior: 24000,
    descuento_pct: pct(18900, 24000),
    stock_minimo: 3,
    rating: 4.9,
    resenas_count: 57,
    imagen_url: null,
    destacado: true,
    en_oferta: true,
    acento: '#5B2E8C',
    variantes: [
      { sku: 'VX-ORB-STM-GL', plataforma: 'Steam', region: 'GLOBAL', precio: 18900, stock: 2 },
      { sku: 'VX-ORB-XBX-NA', plataforma: 'Xbox', region: 'NA', precio: 20500, stock: 4 },
      { sku: 'VX-ORB-PSN-GL', plataforma: 'PlayStation', region: 'GLOBAL', precio: 21500, stock: 6 },
    ],
  },
  {
    id: 'P004',
    nombre: 'Saldo VÓRTEX ₡25.000',
    marca: 'VÓRTEX',
    categoria: 'Gift Cards',
    tipo: 'Gift Card',
    es_demo: false,
    descripcion:
      'Tarjeta de saldo VÓRTEX por ₡25.000 para comprar claves, DLC y monedas dentro de la tienda. No expira.',
    requisitos: 'Se canjea en tu cuenta VÓRTEX. El saldo no es reembolsable ni transferible.',
    precio: 25000,
    precio_anterior: null,
    descuento_pct: null,
    stock_minimo: 10,
    rating: 4.7,
    resenas_count: 88,
    imagen_url: null,
    destacado: false,
    en_oferta: false,
    acento: '#FFD84D',
    variantes: [
      { sku: 'VX-GC25-GL', plataforma: 'Steam', region: 'GLOBAL', precio: 25000, stock: 40 },
      { sku: 'VX-GC25-LATAM', plataforma: 'Steam', region: 'LATAM', precio: 25000, stock: 22 },
      { sku: 'VX-GC25-NA', plataforma: 'Epic', region: 'NA', precio: 26000, stock: 15 },
    ],
  },
  {
    id: 'P005',
    nombre: 'Tarjeta Arcadia Costa ₡15.000',
    marca: 'ARCADIA COSTA',
    categoria: 'Gift Cards',
    tipo: 'Gift Card',
    es_demo: false,
    descripcion:
      'Gift card de Arcadia Costa para la temporada de salón: sirve para pases, cosméticos y monedas del evento.',
    requisitos: 'Canje únicamente en la región de la variante comprada. Válida por 12 meses.',
    precio: 13500,
    precio_anterior: 15000,
    descuento_pct: pct(13500, 15000),
    stock_minimo: 5,
    rating: 4.4,
    resenas_count: 23,
    imagen_url: null,
    destacado: false,
    en_oferta: true,
    acento: '#8C4A1E',
    variantes: [
      { sku: 'VX-AC15-XBX-GL', plataforma: 'Xbox', region: 'GLOBAL', precio: 13500, stock: 9 },
      { sku: 'VX-AC15-XBX-LATAM', plataforma: 'Xbox', region: 'LATAM', precio: 13500, stock: 3 },
      { sku: 'VX-AC15-PSN-NA', plataforma: 'PlayStation', region: 'NA', precio: 14200, stock: 5 },
    ],
  },
  {
    id: 'P006',
    nombre: 'Skin: Núcleo Cobalto — Rifle R-9',
    marca: 'ESTUDIO MARGEN',
    categoria: 'Skins',
    tipo: 'Skin (Simulada)',
    es_demo: true,
    descripcion:
      'Aspecto cosmético simulado para el rifle R-9 con acabado risograph y trama de semitonos animada.',
    requisitos: 'Producto de demostración: no entrega un ítem real, se muestra en el inventario de la cuenta demo.',
    precio: 4500,
    precio_anterior: null,
    descuento_pct: null,
    stock_minimo: 3,
    rating: 4.2,
    resenas_count: 11,
    imagen_url: null,
    destacado: false,
    en_oferta: false,
    acento: '#00E5FF',
    variantes: [
      { sku: 'VX-SKN-NUC-STM-GL', plataforma: 'Steam', region: 'GLOBAL', precio: 4500, stock: 6 },
      { sku: 'VX-SKN-NUC-EPC-GL', plataforma: 'Epic', region: 'GLOBAL', precio: 4700, stock: 2 },
    ],
  },
  {
    id: 'P007',
    nombre: 'Skin: Semitono Fantasma — Set Completo',
    marca: 'NIEBLA LABS',
    categoria: 'Skins',
    tipo: 'Skin (Simulada)',
    es_demo: true,
    descripcion:
      'Set de skins simuladas para arma, mochila y tarjeta de jugador con paleta crema y cobalto.',
    requisitos: 'Producto de demostración: la entrega es simulada y se marca con el badge DEMO.',
    precio: 7200,
    precio_anterior: 9000,
    descuento_pct: pct(7200, 9000),
    stock_minimo: 3,
    rating: 4.6,
    resenas_count: 19,
    imagen_url: null,
    destacado: false,
    en_oferta: true,
    acento: '#6B2F86',
    variantes: [
      { sku: 'VX-SKN-FAN-STM-GL', plataforma: 'Steam', region: 'GLOBAL', precio: 7200, stock: 3 },
      { sku: 'VX-SKN-FAN-PSN-LATAM', plataforma: 'PlayStation', region: 'LATAM', precio: 7600, stock: 1 },
    ],
  },
  {
    id: 'P008',
    nombre: 'DLC: El Archivo de la Niebla',
    marca: 'NIEBLA LABS',
    categoria: 'DLC',
    tipo: 'DLC',
    es_demo: false,
    descripcion:
      'Expansión narrativa de tres horas con dos mapas nuevos, un jefe opcional y banda sonora extendida.',
    requisitos: 'Requiere el juego base Niebla (v1.2 o superior) y 8 GB libres.',
    precio: 8900,
    precio_anterior: null,
    descuento_pct: null,
    stock_minimo: 4,
    rating: 4.5,
    resenas_count: 26,
    imagen_url: null,
    destacado: false,
    en_oferta: false,
    acento: '#2E4E7E',
    variantes: [
      { sku: 'VX-DLC-NIE-STM-GL', plataforma: 'Steam', region: 'GLOBAL', precio: 8900, stock: 15 },
      { sku: 'VX-DLC-NIE-EPC-GL', plataforma: 'Epic', region: 'GLOBAL', precio: 8500, stock: 7 },
      { sku: 'VX-DLC-NIE-XBX-NA', plataforma: 'Xbox', region: 'NA', precio: 9200, stock: 4 },
    ],
  },
  {
    id: 'P009',
    nombre: 'DLC: Temporada Meridiano',
    marca: 'MERIDIANO',
    categoria: 'DLC',
    tipo: 'DLC',
    es_demo: false,
    descripcion:
      'Pase de temporada con 30 niveles de recompensas, dos operadores y acceso al modo torneo del mediodía.',
    requisitos: 'Requiere el juego base y progreso guardado en la misma cuenta.',
    precio: 13500,
    precio_anterior: 17000,
    descuento_pct: pct(13500, 17000),
    stock_minimo: 5,
    rating: 4.7,
    resenas_count: 41,
    imagen_url: null,
    destacado: false,
    en_oferta: true,
    acento: '#7A3B1E',
    variantes: [
      { sku: 'VX-DLC-MER-STM-GL', plataforma: 'Steam', region: 'GLOBAL', precio: 13500, stock: 9 },
      { sku: 'VX-DLC-MER-PSN-LATAM', plataforma: 'PlayStation', region: 'LATAM', precio: 13900, stock: 6 },
    ],
  },
  {
    id: 'P010',
    nombre: 'Cuenta Demo: Perfil Iniciado · 7 días',
    marca: 'VÓRTEX',
    categoria: 'Cuentas Demo',
    tipo: 'Cuenta Demo (Ficticia)',
    es_demo: true,
    descripcion:
      'Cuenta de demostración ficticia con 7 días de acceso simulado, un perfil iniciado y tres claves de prueba.',
    requisitos: 'Producto de demostración: no entrega credenciales reales ni acceso a servicios externos.',
    precio: 3500,
    precio_anterior: null,
    descuento_pct: null,
    stock_minimo: 2,
    rating: 4.0,
    resenas_count: 7,
    imagen_url: null,
    destacado: false,
    en_oferta: false,
    acento: '#FF2D7A',
    variantes: [
      { sku: 'VX-DEMO-IN7-STM-GL', plataforma: 'Steam', region: 'GLOBAL', precio: 3500, stock: 1 },
      { sku: 'VX-DEMO-IN7-EPC-GL', plataforma: 'Epic', region: 'GLOBAL', precio: 3900, stock: 0 },
    ],
  },
  {
    id: 'P011',
    nombre: 'Cuenta Demo: Biblioteca Compartida',
    marca: 'VÓRTEX',
    categoria: 'Cuentas Demo',
    tipo: 'Cuenta Demo (Ficticia)',
    es_demo: true,
    descripcion:
      'Cuenta demo ficticia compartida con seis claves simuladas de la colección para pruebas de integración.',
    requisitos: 'Producto de demostración: la entrega es simulada y se marca con el badge DEMO.',
    precio: 5900,
    precio_anterior: null,
    descuento_pct: null,
    stock_minimo: 2,
    rating: 4.3,
    resenas_count: 12,
    imagen_url: null,
    destacado: false,
    en_oferta: false,
    acento: '#8C2E4A',
    variantes: [
      { sku: 'VX-DEMO-BIB-STM-GL', plataforma: 'Steam', region: 'GLOBAL', precio: 5900, stock: 4 },
      { sku: 'VX-DEMO-BIB-XBX-LATAM', plataforma: 'Xbox', region: 'LATAM', precio: 6200, stock: 2 },
    ],
  },
  {
    id: 'P012',
    nombre: 'Monedas VÓRTEX · Pack 1.200',
    marca: 'VÓRTEX',
    categoria: 'Monedas',
    tipo: 'Monedas',
    es_demo: false,
    descripcion:
      '1.200 monedas VÓRTEX acreditadas en tu billetera virtual para cosméticos, pases y sobres de temporada.',
    requisitos: 'Acreditación inmediata en la cuenta VÓRTEX. Las monedas no se convierten a dinero.',
    precio: 5000,
    precio_anterior: null,
    descuento_pct: null,
    stock_minimo: 8,
    rating: 4.8,
    resenas_count: 64,
    imagen_url: null,
    destacado: true,
    en_oferta: false,
    acento: '#1E6B4F',
    variantes: [
      { sku: 'VX-COIN-1200-GL', plataforma: 'Steam', region: 'GLOBAL', precio: 5000, stock: 33 },
      { sku: 'VX-COIN-1200-LATAM', plataforma: 'Steam', region: 'LATAM', precio: 5000, stock: 18 },
      { sku: 'VX-COIN-1200-NA', plataforma: 'Epic', region: 'NA', precio: 5200, stock: 12 },
    ],
  },
];

/** Reseñas mock (solo compradores verificados; una por cliente y producto). */
const RESENAS_POOL = [
  { autor: 'Mauro Q.', estrellas: 5, comentario: 'La clave llegó reservada al confirmar y se reveló apenas pasó a Enviado. Todo clarísimo.' },
  { autor: 'Vale R.', estrellas: 4, comentario: 'Buen precio en colones y el stock era el que decía la ficha. La entrega digital fue inmediata.' },
  { autor: 'J. Solano', estrellas: 5, comentario: 'Compré dos variantes de región distinta sin problema; el SKU de cada una quedó clarísimo.' },
  { autor: 'Karla M.', estrellas: 4, comentario: 'Cancelé antes del envío y me reintegraron el stock una sola vez, sin enredos.' },
  { autor: 'Diego A.', estrellas: 5, comentario: 'La ficha muestra plataforma, región y stock real antes de pagar. Eso da confianza.' },
  { autor: 'Pao V.', estrellas: 3, comentario: 'El producto cumple, aunque el correo de confirmación tardó un par de minutos.' },
  { autor: 'Esteban C.', estrellas: 5, comentario: 'Pagué con SINPE Móvil y el pedido quedó Confirmado al instante.' },
  { autor: 'Feddz', estrellas: 4, comentario: 'Entrega simulada bien marcada como DEMO; no esperaba un ítem real y así quedó claro.' },
];

/** Categoría de la reseña/fecha determinista por índice (sin Math.random). */
const FECHAS_MOCK = ['2026-08-14', '2026-09-02', '2026-09-19', '2026-10-05', '2026-10-21', '2026-11-03'];

/* ══════════════════════════════════════════════════════════════════════════
   Estado mock (simula las tablas: se muta el stock como lo haría SQL Server)
   ══════════════════════════════════════════════════════════════════════════ */

/** @type {object[]} estado mutable del catálogo */
const db = {
  productos: clone(RAW_PRODUCTS).map(hidratar),
  pedidos: /** @type {object[]} */ ([]),
  /** reseñas ya escritas en modo mock (`${productoId}|${sku}`), espejo del UNIQUE */
  resenasPropias: /** @type {Set<string>} */ (new Set()),
};

/** Completa la variante por defecto en los campos de conveniencia del Product. */
function hidratar(producto) {
  const variantes = (producto.variantes || []).map((v) => ({ ...v }));
  const porDefecto = variantes[0];
  const tipoCrudo = textoLimpio(producto.tipo ?? producto.categoria);
  const tipoId = enteroPositivo(producto.tipo_producto_id) ?? idTipoMock(tipoCrudo);
  const tipoNombre = textoLimpio(producto.categoria ?? producto.tipo) || nombreTipoMock(tipoId);
  const categoriaId =
    enteroPositivo(producto.categoria_id) ??
    enteroPositivo(CATEGORIA_OVERRIDE_MOCK[producto.id]) ??
    enteroPositivo(CATEGORIA_POR_TIPO_MOCK[tipoNombre]) ??
    null;
  return {
    ...producto,
    variantes,
    plataforma: producto.plataforma || porDefecto?.plataforma || null,
    region: producto.region || porDefecto?.region || null,
    sku: producto.sku || porDefecto?.sku || null,
    precio: producto.precio,
    stock: porDefecto ? porDefecto.stock : 0,
    // ── Fix 1: IDs reales de SQL Server también en modo mock ─────────────
    tipo_producto_id: tipoId ?? null,
    categoria_id: categoriaId,
    categoria_genero: producto.categoria_genero ?? (categoriaId ? nombreCategoriaMock(categoriaId) : null),
  };
}

/** Busca un producto por id en el estado mock. */
function buscarProducto(id) {
  return db.productos.find((p) => p.id === id) || null;
}

/** Busca la variante (y su producto) por SKU. @returns {{producto, variante}|null} */
function buscarVariante(sku) {
  for (const producto of db.productos) {
    const variante = producto.variantes.find((v) => v.sku === sku);
    if (variante) return { producto, variante };
  }
  return null;
}

/** Copia pública de un producto, con stock sincronizado desde su variante 0. */
function publicar(producto) {
  const copia = clone(producto);
  copia.stock = copia.variantes?.[0]?.stock ?? copia.stock;
  return copia;
}

/** Copia pública del detalle, con reseñas y relacionados. */
function publicarDetalle(producto) {
  const copia = publicar(producto);
  return {
    ...copia,
    resenas: resenasDe(producto),
    relacionados: relacionadosDe(producto),
  };
}

/** Genera 3–5 reseñas deterministas a partir del producto (mock coherente). */
function resenasDe(producto) {
  const semilla = producto.id.charCodeAt(producto.id.length - 1) + producto.resenas_count;
  const cantidad = Math.min(5, Math.max(3, Math.round(producto.rating) - 1));
  const resenas = [];
  for (let i = 0; i < cantidad; i += 1) {
    const base = RESENAS_POOL[(semilla + i * 3) % RESENAS_POOL.length];
    const estrellas = Math.min(5, Math.max(1, base.estrellas + ((semilla + i) % 3 === 0 ? 0 : (i % 2 === 0 ? 0 : -1))));
    resenas.push({
      autor: base.autor,
      estrellas,
      comentario: base.comentario,
      fecha: FECHAS_MOCK[(semilla + i * 2) % FECHAS_MOCK.length],
    });
  }
  return resenas;
}

/** Relacionados: misma categoría primero, luego misma marca, hasta 4. */
function relacionadosDe(producto) {
  const otros = db.productos.filter((p) => p.id !== producto.id);
  const prioridad = [
    ...otros.filter((p) => p.categoria === producto.categoria),
    ...otros.filter((p) => p.marca === producto.marca && p.categoria !== producto.categoria),
    ...otros.filter((p) => p.categoria !== producto.categoria && p.marca !== producto.marca),
  ];
  const vistos = new Set();
  const resultado = [];
  for (const candidato of prioridad) {
    if (vistos.has(candidato.id)) continue;
    vistos.add(candidato.id);
    resultado.push(publicar(candidato));
    if (resultado.length === 4) break;
  }
  return resultado;
}

/* ══════════════════════════════════════════════════════════════════════════
   Carrito persistido en localStorage('vortex.cart')
   ══════════════════════════════════════════════════════════════════════════ */

/** Lee el carrito persistido y lo normaliza. */
function leerCarrito() {
  const crudo = storageGet(CART_KEY);
  const vacio = { version: 1, lineas: [], promoCode: null, zona: 'DIGITAL' };
  if (!crudo) return vacio;
  try {
    const datos = JSON.parse(crudo);
    const lineas = Array.isArray(datos?.lineas)
      ? datos.lineas
          .filter((l) => l && typeof l.sku === 'string' && Number.isFinite(Number(l.cantidad)))
          .map((l) => ({ sku: l.sku, cantidad: Math.max(0, Math.trunc(Number(l.cantidad))) }))
      : [];
    return {
      version: 1,
      lineas,
      promoCode: typeof datos?.promoCode === 'string' ? datos.promoCode : null,
      zona: zonaValida(datos?.zona) ? datos.zona : 'DIGITAL',
    };
  } catch (error) {
    console.warn('[data_adapter] Carrito corrupto en localStorage; se reinicia.', error);
    return vacio;
  }
}

/** Persiste el carrito normalizado. */
function guardarCarrito(carrito) {
  storageSet(CART_KEY, JSON.stringify(carrito));
}

/** Zona de envío válida. */
function zonaValida(id) {
  return ZONAS_ENVIO.some((z) => z.id === id);
}

/** Resuelve una promo por código (una sola a la vez, nunca combinables). */
function resolverPromo(code) {
  if (!code) return null;
  const normalizado = String(code).trim().toUpperCase();
  if (normalizado === 'VORTEX10') {
    return {
      code: 'VORTEX10',
      label: '−10%',
      monto: (subtotal) => Math.floor(subtotal * 0.1),
    };
  }
  if (normalizado === 'BIENVENIDA') {
    return {
      code: 'BIENVENIDA',
      label: '−₡2.000',
      monto: (subtotal) => Math.min(2000, subtotal),
    };
  }
  return null;
}

/**
 * Construye el Cart público desde el estado persistido, recalculando precios,
 * stock y totales (nunca confía en montos persistidos).
 * @returns {object} Cart
 */
function construirCarrito(persistido) {
  const lineas = [];
  for (const linea of persistido.lineas) {
    const hallado = buscarVariante(linea.sku);
    if (!hallado) continue; // la variante ya no existe: se descarta silenciosamente
    const { producto, variante } = hallado;
    lineas.push({
      sku: variante.sku,
      productId: producto.id,
      nombre: producto.nombre,
      marca: producto.marca,
      plataforma: variante.plataforma,
      region: variante.region,
      precio_unit: variante.precio,
      cantidad: linea.cantidad,
      stock: variante.stock,
      es_demo: producto.es_demo,
    });
  }

  const subtotal = lineas.reduce((suma, l) => suma + l.precio_unit * l.cantidad, 0);
  const promo = resolverPromo(persistido.promoCode);
  const descuento = promo ? Math.min(subtotal, Math.max(0, promo.monto(subtotal))) : 0;
  const zona = zonaValida(persistido.zona) ? persistido.zona : 'DIGITAL';
  const envio = lineas.length > 0 ? ZONAS_ENVIO.find((z) => z.id === zona).tarifa : 0;
  // El total nunca puede ser negativo (descuento topado al subtotal).
  const total = Math.max(0, subtotal - descuento + envio);

  return {
    lineas,
    subtotal,
    descuento,
    envio,
    total,
    promo: promo ? { code: promo.code, label: promo.label } : null,
    zona,
  };
}

/** Recalcula y devuelve el carrito actual. */
function carritoActual() {
  return construirCarrito(leerCarrito());
}

/* ══════════════════════════════════════════════════════════════════════════
   Implementaciones MODO API (`isApiMode() === true`)
   Contrato: docs/BACKEND_CONTRACT.md §2.2 (tienda) y §2.3/§2.4 (admin)
   ══════════════════════════════════════════════════════════════════════════ */

/** Texto recortado (tolera `null`/`undefined`). */
function textoLimpio(valor) {
  return String(valor ?? '').trim();
}

/** Entero positivo o `null` (para IDs de SQL Server). */
function enteroPositivo(valor) {
  const numero = Number(valor);
  return Number.isInteger(numero) && numero > 0 ? numero : null;
}

/** `true` si el valor parece un ID numérico positivo. */
function esIdNumerico(valor) {
  return /^\d+$/.test(textoLimpio(valor)) && enteroPositivo(valor) != null;
}

/**
 * Resuelve el NOMBRE real de `dbo.TipoProducto` a partir de su
 * `tipo_producto_id`, usando las facetas ya cacheadas (`api.facetas`).
 * Si aún no hay facetas, intenta `GET /api/facets` una vez (best-effort).
 *
 * @param {number|string|null} tipoId
 * @returns {Promise<string>} nombre del tipo o '' si no se puede resolver
 */
async function nombreDeTipoProducto(tipoId) {
  const id = enteroPositivo(tipoId);
  if (!id) return '';
  const buscar = () =>
    (Array.isArray(api.facetas?.tipos) ? api.facetas.tipos : [])
      .map((t) => (typeof t === 'string' ? { nombre: t } : t))
      .find((t) => enteroPositivo(t?.tipo_producto_id ?? t?.id) === id);
  let hallado = buscar();
  if (!hallado) {
    try {
      api.facetas = await apiFetch('/api/facets');
      hallado = buscar();
    } catch (error) {
      /* ignore: se filtra solo por ID */
    }
  }
  return textoLimpio(hallado?.nombre);
}

/**
 * GET /api/catalog — `sp_buscar_productos` + `sp_facetas_catalogo`.
 * Mapea los filtros del frontend a los query params del backend.
 *
 * Separación IMPORTANTE (Fix 1):
 *  · TIPO de producto (`dbo.TipoProducto`: Game Keys, Skins…) → `tipo_producto`
 *    / `tipo_producto_id`, NUNCA `categoria`.
 *  · CATEGORÍA (`dbo.Categoria`: Acción y Aventura, Tarjetas de Saldo…) →
 *    `categoria` (nombre) o `categoria_id` (numérico).
 *
 * @param {object} [filters]
 * @returns {Promise<object[]>} Product[]
 */
async function fetchCatalogApi(filters = {}) {
  // ── Tipo de producto ────────────────────────────────────────────────────
  const tipoCrudo = textoLimpio(filters.tipo_producto ?? filters.tipoProducto ?? filters.tipo);
  let tipoId =
    enteroPositivo(filters.tipo_producto_id ?? filters.tipoProductoId ?? filters.tipoId) ??
    (esIdNumerico(tipoCrudo) ? enteroPositivo(tipoCrudo) : null);
  const tipoNombre =
    tipoCrudo && !esIdNumerico(tipoCrudo) ? tipoCrudo : await nombreDeTipoProducto(tipoId);

  // ── Categoría (nunca un nombre de TipoProducto) ─────────────────────────
  const categoriaCrudo = textoLimpio(filters.categoria);
  const categoriaId =
    enteroPositivo(filters.categoria_id ?? filters.categoriaId) ??
    (esIdNumerico(categoriaCrudo) ? enteroPositivo(categoriaCrudo) : null);
  const categoriaNombre = categoriaCrudo && !esIdNumerico(categoriaCrudo) ? categoriaCrudo : undefined;

  const params = {
    q: filters.q,
    categoria: categoriaNombre,
    categoria_id: categoriaId ?? undefined,
    tipo_producto: tipoNombre || undefined,
    tipo_producto_id: tipoId ?? undefined,
    marca: filters.marca,
    plataforma: filters.plataforma,
    region: filters.region,
    precio_min: filters.precioMin,
    precio_max: filters.precioMax,
    solo_ofertas: filters.soloOfertas ? 'true' : undefined,
    solo_destacados: filters.soloDestacados ? 'true' : undefined,
  };
  const datos = await apiFetch('/api/catalog', { params });
  const productos = normalizarFilas(datos?.productos ?? datos?.filas ?? []);
  indexarCatalogo(productos);
  // `GET /api/catalog` ya trae las facetas de `sp_facetas_catalogo`: se cachean
  // para que los selects de Tipo/Categoría usen los IDs reales de SQL Server.
  if (datos?.facetas) {
    api.facetas = datos.facetas;
    facetasCache = normalizarFacetas(datos.facetas);
  }
  return productos;
}

/**
 * GET /api/products/:id — `sp_obtener_producto` (acepta `producto_id` o `sku`).
 * Devuelve `Product & { resenas, relacionados }`.
 *
 * @param {string|number} id
 * @returns {Promise<object>}
 */
async function fetchProductDetailApi(id) {
  const clave = String(id ?? '').trim();
  if (!clave) throw apiError(400, 'Falta el identificador del producto.', 'ID_REQUERIDO');
  const datos = await apiFetch(`/api/products/${encodeURIComponent(clave)}`);
  const crudo = datos?.producto ?? datos;
  const producto = normalizarProducto(crudo);
  if (!producto) throw apiError(404, `No encontramos el producto ${clave}.`);

  // si el backend manda las variantes completas, se respetan
  if (Array.isArray(crudo?.variantes) && crudo.variantes.length) {
    producto.variantes = crudo.variantes.map((v) => ({
      sku: v.sku ?? null,
      producto_id: Number(v.producto_id ?? producto.producto_id) || null,
      plataforma: v.plataforma ?? null,
      region: v.region ?? null,
      precio: crc(v.precio ?? v.precio_actual),
      stock: crc(v.stock ?? v.existencia),
    }));
  }
  indexarCatalogo([producto]);

  const resenas = (Array.isArray(datos?.resenas) ? datos.resenas : []).map((r) => ({
    autor: r.autor ?? r.cliente_nombre ?? r.nombre_completo ?? 'Cliente VÓRTEX',
    estrellas: crc(r.calificacion ?? r.estrellas) || 0,
    comentario: r.comentario ?? '',
    fecha: String(r.fecha ?? '').slice(0, 10),
  }));

  const relacionados = normalizarFilas(datos?.relacionados).filter((p) => p.id !== producto.id);

  return { ...producto, resenas, relacionados };
}

/**
 * Normaliza una lista de facetas a `[{ ...campos, nombre }]` (IDs reales de SQL
 * Server incluidos). Acepta strings sueltos y filas crudas del backend.
 *
 * @param {unknown} lista
 * @param {string[]} [camposId] nombres alternativos del ID (p. ej. `tipo_producto_id`)
 * @returns {object[]}
 */
function facetasEstructuradas(lista, camposId = []) {
  const filas = [];
  for (const item of Array.isArray(lista) ? lista : []) {
    if (item == null) continue;
    if (typeof item === 'string') {
      const nombre = textoLimpio(item);
      if (nombre) filas.push({ nombre });
      continue;
    }
    if (typeof item !== 'object') continue;
    const nombre = textoLimpio(item.nombre ?? item.codigo ?? item.descripcion);
    if (!nombre) continue;
    const fila = { ...item, nombre };
    for (const campo of camposId) {
      const id = enteroPositivo(item[campo] ?? item.id);
      if (id) fila[campo] = id;
    }
    filas.push(fila);
  }
  return filas;
}

/** Nombres de una lista de facetas ya normalizada. */
function nombresDeFaceta(lista) {
  return facetasEstructuradas(lista)
    .map((f) => f.nombre)
    .filter(Boolean);
}

/**
 * Construye el objeto `Facets` que consume la UI a partir de la respuesta cruda
 * de `GET /api/facets` (o de `datos.facetas` de `GET /api/catalog`).
 *
 * Fix 1: se exponen AMBAS formas —
 *  · `tipos` / `categorias`: filas reales con ID de SQL Server
 *    (`{ tipo_producto_id, nombre, es_simulado, requiere_codigo }` y
 *     `{ categoria_id, nombre }`), tal cual las devuelve `sp_facetas_catalogo`.
 *  · `tiposNombres` / `categoriasNombres`: la lista de nombres, por compatibilidad.
 *  · `marcas` (nombres, como antes) y `marcas_raw` (filas con `marca_id`).
 *
 * @param {object|null} datos
 * @returns {object} Facets normalizadas
 */
function normalizarFacetas(datos) {
  const bruto = datos && typeof datos === 'object' ? datos : {};

  const tipos = facetasEstructuradas(bruto.tipos, ['tipo_producto_id']).map((t) => ({
    ...t,
    es_simulado: booleano(t.es_simulado),
    requiere_codigo: booleano(t.requiere_codigo),
  }));
  const categorias = facetasEstructuradas(bruto.categorias, ['categoria_id']);
  const marcasRaw = facetasEstructuradas(bruto.marcas, ['marca_id']);
  const plataformasRaw = facetasEstructuradas(bruto.plataformas, ['plataforma_id']);
  const regionesRaw = facetasEstructuradas(bruto.regiones, ['region_id']);

  const marcas = [...new Set(marcasRaw.map((m) => m.nombre))].sort((a, b) => a.localeCompare(b, 'es'));
  const plataformas = [...new Set(plataformasRaw.map((p) => p.nombre))].filter((p) => PLATFORMS.includes(p));
  const regiones = [...new Set(regionesRaw.map((r) => r.nombre))].filter((r) => REGIONS.includes(r));

  return {
    // ── estructurado (IDs reales de SQL Server) ─────────────────────────
    tipos,
    categorias,
    marcas_raw: marcasRaw,
    plataformas_raw: plataformasRaw,
    regiones_raw: regionesRaw,
    // ── nombres (compatibilidad con la UI previa) ───────────────────────
    tiposNombres: tipos.map((t) => t.nombre),
    categoriasNombres: categorias.map((c) => c.nombre),
    marcas,
    plataformas: plataformas.length ? plataformas : [...PLATFORMS],
    regiones: regiones.length ? regiones : [...REGIONS],
    precioMin: crc(bruto.precio_min ?? bruto.precioMin),
    precioMax: crc(bruto.precio_max ?? bruto.precioMax),
    totalProductos: crc(bruto.total_productos ?? bruto.totalProductos),
  };
}

/** Caché de facetas ya resueltas (evita repetir `GET /api/facets`). */
let facetasCache = null;

/**
 * Devuelve las facetas ya cargadas (de `/api/catalog` o `/api/facets`) sin
 * volver a pedirlas. `null` si todavía no se cargó ninguna.
 *
 * @returns {object|null}
 */
export function getCachedFacets() {
  if (facetasCache) return facetasCache;
  if (api.facetas) facetasCache = normalizarFacetas(api.facetas);
  return facetasCache;
}

/**
 * GET /api/facets — `sp_facetas_catalogo`.
 * Se normaliza a la forma del frontend aceptando también la forma cruda del
 * backend. Devuelve `tipos` y `categorias` con sus IDs reales (Fix 1).
 *
 * @returns {Promise<{tipos:object[],categorias:object[],marcas:string[],marcas_raw:object[],
 *          plataformas:string[],regiones:string[],precioMin:number,precioMax:number}>}
 */
async function fetchFacetsApi() {
  const datos = await apiFetch('/api/facets');
  api.facetas = datos;
  facetasCache = normalizarFacetas(datos);
  return facetasCache;
}

/**
 * GET /api/shipping-zones — `sp_listar_zonas_envio`.
 * Se normaliza a `[{ id, nombre, tarifa }]` (el `id` es el CÓDIGO de la zona,
 * `DIGITAL`/`GAM`/`RESTO`, que es lo que usan el drawer y el checkout).
 *
 * @returns {Promise<{id:string,nombre:string,tarifa:number,zona_id:number}[]>}
 */
async function fetchShippingZonesApi() {
  const datos = await apiFetch('/api/shipping-zones');
  const crudas = Array.isArray(datos?.zonas) ? datos.zonas : Array.isArray(datos) ? datos : [];
  api.zonas = crudas.map((z) => ({
    id: String(z.codigo ?? z.id ?? z.zona_id ?? ''),
    nombre: z.nombre ?? String(z.codigo ?? ''),
    tarifa: crc(z.tarifa),
    zona_id: Number(z.zona_id ?? z.id) || null,
  }));
  return api.zonas.map((z) => ({ id: z.id, nombre: z.nombre, tarifa: z.tarifa, zona_id: z.zona_id }));
}

/* ── Carrito y checkout (requieren sesión) ───────────────────────────────── */

/** Lanza el error de sesión con la guía a `#acceso` si no hay usuario. */
function exigirSesion() {
  if (!api.user) throw apiError(401, MSG_SIN_SESION, 'SIN_SESION');
  return api.user;
}

/** GET /api/cart — `sp_carrito_obtener` (AuthUser). */
async function fetchCartApi() {
  exigirSesion();
  const datos = await apiFetch('/api/cart');
  return carritoDeRespuesta(datos);
}

/** POST /api/cart — `sp_carrito_agregar` (mapea `sku` → `producto_id`). */
async function addToCartApi(sku, qty) {
  exigirSesion();
  const productoId = await productoIdDeSku(sku);
  const cantidad = Math.max(1, Math.trunc(Number(qty) || 1));
  const datos = await apiFetch('/api/cart', { method: 'POST', body: { producto_id: productoId, cantidad } });
  return carritoDeRespuesta(datos);
}

/** PUT /api/cart — `sp_carrito_actualizar` (`cantidad = 0` elimina la línea). */
async function updateCartLineApi(sku, qty) {
  exigirSesion();
  const productoId = await productoIdDeSku(sku);
  const cantidad = Math.max(0, Math.trunc(Number(qty) || 0));
  const datos = await apiFetch('/api/cart', { method: 'PUT', body: { producto_id: productoId, cantidad } });
  return carritoDeRespuesta(datos);
}

/** DELETE /api/cart/:producto_id — `sp_carrito_eliminar`. */
async function removeFromCartApi(sku) {
  exigirSesion();
  const productoId = await productoIdDeSku(sku);
  const datos = await apiFetch(`/api/cart/${encodeURIComponent(productoId)}`, { method: 'DELETE' });
  return carritoDeRespuesta(datos);
}

/** POST /api/cart/promo — `sp_carrito_aplicar_promocion` (`null` quita la promo). */
async function applyPromoApi(code) {
  exigirSesion();
  const limpio = String(code ?? '').trim();
  const datos = await apiFetch('/api/cart/promo', { method: 'POST', body: { codigo: limpio || null } });
  return carritoDeRespuesta(datos);
}

/** PUT /api/cart/zone — `sp_carrito_zona_envio` (código de zona → `zona_envio_id`). */
async function setShippingZoneApi(zoneId) {
  exigirSesion();
  const zonaId = await zonaIdDeCodigo(zoneId);
  if (!zonaId) throw apiError(400, `Zona de envío desconocida: ${zoneId}.`, 'ZONA_DESCONOCIDA');
  const datos = await apiFetch('/api/cart/zone', { method: 'PUT', body: { zona_envio_id: zonaId } });
  return carritoDeRespuesta(datos);
}

/**
 * Resuelve un `zona_envio_id` entero positivo.
 * Acepta el ID numérico, el código (`'DIGITAL'`/`'GAM'`/`'RESTO'`) o el nombre.
 *
 * @param {number|string|null|undefined} valor
 * @returns {Promise<number|null>}
 */
async function zonaIdResuelta(valor) {
  const directo = enteroPositivo(valor);
  if (directo) return directo;
  const texto = textoLimpio(valor);
  if (!texto) return null;
  return zonaIdDeCodigo(texto);
}

/**
 * POST /api/checkout — `sp_confirmar_pedido` (OUTPUT).
 *
 * Fix 2: mapea el payload del frontend a los parámetros EXACTOS del backend —
 * `direccion_id` (entero o `null`), `zona_envio_id` (entero resuelto desde el
 * código), `tipo_entrega` (`'Digital'` | `'FisicoSimulado'`), `metodo_pago_id`
 * (default 1) y `codigo_promocion`.
 *
 * @param {{direccion_id?:string|number|null, direccionId?:string|number|null,
 *          tipo_entrega?:string, zona_envio_id?:string|number, zonaEnvio?:string,
 *          metodo_pago_id?:number, metodoPagoId?:number, metodoPago?:string|number,
 *          codigo_promocion?:string, codigoPromocion?:string, promo?:string}} payload
 * @returns {Promise<{pedidoId:string, estado:'Confirmado', total:number, detalle?:object}>}
 */
async function confirmCheckoutApi(payload = {}) {
  exigirSesion();

  // ── Dirección: entero positivo o `null` (digital / sin dirección) ────────
  const direccionCruda = payload.direccion_id ?? payload.direccionId;
  const direccionId = enteroPositivo(direccionCruda);

  // ── Zona: acepta zona_id numérico o código ('DIGITAL'/'GAM'/'RESTO') ─────
  const zonaCruda = payload.zona_envio_id ?? payload.zonaEnvio ?? payload.zonaId ?? payload.zona;
  const zonaId = await zonaIdResuelta(zonaCruda);

  // ── Tipo de entrega: explícito o derivado de la zona resuelta ────────────
  const tipoExplicito = textoLimpio(payload.tipo_entrega);
  let esDigital;
  if (tipoExplicito) {
    esDigital = tipoExplicito.toLowerCase() === 'digital';
  } else if (zonaId && Array.isArray(api.zonas) && api.zonas.length) {
    const zona = api.zonas.find((z) => Number(z.zona_id ?? z.id) === zonaId);
    const codigo = textoLimpio(zona?.codigo ?? zona?.id).toUpperCase();
    esDigital = codigo ? codigo === 'DIGITAL' : crc(zona?.tarifa) === 0;
  } else {
    const codigoTexto = textoLimpio(zonaCruda).toUpperCase();
    esDigital = !codigoTexto || codigoTexto === 'DIGITAL' || codigoTexto === '1';
  }
  const tipoEntrega = tipoExplicito || (esDigital ? 'Digital' : 'FisicoSimulado');

  // ── Método de pago: entero, default 1 (SINPE Móvil) ──────────────────────
  const metodoPagoId =
    enteroPositivo(payload.metodo_pago_id ?? payload.metodoPagoId) ??
    enteroPositivo(payload.metodoPago) ??
    1;

  const cuerpo = {
    direccion_id: esDigital ? null : direccionId ?? null,
    zona_envio_id: zonaId ?? null,
    tipo_entrega: tipoEntrega,
    metodo_pago_id: metodoPagoId,
    codigo_promocion:
      textoLimpio(payload.codigo_promocion ?? payload.codigoPromocion ?? payload.promo) || undefined,
  };
  const datos = await apiFetch('/api/checkout', { method: 'POST', body: cuerpo });
  return {
    pedidoId: String(datos?.pedido_id ?? datos?.pedidoId ?? ''),
    estado: datos?.estado ?? 'Confirmado',
    total: crc(datos?.total),
    detalle: datos?.detalle ?? null,
  };
}

/* ══════════════════════════════════════════════════════════════════════════
   API pública — §3 CONTRACT.md
   ══════════════════════════════════════════════════════════════════════════ */

/**
 * Formatea un entero en colones costarricenses.
 * `formatCRC(14500)` → `"₡14.500"` (punto de miles, sin decimales).
 *
 * @param {number} n monto entero en CRC
 * @returns {string}
 * @see vw_catalogo_productos (precio formateado en el cliente)
 * @leptos `format_crc(n: i64) -> String`
 */
export function formatCRC(n) {
  const entero = Math.trunc(Number(n) || 0);
  const signo = entero < 0 ? '-' : '';
  const digitos = String(Math.abs(entero));
  const agrupado = digitos.replace(/\B(?=(\d{3})+(?!\d))/g, '.');
  return `${signo}₡${agrupado}`;
}

/**
 * Busca productos con filtros (espejo de `sp_buscar_productos`).
 *
 * Fix 1 (modo mock): el TIPO se filtra por `tipo_producto_id` y/o por nombre
 * sobre `producto.tipo` (o `producto.categoria`, que en el mock es el tipo);
 * la CATEGORÍA se filtra por `categoria_id` y/o nombre sobre
 * `producto.categoria_genero || producto.categoria`.
 *
 * @param {{q?: string, tipo?: string, tipo_producto?: string, tipo_producto_id?: number|string,
 *          categoria?: string, categoria_id?: number|string, marca?: string,
 *          plataforma?: string, region?: string, precioMin?: number|string,
 *          precioMax?: number|string, soloOfertas?: boolean}} [filters]
 * @returns {Promise<object[]>} Product[]
 * @see sp_buscar_productos
 * @leptos `fetch_catalog(filters: CatalogFilters) -> Result<Vec<Product>, ServerFnError>`
 */
export async function fetchCatalog(filters = {}) {
  if (api.apiMode) return fetchCatalogApi(filters);
  await delay();
  const q = normalizar(filters.q ?? '').trim();
  const marca = String(filters.marca ?? '').trim();
  const plataforma = String(filters.plataforma ?? '').trim();
  const region = String(filters.region ?? '').trim();
  const precioMin = filters.precioMin === '' || filters.precioMin == null ? null : Number(filters.precioMin);
  const precioMax = filters.precioMax === '' || filters.precioMax == null ? null : Number(filters.precioMax);
  const soloOfertas = Boolean(filters.soloOfertas);

  /* ── Tipo de producto (`dbo.TipoProducto`) ── */
  const tipoCrudo = textoLimpio(filters.tipo_producto ?? filters.tipoProducto ?? filters.tipo);
  const tipoId =
    enteroPositivo(filters.tipo_producto_id ?? filters.tipoProductoId ?? filters.tipoId) ??
    (esIdNumerico(tipoCrudo) ? enteroPositivo(tipoCrudo) : null) ??
    idTipoMock(tipoCrudo);
  const tipoNombre = tipoId ? nombreTipoMock(tipoId) : tipoCrudo;
  const tipoBuscado = normalizar(tipoNombre).trim();

  /* ── Categoría (`dbo.Categoria`) ── */
  const categoriaCrudo = textoLimpio(filters.categoria);
  const categoriaId =
    enteroPositivo(filters.categoria_id ?? filters.categoriaId) ??
    (esIdNumerico(categoriaCrudo) ? enteroPositivo(categoriaCrudo) : null);
  const categoriaNombre = categoriaId ? nombreCategoriaMock(categoriaId) : categoriaCrudo;
  const categoriaBuscada = normalizar(categoriaNombre).trim();

  /** Tipo del producto en el mock (campo `tipo`, con `categoria` como respaldo). */
  const tipoDeProducto = (producto) => {
    const crudo = textoLimpio(producto.tipo ?? producto.categoria);
    const id = idTipoMock(crudo) ?? null;
    return { nombre: normalizar(crudo).trim(), id };
  };

  /** Categoría real del producto (`categoria_genero`, o `categoria` como respaldo). */
  const categoriaDeProducto = (producto) => {
    const crudo = textoLimpio(producto.categoria_genero ?? producto.categoria);
    const id = enteroPositivo(producto.categoria_id) ?? null;
    return { nombre: normalizar(crudo).trim(), id };
  };

  const resultado = [];
  for (const producto of db.productos) {
    if (soloOfertas && !producto.en_oferta) continue;

    // Tipo: por ID si hay ID conocido; si no, por nombre (contra tipo o categoria).
    if (tipoId || tipoBuscado) {
      const t = tipoDeProducto(producto);
      const coincide = tipoId
        ? t.id === tipoId || (tipoBuscado && t.nombre === tipoBuscado)
        : t.nombre === tipoBuscado;
      if (!coincide) continue;
    }

    // Categoría: por ID si el mock lo trae; si no, por nombre contra categoria_genero.
    if (categoriaId || categoriaBuscada) {
      const c = categoriaDeProducto(producto);
      const coincide = categoriaId
        ? c.id === categoriaId || (categoriaBuscada && c.nombre === categoriaBuscada)
        : c.nombre === categoriaBuscada;
      if (!coincide) continue;
    }

    if (marca && producto.marca !== marca) continue;

    // Plataforma y región deben corresponder a UNA MISMA variante.
    let candidatas = producto.variantes;
    if (plataforma || region) {
      candidatas = candidatas.filter(
        (v) => (!plataforma || v.plataforma === plataforma) && (!region || v.region === region),
      );
      if (candidatas.length === 0) continue;
    }

    if (q) {
      const skuMatch = candidatas.filter((v) => normalizar(v.sku).includes(q));
      if (skuMatch.length > 0) candidatas = skuMatch;
      else {
        const heno = normalizar(
          [producto.nombre, producto.marca, producto.categoria, producto.tipo].join(' '),
        );
        if (!heno.includes(q)) continue;
        candidatas = [candidatas[0]];
      }
    }

    // El rango de precio se aplica sobre la variante efectivamente ofrecida.
    const precioOk = (v) =>
      (!Number.isFinite(precioMin) || v.precio >= precioMin) && (!Number.isFinite(precioMax) || v.precio <= precioMax);
    const variante = candidatas.find(precioOk);
    if (!variante) continue;

    const copia = publicar(producto);
    // Refleja la variante que hizo match para que la tarjeta muestre precio/stock reales.
    copia.plataforma = variante.plataforma;
    copia.region = variante.region;
    copia.sku = variante.sku;
    copia.precio = variante.precio;
    copia.stock = variante.stock;
    copia.variante_actual = clone(variante);
    resultado.push(copia);
  }

  resultado.sort((a, b) => Number(b.destacado) - Number(a.destacado) || b.rating - a.rating);
  return resultado;
}

/**
 * Detalle de un producto + reseñas + relacionados (espejo de `sp_obtener_producto`).
 *
 * @param {string} id
 * @returns {Promise<object>} Product & {resenas, relacionados}
 * @see sp_obtener_producto
 * @leptos `fetch_product_detail(id: String) -> Result<ProductDetail, ServerFnError>`
 */
export async function fetchProductDetail(id) {
  if (api.apiMode) return fetchProductDetailApi(id);
  await delay();
  const producto = buscarProducto(id);
  if (!producto) throw new Error(`No encontramos el producto ${id}.`);
  return publicarDetalle(producto);
}

/**
 * Facetas reales para los selects de la vista lista (espejo de `sp_facetas_catalogo`).
 * Devuelve `tipos` y `categorias` con los IDs reales (`tipo_producto_id`,
 * `categoria_id`) además de los nombres, para separar Tipo de Categoría (Fix 1).
 *
 * @returns {Promise<{tipos: object[], categorias: object[], marcas: string[],
 *          marcas_raw: object[], plataformas: string[], regiones: string[],
 *          precioMin: number, precioMax: number}>}
 * @see sp_facetas_catalogo
 * @leptos `fetch_facets() -> Result<Facets, ServerFnError>`
 */
export async function fetchFacets() {
  if (api.apiMode) return fetchFacetsApi();
  await delay();
  const marcas = [...new Set(db.productos.map((p) => p.marca))].sort((a, b) => a.localeCompare(b, 'es'));
  const plataformas = [...new Set(db.productos.flatMap((p) => p.variantes.map((v) => v.plataforma)))].filter(
    (p) => PLATFORMS.includes(p),
  );
  const regiones = [...new Set(db.productos.flatMap((p) => p.variantes.map((v) => v.region)))].filter((r) =>
    REGIONS.includes(r),
  );
  const precios = db.productos.flatMap((p) => p.variantes.map((v) => v.precio));

  // Tipos/categorías presentes en el catálogo mock, con sus IDs reales.
  const tiposUsados = new Set(
    db.productos.map((p) => enteroPositivo(p.tipo_producto_id) ?? idTipoMock(p.tipo ?? p.categoria)),
  );
  tiposUsados.delete(null);
  const categoriasUsadas = new Set(db.productos.map((p) => enteroPositivo(p.categoria_id)));
  categoriasUsadas.delete(null);

  const tipos = MOCK_TIPOS.filter((t) => !tiposUsados.size || tiposUsados.has(t.tipo_producto_id)).map((t) => ({
    ...t,
  }));
  const categorias = MOCK_CATEGORIAS.filter(
    (c) => !categoriasUsadas.size || categoriasUsadas.has(c.categoria_id),
  ).map((c) => ({ ...c }));

  const facetas = {
    tipos,
    categorias,
    tiposNombres: tipos.map((t) => t.nombre),
    categoriasNombres: categorias.map((c) => c.nombre),
    marcas,
    marcas_raw: marcas.map((nombre, i) => ({ marca_id: i + 1, nombre })),
    plataformas,
    plataformas_raw: plataformas.map((nombre, i) => ({ plataforma_id: i + 1, nombre })),
    regiones,
    regiones_raw: regiones.map((nombre, i) => ({ region_id: i + 1, nombre })),
    precioMin: precios.length ? Math.min(...precios) : 0,
    precioMax: precios.length ? Math.max(...precios) : 0,
    totalProductos: db.productos.length,
  };
  facetasCache = facetas;
  return facetas;
}

/**
 * Devuelve el carrito actual (espejo de `sp_carrito_obtener`).
 *
 * @returns {Promise<object>} Cart
 * @see sp_carrito_obtener
 * @leptos `fetch_cart() -> Result<Cart, ServerFnError>`
 */
export async function fetchCart() {
  if (api.apiMode) {
    // Carrito vacío SIN llamar a GET /api/cart cuando no hay comprador:
    //  · sin sesión (`!api.user`), o
    //  · sesión sin `cliente_id` — un ADMIN como admin@vortex.cr no tiene fila
    //    en Cliente, y `sp_carrito_obtener` respondería 403 ensuciando la consola.
    // Se devuelven las claves normalizadas (`items`, `zona_envio_id`,
    // `promocion`) y, además, los alias del contrato `Cart` (`lineas`, `zona`,
    // `promo`) que consume el drawer de app.js.
    if (!api.user || !api.user.cliente_id) {
      return {
        carrito_id: null,
        items: [],
        lineas: [],
        subtotal: 0,
        descuento: 0,
        envio: 0,
        total: 0,
        promocion: null,
        promo: null,
        zona_envio_id: 1,
        zona: 'DIGITAL',
        requiere_sesion: !api.user,
      };
    }
    return fetchCartApi();
  }
  await delay();
  return carritoActual();
}

/**
 * Agrega unidades de un SKU al carrito (espejo de `sp_carrito_agregar`).
 * Lanza Error si la cantidad total supera el stock de la variante.
 *
 * @param {string} sku
 * @param {number} qty
 * @returns {Promise<object>} Cart
 * @see sp_carrito_agregar
 * @leptos `add_to_cart(sku: String, qty: i32) -> Result<Cart, ServerFnError>`
 */
export async function addToCart(sku, qty) {
  if (api.apiMode) return addToCartApi(sku, qty);
  await delay();
  const cantidad = Math.max(1, Math.trunc(Number(qty) || 1));
  const hallado = buscarVariante(sku);
  if (!hallado) throw new Error(`El SKU ${sku} no existe en el catálogo.`);
  const { producto, variante } = hallado;
  if (variante.stock <= 0) throw new Error(`Sin stock para ${sku}. Probá otra plataforma o región.`);

  const persistido = leerCarrito();
  const existente = persistido.lineas.find((l) => l.sku === sku);
  const enCarrito = existente ? existente.cantidad : 0;
  if (enCarrito + cantidad > variante.stock) {
    throw new Error(
      `Stock insuficiente: ${producto.nombre} (${sku}) tiene ${variante.stock} unidades y ya hay ${enCarrito} en el carrito.`,
    );
  }
  if (existente) existente.cantidad = enCarrito + cantidad;
  else persistido.lineas.push({ sku, cantidad });

  guardarCarrito(persistido);
  return carritoActual();
}

/**
 * Cambia la cantidad de una línea; `qty <= 0` la elimina
 * (espejo de `sp_carrito_actualizar`).
 *
 * @param {string} sku
 * @param {number} qty
 * @returns {Promise<object>} Cart
 * @see sp_carrito_actualizar
 * @leptos `update_cart_line(sku: String, qty: i32) -> Result<Cart, ServerFnError>`
 */
export async function updateCartLine(sku, qty) {
  if (api.apiMode) return updateCartLineApi(sku, qty);
  await delay();
  const persistido = leerCarrito();
  const linea = persistido.lineas.find((l) => l.sku === sku);
  if (!linea) return construirCarrito(persistido);

  const cantidad = Math.trunc(Number(qty) || 0);
  if (cantidad <= 0) {
    persistido.lineas = persistido.lineas.filter((l) => l.sku !== sku);
    guardarCarrito(persistido);
    return construirCarrito(persistido);
  }

  const hallado = buscarVariante(sku);
  if (!hallado) throw new Error(`El SKU ${sku} ya no está disponible.`);
  if (cantidad > hallado.variante.stock) {
    throw new Error(`Stock insuficiente: ${sku} admite hasta ${hallado.variante.stock} unidades.`);
  }
  linea.cantidad = cantidad;
  guardarCarrito(persistido);
  return carritoActual();
}

/**
 * Quita una línea del carrito (espejo de `sp_carrito_eliminar`).
 *
 * @param {string} sku
 * @returns {Promise<object>} Cart
 * @see sp_carrito_eliminar
 * @leptos `remove_from_cart(sku: String) -> Result<Cart, ServerFnError>`
 */
export async function removeFromCart(sku) {
  if (api.apiMode) return removeFromCartApi(sku);
  await delay();
  const persistido = leerCarrito();
  persistido.lineas = persistido.lineas.filter((l) => l.sku !== sku);
  guardarCarrito(persistido);
  return carritoActual();
}

/**
 * Valida y aplica UN código promocional (no combinables, reemplaza al anterior).
 * Códigos mock: VORTEX10 (−10 %) y BIENVENIDA (−₡2.000).
 *
 * @param {string} code
 * @returns {Promise<object>} Cart con `promo`
 * @see sp_validar_promocion
 * @leptos `apply_promo(code: String) -> Result<Cart, ServerFnError>`
 */
export async function applyPromo(code) {
  if (api.apiMode) return applyPromoApi(code);
  await delay();
  const promo = resolverPromo(code);
  if (!promo) {
    throw new Error(`Código promocional no válido: “${String(code || '').trim()}”. Probá VORTEX10 o BIENVENIDA.`);
  }
  const persistido = leerCarrito();
  persistido.promoCode = promo.code; // una sola promo activa: no se acumulan
  guardarCarrito(persistido);
  return carritoActual();
}

/**
 * Catálogo de zonas de envío (espejo de `sp_listar_zonas_envio`).
 *
 * @returns {Promise<{id:string,nombre:string,tarifa:number}[]>}
 * @see sp_listar_zonas_envio
 * @leptos `fetch_shipping_zones() -> Result<Vec<ShippingZone>, ServerFnError>`
 */
export async function fetchShippingZones() {
  if (api.apiMode) return fetchShippingZonesApi();
  await delay();
  return clone(ZONAS_ENVIO).map((z, indice) => ({ ...z, zona_id: indice + 1 }));
}

/**
 * Fija la zona de envío del carrito (espejo de `sp_carrito_zona_envio`).
 *
 * @param {string} zoneId
 * @returns {Promise<object>} Cart
 * @see sp_carrito_zona_envio
 * @leptos `set_shipping_zone(zone_id: String) -> Result<Cart, ServerFnError>`
 */
export async function setShippingZone(zoneId) {
  if (api.apiMode) return setShippingZoneApi(zoneId);
  await delay();
  if (!zonaValida(zoneId)) throw new Error(`Zona de envío desconocida: ${zoneId}.`);
  const persistido = leerCarrito();
  persistido.zona = zoneId;
  guardarCarrito(persistido);
  return carritoActual();
}

/**
 * Confirma el pedido con validación ATÓMICA de todas las líneas (todo o nada).
 * Si una línea no tiene stock, no se descuenta ninguna y el carrito queda intacto.
 *
 * @param {{direccionId?: string, metodoPago?: string, zonaEnvio?: string}} payload
 * @returns {Promise<{pedidoId: string, estado: 'Confirmado', total: number}>}
 * @see sp_checkout_confirmar
 * @leptos `confirm_checkout(payload: CheckoutPayload) -> Result<OrderConfirmation, ServerFnError>`
 */
export async function confirmCheckout(payload = {}) {
  if (api.apiMode) return confirmCheckoutApi(payload);
  await delay();
  const persistido = leerCarrito();
  const carrito = construirCarrito(persistido);
  const errores = [];

  // ── Fix 2: dirección y tipo de entrega igual que en modo API ─────────────
  const direccionCruda = payload.direccion_id ?? payload.direccionId;
  const direccionId = enteroPositivo(direccionCruda) ? enteroPositivo(direccionCruda) : textoLimpio(direccionCruda);
  const zonaPedido = textoLimpio(payload.zonaEnvio ?? payload.zona_envio) || carrito.zona;
  const tipoEntrega =
    textoLimpio(payload.tipo_entrega) || (zonaPedido === 'DIGITAL' ? 'Digital' : 'FisicoSimulado');
  const esFisico = tipoEntrega.toLowerCase() !== 'digital';

  if (esFisico) {
    const activas = direccionesDeMock().filter((d) => d.activo !== false);
    const hallada = activas.find(
      (d) => String(d.direccion_id) === String(direccionId) || String(d.id) === String(direccionId),
    );
    if (direccionId && !hallada) errores.push('La dirección seleccionada no pertenece al cliente.');
    if (!direccionId) errores.push('Seleccioná una dirección de entrega para el envío físico.');
  }
  if (payload.metodoPago && !PAYMENT_METHODS.includes(payload.metodoPago)) {
    errores.push('Método de pago no soportado.');
  }
  if (payload.zonaEnvio && !zonaValida(payload.zonaEnvio)) errores.push('Zona de envío inválida.');
  if (carrito.lineas.length === 0) errores.push('El carrito está vacío.');

  // FASE 1 — validación de TODAS las líneas, sin mutar nada.
  for (const linea of carrito.lineas) {
    if (!Number.isInteger(linea.cantidad) || linea.cantidad <= 0) {
      errores.push(`Cantidad inválida para ${linea.sku}.`);
      continue;
    }
    if (linea.cantidad > linea.stock) {
      errores.push(
        `Sin stock suficiente para ${linea.nombre} (${linea.sku}): pediste ${linea.cantidad} y hay ${linea.stock}.`,
      );
    }
  }
  if (errores.length > 0) throw new Error(errores.join(' '));

  // FASE 2 — recién ahora se descuenta el stock (atómico: ya validó todo).
  for (const linea of carrito.lineas) {
    const hallado = buscarVariante(linea.sku);
    hallado.variante.stock = Math.max(0, hallado.variante.stock - linea.cantidad);
    hallado.producto.stock = hallado.producto.variantes[0]?.stock ?? hallado.producto.stock;
  }

  const zona = zonaValida(zonaPedido) ? zonaPedido : carrito.zona;
  const pedidoId = `VX-${new Date().toISOString().slice(0, 10).replace(/-/g, '')}-${1000 + Math.floor(Math.random() * 9000)}`;
  const total = Math.max(0, carrito.subtotal - carrito.descuento + (carrito.lineas.length ? (ZONAS_ENVIO.find((z) => z.id === zona)?.tarifa ?? 0) : 0));
  const zonaFila = ZONAS_ENVIO.find((z) => z.id === zona);
  db.pedidos.push({
    pedidoId,
    lineas: clone(carrito.lineas),
    total,
    estado: 'Confirmado',
    metodoPago: payload.metodoPago,
    direccionId: esFisico ? direccionId : null,
    direccion_id: esFisico ? enteroPositivo(direccionId) : null,
    tipo_entrega: tipoEntrega,
    zona,
    zona_envio_id: zonaFila ? ZONAS_ENVIO.findIndex((z) => z.id === zonaFila.id) + 1 : null,
    creado: new Date().toISOString(),
  });

  // El pedido reserva las claves: el carrito queda vacío y conserva zona.
  guardarCarrito({ version: 1, lineas: [], promoCode: null, zona });
  return { pedidoId, estado: 'Confirmado', total };
}

/* ══════════════════════════════════════════════════════════════════════════
   FASE 2 · Autenticación y cuenta
   Contrato: docs/BACKEND_CONTRACT.md §2.1 y §3.2
   ══════════════════════════════════════════════════════════════════════════ */

/** Direcciones mock mutables del cliente demo (espejo de `sp_listar_direcciones`). */
let direccionesMock = null;
function direccionesDeMock() {
  if (!direccionesMock) {
    direccionesMock = [
      {
        direccion_id: 1,
        id: 1,
        etiqueta: 'Casa · San Pedro',
        provincia: 'San José',
        canton: 'San José',
        detalle: 'Casa de dos plantas color crema, 200 m norte del parque Central.',
        zona_envio_id: 2,
        zona_codigo: 'GAM',
        es_principal: true,
        activo: true,
      },
      {
        direccion_id: 2,
        id: 2,
        etiqueta: 'Oficina · Cartago',
        provincia: 'Cartago',
        canton: 'Cartago',
        detalle: 'Casa esquinera con rejas blancas, 300 m este de la Basílica.',
        zona_envio_id: 2,
        zona_codigo: 'GAM',
        es_principal: false,
        activo: true,
      },
    ];
  }
  return direccionesMock;
}

/** Restaura el usuario demo persistido en `sessionStorage` (solo modo mock). */
function usuarioMockPersistido() {
  const crudo = sesionGet(DEMO_USER_KEY);
  if (!crudo) return null;
  try {
    const datos = JSON.parse(crudo);
    return datos && datos.correo ? datos : null;
  } catch (error) {
    return null;
  }
}

/** Guarda (o limpia) el usuario del modo mock. */
function guardarUsuarioMock(user) {
  if (user) sesionSet(DEMO_USER_KEY, JSON.stringify(user));
  else sesionDel(DEMO_USER_KEY);
}

/**
 * Usuario autenticado actual (sincrónico: lo que ya se restauró con
 * `fetchMe()` / `authLogin()`). `null` si no hay sesión.
 *
 * @returns {object|null}
 */
export function getCurrentUser() {
  if (api.user) return api.user;
  if (!api.apiMode) {
    const persistido = usuarioMockPersistido();
    if (persistido) api.user = persistido;
  }
  return api.user;
}

/**
 * Suscribe un callback a los cambios de sesión (login, logout, 401).
 *
 * @param {(user: object|null) => void} listener
 * @returns {() => void} cancelación de la suscripción
 */
export function onAuthChange(listener) {
  if (typeof listener !== 'function') return () => {};
  api.authListeners.add(listener);
  return () => api.authListeners.delete(listener);
}

/** Normaliza el `user` que devuelve el backend (ids numéricos y rol). */
function normalizarUsuario(user) {
  if (!user || typeof user !== 'object') return null;
  return {
    usuario_id: user.usuario_id ?? user.id ?? null,
    cliente_id: user.cliente_id ?? null,
    correo: user.correo ?? user.email ?? '',
    nombre_completo: user.nombre_completo ?? user.nombre ?? '',
    telefono: user.telefono ?? null,
    rol: String(user.rol ?? 'CLIENTE').toUpperCase(),
  };
}

/**
 * POST /api/auth/login — `sp_usuario_obtener_por_correo` + Argon2.
 * Guarda el token en `sessionStorage['vortex.token']` (además de la cookie
 * HttpOnly que pone el backend) y notifica a `onAuthChange`.
 *
 * Modo mock: acepta las credenciales demo documentadas.
 *
 * @param {string} correo
 * @param {string} password
 * @returns {Promise<object>} user
 */
export async function authLogin(correo, password) {
  const email = String(correo ?? '').trim().toLowerCase();
  const clave = String(password ?? '');
  if (!email) throw apiError(400, 'Ingresá tu correo.', 'CORREO_REQUERIDO');
  if (!clave) throw apiError(400, 'Ingresá tu contraseña.', 'PASSWORD_REQUERIDA');

  if (!api.apiMode) {
    await delay();
    const user = DEMO_CREDENCIALES[email];
    if (!user || clave !== DEMO_PASSWORD) {
      throw apiError(401, 'Credenciales inválidas. En modo demo usá las cuentas de acceso rápido.', 'BAD_CREDENTIALS');
    }
    guardarUsuarioMock(user);
    notificarAuth(user);
    return user;
  }

  const datos = await apiFetch('/api/auth/login', { method: 'POST', body: { correo: email, password: clave } });
  if (datos?.token) sesionSet(TOKEN_KEY, datos.token);
  const user = normalizarUsuario(datos?.user);
  if (user) sesionSet(DEMO_USER_KEY, JSON.stringify(user));
  notificarAuth(user);
  return user;
}

/**
 * POST /api/auth/register — `sp_registrar_cliente` (OUTPUT).
 *
 * @param {{correo:string, password:string, nombre_completo:string, telefono?:string}} payload
 * @returns {Promise<object>} user
 */
export async function authRegister(payload = {}) {
  const cuerpo = {
    correo: String(payload.correo ?? '').trim().toLowerCase(),
    password: String(payload.password ?? ''),
    nombre_completo: String(payload.nombre_completo ?? '').trim(),
    telefono: payload.telefono ? String(payload.telefono).trim() : undefined,
  };
  if (!cuerpo.correo) throw apiError(400, 'El correo es obligatorio.', 'CORREO_REQUERIDO');
  if (!cuerpo.password) throw apiError(400, 'La contraseña es obligatoria.', 'PASSWORD_REQUERIDA');
  if (!cuerpo.nombre_completo) throw apiError(400, 'El nombre completo es obligatorio.', 'NOMBRE_REQUERIDO');

  if (!api.apiMode) {
    await delay();
    if (DEMO_CREDENCIALES[cuerpo.correo]) {
      throw apiError(409, 'Ya existe una cuenta registrada con ese correo.', 'CORREO_DUPLICADO');
    }
    const user = {
      usuario_id: 90,
      cliente_id: 90,
      correo: cuerpo.correo,
      nombre_completo: cuerpo.nombre_completo,
      telefono: cuerpo.telefono ?? null,
      rol: 'CLIENTE',
      demo: true,
    };
    guardarUsuarioMock(user);
    notificarAuth(user);
    return user;
  }

  const datos = await apiFetch('/api/auth/register', { method: 'POST', body: cuerpo });
  if (datos?.token) sesionSet(TOKEN_KEY, datos.token);
  const user = normalizarUsuario(datos?.user);
  if (user) sesionSet(DEMO_USER_KEY, JSON.stringify(user));
  notificarAuth(user);
  return user;
}

/**
 * POST /api/auth/logout — limpia cookie HttpOnly y token de sesión.
 * @returns {Promise<{ok:boolean}>}
 */
export async function authLogout() {
  if (api.apiMode) {
    try {
      await apiFetch('/api/auth/logout', { method: 'POST' });
    } catch (error) {
      console.warn('[data_adapter] authLogout() no pudo avisar al backend.', error);
    }
  }
  sesionDel(TOKEN_KEY);
  sesionDel(DEMO_USER_KEY);
  api.user = null;
  api.direcciones = null;
  notificarAuth(null);
  return { ok: true };
}

/**
 * GET /api/auth/me — restaura la sesión desde cookie/token.
 * @returns {Promise<object|null>} user
 */
export async function fetchMe() {
  if (!api.apiMode) {
    await delay();
    const user = usuarioMockPersistido();
    notificarAuth(user);
    return user;
  }
  const datos = await apiFetch('/api/auth/me');
  const user = normalizarUsuario(datos?.user ?? datos);
  if (Array.isArray(datos?.direcciones)) api.direcciones = datos.direcciones;
  notificarAuth(user);
  return user;
}

/**
 * PUT /api/auth/me — `sp_cliente_actualizar` (nombre y teléfono).
 * @param {{nombre_completo?:string, telefono?:string}} payload
 * @returns {Promise<object>} user actualizado
 */
export async function updateProfile(payload = {}) {
  const cuerpo = {
    nombre_completo: String(payload.nombre_completo ?? payload.nombre ?? '').trim(),
    telefono: payload.telefono == null ? null : String(payload.telefono).trim(),
  };
  if (!cuerpo.nombre_completo) throw apiError(400, 'El nombre completo no puede quedar vacío.', 'NOMBRE_REQUERIDO');

  if (!api.apiMode) {
    await delay();
    const actual = getCurrentUser();
    if (!actual) throw apiError(401, MSG_SIN_SESION, 'SIN_SESION');
    const user = { ...actual, ...cuerpo };
    guardarUsuarioMock(user);
    notificarAuth(user);
    return user;
  }

  const datos = await apiFetch('/api/auth/me', { method: 'PUT', body: cuerpo });
  const user = normalizarUsuario(datos?.user ?? datos);
  if (user) sesionSet(DEMO_USER_KEY, JSON.stringify(user));
  notificarAuth(user);
  return user;
}

/* ── Direcciones ─────────────────────────────────────────────────────────── */

/**
 * GET /api/auth/addresses — `sp_listar_direcciones`.
 * @returns {Promise<object[]>}
 */
export async function fetchAddresses() {
  if (!api.apiMode) {
    await delay();
    return clone(direccionesDeMock().filter((d) => d.activo !== false));
  }
  exigirSesion();
  const datos = await apiFetch('/api/auth/addresses');
  const lista = Array.isArray(datos?.direcciones) ? datos.direcciones : Array.isArray(datos) ? datos : [];
  api.direcciones = lista;
  return lista;
}

/**
 * POST /api/auth/addresses — `sp_direccion_crear` (OUTPUT).
 * @param {{etiqueta:string, provincia:string, canton:string, detalle:string, zona_envio_id?:number|string, es_principal?:boolean}} payload
 * @returns {Promise<object>} dirección creada
 */
export async function createAddress(payload = {}) {
  const cuerpo = {
    etiqueta: String(payload.etiqueta ?? '').trim(),
    provincia: String(payload.provincia ?? '').trim(),
    canton: String(payload.canton ?? '').trim(),
    detalle: String(payload.detalle ?? '').trim(),
    zona_envio_id: Number(payload.zona_envio_id ?? payload.zonaEnvioId) || undefined,
    es_principal: Boolean(payload.es_principal ?? payload.esPrincipal),
  };
  if (!cuerpo.etiqueta) throw apiError(400, 'La etiqueta de la dirección es obligatoria.', 'ETIQUETA_REQUERIDA');
  if (!cuerpo.provincia) throw apiError(400, 'La provincia es obligatoria.', 'PROVINCIA_REQUERIDA');
  if (!cuerpo.canton) throw apiError(400, 'El cantón es obligatorio.', 'CANTON_REQUERIDO');
  if (!cuerpo.detalle) throw apiError(400, 'El detalle de la dirección es obligatorio.', 'DETALLE_REQUERIDO');

  if (!api.apiMode) {
    await delay();
    const lista = direccionesDeMock();
    if (cuerpo.es_principal) lista.forEach((d) => (d.es_principal = false));
    const nueva = {
      direccion_id: Math.max(0, ...lista.map((d) => Number(d.direccion_id) || 0)) + 1,
      ...cuerpo,
      zona_envio_id: cuerpo.zona_envio_id ?? 1,
      activo: true,
    };
    nueva.id = nueva.direccion_id;
    lista.push(nueva);
    return clone(nueva);
  }

  const datos = await apiFetch('/api/auth/addresses', { method: 'POST', body: cuerpo });
  return datos?.direccion ?? datos;
}

/**
 * PUT /api/auth/addresses/:id — `sp_direccion_gestionar` (`ACTUALIZAR`).
 * @param {number|string} id
 * @param {object} payload
 * @returns {Promise<object>}
 */
export async function updateAddress(id, payload = {}) {
  const numero = Number(id);
  if (!Number.isFinite(numero) || numero <= 0) throw apiError(400, 'Dirección inválida.', 'ID_INVALIDO');

  if (!api.apiMode) {
    await delay();
    const lista = direccionesDeMock();
    const actual = lista.find((d) => Number(d.direccion_id) === numero);
    if (!actual) throw apiError(404, 'La dirección indicada no existe.', 'DIRECCION_INEXISTENTE');
    const esPrincipal = payload.es_principal ?? payload.esPrincipal;
    if (esPrincipal) lista.forEach((d) => (d.es_principal = false));
    Object.assign(actual, {
      etiqueta: payload.etiqueta != null ? String(payload.etiqueta).trim() : actual.etiqueta,
      provincia: payload.provincia != null ? String(payload.provincia).trim() : actual.provincia,
      canton: payload.canton != null ? String(payload.canton).trim() : actual.canton,
      detalle: payload.detalle != null ? String(payload.detalle).trim() : actual.detalle,
      zona_envio_id: payload.zona_envio_id != null ? Number(payload.zona_envio_id) : actual.zona_envio_id,
      es_principal: esPrincipal != null ? Boolean(esPrincipal) : actual.es_principal,
    });
    return clone(actual);
  }

  exigirSesion();
  const datos = await apiFetch(`/api/auth/addresses/${numero}`, { method: 'PUT', body: payload });
  return datos?.direccion ?? datos;
}

/**
 * DELETE /api/auth/addresses/:id — `sp_direccion_gestionar` (`DESACTIVAR`).
 * @param {number|string} id
 * @returns {Promise<{ok:boolean}>}
 */
export async function deleteAddress(id) {
  const numero = Number(id);
  if (!Number.isFinite(numero) || numero <= 0) throw apiError(400, 'Dirección inválida.', 'ID_INVALIDO');

  if (!api.apiMode) {
    await delay();
    const lista = direccionesDeMock();
    const actual = lista.find((d) => Number(d.direccion_id) === numero);
    if (!actual) throw apiError(404, 'La dirección indicada no existe.', 'DIRECCION_INEXISTENTE');
    actual.activo = false;
    actual.es_principal = false;
    return { ok: true };
  }

  exigirSesion();
  await apiFetch(`/api/auth/addresses/${numero}`, { method: 'DELETE' });
  return { ok: true };
}

/* ── Pedidos del cliente, biblioteca y reseñas ───────────────────────────── */

/** Estados en los que el pedido todavía se puede cancelar. */
export const ESTADOS_CANCELABLES = ['Pendiente', 'Confirmado', 'En preparacion'];
/** Estados en los que la biblioteca digital revela los códigos. */
export const ESTADOS_REVELADOS = ['Enviado', 'Entregado'];

/**
 * GET /api/account/orders — `sp_listar_pedidos_cliente`.
 * @returns {Promise<object[]>} pedidos
 */
export async function fetchMyOrders() {
  if (!api.apiMode) {
    await delay();
    return clone(db.pedidos).map((p) => ({
      pedido_id: p.pedidoId,
      id: p.pedidoId,
      estado_actual: p.estado,
      fecha_pedido: p.creado,
      subtotal: p.lineas.reduce((s, l) => s + l.precio_unit * l.cantidad, 0),
      descuento_total: 0,
      costo_envio: 0,
      total: p.total,
      cantidad_lineas: p.lineas.length,
      total_unidades: p.lineas.reduce((s, l) => s + l.cantidad, 0),
      zona_codigo: p.zona,
      lineas: clone(p.lineas),
    }));
  }
  exigirSesion();
  const datos = await apiFetch('/api/account/orders');
  const lista = Array.isArray(datos?.pedidos) ? datos.pedidos : Array.isArray(datos) ? datos : [];
  return lista;
}

/**
 * GET /api/account/orders/:id — `sp_obtener_detalle_pedido` (3 resultsets).
 * @param {number|string} id
 * @returns {Promise<{pedido:object, lineas:object[], historial:object[]}>}
 */
export async function fetchOrderDetail(id) {
  const clave = String(id ?? '').trim();
  if (!clave) throw apiError(400, 'Falta el número de pedido.', 'PEDIDO_REQUERIDO');

  if (!api.apiMode) {
    await delay();
    const pedido = db.pedidos.find((p) => String(p.pedidoId) === clave);
    if (!pedido) throw apiError(404, `No encontramos el pedido ${clave}.`, 'PEDIDO_INEXISTENTE');
    return {
      pedido: {
        pedido_id: pedido.pedidoId,
        estado_actual: pedido.estado,
        fecha_pedido: pedido.creado,
        subtotal: pedido.lineas.reduce((s, l) => s + l.precio_unit * l.cantidad, 0),
        descuento_total: 0,
        costo_envio: 0,
        total: pedido.total,
        zona_codigo: pedido.zona,
      },
      lineas: clone(pedido.lineas).map((l) => ({
        producto_id: l.productId,
        sku: l.sku,
        producto_nombre: l.nombre,
        marca: l.marca,
        plataforma: l.plataforma,
        region: l.region,
        cantidad: l.cantidad,
        precio_unitario_historico: l.precio_unit,
        subtotal_linea: l.precio_unit * l.cantidad,
        es_simulado: l.es_demo,
      })),
      historial: [],
    };
  }

  exigirSesion();
  const datos = await apiFetch(`/api/account/orders/${encodeURIComponent(clave)}`);
  return {
    pedido: datos?.pedido ?? datos,
    lineas: Array.isArray(datos?.lineas) ? datos.lineas : [],
    historial: Array.isArray(datos?.historial) ? datos.historial : [],
  };
}

/**
 * POST /api/orders/:id/cancel — `sp_cancelar_pedido` (reintegra stock y libera
 * códigos). Propaga el error REAL de SQL Server (p. ej. «ya fue cancelado»).
 *
 * @param {number|string} id
 * @param {string} [motivo]
 * @returns {Promise<{ok:boolean, pedido_id?:any, estado?:string}>}
 */
export async function cancelOrder(id, motivo) {
  const clave = String(id ?? '').trim();
  if (!clave) throw apiError(400, 'Falta el número de pedido.', 'PEDIDO_REQUERIDO');
  const razon = String(motivo ?? 'Cancelación solicitada').trim() || 'Cancelación solicitada';

  if (!api.apiMode) {
    await delay();
    const pedido = db.pedidos.find((p) => String(p.pedidoId) === clave);
    if (!pedido) throw apiError(404, `No encontramos el pedido ${clave}.`, 'PEDIDO_INEXISTENTE');
    if (pedido.estado === 'Cancelado') {
      throw new Error('El pedido ya fue cancelado y su inventario ya fue reintegrado.');
    }
    if (!ESTADOS_CANCELABLES.includes(pedido.estado)) {
      throw new Error('No se permite cancelar un pedido que ya fue enviado o entregado.');
    }
    for (const linea of pedido.lineas) {
      const hallado = buscarVariante(linea.sku);
      if (hallado) {
        hallado.variante.stock += linea.cantidad;
        hallado.producto.stock = hallado.producto.variantes[0]?.stock ?? hallado.producto.stock;
      }
    }
    pedido.estado = 'Cancelado';
    pedido.motivoCancelacion = razon;
    return { ok: true, pedido_id: pedido.pedidoId, estado: 'Cancelado' };
  }

  exigirSesion();
  const datos = await apiFetch(`/api/orders/${encodeURIComponent(clave)}/cancel`, {
    method: 'POST',
    body: { motivo: razon },
  });
  return { ok: Boolean(datos?.ok ?? true), pedido_id: datos?.pedido_id ?? clave, estado: datos?.estado ?? 'Cancelado' };
}

/**
 * GET /api/account/library — `sp_biblioteca_digital_cliente`.
 * Solo aparecen pedidos `Enviado`/`Entregado` con código `Entregado`.
 *
 * @returns {Promise<object[]>} items
 */
export async function fetchLibrary() {
  if (!api.apiMode) {
    await delay();
    const items = [];
    for (const pedido of db.pedidos) {
      if (!ESTADOS_REVELADOS.includes(pedido.estado)) continue;
      for (const linea of pedido.lineas) {
        items.push({
          pedido_id: pedido.pedidoId,
          fecha_pedido: pedido.creado,
          estado_actual: pedido.estado,
          producto_id: linea.productId,
          sku: linea.sku,
          producto_nombre: linea.nombre,
          plataforma: linea.plataforma,
          region: linea.region,
          codigo_id: `CD-${linea.sku}`,
          codigo_protegido: `VX-${linea.sku.replace(/^VX-/, '')}-DEMO`,
          fecha_asignacion: pedido.creado,
          es_simulado: linea.es_demo,
        });
      }
    }
    return items;
  }
  exigirSesion();
  const datos = await apiFetch('/api/account/library');
  return Array.isArray(datos?.items) ? datos.items : Array.isArray(datos) ? datos : [];
}

/**
 * POST /api/products/:id/reviews — `sp_crear_resena`.
 * Propaga el error REAL de SQL Server si la reseña está duplicada o si el
 * cliente no tiene un pedido Enviado/Entregado con ese producto.
 *
 * @param {string|number} productId
 * @param {number} calificacion 1–5
 * @param {string} comentario
 * @returns {Promise<object>} reseña creada
 */
export async function createReview(productId, calificacion, comentario) {
  const nota = Math.trunc(Number(calificacion));
  const texto = String(comentario ?? '').trim();
  if (!Number.isFinite(nota) || nota < 1 || nota > 5) {
    throw apiError(400, 'La calificación debe estar entre 1 y 5 estrellas.', 'CALIFICACION_INVALIDA');
  }
  if (!texto) throw apiError(400, 'Escribí un comentario para tu reseña.', 'COMENTARIO_REQUERIDO');
  const clave = String(productId ?? '').trim();
  if (!clave) throw apiError(400, 'Falta el producto de la reseña.', 'PRODUCTO_REQUERIDO');

  if (!api.apiMode) {
    await delay();
    const producto = buscarProducto(clave) || db.productos.find((p) => p.sku === clave);
    if (!producto) throw apiError(404, `No encontramos el producto ${clave}.`, 'PRODUCTO_INEXISTENTE');
    if (db.resenasPropias.has(`${producto.id}|${producto.sku}`)) {
      throw new Error('Ya registraste una reseña para este producto (restricción UNIQUE producto_id + cliente_id).');
    }
    db.resenasPropias.add(`${producto.id}|${producto.sku}`);
    const resena = {
      autor: getCurrentUser()?.nombre_completo || 'Cliente VÓRTEX',
      estrellas: nota,
      comentario: texto,
      fecha: new Date().toISOString().slice(0, 10),
    };
    return resena;
  }

  exigirSesion();
  const datos = await apiFetch(`/api/products/${encodeURIComponent(clave)}/reviews`, {
    method: 'POST',
    body: { calificacion: nota, comentario: texto },
  });
  return datos?.resena ?? datos;
}

/**
 * URL del comprobante imprimible del pedido (`GET /api/account/orders/:id/print`,
 * `text/html` con `@media print`). En modo mock se genera un Blob HTML local.
 *
 * @param {number|string} id
 * @returns {Promise<string>} URL para abrir en una pestaña nueva
 */
export async function getOrderPrintUrl(id) {
  const clave = String(id ?? '').trim();
  if (!clave) throw apiError(400, 'Falta el número de pedido.', 'PEDIDO_REQUERIDO');

  if (api.apiMode) {
    exigirSesion();
    const origen = typeof globalThis.location !== 'undefined' && globalThis.location.origin
      ? globalThis.location.origin
      : '';
    const ruta = `${origen}/api/account/orders/${encodeURIComponent(clave)}/print`;
    // Se descarga el HTML con la misma autenticación (cookie + Bearer) y se
    // sirve como Blob URL: así funciona tanto si la sesión va por cookie
    // HttpOnly como si va por token, sin depender de `?access_token=`.
    try {
      const respuesta = await apiFetch(`/api/account/orders/${encodeURIComponent(clave)}/print`, { raw: true });
      return blobUrl(respuesta.texto, 'text/html;charset=utf-8');
    } catch (error) {
      if (Number(error?.status) === 401 || Number(error?.status) === 403) throw error;
      // si el navegador no puede leer el cuerpo, se abre la ruta directa
      return ruta;
    }
  }

  const detalle = await fetchOrderDetail(clave);
  const pedido = detalle.pedido || {};
  const lineas = Array.isArray(detalle.lineas) ? detalle.lineas : [];
  const filas = lineas
    .map(
      (l) => `<tr><td>${escaparHtml(l.sku ?? '')}</td><td>${escaparHtml(l.producto_nombre ?? l.nombre ?? '')}</td>
      <td class="n">${l.cantidad ?? 0}</td><td class="n">${formatCRC(l.precio_unitario_historico ?? 0)}</td>
      <td class="n">${formatCRC(l.subtotal_linea ?? 0)}</td></tr>`,
    )
    .join('');
  const html = `<!DOCTYPE html><html lang="es-CR"><head><meta charset="utf-8">
<title>Comprobante ${escaparHtml(clave)} · VÓRTEX</title>
<style>
  body{font-family:Georgia,serif;background:#FFFFFF;color:#0A0E1A;margin:0;padding:32px}
  .hoja{max-width:720px;margin:0 auto;background:#FFFFFF;border:2px solid #0A0E1A;padding:28px}
  h1{font-family:'Oswald',sans-serif;font-size:22px;letter-spacing:.06em;margin:0 0 4px}
  .mono{font-family:ui-monospace,monospace;font-size:12px;letter-spacing:.08em}
  table{width:100%;border-collapse:collapse;margin-top:18px}
  th,td{border-bottom:1px solid rgba(10,14,26,.25);padding:7px 8px;text-align:left;font-size:13px}
  th{font-family:ui-monospace,monospace;font-size:11px;text-transform:uppercase;letter-spacing:.1em}
  td.n,th.n{text-align:right;font-family:ui-monospace,monospace}
  .tot{margin-top:16px;text-align:right;font-family:ui-monospace,monospace;font-size:15px}
  button{margin-top:20px;font-family:'Oswald',sans-serif;text-transform:uppercase;letter-spacing:.08em;
    background:#0A0E1A;color:#FFFFFF;border:0;border-radius:999px;padding:10px 22px;cursor:pointer}
  @media print{body{background:#FFFFFF;padding:0}.hoja{border:0;background:#FFFFFF}button{display:none}}
</style></head><body><div class="hoja">
<p class="mono">VÓRTEX · TIENDA DE CLAVES DIGITALES · ₡ CRC</p>
<h1>Comprobante de pedido</h1>
<p class="mono">Pedido #${escaparHtml(String(pedido.pedido_id ?? clave))} ·
Estado ${escaparHtml(String(pedido.estado_actual ?? '—'))} ·
Fecha ${escaparHtml(String(pedido.fecha_pedido ?? '').slice(0, 19).replace('T', ' '))}</p>
<table><thead><tr><th>SKU</th><th>Producto</th><th class="n">Cant.</th><th class="n">Precio</th><th class="n">Subtotal</th></tr></thead>
<tbody>${filas || '<tr><td colspan="5">Este pedido no tiene líneas registradas.</td></tr>'}</tbody></table>
<div class="tot">Total: ${formatCRC(pedido.total ?? 0)}</div>
<button onclick="window.print()">Imprimir / Guardar PDF</button>
</div></body></html>`;
  return blobUrl(html, 'text/html;charset=utf-8');
}

/** Crea un Blob URL temporal (con revocación diferida). */
function blobUrl(contenido, tipo) {
  const BlobCtor = globalThis.Blob;
  const URLobj = globalThis.URL;
  if (typeof BlobCtor !== 'function' || !URLobj || typeof URLobj.createObjectURL !== 'function') {
    return `data:${tipo},${encodeURIComponent(contenido)}`;
  }
  const url = URLobj.createObjectURL(new BlobCtor([contenido], { type: tipo }));
  if (typeof setTimeout === 'function') setTimeout(() => URLobj.revokeObjectURL(url), 600000);
  return url;
}

/** Escapa texto para inyectar en HTML impreso. */
function escaparHtml(texto) {
  return String(texto ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

/* ══════════════════════════════════════════════════════════════════════════
   FASE 2 · Panel administrador (SIEMPRE requieren rol ADMIN)
   Contrato: docs/BACKEND_CONTRACT.md §2.3 (admin) y §2.4 (reportes)
   ══════════════════════════════════════════════════════════════════════════ */

/** Verifica sesión ADMIN antes de tocar `/api/admin/*`. */
function exigirAdmin() {
  const user = getCurrentUser();
  if (!user) throw apiError(401, 'Iniciá sesión en #acceso con una cuenta de administrador.', 'SIN_SESION');
  if (String(user.rol).toUpperCase() !== 'ADMIN') {
    throw apiError(403, 'Acceso restringido: esta sección requiere rol ADMIN.', 'SIN_PERMISO');
  }
  if (!api.apiMode) throw apiError(503, 'El panel administrador requiere el backend activo.', 'SIN_BACKEND');
  return user;
}

/** Devuelve la lista de un payload envolvente (`{marcas:[...]}`) o el array crudo. */
function listaDe(datos, ...claves) {
  if (Array.isArray(datos)) return datos;
  for (const clave of claves) {
    if (Array.isArray(datos?.[clave])) return datos[clave];
  }
  if (Array.isArray(datos?.filas)) return datos.filas;
  if (Array.isArray(datos?.items)) return datos.items;
  return [];
}

/**
 * GET /api/admin/summary — `vw_inventario_critico` + `vw_resumen_comercial` + R6.
 * @returns {Promise<{ventas_netas:number, utilidad_bruta:number, pedidos:number,
 *   bajo_minimo:number, alertas:object[]}>}
 */
export async function adminFetchSummary() {
  exigirAdmin();
  const datos = await apiFetch('/api/admin/summary');
  const alertas = listaDe(datos, 'alertas', 'inventario_critico', 'criticos');
  const resumen = datos?.resumen ?? datos?.totales ?? datos ?? {};
  const numero = (...claves) => {
    for (const clave of claves) {
      const valor = Number(resumen?.[clave]);
      if (Number.isFinite(valor)) return valor;
    }
    return 0;
  };
  return {
    ventas_netas: crc(numero('ventas_netas', 'ingresos_mercancia', 'total_ventas', 'ventas')),
    utilidad_bruta: crc(numero('utilidad_bruta', 'utilidad', 'margen')),
    pedidos: crc(numero('pedidos', 'total_pedidos', 'cantidad_pedidos')),
    bajo_minimo: crc(numero('bajo_minimo', 'productos_bajo_minimo', 'criticos')) || alertas.length,
    ticket_promedio: crc(numero('ticket_promedio', 'ticket')),
    alertas,
    crudo: datos,
  };
}

/* ── Marcas ──────────────────────────────────────────────────────────────── */

/** GET /api/admin/brands — `sp_marca_crud` (`LISTAR`). */
export async function adminFetchBrands() {
  exigirAdmin();
  const datos = await apiFetch('/api/admin/brands');
  return listaDe(datos, 'marcas', 'brands');
}

/**
 * POST /api/admin/brands | PUT /api/admin/brands/:id — `sp_marca_crud`.
 * @param {{marca_id?:number|string, id?:number|string, nombre:string, pais?:string, activo?:boolean}} payload
 * @returns {Promise<object>}
 */
export async function adminSaveBrand(payload = {}) {
  exigirAdmin();
  const id = payload.marca_id ?? payload.id;
  const cuerpo = {
    nombre: String(payload.nombre ?? '').trim(),
    pais: payload.pais == null ? null : String(payload.pais).trim(),
    activo: payload.activo == null ? true : Boolean(payload.activo),
  };
  if (!cuerpo.nombre) throw apiError(400, 'El nombre de la marca es obligatorio.', 'NOMBRE_REQUERIDO');
  if (id) {
    const datos = await apiFetch(`/api/admin/brands/${encodeURIComponent(id)}`, { method: 'PUT', body: cuerpo });
    return datos?.marca ?? datos;
  }
  const datos = await apiFetch('/api/admin/brands', { method: 'POST', body: cuerpo });
  return datos?.marca ?? datos;
}

/** DELETE /api/admin/brands/:id — `sp_marca_crud` (`DESACTIVAR`). */
export async function adminDeleteBrand(id) {
  exigirAdmin();
  const clave = String(id ?? '').trim();
  if (!clave) throw apiError(400, 'Falta la marca a desactivar.', 'ID_REQUERIDO');
  await apiFetch(`/api/admin/brands/${encodeURIComponent(clave)}`, { method: 'DELETE' });
  return { ok: true };
}

/* ── Categorías ──────────────────────────────────────────────────────────── */

/** GET /api/admin/categories — `sp_categoria_crud` (`LISTAR`). */
export async function adminFetchCategories() {
  exigirAdmin();
  const datos = await apiFetch('/api/admin/categories');
  return listaDe(datos, 'categorias', 'categories');
}

/**
 * POST /api/admin/categories | PUT /api/admin/categories/:id — `sp_categoria_crud`.
 * @param {{categoria_id?:number|string, id?:number|string, nombre:string, descripcion?:string, activo?:boolean}} payload
 * @returns {Promise<object>}
 */
export async function adminSaveCategory(payload = {}) {
  exigirAdmin();
  const id = payload.categoria_id ?? payload.id;
  const cuerpo = {
    nombre: String(payload.nombre ?? '').trim(),
    descripcion: payload.descripcion == null ? null : String(payload.descripcion).trim(),
    activo: payload.activo == null ? true : Boolean(payload.activo),
  };
  if (!cuerpo.nombre) throw apiError(400, 'El nombre de la categoría es obligatorio.', 'NOMBRE_REQUERIDO');
  if (id) {
    const datos = await apiFetch(`/api/admin/categories/${encodeURIComponent(id)}`, { method: 'PUT', body: cuerpo });
    return datos?.categoria ?? datos;
  }
  const datos = await apiFetch('/api/admin/categories', { method: 'POST', body: cuerpo });
  return datos?.categoria ?? datos;
}

/** DELETE /api/admin/categories/:id — `sp_categoria_crud` (`DESACTIVAR`). */
export async function adminDeleteCategory(id) {
  exigirAdmin();
  const clave = String(id ?? '').trim();
  if (!clave) throw apiError(400, 'Falta la categoría a desactivar.', 'ID_REQUERIDO');
  await apiFetch(`/api/admin/categories/${encodeURIComponent(clave)}`, { method: 'DELETE' });
  return { ok: true };
}

/* ── Productos ───────────────────────────────────────────────────────────── */

/**
 * GET /api/admin/products — `sp_admin_listar_productos`
 * (`q`, `activo`, `categoria_id`, `marca_id`).
 * @param {{q?:string, activo?:boolean|string, categoria_id?:number, marca_id?:number}} [params]
 * @returns {Promise<object[]>} filas completas (activas e inactivas)
 */
export async function adminFetchProducts(params = {}) {
  exigirAdmin();
  const activo = params.activo;
  const datos = await apiFetch('/api/admin/products', {
    params: {
      q: params.q,
      activo: activo === '' || activo == null ? undefined : activo === true || activo === 'true' ? 'true' : 'false',
      categoria_id: params.categoria_id,
      marca_id: params.marca_id,
    },
  });
  return listaDe(datos, 'productos');
}

/**
 * POST /api/admin/products — `sp_crear_producto` (OUTPUT).
 * @param {object} payload
 * @returns {Promise<object>}
 */
export async function adminCreateProduct(payload = {}) {
  exigirAdmin();
  const cuerpo = {
    sku: String(payload.sku ?? '').trim(),
    nombre: String(payload.nombre ?? '').trim(),
    descripcion: payload.descripcion == null ? null : String(payload.descripcion),
    requisitos: payload.requisitos == null ? null : String(payload.requisitos),
    marca_id: Number(payload.marca_id) || undefined,
    categoria_id: Number(payload.categoria_id) || undefined,
    tipo_producto_id: Number(payload.tipo_producto_id ?? payload.tipo_id) || undefined,
    plataforma_id: Number(payload.plataforma_id) || undefined,
    region_id: Number(payload.region_id) || undefined,
    precio_actual: Number(payload.precio_actual ?? payload.precio) || 0,
    precio_anterior: payload.precio_anterior == null || payload.precio_anterior === '' ? undefined : Number(payload.precio_anterior),
    costo_actual: Number(payload.costo_actual ?? payload.costo) || 0,
    existencia_inicial: Number(payload.existencia_inicial ?? payload.existencia ?? payload.stock) || 0,
    stock_minimo: Number(payload.stock_minimo) || 3,
    destacado: Boolean(payload.destacado),
    imagen_url: payload.imagen_url || undefined,
  };
  if (!cuerpo.sku) throw apiError(400, 'El SKU es obligatorio.', 'SKU_REQUERIDO');
  if (!cuerpo.nombre) throw apiError(400, 'El nombre del producto es obligatorio.', 'NOMBRE_REQUERIDO');
  const datos = await apiFetch('/api/admin/products', { method: 'POST', body: cuerpo });
  return datos?.producto ?? datos;
}

/**
 * PUT /api/admin/products/:id — `sp_actualizar_producto` (audita precios).
 * @param {number|string} id
 * @param {object} payload
 * @returns {Promise<object>}
 */
export async function adminUpdateProduct(id, payload = {}) {
  exigirAdmin();
  const clave = String(id ?? '').trim();
  if (!clave) throw apiError(400, 'Falta el producto a actualizar.', 'ID_REQUERIDO');
  const cuerpo = {};
  const asignar = (destino, valor, numerico) => {
    if (valor === undefined) return;
    if (valor === '' || valor === null) return;
    cuerpo[destino] = numerico ? Number(valor) : valor;
  };
  asignar('nombre', payload.nombre, false);
  asignar('descripcion', payload.descripcion, false);
  asignar('precio_actual', payload.precio_actual ?? payload.precio, true);
  asignar('precio_anterior', payload.precio_anterior, true);
  asignar('costo_actual', payload.costo_actual ?? payload.costo, true);
  asignar('stock_minimo', payload.stock_minimo, true);
  if (payload.destacado !== undefined) cuerpo.destacado = Boolean(payload.destacado);
  if (payload.activo !== undefined) cuerpo.activo = Boolean(payload.activo);
  const datos = await apiFetch(`/api/admin/products/${encodeURIComponent(clave)}`, { method: 'PUT', body: cuerpo });
  return datos?.producto ?? datos;
}

/** DELETE /api/admin/products/:id — `sp_desactivar_producto`. */
export async function adminDeactivateProduct(id) {
  exigirAdmin();
  const clave = String(id ?? '').trim();
  if (!clave) throw apiError(400, 'Falta el producto a desactivar.', 'ID_REQUERIDO');
  await apiFetch(`/api/admin/products/${encodeURIComponent(clave)}`, { method: 'DELETE' });
  return { ok: true };
}

/* ── Clientes ────────────────────────────────────────────────────────────── */

/**
 * GET /api/admin/clients — `sp_cliente_listar` (`q`, `activo`).
 * @param {{q?:string, activo?:boolean|string}} [params]
 * @returns {Promise<object[]>}
 */
export async function adminFetchClients(params = {}) {
  exigirAdmin();
  const activo = params.activo;
  const datos = await apiFetch('/api/admin/clients', {
    params: {
      q: params.q,
      activo: activo === '' || activo == null ? undefined : activo === true || activo === 'true' ? 'true' : 'false',
    },
  });
  return listaDe(datos, 'clientes', 'clients');
}

/**
 * PUT /api/admin/clients/:id — `sp_cliente_actualizar`.
 * @param {number|string} id
 * @param {{nombre_completo:string, telefono?:string, activo?:boolean}} payload
 * @returns {Promise<object>}
 */
export async function adminUpdateClient(id, payload = {}) {
  exigirAdmin();
  const clave = String(id ?? '').trim();
  if (!clave) throw apiError(400, 'Falta el cliente a actualizar.', 'ID_REQUERIDO');
  const cuerpo = {
    nombre_completo: String(payload.nombre_completo ?? payload.nombre ?? '').trim(),
    telefono: payload.telefono == null ? null : String(payload.telefono).trim(),
    activo: payload.activo == null ? true : Boolean(payload.activo),
  };
  if (!cuerpo.nombre_completo) throw apiError(400, 'El nombre del cliente es obligatorio.', 'NOMBRE_REQUERIDO');
  const datos = await apiFetch(`/api/admin/clients/${encodeURIComponent(clave)}`, { method: 'PUT', body: cuerpo });
  return datos?.cliente ?? datos;
}

/* ── Inventario ──────────────────────────────────────────────────────────── */

/** GET /api/admin/inventory/critical — `vw_inventario_critico`. */
export async function adminFetchCriticalInventory() {
  exigirAdmin();
  const datos = await apiFetch('/api/admin/inventory/critical');
  return listaDe(datos, 'productos', 'alertas', 'criticos', 'inventario');
}

/**
 * GET /api/admin/inventory/movements — `sp_listar_movimientos_inventario`.
 * @param {{producto_id?:number, tipo?:string, top?:number}} [params]
 * @returns {Promise<object[]>}
 */
export async function adminFetchMovements(params = {}) {
  exigirAdmin();
  const datos = await apiFetch('/api/admin/inventory/movements', {
    params: { producto_id: params.producto_id, tipo: params.tipo, top: params.top ?? 100 },
  });
  return listaDe(datos, 'movimientos', 'movements');
}

/**
 * POST /api/admin/inventory/movements — `sp_registrar_movimiento_inventario`.
 * @param {{producto_id:number|string, tipo:string, cantidad:number, signo?:number,
 *          motivo:string}} payload
 * @returns {Promise<object>}
 */
export async function adminCreateMovement(payload = {}) {
  exigirAdmin();
  const productoId = Number(payload.producto_id ?? payload.productoId);
  const cantidad = Math.trunc(Number(payload.cantidad));
  if (!Number.isFinite(productoId) || productoId <= 0) {
    throw apiError(400, 'Elegí un producto válido para el movimiento.', 'PRODUCTO_REQUERIDO');
  }
  if (!Number.isFinite(cantidad) || cantidad === 0) {
    throw apiError(400, 'La cantidad del movimiento debe ser un entero distinto de cero.', 'CANTIDAD_INVALIDA');
  }
  const cuerpo = {
    producto_id: productoId,
    tipo: String(payload.tipo ?? '').trim() || 'Ajuste',
    cantidad: Math.abs(cantidad),
    motivo: String(payload.motivo ?? '').trim() || 'Movimiento manual desde el panel',
    signo: payload.signo == null ? undefined : Number(payload.signo),
  };
  const datos = await apiFetch('/api/admin/inventory/movements', { method: 'POST', body: cuerpo });
  return datos?.movimiento ?? datos;
}

/* ── Pedidos ─────────────────────────────────────────────────────────────── */

/**
 * GET /api/admin/orders — `sp_reporte_r10` (`estado`, `desde`, `hasta`, `cliente_id`).
 * @param {{estado?:string, desde?:string, hasta?:string, cliente_id?:number}} [params]
 * @returns {Promise<object[]>}
 */
export async function adminFetchOrders(params = {}) {
  exigirAdmin();
  const datos = await apiFetch('/api/admin/orders', {
    params: { estado: params.estado, desde: params.desde, hasta: params.hasta, cliente_id: params.cliente_id },
  });
  return listaDe(datos, 'pedidos', 'filas');
}

/**
 * GET /api/admin/orders/:id — `sp_obtener_detalle_pedido`.
 * @param {number|string} id
 * @returns {Promise<{pedido:object, lineas:object[], historial:object[]}>}
 */
export async function adminFetchOrderDetail(id) {
  exigirAdmin();
  const clave = String(id ?? '').trim();
  if (!clave) throw apiError(400, 'Falta el número de pedido.', 'PEDIDO_REQUERIDO');
  const datos = await apiFetch(`/api/admin/orders/${encodeURIComponent(clave)}`);
  return {
    pedido: datos?.pedido ?? datos,
    lineas: Array.isArray(datos?.lineas) ? datos.lineas : [],
    historial: Array.isArray(datos?.historial) ? datos.historial : [],
  };
}

/**
 * PUT /api/admin/orders/:id/status — `sp_cambiar_estado_pedido`.
 * Propaga el error REAL de SQL Server si la transición es inválida (THROW 500xx).
 *
 * @param {number|string} id
 * @param {string} estado_nuevo `En preparacion` | `Enviado` | `Entregado` | `Cancelado`
 * @param {string} [observacion]
 * @returns {Promise<object>}
 */
export async function adminChangeOrderStatus(id, estado_nuevo, observacion) {
  exigirAdmin();
  const clave = String(id ?? '').trim();
  if (!clave) throw apiError(400, 'Falta el número de pedido.', 'PEDIDO_REQUERIDO');
  const estado = String(estado_nuevo ?? '').trim();
  if (!estado) throw apiError(400, 'Elegí el estado nuevo del pedido.', 'ESTADO_REQUERIDO');
  const datos = await apiFetch(`/api/admin/orders/${encodeURIComponent(clave)}/status`, {
    method: 'PUT',
    body: { estado_nuevo: estado, observacion: observacion == null ? null : String(observacion) },
  });
  return datos?.pedido ?? datos;
}

/* ── Auditoría ───────────────────────────────────────────────────────────── */

/**
 * GET /api/admin/audit — `sp_auditoria_listar` (`tipo`: precios|estados|ambas).
 * @param {'precios'|'estados'|'ambas'} [tipo]
 * @param {number} [top]
 * @returns {Promise<{precios:object[], estados:object[]}>}
 */
export async function adminFetchAudit(tipo = 'ambas', top = 100) {
  exigirAdmin();
  const datos = await apiFetch('/api/admin/audit', { params: { tipo, top } });
  return {
    precios: listaDe(datos, 'precios', 'auditoria_precios'),
    estados: listaDe(datos, 'estados', 'auditoria_estados'),
    crudo: datos,
  };
}

/* ── Reportes R1–R10 ─────────────────────────────────────────────────────── */

/** Query params que entiende cada reporte (contrato §2.4). */
const REPORT_PARAMS = {
  r1: ['anio', 'top', 'pedidos_minimos'],
  r2: ['anio'],
  r3: ['anio'],
  r4: ['anio'],
  r5: ['anio', 'modo'],
  r6: [],
  r7: ['agrupar_por', 'anio'],
  r8: ['desde', 'hasta'],
  r9: ['anio'],
  r10: ['estado', 'desde', 'hasta', 'cliente_id'],
};

/** Limpia los parámetros según el reporte (descarta los que no aplican). */
function paramsReporte(reportId, params = {}) {
  const permitidos = REPORT_PARAMS[String(reportId).toLowerCase()];
  const limpio = {};
  const lista = permitidos || Object.keys(params || {});
  for (const clave of lista) {
    const valor = params?.[clave];
    if (valor === undefined || valor === null || valor === '') continue;
    limpio[clave] = valor;
  }
  return limpio;
}

/**
 * GET /api/reports/:id — `sp_reporte_rN` → `{ reporte, columnas, filas }`.
 * R5 devuelve además `por_unidades` y `por_ingresos`.
 *
 * @param {string} reportId `r1` … `r10`
 * @param {object} [params] `anio`, `top`, `desde`, `hasta`, `estado`, `agrupar_por`, `modo`…
 * @returns {Promise<{reporte:string, columnas:string[], filas:object[], por_unidades?:object, por_ingresos?:object}>}
 */
export async function adminFetchReport(reportId, params = {}) {
  exigirAdmin();
  const id = String(reportId ?? '').trim().toLowerCase();
  if (!REPORT_PARAMS[id]) throw apiError(400, `Reporte desconocido: ${reportId}.`, 'REPORTE_INVALIDO');
  const datos = await apiFetch(`/api/reports/${id}`, { params: paramsReporte(id, params) });
  const columnas = Array.isArray(datos?.columnas) ? datos.columnas : [];
  const filas = Array.isArray(datos?.filas) ? datos.filas : listaDe(datos, 'resultados');
  return {
    reporte: datos?.reporte ?? id,
    columnas: columnas.length ? columnas : filas.length ? Object.keys(filas[0]) : [],
    filas,
    por_unidades: datos?.por_unidades ?? null,
    por_ingresos: datos?.por_ingresos ?? null,
    crudo: datos,
  };
}

/**
 * URL de exportación CSV del reporte (`GET /api/reports/:id/csv?...`).
 * El `Authorization: Bearer` se resuelve con `downloadReportCsv()`; este helper
 * sirve para un `<a href download>` cuando la sesión va por cookie HttpOnly.
 *
 * @param {string} reportId
 * @param {object} [params]
 * @returns {string} URL absoluta
 */
export function adminReportCsvUrl(reportId, params = {}) {
  const id = String(reportId ?? '').trim().toLowerCase();
  if (!REPORT_PARAMS[id]) throw apiError(400, `Reporte desconocido: ${reportId}.`, 'REPORTE_INVALIDO');
  const origen = typeof globalThis.location !== 'undefined' && globalThis.location.origin ? globalThis.location.origin : '';
  const consulta = new URLSearchParams();
  for (const [clave, valor] of Object.entries(paramsReporte(id, params))) consulta.set(clave, String(valor));
  const cadena = consulta.toString();
  return `${origen}/api/reports/${id}/csv${cadena ? `?${cadena}` : ''}`;
}

/**
 * Descarga REAL del CSV con `fetch` + header `Authorization` (necesario cuando
 * la sesión va por token en `sessionStorage`, no por cookie).
 *
 * @param {string} reportId
 * @param {object} [params]
 * @returns {Promise<{blob:Blob, filename:string, url:string}>}
 */
export async function downloadReportCsv(reportId, params = {}) {
  exigirAdmin();
  const id = String(reportId ?? '').trim().toLowerCase();
  if (!REPORT_PARAMS[id]) throw apiError(400, `Reporte desconocido: ${reportId}.`, 'REPORTE_INVALIDO');
  const url = adminReportCsvUrl(id, params);
  const cabeceras = { Accept: 'text/csv' };
  const token = sesionGet(TOKEN_KEY);
  if (token) cabeceras.Authorization = `Bearer ${token}`;
  let res;
  try {
    res = await fetch(url, { method: 'GET', credentials: 'include', headers: cabeceras, cache: 'no-store' });
  } catch (error) {
    throw apiError(0, `No pudimos descargar el CSV: ${error?.message || error}.`, 'NETWORK');
  }
  if (!res.ok) throw apiError(res.status, await leerMensajeError(res));
  const texto = await res.text();
  const disposicion = res.headers.get('content-disposition') || '';
  const coincidencia = /filename="?([^";]+)"?/i.exec(disposicion);
  const filename = coincidencia ? coincidencia[1] : `vortex_reporte_${id}.csv`;
  const BlobCtor = globalThis.Blob;
  const blob = typeof BlobCtor === 'function'
    ? new BlobCtor([texto], { type: 'text/csv;charset=utf-8' })
    : texto;
  return { blob, filename, url, texto };
}
