/* ══════════════════════════════════════════════════════════════════════════
   VÓRTEX — admin_views.js (Fase 2 · fe-adapter-views)
   Panel Administrativo: 8 pestañas + gráficos SVG puros (R4 / R9).
   Contrato: docs/BACKEND_CONTRACT.md §2.3, §2.4, §3.2, §3.3.
   Estética Arcade / Item Shop: superficies #111A2E / #17233D, acento cyan
   #00E5FF, alerta magenta #FF2D7A, ticket #FFD84D sobre texto #F2F5FF.
   Moneda: SOLO ₡ CRC (jamás otra divisa). Errores REALES del backend en .vx-alert.is-error.
   ══════════════════════════════════════════════════════════════════════════ */

import {
  getCurrentUser,
  formatCRC,
  fetchFacets,
  adminFetchSummary,
  adminFetchBrands,
  adminSaveBrand,
  adminDeleteBrand,
  adminFetchCategories,
  adminSaveCategory,
  adminDeleteCategory,
  adminFetchProducts,
  adminCreateProduct,
  adminUpdateProduct,
  adminDeactivateProduct,
  adminFetchClients,
  adminUpdateClient,
  adminFetchCriticalInventory,
  adminFetchMovements,
  adminCreateMovement,
  adminFetchOrders,
  adminChangeOrderStatus,
  adminFetchAudit,
  adminFetchReport,
  adminReportCsvUrl,
} from './data_adapter.js';

/* ── Constantes de dominio ─────────────────────────────────────────────── */

const MESES = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];

const ESTADOS_PEDIDO = ['Pendiente', 'Confirmado', 'En preparacion', 'Enviado', 'Entregado', 'Cancelado'];
const ESTADOS_NUEVOS = ['En preparacion', 'Enviado', 'Entregado', 'Cancelado'];
const TIPOS_MOVIMIENTO = ['Entrada', 'Salida', 'Ajuste', 'Devolucion'];

/* ── Paleta Arcade / Item Shop (solo gráficos SVG puros) ─────────────────── */
const VX_CHART_BG = '#111A2E'; // fondo de la tarjeta del gráfico
const VX_SURFACE = '#17233D'; // superficie alterna (p. ej. estado Pendiente)
const VX_CYAN = '#00E5FF'; // barras R4 · variación positiva R9
const VX_ON_CYAN = '#04121A'; // texto sobre cyan (contraste alto)
const VX_MAGENTA = '#FF2D7A'; // variación negativa R9 · estado Cancelado
const VX_YELLOW = '#FFD84D'; // acento de ticket promedio
const VX_ON_YELLOW = '#0A0E1A'; // texto sobre amarillo
const VX_TEXT = '#F2F5FF'; // etiquetas principales y valores
const VX_MUTED = '#8C97AD'; // ejes y subetiquetas
const VX_GRID = '#2B3A5C'; // rejilla horizontal y eje cero
const VX_BAR_EDGE = '#000000'; // borde de las barras

const TABS = [
  { id: 'resumen', label: 'Resumen & Alertas' },
  { id: 'productos', label: 'Productos' },
  { id: 'marcas', label: 'Marcas y Categorías' },
  { id: 'inventario', label: 'Inventario' },
  { id: 'pedidos', label: 'Pedidos' },
  { id: 'clientes', label: 'Clientes' },
  { id: 'auditoria', label: 'Auditoría' },
  { id: 'reportes', label: 'Reportes R1–R10' },
];

const REPORTES = [
  { id: 'r1', nombre: 'R1 · Top N clientes', desc: 'Top N clientes por monto comprado, cantidad de pedidos y productos distintos (con mínimo de pedidos).', params: ['anio', 'top', 'pedidos_minimos'] },
  { id: 'r2', nombre: 'R2 · Matriz cliente × categoría', desc: 'Matriz de monto comprado por cliente en cada categoría del catálogo, con total.', params: ['anio'] },
  { id: 'r3', nombre: 'R3 · Ventas mensuales por marca', desc: 'Ventas de los 12 meses del año para cada marca (CTE recursiva de meses).', params: ['anio'] },
  { id: 'r4', nombre: 'R4 · Evolución mensual', desc: 'Evolución mensual del año: ventas totales, cantidad de pedidos y ticket promedio.', params: ['anio'] },
  { id: 'r5', nombre: 'R5 · Top 10 productos', desc: 'Top 10 productos por unidades vendidas y por ingresos (DENSE_RANK). Usa modo unidades | ingresos.', params: ['anio', 'modo'] },
  { id: 'r6', nombre: 'R6 · Inventario crítico', desc: 'Productos activos con existencia igual o bajo el stock mínimo, con costo de reposición.', params: [] },
  { id: 'r7', nombre: 'R7 · Rentabilidad', desc: 'Ingresos, costo histórico, utilidad bruta y margen %, agrupado por producto o por categoría.', params: ['agrupar_por', 'anio'] },
  { id: 'r8', nombre: 'R8 · Clientes sin compras', desc: 'Clientes activos sin compras (o sin compras dentro del rango desde–hasta), con NOT EXISTS.', params: ['desde', 'hasta'] },
  { id: 'r9', nombre: 'R9 · Comparación temporal', desc: 'Comparación temporal mensual con LAG: ventas, variación absoluta y variación porcentual.', params: ['anio'] },
  { id: 'r10', nombre: 'R10 · Resumen de pedidos', desc: 'Resumen de pedidos parametrizado por estado y rango de fechas, con líneas y total.', params: ['estado', 'desde', 'hasta', 'cliente_id'] },
];

/* ── Utilidades ────────────────────────────────────────────────────────── */

/** Escapa SIEMPRE todo texto dinámico antes de meterlo en HTML. */
function esc(valor) {
  return String(valor ?? '').replace(/[&<>"']/g, (c) => ({
    '&': '&amp;',
    '<': '&lt;',
    '>': '&gt;',
    '"': '&quot;',
    "'": '&#39;',
  })[c]);
}

/** Número finito o null. */
function asNum(valor) {
  const n = Number(valor);
  return Number.isFinite(n) ? n : null;
}

/** Texto plano seguro (null → ''). */
function asStr(valor) {
  return valor == null ? '' : String(valor);
}

/** Booleano tolerante (BIT de SQL Server puede llegar como 0/1/'true'). */
function asBool(valor) {
  return valor === true || valor === 1 || valor === '1' || valor === 'true' || valor === 'True';
}

/** Fecha ISO → 'YYYY-MM-DD HH:MM' legible. */
function ffecha(valor) {
  return asStr(valor).replace('T', ' ').slice(0, 16) || '—';
}

/** ¿La columna parece un monto en colones? */
function esMonto(col) {
  return /total|venta|ventas|ingreso|utilidad|monto|costo|precio|tarifa|gasto|compra|ticket/i.test(String(col));
}

/** ¿La columna parece un porcentaje? */
function esPct(col) {
  return /pct|porcentaje/i.test(String(col));
}

/** Celda de tabla genérica: formatea montos con formatCRC, fechas y booleanos. */
function celda(col, valor) {
  if (valor === null || valor === undefined || valor === '') return '—';
  if (typeof valor === 'boolean') return valor ? 'Sí' : 'No';
  const nombre = String(col);
  const texto = asStr(valor);
  if (typeof valor === 'number') {
    if (esMonto(nombre)) return esc(formatCRC(valor));
    if (esPct(nombre)) return esc(`${valor > 0 ? '+' : ''}${valor.toFixed(2)}%`);
  } else if (/^-?\d+(\.\d+)?$/.test(texto)) {
    const n = Number(texto);
    if (esMonto(nombre)) return esc(formatCRC(n));
    if (esPct(nombre)) return esc(`${n > 0 ? '+' : ''}${n.toFixed(2)}%`);
  }
  if (/^\d{4}-\d{2}-\d{2}/.test(texto)) return esc(ffecha(texto));
  if (/^(true|false)$/i.test(texto) && /activo/i.test(nombre)) {
    return texto.toLowerCase() === 'true' ? 'Sí' : 'No';
  }
  return esc(texto);
}

/** Abrevia montos para ejes de gráficos: ₡1.2 M, ₡850 k… */
function abreviar(n) {
  const abs = Math.abs(n);
  const signo = n < 0 ? '-' : '';
  if (abs >= 1e9) return `${signo}₡${(abs / 1e9).toFixed(1)} MM`;
  if (abs >= 1e6) return `${signo}₡${(abs / 1e6).toFixed(1)} M`;
  if (abs >= 1e3) return `${signo}₡${(abs / 1e3).toFixed(1)} k`;
  return `${signo}₡${Math.round(abs)}`;
}

/** Abrevia porcentajes para ejes de gráficos: +1.2% / -3.5% / 0%. */
function abreviarPct(n) {
  if (!Number.isFinite(n)) return '0%';
  return `${n > 0 ? '+' : ''}${Number(n).toFixed(1)}%`;
}

/** Etiqueta de mes tolerante: 1..12, '2026-03-01', 'Enero'… */
function etiquetaMes(valor) {
  const n = asNum(valor);
  if (n !== null && n >= 1 && n <= 12 && !/\d{4}/.test(asStr(valor))) return MESES[n - 1];
  const texto = asStr(valor);
  const partido = /^(\d{4})-(\d{2})/.exec(texto);
  if (partido) {
    const mes = Number(partido[2]);
    return `${MESES[mes - 1] ?? partido[2]} ${partido[1]}`;
  }
  return texto.slice(0, 12);
}

/** Busca la primera columna que matchea la regex (sobre nombre en minúscula). */
function buscarCol(columnas, re) {
  const lista = Array.isArray(columnas) ? columnas : [];
  for (const col of lista) {
    if (re.test(String(col).toLowerCase())) return col;
  }
  return null;
}

/* ── Estado del panel (por montaje) ────────────────────────────────────── */

function estadoInicial() {
  return {
    pestana: 'resumen',
    resumen: null,
    productos: [],
    productoEditando: null,
    marcas: [],
    categorias: [],
    facetas: null,
    marcaEditando: null,
    categoriaEditando: null,
    criticos: [],
    movimientos: [],
    movimientoTipo: '',
    pedidos: [],
    pedidoFiltros: { estado: '', desde: '', hasta: '' },
    clientes: [],
    clienteEditando: null,
    auditoria: null,
    auditoriaTipo: 'ambas',
    reporte: 'r1',
    reporteDatos: null,
  };
}

/* ════════════════════════════════════════════════════════════════════════
   mountAdminView — punto de entrada (contrato §3.3)
   ════════════════════════════════════════════════════════════════════════ */

export async function mountAdminView(container, { onNavigate, showToast } = {}) {
  if (!container) return { destroy() { /* sin temporizadores propios */ } };

  const navegar = typeof onNavigate === 'function'
    ? onNavigate
    : (hash) => { globalThis.location.hash = String(hash ?? '').replace(/^#/, ''); };
  const toast = (mensaje) => {
    if (typeof showToast === 'function') showToast(String(mensaje ?? ''));
  };

  /* 1 · Control de acceso: SOLO rol ADMIN */
  const user = getCurrentUser();
  const rol = String(user?.rol ?? '').toUpperCase();
  if (rol !== 'ADMIN') {
    container.innerHTML = `
      <div class="vx-shell">
        <div class="vx-card" style="max-width:560px;margin:0 auto;text-align:center;">
          <p class="vx-kicker">VÓRTEX · Panel Administrativo</p>
          <h1 class="vx-title" style="font-size:max(22px,30px);">Acceso restringido</h1>
          <p class="vx-sub" style="margin:10px auto 18px;">
            Esta sección es exclusiva de cuentas con rol <strong>ADMIN</strong>.
            ${user ? 'Tu sesión actual no tiene permisos de administración.' : 'No hay una sesión activa.'}
            Iniciá sesión con una cuenta administradora para continuar.
          </p>
          <button type="button" class="vx-btn vx-btn-primary" data-ir-acceso>Ir a Acceso</button>
        </div>
      </div>`;
    const btnAcceso = container.querySelector('[data-ir-acceso]');
    if (btnAcceso) {
      btnAcceso.addEventListener('click', () => navegar('#acceso'));
    }
    return { destroy() { /* nada */ } };
  }

  /* 2 · Esqueleto editorial del panel */
  const S = estadoInicial();
  let generacion = 0; // invalida renders asíncronos obsoletos
  let mios = ++generacion;
  const vivo = () => mios === generacion && container.isConnected;

  container.innerHTML = `
    <div class="vx-shell">
      <header class="vx-head">
        <div>
          <p class="vx-kicker">VÓRTEX · Panel Administrativo</p>
          <h1 class="vx-title">Panel Admin</h1>
          <p class="vx-sub">Gestión de catálogo, inventario, pedidos, clientes, auditoría y reportes R1–R10.</p>
        </div>
        <p class="vx-kicker">${esc(user?.correo ?? '')}</p>
      </header>
      <nav class="vx-tabs" aria-label="Secciones del panel administrativo"></nav>
      <div class="vx-alert is-error" data-area="global" hidden role="alert"></div>
      <section class="admin-tab" data-area="tab"></section>
    </div>`;

  const nav = container.querySelector('.vx-tabs');
  const areaGlobal = container.querySelector('[data-area="global"]');
  const areaTab = container.querySelector('[data-area="tab"]');

  function mostrarErrorGlobal(err) {
    if (!areaGlobal) return;
    areaGlobal.textContent = err?.message || String(err || 'Error desconocido del backend.');
    areaGlobal.hidden = false;
  }
  function limpiarErrorGlobal() {
    if (areaGlobal) {
      areaGlobal.hidden = true;
      areaGlobal.textContent = '';
    }
  }

  function pintarTabs() {
    nav.innerHTML = TABS.map((t) => `
      <button type="button" class="vx-tab${S.pestana === t.id ? ' is-on' : ''}" data-tab="${esc(t.id)}"
              aria-current="${S.pestana === t.id ? 'page' : 'false'}">${esc(t.label)}</button>`).join('');
    for (const btn of nav.querySelectorAll('button.vx-tab')) {
      btn.addEventListener('click', () => cambiarPestana(btn.dataset.tab));
    }
  }

  function cambiarPestana(id) {
    if (!TABS.some((t) => t.id === id)) return;
    S.pestana = id;
    limpiarErrorGlobal();
    pintarTabs();
    mios = ++generacion;
    renderPestana();
  }

  const RENDERERS = {
    resumen: renderResumen,
    productos: renderProductos,
    marcas: renderMarcasCategorias,
    inventario: renderInventario,
    pedidos: renderPedidos,
    clientes: renderClientes,
    auditoria: renderAuditoria,
    reportes: renderReportes,
  };

  function renderPestana() {
    const fn = RENDERERS[S.pestana] || renderResumen;
    try {
      fn(areaTab);
    } catch (error) {
      mostrarErrorGlobal(error);
    }
  }

  /* ══════════════════════════════════════════════════════════════════════
     PESTAÑA 1 · Resumen & Alertas
     ══════════════════════════════════════════════════════════════════════ */

  async function renderResumen(section) {
    section.innerHTML = `
      <div class="vx-alert is-error" data-err hidden role="alert"></div>
      <p class="vx-kicker" data-cargando>Cargando resumen comercial…</p>
      <div data-contenido></div>`;

    const err = section.querySelector('[data-err]');
    const contenido = section.querySelector('[data-contenido]');
    const mostrarErr = (e) => {
      err.textContent = e?.message || String(e || 'Error del backend.');
      err.hidden = false;
      const c = section.querySelector('[data-cargando]');
      if (c) c.hidden = true;
    };

    let datos;
    try {
      datos = await adminFetchSummary();
    } catch (error) {
      mostrarErr(error);
      return;
    }
    if (!vivo()) return;
    S.resumen = datos;

    const alertas = Array.isArray(datos.alertas) ? datos.alertas : [];
    const kpi = (label, value, note, extra = '') => `
      <div class="vx-kpi ${extra}">
        <p class="vx-kpi-label">${esc(label)}</p>
        <p class="vx-kpi-value">${esc(value)}</p>
        ${note ? `<p class="vx-kpi-note">${esc(note)}</p>` : ''}
      </div>`;

    const colsAlertas = alertas.length ? Object.keys(alertas[0]) : [];
    const filasAlertas = alertas.map((fila) => `
      <tr>${colsAlertas.map((c) => `<td class="${/id|existencia|faltante|unidades|stock/i.test(c) ? 'is-num' : ''}">${celda(c, fila[c])}</td>`).join('')}</tr>`).join('');

    contenido.innerHTML = `
      <div class="vx-kpis">
        ${kpi('Ventas netas', formatCRC(datos.ventas_netas ?? 0), 'Total facturado (vw_resumen_comercial)')}
        ${kpi('Utilidad bruta', formatCRC(datos.utilidad_bruta ?? 0), 'Ventas − costo histórico')}
        ${kpi('Pedidos', String(asNum(datos.pedidos) ?? 0), 'Pedidos del período')}
        ${kpi('Alertas bajo mínimo', String(asNum(datos.bajo_minimo) ?? alertas.length), 'Productos en vw_inventario_critico', (asNum(datos.bajo_minimo) ?? alertas.length) > 0 ? 'is-alert' : '')}
      </div>
      <div class="vx-card" style="margin-top:16px;">
        <h3>Inventario crítico · vw_inventario_critico</h3>
        ${alertas.length === 0
          ? '<p>Sin alertas: ningún producto activo está bajo su stock mínimo.</p>'
          : `<div class="vx-table-wrap"><table class="vx-table">
              <thead><tr>${colsAlertas.map((c) => `<th class="${/id|existencia|faltante|unidades|stock/i.test(c) ? 'is-num' : ''}">${esc(c)}</th>`).join('')}</tr></thead>
              <tbody>${filasAlertas}</tbody>
            </table></div>`}
      </div>`;
  }

  /* ══════════════════════════════════════════════════════════════════════
     PESTAÑA 2 · Productos
     ══════════════════════════════════════════════════════════════════════ */

  /** Mapas nombre→id derivados de las filas reales de sp_admin_listar_productos. */
  function mapasIdsDeProductos(filas) {
    const mapas = { tipo: new Map(), plataforma: new Map(), region: new Map(), marca: new Map(), categoria: new Map() };
    for (const p of filas || []) {
      const par = (mapa, idKey, nomKey) => {
        const id = asNum(p[idKey]);
        const nom = asStr(p[nomKey]).trim();
        if (id !== null && nom && !mapa.has(nom)) mapa.set(nom, id);
      };
      par(mapas.tipo, 'tipo_producto_id', 'tipo_producto');
      par(mapas.tipo, 'tipo_id', 'tipo');
      par(mapas.plataforma, 'plataforma_id', 'plataforma');
      par(mapas.region, 'region_id', 'region');
      par(mapas.marca, 'marca_id', 'marca');
      par(mapas.categoria, 'categoria_id', 'categoria');
    }
    return mapas;
  }

  /** Opciones únicas [{id, nombre}] ordenadas por nombre, desde varios orígenes. */
  function opcionesDesde(mapa, extraNombres = []) {
    const porNombre = new Map();
    for (const [nombre, id] of mapa.entries()) porNombre.set(nombre, id);
    for (const nombre of extraNombres) {
      const limpio = asStr(nombre).trim();
      if (limpio && !porNombre.has(limpio)) porNombre.set(limpio, null);
    }
    return [...porNombre.entries()]
      .map(([nombre, id]) => ({ id, nombre }))
      .sort((a, b) => a.nombre.localeCompare(b.nombre, 'es'));
  }

  function optionHtml(opciones, valorActual, conVacio = true, textoVacio = '— Elegí una opción —') {
    const lista = (conVacio ? [{ id: null, nombre: textoVacio }, ...opciones] : opciones)
      .map((op) => `<option value="${op.id === null || op.id === undefined ? '' : esc(op.id)}"${String(op.id ?? '') === String(valorActual ?? '') ? ' selected' : ''}>${esc(op.nombre)}</option>`)
      .join('');
    return lista || '<option value="">— Sin datos —</option>';
  }

  async function renderProductos(section) {
    section.innerHTML = `
      <div class="vx-alert is-error" data-err hidden role="alert"></div>
      <p class="vx-kicker" data-cargando>Cargando catálogo administrativo…</p>
      <div data-contenido></div>`;

    const err = section.querySelector('[data-err]');
    const contenido = section.querySelector('[data-contenido]');
    const mostrarErr = (e) => {
      err.textContent = e?.message || String(e || 'Error del backend.');
      err.hidden = false;
    };

    let marcas, categorias, facetas;
    try {
      [marcas, categorias, facetas] = await Promise.all([
        adminFetchBrands().catch(() => []),
        adminFetchCategories().catch(() => []),
        fetchFacets().catch(() => null),
      ]);
    } catch (error) {
      mostrarErr(error);
      return;
    }
    let productos;
    try {
      productos = await adminFetchProducts({ q: '', activo: '' });
    } catch (error) {
      mostrarErr(error);
      return;
    }
    if (!vivo()) return;
    S.marcas = marcas; S.categorias = categorias; S.facetas = facetas; S.productos = productos;
    S.productoEditando = null;

    const mapas = mapasIdsDeProductos(productos);
    const nombresFaceta = (clave) => (Array.isArray(facetas?.[clave]) ? facetas[clave] : []);
    const nombres = (lista) => lista.map((x) => (typeof x === 'string' ? x : x?.nombre ?? '')).filter(Boolean);
    S.opciones = {
      marcas: opcionesDesde(
        new Map([...mapas.marca, ...marcas.map((m) => [asStr(m.nombre), asNum(m.marca_id ?? m.id)])].filter(([, id]) => id !== null)),
        nombres(nombresFaceta('marcas')),
      ),
      categorias: opcionesDesde(
        new Map([...mapas.categoria, ...categorias.map((c) => [asStr(c.nombre), asNum(c.categoria_id ?? c.id)])].filter(([, id]) => id !== null)),
        nombres(nombresFaceta('categorias')),
      ),
      tipos: opcionesDesde(mapas.tipo, nombres(nombresFaceta('tipos')).filter((t) => mapas.tipo.has(t))),
      plataformas: opcionesDesde(mapas.plataforma, nombres(nombresFaceta('plataformas')).filter((t) => mapas.plataforma.has(t))),
      regiones: opcionesDesde(mapas.region, nombres(nombresFaceta('regiones')).filter((t) => mapas.region.has(t))),
    };

    const editar = S.productoEditando;
    const modo = editar ? 'editar' : 'crear';

    contenido.innerHTML = `
      <div class="vx-grid-2" style="align-items:start;">
        <div class="vx-card">
          <h3>${modo === 'editar' ? `Editar producto #${esc(editar.producto_id)}` : 'Crear producto'}</h3>
          <form class="vx-form" data-form-producto>
            <div class="vx-form-row">
              <div class="vx-field"><label for="pf-sku">SKU *</label>
                <input id="pf-sku" class="vx-input" name="sku" value="${modo === 'editar' ? esc(editar.sku ?? '') : ''}" ${modo === 'editar' ? 'disabled' : 'required'} placeholder="VTX-STEAM-001"></div>
              <div class="vx-field"><label for="pf-nombre">Nombre *</label>
                <input id="pf-nombre" class="vx-input" name="nombre" required maxlength="120" value="${modo === 'editar' ? esc(editar.nombre ?? '') : ''}" placeholder="Juego / Gift Card…"></div>
            </div>
            <div class="vx-field"><label for="pf-desc">Descripción</label>
              <textarea id="pf-desc" class="vx-textarea" name="descripcion" style="min-height:64px;">${modo === 'editar' ? esc(editar.descripcion ?? '') : ''}</textarea></div>
            <div class="vx-field"><label for="pf-requisitos">Requisitos</label>
              <textarea id="pf-requisitos" class="vx-textarea" name="requisitos" style="min-height:52px;">${modo === 'editar' ? esc(editar.requisitos ?? '') : ''}</textarea></div>
            <div class="vx-form-row">
              <div class="vx-field"><label for="pf-marca">Marca *</label>
                <select id="pf-marca" class="vx-select" name="marca_id">${optionHtml(S.opciones.marcas, modo === 'editar' ? editar.marca_id : null)}</select></div>
              <div class="vx-field"><label for="pf-categoria">Categoría *</label>
                <select id="pf-categoria" class="vx-select" name="categoria_id">${optionHtml(S.opciones.categorias, modo === 'editar' ? editar.categoria_id : null)}</select></div>
            </div>
            <div class="vx-form-row">
              <div class="vx-field"><label for="pf-tipo">Tipo de producto *</label>
                <select id="pf-tipo" class="vx-select" name="tipo_producto_id">${optionHtml(S.opciones.tipos, modo === 'editar' ? editar.tipo_producto_id : null)}</select></div>
              <div class="vx-field"><label for="pf-plataforma">Plataforma *</label>
                <select id="pf-plataforma" class="vx-select" name="plataforma_id">${optionHtml(S.opciones.plataformas, modo === 'editar' ? editar.plataforma_id : null)}</select></div>
              <div class="vx-field"><label for="pf-region">Región *</label>
                <select id="pf-region" class="vx-select" name="region_id">${optionHtml(S.opciones.regiones, modo === 'editar' ? editar.region_id : null)}</select></div>
            </div>
            <div class="vx-form-row">
              <div class="vx-field"><label for="pf-precio">Precio actual (₡) *</label>
                <input id="pf-precio" class="vx-input" name="precio_actual" type="number" min="0" step="1" required value="${modo === 'editar' ? esc(editar.precio_actual ?? '') : ''}" placeholder="15000"></div>
              <div class="vx-field"><label for="pf-anterior">Precio anterior (₡)</label>
                <input id="pf-anterior" class="vx-input" name="precio_anterior" type="number" min="0" step="1" value="${modo === 'editar' && editar.precio_anterior != null ? esc(editar.precio_anterior) : ''}" placeholder="20000"></div>
              <div class="vx-field"><label for="pf-costo">Costo (₡) *</label>
                <input id="pf-costo" class="vx-input" name="costo_actual" type="number" min="0" step="1" value="${modo === 'editar' ? esc(editar.costo_actual ?? '') : ''}" placeholder="9000"></div>
            </div>
            <div class="vx-form-row">
              ${modo === 'crear' ? `
              <div class="vx-field"><label for="pf-exist">Existencia inicial *</label>
                <input id="pf-exist" class="vx-input" name="existencia_inicial" type="number" min="0" step="1" value="0" placeholder="25"></div>` : ''}
              <div class="vx-field"><label for="pf-minimo">Stock mínimo *</label>
                <input id="pf-minimo" class="vx-input" name="stock_minimo" type="number" min="0" step="1" value="${modo === 'editar' ? esc(editar.stock_minimo ?? 3) : 3}"></div>
              <label class="vx-field" style="flex-direction:row;align-items:center;gap:8px;flex:0 1 auto;">
                <input type="checkbox" name="destacado"${modo === 'editar' ? (asBool(editar.destacado) ? ' checked' : '') : ''} style="min-width:18px;min-height:18px;"> <span class="vx-label">Destacado</span>
              </label>
              ${modo === 'editar' ? `
              <label class="vx-field" style="flex-direction:row;align-items:center;gap:8px;flex:0 1 auto;">
                <input type="checkbox" name="activo"${asBool(editar.activo) ? ' checked' : ''} style="min-width:18px;min-height:18px;"> <span class="vx-label">Activo</span>
              </label>` : ''}
            </div>
            <div class="vx-form-row">
              <button type="submit" class="vx-btn vx-btn-primary">${modo === 'editar' ? 'Guardar cambios' : 'Crear producto'}</button>
              ${modo === 'editar' ? '<button type="button" class="vx-btn" data-cancelar-producto>Cancelar edición</button>' : ''}
            </div>
          </form>
        </div>

        <div class="vx-card">
          <h3>Catálogo completo (activos e inactivos)</h3>
          <form class="vx-form-row" data-form-busqueda style="margin-bottom:10px;">
            <div class="vx-field" style="flex:2 1 220px;"><label for="pf-q">Buscador</label>
              <input id="pf-q" class="vx-input" name="q" placeholder="SKU, nombre o marca…" value=""></div>
            <div class="vx-field" style="flex:1 1 150px;"><label for="pf-activo">Estado</label>
              <select id="pf-activo" class="vx-select" name="activo">
                <option value="">Todos</option>
                <option value="true">Activos</option>
                <option value="false">Inactivos</option>
              </select></div>
            <button type="submit" class="vx-btn">Buscar</button>
          </form>
          <div data-tabla-productos></div>
        </div>
      </div>`;

    const tablaProductos = contenido.querySelector('[data-tabla-productos]');
    const pintarTablaProductos = (filas) => {
      if (!Array.isArray(filas) || filas.length === 0) {
        tablaProductos.innerHTML = '<p>No hay productos que coincidan con la búsqueda.</p>';
        return;
      }
      tablaProductos.innerHTML = `
        <div class="vx-table-wrap"><table class="vx-table">
          <thead><tr>
            <th>SKU</th><th>Nombre</th><th>Marca</th><th>Tipo</th><th>Plataforma / Región</th>
            <th class="is-num">Precio</th><th class="is-num">Exist.</th><th class="is-num">Mín.</th><th>Estado</th><th class="vx-actions">Acciones</th>
          </tr></thead>
          <tbody>
            ${filas.map((p) => `
              <tr>
                <td>${esc(p.sku ?? '')}</td>
                <td>${esc(p.nombre ?? '')}</td>
                <td>${esc(p.marca ?? '')}</td>
                <td>${esc(p.tipo_producto ?? p.tipo ?? '')}</td>
                <td>${esc(`${asStr(p.plataforma)} / ${asStr(p.region)}`)}</td>
                <td class="is-num">${p.precio_actual != null ? esc(formatCRC(p.precio_actual)) : '—'}</td>
                <td class="is-num">${esc(asNum(p.existencia) ?? p.existencia ?? '—')}</td>
                <td class="is-num">${esc(asNum(p.stock_minimo) ?? p.stock_minimo ?? '—')}</td>
                <td>${asBool(p.activo) ? 'Activo' : 'Inactivo'}</td>
                <td class="vx-actions">
                  <button type="button" class="vx-btn vx-btn-sm" data-editar-producto="${esc(p.producto_id)}">Editar</button>
                  ${asBool(p.activo) ? `<button type="button" class="vx-btn vx-btn-sm vx-btn-danger" data-desactivar-producto="${esc(p.producto_id)}">Desactivar</button>` : ''}
                </td>
              </tr>`).join('')}
          </tbody>
        </table></div>
        <p class="vx-kicker" style="margin-top:8px;">${filas.length} producto(s) listados</p>`;

      for (const btn of tablaProductos.querySelectorAll('[data-editar-producto]')) {
        btn.addEventListener('click', () => {
          const fila = filas.find((p) => String(p.producto_id) === String(btn.dataset.editarProducto));
          if (!fila) return;
          S.productoEditando = fila;
          renderProductos(section);
        });
      }
      for (const btn of tablaProductos.querySelectorAll('[data-desactivar-producto]')) {
        btn.addEventListener('click', async () => {
          btn.disabled = true;
          try {
            await adminDeactivateProduct(btn.dataset.desactivarProducto);
            toast('Producto desactivado.');
            await refrescarProductos(section, '');
          } catch (error) {
            mostrarErr(error);
            btn.disabled = false;
          }
        });
      }
    };

    pintarTablaProductos(productos);

    async function refrescarProductos(sec, activoOverride) {
      const q = sec.querySelector('#pf-q')?.value ?? '';
      const activo = activoOverride ?? sec.querySelector('#pf-activo')?.value ?? '';
      try {
        const filas = await adminFetchProducts({ q, activo });
        if (!vivo()) return;
        S.productos = filas;
        const mapasNuevos = mapasIdsDeProductos(filas);
        for (const clave of ['marca', 'categoria', 'tipo', 'plataforma', 'region']) {
          for (const [nombre, id] of mapasNuevos[clave]) {
            if (!S.opciones[clave].some((o) => o.nombre === nombre)) S.opciones[clave].push({ id, nombre });
          }
        }
        pintarTablaProductos(filas);
      } catch (error) {
        mostrarErr(error);
      }
    }

    const formBusqueda = contenido.querySelector('[data-form-busqueda]');
    formBusqueda.addEventListener('submit', (e) => {
      e.preventDefault();
      err.hidden = true;
      refrescarProductos(section, undefined);
    });

    const formProducto = contenido.querySelector('[data-form-producto]');
    formProducto.addEventListener('submit', async (e) => {
      e.preventDefault();
      err.hidden = true;
      const datos = new FormData(formProducto);
      const val = (k) => asStr(datos.get(k)).trim();
      const numO = (k) => (val(k) === '' ? null : Number(val(k)));
      const botones = formProducto.querySelectorAll('button[type="submit"]');
      botones.forEach((b) => { b.disabled = true; });
      try {
        if (modo === 'crear') {
          await adminCreateProduct({
            sku: val('sku'),
            nombre: val('nombre'),
            descripcion: val('descripcion') || null,
            requisitos: val('requisitos') || null,
            marca_id: numO('marca_id'),
            categoria_id: numO('categoria_id'),
            tipo_producto_id: numO('tipo_producto_id'),
            plataforma_id: numO('plataforma_id'),
            region_id: numO('region_id'),
            precio_actual: numO('precio_actual') ?? 0,
            precio_anterior: numO('precio_anterior'),
            costo_actual: numO('costo_actual') ?? 0,
            existencia_inicial: numO('existencia_inicial') ?? 0,
            stock_minimo: numO('stock_minimo') ?? 3,
            destacado: Boolean(datos.get('destacado')),
          });
          toast('Producto creado con éxito.');
        } else {
          await adminUpdateProduct(editar.producto_id, {
            nombre: val('nombre'),
            descripcion: val('descripcion') || null,
            precio_actual: numO('precio_actual'),
            precio_anterior: numO('precio_anterior'),
            costo_actual: numO('costo_actual'),
            stock_minimo: numO('stock_minimo'),
            destacado: Boolean(datos.get('destacado')),
            activo: Boolean(datos.get('activo')),
          });
          toast('Producto actualizado.');
        }
        S.productoEditando = null;
        renderProductos(section); // re-render completo (recarga el catálogo y vuelve a modo crear)
      } catch (error) {
        mostrarErr(error); // mensaje REAL de SQL Server (SKU duplicado, FK, etc.)
      } finally {
        botones.forEach((b) => { b.disabled = false; });
      }
    });

    const cancelarBtn = contenido.querySelector('[data-cancelar-producto]');
    if (cancelarBtn) {
      cancelarBtn.addEventListener('click', () => {
        S.productoEditando = null;
        renderProductos(section);
      });
    }
  }

  /* ══════════════════════════════════════════════════════════════════════
     PESTAÑA 3 · Marcas y Categorías
     ══════════════════════════════════════════════════════════════════════ */

  async function renderMarcasCategorias(section) {
    section.innerHTML = `
      <div class="vx-alert is-error" data-err hidden role="alert"></div>
      <p class="vx-kicker" data-cargando>Cargando marcas y categorías…</p>
      <div class="vx-grid-2" data-contenido style="align-items:start;"></div>`;

    const err = section.querySelector('[data-err]');
    const contenido = section.querySelector('[data-contenido]');
    const mostrarErr = (e) => {
      err.textContent = e?.message || String(e || 'Error del backend.');
      err.hidden = false;
    };

    let marcas, categorias;
    try {
      [marcas, categorias] = await Promise.all([adminFetchBrands(), adminFetchCategories()]);
    } catch (error) {
      mostrarErr(error);
      return;
    }
    if (!vivo()) return;
    S.marcas = marcas; S.categorias = categorias;
    contenido.querySelector('[data-cargando]')?.remove();

    contenido.innerHTML = `
      <div class="vx-card">
        <h3>Marcas · sp_marca_crud</h3>
        <form class="vx-form" data-form-marca style="margin-bottom:12px;">
          <input type="hidden" name="marca_id" value="${S.marcaEditando ? esc(S.marcaEditando.marca_id ?? '') : ''}">
          <div class="vx-form-row">
            <div class="vx-field"><label>Nombre *</label>
              <input class="vx-input" name="nombre" required maxlength="60" value="${S.marcaEditando ? esc(S.marcaEditando.nombre ?? '') : ''}" placeholder="Nintendo…"></div>
            <div class="vx-field"><label>País</label>
              <input class="vx-input" name="pais" maxlength="40" value="${S.marcaEditando ? esc(S.marcaEditando.pais ?? '') : ''}" placeholder="JPN"></div>
          </div>
          <div class="vx-form-row">
            <button type="submit" class="vx-btn vx-btn-primary">${S.marcaEditando ? 'Actualizar marca' : 'Crear marca'}</button>
            ${S.marcaEditando ? '<button type="button" class="vx-btn" data-cancelar-marca>Cancelar</button>' : ''}
          </div>
        </form>
        <div data-tabla-marcas></div>
      </div>
      <div class="vx-card">
        <h3>Categorías · sp_categoria_crud</h3>
        <form class="vx-form" data-form-categoria style="margin-bottom:12px;">
          <input type="hidden" name="categoria_id" value="${S.categoriaEditando ? esc(S.categoriaEditando.categoria_id ?? '') : ''}">
          <div class="vx-field"><label>Nombre *</label>
            <input class="vx-input" name="nombre" required maxlength="60" value="${S.categoriaEditando ? esc(S.categoriaEditando.nombre ?? '') : ''}" placeholder="Acción / Aventura…"></div>
          <div class="vx-field"><label>Descripción</label>
            <input class="vx-input" name="descripcion" maxlength="200" value="${S.categoriaEditando ? esc(S.categoriaEditando.descripcion ?? '') : ''}" placeholder="Género del contenido…"></div>
          <div class="vx-form-row">
            <button type="submit" class="vx-btn vx-btn-primary">${S.categoriaEditando ? 'Actualizar categoría' : 'Crear categoría'}</button>
            ${S.categoriaEditando ? '<button type="button" class="vx-btn" data-cancelar-categoria>Cancelar</button>' : ''}
          </div>
        </form>
        <div data-tabla-categorias></div>
      </div>`;

    const tablaMarcas = contenido.querySelector('[data-tabla-marcas]');
    const tablaCategorias = contenido.querySelector('[data-tabla-categorias]');

    tablaMarcas.innerHTML = `
      <div class="vx-table-wrap"><table class="vx-table">
        <thead><tr><th class="is-num">ID</th><th>Nombre</th><th>País</th><th>Estado</th><th class="vx-actions">Acciones</th></tr></thead>
        <tbody>
          ${marcas.length === 0 ? '<tr><td colspan="5">Sin marcas registradas.</td></tr>' : marcas.map((m) => `
            <tr>
              <td class="is-num">${esc(m.marca_id ?? m.id ?? '')}</td>
              <td>${esc(m.nombre ?? '')}</td>
              <td>${esc(m.pais ?? '—')}</td>
              <td>${asBool(m.activo) ? 'Activa' : 'Inactiva'}</td>
              <td class="vx-actions">
                <button type="button" class="vx-btn vx-btn-sm" data-editar-marca="${esc(m.marca_id ?? m.id)}">Editar</button>
                <button type="button" class="vx-btn vx-btn-sm vx-btn-danger" data-borrar-marca="${esc(m.marca_id ?? m.id)}">Desactivar</button>
              </td>
            </tr>`).join('')}
        </tbody>
      </table></div>`;

    tablaCategorias.innerHTML = `
      <div class="vx-table-wrap"><table class="vx-table">
        <thead><tr><th class="is-num">ID</th><th>Nombre</th><th>Descripción</th><th>Estado</th><th class="vx-actions">Acciones</th></tr></thead>
        <tbody>
          ${categorias.length === 0 ? '<tr><td colspan="5">Sin categorías registradas.</td></tr>' : categorias.map((c) => `
            <tr>
              <td class="is-num">${esc(c.categoria_id ?? c.id ?? '')}</td>
              <td>${esc(c.nombre ?? '')}</td>
              <td>${esc(c.descripcion ?? '—')}</td>
              <td>${asBool(c.activo) ? 'Activa' : 'Inactiva'}</td>
              <td class="vx-actions">
                <button type="button" class="vx-btn vx-btn-sm" data-editar-categoria="${esc(c.categoria_id ?? c.id)}">Editar</button>
                <button type="button" class="vx-btn vx-btn-sm vx-btn-danger" data-borrar-categoria="${esc(c.categoria_id ?? c.id)}">Desactivar</button>
              </td>
            </tr>`).join('')}
        </tbody>
      </table></div>`;

    for (const btn of tablaMarcas.querySelectorAll('[data-editar-marca]')) {
      btn.addEventListener('click', () => {
        S.marcaEditando = marcas.find((m) => String(m.marca_id ?? m.id) === String(btn.dataset.editarMarca)) || null;
        renderMarcasCategorias(section);
      });
    }
    for (const btn of tablaMarcas.querySelectorAll('[data-borrar-marca]')) {
      btn.addEventListener('click', async () => {
        btn.disabled = true;
        try {
          await adminDeleteBrand(btn.dataset.borrarMarca);
          toast('Marca desactivada.');
          S.marcaEditando = null;
          renderMarcasCategorias(section);
        } catch (error) {
          mostrarErr(error);
          btn.disabled = false;
        }
      });
    }
    for (const btn of tablaCategorias.querySelectorAll('[data-editar-categoria]')) {
      btn.addEventListener('click', () => {
        S.categoriaEditando = categorias.find((c) => String(c.categoria_id ?? c.id) === String(btn.dataset.editarCategoria)) || null;
        renderMarcasCategorias(section);
      });
    }
    for (const btn of tablaCategorias.querySelectorAll('[data-borrar-categoria]')) {
      btn.addEventListener('click', async () => {
        btn.disabled = true;
        try {
          await adminDeleteCategory(btn.dataset.borrarCategoria);
          toast('Categoría desactivada.');
          S.categoriaEditando = null;
          renderMarcasCategorias(section);
        } catch (error) {
          mostrarErr(error);
          btn.disabled = false;
        }
      });
    }

    const formMarca = contenido.querySelector('[data-form-marca]');
    formMarca.addEventListener('submit', async (e) => {
      e.preventDefault();
      err.hidden = true;
      const datos = new FormData(formMarca);
      try {
        await adminSaveBrand({
          marca_id: asStr(datos.get('marca_id')) || null,
          nombre: asStr(datos.get('nombre')),
          pais: asStr(datos.get('pais')) || null,
          activo: true,
        });
        toast('Marca guardada.');
        S.marcaEditando = null;
        renderMarcasCategorias(section);
      } catch (error) {
        mostrarErr(error);
      }
    });
    contenido.querySelector('[data-cancelar-marca]')?.addEventListener('click', () => {
      S.marcaEditando = null;
      renderMarcasCategorias(section);
    });

    const formCategoria = contenido.querySelector('[data-form-categoria]');
    formCategoria.addEventListener('submit', async (e) => {
      e.preventDefault();
      err.hidden = true;
      const datos = new FormData(formCategoria);
      try {
        await adminSaveCategory({
          categoria_id: asStr(datos.get('categoria_id')) || null,
          nombre: asStr(datos.get('nombre')),
          descripcion: asStr(datos.get('descripcion')) || null,
          activo: true,
        });
        toast('Categoría guardada.');
        S.categoriaEditando = null;
        renderMarcasCategorias(section);
      } catch (error) {
        mostrarErr(error);
      }
    });
    contenido.querySelector('[data-cancelar-categoria]')?.addEventListener('click', () => {
      S.categoriaEditando = null;
      renderMarcasCategorias(section);
    });
  }

  /* ══════════════════════════════════════════════════════════════════════
     PESTAÑA 4 · Inventario
     ══════════════════════════════════════════════════════════════════════ */

  async function renderInventario(section) {
    section.innerHTML = `
      <div class="vx-alert is-error" data-err hidden role="alert"></div>
      <p class="vx-kicker" data-cargando>Cargando inventario…</p>
      <div data-contenido></div>`;

    const err = section.querySelector('[data-err]');
    const contenido = section.querySelector('[data-contenido]');
    const mostrarErr = (e) => {
      err.textContent = e?.message || String(e || 'Error del backend.');
      err.hidden = false;
    };

    let criticos, movimientos, productos;
    try {
      [criticos, movimientos, productos] = await Promise.all([
        adminFetchCriticalInventory(),
        adminFetchMovements({ tipo: S.movimientoTipo || undefined }),
        adminFetchProducts({ activo: 'true' }).catch(() => []),
      ]);
    } catch (error) {
      mostrarErr(error);
      return;
    }
    if (!vivo()) return;
    S.criticos = criticos; S.movimientos = movimientos; S.productos = productos;

    const tablaCriticos = criticos.length === 0
      ? '<p>Sin productos bajo el stock mínimo.</p>'
      : (() => {
          const cols = Object.keys(criticos[0]);
          return `<div class="vx-table-wrap"><table class="vx-table">
            <thead><tr>${cols.map((c) => `<th class="${/id|existencia|unidades|stock/i.test(c) ? 'is-num' : ''}">${esc(c)}</th>`).join('')}</tr></thead>
            <tbody>${criticos.map((f) => `<tr>${cols.map((c) => `<td class="${/id|existencia|unidades|stock/i.test(c) ? 'is-num' : ''}">${celda(c, f[c])}</td>`).join('')}</tr>`).join('')}</tbody>
          </table></div>`;
        })();

    const tablaMovs = movimientos.length === 0
      ? '<p>No hay movimientos registrados para este filtro.</p>'
      : `<div class="vx-table-wrap"><table class="vx-table">
          <thead><tr><th class="is-num">#</th><th>Fecha</th><th>SKU</th><th>Producto</th><th>Tipo</th><th class="is-num">Signo</th><th class="is-num">Cant.</th><th>Usuario</th><th class="is-num">Pedido</th><th>Motivo</th></tr></thead>
          <tbody>${movimientos.map((m) => `
            <tr>
              <td class="is-num">${esc(m.movimiento_id ?? '')}</td>
              <td>${esc(ffecha(m.fecha))}</td>
              <td>${esc(m.sku ?? '')}</td>
              <td>${esc(m.producto_nombre ?? '')}</td>
              <td>${esc(m.tipo ?? '')}</td>
              <td class="is-num">${asNum(m.signo) > 0 ? '+' : ''}${esc(m.signo ?? '')}</td>
              <td class="is-num">${esc(m.cantidad ?? '')}</td>
              <td>${esc(m.usuario_correo ?? '')}</td>
              <td class="is-num">${esc(m.pedido_id ?? '—')}</td>
              <td>${esc(m.motivo ?? '')}</td>
            </tr>`).join('')}</tbody>
        </table></div>
        <p class="vx-kicker" style="margin-top:8px;">${movimientos.length} movimiento(s) · filtro: ${esc(S.movimientoTipo || 'Todos')}</p>`;

    contenido.innerHTML = `
      <div class="vx-grid-2" style="align-items:start;margin-bottom:16px;">
        <div class="vx-card">
          <h3>Registrar movimiento · sp_registrar_movimiento_inventario</h3>
          <form class="vx-form" data-form-movimiento>
            <div class="vx-field"><label for="im-producto">Producto *</label>
              <select id="im-producto" class="vx-select" name="producto_id" required>
                <option value="">— Elegí un producto —</option>
                ${productos.map((p) => `<option value="${esc(p.producto_id)}">${esc(`#${p.producto_id} · ${p.sku} · ${p.nombre} (exist: ${asNum(p.existencia) ?? 0})`)}</option>`).join('')}
              </select></div>
            <div class="vx-form-row">
              <div class="vx-field"><label for="im-tipo">Tipo *</label>
                <select id="im-tipo" class="vx-select" name="tipo">${TIPOS_MOVIMIENTO.map((t) => `<option value="${esc(t)}">${esc(t)}</option>`).join('')}</select></div>
              <div class="vx-field"><label for="im-cantidad">Cantidad *</label>
                <input id="im-cantidad" class="vx-input" name="cantidad" type="number" min="1" step="1" required placeholder="10"></div>
              <div class="vx-field"><label for="im-signo">Signo *</label>
                <select id="im-signo" class="vx-select" name="signo">
                  <option value="1">+1 (suma existencias)</option>
                  <option value="-1">−1 (resta existencias)</option>
                </select></div>
            </div>
            <div class="vx-field"><label for="im-motivo">Motivo *</label>
              <textarea id="im-motivo" class="vx-textarea" name="motivo" style="min-height:56px;" required placeholder="Compra a proveedor, mermas, ajuste de conteo físico…"></textarea></div>
            <div class="vx-form-row">
              <button type="submit" class="vx-btn vx-btn-primary">Registrar movimiento</button>
            </div>
          </form>
          <p class="vx-kicker" style="margin-top:8px;">Si una Salida deja la existencia en negativo, SQL Server lanza THROW 50030 y el error real se muestra acá.</p>
        </div>
        <div class="vx-card">
          <h3>Alertas bajo mínimo · vw_inventario_critico</h3>
          ${tablaCriticos}
        </div>
      </div>
      <div class="vx-card">
        <h3>Historial de movimientos · sp_listar_movimientos_inventario</h3>
        <form class="vx-form-row" data-form-filtro-movs style="margin-bottom:10px;">
          <div class="vx-field" style="flex:0 1 220px;"><label for="im-filtro-tipo">Filtrar por tipo</label>
            <select id="im-filtro-tipo" class="vx-select" name="tipo">
              <option value="">Todos</option>
              ${TIPOS_MOVIMIENTO.map((t) => `<option value="${esc(t)}"${S.movimientoTipo === t ? ' selected' : ''}>${esc(t)}</option>`).join('')}
            </select></div>
          <button type="submit" class="vx-btn">Aplicar filtro</button>
        </form>
        ${tablaMovs}
      </div>`;

    const formMov = contenido.querySelector('[data-form-movimiento]');
    const selTipo = formMov.querySelector('#im-tipo');
    const selSigno = formMov.querySelector('#im-signo');
    selTipo.addEventListener('change', () => {
      const signoDefault = selTipo.value === 'Salida' ? '-1' : '1';
      selSigno.value = signoDefault;
    });
    selSigno.value = '1';

    formMov.addEventListener('submit', async (e) => {
      e.preventDefault();
      err.hidden = true;
      const datos = new FormData(formMov);
      try {
        await adminCreateMovement({
          producto_id: asStr(datos.get('producto_id')),
          tipo: asStr(datos.get('tipo')),
          cantidad: Number(asStr(datos.get('cantidad'))),
          signo: Number(asStr(datos.get('signo'))),
          motivo: asStr(datos.get('motivo')),
        });
        toast('Movimiento registrado.');
        renderInventario(section); // refresca críticos + historial
      } catch (error) {
        mostrarErr(error); // p. ej.: "The statement has been terminated." + "Stock resultante sería negativo…" (THROW 50030 real)
      }
    });

    contenido.querySelector('[data-form-filtro-movs]').addEventListener('submit', (e) => {
      e.preventDefault();
      S.movimientoTipo = asStr(contenido.querySelector('#im-filtro-tipo').value);
      renderInventario(section);
    });
  }

  /* ══════════════════════════════════════════════════════════════════════
     PESTAÑA 5 · Pedidos
     ══════════════════════════════════════════════════════════════════════ */

  async function renderPedidos(section) {
    section.innerHTML = `
      <div class="vx-alert is-error" data-err hidden role="alert"></div>
      <div class="vx-card">
        <h3>Filtros · sp_reporte_r10</h3>
        <form class="vx-form-row" data-form-filtro>
          <div class="vx-field" style="flex:0 1 200px;"><label for="po-estado">Estado</label>
            <select id="po-estado" class="vx-select" name="estado">
              <option value="">Todos</option>
              ${ESTADOS_PEDIDO.map((es) => `<option value="${esc(es)}"${S.pedidoFiltros.estado === es ? ' selected' : ''}>${esc(es)}</option>`).join('')}
            </select></div>
          <div class="vx-field"><label for="po-desde">Desde</label>
            <input id="po-desde" class="vx-input" type="date" name="desde" value="${esc(S.pedidoFiltros.desde)}"></div>
          <div class="vx-field"><label for="po-hasta">Hasta</label>
            <input id="po-hasta" class="vx-input" type="date" name="hasta" value="${esc(S.pedidoFiltros.hasta)}"></div>
          <button type="submit" class="vx-btn vx-btn-primary">Aplicar filtros</button>
        </form>
      </div>
      <p class="vx-kicker" data-cargando style="margin-top:12px;">Cargando pedidos…</p>
      <div data-contenido style="margin-top:12px;"></div>`;

    const err = section.querySelector('[data-err]');
    const contenido = section.querySelector('[data-contenido]');
    const mostrarErr = (e) => {
      err.textContent = e?.message || String(e || 'Error del backend.');
      err.hidden = false;
    };

    async function cargarPedidos(filtros) {
      const carga = section.querySelector('[data-cargando]');
      if (carga) carga.hidden = false;
      contenido.innerHTML = '';
      let pedidos;
      try {
        pedidos = await adminFetchOrders(filtros);
      } catch (error) {
        if (carga) carga.hidden = true;
        mostrarErr(error);
        return;
      }
      if (!vivo()) return;
      S.pedidos = pedidos;
      if (carga) carga.hidden = true;

      if (!Array.isArray(pedidos) || pedidos.length === 0) {
        contenido.innerHTML = '<div class="vx-card"><p>No hay pedidos para los filtros aplicados.</p></div>';
        return;
      }

      contenido.innerHTML = `
        <div class="vx-card">
          <h3>Pedidos (${pedidos.length})</h3>
          <div class="vx-table-wrap"><table class="vx-table">
            <thead><tr>
              <th class="is-num">#</th><th>Fecha</th><th>Cliente</th><th>Estado</th>
              <th class="is-num">Líneas</th><th class="is-num">Total</th><th class="vx-actions">Cambiar estado</th>
            </tr></thead>
            <tbody>
              ${pedidos.map((p) => {
                const id = p.pedido_id ?? p.id;
                const estado = asStr(p.estado_actual ?? p.estado ?? '');
                const total = p.total_pedido ?? p.total ?? p.monto_total;
                return `
                <tr>
                  <td class="is-num">${esc(id ?? '')}</td>
                  <td>${esc(ffecha(p.fecha_pedido ?? p.fecha))}</td>
                  <td>${esc(p.cliente ?? p.cliente_nombre ?? p.cliente_correo ?? '—')}</td>
                  <td>${esc(estado || '—')}</td>
                  <td class="is-num">${esc(p.cantidad_lineas ?? p.lineas ?? p.total_lineas ?? '—')}</td>
                  <td class="is-num">${total != null ? esc(formatCRC(total)) : '—'}</td>
                  <td class="vx-actions">
                    <form class="vx-form-row" data-form-estado style="justify-content:flex-end;gap:6px;">
                      <select class="vx-select" name="estado_nuevo" style="min-width:150px;" aria-label="Nuevo estado del pedido ${esc(id)}">
                        <option value="">— Nuevo estado —</option>
                        ${ESTADOS_NUEVOS.map((es) => `<option value="${esc(es)}">${esc(es)}</option>`).join('')}
                      </select>
                      <button type="submit" class="vx-btn vx-btn-sm">Aplicar</button>
                    </form>
                  </td>
                </tr>`;
              }).join('')}
            </tbody>
          </table></div>
          <p class="vx-kicker" style="margin-top:8px;">Transiciones válidas: Pendiente→Confirmado/Cancelado · Confirmado→En preparacion/Cancelado · En preparacion→Enviado/Cancelado · Enviado→Entregado.</p>
        </div>`;

      for (const form of contenido.querySelectorAll('[data-form-estado]')) {
        form.addEventListener('submit', async (e) => {
          e.preventDefault();
          err.hidden = true;
          const datos = new FormData(form);
          const estadoNuevo = asStr(datos.get('estado_nuevo'));
          if (!estadoNuevo) return;
          const idPedido = form.closest('tr')?.querySelector('td.is-num')?.textContent?.trim();
          const btn = form.querySelector('button[type="submit"]');
          btn.disabled = true;
          try {
            await adminChangeOrderStatus(idPedido, estadoNuevo, null);
            toast(`Pedido ${idPedido} → ${estadoNuevo}.`);
            await cargarPedidos(S.pedidoFiltros);
          } catch (error) {
            mostrarErr(error); // mensaje EXACTO de sp_cambiar_estado_pedido (transición inválida)
            btn.disabled = false;
          }
        });
      }
    }

    section.querySelector('[data-form-filtro]').addEventListener('submit', (e) => {
      e.preventDefault();
      const datos = new FormData(e.target);
      S.pedidoFiltros = {
        estado: asStr(datos.get('estado')),
        desde: asStr(datos.get('desde')),
        hasta: asStr(datos.get('hasta')),
      };
      err.hidden = true;
      cargarPedidos(S.pedidoFiltros);
    });

    await cargarPedidos(S.pedidoFiltros);
  }

  /* ══════════════════════════════════════════════════════════════════════
     PESTAÑA 6 · Clientes
     ══════════════════════════════════════════════════════════════════════ */

  async function renderClientes(section) {
    section.innerHTML = `
      <div class="vx-alert is-error" data-err hidden role="alert"></div>
      <div class="vx-card">
        <h3>Buscador · sp_cliente_listar</h3>
        <form class="vx-form-row" data-form-busqueda>
          <div class="vx-field" style="flex:2 1 240px;"><label for="cl-q">Nombre, correo o teléfono</label>
            <input id="cl-q" class="vx-input" name="q" placeholder="Buscar cliente…" value=""></div>
          <div class="vx-field" style="flex:0 1 170px;"><label for="cl-activo">Estado</label>
            <select id="cl-activo" class="vx-select" name="activo">
              <option value="">Todos</option>
              <option value="true">Activos</option>
              <option value="false">Inactivos</option>
            </select></div>
          <button type="submit" class="vx-btn vx-btn-primary">Buscar</button>
        </form>
      </div>
      <p class="vx-kicker" data-cargando style="margin-top:12px;">Cargando clientes…</p>
      <div data-contenido style="margin-top:12px;"></div>`;

    const err = section.querySelector('[data-err]');
    const contenido = section.querySelector('[data-contenido]');
    const mostrarErr = (e) => {
      err.textContent = e?.message || String(e || 'Error del backend.');
      err.hidden = false;
    };

    async function cargarClientes({ q = '', activo = '' } = {}) {
      const carga = section.querySelector('[data-cargando]');
      if (carga) carga.hidden = false;
      contenido.innerHTML = '';
      let clientes;
      try {
        clientes = await adminFetchClients({ q, activo });
      } catch (error) {
        if (carga) carga.hidden = true;
        mostrarErr(error);
        return;
      }
      if (!vivo()) return;
      S.clientes = clientes;
      if (carga) carga.hidden = true;

      if (!Array.isArray(clientes) || clientes.length === 0) {
        contenido.innerHTML = '<div class="vx-card"><p>No hay clientes que coincidan con la búsqueda.</p></div>';
        return;
      }

      contenido.innerHTML = `
        <div class="vx-card">
          <h3>Clientes (${clientes.length}) · edición rápida inline</h3>
          <div class="vx-table-wrap"><table class="vx-table">
            <thead><tr>
              <th class="is-num">ID</th><th>Correo</th><th>Nombre completo</th><th>Teléfono</th>
              <th class="is-num">Pedidos</th><th class="is-num">Total gastado</th><th>Activo</th><th class="vx-actions">Acciones</th>
            </tr></thead>
            <tbody>
              ${clientes.map((c) => {
                const id = c.cliente_id ?? c.id;
                const editando = String(S.clienteEditando) === String(id);
                const totalG = c.total_gastado;
                return `
                <tr data-fila-cliente="${esc(id)}">
                  <td class="is-num">${esc(id ?? '')}</td>
                  <td>${esc(c.correo ?? '')}</td>
                  ${editando ? `
                    <td><input class="vx-input" data-edit-nombre value="${esc(c.nombre_completo ?? '')}" aria-label="Nombre del cliente"></td>
                    <td><input class="vx-input" data-edit-telefono value="${esc(c.telefono ?? '')}" aria-label="Teléfono del cliente"></td>
                    <td class="is-num">${esc(c.total_pedidos ?? '—')}</td>
                    <td class="is-num">${totalG != null ? esc(formatCRC(totalG)) : '—'}</td>
                    <td><input type="checkbox" data-edit-activo ${asBool(c.activo) ? 'checked' : ''} aria-label="Cliente activo" style="min-width:18px;min-height:18px;"></td>
                    <td class="vx-actions">
                      <button type="button" class="vx-btn vx-btn-sm vx-btn-primary" data-guardar-cliente="${esc(id)}">Guardar</button>
                      <button type="button" class="vx-btn vx-btn-sm" data-cancelar-cliente>Cancelar</button>
                    </td>` : `
                    <td>${esc(c.nombre_completo ?? '')}</td>
                    <td>${esc(c.telefono ?? '—')}</td>
                    <td class="is-num">${esc(c.total_pedidos ?? '—')}</td>
                    <td class="is-num">${totalG != null ? esc(formatCRC(totalG)) : '—'}</td>
                    <td>${asBool(c.activo) ? 'Sí' : 'No'}</td>
                    <td class="vx-actions">
                      <button type="button" class="vx-btn vx-btn-sm" data-editar-cliente="${esc(id)}">Editar</button>
                    </td>`}
                </tr>`;
              }).join('')}
            </tbody>
          </table></div>
        </div>`;

      for (const btn of contenido.querySelectorAll('[data-editar-cliente]')) {
        btn.addEventListener('click', () => {
          S.clienteEditando = btn.dataset.editarCliente;
          err.hidden = true;
          // recarga SOLO la tabla conservando el filtro actual del buscador
          cargarClientes({
            q: section.querySelector('#cl-q')?.value ?? '',
            activo: section.querySelector('#cl-activo')?.value ?? '',
          });
        });
      }
      for (const btn of contenido.querySelectorAll('[data-cancelar-cliente]')) {
        btn.addEventListener('click', () => {
          S.clienteEditando = null;
          renderClientes(section);
        });
      }
      for (const btn of contenido.querySelectorAll('[data-guardar-cliente]')) {
        btn.addEventListener('click', async () => {
          err.hidden = true;
          const fila = btn.closest('tr');
          const id = btn.dataset.guardarCliente;
          const nombre = fila.querySelector('[data-edit-nombre]')?.value?.trim() ?? '';
          const telefono = fila.querySelector('[data-edit-telefono]')?.value?.trim() ?? '';
          const activo = fila.querySelector('[data-edit-activo]')?.checked ?? true;
          btn.disabled = true;
          try {
            await adminUpdateClient(id, { nombre_completo: nombre, telefono: telefono || null, activo });
            toast('Cliente actualizado.');
            S.clienteEditando = null;
            await cargarClientes({ q: section.querySelector('#cl-q')?.value ?? '', activo: section.querySelector('#cl-activo')?.value ?? '' });
          } catch (error) {
            mostrarErr(error);
            btn.disabled = false;
          }
        });
      }
    }

    section.querySelector('[data-form-busqueda]').addEventListener('submit', (e) => {
      e.preventDefault();
      const datos = new FormData(e.target);
      S.clienteEditando = null;
      err.hidden = true;
      cargarClientes({ q: asStr(datos.get('q')), activo: asStr(datos.get('activo')) });
    });

    await cargarClientes({});
  }

  /* ══════════════════════════════════════════════════════════════════════
     PESTAÑA 7 · Auditoría
     ══════════════════════════════════════════════════════════════════════ */

  async function renderAuditoria(section) {
    section.innerHTML = `
      <div class="vx-alert is-error" data-err hidden role="alert"></div>
      <div class="vx-card">
        <h3>Filtro · sp_auditoria_listar</h3>
        <form class="vx-form-row" data-form-filtro>
          <div class="vx-field" style="flex:0 1 220px;"><label for="au-tipo">Tipo de auditoría</label>
            <select id="au-tipo" class="vx-select" name="tipo">
              <option value="ambas"${S.auditoriaTipo === 'ambas' ? ' selected' : ''}>Ambas</option>
              <option value="precios"${S.auditoriaTipo === 'precios' ? ' selected' : ''}>Precios</option>
              <option value="estados"${S.auditoriaTipo === 'estados' ? ' selected' : ''}>Estados</option>
            </select></div>
          <button type="submit" class="vx-btn vx-btn-primary">Aplicar</button>
        </form>
      </div>
      <p class="vx-kicker" data-cargando style="margin-top:12px;">Cargando auditoría…</p>
      <div data-contenido style="margin-top:12px;"></div>`;

    const err = section.querySelector('[data-err]');
    const contenido = section.querySelector('[data-contenido]');
    const mostrarErr = (e) => {
      err.textContent = e?.message || String(e || 'Error del backend.');
      err.hidden = false;
    };

    async function cargarAuditoria(tipo) {
      const carga = section.querySelector('[data-cargando]');
      if (carga) carga.hidden = false;
      contenido.innerHTML = '';
      let datos;
      try {
        datos = await adminFetchAudit(tipo, 100);
      } catch (error) {
        if (carga) carga.hidden = true;
        mostrarErr(error);
        return;
      }
      if (!vivo()) return;
      S.auditoria = datos;
      if (carga) carga.hidden = true;

      const precios = Array.isArray(datos.precios) ? datos.precios : [];
      const estados = Array.isArray(datos.estados) ? datos.estados : [];

      const tablaPrecios = `
        <div class="vx-card" style="margin-top:16px;">
          <h3>AuditoriaPrecioProducto · trigger trg_auditoria_precio_producto</h3>
          ${precios.length === 0 ? '<p>Sin cambios de precio registrados.</p>' : `
          <div class="vx-table-wrap"><table class="vx-table">
            <thead><tr><th class="is-num">#</th><th>Fecha</th><th class="is-num">Producto</th><th>SKU</th><th>Producto</th>
              <th class="is-num">Anterior</th><th class="is-num">Nuevo</th><th>Usuario</th></tr></thead>
            <tbody>${precios.map((p) => `
              <tr>
                <td class="is-num">${esc(p.auditoria_precio_id ?? '')}</td>
                <td>${esc(ffecha(p.fecha_cambio))}</td>
                <td class="is-num">${esc(p.producto_id ?? '')}</td>
                <td>${esc(p.sku ?? '')}</td>
                <td>${esc(p.producto_nombre ?? '')}</td>
                <td class="is-num">${p.precio_anterior != null ? esc(formatCRC(p.precio_anterior)) : '—'}</td>
                <td class="is-num">${p.precio_nuevo != null ? esc(formatCRC(p.precio_nuevo)) : '—'}</td>
                <td>${esc(p.usuario_correo ?? '')}</td>
              </tr>`).join('')}</tbody>
          </table></div>`}
        </div>`;

      const tablaEstados = `
        <div class="vx-card" style="margin-top:16px;">
          <h3>AuditoriaEstadoPedido · trigger trg_auditoria_estado_pedido</h3>
          ${estados.length === 0 ? '<p>Sin cambios de estado registrados.</p>' : `
          <div class="vx-table-wrap"><table class="vx-table">
            <thead><tr><th class="is-num">#</th><th>Fecha</th><th class="is-num">Pedido</th><th>Cliente</th>
              <th>Estado anterior</th><th>Estado nuevo</th><th>Usuario</th></tr></thead>
            <tbody>${estados.map((p) => `
              <tr>
                <td class="is-num">${esc(p.auditoria_estado_id ?? '')}</td>
                <td>${esc(ffecha(p.fecha_cambio))}</td>
                <td class="is-num">${esc(p.pedido_id ?? '')}</td>
                <td>${esc(p.cliente_nombre ?? '')}</td>
                <td>${esc(p.estado_anterior ?? '')}</td>
                <td>${esc(p.estado_nuevo ?? '')}</td>
                <td>${esc(p.usuario_correo ?? '')}</td>
              </tr>`).join('')}</tbody>
          </table></div>`}
        </div>`;

      contenido.innerHTML = (tipo === 'estados' ? tablaEstados : tipo === 'precios' ? tablaPrecios : tablaPrecios + tablaEstados);
    }

    section.querySelector('[data-form-filtro]').addEventListener('submit', (e) => {
      e.preventDefault();
      const datos = new FormData(e.target);
      S.auditoriaTipo = asStr(datos.get('tipo')) || 'ambas';
      err.hidden = true;
      cargarAuditoria(S.auditoriaTipo);
    });

    await cargarAuditoria(S.auditoriaTipo);
  }

  /* ══════════════════════════════════════════════════════════════════════
     PESTAÑA 8 · Reportes R1–R10
     ══════════════════════════════════════════════════════════════════════ */

  /** Definición de campos de parámetros por clave (contrato §2.4). */
  function campoParametro(clave) {
    switch (clave) {
      case 'anio':
        return { etiqueta: 'Año', html: '<input class="vx-input" type="number" min="2000" max="2100" step="1" placeholder="2026">' };
      case 'top':
        return { etiqueta: 'Top N', html: '<input class="vx-input" type="number" min="1" max="100" step="1" placeholder="5">' };
      case 'pedidos_minimos':
        return { etiqueta: 'Pedidos mínimos', html: '<input class="vx-input" type="number" min="1" step="1" placeholder="1">' };
      case 'agrupar_por':
        return { etiqueta: 'Agrupar por', html: '<select class="vx-select"><option value="producto">producto</option><option value="categoria">categoria</option></select>' };
      case 'desde':
        return { etiqueta: 'Desde', html: '<input class="vx-input" type="date">' };
      case 'hasta':
        return { etiqueta: 'Hasta', html: '<input class="vx-input" type="date">' };
      case 'estado':
        return { etiqueta: 'Estado', html: `<select class="vx-select"><option value="">Todos</option>${ESTADOS_PEDIDO.map((es) => `<option value="${esc(es)}">${esc(es)}</option>`).join('')}</select>` };
      case 'modo':
        return { etiqueta: 'Modo (R5)', html: '<select class="vx-select"><option value="unidades">unidades</option><option value="ingresos">ingresos</option></select>' };
      case 'cliente_id':
        return { etiqueta: 'ID de cliente', html: '<input class="vx-input" type="number" min="1" step="1" placeholder="—">' };
      default:
        return { etiqueta: clave, html: '<input class="vx-input">' };
    }
  }

  /**
   * Gráfico de barras SVG puro, responsivo (viewBox), labels ≥11px, tooltips
   * `<title>`. Paleta Arcade / Item Shop: rejilla `#2B3A5C`, ejes `#8C97AD`,
   * valores `#F2F5FF` y barras con borde negro de 1px sobre `#111A2E`.
   */
  function svgBarras({ titulo, leyenda = [], etiquetas, etiquetas2 = [], colorEtiquetas2, valores, colores, textoColores, formatoValor, formatoTooltip, formatoEje }) {
    const n = valores.length;
    if (!n) return '';
    const W = 920; const H = 380;
    const padL = 96; const padR = 24; const padT = 34; const padB = 78;
    const plotW = W - padL - padR; const plotH = H - padT - padB;
    const max = Math.max(...valores, 0);
    const min = Math.min(...valores, 0);
    const span = (max - min) || 1;
    const yDe = (v) => padT + ((max - v) / span) * plotH;
    const yCero = Math.min(Math.max(yDe(0), padT), padT + plotH);
    const slot = plotW / n;
    const ancho = Math.min(slot * 0.72, 68);
    const fmtValor = formatoValor || ((v) => String(v));
    const fmtTip = formatoTooltip || ((v, i) => `${etiquetas[i]}: ${fmtValor(v)}`);
    const fmtEje = formatoEje || abreviar;
    const colorSub = colorEtiquetas2 || VX_MUTED;

    /* Texto legible sobre un relleno de la paleta: cyan → #04121A,
       amarillo → #0A0E1A, magenta → #FFFFFF, oscuro → #F2F5FF. */
    const sobreRelleno = (fondo) => {
      const hex = String(fondo || '').toUpperCase();
      if (hex === VX_CYAN) return VX_ON_CYAN;
      if (hex === VX_YELLOW) return VX_ON_YELLOW;
      if (hex === VX_MAGENTA) return '#FFFFFF';
      return VX_TEXT;
    };

    // leyenda (chips con el color de la serie y contraste correcto garantizado)
    const leyendaHtml = leyenda.length
      ? `<div class="vx-chart-legend" style="display:flex;flex-wrap:wrap;gap:8px;margin:0 0 10px;">${leyenda
          .map(
            (item) =>
              `<span class="vx-chart-legend-item" style="display:inline-flex;align-items:center;gap:6px;padding:2px 8px;border-radius:999px;border:1px solid ${VX_BAR_EDGE};background:${item.color};color:${sobreRelleno(item.color)};font-size:11px;font-weight:600;letter-spacing:0.04em;text-transform:uppercase;">${esc(item.label)}</span>`,
          )
          .join('')}</div>`
      : '';

    let marcas = '';
    // ticks del eje Y (4 divisiones, legibles ≥11px)
    for (let t = 0; t <= 4; t += 1) {
      const valor = min + (span * t) / 4;
      const y = yDe(valor);
      marcas += `
        <line x1="${padL}" y1="${y.toFixed(1)}" x2="${W - padR}" y2="${y.toFixed(1)}" stroke="${VX_GRID}" stroke-width="1"/>
        <text x="${padL - 8}" y="${(y + 4).toFixed(1)}" font-size="11" fill="${VX_MUTED}" text-anchor="end">${esc(fmtEje(valor))}</text>`;
    }
    // línea base (cero)
    marcas += `<line x1="${padL}" y1="${yCero.toFixed(1)}" x2="${W - padR}" y2="${yCero.toFixed(1)}" stroke="${VX_GRID}" stroke-width="2"/>`;

    const barras = valores.map((v, i) => {
      const x = padL + i * slot + (slot - ancho) / 2;
      const color = (colores && colores[i]) || VX_CYAN;
      const positivo = v >= 0;
      const y = positivo ? yDe(v) : yCero;
      const h = Math.max(Math.abs(yDe(v) - yCero), 1.5);
      const ly = positivo ? y - 7 : y + h + 15;
      // las etiquetas NUNCA usan el color de la barra: siempre `VX_TEXT` sobre
      // el fondo oscuro de la tarjeta (contraste alto y legible a 12px)
      const colorTexto = (textoColores && textoColores[i]) || VX_TEXT;
      return `
        <g>
          <title>${esc(fmtTip(v, i))}</title>
          <rect x="${x.toFixed(1)}" y="${y.toFixed(1)}" width="${ancho.toFixed(1)}" height="${h.toFixed(1)}" fill="${color}" stroke="${VX_BAR_EDGE}" stroke-width="1" rx="2"/>
        </g>
        <text x="${(x + ancho / 2).toFixed(1)}" y="${ly.toFixed(1)}" font-size="12" fill="${colorTexto}" text-anchor="middle" font-weight="600">${esc(fmtValor(v))}</text>
        <text x="${(x + ancho / 2).toFixed(1)}" y="${(padT + plotH + 22).toFixed(1)}" font-size="12" fill="${VX_TEXT}" text-anchor="middle" font-weight="600">${esc(etiquetas[i] ?? '')}</text>
        ${(etiquetas2[i] ?? '') !== '' ? `<text x="${(x + ancho / 2).toFixed(1)}" y="${(padT + plotH + 42).toFixed(1)}" font-size="11" fill="${colorSub}" fill-opacity="0.95" text-anchor="middle" font-weight="600">${esc(etiquetas2[i])}</text>` : ''}`;
    }).join('');

    return `
      <div class="vx-chart-card" style="background:${VX_CHART_BG};border:1px solid ${VX_GRID};border-radius:8px;box-shadow:0 8px 24px rgba(0,0,0,0.35);padding:16px;">
        <h3 style="color:${VX_TEXT};text-transform:uppercase;letter-spacing:0.06em;font-size:14px;margin:0 0 10px;">${esc(titulo)}</h3>
        ${leyendaHtml}
        <svg class="vx-chart-svg" viewBox="0 0 ${W} ${H}" role="img" aria-label="${esc(titulo)}" preserveAspectRatio="xMidYMid meet" style="background:${VX_SURFACE};border:1px solid ${VX_GRID};border-radius:6px;display:block;width:100%;height:auto;max-height:320px;">
          ${marcas}${barras}
        </svg>
      </div>`;
  }

  /**
   * Gráfico R4: ventas por mes (barras cyan `#00E5FF` con borde negro) +
   * etiquetas de ticket promedio en amarillo `#FFD84D`.
   */
  function graficoR4(datos) {
    const columnas = datos?.columnas || [];
    const filas = Array.isArray(datos?.filas) ? datos.filas : [];
    if (!filas.length) return '';
    const colMes = buscarCol(columnas, /^mes$|mes_/) || columnas[0];
    const colVentas = buscarCol(columnas, /venta|ingreso/) ;
    const colTicket = buscarCol(columnas, /ticket/);
    if (!colVentas) return '';
    const etiquetas = filas.map((f) => etiquetaMes(f[colMes]));
    const valores = filas.map((f) => asNum(f[colVentas]) ?? 0);
    const tickets = filas.map((f) => (colTicket && asNum(f[colTicket]) != null ? abreviar(f[colTicket]) : ''));
    return svgBarras({
      titulo: `R4 · Evolución mensual de ventas${colTicket ? ' (etiqueta inferior: ticket promedio)' : ''}`,
      leyenda: [
        { label: 'Ventas', color: VX_CYAN },
        ...(colTicket ? [{ label: 'Ticket promedio', color: VX_YELLOW }] : []),
      ],
      etiquetas,
      etiquetas2: tickets,
      valores,
      colores: valores.map(() => VX_CYAN),
      colorEtiquetas2: VX_YELLOW,
      formatoValor: (v) => abreviar(v),
      formatoTooltip: (v, i) => {
        const fila = filas[i];
        const partes = [`${etiquetas[i]} · Ventas: ${formatCRC(v)}`];
        if (colTicket && asNum(fila[colTicket]) != null) partes.push(`Ticket promedio: ${formatCRC(fila[colTicket])}`);
        const colPedidos = buscarCol(columnas, /pedido/);
        if (colPedidos && fila[colPedidos] != null) partes.push(`Pedidos: ${fila[colPedidos]}`);
        return partes.join(' · ');
      },
    });
  }

  /**
   * Gráfico R9: variación porcentual mensual — positiva cyan `#00E5FF`,
   * negativa magenta `#FF2D7A`, ambas con borde negro.
   */
  function graficoR9(datos) {
    const columnas = datos?.columnas || [];
    const filas = Array.isArray(datos?.filas) ? datos.filas : [];
    if (!filas.length) return '';
    const colMes = buscarCol(columnas, /^mes$|mes_/) || columnas[0];
    // prioridad: columna con sufijo pct/porcentaje antes que la variación absoluta (monto)
    const colVar = buscarCol(columnas, /pct/) || buscarCol(columnas, /porcent/) || buscarCol(columnas, /variacion/);
    const colVentas = buscarCol(columnas, /venta|ingreso/);
    if (!colVar) return '';
    const etiquetas = filas.map((f) => etiquetaMes(f[colMes]));
    const variaciones = filas.map((f) => asNum(f[colVar]) ?? 0);
    const colores = variaciones.map((v) => (v >= 0 ? VX_CYAN : VX_MAGENTA));
    const ventas2 = filas.map((f) => (colVentas && asNum(f[colVentas]) != null ? abreviar(f[colVentas]) : ''));
    const colVarAbs = buscarCol(columnas, /variacion_abs|variacion_absoluta|diferencia/);
    return svgBarras({
      titulo: `R9 · Variación porcentual mensual${colVentas ? ' (etiqueta inferior: ventas del mes)' : ''}`,
      leyenda: [
        { label: 'Variación positiva', color: VX_CYAN },
        { label: 'Variación negativa', color: VX_MAGENTA },
      ],
      etiquetas,
      etiquetas2: ventas2,
      valores: variaciones,
      colores,
      formatoValor: (v) => `${v > 0 ? '+' : ''}${v.toFixed(1)}%`,
      formatoEje: abreviarPct,
      formatoTooltip: (v, i) => {
        const fila = filas[i];
        const partes = [`${etiquetas[i]} · Variación: ${v > 0 ? '+' : ''}${v.toFixed(2)}%`];
        if (colVentas && asNum(fila[colVentas]) != null) partes.push(`Ventas: ${formatCRC(fila[colVentas])}`);
        if (colVarAbs && asNum(fila[colVarAbs]) != null) partes.push(`Variación absoluta: ${formatCRC(fila[colVarAbs])}`);
        return partes.join(' · ');
      },
    });
  }

  function tablaReporte(columnas, filas) {
    if (!Array.isArray(columnas) || columnas.length === 0 || !Array.isArray(filas) || filas.length === 0) {
      return '<p>El reporte no devolvió filas para estos parámetros.</p>';
    }
    return `
      <div class="vx-table-wrap"><table class="vx-table">
        <thead><tr>${columnas.map((c) => `<th class="${esMonto(c) || esPct(c) || /cantidad|unidades|numero|total/i.test(String(c)) ? 'is-num' : ''}">${esc(c)}</th>`).join('')}</tr></thead>
        <tbody>${filas.map((f) => `<tr>${columnas.map((c) => `<td class="${esMonto(c) || esPct(c) || /cantidad|unidades|numero|total/i.test(String(c)) ? 'is-num' : ''}">${celda(c, f[c])}</td>`).join('')}</tr>`).join('')}</tbody>
      </table></div>
      <p class="vx-kicker" style="margin-top:8px;">${filas.length} fila(s)</p>`;
  }

  async function renderReportes(section) {
    const def = REPORTES.find((r) => r.id === S.reporte) || REPORTES[0];
    const campos = def.params.map((clave) => {
      const c = campoParametro(clave);
      return `<div class="vx-field" data-param="${esc(clave)}"><label for="rp-${esc(clave)}">${esc(c.etiqueta)}</label>${c.html.replace('<input ', `<input id="rp-${esc(clave)}" data-param-valor="${esc(clave)}" `).replace('<select ', `<select id="rp-${esc(clave)}" data-param-valor="${esc(clave)}" `)}</div>`;
    }).join('');

    section.innerHTML = `
      <div class="vx-alert is-error" data-err hidden role="alert"></div>
      <div class="vx-grid-2" style="align-items:start;">
        <div class="vx-card">
          <h3>Selector de reporte</h3>
          <form class="vx-form" data-form-reporte>
            <div class="vx-field"><label for="rp-id">Reporte</label>
              <select id="rp-id" class="vx-select" data-reporte-id>
                ${REPORTES.map((r) => `<option value="${esc(r.id)}"${r.id === S.reporte ? ' selected' : ''}>${esc(r.nombre)}</option>`).join('')}
              </select></div>
            <p class="vx-sub" data-reporte-desc style="margin:6px 0 10px;">${esc(def.desc)}</p>
            <div class="vx-form-row" data-params>${campos}</div>
            <div class="vx-form-row">
              <button type="submit" class="vx-btn vx-btn-primary" data-ejecutar>Ejecutar</button>
              <button type="button" class="vx-btn" data-exportar-csv>Exportar CSV</button>
            </div>
          </form>
          <p class="vx-kicker" style="margin-top:10px;">El CSV se descarga con fetch autenticado (cookie + Bearer) desde <span>adminReportCsvUrl</span> y Blob download.</p>
        </div>
        <div class="vx-card">
          <h3>Gráficos SVG puros</h3>
          <p class="vx-sub">R4 y R9 generan gráficos de barras sin librerías: cyan #00E5FF para positivos, magenta #FF2D7A para negativos, tooltips nativos.</p>
          <div data-graficos></div>
        </div>
      </div>
      <div class="vx-card" style="margin-top:16px;">
        <h3>Resultados · <span data-reporte-titulo>${esc(def.nombre)}</span></h3>
        <p class="vx-kicker" data-cargando hidden>Consultando sp_reporte_${esc(def.id)}…</p>
        <div data-resultados><p>Elegí parámetros y ejecutá el reporte.</p></div>
      </div>`;

    const err = section.querySelector('[data-err]');
    const form = section.querySelector('[data-form-reporte]');
    const selReporte = form.querySelector('[data-reporte-id]');
    const resultados = section.querySelector('[data-resultados]');
    const graficos = section.querySelector('[data-graficos]');
    const titulo = section.querySelector('[data-reporte-titulo]');
    const carga = section.querySelector('[data-cargando]');

    const mostrarErr = (e) => {
      err.textContent = e?.message || String(e || 'Error del backend.');
      err.hidden = false;
    };

    function leerParams() {
      const params = {};
      for (const input of form.querySelectorAll('[data-param-valor]')) {
        const valor = asStr(input.value).trim();
        if (valor !== '') params[input.dataset.paramValor] = valor;
      }
      return params;
    }

    async function ejecutar() {
      err.hidden = true;
      const params = leerParams();
      carga.hidden = false;
      resultados.innerHTML = '';
      graficos.innerHTML = '';
      let datos;
      try {
        datos = await adminFetchReport(S.reporte, params);
      } catch (error) {
        carga.hidden = true;
        mostrarErr(error); // error REAL del backend (rango de fechas, año inválido, permisos…)
        return;
      }
      if (!vivo()) return;
      carga.hidden = true;
      S.reporteDatos = datos;
      titulo.textContent = `${def.nombre} — ${datos.reporte === S.reporte ? 'OK' : datos.reporte}`;

      // R5: dos resultsets (unidades + ingresos)
      if (S.reporte === 'r5' && (datos.por_unidades || datos.por_ingresos)) {
        resultados.innerHTML = `
          <h3 class="vx-card-title" style="margin-top:0;">Por unidades vendidas</h3>
          ${tablaReporte(datos.por_unidades?.columnas ?? datos.columnas, datos.por_unidades?.filas ?? [])}
          <h3 class="vx-card-title" style="margin-top:18px;">Por ingresos</h3>
          ${tablaReporte(datos.por_ingresos?.columnas ?? datos.columnas, datos.por_ingresos?.filas ?? [])}`;
      } else {
        resultados.innerHTML = tablaReporte(datos.columnas, datos.filas);
      }

      // Gráficos solo para R4 y R9
      if (S.reporte === 'r4') graficos.innerHTML = graficoR4(datos) || '<p>R4 sin datos para graficar.</p>';
      if (S.reporte === 'r9') graficos.innerHTML = graficoR9(datos) || '<p>R9 sin datos para graficar.</p>';
    }

    async function exportarCsv() {
      err.hidden = true;
      const btn = form.querySelector('[data-exportar-csv]');
      btn.disabled = true;
      try {
        const params = leerParams();
        const url = adminReportCsvUrl(S.reporte, params);
        const cabeceras = { Accept: 'text/csv;charset=utf-8' };
        let token = null;
        try {
          token = globalThis.sessionStorage?.getItem('vortex.token') ?? null;
        } catch (e) {
          token = null;
        }
        if (token) cabeceras.Authorization = `Bearer ${token}`;
        const res = await fetch(url, { method: 'GET', credentials: 'include', headers: cabeceras, cache: 'no-store' });
        if (!res.ok) {
          let mensaje = res.statusText || `Error ${res.status}`;
          try {
            const texto = await res.text();
            if (texto) {
              try {
                const datos = JSON.parse(texto);
                mensaje = datos?.error ?? datos?.message ?? texto;
              } catch (e) {
                mensaje = texto.slice(0, 400);
              }
            }
          } catch (e) { /* cuerpo ilegible */ }
          throw new Error(mensaje);
        }
        const texto = await res.text();
        const disposicion = res.headers.get('content-disposition') || '';
        const coincidencia = /filename="?([^";]+)"?/i.exec(disposicion);
        const filename = coincidencia ? coincidencia[1] : `vortex_reporte_${S.reporte}.csv`;
        const blob = new Blob([texto], { type: 'text/csv;charset=utf-8' });
        const urlBlob = URL.createObjectURL(blob);
        const a = document.createElement('a');
        a.href = urlBlob;
        a.download = filename;
        document.body.appendChild(a);
        a.click();
        a.remove();
        setTimeout(() => URL.revokeObjectURL(urlBlob), 4000);
        toast(`CSV descargado: ${filename}`);
      } catch (error) {
        mostrarErr(error);
      } finally {
        btn.disabled = false;
      }
    }

    selReporte.addEventListener('change', () => {
      S.reporte = selReporte.value;
      renderReportes(section);
    });

    form.addEventListener('submit', (e) => {
      e.preventDefault();
      ejecutar();
    });
    form.querySelector('[data-exportar-csv]').addEventListener('click', exportarCsv);

    // Si ya había un reporte ejecutado para este id, se repinta
    if (S.reporteDatos && S.reporteDatos.reporte === S.reporte) {
      await ejecutar();
    }
  }

  /* ── Arranque ─────────────────────────────────────────────────────────── */

  pintarTabs();
  renderPestana();

  return {
    destroy() {
      mios = ++generacion; // invalida callbacks asíncronos pendientes
      container.innerHTML = '';
    },
    setTab(id) {
      if (TABS.some((t) => t.id === id)) cambiarPestana(id);
    },
  };
}

export default mountAdminView;
