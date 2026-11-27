/**
 * VÓRTEX · `frontend/js/data_adapter.js` (W4)
 *
 * Capa de datos del frontend. En modo standalone devuelve mocks coherentes
 * (12 productos ficticios, carrito, promociones, envío y checkout atómico).
 * En producción cada función se reemplaza 1-a-1 por una Server Function de
 * Leptos / endpoint de Axum que invoca el procedimiento almacenado indicado.
 *
 * Contrato: docs/CONTRACT.md §2 (formato Product / Cart) y §3 (API).
 * Reglas: docs/WORKER_SPEC.md §6 (no hay lógica de negocio crítica acá; el
 * mock SOLO simula al backend, la fuente de verdad es SQL Server).
 *
 * No usa DOM: es importable desde Node (tests) y desde el navegador.
 */

/* ══════════════════════════════════════════════════════════════════════════
   Constantes del catálogo (etiquetas exactas de la spec §6)
   ══════════════════════════════════════════════════════════════════════════ */

/** Categorías EXACTAS usadas en Hero, Pasillo, Lista y Filtros.
 *  @type {string[]} */
export const CATEGORIES = ['Game Keys', 'Gift Cards', 'Skins', 'DLC', 'Cuentas Demo', 'Monedas'];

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

/** Direcciones mock del cliente autenticado (≙ `sp_listar_direcciones`). */
const DIRECCIONES_MOCK = [
  { id: 'DIR-001', nombre: 'Casa · San Pedro' },
  { id: 'DIR-002', nombre: 'Oficina · Cartago' },
];

/** Clave de persistencia del carrito en `localStorage`. */
const CART_KEY = 'vortex.cart';

/** Latencia simulada del backend (ms). Spec §3: 80–200 ms. */
const LATENCIA_MIN = 80;
const LATENCIA_MAX = 200;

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
    acento: '#0038A8',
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
    acento: '#0038A8',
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
    acento: '#0038A8',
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
    acento: '#C83E2B',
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
};

/** Completa la variante por defecto en los campos de conveniencia del Product. */
function hidratar(producto) {
  const variantes = (producto.variantes || []).map((v) => ({ ...v }));
  const porDefecto = variantes[0];
  return {
    ...producto,
    variantes,
    plataforma: producto.plataforma || porDefecto?.plataforma || null,
    region: producto.region || porDefecto?.region || null,
    sku: producto.sku || porDefecto?.sku || null,
    precio: producto.precio,
    stock: porDefecto ? porDefecto.stock : 0,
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
 * @param {{q?: string, categoria?: string, marca?: string, plataforma?: string,
 *          region?: string, precioMin?: number|string, precioMax?: number|string,
 *          soloOfertas?: boolean}} [filters]
 * @returns {Promise<object[]>} Product[]
 * @see sp_buscar_productos
 * @leptos `fetch_catalog(filters: CatalogFilters) -> Result<Vec<Product>, ServerFnError>`
 */
export async function fetchCatalog(filters = {}) {
  await delay();
  const q = normalizar(filters.q ?? '').trim();
  const categoria = String(filters.categoria ?? '').trim();
  const marca = String(filters.marca ?? '').trim();
  const plataforma = String(filters.plataforma ?? '').trim();
  const region = String(filters.region ?? '').trim();
  const precioMin = filters.precioMin === '' || filters.precioMin == null ? null : Number(filters.precioMin);
  const precioMax = filters.precioMax === '' || filters.precioMax == null ? null : Number(filters.precioMax);
  const soloOfertas = Boolean(filters.soloOfertas);

  const resultado = [];
  for (const producto of db.productos) {
    if (soloOfertas && !producto.en_oferta) continue;
    if (categoria && producto.categoria !== categoria) continue;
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
  await delay();
  const producto = buscarProducto(id);
  if (!producto) throw new Error(`No encontramos el producto ${id}.`);
  return publicarDetalle(producto);
}

/**
 * Facetas reales para los selects de la vista lista (espejo de `sp_facetas_catalogo`).
 *
 * @returns {Promise<{marcas: string[], plataformas: string[], regiones: string[], precioMin: number, precioMax: number}>}
 * @see sp_facetas_catalogo
 * @leptos `fetch_facets() -> Result<Facets, ServerFnError>`
 */
export async function fetchFacets() {
  await delay();
  const marcas = [...new Set(db.productos.map((p) => p.marca))].sort((a, b) => a.localeCompare(b, 'es'));
  const plataformas = [...new Set(db.productos.flatMap((p) => p.variantes.map((v) => v.plataforma)))].filter(
    (p) => PLATFORMS.includes(p),
  );
  const regiones = [...new Set(db.productos.flatMap((p) => p.variantes.map((v) => v.region)))].filter((r) =>
    REGIONS.includes(r),
  );
  const precios = db.productos.flatMap((p) => p.variantes.map((v) => v.precio));
  return {
    marcas,
    plataformas,
    regiones,
    precioMin: precios.length ? Math.min(...precios) : 0,
    precioMax: precios.length ? Math.max(...precios) : 0,
  };
}

/**
 * Devuelve el carrito actual (espejo de `sp_carrito_obtener`).
 *
 * @returns {Promise<object>} Cart
 * @see sp_carrito_obtener
 * @leptos `fetch_cart() -> Result<Cart, ServerFnError>`
 */
export async function fetchCart() {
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
  await delay();
  return clone(ZONAS_ENVIO);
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
  await delay();
  const persistido = leerCarrito();
  const carrito = construirCarrito(persistido);
  const errores = [];

  if (payload.direccionId && !DIRECCIONES_MOCK.some((d) => d.id === payload.direccionId)) {
    errores.push('La dirección seleccionada no pertenece al cliente.');
  }
  if (!payload.direccionId) errores.push('Seleccioná una dirección de entrega.');
  if (!PAYMENT_METHODS.includes(payload.metodoPago)) errores.push('Método de pago no soportado.');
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

  const zona = payload.zonaEnvio || carrito.zona;
  const pedidoId = `VX-${new Date().toISOString().slice(0, 10).replace(/-/g, '')}-${1000 + Math.floor(Math.random() * 9000)}`;
  const total = Math.max(0, carrito.subtotal - carrito.descuento + (carrito.lineas.length ? (ZONAS_ENVIO.find((z) => z.id === zona)?.tarifa ?? 0) : 0));
  db.pedidos.push({
    pedidoId,
    lineas: clone(carrito.lineas),
    total,
    estado: 'Confirmado',
    metodoPago: payload.metodoPago,
    direccionId: payload.direccionId,
    zona,
    creado: new Date().toISOString(),
  });

  // El pedido reserva las claves: el carrito queda vacío y conserva zona.
  guardarCarrito({ version: 1, lineas: [], promoCode: null, zona });
  return { pedidoId, estado: 'Confirmado', total };
}
