// VÓRTEX — js/covers.js  (W2: portadas procedurales arcade/halftone, tema Item Shop)
// Contrato (docs/CONTRACT.md §3):
//   export function renderCover(product, { width = 680, height = 915 } = {}) → HTMLCanvasElement (cacheado por product.id+size)
//   export function coverDataURL(product, opts)                              → string (toDataURL del anterior)
// Determinista por product.id (PRNG con semilla). La espera de document.fonts.ready
// es responsabilidad de app.js (CONTRACT.md): covers dibuja con lo que haya cargado.

const COVER_CACHE = new Map(); // `${id}|${w}x${h}` → canvas

// Paleta estricta del tema Arcade / Item Shop (home-b.html) — sin otros colores.
const PANEL = '#111A2E';    // fondo principal
const PANEL2 = '#17233D';   // fondo alterno
const BORDER = '#2B3A5C';   // marco / borde / tinta fantasma
const CYAN = '#00E5FF';
const MAGENTA = '#FF2D7A';
const YELLOW = '#FFD84D';
const TEXT = '#F2F5FF';     // títulos
const MUTED = '#8C97AD';    // metadatos
const INK = '#0A0E1A';      // texto sobre amarillo/cian

// Tinta del arte geométrico según categoría
const INK_BY_CAT = {
  'Game Keys': CYAN,
  'DLC': CYAN,
  'Gift Cards': YELLOW,
  'Monedas': YELLOW,
  'Skins': MAGENTA,
  'Cuentas Demo': MAGENTA,
};

const FONT_MONO = '"DM Mono", ui-monospace, monospace';
const FONT_DISPLAY = '"Barlow Condensed", "Chakra Petch", "Oswald", "Arial Narrow", sans-serif';

// ---------------------------------------------------------------- utilidades

function hashString(str) {
  let h = 2166136261 >>> 0;
  for (let i = 0; i < str.length; i++) {
    h ^= str.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return h >>> 0;
}

function mulberry32(seed) {
  let a = seed >>> 0;
  return function () {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// 14500 → "₡14.500" (idéntico al formato del contrato; no se importa de W4)
function fmtCRC(n) {
  const v = Math.round(Number(n) || 0);
  return '₡' + String(v).replace(/\B(?=(\d{3})+(?!\d))/g, '.');
}

// Rareza determinística a partir del id (ej. "★ RARE")
function rarityFor(id) {
  const h = hashString('rar:' + id) % 100;
  if (h < 40) return 'COMMON';
  if (h < 68) return 'UNCOMMON';
  if (h < 88) return 'RARE';
  if (h < 97) return 'EPIC';
  return 'LEGENDARY';
}

function wrapText(ctx, text, maxW) {
  const words = String(text).split(/\s+/).filter(Boolean);
  const lines = [];
  let cur = '';
  for (const wd of words) {
    const t = cur ? cur + ' ' + wd : wd;
    if (!cur || ctx.measureText(t).width <= maxW) cur = t;
    else { lines.push(cur); cur = wd; }
  }
  if (cur) lines.push(cur);
  return lines.length ? lines : [''];
}

// Chip/caja con texto DM Mono. Devuelve { w, h } ocupados.
function chipBox(ctx, text, x, y, o) {
  const fs = o.fs;
  ctx.font = '500 ' + fs + 'px ' + FONT_MONO;
  const tw = ctx.measureText(text).width;
  const px = 10 * o.u;
  const py = Math.max(3, 6 * o.u);
  const bw = tw + px * 2;
  const bh = Math.max(20, fs + py * 2);
  const bx = o.align === 'right' ? x - bw : x;
  if (o.bgFill) { ctx.fillStyle = o.bgFill; ctx.fillRect(bx, y, bw, bh); }
  if (o.stroke) {
    ctx.strokeStyle = o.stroke;
    ctx.lineWidth = Math.max(1.2, 2 * o.u);
    ctx.strokeRect(bx, y, bw, bh);
  }
  ctx.fillStyle = o.fg;
  ctx.textAlign = 'left';
  ctx.textBaseline = 'top';
  ctx.fillText(text, bx + px, y + (bh - fs) / 2);
  return { w: bw, h: bh };
}

// --------------------------------------------------------------- íconos por categoría

function drawIcon(ctx, cat, cx, cy, s, ink) {
  ctx.save();
  ctx.strokeStyle = ink;
  ctx.fillStyle = ink;
  ctx.lineWidth = Math.max(2, s * 0.075);
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';

  switch (cat) {
    case 'Gift Cards': { // tarjeta con banda y chip
      const cw = s * 0.82, ch = s * 0.52;
      const x0 = cx - cw / 2, y0 = cy - ch / 2;
      roundRect(ctx, x0, y0, cw, ch, s * 0.07);
      ctx.stroke();
      ctx.fillRect(x0 + s * 0.09, y0 + s * 0.09, cw - s * 0.18, s * 0.115); // banda
      ctx.strokeRect(x0 + s * 0.09, y0 + ch - s * 0.20, s * 0.16, s * 0.11); // chip
      ctx.beginPath(); // brillo diagonal
      ctx.moveTo(x0 + cw * 0.62, y0 + ch);
      ctx.lineTo(x0 + cw, y0 + ch * 0.35);
      ctx.stroke();
      break;
    }
    case 'Skins': { // escudo / máscara
      const hw = s * 0.34, top = cy - s * 0.36, tip = cy + s * 0.42;
      ctx.beginPath();
      ctx.moveTo(cx - hw, top);
      ctx.lineTo(cx + hw, top);
      ctx.quadraticCurveTo(cx + hw, cy + s * 0.14, cx, tip);
      ctx.quadraticCurveTo(cx - hw, cy + s * 0.14, cx - hw, top);
      ctx.closePath();
      ctx.stroke();
      // ranuras de máscara
      ctx.beginPath();
      ctx.moveTo(cx - s * 0.17, cy - s * 0.08);
      ctx.lineTo(cx - s * 0.05, cy - s * 0.02);
      ctx.moveTo(cx + s * 0.17, cy - s * 0.08);
      ctx.lineTo(cx + s * 0.05, cy - s * 0.02);
      ctx.stroke();
      break;
    }
    case 'DLC': { // bloques apilados
      ctx.strokeRect(cx - s * 0.34, cy + s * 0.06, s * 0.68, s * 0.17);
      ctx.strokeRect(cx - s * 0.26, cy - s * 0.11, s * 0.52, s * 0.17);
      ctx.fillRect(cx - s * 0.18, cy - s * 0.28, s * 0.36, s * 0.17);
      break;
    }
    case 'Cuentas Demo': { // silueta con marco punteado
      ctx.beginPath();
      ctx.arc(cx, cy - s * 0.13, s * 0.135, 0, 6.2832);
      ctx.fill();
      ctx.beginPath();
      ctx.arc(cx, cy + s * 0.34, s * 0.235, Math.PI, 0, false);
      ctx.closePath();
      ctx.fill();
      ctx.setLineDash([s * 0.07, s * 0.055]);
      ctx.beginPath();
      ctx.arc(cx, cy, s * 0.46, 0, 6.2832);
      ctx.stroke();
      ctx.setLineDash([]);
      break;
    }
    case 'Monedas': { // círculos apilados
      for (let k = 3; k >= 0; k--) {
        const yy = cy + s * 0.24 - k * s * 0.115;
        ctx.beginPath();
        ctx.ellipse(cx, yy, s * 0.27, s * 0.085, 0, 0, 6.2832);
        ctx.stroke();
      }
      ctx.beginPath(); // moneda superior rellena
      ctx.ellipse(cx, cy + s * 0.24 - 3 * s * 0.115, s * 0.27, s * 0.085, 0, 0, 6.2832);
      ctx.fill();
      break;
    }
    default: { // Game Keys: llave dentro de rombo
      ctx.beginPath();
      ctx.moveTo(cx, cy - s * 0.52);
      ctx.lineTo(cx + s * 0.52, cy);
      ctx.lineTo(cx, cy + s * 0.52);
      ctx.lineTo(cx - s * 0.52, cy);
      ctx.closePath();
      ctx.stroke();
      const hx = cx - s * 0.20;
      ctx.beginPath(); // cabeza
      ctx.arc(hx, cy, s * 0.145, 0, 6.2832);
      ctx.stroke();
      ctx.beginPath(); // mango
      ctx.moveTo(hx + s * 0.145, cy);
      ctx.lineTo(cx + s * 0.30, cy);
      ctx.stroke();
      ctx.beginPath(); // dientes
      ctx.moveTo(cx + s * 0.13, cy);
      ctx.lineTo(cx + s * 0.13, cy + s * 0.13);
      ctx.moveTo(cx + s * 0.27, cy);
      ctx.lineTo(cx + s * 0.27, cy + s * 0.17);
      ctx.stroke();
    }
  }
  ctx.restore();
}

function roundRect(ctx, x, y, w, h, r) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + h, r);
  ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.closePath();
}

// -------------------------------------------------------------------- dibujo

function drawCover(ctx, p, w, h) {
  const rnd = mulberry32(hashString(String(p.id || 'VX')));
  const cat = p.categoria || 'Game Keys';
  const bg = hashString('bg:' + p.id) % 2 ? PANEL2 : PANEL;
  const ink = INK_BY_CAT[cat] || CYAN; // tinta principal (arte geométrico)
  const ink2 = BORDER;                 // segunda tinta (desalineación)
  const u = w / 680;
  const pad = Math.round(w * 0.088);

  ctx.save();
  ctx.clearRect(0, 0, w, h);
  ctx.fillStyle = bg;
  ctx.fillRect(0, 0, w, h);

  // ---- trama de puntos (halftone) cian/BORDER, más densa hacia el centro del ícono
  const stepPx = Math.max(9, 13 * u);
  const icx = w / 2, icy = h * 0.42, maxd = Math.hypot(w, h) / 2;
  for (let y = stepPx / 2; y < h; y += stepPx) {
    for (let x = stepPx / 2; x < w; x += stepPx) {
      const dist = Math.hypot(x - icx, y - icy) / maxd;
      const r = (0.45 + 0.95 * (1 - dist)) * stepPx * 0.16 * (0.75 + 0.5 * rnd());
      if (r <= 0.4) continue;
      const isLine = ((((x / stepPx) | 0) + ((y / stepPx) | 0)) % 3) === 0;
      ctx.fillStyle = isLine ? BORDER : CYAN;
      ctx.globalAlpha = isLine ? 0.40 : 0.14;
      ctx.beginPath();
      ctx.arc(x + (rnd() - 0.5) * 2.4, y + (rnd() - 0.5) * 2.4, r, 0, 6.2832);
      ctx.fill();
    }
  }
  ctx.globalAlpha = 1;

  // ---- marco doble con desalineación de registro
  ctx.strokeStyle = BORDER;
  ctx.lineWidth = Math.max(1.5, 2.4 * u);
  ctx.globalAlpha = 0.9;
  ctx.strokeRect(pad * 0.52, pad * 0.52, w - pad * 1.04, h - pad * 1.04);
  ctx.globalAlpha = 0.30;
  ctx.strokeRect(pad * 0.52 + 3 * u, pad * 0.52 + 2.4 * u, w - pad * 1.04, h - pad * 1.04);
  ctx.globalAlpha = 1;

  // ---- fila superior: rareza (izq) · badge DEMO (der)
  const topY = pad * 0.52 + 14 * u;
  chipBox(ctx, '★ ' + rarityFor(p.id), pad, topY, {
    fs: Math.max(11, 19 * u), fg: ink, stroke: ink, u,
  });
  if (p.es_demo) {
    chipBox(ctx, 'DEMO · SIMULADA', w - pad, topY, {
      fs: Math.max(11, 15 * u),
      fg: MAGENTA,
      bgFill: INK,
      stroke: MAGENTA,
      align: 'right', u,
    });
  }

  // ---- marca (Barlow Condensed / Chakra Petch) con segunda tinta desplazada
  const brand = String(p.marca || 'VÓRTEX').toUpperCase();
  ctx.textAlign = 'center';
  ctx.textBaseline = 'alphabetic';
  ctx.font = '600 ' + Math.max(12, 30 * u) + 'px ' + FONT_DISPLAY;
  ctx.globalAlpha = 0.30;
  ctx.fillStyle = ink2;
  ctx.fillText(brand, w / 2 + 2.4 * u, h * 0.170 + 2 * u);
  ctx.globalAlpha = 0.92;
  ctx.fillStyle = TEXT;
  ctx.fillText(brand, w / 2, h * 0.170);
  ctx.globalAlpha = 1;

  // ---- ícono geométrico por categoría (misma desalineación 2-3 px)
  const sIcon = Math.min(w, h) * 0.30;
  const icyC = h * 0.415;
  ctx.globalAlpha = 0.32;
  drawIcon(ctx, cat, w / 2 + 2.8 * u, icyC + 2.2 * u, sIcon, ink2);
  ctx.globalAlpha = 0.95;
  drawIcon(ctx, cat, w / 2, icyC, sIcon, ink);
  ctx.globalAlpha = 1;

  // ---- título (Barlow Condensed / Chakra Petch) 600, ajuste de líneas (máx 3)
  const maxTW = w - pad * 2;
  const title = String(p.nombre || 'PRODUCTO').toUpperCase();
  let size = 68 * u;
  let lines = wrapText(ctx, title, maxTW);
  const minSize = Math.max(22, 24 * u);
  for (;;) {
    ctx.font = '600 ' + size + 'px ' + FONT_DISPLAY;
    lines = wrapText(ctx, title, maxTW);
    const fits = lines.length <= 3 && lines.every((l) => ctx.measureText(l).width <= maxTW);
    if (fits || size <= minSize) break;
    size -= 3;
  }
  const lh = size * 1.06;
  const blockH = lines.length * lh;
  const ty0 = h * 0.645 - blockH / 2 + size * 0.86; // baseline de la 1ª línea
  ctx.textAlign = 'center';
  ctx.textBaseline = 'alphabetic';
  ctx.font = '600 ' + size + 'px ' + FONT_DISPLAY;
  ctx.fillStyle = ink2;
  ctx.globalAlpha = 0.30;
  for (let i = 0; i < lines.length; i++) {
    ctx.fillText(lines[i], w / 2 + 2.6 * u, ty0 + i * lh + 2.2 * u);
  }
  ctx.globalAlpha = 0.97;
  ctx.fillStyle = TEXT;
  for (let i = 0; i < lines.length; i++) {
    ctx.fillText(lines[i], w / 2, ty0 + i * lh);
  }
  ctx.globalAlpha = 1;

  // ---- bloque inferior: plataforma·región + SKU (izq), descuento + precio (der)
  const metaY = h * 0.815;
  const plat = String(p.plataforma || 'STEAM').toUpperCase();
  const reg = String(p.region || 'GLOBAL').toUpperCase();
  const chip = chipBox(ctx, plat + ' · ' + reg, pad, metaY, {
    fs: Math.max(11, 16 * u), fg: ink, stroke: BORDER, u,
  });
  ctx.font = '400 ' + Math.max(11, 12.5 * u) + 'px ' + FONT_MONO;
  ctx.fillStyle = MUTED;
  ctx.globalAlpha = 0.68;
  ctx.textAlign = 'left';
  ctx.textBaseline = 'top';
  ctx.fillText(String(p.sku || cat.toUpperCase()), pad, metaY + chip.h + 9 * u);
  ctx.globalAlpha = 1;

  if (p.descuento_pct != null && p.descuento_pct > 0) {
    chipBox(ctx, '-' + Math.round(p.descuento_pct) + '%', w - pad, metaY - 12 * u, {
      fs: Math.max(11, 17 * u), fg: INK, bgFill: YELLOW, align: 'right', u,
    });
  }
  if (p.precio_anterior != null && p.precio_anterior > (p.precio || 0)) {
    ctx.font = '400 ' + Math.max(11, 17 * u) + 'px ' + FONT_MONO;
    ctx.fillStyle = MUTED;
    ctx.globalAlpha = 0.55;
    ctx.textAlign = 'right';
    ctx.textBaseline = 'top';
    const oldTxt = fmtCRC(p.precio_anterior);
    const ow = ctx.measureText(oldTxt).width;
    ctx.fillText(oldTxt, w - pad, metaY + 20 * u);
    ctx.globalAlpha = 0.8;
    ctx.fillRect(w - pad - ow, metaY + 20 * u + 8.5 * u, ow, Math.max(1, 1.4 * u));
    ctx.globalAlpha = 1;
  }
  ctx.font = '500 ' + Math.max(13, 27 * u) + 'px ' + FONT_MONO;
  ctx.fillStyle = CYAN;
  ctx.textAlign = 'right';
  ctx.textBaseline = 'alphabetic';
  ctx.fillText(fmtCRC(p.precio), w - pad, metaY + 66 * u);
  ctx.textAlign = 'left';
  ctx.textBaseline = 'top';

  // ---- pie de marca
  ctx.font = '500 ' + Math.max(11, 12 * u) + 'px ' + FONT_MONO;
  ctx.fillStyle = MUTED;
  ctx.globalAlpha = 0.55;
  ctx.textAlign = 'center';
  ctx.fillText('✦ VÓRTEX', w / 2, h - pad * 0.52 - 10 * u);
  ctx.globalAlpha = 1;

  // ---- grano sutil determinista
  const nSpecks = Math.round((w * h) / 420);
  for (let i = 0; i < nSpecks; i++) {
    ctx.fillStyle = rnd() < 0.5 ? ink : ink2;
    ctx.globalAlpha = 0.04 + rnd() * 0.05;
    ctx.fillRect(rnd() * w, rnd() * h, Math.max(1, 1.4 * u), Math.max(1, 1.4 * u));
  }
  ctx.globalAlpha = 1;
  ctx.restore();
}

// -------------------------------------------------------------------- API

export function renderCover(product, { width = 680, height = 915 } = {}) {
  const w = Math.max(1, Math.round(width) || 680);
  const h = Math.max(1, Math.round(height) || 915);
  const key = String((product && product.id) || 'VX') + '|' + w + 'x' + h;
  let canvas = COVER_CACHE.get(key);
  if (canvas) return canvas;
  canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  drawCover(canvas.getContext('2d'), product || {}, w, h);
  COVER_CACHE.set(key, canvas);
  return canvas;
}

export function coverDataURL(product, opts) {
  return renderCover(product, opts).toDataURL('image/png');
}
