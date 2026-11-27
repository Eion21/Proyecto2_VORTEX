// VÓRTEX — js/ascii_vortex.js  (W2: vórtice ASCII interactivo del Hero)
// Contrato (docs/CONTRACT.md §3):
//   export function initAsciiVortex(canvas, {
//     reducedMotion = false,
//     nodes = [ {key:'Game Keys', label:'[01] GAME KEYS'}, {key:'Gift Cards', label:'[02] GIFT CARDS'}, {key:'Skins', label:'[03] SKINS & DEMO'} ],
//     getPreview = (key) => null,   // → {nombre, precio, plataforma, coverCanvas?}
//     onJump = (key) => {},
//   }) → { pause(), resume(), destroy() }
// Canvas 2D, celdas 10×14 px, DM Mono, rampa " .·:-=+*#%@".
// 60 fps: campo base precomputado + agrupado por densidad (un fillText por celda,
// estilo/alpha fijados por bucket). Pausa con IntersectionObserver + document.hidden.

const CELL_W = 10;
const CELL_H = 14;
const RAMP = ' .·:-=+*#%@';
const FONT_CELL = '500 13px "DM Mono", ui-monospace, monospace';
const FONT_LABEL = '500 11px "DM Mono", ui-monospace, monospace';
const FONT_TICK = '500 13px "DM Mono", ui-monospace, monospace';

const BG = '#0A0E1A';          // fondo del canvas
const CYAN = '#00E5FF';        // espiral ASCII principal
const LINE = '#2B3A5C';        // tinta del borde exterior (fade del CYAN)
const YELLOW = '#FFD84D';      // acento arcade (nodos / shockwave / borde de etiquetas)
const MAGENTA = '#FF2D7A';     // hover: remolino + glifos de clave
const INK = '#0A0E1A';         // texto sobre amarillo
const PANEL = '#111A2E';       // fondo del tooltip
const TEXT = '#F2F5FF';        // texto del tooltip
const NODE_STROKE = '#000000'; // borde/sombra dura de los nodos

// mezcla CYAN→LINE cuantizada en 4 tonos (degradado hacia el borde exterior)
const SPIRAL_TONES = (() => {
  const hx = (h) => [parseInt(h.slice(1, 3), 16), parseInt(h.slice(3, 5), 16), parseInt(h.slice(5, 7), 16)];
  const a = hx(CYAN);
  const b = hx(LINE);
  return [0, 1 / 3, 2 / 3, 1].map((t) => {
    const r = Math.round(a[0] + (b[0] - a[0]) * t);
    const g = Math.round(a[1] + (b[1] - a[1]) * t);
    const bl = Math.round(a[2] + (b[2] - a[2]) * t);
    return 'rgb(' + r + ',' + g + ',' + bl + ')';
  });
})();

const HOVER_R = 130;
const HOVER_R2 = HOVER_R * HOVER_R;
const SHOCK_MS = 700;
const FRAGMENTS = ['01', 'X9', 'KEY', '///', '<>'];

const DEF_NODES = [
  { key: 'Game Keys', label: '[01] GAME KEYS' },
  { key: 'Gift Cards', label: '[02] GIFT CARDS' },
  { key: 'Skins', label: '[03] SKINS & DEMO' },
];

// hash determinista i,j,s → 0..1 (buen avalanche: sin artefactos de columnas)
function hash2(i, j, s) {
  let h = (i * 374761393 + j * 668265263 + s * 1013904223) | 0;
  h = Math.imul(h ^ (h >>> 15), h | 1);
  h ^= h + Math.imul(h ^ (h >>> 7), h | 61);
  return ((h ^ (h >>> 14)) >>> 0) / 4294967296;
}

export function initAsciiVortex(canvas, {
  reducedMotion = false,
  nodes = DEF_NODES,
  getPreview = () => null,
  onJump = () => {},
} = {}) {
  const ctx = canvas.getContext('2d');
  const host = canvas.parentElement || canvas;

  let dpr = 1, W = 0, H = 0;
  let cols = 0, rows = 0, cx = 0, cy = 0, maxR = 0;
  let cells = [];
  let buckets = [];      // 11×4 arrays (densidad 0..10 × tono CYAN→LINE) para agrupar estilos
  let deepCells = [];    // celdas del ícono llave/portal central (CYAN/YELLOW)
  let nodePts = [];
  let live = [];         // celdas con física/decay activa
  let hoverX = -1e5, hoverY = -1e5, hoverOn = false;
  let waves = [];        // { x, y, t0 }
  let rafId = 0, lastT = 0, lastDraw = 0, lastKey = '';
  let paused = false, inView = true, destroyed = false;
  let tooltip = null, tipDocDown = null, tipKey = null;

  // ---------------------------------------------------------------- geometría

  // máscara del ícono central (portal + llave), en px reales de ambos ejes,
  // escalada a maxR (geometría base diseñada para maxR = 408 px)
  function inIcon(px, py, s) {
    const X = px / s, Y = py / s;
    const rr = Math.hypot(X, Y);
    if (Math.abs(rr - 54) < 6.5) return 'ring';                      // anillo portal
    const hx = X + 28, hy = Y;
    const hr = Math.hypot(hx, hy);
    if (hr < 16 && hr > 7.5) return 'key';                           // cabeza de la llave
    if (Math.abs(hy) < 5 && hx > 8 && hx < 52) return 'key';         // mango
    if (hy > 4 && hy < 27 &&
        (Math.abs(hx - 30) < 4.5 || Math.abs(hx - 44) < 4.5)) return 'key'; // dientes
    return null;
  }

  function build() {
    W = canvas.clientWidth || host.clientWidth;
    H = canvas.clientHeight || host.clientHeight;
    if (!W || !H) return;
    const key = Math.round(W) + 'x' + Math.round(H) + '@' + (window.devicePixelRatio || 1);
    if (key === lastKey) return;
    lastKey = key;
    dpr = Math.min(window.devicePixelRatio || 1, 2);
    canvas.width = Math.round(W * dpr);
    canvas.height = Math.round(H * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    cols = Math.max(1, Math.floor(W / CELL_W));
    rows = Math.max(1, Math.floor(H / CELL_H));
    cx = (cols * CELL_W) / 2;
    cy = (rows * CELL_H) / 2;
    // radio del vórtice ≈ 0.48·min(w,h)·1.35; acotado para no llenar todo el ancho
    maxR = Math.min(Math.min(W, H) * 0.648, cx * 1.06, cy * 1.35);
    cells = [];
    buckets = Array.from({ length: 11 }, () => Array.from({ length: 4 }, () => []));
    deepCells = [];

    const ARMS = 3;
    const G = 1.90;
    const LOGG = Math.log(G);
    const r0 = Math.max(46, maxR * 0.16);  // radio de la primera vuelta
    const inner = r0 * 0.95;               // hueco limpio alrededor del ícono
    const iconS = Math.max(0.75, maxR / 408); // escala del ícono central

    for (let i = 0; i < rows; i++) {
      for (let j = 0; j < cols; j++) {
        const x = j * CELL_W + CELL_W / 2;
        const y = i * CELL_H + CELL_H / 2;
        const dx = x - cx, dy = y - cy;    // px reales en ambos ejes (aspecto 1:1)
        const r = Math.hypot(dx, dy) || 0.001;
        const th = Math.atan2(dy, dx);
        let d = 0;

        if (r > inner && r < maxR * 1.02) {
          // espiral logarítmica de 3 brazos: cresta #%@ → valle · :
          const f = Math.log(r / r0) / LOGG - th / (Math.PI * 2);
          let fa = (f * ARMS) % 1; if (fa < 0) fa += 1;
          const fa2 = fa < 0.5 ? fa : 1 - fa;      // 0 en la cresta, 0.5 en el valle
          const crest = Math.max(0, 1 - fa2 * 2.0);
          d = 0.05 + 0.95 * Math.pow(crest, 2.2);
          // anillos concéntricos punteados tenues (visibles en los valles)
          const rg = Math.log(r / r0) / LOGG;
          const frac = rg - Math.floor(rg);
          const ringDist = Math.min(frac, 1 - frac) * r * LOGG;
          const ringW = Math.max(2, r * 0.014);
          if (ringDist < ringW * 2.4) {
            const rd = 1 - ringDist / (ringW * 2.4);
            const dot = Math.sin(th * 24 + rg * 5) > 0.2 ? 1 : 0.25;
            d = Math.max(d, 0.24 * rd * dot);
          }
          // desvanecer suavemente hacia el borde del radio
          if (r > maxR * 0.90) {
            const t = (r - maxR * 0.90) / (maxR * 0.10);
            d *= 1 - t * t * (3 - 2 * t);
          }
          // jitter orgánico suave
          d = Math.min(1, d * (0.96 + 0.08 * hash2(i, j, 3)));
        }
        // fuera del radio: papel liso con un fleco de semitono que se desvanece
        if (r > maxR) {
          const fringe = Math.exp(-(r - maxR) / 60);
          if (hash2(i, j, 7) < fringe * 0.38) {
            d = Math.max(d, 0.12 + 0.28 * hash2(i, j, 13));
          }
        }

        // cuantización CYAN→LINE según radio (el borde exterior se apaga hacia LINE)
        const edgeT = Math.max(0, Math.min(1, (r / maxR - 0.55) / 0.40));
        const cell = {
          x, y, dx, dy, d, cq: Math.round(edgeT * 3),
          b: Math.max(0, Math.min(10, Math.round(d * 10))),
          ox: 0, oy: 0, vx: 0, vy: 0, ht: 0, frag: null, on: false, ring: false,
        };
        cells.push(cell);
        buckets[cell.b][cell.cq].push(cell);
      }
    }
    // ícono central en tinta deep
    for (const c of cells) {
      const kind = inIcon(c.dx, c.dy, iconS);
      if (kind) { deepCells.push(c); c.icon = kind; c.ring = kind === 'ring'; }
    }
    // 3 nodos sobre la espiral, separados 120°
    const rn = maxR * 0.55;
    nodePts = (nodes && nodes.length ? nodes : DEF_NODES).slice(0, 3).map((n, k) => {
      const ang = -Math.PI / 2 + k * ((Math.PI * 2) / 3);
      return {
        key: n.key, label: n.label || String(n.key || '').toUpperCase(),
        x: cx + Math.cos(ang) * rn,
        y: cy + Math.sin(ang) * rn,
      };
    });
    // etiquetas: hacia el lado con espacio, clamp 8px, sin encime (desplaz. vertical)
    ctx.font = FONT_LABEL;
    const boxes = nodePts.map((n) => {
      const tw = ctx.measureText(n.label).width;
      const left = n.x < cx;
      let lx = left ? n.x + 15 : n.x - 15 - tw;
      lx = Math.max(8, Math.min(lx, W - 8 - tw));
      return { n, tw, lx, ly: 0 };
    });
    boxes.sort((a, b) => (a.n.y - b.n.y) || (a.lx - b.lx));
    for (let a = 0; a < boxes.length; a++) {
      for (let b = a + 1; b < boxes.length; b++) {
        const A = boxes[a], B = boxes[b];
        if (B.lx < A.lx + A.tw + 6 && A.lx < B.lx + B.tw + 6 &&
            Math.abs((A.n.y + A.ly) - (B.n.y + B.ly)) < 18) {
          B.ly = A.n.y + A.ly + 18 - B.n.y; // empujar la de abajo
        }
      }
    }
    for (const bx of boxes) { bx.n.lw = bx.tw; bx.n.lx = bx.lx; bx.n.ly = bx.ly; }
    live = [];
    waves = [];
    draw(performance.now());
  }

  // ------------------------------------------------------------------ física

  function step(dt, now) {
    if (waves.length) waves = waves.filter((wv) => now - wv.t0 < SHOCK_MS);

    const hoverActive = hoverOn && !reducedMotion;
    if (live.length) {
      const damp = Math.exp(-dt * 4.6);
      const alive = [];
      for (const c of live) {
        if (hoverActive) {
          const ddx = c.x - hoverX, ddy = c.y - hoverY;
          const d2 = ddx * ddx + ddy * ddy;
          if (d2 < HOVER_R2) {
            const dist = Math.sqrt(d2) || 1;
            const t = 1 - dist / HOVER_R;
            const nx = ddx / dist, ny = ddy / dist;
            // fuerza tangencial (remolino) + repulsión suave
            const f = t * t * 640;
            c.vx += (-ny * f + nx * f * 0.62) * dt;
            c.vy += (nx * f + ny * f * 0.62) * dt;
            const htNew = Math.min(1, t * 1.35);
            if (htNew > c.ht) c.ht = htNew;
          }
        }
        // resorte hacia el reposo (el desplazamiento decae)
        c.vx -= c.ox * 30 * dt;
        c.vy -= c.oy * 30 * dt;
        c.vx *= damp; c.vy *= damp;
        c.ox += c.vx * dt; c.oy += c.vy * dt;
        if (c.ox > 26) { c.ox = 26; c.vx = 0; } else if (c.ox < -26) { c.ox = -26; c.vx = 0; }
        if (c.oy > 26) { c.oy = 26; c.vy = 0; } else if (c.oy < -26) { c.oy = -26; c.vy = 0; }
        if (!hoverActive) c.ht *= Math.exp(-dt * 5);
        // permutación momentánea hacia glifos de clave
        if (c.ht > 0.12) {
          const ph = Math.floor(now / 130);
          const hv = hash2((c.y / CELL_H) | 0, (c.x / CELL_W) | 0, ph);
          c.frag = hv < c.ht * 0.75 ? FRAGMENTS[(hv * 97 | 0) % FRAGMENTS.length] : null;
        } else if (c.frag) c.frag = null;

        if (c.ht > 0.02 || Math.abs(c.ox) > 0.08 || Math.abs(c.oy) > 0.08 ||
            Math.abs(c.vx) > 0.6 || Math.abs(c.vy) > 0.6) alive.push(c);
        else { c.ox = c.oy = c.vx = c.vy = 0; c.ht = 0; c.frag = null; c.on = false; }
      }
      live = alive;
    }
    if (hoverActive) {
      // incorporar al conjunto vivo las celdas bajo el cursor que aún no lo están
      const j0 = Math.max(0, ((hoverX - HOVER_R) / CELL_W) | 0);
      const j1 = Math.min(cols - 1, ((hoverX + HOVER_R) / CELL_W) | 0);
      const i0 = Math.max(0, ((hoverY - HOVER_R) / CELL_H) | 0);
      const i1 = Math.min(rows - 1, ((hoverY + HOVER_R) / CELL_H) | 0);
      for (let i = i0; i <= i1; i++) {
        const rowBase = i * cols;
        for (let j = j0; j <= j1; j++) {
          const c = cells[rowBase + j];
          if (c && !c.on) { c.on = true; live.push(c); }
        }
      }
    }
  }

  // ------------------------------------------------------------------ onda

  function waveAt(x, y, now) {
    let wv = 0;
    for (let k = 0; k < waves.length; k++) {
      const w = waves[k];
      const p = (now - w.t0) / SHOCK_MS;
      if (p <= 0 || p >= 1) continue;
      const rw = p * maxR * 1.12;
      const band = 78 * (1 - p * 0.55) + 8;
      const dr = Math.abs(Math.hypot(x - w.x, y - w.y) - rw);
      if (dr < band) {
        const v = 1 - dr / band;
        const shaped = v * v * (3 - 2 * v);
        if (shaped > wv) wv = shaped;
      }
    }
    return wv;
  }

  // ------------------------------------------------------------------ dibujo

  function drawInverted(c, px, py, wv, glyph) {
    ctx.fillStyle = CYAN;
    ctx.globalAlpha = Math.min(1, 0.25 + wv * 0.9);
    ctx.fillRect(px - CELL_W / 2 - 0.5, py - CELL_H / 2 - 0.5, CELL_W + 1, CELL_H + 1);
    ctx.fillStyle = YELLOW;
    ctx.globalAlpha = Math.min(1, 0.35 + wv * 0.75);
    ctx.font = FONT_CELL;
    ctx.fillText(glyph || RAMP[Math.max(1, 10 - c.b)], px, py);
  }

  function draw(now) {
    if (!cells.length) return;
    ctx.fillStyle = BG;
    ctx.fillRect(0, 0, cols * CELL_W, rows * CELL_H);
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';

    // pase base agrupado por bucket×tono (un fillText por celda, estilo fijo por grupo)
    for (let b = 1; b <= 10; b++) {
      for (let q = 0; q < 4; q++) {
        const arr = buckets[b][q];
        if (!arr.length) continue;
        ctx.globalAlpha = 0.10 + 0.095 * b;
        ctx.fillStyle = SPIRAL_TONES[q];
        ctx.font = FONT_CELL;
        for (const c of arr) {
          const px = c.x + c.ox, py = c.y + c.oy;
          const wv = waveAt(px, py, now);
          if (wv > 0.02) { drawInverted(c, px, py, wv); continue; }
          if (c.on) continue; // celdas activas de hover: pase magenta propio
          const gi = c.ht > 0.03 ? Math.min(10, b + Math.round(c.ht * 3.5)) : b; // + peso
          ctx.fillText(RAMP[gi], px, py);
        }
      }
    }

    // pase de celdas activas en MAGENTA: remolino, glifos de clave y vacías encendidas
    ctx.fillStyle = MAGENTA;
    ctx.globalAlpha = 0.95;
    let curLen = 0, curFont = '';
    for (const c of live) {
      const px = c.x + c.ox, py = c.y + c.oy;
      if (waveAt(px, py, now) > 0.02) continue;
      if (c.frag && c.ht > 0.05) {
        if (c.frag.length !== curLen) {
          curLen = c.frag.length;
          const fs = Math.max(7, Math.min(13, CELL_W / (curLen * 0.62)));
          curFont = '500 ' + fs.toFixed(1) + 'px "DM Mono", ui-monospace, monospace';
          ctx.font = curFont;
        }
        ctx.fillText(c.frag, px, py);
      } else if (c.b === 0) {
        if (c.ht > 0.04) {
          if (curFont !== FONT_CELL) { ctx.font = FONT_CELL; curFont = FONT_CELL; }
          ctx.globalAlpha = Math.min(1, 0.25 + c.ht * 0.7);
          ctx.fillText(RAMP[Math.min(10, 1 + Math.round(c.ht * 5))], px, py);
          ctx.globalAlpha = 0.95;
        }
      } else {
        if (curFont !== FONT_CELL) { ctx.font = FONT_CELL; curFont = FONT_CELL; }
        const gi = Math.min(10, c.b + Math.round(c.ht * 3.5));
        ctx.globalAlpha = Math.min(1, 0.55 + c.ht * 0.45);
        ctx.fillText(RAMP[gi], px, py);
        ctx.globalAlpha = 0.95;
      }
    }

    // ícono llave/portal central: anillo CYAN + llave TEXT (blanco) sobre BG
    ctx.globalAlpha = 0.96;
    ctx.font = FONT_CELL;
    for (const c of deepCells) {
      const px = c.x + c.ox, py = c.y + c.oy;
      const wv = waveAt(px, py, now);
      if (wv > 0.02) { drawInverted(c, px, py, wv, c.ring ? '@' : '#'); continue; }
      ctx.fillStyle = c.ring ? CYAN : TEXT;
      ctx.fillText(c.ring ? '@' : '#', px, py);
    }

    // micro-etiquetas de nodos: fondo PANEL, borde 2px YELLOW, texto YELLOW,
    // marcador ✦ en YELLOW y sombra dura #000 desplazada 3px abajo/derecha
    ctx.globalAlpha = 1;
    for (const n of nodePts) {
      ctx.font = FONT_TICK;
      ctx.fillStyle = YELLOW;
      ctx.fillText('✦', n.x, n.y);
      ctx.font = FONT_LABEL;
      const ly = n.y + (n.ly || 0);
      ctx.fillStyle = NODE_STROKE; // sombra dura (offset +3px en ambos ejes)
      ctx.fillRect(n.lx - 2 + 3, ly - 8 + 3, n.lw + 4, 16);
      ctx.fillStyle = PANEL;
      ctx.fillRect(n.lx - 2, ly - 8, n.lw + 4, 16);
      ctx.lineWidth = 2;
      ctx.strokeStyle = YELLOW;
      ctx.strokeRect(n.lx - 3, ly - 9, n.lw + 6, 18);
      ctx.fillStyle = YELLOW;
      ctx.fillText(n.label, n.lx + n.lw / 2, ly);
    }
    ctx.globalAlpha = 1;
  }

  // -------------------------------------------------------------------- loop

  function frame(now) {
    rafId = 0;
    if (destroyed || paused || !inView || document.hidden) return;
    const dt = lastT ? Math.min(0.05, (now - lastT) / 1000) : 0.016;
    lastT = now;
    if (reducedMotion) {
      // solo por clic: pocos frames espaciados (~90ms) mientras haya onda viva
      if (waves.length && now - lastDraw < 90) { rafId = requestAnimationFrame(frame); return; }
      lastDraw = now;
    }
    step(dt, now);
    draw(now);
    const more = waves.length > 0 || live.length > 0;
    if (!reducedMotion || more) rafId = requestAnimationFrame(frame);
  }

  function ensureLoop() {
    if (!rafId && !destroyed && !paused && inView && !document.hidden) {
      lastT = 0;
      rafId = requestAnimationFrame(frame);
    }
  }
  function stopLoop() {
    if (rafId) { cancelAnimationFrame(rafId); rafId = 0; }
  }

  // ------------------------------------------------------------------ tooltip

  function closeTooltip() {
    if (!tooltip) return;
    tooltip.remove();
    tooltip = null;
    if (tipDocDown) { document.removeEventListener('pointerdown', tipDocDown, true); tipDocDown = null; }
    if (tipKey) { document.removeEventListener('keydown', tipKey, true); tipKey = null; }
  }

  function openTooltip(n) {
    closeTooltip();
    if (getComputedStyle(host).position === 'static') host.style.position = 'relative';
    const el = document.createElement('div');
    el.className = 'ascii-tooltip';
    el.setAttribute('role', 'dialog');
    el.setAttribute('aria-label', n.label);
    const s = el.style;
    s.position = 'absolute';
    s.zIndex = '60';
    s.minWidth = '230px';
    s.maxWidth = '300px';
    s.background = PANEL;
    s.border = '1.5px solid ' + CYAN;
    s.color = TEXT;
    s.font = '400 12px/1.45 "DM Mono", ui-monospace, monospace';
    s.padding = '12px 14px';
    s.boxShadow = '4px 4px 0 rgba(0,229,255,0.18)';
    s.pointerEvents = 'auto';

    let pv = null;
    try { pv = getPreview(n.key) || null; } catch (_) { pv = null; }

    const head = document.createElement('div');
    head.textContent = n.label;
    head.style.cssText =
      'font-weight:500;font-size:12px;letter-spacing:.06em;' +
      'border-bottom:1px solid rgba(0,229,255,.35);padding-bottom:6px;margin-bottom:8px;';
    el.appendChild(head);

    const body = document.createElement('div');
    body.style.cssText = 'display:flex;gap:10px;align-items:flex-start;';
    if (pv && pv.coverCanvas && pv.coverCanvas.tagName === 'CANVAS') {
      const thumb = document.createElement('canvas'); // copia: la cache es compartida
      thumb.width = pv.coverCanvas.width;
      thumb.height = pv.coverCanvas.height;
      thumb.getContext('2d').drawImage(pv.coverCanvas, 0, 0);
      thumb.style.cssText = 'width:64px;height:auto;flex:0 0 64px;border:1px solid ' + CYAN + ';';
      body.appendChild(thumb);
    }
    const info = document.createElement('div');
    const name = document.createElement('div');
    name.textContent = (pv && pv.nombre) || 'CATÁLOGO · ' + String(n.key).toUpperCase();
    name.style.cssText = 'font-weight:500;font-size:14px;line-height:1.25;margin-bottom:4px;';
    const meta = document.createElement('div');
    meta.style.cssText = 'font-size:12px;';
    const parts = [];
    if (pv && pv.precio != null && pv.precio !== '') parts.push(String(pv.precio));
    if (pv && pv.plataforma) parts.push(String(pv.plataforma).toUpperCase());
    meta.textContent = parts.length ? parts.join(' · ') : 'VISTA PREVIA NO DISPONIBLE';
    info.appendChild(name);
    info.appendChild(meta);
    body.appendChild(info);
    el.appendChild(body);

    const btn = document.createElement('button');
    btn.type = 'button';
    btn.textContent = 'IR AL PASILLO →';
    btn.style.cssText =
      'margin-top:10px;width:100%;min-height:26px;min-width:24px;padding:4px 10px;' +
      'background:' + CYAN + ';color:#04121A;border:2px solid #000;cursor:pointer;' +
      'box-shadow:3px 3px 0 #000;' +
      'font:500 12px "DM Mono", ui-monospace, monospace;letter-spacing:.05em;';
    btn.addEventListener('click', (ev) => {
      ev.stopPropagation();
      try { onJump(n.key); } catch (_) {}
      closeTooltip();
    });
    el.appendChild(btn);

    host.appendChild(el);
    // posición junto al nodo, acotada al contenedor
    const hw = host.clientWidth || W, hh = host.clientHeight || H;
    const tw = el.offsetWidth, thh = el.offsetHeight;
    let lx = n.x + 18;
    if (lx + tw > hw - 8) lx = n.x - tw - 18;
    if (lx < 8) lx = 8;
    let ly = n.y - thh / 2;
    if (ly + thh > hh - 8) ly = hh - thh - 8;
    if (ly < 8) ly = 8;
    el.style.left = lx + 'px';
    el.style.top = ly + 'px';
    tooltip = el;

    tipDocDown = (ev) => {
      if (tooltip && !tooltip.contains(ev.target)) closeTooltip();
    };
    tipKey = (ev) => { if (ev.key === 'Escape') closeTooltip(); };
    document.addEventListener('pointerdown', tipDocDown, true);
    document.addEventListener('keydown', tipKey, true);
  }

  // ------------------------------------------------------------------ eventos

  function localPos(e) {
    const r = canvas.getBoundingClientRect();
    return { x: e.clientX - r.left, y: e.clientY - r.top };
  }
  let downPos = null;

  function onMove(e) {
    const p = localPos(e);
    hoverX = p.x; hoverY = p.y; hoverOn = true;
    if (!reducedMotion) ensureLoop();
  }
  function onLeave() {
    hoverOn = false;
    if (!reducedMotion) ensureLoop(); // dejar decaer la física
  }
  function onDown(e) { downPos = { x: e.clientX, y: e.clientY }; }
  function onUp(e) {
    if (!downPos) return;
    const moved = Math.hypot(e.clientX - downPos.x, e.clientY - downPos.y);
    downPos = null;
    if (moved > 9) return; // fue arrastre/scroll
    const p = localPos(e);
    for (const n of nodePts) {
      if (Math.hypot(p.x - n.x, p.y - n.y) < 42) { openTooltip(n); return; }
    }
    waves.push({ x: p.x, y: p.y, t0: performance.now() });
    if (waves.length > 4) waves.shift();
    ensureLoop();
  }

  function onVis() {
    if (destroyed) return;
    if (document.hidden) stopLoop();
    else if (reducedMotion) draw(performance.now());
    else ensureLoop();
  }

  canvas.style.touchAction = 'pan-y';
  canvas.style.cursor = 'crosshair';
  canvas.addEventListener('pointermove', onMove);
  canvas.addEventListener('pointerleave', onLeave);
  canvas.addEventListener('pointerdown', onDown);
  canvas.addEventListener('pointerup', onUp);
  document.addEventListener('visibilitychange', onVis);

  const ro = typeof ResizeObserver !== 'undefined'
    ? new ResizeObserver(() => { if (!destroyed) { closeTooltip(); build(); } })
    : null;
  if (ro) ro.observe(host);

  const io = typeof IntersectionObserver !== 'undefined'
    ? new IntersectionObserver((entries) => {
        inView = !entries.length || entries[0].isIntersecting;
        if (destroyed) return;
        if (inView) { if (reducedMotion) draw(performance.now()); else ensureLoop(); }
        else stopLoop();
      }, { threshold: 0.02 })
    : null;
  if (io) io.observe(canvas);

  if (document.fonts && document.fonts.ready && document.fonts.ready.then) {
    document.fonts.ready.then(() => { if (!destroyed) draw(performance.now()); }).catch(() => {});
  }

  build();
  if (!reducedMotion) ensureLoop();

  return {
    pause() { paused = true; stopLoop(); },
    resume() {
      if (destroyed) return;
      paused = false;
      if (reducedMotion) draw(performance.now());
      else ensureLoop();
    },
    destroy() {
      destroyed = true;
      stopLoop();
      if (ro) ro.disconnect();
      if (io) io.disconnect();
      canvas.removeEventListener('pointermove', onMove);
      canvas.removeEventListener('pointerleave', onLeave);
      canvas.removeEventListener('pointerdown', onDown);
      canvas.removeEventListener('pointerup', onUp);
      document.removeEventListener('visibilitychange', onVis);
      closeTooltip();
      cells = []; buckets = []; deepCells = []; nodePts = []; live = []; waves = [];
    },
  };
}
