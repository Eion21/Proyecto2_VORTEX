/* ==========================================================================
   VÓRTEX · frontend/js/three_gallery.js  —  W3
   Pasillo 3D curvo (Three.js 0.160.0). Implementa docs/WORKER_SPEC.md §4
   (4.1 escena/renderer/cámara, 4.2 slots y capas, 4.3 controles y glides)
   y la firma de docs/CONTRACT.md §3.

   COMPOSICIÓN DE CÁMARA (una sola fórmula, explicada):
     - La cámara siempre vive sobre el "círculo de marcha" en coordenadas
       polares:  position = ( r·cos(th), y, r·sin(th) ).
     - Dirección base: se camina en sentido HORARIO, así que la base es
       -tangente:  b(th) = (sin th, 0, -cos th).   Con th = 0 la cámara está
       en (+r, y, 0) mirando hacia -Z: el eje de pantalla "derecha" es +X.
       => la pared EXTERIOR (radio 18) cae a la DERECHA y el PILAR INTERIOR
          (radio 12.2) a la IZQUIERDA, como exige la spec §4.2.
     - yaw rota la base alrededor de +Y con signo invertido (R_y(-yaw)), de
       modo que los yaw de la spec apuntan a la pared que corresponde:
         yaw = 0    → a lo largo del pasillo (tangencial).
         yaw = +π/2 → RADIAL HACIA AFUERA  (pared exterior, derecha).
         yaw = -π/2 → RADIAL HACIA ADENTRO (pilar interior, izquierda).
       => las poses de foco (yaw ±π/2) miran la portada del slot, que está
          en el mismo ángulo th, de frente.
     - pitch inclina sobre el plano horizontal:  dir = (fwd.x·cos p, sin p, fwd.z·cos p).
     - En foco la cámara se coloca a la MISMA th del slot y a distancia
       4.26 m de la pared, con pitch 0, así la portada queda centrada en
       horizontal (su centro queda ~0.5 m sobre la cámara, por diseño).
     - Para enfocar usamos el delta angular más corto (wrap a (-π, π]) para
       que el glide nunca dé la vuelta larga.
   ========================================================================== */

import * as THREE from 'three';
import { renderCover } from './covers.js';

/* ------------------------------------------------------------------ */
/* Constantes exactas (spec §4.2 / §4.3)                               */
/* ------------------------------------------------------------------ */
const TAU = Math.PI * 2;

const PW = 1.36;
const PH = 1.83;
const PY = 1.95;

const OUTER_SLOTS = 36;
const OUTER_R = 17.98;
const INNER_SLOTS = 24;
const INNER_R = 12.22;

const WALK_POSE = Object.freeze({ r: 15.6, yaw: -0.30, y: 1.92, pitch: -0.12 });
const FOCUS_OUTER = Object.freeze({ r: 18 - 4.26, yaw: Math.PI / 2, y: PY - 0.52, pitch: 0 });
const FOCUS_INNER = Object.freeze({ r: 12.2 + 4.26, yaw: -Math.PI / 2, y: PY - 0.52, pitch: 0 });

const HINT_WALK = 'SCROLL O ARRASTRÁ PARA CAMINAR · CLIC EN UNA PORTADA PARA ACERCARTE';
const HINT_FOCUS = 'CLIC PARA ABRIR FICHA · ESC PARA VOLVER';

const STEP = TAU / 36;             // paso de ←/→
const GLIDE_MS = 950;              // glide de foco / regreso
const WHEEL_SENS = 0.0016;         // target += -deltaY * sens
const WHEEL_LINE_MULT = 33;        // deltaMode === 1
const DRAG_SENS = 0.0022;          // rad/px escritorio
const DRAG_SENS_COARSE = 0.0042;   // rad/px móvil
const DRAG_THRESHOLD = 6;          // px
const TH_TAU = 0.36;               // suavizado th (~0.8 s de inercia)

const C_BG = '#0A0E1A';      // fondo/niebla de la escena
const C_CYAN = '#00E5FF';    // marco estándar + acentos
const C_MAGENTA = '#FF2D7A'; // marco ofertas / Skins
const C_YELLOW = '#FFD84D';  // marco destacados + precio
const C_LINE = '#2B3A5C';    // hairlines / borde
const C_PANEL = '#111A2E';   // fondo de portada de respaldo y fichas
const C_TEXT = '#F2F5FF';    // texto principal
const C_MUTED = '#8C97AD';   // metadatos

const DISPLAY_FONT = "'Chakra Petch', 'Barlow Condensed', 'Oswald', 'Arial Narrow', sans-serif";
const SERIF_FONT = "'Barlow Condensed', 'Chakra Petch', Georgia, serif";
const MONO_FONT = "'DM Mono', ui-monospace, SFMono-Regular, Menlo, monospace";

const STEP_CATEGORIES = new Set(['Game Keys', 'Gift Cards', 'Skins', 'DLC', 'Cuentas Demo', 'Monedas']);

/* ------------------------------------------------------------------ */
/* Helpers                                                             */
/* ------------------------------------------------------------------ */
function mulberry32(seed) {
  let a = seed >>> 0;
  return function rnd() {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function hashString(str) {
  let h = 2166136261 >>> 0;
  for (let i = 0; i < str.length; i += 1) {
    h ^= str.charCodeAt(i);
    h = Math.imul(h, 16777619) >>> 0;
  }
  return h >>> 0;
}

function wrapPi(a) {
  return (((a + Math.PI) % TAU) + TAU) % TAU - Math.PI;
}

function formatCRC(n) {
  if (!Number.isFinite(n)) return '₡—';
  const s = String(Math.round(Math.abs(n))).replace(/\B(?=(\d{3})+(?!\d))/g, '.');
  return (n < 0 ? '-' : '') + '₡' + s;
}

const easeQuad = (t) => 1 - (1 - t) * (1 - t);
const easeCubic = (t) => 1 - (1 - t) ** 3;
const easeQuartic = (t) => 1 - (1 - t) ** 4;
const clamp = (v, a, b) => (v < a ? a : v > b ? b : v);

function canvas2d(w, h) {
  const c = document.createElement('canvas');
  c.width = w;
  c.height = h;
  return c;
}

function roundRectPath(ctx, x, y, w, h, r) {
  const rr = Math.min(r, w / 2, h / 2);
  ctx.beginPath();
  ctx.moveTo(x + rr, y);
  ctx.lineTo(x + w - rr, y);
  ctx.quadraticCurveTo(x + w, y, x + w, y + rr);
  ctx.lineTo(x + w, y + h - rr);
  ctx.quadraticCurveTo(x + w, y + h, x + w - rr, y + h);
  ctx.lineTo(x + rr, y + h);
  ctx.quadraticCurveTo(x, y + h, x, y + h - rr);
  ctx.lineTo(x, y + rr);
  ctx.quadraticCurveTo(x, y, x + rr, y);
  ctx.closePath();
}

/** Grano sutil (ruido arcade) sobre un canvas 2D. */
function addGrain(ctx, w, h, rnd, { amount = 1400, alpha = 0.05, size = 1.4 } = {}) {
  const n = Math.round(amount);
  for (let i = 0; i < n; i += 1) {
    const x = rnd() * w;
    const y = rnd() * h;
    const a = alpha * (0.35 + rnd() * 0.95);
    ctx.fillStyle = rnd() > 0.5
      ? `rgba(0,229,255,${a.toFixed(3)})`
      : `rgba(242,245,255,${(a * 1.45).toFixed(3)})`;
    ctx.fillRect(x, y, size, size);
  }
}

/** Trama de semitonos suave (puntos). */
function addHalftone(ctx, w, h, rnd, { step = 8, r = 1.2, color = '0,229,255', alpha = 0.1 } = {}) {
  for (let y = step * 0.5; y < h; y += step) {
    for (let x = step * 0.5; x < w; x += step) {
      const a = alpha * (0.5 + rnd() * 0.55);
      ctx.fillStyle = `rgba(${color},${a.toFixed(3)})`;
      ctx.beginPath();
      ctx.arc(x, y, r * (0.75 + rnd() * 0.5), 0, TAU);
      ctx.fill();
    }
  }
}

/** Manchas suaves de grano: a diferencia de los rectángulos de 1px, se
 *  submuestrean sin producir bandas rectangulares al mirar en ángulo rasante. */
function addSoftGrain(ctx, w, h, rnd, { amount = 220, radius = 14, alpha = 0.05, color = '0,229,255' } = {}) {
  for (let i = 0; i < amount; i += 1) {
    const x = rnd() * w;
    const y = rnd() * h;
    const r = radius * (0.45 + rnd() * 1.1);
    const a = alpha * (0.25 + rnd() * 0.85);
    const g = ctx.createRadialGradient(x, y, 0, x, y, r);
    g.addColorStop(0, `rgba(${color},${a.toFixed(3)})`);
    g.addColorStop(1, `rgba(${color},0)`);
    ctx.fillStyle = g;
    ctx.beginPath();
    ctx.arc(x, y, r, 0, TAU);
    ctx.fill();
  }
}

function fitLines(ctx, text, maxWidth, maxLines) {
  const words = String(text).trim().split(/\s+/).filter(Boolean);
  const lines = [];
  let cur = '';
  let consumed = 0;
  for (let i = 0; i < words.length; i += 1) {
    const w = words[i];
    const cand = cur ? `${cur} ${w}` : w;
    if (!cur || ctx.measureText(cand).width <= maxWidth) {
      cur = cand;
      consumed = i + 1;
    } else {
      lines.push(cur);
      cur = w;
      consumed = i + 1;
      if (lines.length === maxLines) break;
    }
  }
  if (lines.length < maxLines && cur) {
    lines.push(cur);
  } else if (cur && lines.length === maxLines) {
    lines[maxLines - 1] = `${lines[maxLines - 1]}`;
  }
  if (consumed < words.length && lines.length) {
    const last = lines[lines.length - 1];
    lines[lines.length - 1] = `${last.replace(/\s+\S*$/, '')}…`;
  }
  return lines;
}

/* ------------------------------------------------------------------ */
/* Portadas                                                            */
/* ------------------------------------------------------------------ */

/** Portada de respaldo propia (si covers.js falla o no existe todavía). */
function drawFallbackCover(ctx, W, H, product = {}) {
  const rnd = mulberry32(hashString(String(product.id || product.nombre || 'vortex')));
  const cat = String(product.categoria || 'Game Keys');
  const bg = C_PANEL;
  const ink = cat === 'Skins' || cat === 'Cuentas Demo'
    ? C_MAGENTA
    : (cat === 'Gift Cards' || cat === 'Monedas' ? C_YELLOW : C_CYAN);
  const cream = C_TEXT;

  ctx.save();
  ctx.fillStyle = bg;
  ctx.fillRect(0, 0, W, H);

  // trama de semitonos
  addHalftone(ctx, W, H * 0.66, rnd, {
    step: 9,
    r: 1.55,
    color: '0,229,255',
    alpha: 0.12,
  });

  // ícono geométrico: arcos concéntricos tipo risograph + barra diagonal
  ctx.save();
  ctx.translate(W * 0.5, H * 0.4);
  ctx.strokeStyle = ink;
  for (let i = 0; i < 5; i += 1) {
    ctx.globalAlpha = 0.55 - i * 0.08;
    ctx.lineWidth = 12 - i * 1.7;
    ctx.beginPath();
    ctx.arc(0, 0, W * (0.315 - i * 0.048), -0.38 + i * 0.13, Math.PI * 1.12 + i * 0.1);
    ctx.stroke();
  }
  ctx.globalAlpha = 0.2;
  ctx.lineWidth = 30;
  ctx.beginPath();
  ctx.moveTo(-W * 0.36, H * 0.17);
  ctx.lineTo(W * 0.36, -H * 0.09);
  ctx.stroke();
  ctx.restore();

  // kicker de categoría
  ctx.globalAlpha = 1;
  ctx.fillStyle = ink;
  ctx.textBaseline = 'alphabetic';
  ctx.textAlign = 'left';
  try { ctx.letterSpacing = '4px'; } catch (_) { /* opcional */ }
  ctx.font = `500 22px ${MONO_FONT}`;
  ctx.fillText(cat.toUpperCase(), 48, 74);
  try { ctx.letterSpacing = '0px'; } catch (_) { /* opcional */ }

  ctx.globalAlpha = 0.32;
  ctx.fillRect(48, 94, W - 96, 2);
  ctx.globalAlpha = 1;

  // badge de plataforma (arriba-derecha)
  const platform = String(product.plataforma || 'GLOBAL').toUpperCase();
  ctx.font = `400 21px ${MONO_FONT}`;
  const pw = ctx.measureText(platform).width + 34;
  ctx.fillStyle = ink;
  ctx.globalAlpha = 0.94;
  roundRectPath(ctx, W - 48 - pw, 50, pw, 42, 5);
  ctx.fill();
  ctx.globalAlpha = 1;
  ctx.fillStyle = bg;
  ctx.fillText(platform, W - 48 - pw + 17, 79);

  // badge de descuento (amarillo arcade)
  if (Number.isFinite(product.descuento_pct) && product.descuento_pct > 0) {
    ctx.fillStyle = C_YELLOW;
    roundRectPath(ctx, 48, 112, 128, 46, 5);
    ctx.fill();
    ctx.fillStyle = C_BG;
    ctx.font = `500 24px ${MONO_FONT}`;
    ctx.fillText(`-${Math.round(product.descuento_pct)}%`, 68, 144);
  }

  // título (Barlow Condensed / Chakra Petch, multilínea)
  const title = String(product.nombre || 'Producto VÓRTEX');
  let size = 66;
  let lines = [];
  for (; size >= 38; size -= 3) {
    ctx.font = `600 ${size}px ${DISPLAY_FONT}`;
    lines = fitLines(ctx, title, W - 96, 3);
    if (lines.length <= 3) break;
  }
  ctx.fillStyle = ink;
  ctx.font = `600 ${size}px ${DISPLAY_FONT}`;
  const baseY = H * 0.79;
  const lh = size * 1.06;
  lines.forEach((ln, i) => {
    ctx.fillText(ln, 48, baseY - (lines.length - 1 - i) * lh);
  });

  // marca (Barlow Condensed italic)
  ctx.globalAlpha = 0.82;
  ctx.font = `italic 400 34px ${SERIF_FONT}`;
  ctx.fillText(String(product.marca || 'VÓRTEX'), 48, baseY + 54);
  ctx.globalAlpha = 1;

  // badge DEMO · SIMULADA
  if (product.es_demo) {
    ctx.fillStyle = C_MAGENTA;
    roundRectPath(ctx, 48, H - 96, W - 96, 50, 5);
    ctx.fill();
    ctx.fillStyle = C_BG;
    ctx.font = `500 21px ${MONO_FONT}`;
    try { ctx.letterSpacing = '2px'; } catch (_) { /* opcional */ }
    ctx.fillText('DEMO · SIMULADA', 66, H - 62);
    try { ctx.letterSpacing = '0px'; } catch (_) { /* opcional */ }
  } else if (Number.isFinite(product.rating) && product.rating > 0) {
    ctx.fillStyle = ink;
    ctx.globalAlpha = 0.75;
    ctx.font = `400 21px ${MONO_FONT}`;
    ctx.fillText(`★ ${product.rating.toFixed(1)} · ${product.resenas_count || 0} RESEÑAS`, 48, H - 62);
    ctx.globalAlpha = 1;
  }

  addGrain(ctx, W, H, rnd, { amount: 2600, alpha: 0.055, size: 1.5 });
  ctx.restore();
}

/** Canvas 680×915 (misma relación de aspecto que PW/PH) con la portada. */
function makeCoverCanvas(product) {
  const W = 680;
  const H = 915;
  const target = canvas2d(W, H);
  const ctx = target.getContext('2d');
  ctx.fillStyle = C_PANEL;
  ctx.fillRect(0, 0, W, H);

  let source = null;
  try {
    source = renderCover(product, { width: W, height: H });
  } catch (_) {
    source = null;
  }
  try {
    if (source && typeof source.getContext === 'function' && source.width > 0 && source.height > 0) {
      ctx.drawImage(source, 0, 0, W, H);
    } else {
      drawFallbackCover(ctx, W, H, product);
    }
  } catch (_) {
    ctx.clearRect(0, 0, W, H);
    try {
      drawFallbackCover(ctx, W, H, product);
    } catch (__) {
      ctx.fillStyle = C_PANEL;
      ctx.fillRect(0, 0, W, H);
    }
  }
  return target;
}

/** Ficha de pared: canvas 640×260 panel oscuro, 3 líneas tipográficas. */
function drawLabel(canvas, product) {
  const W = canvas.width;
  const H = canvas.height;
  const ctx = canvas.getContext('2d');
  ctx.clearRect(0, 0, W, H);
  ctx.fillStyle = C_PANEL;
  ctx.fillRect(0, 0, W, H);
  // borde superior de 4px en cian (#00E5FF), remate arcade del panel
  ctx.fillStyle = C_CYAN;
  ctx.fillRect(0, 0, W, 4);

  // acentos muy sutiles (halftone cian + hairline) bajo las 3 líneas
  const rnd = mulberry32(hashString(`label:${product.id || product.nombre || 'v'}`));
  addHalftone(ctx, W, H, rnd, { step: 11, r: 1.15, color: '0,229,255', alpha: 0.06 });
  ctx.globalAlpha = 0.5;
  ctx.fillStyle = C_LINE;
  ctx.fillRect(46, 116, W - 92, 1);
  ctx.fillRect(46, 190, W - 92, 1);
  ctx.globalAlpha = 1;

  const padX = 46;
  const maxW = W - padX * 2 - 8;

  // Línea 1 — Publisher / Marca · Chakra Petch / Barlow Condensed 600 · #8C97AD
  ctx.textAlign = 'left';
  ctx.textBaseline = 'alphabetic';
  ctx.fillStyle = C_MUTED;
  ctx.font = `600 54px ${DISPLAY_FONT}`;
  let line1 = String(product.marca || 'VÓRTEX').toUpperCase();
  if (ctx.measureText(line1).width > maxW) {
    let s = 54;
    for (; s >= 30; s -= 2) {
      ctx.font = `600 ${s}px ${DISPLAY_FONT}`;
      if (ctx.measureText(line1).width <= maxW) break;
    }
    if (ctx.measureText(line1).width > maxW) {
      while (line1.length > 1 && ctx.measureText(`${line1}…`).width > maxW) line1 = line1.slice(0, -1);
      line1 += '…';
    }
  }
  ctx.fillText(line1, padX, 82);

  // Línea 2 — Nombre · Barlow Condensed italic · #F2F5FF
  ctx.font = `italic 600 50px ${DISPLAY_FONT}`;
  let line2 = String(product.nombre || 'Producto VÓRTEX');
  if (ctx.measureText(line2).width > maxW) {
    let s = 50;
    for (; s >= 28; s -= 2) {
      ctx.font = `italic 600 ${s}px ${DISPLAY_FONT}`;
      if (ctx.measureText(line2).width <= maxW) break;
    }
    if (ctx.measureText(line2).width > maxW) {
      while (line2.length > 1 && ctx.measureText(`${line2}…`).width > maxW) line2 = line2.slice(0, -1);
      line2 += '…';
    }
  }
  ctx.fillStyle = C_TEXT;
  ctx.fillText(line2, padX, 168);

  // Línea 3 — STEAM · GLOBAL · ₡14.500 (o DEMO · CUENTA FICTICIA) · DM Mono
  // #FFD84D normal · #FF2D7A si es DEMO
  const cat = String(product.categoria || '');
  const isDemo = !!product.es_demo || cat === 'Skins' || cat === 'Cuentas Demo';
  const line3 = isDemo
    ? 'DEMO · CUENTA FICTICIA'
    : `${String(product.plataforma || 'STEAM').toUpperCase()} · ${String(product.region || 'GLOBAL').toUpperCase()} · ${formatCRC(product.precio)}`;
  ctx.font = `400 28px ${MONO_FONT}`;
  ctx.fillStyle = isDemo ? 'rgba(255, 45, 122, 0.9)' : 'rgba(255, 216, 77, 0.9)';
  ctx.fillText(line3, padX, 236);
}

/* ------------------------------------------------------------------ */
/* initGallery                                                         */
/* ------------------------------------------------------------------ */
export function initGallery(host, options = {}) {
  if (!host) throw new Error('initGallery: host requerido');

  const {
    products = [],
    pillEl = null,
    hintEl = null,
    reducedMotion = false,
    onOpen = () => {},
    onFocusChange = () => {},
  } = options;

  /* ---------------- Renderer (WebGL obligatorio) ---------------- */
  let renderer;
  try {
    renderer = new THREE.WebGLRenderer({
      antialias: true,
      alpha: false,
      powerPreference: 'high-performance',
    });
  } catch (err) {
    throw new Error('WEBGL_UNAVAILABLE');
  }
  if (!renderer || !renderer.getContext) throw new Error('WEBGL_UNAVAILABLE');

  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.toneMapping = THREE.NoToneMapping; // sin tone mapping (spec §4.1)
  renderer.autoClear = true;

  const canvas = renderer.domElement;
  canvas.style.display = 'block';
  canvas.style.width = '100%';
  canvas.style.height = '100%';
  canvas.style.touchAction = 'none';
  host.appendChild(canvas);

  const maxAnisotropy = Math.max(
    1,
    (renderer.capabilities && renderer.capabilities.getMaxAnisotropy && renderer.capabilities.getMaxAnisotropy()) || 1,
  );

  /* ---------------- Libro de recursos (para dispose) ---------------- */
  const textures = new Set();
  const materials = new Set();
  const geometries = new Set();
  const canvasRecs = []; // { rec } para redibujar labels con las fuentes listas

  function makeTexture(srcCanvas, { repeatX = 1, repeatY = 1 } = {}) {
    const tex = new THREE.CanvasTexture(srcCanvas);
    tex.colorSpace = THREE.SRGBColorSpace;
    tex.anisotropy = maxAnisotropy;
    if (repeatX !== 1 || repeatY !== 1) {
      tex.wrapS = THREE.RepeatWrapping;
      tex.wrapT = THREE.RepeatWrapping;
      tex.repeat.set(repeatX, repeatY);
    }
    tex.needsUpdate = true;
    textures.add(tex);
    return tex;
  }

  /* ---------------- Escena ---------------- */
  const scene = new THREE.Scene();
  scene.background = new THREE.Color(C_BG);
  scene.fog = new THREE.Fog(C_BG, 10, 46);

  function verticalGradientTexture({ w = 2048, h = 672, stops, seed = 1, halftoneAlpha = 0.05, grain = 1800 }) {
    const c = canvas2d(w, h);
    const ctx = c.getContext('2d');
    const g = ctx.createLinearGradient(0, 0, 0, h);
    stops.forEach(([p, col]) => g.addColorStop(p, col));
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, w, h);
    const rnd = mulberry32(seed);
    // Semitono fino y sutil. La textura tiene el MISMO aspecto que la porción
    // de pared que cubre, así los puntos salen redondos (~1.5 cm) y no guiones.
    addHalftone(ctx, w, h, rnd, { step: 11, r: 1.6, color: '0,229,255', alpha: halftoneAlpha });
    addHalftone(ctx, w, h, rnd, { step: 15, r: 1.5, color: '43,58,92', alpha: halftoneAlpha * 0.75 });
    addGrain(ctx, w, h, rnd, { amount: grain * 0.35, alpha: 0.05, size: 3.4 });
    return c;
  }

  // Pared exterior: BackSide, y = 3.1
  {
    const tex = makeTexture(
      verticalGradientTexture({
        seed: 7,
        stops: [[0, '#080C16'], [0.52, '#111A2E'], [1, '#0A0E1A']],
        halftoneAlpha: 0.06,
      }),
      { repeatX: 6, repeatY: 1 },
    );
    // openEnded: las tapas del cilindro quedaban coplanares con el piso y el
    // techo (misma Y) y producían z-fighting en franjas; nunca se ven.
    const geo = new THREE.CylinderGeometry(18, 18, 6.2, 160, 1, true);
    const mat = new THREE.MeshBasicMaterial({ map: tex, side: THREE.BackSide });
    const mesh = new THREE.Mesh(geo, mat);
    mesh.position.y = 3.1;
    geometries.add(geo);
    materials.add(mat);
    scene.add(mesh);
  }

  // Pilar interior: FrontSide, y = 3.1
  {
    const tex = makeTexture(
      verticalGradientTexture({
        seed: 19,
        stops: [[0, '#0D1528'], [0.5, '#17233D'], [1, '#0A0E1A']],
        halftoneAlpha: 0.06,
      }),
      { repeatX: 4, repeatY: 1 },
    );
    const geo = new THREE.CylinderGeometry(12.2, 12.2, 6.2, 120, 1, true);
    const mat = new THREE.MeshBasicMaterial({ map: tex, side: THREE.FrontSide });
    const mesh = new THREE.Mesh(geo, mat);
    mesh.position.y = 3.1;
    geometries.add(geo);
    materials.add(mat);
    scene.add(mesh);
  }

  // Piso: CircleGeometry(18,160) rotado -90° en X, degradado radial
  {
    const w = 2048;
    const h = 2048;
    const c = canvas2d(w, h);
    const ctx = c.getContext('2d');
    const g = ctx.createRadialGradient(w / 2, h / 2, w * 0.06, w / 2, h / 2, w * 0.5);
    g.addColorStop(0, '#0A0E1A');
    g.addColorStop(0.5, '#131E36');
    g.addColorStop(1, '#080C16');
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, w, h);
    // Grano suave de baja frecuencia (se ve como panel, no como artefactos)
    const rnd = mulberry32(41);
    addSoftGrain(ctx, w, h, rnd, { amount: 340, radius: 26, alpha: 0.055 });
    addSoftGrain(ctx, w, h, rnd, { amount: 260, radius: 20, alpha: 0.045, color: '242,245,255' });
    const tex = makeTexture(c);
    const geo = new THREE.CircleGeometry(18, 160);
    const mat = new THREE.MeshBasicMaterial({ map: tex });
    const mesh = new THREE.Mesh(geo, mat);
    mesh.rotation.x = -Math.PI / 2;
    geometries.add(geo);
    materials.add(mat);
    scene.add(mesh);
  }

  // Techo: CircleGeometry(18,160) #070B14, BackSide, y = 6.2
  {
    const c = canvas2d(512, 512);
    const ctx = c.getContext('2d');
    ctx.fillStyle = '#070B14';
    ctx.fillRect(0, 0, 512, 512);
    const rnd = mulberry32(99);
    addGrain(ctx, 512, 512, rnd, { amount: 900, alpha: 0.035, size: 1.4 });
    const tex = makeTexture(c);
    const geo = new THREE.CircleGeometry(18, 160);
    const mat = new THREE.MeshBasicMaterial({ map: tex, side: THREE.BackSide });
    const mesh = new THREE.Mesh(geo, mat);
    mesh.position.y = 6.2;
    mesh.rotation.x = Math.PI / 2;
    geometries.add(geo);
    materials.add(mat);
    scene.add(mesh);
  }

  /* ---------------- Texturas compartidas de las capas ---------------- */
  // Halo: 2.1PW × 1.75PH, gradiente radial cian 0.22 → 0
  let haloMat;
  {
    const s = 256;
    const c = canvas2d(s, s);
    const ctx = c.getContext('2d');
    const g = ctx.createRadialGradient(s / 2, s / 2, 0, s / 2, s / 2, s / 2);
    g.addColorStop(0, 'rgba(0, 229, 255, 0.14)');
    g.addColorStop(0.45, 'rgba(0, 229, 255, 0.08)');
    g.addColorStop(0.78, 'rgba(0, 229, 255, 0.03)');
    g.addColorStop(1, 'rgba(0, 229, 255, 0)');
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, s, s);
    const tex = makeTexture(c);
    haloMat = new THREE.MeshBasicMaterial({
      map: tex,
      transparent: true,
      opacity: 0.85,
      depthWrite: false,
      side: THREE.DoubleSide,
    });
    materials.add(haloMat);
  }

  // Sombra proyectada (negro suave)
  let shadowMat;
  {
    const s = 256;
    const c = canvas2d(s, s);
    const ctx = c.getContext('2d');
    const g = ctx.createRadialGradient(s / 2, s / 2, 0, s / 2, s / 2, s / 2);
    g.addColorStop(0, 'rgba(0, 0, 0, 0.65)');
    g.addColorStop(0.55, 'rgba(0, 0, 0, 0.30)');
    g.addColorStop(1, 'rgba(0, 0, 0, 0)');
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, s, s);
    const tex = makeTexture(c);
    shadowMat = new THREE.MeshBasicMaterial({
      map: tex,
      transparent: true,
      depthWrite: false,
      side: THREE.DoubleSide,
    });
    materials.add(shadowMat);
  }

  // Marcos: #FF2D7A ofertas/Skins · #FFD84D destacados o Gift Cards · #00E5FF resto
  const frameMats = new Map();
  function frameMatFor(product) {
    const cat = String((product && product.categoria) || '');
    const tipo = String((product && product.tipo) || '');
    const key = ((product && product.en_oferta) || cat === 'Skins' || tipo === 'Skins')
      ? C_MAGENTA
      : ((product && product.destacado) || cat === 'Gift Cards' || tipo === 'Gift Cards'
        ? C_YELLOW
        : C_CYAN);
    if (!frameMats.has(key)) {
      const m = new THREE.MeshBasicMaterial({ color: new THREE.Color(key) });
      materials.add(m);
      frameMats.set(key, m);
    }
    return frameMats.get(key);
  }

  /* ---------------- Geometrías compartidas ---------------- */
  const unitPlane = new THREE.PlaneGeometry(1, 1);
  const unitBox = new THREE.BoxGeometry(1, 1, 1);
  geometries.add(unitPlane);
  geometries.add(unitBox);

  /* ---------------- Caches por producto ---------------- */
  const coverCache = new Map(); // id → { texture, material }
  const labelCache = new Map(); // id → { canvas, texture, material, draw }

  function productKey(product) {
    return String(product.id || product.sku || product.nombre || 'p');
  }

  function coverRecordFor(product) {
    const key = productKey(product);
    const hit = coverCache.get(key);
    if (hit) return hit;

    const canvasCover = makeCoverCanvas(product);
    const texture = makeTexture(canvasCover);
    const material = new THREE.MeshBasicMaterial({ map: texture });
    materials.add(material);
    const rec = { texture, material };
    coverCache.set(key, rec);

    // imagen_url remota (crossOrigin anonymous) — reemplaza la portada procedural
    if (product.imagen_url) {
      try {
        const img = new Image();
        img.crossOrigin = 'anonymous';
        img.decoding = 'async';
        img.onload = () => {
          if (disposed) return;
          try {
            const t = new THREE.Texture(img);
            t.colorSpace = THREE.SRGBColorSpace;
            t.anisotropy = maxAnisotropy;
            t.needsUpdate = true;
            textures.add(t);
            material.map = t;
            material.needsUpdate = true;
          } catch (_) { /* se queda la procedural */ }
        };
        img.src = String(product.imagen_url);
      } catch (_) { /* se queda la procedural */ }
    }
    return rec;
  }

  function labelRecordFor(product) {
    const key = productKey(product);
    const hit = labelCache.get(key);
    if (hit) return hit;

    const canvasLabel = canvas2d(640, 260);
    const texture = makeTexture(canvasLabel);
    const material = new THREE.MeshBasicMaterial({ map: texture });
    materials.add(material);
    const rec = {
      canvas: canvasLabel,
      texture,
      material,
      draw() {
        drawLabel(canvasLabel, product);
        texture.needsUpdate = true;
      },
    };
    rec.draw();
    labelCache.set(key, rec);
    canvasRecs.push(rec);
    return rec;
  }

  // Re-dibujar las fichas cuando terminen de cargar las Google Fonts
  if (document.fonts && document.fonts.ready && typeof document.fonts.ready.then === 'function') {
    document.fonts.ready
      .then(() => {
        if (disposed) return;
        canvasRecs.forEach((rec) => {
          try {
            rec.draw();
          } catch (_) { /* noop */ }
        });
      })
      .catch(() => {});
  }

  /* ---------------- Slots (36 exteriores + 24 interiores) ---------------- */
  const list = Array.isArray(products) && products.length
    ? products
    : [
        {
          id: 'VX-PLACEHOLDER',
          nombre: 'Sin productos disponibles',
          marca: 'VÓRTEX',
          categoria: 'Game Keys',
          tipo: 'Game Key',
          es_demo: false,
          precio: 0,
          plataforma: 'STEAM',
          region: 'GLOBAL',
        },
      ];

  const slots = [];
  const coverMeshes = [];

  function addSlot(kind, index, angle, radius) {
    const product = list[(kind === 'outer' ? index : OUTER_SLOTS + index) % list.length];
    const slot = { kind, index, angle, radius, product, cover: null };
    slots.push(slot);
  }

  for (let s = 0; s < OUTER_SLOTS; s += 1) addSlot('outer', s, (s * TAU) / OUTER_SLOTS, OUTER_R);
  for (let k = 0; k < INNER_SLOTS; k += 1) addSlot('inner', k, (k + 0.5) * (TAU / INNER_SLOTS), INNER_R);

  slots.forEach((slot) => {
    const group = new THREE.Group();
    group.position.set(slot.radius * Math.cos(slot.angle), 0, slot.radius * Math.sin(slot.angle));
    // rotación en Y que alinea el +Z local con la normal de la portada
    group.rotation.y = slot.kind === 'outer'
      ? -slot.angle - Math.PI / 2     // mira al origen
      : Math.PI / 2 - slot.angle;     // mira hacia afuera

    // 1. Halo suave
    const halo = new THREE.Mesh(unitPlane, haloMat);
    halo.scale.set(2.1 * PW, 1.75 * PH, 1);
    halo.position.set(0, PY, 0.005);
    halo.renderOrder = -1;

    // 2. Sombra proyectada
    const shadow = new THREE.Mesh(unitPlane, shadowMat);
    shadow.scale.set(1.25 * PW, 1.18 * PH, 1);
    shadow.position.set(0.05, PY - 0.06, 0.01);
    shadow.renderOrder = -1;

    // 3. Marco
    const frame = new THREE.Mesh(unitBox, frameMatFor(slot.product));
    frame.scale.set(PW + 0.07, PH + 0.07, 0.06);
    frame.position.set(0, PY, 0.045);

    // 4. Portada del producto
    const coverRec = coverRecordFor(slot.product);
    const cover = new THREE.Mesh(unitPlane, coverRec.material);
    cover.scale.set(PW, PH, 1);
    cover.position.set(0, PY, 0.077);
    cover.userData.slot = slot;
    slot.cover = cover;
    coverMeshes.push(cover);

    // 5. Ficha de pared (label), alineada al borde izquierdo de la portada
    const labelRec = labelRecordFor(slot.product);
    const label = new THREE.Mesh(unitPlane, labelRec.material);
    label.scale.set(0.92, 0.37, 1);
    label.position.set(-PW / 2 + 0.46, PY - PH / 2 - 0.42, 0.02);

    group.add(halo, shadow, frame, cover, label);
    scene.add(group);
    slot.group = group;
  });

  /* ---------------- Cámara ---------------- */
  let lastW = 1;
  let lastH = 1;

  function aspectOf() {
    const w = host.clientWidth || window.innerWidth || 1;
    const h = host.clientHeight || window.innerHeight || 1;
    return { w: Math.max(1, w), h: Math.max(1, h) };
  }

  const size0 = aspectOf();
  lastW = size0.w;
  lastH = size0.h;
  const camera = new THREE.PerspectiveCamera(size0.w >= size0.h ? 56 : 70, size0.w / size0.h, 0.05, 100);

  const pose = { th: 0, r: WALK_POSE.r, yaw: WALK_POSE.yaw, y: WALK_POSE.y, pitch: WALK_POSE.pitch };
  let target = 0;          // th objetivo de caminata
  let focused = null;      // slot enfocado (o null)
  let mode = 'walk';       // 'walk' | 'glide' | 'focus'
  let glide = null;        // { from, to, t, dur, target: 'walk'|'focus', slot }
  let active = true;
  let disposed = false;
  let raf = 0;
  let lastT = 0;

  const _v = new THREE.Vector3();
  const _look = new THREE.Vector3();

  function applyPose() {
    camera.position.set(pose.r * Math.cos(pose.th), pose.y, pose.r * Math.sin(pose.th));
    // base: -tangente de la caminata (sentido horario) → exterior a la derecha
    const tx = Math.sin(pose.th);
    const tz = -Math.cos(pose.th);
    // yaw alrededor de +Y con signo invertido: fwd = R_y(-yaw) · base
    const cy = Math.cos(pose.yaw);
    const sy = Math.sin(pose.yaw);
    const fx = tx * cy - tz * sy;
    const fz = tx * sy + tz * cy;
    // pitch
    const cp = Math.cos(pose.pitch);
    const sp = Math.sin(pose.pitch);
    _look.set(fx * cp, sp, fz * cp).add(camera.position);
    camera.up.set(0, 1, 0);
    camera.lookAt(_look);
    // La matriz debe quedar lista de inmediato: el raycast de picking y la
    // proyección del rect ocurren fuera del render y no pueden usar una
    // matrixWorld vieja (p. ej. justo tras un glide de duración 0).
    camera.updateMatrixWorld(true);
  }

  function resize() {
    if (disposed) return;
    const { w, h } = aspectOf();
    lastW = w;
    lastH = h;
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.setSize(w, h, true);
    camera.aspect = w / h;
    camera.fov = w >= h ? 56 : 70; // 56° paisaje · 70° vertical
    camera.updateProjectionMatrix();
    applyPose();
    if (active) renderOnce();
  }

  function renderOnce() {
    if (disposed) return;
    applyPose();
    renderer.render(scene, camera);
  }

  /* ---------------- Hint + pill ---------------- */
  function setHint(text) {
    if (hintEl && hintEl.textContent !== text) hintEl.textContent = text;
  }

  function setPill(show, x = 0, y = 0) {
    if (!pillEl) return;
    if (!show) {
      if (!pillEl.hidden) pillEl.hidden = true;
      return;
    }
    const vw = window.innerWidth || lastW;
    const vh = window.innerHeight || lastH;
    pillEl.hidden = false;
    pillEl.style.left = `${clamp(x + 18, 8, Math.max(8, vw - 150))}px`;
    pillEl.style.top = `${clamp(y - 12, 8, Math.max(8, vh - 48))}px`;
  }

  setHint(HINT_WALK);
  setPill(false);

  /* ---------------- Glides ---------------- */
  function startFocusGlide(slot) {
    const base = slot.kind === 'outer' ? FOCUS_OUTER : FOCUS_INNER;
    const from = { ...pose };
    const to = {
      ...base,
      th: pose.th + wrapPi(slot.angle - pose.th), // camino angular corto, portada centrada
    };
    // el objetivo de caminata queda anclado al slot enfocado: al volver (Esc,
    // clic fuera, scroll o arrastre) el pasillo retoma exactamente esa th.
    target = to.th;
    glide = { from, to, t: 0, dur: reducedMotion ? 0 : GLIDE_MS, target: 'focus', slot };
    mode = 'glide';
    if (glide.dur === 0) finishGlide();
  }

  function startWalkGlide() {
    const from = { ...pose };
    // el regreso aterriza en el objetivo de caminata vigente (así un ←/→ o una
    // rueda durante el foco no se pierden al volver).
    const to = { ...WALK_POSE, th: target };
    glide = { from, to, t: 0, dur: reducedMotion ? 0 : GLIDE_MS, target: 'walk', slot: null };
    mode = 'glide';
    if (glide.dur === 0) finishGlide();
  }

  function finishGlide() {
    if (!glide) return;
    const g = glide;
    pose.th = g.to.th;
    pose.r = g.to.r;
    pose.yaw = g.to.yaw;
    pose.y = g.to.y;
    pose.pitch = g.to.pitch;
    glide = null;
    if (g.target === 'focus') {
      mode = 'focus';
      focused = g.slot;
      setHint(HINT_FOCUS);
      setPill(false);
    } else {
      mode = 'walk';
      focused = null;
      setHint(HINT_WALK);
      setPill(false);
    }
    applyPose();
  }

  function focusOn(slot) {
    if (!slot || slot === focused) return;
    if (glide && glide.target === 'focus' && glide.slot === slot) return;
    const changed = focused !== slot;
    focused = slot;
    if (changed) {
      try { onFocusChange(slot.product); } catch (_) { /* noop */ }
    }
    setPill(false);
    startFocusGlide(slot);
  }

  function unfocus() {
    if (mode === 'walk' && !focused) return;
    const changed = focused !== null;
    focused = null;
    if (changed) {
      try { onFocusChange(null); } catch (_) { /* noop */ }
    }
    setHint(HINT_WALK);
    setPill(false);
    startWalkGlide();
  }

  /* ---------------- Update / loop ---------------- */
  function stepPose(dt, rawDt) {
    if (glide) {
      // El glide de la spec dura 0.95 s de tiempo REAL: usamos el delta sin
      // recortar (solo acotado para no saltar tras un cambio de pestaña), así
      // la duración se respeta aunque el equipo renderice a pocos fps.
      glide.t += Math.min(rawDt, 0.5) * 1000;
      const k = clamp(glide.t / glide.dur, 0, 1);
      const { from, to } = glide;
      // easings desfasados: th quartic · yaw quadratic · r/y/pitch cubic (spec §4.3)
      pose.th = from.th + (to.th - from.th) * easeQuartic(k);
      pose.yaw = from.yaw + (to.yaw - from.yaw) * easeQuad(k);
      pose.r = from.r + (to.r - from.r) * easeCubic(k);
      pose.y = from.y + (to.y - from.y) * easeCubic(k);
      pose.pitch = from.pitch + (to.pitch - from.pitch) * easeCubic(k);
      if (k >= 1) finishGlide();
      return;
    }
    if (mode === 'focus') return;

    // caminata: TH con inercia exponencial (~0.8 s)
    pose.th += (target - pose.th) * (1 - Math.exp(-dt / TH_TAU));
    // el resto de la pose vuelve suave a la pose de caminata (post-glide)
    const e = 1 - Math.exp(-dt / 0.22);
    pose.r += (WALK_POSE.r - pose.r) * e;
    pose.y += (WALK_POSE.y - pose.y) * e;
    pose.yaw += (WALK_POSE.yaw - pose.yaw) * e;
    pose.pitch += (WALK_POSE.pitch - pose.pitch) * e;
  }

  function tick(now) {
    raf = 0;
    if (!active || disposed) return;
    const t = now / 1000;
    const rawDt = lastT ? Math.max(t - lastT, 0.0001) : 0.016;
    // dt acotado para el filtro de inercia (evita saltos tras un stall largo)
    const dt = clamp(rawDt, 0.0001, 0.25);
    lastT = t;
    stepPose(dt, rawDt);
    applyPose();
    renderer.render(scene, camera);
    raf = requestAnimationFrame(tick);
  }

  function start() {
    if (disposed) return;
    if (raf) return;
    lastT = 0;
    raf = requestAnimationFrame(tick);
  }

  function stop() {
    if (raf) {
      cancelAnimationFrame(raf);
      raf = 0;
    }
    lastT = 0;
  }

  /* ---------------- Picking ---------------- */
  const raycaster = new THREE.Raycaster();
  const ndc = new THREE.Vector2();

  function ndcFromEvent(clientX, clientY) {
    const rect = canvas.getBoundingClientRect();
    const w = rect.width || lastW;
    const h = rect.height || lastH;
    ndc.x = ((clientX - rect.left) / w) * 2 - 1;
    ndc.y = -((clientY - rect.top) / h) * 2 + 1;
  }

  function pickSlot(clientX, clientY) {
    ndcFromEvent(clientX, clientY);
    raycaster.setFromCamera(ndc, camera);
    const hits = raycaster.intersectObjects(coverMeshes, false);
    if (!hits.length) return null;
    return hits[0].object.userData.slot || null;
  }

  /** Bounding box en pantalla de las 4 esquinas proyectadas de la portada. */
  function coverScreenRect(mesh) {
    const corners = [
      [-0.5, 0.5],
      [0.5, 0.5],
      [0.5, -0.5],
      [-0.5, -0.5],
    ];
    const canvasRect = canvas.getBoundingClientRect();
    let minX = Infinity;
    let minY = Infinity;
    let maxX = -Infinity;
    let maxY = -Infinity;
    for (let i = 0; i < corners.length; i += 1) {
      _v.set(corners[i][0], corners[i][1], 0).applyMatrix4(mesh.matrixWorld).project(camera);
      const px = canvasRect.left + (_v.x * 0.5 + 0.5) * canvasRect.width;
      const py = canvasRect.top + (-_v.y * 0.5 + 0.5) * canvasRect.height;
      if (px < minX) minX = px;
      if (px > maxX) maxX = px;
      if (py < minY) minY = py;
      if (py > maxY) maxY = py;
    }
    const x = minX;
    const y = minY;
    const w = Math.max(1, maxX - minX);
    const h = Math.max(1, maxY - minY);
    try {
      return new DOMRect(x, y, w, h);
    } catch (_) {
      return { x, y, left: x, top: y, width: w, height: h, right: x + w, bottom: y + h };
    }
  }

  function openFocused() {
    if (!focused || !focused.cover) return false;
    const product = focused.product;
    let rect = null;
    try {
      rect = coverScreenRect(focused.cover);
    } catch (_) {
      rect = null;
    }
    setPill(false);
    try {
      onOpen(product, rect);
    } catch (_) { /* noop */ }
    return true;
  }

  /* ---------------- Puntero ---------------- */
  const coarsePointer = (() => {
    try {
      return window.matchMedia('(pointer: coarse)').matches;
    } catch (_) {
      return false;
    }
  })();

  function dragSensitivity() {
    const w = window.innerWidth || lastW;
    return coarsePointer || w < 820 ? DRAG_SENS_COARSE : DRAG_SENS;
  }

  let pointerDown = false;
  let dragActive = false;
  let dragDistance = 0;
  let lastX = 0;
  let lastY = 0;
  let hoverX = 0;
  let hoverY = 0;
  let pointerInside = false;
  let downX = 0;
  let downY = 0;

  function onPointerDown(e) {
    if (!active || disposed) return;
    if (e.button !== undefined && e.button !== 0 && e.pointerType === 'mouse') return;
    pointerDown = true;
    dragActive = false;
    dragDistance = 0;
    lastX = e.clientX;
    lastY = e.clientY;
    downX = e.clientX;
    downY = e.clientY;
    hoverX = e.clientX;
    hoverY = e.clientY;
    pointerInside = true;
    setPill(false);
    try {
      canvas.setPointerCapture(e.pointerId);
    } catch (_) { /* noop */ }
  }

  function onPointerMove(e) {
    if (!active || disposed) return;
    hoverX = e.clientX;
    hoverY = e.clientY;
    pointerInside = true;

    if (pointerDown) {
      const dx = e.clientX - lastX;
      lastX = e.clientX;
      lastY = e.clientY;
      dragDistance += Math.abs(dx);
      if (dragDistance > DRAG_THRESHOLD) {
        if (!dragActive) {
          dragActive = true;
          // arrastre sobre la portada enfocada → volver a caminar y seguir caminando
          if (mode === 'focus' || (glide && glide.target === 'focus')) unfocus();
        }
        // el steering alimenta `target`; el suavizado de th lo aplica en walk
        if (mode !== 'focus') target -= dx * dragSensitivity();
      }
      setPill(false);
      return;
    }

    // hover sobre la portada enfocada → pill ABRIR FICHA siguiendo el cursor
    if (focused) {
      const slot = pickSlot(e.clientX, e.clientY);
      if (slot && slot === focused) setPill(true, e.clientX, e.clientY);
      else setPill(false);
    }
  }

  function onPointerUp(e) {
    if (!active || disposed) return;
    const wasDown = pointerDown;
    pointerDown = false;
    const travelled = Math.hypot(e.clientX - downX, e.clientY - downY);
    const isClick = wasDown && dragActive === false && travelled <= DRAG_THRESHOLD;
    dragActive = false;
    dragDistance = 0;
    try {
      canvas.releasePointerCapture(e.pointerId);
    } catch (_) { /* noop */ }
    if (!wasDown) return;
    if (!isClick) return;

    if (mode === 'glide') return; // durante un glide ignoramos clics nuevos

    const slot = pickSlot(e.clientX, e.clientY);
    if (focused) {
      if (slot && slot === focused) {
        openFocused(); // segundo clic en la enfocada
      } else if (slot) {
        focusOn(slot);
      } else {
        unfocus(); // clic fuera
      }
    } else if (slot) {
      focusOn(slot); // primer clic → acercarse
    }
  }

  function onPointerLeave() {
    pointerInside = false;
    pointerDown = false;
    dragActive = false;
    setPill(false);
  }

  function onWheel(e) {
    if (!active || disposed) return;
    e.preventDefault();
    if (mode === 'focus' || (glide && glide.target === 'focus')) {
      unfocus(); // scroll sobre un foco → volver a caminar
      return;
    }
    // Rueda exacta: target += -deltaY * 0.0016 (×33 en modo línea). Si estamos
    // en el glide de regreso seguimos atendiendo el gesto en vez de perderlo.
    const mult = e.deltaMode === 1 ? WHEEL_LINE_MULT : 1;
    target += -e.deltaY * WHEEL_SENS * mult;
  }

  function onKeyDown(e) {
    if (!active || disposed) return;
    if (e.key === 'Escape') {
      if (focused || mode !== 'walk') {
        unfocus();
        e.preventDefault();
      }
      return;
    }
    if (e.key === 'ArrowRight' || e.key === 'ArrowLeft') {
      const dir = e.key === 'ArrowRight' ? 1 : -1;
      if (focused || (glide && glide.target === 'focus')) unfocus();
      target += dir * STEP;
      e.preventDefault();
    }
  }

  canvas.addEventListener('pointerdown', onPointerDown);
  canvas.addEventListener('pointermove', onPointerMove);
  canvas.addEventListener('pointerup', onPointerUp);
  canvas.addEventListener('pointercancel', onPointerUp);
  canvas.addEventListener('pointerleave', onPointerLeave);
  window.addEventListener('keydown', onKeyDown);
  canvas.addEventListener('wheel', onWheel, { passive: false });

  /* ---------------- Resize ---------------- */
  let ro = null;
  if (typeof ResizeObserver === 'function') {
    ro = new ResizeObserver(() => resize());
    try {
      ro.observe(host);
    } catch (_) {
      ro = null;
    }
  }
  const onWinResize = () => resize();
  window.addEventListener('resize', onWinResize);
  window.addEventListener('orientationchange', onWinResize);

  /* ---------------- Primer frame ---------------- */
  resize();
  renderOnce();
  start();

  /* ---------------- API pública (CONTRACT §3) ---------------- */
  return {
    next() {
      if (focused || (glide && glide.target === 'focus')) unfocus();
      target += STEP;
    },
    prev() {
      if (focused || (glide && glide.target === 'focus')) unfocus();
      target -= STEP;
    },
    goToCategory(cat) {
      if (!cat) return false;
      const wanted = STEP_CATEGORIES.has(cat) ? cat : String(cat);
      let bestAngle = null;
      let bestDelta = Infinity;
      for (let i = 0; i < slots.length; i += 1) {
        const slot = slots[i];
        if (slot.kind !== 'outer') continue; // solo slots exteriores (spec)
        if (String(slot.product.categoria || '') !== wanted) continue;
        const delta = Math.abs(wrapPi(slot.angle - pose.th));
        if (delta < bestDelta) {
          bestDelta = delta;
          bestAngle = slot.angle;
        }
      }
      if (bestAngle === null) return false;
      if (focused || (glide && glide.target === 'focus')) unfocus();
      target = pose.th + wrapPi(bestAngle - pose.th);
      return true;
    },
    unfocus() {
      unfocus();
    },
    setActive(on) {
      const want = !!on;
      if (want === active) {
        if (want) start();
        return;
      }
      active = want;
      if (active) {
        resize();
        start();
      } else {
        stop();
        pointerDown = false;
        dragActive = false;
        setPill(false);
      }
    },
    resize() {
      resize();
    },
    dispose() {
      if (disposed) return;
      disposed = true;
      stop();
      canvas.removeEventListener('pointerdown', onPointerDown);
      canvas.removeEventListener('pointermove', onPointerMove);
      canvas.removeEventListener('pointerup', onPointerUp);
      canvas.removeEventListener('pointercancel', onPointerUp);
      canvas.removeEventListener('pointerleave', onPointerLeave);
      canvas.removeEventListener('wheel', onWheel);
      window.removeEventListener('keydown', onKeyDown);
      window.removeEventListener('resize', onWinResize);
      window.removeEventListener('orientationchange', onWinResize);
      if (ro) {
        try {
          ro.disconnect();
        } catch (_) { /* noop */ }
        ro = null;
      }
      setPill(false);
      geometries.forEach((g) => {
        try { g.dispose(); } catch (_) { /* noop */ }
      });
      materials.forEach((m) => {
        try { m.dispose(); } catch (_) { /* noop */ }
      });
      textures.forEach((t) => {
        try { t.dispose(); } catch (_) { /* noop */ }
      });
      geometries.clear();
      materials.clear();
      textures.clear();
      coverCache.clear();
      labelCache.clear();
      coverMeshes.length = 0;
      slots.length = 0;
      canvasRecs.length = 0;
      try {
        renderer.dispose();
      } catch (_) { /* noop */ }
      if (canvas.parentNode) canvas.parentNode.removeChild(canvas);
    },
  };
}
