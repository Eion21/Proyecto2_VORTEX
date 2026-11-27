/**
 * VÓRTEX · `frontend/js/account_views.js` (Fase 2 · fe-adapter-views)
 *
 * Vistas editoriales de acceso y cuenta, montadas por `app.js` en:
 *   · `#acceso`  → `<div id="auth-mount">`    → `mountAuthView()`
 *   · `#cuenta`  → `<div id="account-mount">` → `mountAccountView()`
 *
 * Contrato: `docs/BACKEND_CONTRACT.md` §3.2 (funciones del adaptador) y §3.3
 * (módulos de vistas). Paleta Arcade / Item Shop: superficies `#111A2E` /
 * `#17233D`, acento cyan `#00E5FF` (texto `#04121A` encima), alerta magenta
 * `#FF2D7A` y acento amarillo `#FFD84D` (texto `#0A0E1A` encima).
 *
 * Reglas de esta capa:
 *  · NO hay lógica de negocio: todo pasa por `data_adapter.js`.
 *  · Los errores del backend se muestran EXACTOS en `.vx-alert.is-error`
 *    (`--signal`), porque Axum devuelve el mensaje del `THROW` de SQL Server.
 *  · Moneda única: todos los montos usan `formatCRC` → colones (`₡ CRC`).
 *  · Todo el DOM se construye con `createElement`/`textContent` (sin
 *    `innerHTML` con datos del servidor), así un nombre de producto con `<`
 *    nunca rompe la vista.
 */

import {
  formatCRC,
  getCurrentUser,
  onAuthChange,
  authLogin,
  authRegister,
  authLogout,
  fetchMe,
  updateProfile,
  fetchAddresses,
  createAddress,
  updateAddress,
  deleteAddress,
  fetchMyOrders,
  fetchOrderDetail,
  cancelOrder,
  fetchLibrary,
  createReview,
  getOrderPrintUrl,
  fetchShippingZones,
  ESTADOS_CANCELABLES,
  ESTADOS_REVELADOS,
} from './data_adapter.js';

/* ══════════════════════════════════════════════════════════════════════════
   Constantes editoriales
   ══════════════════════════════════════════════════════════════════════════ */

/** Credenciales demo documentadas (§3.3 del contrato backend). */
const DEMO_PASSWORD = 'VortexDemo!2026';
const DEMO_CUENTAS = {
  admin: { correo: 'admin@vortex.cr', password: DEMO_PASSWORD, etiqueta: 'Usar Demo Admin (admin@vortex.cr)' },
  cliente: {
    correo: 'valeria.rodriguez@ejemplo.cr',
    password: DEMO_PASSWORD,
    etiqueta: 'Usar Demo Cliente (valeria.rodriguez@ejemplo.cr)',
  },
};

/** Provincias de Costa Rica para el formulario de direcciones. */
const PROVINCIAS = [
  'San José',
  'Alajuela',
  'Cartago',
  'Heredia',
  'Guanacaste',
  'Puntarenas',
  'Limón',
];

/** Pestañas de Mi Cuenta. */
const TABS_CUENTA = [
  { id: 'perfil', label: 'Mi Perfil y Direcciones' },
  { id: 'pedidos', label: 'Mis Pedidos' },
  { id: 'biblioteca', label: 'Biblioteca Digital' },
];

/* ══════════════════════════════════════════════════════════════════════════
   Utilidades de DOM (sin innerHTML con datos del servidor)
   ══════════════════════════════════════════════════════════════════════════ */

/**
 * Crea un elemento con atributos y hijos.
 * @param {string} tag
 * @param {object|string} [attrs] atributos (className, textContent, dataset, on*)
 * @param {Array<Node|string>} [hijos]
 * @returns {HTMLElement}
 */
function el(tag, attrs = {}, hijos = []) {
  const nodo = document.createElement(tag);
  if (typeof attrs === 'string') {
    nodo.className = attrs;
  } else {
    for (const [clave, valor] of Object.entries(attrs || {})) {
      if (valor === undefined || valor === null || valor === false) continue;
      if (clave === 'text') nodo.textContent = String(valor);
      else if (clave === 'className') nodo.className = String(valor);
      else if (clave === 'dataset') Object.assign(nodo.dataset, valor);
      else if (clave === 'hidden') nodo.hidden = Boolean(valor);
      else if (clave.startsWith('on') && typeof valor === 'function') {
        nodo.addEventListener(clave.slice(2).toLowerCase(), valor);
      } else if (clave === 'html') {
        /* uso interno y controlado: solo para el ornamento ✦ */
        nodo.innerHTML = String(valor);
      } else nodo.setAttribute(clave, String(valor));
    }
  }
  for (const hijo of [].concat(hijos)) {
    if (hijo === null || hijo === undefined || hijo === false) continue;
    nodo.appendChild(typeof hijo === 'string' ? document.createTextNode(hijo) : hijo);
  }
  return nodo;
}

/** Vacía un contenedor. */
function limpiar(nodo) {
  if (!nodo) return;
  while (nodo.firstChild) nodo.removeChild(nodo.firstChild);
}

/**
 * `true` si el valor es un nodo del DOM. Se comprueba por forma (`nodeType`)
 * en lugar de `instanceof Node`, que no existe fuera del navegador (Node/SSR).
 */
function esNodo(valor) {
  return Boolean(valor) && typeof valor === 'object' && typeof valor.nodeType === 'number';
}

/** Mensaje amable de un error (los del backend ya vienen redactados). */
function mensajeDe(error, porDefecto = 'Ocurrió un error inesperado.') {
  const texto = String((error && error.message) || '').trim();
  return texto || porDefecto;
}

/** true si el error es de sesión (401) — para pedir login otra vez. */
function esErrorDeSesion(error) {
  if (!error) return false;
  if (Number(error.status) === 401) return true;
  return /sesi[oó]n|autentic|inici[aá]|401|login|token/i.test(String(error.message || ''));
}

/** Formatea una fecha ISO de SQL Server a `dd/mm/aaaa hh:mm`. */
function fechaLegible(valor) {
  if (!valor) return '—';
  const texto = String(valor);
  const fecha = new Date(texto.includes('T') ? texto : texto.replace(' ', 'T'));
  if (Number.isNaN(fecha.getTime())) return texto;
  const dd = String(fecha.getDate()).padStart(2, '0');
  const mm = String(fecha.getMonth() + 1).padStart(2, '0');
  const aaaa = fecha.getFullYear();
  const hh = String(fecha.getHours()).padStart(2, '0');
  const mi = String(fecha.getMinutes()).padStart(2, '0');
  return `${dd}/${mm}/${aaaa} ${hh}:${mi}`;
}

/** Solo la fecha, sin hora. */
function soloFecha(valor) {
  const completo = fechaLegible(valor);
  return completo === '—' ? completo : completo.split(' ')[0];
}

/** Etiqueta humana de un estado de pedido (respeta la de SQL Server). */
function etiquetaEstado(estado) {
  const texto = String(estado ?? '').trim();
  if (!texto) return '—';
  if (texto === 'En preparacion') return 'En preparación';
  return texto;
}

/**
 * Crea un badge de estado con la paleta Arcade / Item Shop. La clase
 * `.badge-signal` cubre el caso magenta (Cancelado); el resto de variantes se
 * resuelve con acentos inline sobre los tokens del sistema.
 *
 * Contraste garantizado (nunca texto claro sobre cyan):
 *   · activos   → fondo cyan, borde negro, texto `#04121A`
 *   · Pendiente → fondo `#17233D`, borde y texto amarillos
 *   · Cancelado → `.badge-signal` (fondo magenta, texto blanco)
 */
function badgeEstado(estado) {
  const texto = String(estado ?? '').trim();
  if (texto === 'Cancelado') {
    const cancelado = el('span', { className: 'badge badge-signal', text: etiquetaEstado(texto) });
    // refuerzo inline: `Cancelado` es SIEMPRE magenta con texto blanco
    cancelado.style.background = 'var(--magenta, #FF2D7A)';
    cancelado.style.borderColor = '#000000';
    cancelado.style.color = 'var(--on-magenta, #FFFFFF)';
    return cancelado;
  }
  const nodo = el('span', { className: 'badge', text: etiquetaEstado(texto) });
  if (['Confirmado', 'En preparacion', 'Enviado', 'Entregado'].includes(texto)) {
    nodo.style.background = 'var(--cyan, #00E5FF)';
    nodo.style.borderColor = '#000000';
    nodo.style.color = 'var(--on-cyan, #04121A)';
  } else if (texto === 'Pendiente') {
    nodo.style.background = 'var(--surface-2, #17233D)';
    nodo.style.borderColor = 'var(--yellow, #FFD84D)';
    nodo.style.color = 'var(--yellow, #FFD84D)';
  } else {
    nodo.style.background = 'var(--surface-2, #17233D)';
    nodo.style.borderColor = 'var(--border, #2B3A5C)';
    nodo.style.color = 'var(--muted, #8C97AD)';
  }
  return nodo;
}

/** Muestra un toast defensivo (el `showToast` de app.js es opcional). */
function avisar(showToast, mensaje) {
  try {
    if (typeof showToast === 'function') showToast(mensaje);
  } catch (error) {
    /* ignore: el toast nunca debe romper la vista */
  }
}

/** Bloque de alerta inline (`.vx-alert`), reutilizable y anunciado. */
function alerta(kind = 'ok') {
  const nodo = el('div', { className: `vx-alert${kind === 'error' ? ' is-error' : kind === 'ok' ? ' is-ok' : ''}` });
  nodo.setAttribute('role', kind === 'error' ? 'alert' : 'status');
  nodo.setAttribute('aria-live', kind === 'error' ? 'assertive' : 'polite');
  nodo.hidden = true;
  return nodo;
}

/** Pinta (o limpia) una alerta existente. */
function pintarAlerta(nodo, mensaje, kind = 'error') {
  if (!nodo) return;
  nodo.textContent = mensaje || '';
  nodo.classList.toggle('is-error', Boolean(mensaje) && kind === 'error');
  nodo.classList.toggle('is-ok', Boolean(mensaje) && kind === 'ok');
  nodo.hidden = !mensaje;
  if (mensaje) nodo.removeAttribute('hidden');
}

/** Campo de formulario `.vx-field` con label DM Mono. */
function campo({ id, label, type = 'text', value = '', placeholder = '', required = false, options, min, max, step, autocomplete }) {
  const controlId = id || `vx-${Math.random().toString(36).slice(2, 9)}`;
  let control;
  if (Array.isArray(options)) {
    control = el('select', { className: 'vx-select', id: controlId, name: controlId, required: required || undefined });
    for (const opcion of options) {
      const valor = typeof opcion === 'string' ? opcion : opcion.value;
      const texto = typeof opcion === 'string' ? opcion : opcion.label;
      const opt = el('option', { value: valor, text: texto });
      if (String(valor) === String(value)) opt.selected = true;
      control.appendChild(opt);
    }
  } else {
    control = el('input', {
      className: 'vx-input',
      id: controlId,
      name: controlId,
      type,
      value: value == null ? '' : String(value),
      placeholder: placeholder || '',
      required: required || undefined,
      autocomplete: autocomplete || undefined,
      min,
      max,
      step,
    });
  }
  const labelNodo = el('label', { className: 'vx-label', for: controlId, text: label });
  return { field: el('div', { className: 'vx-field' }, [labelNodo, control]), control, id: controlId };
}

/** Botón `.vx-btn` con variantes. */
function boton(texto, { variant = '', small = false, type = 'button', onClick, title, disabled } = {}) {
  const clases = ['vx-btn'];
  if (variant === 'primary') clases.push('vx-btn-primary');
  else if (variant === 'outline') clases.push('vx-btn-outline');
  else if (variant === 'danger') clases.push('vx-btn-danger');
  if (small) clases.push('vx-btn-sm');
  const nodo = el('button', { className: clases.join(' '), type, text: texto, title: title || undefined });
  if (disabled) nodo.disabled = true;
  if (typeof onClick === 'function') nodo.addEventListener('click', onClick);
  return nodo;
}

/** Tarjeta `.vx-card` con título opcional. */
function tarjeta(titulo, hijos = [], { kicker } = {}) {
  const caja = el('section', { className: 'vx-card' });
  if (kicker) caja.appendChild(el('p', { className: 'vx-kicker', text: kicker }));
  if (titulo) caja.appendChild(el('h3', { className: 'vx-card-title', text: titulo }));
  for (const hijo of [].concat(hijos)) if (hijo) caja.appendChild(hijo);
  return caja;
}

/** Encabezado editorial de sección. */
function encabezado(kicker, titulo, sub) {
  return el('div', { className: 'vx-head' }, [
    el('div', {}, [
      el('p', { className: 'vx-kicker', text: kicker }),
      el('h2', { className: 'vx-title', text: titulo }),
      sub ? el('p', { className: 'vx-sub', text: sub }) : null,
    ]),
  ]);
}

/** Barra de pestañas `.vx-tabs` accesible (role=tablist). */
function barraPestanas(items, activo, onCambio) {
  const barra = el('div', { className: 'vx-tabs', role: 'tablist' });
  const botones = new Map();
  for (const item of items) {
    const btn = el('button', {
      className: `vx-tab${item.id === activo ? ' is-on' : ''}`,
      type: 'button',
      role: 'tab',
      text: item.label,
      'aria-selected': item.id === activo ? 'true' : 'false',
    });
    btn.addEventListener('click', () => {
      for (const [id, otro] of botones) {
        const on = id === item.id;
        otro.classList.toggle('is-on', on);
        otro.setAttribute('aria-selected', on ? 'true' : 'false');
      }
      onCambio(item.id);
    });
    botones.set(item.id, btn);
    barra.appendChild(btn);
  }
  return barra;
}

/** Tabla `.vx-table` a partir de columnas y filas. */
function tabla(columnas, filas, { vacio = 'Sin datos.' } = {}) {
  const wrap = el('div', { className: 'vx-table-wrap' });
  const table = el('table', { className: 'vx-table' });
  const thead = el('thead');
  const filaHead = el('tr');
  for (const col of columnas) {
    filaHead.appendChild(el('th', { className: col.num ? 'is-num' : '', scope: 'col', text: col.label }));
  }
  thead.appendChild(filaHead);
  table.appendChild(thead);

  const tbody = el('tbody');
  if (!filas.length) {
    tbody.appendChild(
      el('tr', {}, [el('td', { colspan: String(columnas.length), text: vacio })]),
    );
  } else {
    for (const fila of filas) {
      const tr = el('tr');
      for (const col of columnas) {
        const valor = col.render ? col.render(fila) : fila[col.key];
        const td = el('td', { className: col.num ? 'is-num' : col.actions ? 'vx-actions' : '' });
        if (esNodo(valor)) td.appendChild(valor);
        else td.textContent = valor === undefined || valor === null || valor === '' ? '—' : String(valor);
        tr.appendChild(td);
      }
      tbody.appendChild(tr);
    }
  }
  table.appendChild(tbody);
  wrap.appendChild(table);
  return wrap;
}

/** Aviso `DEMO · ENTREGA SIMULADA` (badge de acento del contrato). */
function badgeDemo() {
  return el('span', { className: 'badge badge-demo', text: 'DEMO · ENTREGA SIMULADA' });
}

/** Ornamento ✦ del sistema (solo decorativo, aria-hidden). */
function ornamento() {
  const marca = el('span', { html: '✦', 'aria-hidden': 'true' });
  marca.style.color = 'var(--yellow, #FFD84D)';
  marca.style.marginRight = '6px';
  return marca;
}

/* ══════════════════════════════════════════════════════════════════════════
   #acceso · mountAuthView
   ══════════════════════════════════════════════════════════════════════════ */

/**
 * Monta la vista `#acceso`: dos pestañas editoriales (Iniciar sesión /
 * Crear cuenta) + bloque de **Acceso rápido de demostración** con las dos
 * cuentas documentadas, que rellenan el formulario y permiten enviar con un clic.
 *
 * @param {HTMLElement} container `#auth-mount`
 * @param {{onAuthSuccess?:Function, showToast?:Function}} [opts]
 * @returns {Promise<void>}
 */
export async function mountAuthView(container, { onAuthSuccess, showToast } = {}) {
  if (!container) return;
  limpiar(container);

  const shell = el('div', { className: 'vx-shell vx-auth' });
  const estado = { tab: 'login', cargando: false };

  shell.appendChild(
    encabezado(
      'VÓRTEX · ACCESO',
      'Tu cuenta, tus claves',
      'Iniciá sesión para agregar al carrito, confirmar pedidos y revelar tus códigos en la Biblioteca Digital.',
    ),
  );

  /* ── Pestañas Iniciar sesión / Crear cuenta ───────────────────────────── */
  const tabsHost = el('div');
  const panelHost = el('div');
  shell.appendChild(tabsHost);
  shell.appendChild(panelHost);

  /* ── Formulario de inicio de sesión ───────────────────────────────────── */
  const alertaLogin = alerta('error');
  const correoLogin = campo({
    id: 'vx-login-correo',
    label: 'Correo electrónico',
    type: 'email',
    placeholder: 'valeria.rodriguez@ejemplo.cr',
    required: true,
    autocomplete: 'username',
  });
  const claveLogin = campo({
    id: 'vx-login-password',
    label: 'Contraseña',
    type: 'password',
    placeholder: '••••••••••',
    required: true,
    autocomplete: 'current-password',
  });
  const btnLogin = boton('Iniciar sesión', { variant: 'primary', type: 'submit' });

  const formLogin = el('form', { className: 'vx-form', novalidate: 'novalidate' }, [
    alertaLogin,
    correoLogin.field,
    claveLogin.field,
    el('div', { className: 'vx-form-row' }, [btnLogin]),
  ]);

  /* ── Formulario de registro ───────────────────────────────────────────── */
  const alertaRegistro = alerta('error');
  const nombreRegistro = campo({
    id: 'vx-reg-nombre',
    label: 'Nombre completo',
    placeholder: 'Valeria Rodríguez',
    required: true,
    autocomplete: 'name',
  });
  const correoRegistro = campo({
    id: 'vx-reg-correo',
    label: 'Correo electrónico',
    type: 'email',
    placeholder: 'nuevo.cliente@ejemplo.cr',
    required: true,
    autocomplete: 'email',
  });
  const telefonoRegistro = campo({
    id: 'vx-reg-telefono',
    label: 'Teléfono (opcional)',
    type: 'tel',
    placeholder: '8888 8888',
    autocomplete: 'tel',
  });
  const claveRegistro = campo({
    id: 'vx-reg-password',
    label: 'Contraseña',
    type: 'password',
    placeholder: 'Mínimo 8 caracteres',
    required: true,
    autocomplete: 'new-password',
  });
  const btnRegistro = boton('Crear cuenta', { variant: 'primary', type: 'submit' });

  const formRegistro = el('form', { className: 'vx-form', novalidate: 'novalidate' }, [
    alertaRegistro,
    nombreRegistro.field,
    correoRegistro.field,
    telefonoRegistro.field,
    claveRegistro.field,
    el('div', { className: 'vx-form-row' }, [btnRegistro]),
  ]);

  /* ── Bloque de demostración ───────────────────────────────────────────── */
  const demoBox = el('div', { className: 'vx-demo-box' }, [
    el('p', { className: 'vx-kicker', text: 'Acceso rápido de demostración' }),
    el('p', {
      className: 'vx-sub',
      text: 'Cuentas sembradas en SQL Server. Rellenan el formulario y permiten entrar con un solo clic (clave demo: VortexDemo!2026).',
    }),
  ]);
  const demoAcciones = el('div', { className: 'vx-demo-actions' });
  const btnDemoAdmin = boton(DEMO_CUENTAS.admin.etiqueta, { variant: 'outline' });
  const btnDemoCliente = boton(DEMO_CUENTAS.cliente.etiqueta, { variant: 'outline' });
  demoAcciones.appendChild(btnDemoAdmin);
  demoAcciones.appendChild(btnDemoCliente);
  demoBox.appendChild(demoAcciones);
  demoBox.appendChild(
    el('p', {
      className: 'vx-kpi-note',
      text: 'Admin: panel completo · Cliente: pedidos, reseñas y biblioteca digital.',
    }),
  );

  /* ── Composición por pestaña ──────────────────────────────────────────── */
  const panelLogin = el('div', { className: 'vx-grid-2' }, [
    tarjeta(null, [formLogin], { kicker: 'Ya tengo cuenta' }),
    demoBox,
  ]);
  const panelRegistro = el('div', {}, [
    tarjeta(null, [formRegistro], { kicker: 'Soy nuevo en VÓRTEX' }),
  ]);

  /** Bloquea/desbloquea los envíos mientras hay una petición en vuelo. */
  function setCargando(activo, etiquetaBoton) {
    estado.cargando = activo;
    for (const btn of [btnLogin, btnRegistro, btnDemoAdmin, btnDemoCliente]) {
      btn.disabled = activo;
    }
    if (etiquetaBoton) {
      if (activo) {
        btnLogin.dataset.previo = btnLogin.textContent;
        btnLogin.textContent = etiquetaBoton;
      }
    }
  }

  /** Pinta la pestaña activa. */
  function pintarTab() {
    limpiar(tabsHost);
    limpiar(panelHost);
    tabsHost.appendChild(
      barraPestanas(
        [
          { id: 'login', label: 'Iniciar sesión' },
          { id: 'registro', label: 'Crear cuenta' },
        ],
        estado.tab,
        (id) => {
          estado.tab = id;
          pintarTab();
        },
      ),
    );
    panelHost.appendChild(estado.tab === 'login' ? panelLogin : panelRegistro);
  }

  /**
   * Ejecuta un intento de sesión y avisa al shell (`onAuthSuccess`).
   * @param {() => Promise<object|null>} accion
   * @param {HTMLElement} alertaNodo
   */
  async function ejecutar(accion, alertaNodo) {
    if (estado.cargando) return;
    pintarAlerta(alertaNodo, '');
    setCargando(true, 'Conectando…');
    try {
      const user = await accion();
      if (!user) throw new Error('El backend no devolvió el usuario de la sesión.');
      // limpiar campos sensibles antes de abandonar la vista
      claveLogin.control.value = '';
      claveRegistro.control.value = '';
      avisar(showToast, `Sesión iniciada: ${user.nombre_completo || user.correo}`);
      if (typeof onAuthSuccess === 'function') await onAuthSuccess(user);
    } catch (error) {
      const mensaje = mensajeDe(error, 'No pudimos iniciar la sesión.');
      pintarAlerta(alertaNodo, mensaje, 'error');
      avisar(showToast, mensaje);
      if (esErrorDeSesion(error)) {
        // credenciales: devolver foco al primer campo
        const primero = alertaNodo === alertaLogin ? correoLogin.control : nombreRegistro.control;
        if (primero && typeof primero.focus === 'function') primero.focus();
      }
    } finally {
      setCargando(false);
      if (btnLogin.dataset.previo) {
        btnLogin.textContent = btnLogin.dataset.previo;
        delete btnLogin.dataset.previo;
      }
      // mantener la alerta visible pero reactivar el formulario
      btnLogin.disabled = false;
    }
  }

  /* ── Envío de los formularios ─────────────────────────────────────────── */
  formLogin.addEventListener('submit', async (evento) => {
    evento.preventDefault();
    const correo = correoLogin.control.value.trim();
    const clave = claveLogin.control.value;
    if (!correo) return pintarAlerta(alertaLogin, 'Ingresá tu correo electrónico.', 'error');
    if (!clave) return pintarAlerta(alertaLogin, 'Ingresá tu contraseña.', 'error');
    await ejecutar(() => authLogin(correo, clave), alertaLogin);
  });

  formRegistro.addEventListener('submit', async (evento) => {
    evento.preventDefault();
    const payload = {
      nombre_completo: nombreRegistro.control.value.trim(),
      correo: correoRegistro.control.value.trim(),
      telefono: telefonoRegistro.control.value.trim() || undefined,
      password: claveRegistro.control.value,
    };
    if (!payload.nombre_completo) return pintarAlerta(alertaRegistro, 'Escribí tu nombre completo.', 'error');
    if (!payload.correo) return pintarAlerta(alertaRegistro, 'Escribí tu correo electrónico.', 'error');
    if (!payload.password) return pintarAlerta(alertaRegistro, 'Elegí una contraseña.', 'error');
    if (payload.password.length < 8) {
      return pintarAlerta(alertaRegistro, 'La contraseña debe tener al menos 8 caracteres.', 'error');
    }
    await ejecutar(() => authRegister(payload), alertaRegistro);
  });

  /* ── Acceso rápido demo: rellena + envía con un clic ──────────────────── */
  function accesoRapido(cuenta) {
    estado.tab = 'login';
    pintarTab();
    correoLogin.control.value = cuenta.correo;
    claveLogin.control.value = cuenta.password;
    pintarAlerta(alertaLogin, '');
    avisar(showToast, `Credenciales demo cargadas: ${cuenta.correo}`);
    ejecutar(() => authLogin(cuenta.correo, cuenta.password), alertaLogin);
  }
  btnDemoAdmin.addEventListener('click', () => accesoRapido(DEMO_CUENTAS.admin));
  btnDemoCliente.addEventListener('click', () => accesoRapido(DEMO_CUENTAS.cliente));

  /* ── Si ya hay sesión, se informa sin bloquear la vista ───────────────── */
  const actual = getCurrentUser();
  if (actual) {
    const yaDentro = el('div', { className: 'vx-alert is-ok' }, [
      document.createTextNode(
        `Ya hay una sesión activa como ${actual.nombre_completo || actual.correo} (${actual.rol}). `,
      ),
      el('a', { href: '#cuenta', text: 'Ir a Mi Cuenta →' }),
    ]);
    shell.insertBefore(yaDentro, tabsHost);
  }

  pintarTab();
  container.appendChild(shell);
  if (correoLogin.control && typeof correoLogin.control.focus === 'function') {
    try {
      correoLogin.control.focus();
    } catch (error) {
      /* ignore: foco no disponible */
    }
  }
}

/* ══════════════════════════════════════════════════════════════════════════
   #cuenta · mountAccountView
   ══════════════════════════════════════════════════════════════════════════ */

/**
 * Monta la vista `#cuenta` con tres pestañas: **Mi Perfil y Direcciones**,
 * **Mis Pedidos** y **Biblioteca Digital**.
 *
 * @param {HTMLElement} container `#account-mount`
 * @param {{onLogout?:Function, onNavigate?:Function, showToast?:Function}} [opts]
 * @returns {Promise<void>}
 */
export async function mountAccountView(container, { onLogout, onNavigate, showToast } = {}) {
  if (!container) return;
  limpiar(container);

  const shell = el('div', { className: 'vx-shell vx-account' });
  const estado = {
    tab: 'perfil',
    user: getCurrentUser(),
    direcciones: null,
    pedidos: null,
    biblioteca: null,
    zonas: null,
    cargando: false,
  };

  /* ── Cabecera + cerrar sesión ─────────────────────────────────────────── */
  const nombreUsuario = el('p', { className: 'vx-sub' });
  const btnSalir = boton('Cerrar sesión', { variant: 'outline', small: true });
  shell.appendChild(
    el('div', { className: 'vx-head' }, [
      el('div', {}, [
        el('p', { className: 'vx-kicker', text: 'VÓRTEX · MI CUENTA' }),
        el('h2', { className: 'vx-title', text: 'Panel de cliente' }),
        nombreUsuario,
      ]),
      el('div', { className: 'vx-form-row' }, [btnSalir]),
    ]),
  );

  /** Refresca el saludo del encabezado. */
  function pintarSesion() {
    const user = estado.user;
    if (user) {
      nombreUsuario.textContent = `${user.nombre_completo || user.correo} · ${user.rol || 'CLIENTE'}${
        user.correo ? ` · ${user.correo}` : ''
      }`;
    } else {
      nombreUsuario.textContent = 'Iniciá sesión para ver tu perfil, tus pedidos y tu biblioteca digital.';
    }
  }

  /** Banner que aparece cuando la sesión se cae o se cierra (401 / logout). */
  const bannerSesion = el('div', { className: 'vx-alert is-error', role: 'alert', hidden: true }, [
    document.createTextNode('Tu sesión no está activa. '),
    el('a', { href: '#acceso', text: 'Iniciar sesión en #acceso →' }),
  ]);

  const tabsHost = el('div');
  const panelHost = el('div');
  shell.appendChild(bannerSesion);
  shell.appendChild(tabsHost);
  shell.appendChild(panelHost);

  /* ── Aviso global de demo (cuentas sembradas) ─────────────────────────── */
  const avisoDemo = el('div', { className: 'vx-alert is-ok' }, [
    badgeDemo(),
    document.createTextNode(
      ' Los productos marcados como DEMO son de demostración: entrega simulada, sin ítem real.',
    ),
  ]);
  shell.appendChild(avisoDemo);

  btnSalir.addEventListener('click', async () => {
    if (estado.cargando) return;
    estado.cargando = true;
    btnSalir.disabled = true;
    try {
      await authLogout();
      estado.user = null;
      estado.direcciones = null;
      estado.pedidos = null;
      estado.biblioteca = null;
      avisar(showToast, 'Sesión cerrada.');
      if (typeof onLogout === 'function') await onLogout();
      else if (typeof onNavigate === 'function') onNavigate('#inicio');
    } catch (error) {
      avisar(showToast, mensajeDe(error, 'No pudimos cerrar la sesión.'));
    } finally {
      estado.cargando = false;
      btnSalir.disabled = false;
    }
  });

  /* ── Utilidad: contenedor con carga diferida + error real ─────────────── */
  /**
   * Ejecuta una carga en un panel con estado de carga y error del backend.
   * @param {HTMLElement} host
   * @param {() => Promise<any>} tarea
   * @param {(datos:any, host:HTMLElement) => void} pintar
   */
  async function cargar(host, tarea, pintar) {
    limpiar(host);
    host.appendChild(el('p', { className: 'vx-kpi-note', text: 'Cargando…' }));
    try {
      const datos = await tarea();
      limpiar(host);
      pintar(datos, host);
    } catch (error) {
      limpiar(host);
      const mensaje = mensajeDe(error);
      host.appendChild(el('div', { className: 'vx-alert is-error', text: mensaje, role: 'alert' }));
      if (esErrorDeSesion(error)) {
        host.appendChild(
          el('p', { className: 'vx-sub' }, [
            document.createTextNode('Necesitás una sesión activa. '),
            el('a', { href: '#acceso', text: 'Iniciar sesión en #acceso →' }),
          ]),
        );
      } else {
        host.appendChild(
          boton('Reintentar', {
            variant: 'outline',
            small: true,
            onClick: () => cargar(host, tarea, pintar),
          }),
        );
      }
    }
  }

  /* ══════════════════════════════════════════════════════════════════════
     Pestaña 1 — Mi Perfil y Direcciones
     ══════════════════════════════════════════════════════════════════════ */

  /** Bloque de perfil: nombre + teléfono (`updateProfile`). */
  function bloquePerfil() {
    const alertaPerfil = alerta('error');
    const nombre = campo({
      id: 'vx-perfil-nombre',
      label: 'Nombre completo',
      value: estado.user?.nombre_completo || '',
      required: true,
      autocomplete: 'name',
    });
    const telefono = campo({
      id: 'vx-perfil-telefono',
      label: 'Teléfono',
      type: 'tel',
      value: estado.user?.telefono || '',
      placeholder: '8888 8888',
      autocomplete: 'tel',
    });
    const correo = campo({
      id: 'vx-perfil-correo',
      label: 'Correo (no editable)',
      value: estado.user?.correo || '',
    });
    correo.control.disabled = true;

    const btnGuardar = boton('Guardar cambios', { variant: 'primary' });
    const form = el('form', { className: 'vx-form', novalidate: 'novalidate' }, [
      alertaPerfil,
      correo.field,
      nombre.field,
      telefono.field,
      el('div', { className: 'vx-form-row' }, [btnGuardar]),
    ]);

    form.addEventListener('submit', async (evento) => {
      evento.preventDefault();
      pintarAlerta(alertaPerfil, '');
      const cuerpo = {
        nombre_completo: nombre.control.value.trim(),
        telefono: telefono.control.value.trim(),
      };
      if (!cuerpo.nombre_completo) {
        return pintarAlerta(alertaPerfil, 'El nombre completo no puede quedar vacío.', 'error');
      }
      btnGuardar.disabled = true;
      btnGuardar.textContent = 'Guardando…';
      try {
        const user = await updateProfile(cuerpo);
        estado.user = user || { ...estado.user, ...cuerpo };
        pintarSesion();
        pintarAlerta(alertaPerfil, 'Perfil actualizado correctamente.', 'ok');
        avisar(showToast, 'Perfil actualizado.');
      } catch (error) {
        pintarAlerta(alertaPerfil, mensajeDe(error, 'No pudimos actualizar tu perfil.'), 'error');
      } finally {
        btnGuardar.disabled = false;
        btnGuardar.textContent = 'Guardar cambios';
      }
    });

    return tarjeta('Datos personales', [form], { kicker: 'sp_cliente_actualizar' });
  }

  /** Formulario inline de nueva dirección / edición. */
  function formDireccion(direccion) {
    const editando = Boolean(direccion && direccion.direccion_id);
    const alertaDir = alerta('error');
    const zonas = estado.zonas || [
      { id: 'DIGITAL', nombre: 'Digital', tarifa: 0, zona_id: 1 },
      { id: 'GAM', nombre: 'GAM', tarifa: 2500, zona_id: 2 },
      { id: 'RESTO', nombre: 'Resto del país', tarifa: 4000, zona_id: 3 },
    ];
    const opcionesZona = zonas.map((z) => ({
      value: String(z.zona_id ?? z.id),
      label: `${z.nombre} · ${formatCRC(z.tarifa)}`,
    }));

    const etiqueta = campo({
      id: 'vx-dir-etiqueta',
      label: 'Etiqueta',
      value: direccion?.etiqueta || '',
      placeholder: 'Casa, Oficina…',
      required: true,
    });
    const provincia = campo({
      id: 'vx-dir-provincia',
      label: 'Provincia',
      options: PROVINCIAS,
      value: direccion?.provincia || PROVINCIAS[0],
      required: true,
    });
    const canton = campo({
      id: 'vx-dir-canton',
      label: 'Cantón',
      value: direccion?.canton || '',
      placeholder: 'San José',
      required: true,
    });
    const detalle = campo({
      id: 'vx-dir-detalle',
      label: 'Detalle exacto',
      value: direccion?.detalle || '',
      placeholder: 'Casa de dos plantas, 200 m norte del parque…',
      required: true,
    });
    const zona = campo({
      id: 'vx-dir-zona',
      label: 'Zona de envío',
      options: opcionesZona,
      value: String(direccion?.zona_envio_id ?? zonas[1]?.zona_id ?? zonas[0]?.zona_id ?? 1),
    });
    const principal = el('input', {
      type: 'checkbox',
      id: 'vx-dir-principal',
      name: 'vx-dir-principal',
    });
    principal.checked = Boolean(direccion?.es_principal);
    const labelPrincipal = el('label', { for: 'vx-dir-principal', className: 'vx-label' }, [
      principal,
      document.createTextNode(' Usar como dirección principal'),
    ]);
    labelPrincipal.style.flexDirection = 'row';
    labelPrincipal.style.alignItems = 'center';
    labelPrincipal.style.gap = '8px';
    labelPrincipal.style.cursor = 'pointer';

    const btnGuardar = boton(editando ? 'Guardar dirección' : 'Agregar dirección', { variant: 'primary' });
    const btnCancelar = editando
      ? boton('Cancelar', {
          variant: 'outline',
          onClick: () => {
            const cont = form.closest('[data-form-host]');
            if (cont) limpiar(cont);
          },
        })
      : null;

    const form = el('form', { className: 'vx-form', novalidate: 'novalidate' }, [
      alertaDir,
      el('div', { className: 'vx-grid-2' }, [etiqueta.field, provincia.field]),
      el('div', { className: 'vx-grid-2' }, [canton.field, zona.field]),
      detalle.field,
      el('div', { className: 'vx-form-row' }, [labelPrincipal]),
      el('div', { className: 'vx-form-row' }, [btnGuardar, btnCancelar]),
    ]);

    form.addEventListener('submit', async (evento) => {
      evento.preventDefault();
      pintarAlerta(alertaDir, '');
      const cuerpo = {
        etiqueta: etiqueta.control.value.trim(),
        provincia: provincia.control.value,
        canton: canton.control.value.trim(),
        detalle: detalle.control.value.trim(),
        zona_envio_id: Number(zona.control.value) || undefined,
        es_principal: principal.checked,
      };
      if (!cuerpo.etiqueta) return pintarAlerta(alertaDir, 'Escribí una etiqueta para la dirección.', 'error');
      if (!cuerpo.canton) return pintarAlerta(alertaDir, 'El cantón es obligatorio.', 'error');
      if (!cuerpo.detalle) return pintarAlerta(alertaDir, 'Escribí el detalle de la dirección.', 'error');

      btnGuardar.disabled = true;
      btnGuardar.textContent = 'Guardando…';
      try {
        if (editando) await updateAddress(direccion.direccion_id, cuerpo);
        else await createAddress(cuerpo);
        avisar(showToast, editando ? 'Dirección actualizada.' : 'Dirección agregada.');
        // recarga limpia de la pestaña de perfil (direcciones + perfil)
        estado.direcciones = null;
        refrescarPerfil();
      } catch (error) {
        pintarAlerta(alertaDir, mensajeDe(error, 'No pudimos guardar la dirección.'), 'error');
      } finally {
        btnGuardar.disabled = false;
        btnGuardar.textContent = editando ? 'Guardar dirección' : 'Agregar dirección';
      }
    });

    return form;
  }

  /** Contenedor donde se monta el formulario de dirección. */
  const hostFormDireccion = el('div', { 'data-form-host': 'direccion' });

  /** Lista de direcciones con editar / desactivar. */
  function bloqueDirecciones() {
    const caja = tarjeta('Mis direcciones', [], { kicker: 'sp_listar_direcciones' });
    const btnNueva = boton('+ Nueva dirección', { variant: 'outline', small: true });
    caja.appendChild(el('div', { className: 'vx-form-row' }, [btnNueva]));
    const cuerpo = el('div');
    caja.appendChild(cuerpo);
    caja.appendChild(hostFormDireccion);

    btnNueva.addEventListener('click', () => {
      limpiar(hostFormDireccion);
      hostFormDireccion.appendChild(formDireccion(null));
    });

    cargar(
      cuerpo,
      () => (estado.direcciones ? Promise.resolve(estado.direcciones) : fetchAddresses()),
      (direcciones, host) => {
        estado.direcciones = direcciones;
        if (!direcciones.length) {
          host.appendChild(
            el('p', {
              className: 'vx-sub',
              text: 'Todavía no tenés direcciones registradas. Agregá una para poder confirmar pedidos.',
            }),
          );
          return;
        }
        const columnas = [
          { key: 'etiqueta', label: 'Etiqueta' },
          { key: 'provincia', label: 'Provincia' },
          { key: 'canton', label: 'Cantón' },
          {
            key: 'detalle',
            label: 'Detalle',
            render: (d) => String(d.detalle || '—'),
          },
          {
            key: 'principal',
            label: 'Principal',
            render: (d) => (d.es_principal ? el('span', { className: 'badge', text: 'Principal' }) : '—'),
          },
          {
            key: 'acciones',
            label: 'Acciones',
            actions: true,
            render: (d) => {
              const editar = boton('Editar', {
                small: true,
                variant: 'outline',
                onClick: () => {
                  limpiar(hostFormDireccion);
                  hostFormDireccion.appendChild(formDireccion(d));
                  if (typeof hostFormDireccion.scrollIntoView === 'function') {
                    hostFormDireccion.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
                  }
                },
              });
              const borrar = boton('Desactivar', {
                small: true,
                variant: 'danger',
                onClick: async () => {
                  borrar.disabled = true;
                  try {
                    await deleteAddress(d.direccion_id);
                    avisar(showToast, `Dirección «${d.etiqueta}» desactivada.`);
                    estado.direcciones = null;
                    refrescarPerfil();
                  } catch (error) {
                    estado.direcciones = null;
                    host.appendChild(el('div', { className: 'vx-alert is-error', text: mensajeDe(error), role: 'alert' }));
                    borrar.disabled = false;
                  }
                },
              });
              return el('span', { className: 'vx-form-row' }, [editar, borrar]);
            },
          },
        ];
        host.appendChild(tabla(columnas, direcciones, { vacio: 'Sin direcciones activas.' }));
      },
    );

    return caja;
  }

  /** Panel completo de la pestaña 1. */
  const panelPerfil = el('div', { className: 'vx-grid-2' });
  /** Re-render de la pestaña de perfil (tras crear/editar/desactivar). */
  function refrescarPerfil() {
    limpiar(panelPerfil);
    panelPerfil.appendChild(bloquePerfil());
    panelPerfil.appendChild(bloqueDirecciones());
  }

  /* ══════════════════════════════════════════════════════════════════════
     Pestaña 2 — Mis Pedidos
     ══════════════════════════════════════════════════════════════════════ */

  /** Abre el comprobante imprimible (`getOrderPrintUrl`). */
  async function abrirComprobante(pedidoId, alertaHost) {
    pintarAlerta(alertaHost, '');
    try {
      const url = await getOrderPrintUrl(pedidoId);
      const ventana = globalThis.open ? globalThis.open(url, '_blank', 'noopener') : null;
      if (!ventana) {
        const enlace = el('a', { href: url, target: '_blank', rel: 'noopener', text: 'Abrir comprobante imprimible →' });
        alertaHost.hidden = false;
        alertaHost.classList.remove('is-error');
        alertaHost.classList.add('is-ok');
        limpiar(alertaHost);
        alertaHost.appendChild(enlace);
      }
    } catch (error) {
      pintarAlerta(alertaHost, mensajeDe(error, 'No pudimos generar el comprobante.'), 'error');
    }
  }

  /** Detalle de pedido en panel inline (líneas + historial). */
  function panelDetalle(pedidoId, contenedor, alertaPedidos) {
    const modal = el('div', { className: 'vx-modal-backdrop' });
    const panel = el('div', { className: 'vx-inline-panel', role: 'dialog', 'aria-modal': 'true' });
    modal.appendChild(panel);
    const cerrar = () => {
      if (modal.parentNode) modal.parentNode.removeChild(modal);
    };
    modal.addEventListener('click', (evento) => {
      if (evento.target === modal) cerrar();
    });
    document.addEventListener('keydown', function escuchar(evento) {
      if (evento.key === 'Escape') {
        cerrar();
        document.removeEventListener('keydown', escuchar);
      }
    });

    panel.appendChild(el('h3', { text: `Pedido ${pedidoId}` }));
    const cuerpo = el('div');
    panel.appendChild(cuerpo);
    panel.appendChild(
      el('div', { className: 'vx-form-row' }, [
        boton('Imprimir / PDF', {
          variant: 'primary',
          small: true,
          onClick: () => abrirComprobante(pedidoId, alertaPedidos),
        }),
        boton('Cerrar', { variant: 'outline', small: true, onClick: cerrar }),
      ]),
    );

    cargar(
      cuerpo,
      () => fetchOrderDetail(pedidoId),
      (detalle, host) => {
        const pedido = detalle.pedido || {};
        const lineas = detalle.lineas || [];
        const historial = detalle.historial || [];

        host.appendChild(
          el('div', { className: 'vx-kpis' }, [
            el('div', { className: 'vx-kpi' }, [
              el('span', { className: 'vx-kpi-label', text: 'Estado' }),
              el('span', { className: 'vx-kpi-value', text: etiquetaEstado(pedido.estado_actual) }),
            ]),
            el('div', { className: 'vx-kpi' }, [
              el('span', { className: 'vx-kpi-label', text: 'Fecha' }),
              el('span', { className: 'vx-kpi-value', text: soloFecha(pedido.fecha_pedido) }),
            ]),
            el('div', { className: 'vx-kpi' }, [
              el('span', { className: 'vx-kpi-label', text: 'Total' }),
              el('span', { className: 'vx-kpi-value', text: formatCRC(pedido.total) }),
            ]),
          ]),
        );

        host.appendChild(
          tabla(
            [
              { key: 'sku', label: 'SKU' },
              { key: 'producto_nombre', label: 'Producto' },
              { key: 'plataforma', label: 'Plataforma' },
              { key: 'region', label: 'Región' },
              { key: 'cantidad', label: 'Cant.', num: true },
              { key: 'precio_unitario_historico', label: 'Precio', num: true, render: (l) => formatCRC(l.precio_unitario_historico) },
              { key: 'subtotal_linea', label: 'Subtotal', num: true, render: (l) => formatCRC(l.subtotal_linea) },
              {
                key: 'demo',
                label: 'Entrega',
                render: (l) => (l.es_simulado || l.es_demo ? badgeDemo() : 'Clave digital'),
              },
            ],
            lineas,
            { vacio: 'Este pedido no tiene líneas.' },
          ),
        );

        host.appendChild(
          el('div', { className: 'vx-kpis' }, [
            el('div', { className: 'vx-kpi' }, [
              el('span', { className: 'vx-kpi-label', text: 'Subtotal' }),
              el('span', { className: 'vx-kpi-value', text: formatCRC(pedido.subtotal) }),
            ]),
            el('div', { className: 'vx-kpi' }, [
              el('span', { className: 'vx-kpi-label', text: 'Descuento' }),
              el('span', { className: 'vx-kpi-value', text: `−${formatCRC(pedido.descuento_total)}` }),
            ]),
            el('div', { className: 'vx-kpi' }, [
              el('span', { className: 'vx-kpi-label', text: 'Envío' }),
              el('span', { className: 'vx-kpi-value', text: formatCRC(pedido.costo_envio) }),
            ]),
          ]),
        );

        if (historial.length) {
          host.appendChild(el('h3', { text: 'Historial de estados', style: 'margin-top:16px' }));
          host.appendChild(
            tabla(
              [
                { key: 'fecha_cambio', label: 'Fecha', render: (h) => fechaLegible(h.fecha_cambio) },
                { key: 'estado_anterior', label: 'Antes', render: (h) => etiquetaEstado(h.estado_anterior) },
                { key: 'estado_nuevo', label: 'Después', render: (h) => etiquetaEstado(h.estado_nuevo) },
                { key: 'usuario_correo', label: 'Usuario' },
                { key: 'observacion', label: 'Observación' },
              ],
              historial,
            ),
          );
        }
      },
    );

    contenedor.appendChild(modal);
  }

  /** Formulario inline de reseña (1–5 estrellas + comentario). */
  function formResena(producto, pedidoId, alertaHost, alTerminar) {
    const alertaResena = alerta('error');
    const estrellas = { valor: 5 };
    const filaEstrellas = el('div', { className: 'vx-form-row', role: 'group', 'aria-label': 'Calificación' });
    const botonesEstrella = [];
    for (let i = 1; i <= 5; i += 1) {
      const estrella = el('button', {
        type: 'button',
        className: 'vx-btn vx-btn-sm',
        text: '★',
        'aria-label': `${i} estrella${i === 1 ? '' : 's'}`,
        title: `${i} de 5`,
      });
      estrella.style.fontSize = '18px';
      estrella.style.lineHeight = '1';
      estrella.addEventListener('click', () => {
        estrellas.valor = i;
        pintarEstrellas();
      });
      botonesEstrella.push(estrella);
      filaEstrellas.appendChild(estrella);
    }
    function pintarEstrellas() {
      botonesEstrella.forEach((btn, indice) => {
        const on = indice + 1 <= estrellas.valor;
        // estrella activa: relleno amarillo con texto oscuro (contraste alto);
        // inactiva: superficie oscura con texto atenuado
        btn.style.background = on ? 'var(--yellow, #FFD84D)' : 'var(--surface-2, #17233D)';
        btn.style.borderColor = on ? '#000000' : 'var(--border, #2B3A5C)';
        btn.style.color = on ? 'var(--on-yellow, #0A0E1A)' : 'var(--muted, #8C97AD)';
        btn.setAttribute('aria-pressed', on ? 'true' : 'false');
      });
    }
    pintarEstrellas();

    const comentario = el('textarea', {
      className: 'vx-textarea',
      id: `vx-resena-${producto.producto_id ?? producto.sku}`,
      placeholder: 'Contá cómo fue tu experiencia con esta clave…',
      maxlength: '600',
    });
    const labelComentario = el('label', {
      className: 'vx-label',
      for: comentario.id,
      text: 'Comentario',
    });

    const btnEnviar = boton('Publicar reseña', { variant: 'primary', small: true });
    const btnCancelar = boton('Cancelar', { variant: 'outline', small: true, onClick: () => alTerminar() });

    const form = el('form', { className: 'vx-form', novalidate: 'novalidate' }, [
      alertaResena,
      el('p', {
        className: 'vx-kpi-note',
        text: `Pedido ${pedidoId} · ${producto.producto_nombre || producto.nombre || producto.sku || ''}`,
      }),
      filaEstrellas,
      el('div', { className: 'vx-field' }, [labelComentario, comentario]),
      el('div', { className: 'vx-form-row' }, [btnEnviar, btnCancelar]),
    ]);

    form.addEventListener('submit', async (evento) => {
      evento.preventDefault();
      pintarAlerta(alertaResena, '');
      const texto = comentario.value.trim();
      if (!texto) return pintarAlerta(alertaResena, 'Escribí un comentario para tu reseña.', 'error');
      btnEnviar.disabled = true;
      btnEnviar.textContent = 'Publicando…';
      try {
        await createReview(producto.producto_id ?? producto.sku, estrellas.valor, texto);
        avisar(showToast, '¡Gracias! Tu reseña quedó registrada.');
        alTerminar();
      } catch (error) {
        // error REAL de SQL Server (duplicado 50041, sin compra verificada 50040…)
        pintarAlerta(alertaResena, mensajeDe(error, 'No pudimos publicar tu reseña.'), 'error');
        alertaHost && pintarAlerta(alertaHost, mensajeDe(error), 'error');
      } finally {
        btnEnviar.disabled = false;
        btnEnviar.textContent = 'Publicar reseña';
      }
    });

    return form;
  }

  /** Fila/tarjeta de un pedido con todas sus acciones. */
  function tarjetaPedido(pedido, alertaPedidos, refrescar) {
    const id = pedido.pedido_id ?? pedido.id;
    const estadoActual = String(pedido.estado_actual ?? pedido.estado ?? '');
    const puedeCancelar = ESTADOS_CANCELABLES.includes(estadoActual);
    const puedeResenar = ESTADOS_REVELADOS.includes(estadoActual);
    const lineas = Array.isArray(pedido.lineas) ? pedido.lineas : [];

    const caja = el('section', { className: 'vx-card' });
    const cab = el('div', { className: 'vx-head' }, [
      el('div', {}, [
        el('p', { className: 'vx-kicker', text: `Pedido #${id} · ${soloFecha(pedido.fecha_pedido)}` }),
        el('h3', { className: 'vx-card-title', text: formatCRC(pedido.total) }),
      ]),
      el('div', { className: 'vx-form-row' }, [badgeEstado(estadoActual)]),
    ]);
    cab.style.borderBottom = 'none';
    cab.style.paddingBottom = '0';
    caja.appendChild(cab);

    caja.appendChild(
      el('p', {
        className: 'vx-sub',
        text: `${pedido.cantidad_lineas ?? lineas.length ?? 0} línea(s) · ${
          pedido.total_unidades ?? '—'
        } unidad(es) · zona ${pedido.zona_codigo ?? pedido.zona ?? 'DIGITAL'}${
          pedido.promo_codigo ? ` · promo ${pedido.promo_codigo}` : ''
        }`,
      }),
    );

    if (lineas.length) {
      caja.appendChild(
        tabla(
          [
            { key: 'sku', label: 'SKU' },
            { key: 'nombre', label: 'Producto', render: (l) => l.nombre ?? l.producto_nombre ?? '—' },
            { key: 'cantidad', label: 'Cant.', num: true },
            {
              key: 'precio',
              label: 'Precio unit.',
              num: true,
              render: (l) => formatCRC(l.precio_unit ?? l.precio_unitario_historico),
            },
            {
              key: 'entrega',
              label: 'Entrega',
              render: (l) => (l.es_demo || l.es_simulado ? badgeDemo() : 'Clave digital'),
            },
          ],
          lineas,
        ),
      );
    }

    const hostResena = el('div', { 'data-resena-host': String(id) });
    const acciones = el('div', { className: 'vx-form-row' });

    acciones.appendChild(
      boton('Ver detalle', {
        small: true,
        variant: 'outline',
        onClick: () => panelDetalle(id, caja, alertaPedidos),
      }),
    );
    acciones.appendChild(
      boton('Imprimir / PDF', {
        small: true,
        variant: 'outline',
        onClick: () => abrirComprobante(id, alertaPedidos),
      }),
    );

    if (puedeCancelar) {
      const btnCancelar = boton('Cancelar', {
        small: true,
        variant: 'danger',
        onClick: async () => {
          btnCancelar.disabled = true;
          btnCancelar.textContent = 'Cancelando…';
          pintarAlerta(alertaPedidos, '');
          try {
            await cancelOrder(id, 'Cancelación solicitada desde Mi Cuenta');
            avisar(showToast, `Pedido ${id} cancelado. El inventario fue reintegrado.`);
            if (typeof refrescar === 'function') refrescar();
          } catch (error) {
            // error REAL de SQL Server p. ej. «El pedido ya fue cancelado…»
            pintarAlerta(alertaPedidos, mensajeDe(error, 'No pudimos cancelar el pedido.'), 'error');
            avisar(showToast, mensajeDe(error));
            btnCancelar.disabled = false;
            btnCancelar.textContent = 'Cancelar';
          }
        },
      });
      acciones.appendChild(btnCancelar);
    }

    if (puedeResenar) {
      acciones.appendChild(
        boton('Dejar reseña', {
          small: true,
          variant: 'primary',
          onClick: async () => {
            limpiar(hostResena);
            try {
              const detalle = await fetchOrderDetail(id);
              const productos = (detalle.lineas || []).length ? detalle.lineas : lineas;
              if (!productos.length) {
                pintarAlerta(alertaPedidos, 'Este pedido no tiene productos para reseñar.', 'error');
                return;
              }
              const selector = el('select', { className: 'vx-select' });
              productos.forEach((linea, indice) => {
                selector.appendChild(
                  el('option', {
                    value: String(indice),
                    text: `${linea.sku ?? ''} · ${linea.producto_nombre ?? linea.nombre ?? ''}`,
                  }),
                );
              });
              const hostForm = el('div');
              const pintarForm = () => {
                const producto = productos[Number(selector.value)] || productos[0];
                limpiar(hostForm);
                hostForm.appendChild(
                  formResena(producto, id, alertaPedidos, () => {
                    limpiar(hostResena);
                    if (typeof refrescar === 'function') refrescar();
                  }),
                );
              };
              selector.addEventListener('change', pintarForm);
              hostResena.appendChild(el('div', { className: 'vx-field' }, [
                el('label', { className: 'vx-label', text: 'Producto a reseñar' }),
                selector,
              ]));
              hostResena.appendChild(hostForm);
              pintarForm();
            } catch (error) {
              pintarAlerta(alertaPedidos, mensajeDe(error, 'No pudimos abrir la reseña.'), 'error');
            }
          },
        }),
      );
    } else {
      acciones.appendChild(
        el('span', {
          className: 'vx-kpi-note',
          text: 'Las reseñas se habilitan cuando el pedido pasa a Enviado o Entregado.',
        }),
      );
    }

    caja.appendChild(acciones);
    caja.appendChild(hostResena);
    return caja;
  }

  /** Panel completo de la pestaña 2. */
  const panelPedidos = el('div', { className: 'vx-form' });

  function pintarPedidos() {
    limpiar(panelPedidos);
    const alertaPedidos = alerta('error');
    const cuerpo = el('div', { className: 'vx-form' });
    panelPedidos.appendChild(alertaPedidos);
    panelPedidos.appendChild(
      el('p', {
        className: 'vx-sub',
        text: 'Cada pedido reserva sus códigos al confirmar y los revela al pasar a Enviado. Cancelar reintegra el stock una sola vez.',
      }),
    );
    panelPedidos.appendChild(cuerpo);

    cargar(
      cuerpo,
      () => fetchMyOrders(),
      (pedidos, host) => {
        estado.pedidos = pedidos;
        if (!pedidos.length) {
          host.appendChild(
            el('div', { className: 'vx-card' }, [
              el('p', { className: 'vx-card-title', text: 'Todavía no tenés pedidos' }),
              el('p', {
                className: 'vx-sub',
                text: 'Explorá el catálogo, agregá tus claves al carrito y confirmá tu primer pedido para verlo acá.',
              }),
              el('div', { className: 'vx-form-row' }, [
                el('a', { className: 'vx-btn vx-btn-primary', href: '#catalogo', text: 'Explorar catálogo →' }),
              ]),
            ]),
          );
          return;
        }
        for (const pedido of pedidos) {
          host.appendChild(tarjetaPedido(pedido, alertaPedidos, pintarPedidos));
        }
      },
    );
  }

  /* ══════════════════════════════════════════════════════════════════════
     Pestaña 3 — Biblioteca Digital
     ══════════════════════════════════════════════════════════════════════ */

  /** Copia una clave al portapapeles con feedback. */
  async function copiarClave(texto, botonCopiar, showToastFn) {
    const valor = String(texto ?? '');
    if (!valor) return;
    try {
      if (globalThis.navigator && globalThis.navigator.clipboard && globalThis.navigator.clipboard.writeText) {
        await globalThis.navigator.clipboard.writeText(valor);
      } else {
        throw new Error('clipboard no disponible');
      }
      const previo = botonCopiar.textContent;
      botonCopiar.textContent = '✓ Copiada';
      setTimeout(() => {
        botonCopiar.textContent = previo;
      }, 1600);
      avisar(showToastFn, 'Clave copiada al portapapeles.');
    } catch (error) {
      // fallback: seleccionar el texto para copiar manualmente
      avisar(showToastFn, 'Tu navegador bloqueó el portapapeles. Seleccioná la clave y copiala con Ctrl+C.');
      try {
        const rango = document.createRange();
        const seleccion = globalThis.getSelection ? globalThis.getSelection() : null;
        const caja = botonCopiar.parentElement?.querySelector('.vx-code-box');
        if (caja && rango && seleccion) {
          rango.selectNodeContents(caja);
          seleccion.removeAllRanges();
          seleccion.addRange(rango);
        }
      } catch (errorInterno) {
        /* ignore */
      }
    }
  }

  /** Panel completo de la pestaña 3. */
  const panelBiblioteca = el('div', { className: 'vx-form' });

  function pintarBiblioteca() {
    limpiar(panelBiblioteca);
    const alertaBib = alerta('error');
    panelBiblioteca.appendChild(alertaBib);
    panelBiblioteca.appendChild(
      el('div', { className: 'vx-alert is-ok' }, [
        el('strong', { text: 'Las claves se reservan al confirmar y se revelan al pasar a Enviado.' }),
      ]),
    );
    const cuerpo = el('div', { className: 'vx-form' });
    panelBiblioteca.appendChild(cuerpo);

    cargar(
      cuerpo,
      () => fetchLibrary(),
      (items, host) => {
        estado.biblioteca = items;
        if (!items.length) {
          host.appendChild(
            el('div', { className: 'vx-card' }, [
              el('p', { className: 'vx-card-title', text: 'Biblioteca vacía' }),
              el('p', {
                className: 'vx-sub',
                text: 'Las claves se reservan al confirmar y se revelan al pasar a Enviado. Cuando un pedido pase a Enviado o Entregado, sus claves aparecen acá.',
              }),
              el('div', { className: 'vx-form-row' }, [
                el('a', { className: 'vx-btn vx-btn-outline', href: '#cuenta', text: 'Ver Mis Pedidos →' }),
              ]),
            ]),
          );
          return;
        }

        const grid = el('div', { className: 'vx-grid-2' });
        for (const item of items) {
          const codigo = item.codigo_protegido || item.codigo || '—';
          const esDemo = item.es_simulado || item.es_demo || String(item.estado_actual) !== 'Entregado';
          const cajaCodigo = el('p', { className: `vx-code-box${esDemo ? ' is-protected' : ''}`, text: codigo });
          const btnCopiar = boton('Copiar clave', { small: true, variant: 'primary' });
          btnCopiar.addEventListener('click', () => copiarClave(codigo, btnCopiar, showToast));

          const ficha = el('section', { className: 'vx-card' }, [
            el('p', {
              className: 'vx-kicker',
              text: `Pedido #${item.pedido_id} · ${soloFecha(item.fecha_pedido)}`,
            }),
            el('h3', { className: 'vx-card-title', text: item.producto_nombre || item.sku || 'Clave digital' }),
            el('p', {
              className: 'vx-sub',
              text: `${item.plataforma || '—'} · ${item.region || '—'} · ${item.sku || '—'}`,
            }),
            el('div', { className: 'vx-form-row' }, [badgeEstado(item.estado_actual)]),
            cajaCodigo,
            el('div', { className: 'vx-form-row' }, [
              btnCopiar,
              el('span', {
                className: 'vx-kpi-note',
                text: `Asignada: ${fechaLegible(item.fecha_asignacion)}`,
              }),
            ]),
            esDemo ? el('div', { className: 'vx-form-row' }, [badgeDemo()]) : null,
          ]);
          grid.appendChild(ficha);
        }
        host.appendChild(grid);
      },
    );
  }

  /* ══════════════════════════════════════════════════════════════════════
     Cambio de pestañas
     ══════════════════════════════════════════════════════════════════════ */

  function pintarTab() {
    limpiar(tabsHost);
    limpiar(panelHost);
    tabsHost.appendChild(
      barraPestanas(TABS_CUENTA, estado.tab, (id) => {
        estado.tab = id;
        pintarTab();
      }),
    );
    if (estado.tab === 'perfil') {
      // se reconstruye siempre: tras crear/editar direcciones o al cambiar de
      // usuario no pueden quedar datos del perfil anterior en pantalla
      refrescarPerfil();
      panelHost.appendChild(panelPerfil);
    } else if (estado.tab === 'pedidos') {
      panelHost.appendChild(panelPedidos);
      pintarPedidos();
    } else {
      panelHost.appendChild(panelBiblioteca);
      pintarBiblioteca();
    }
  }

  /* ── Arranque: sesión + zonas de envío (para el formulario de dirección) ─ */
  pintarSesion();
  if (!estado.user) {
    try {
      estado.user = (await fetchMe()) || null;
    } catch (error) {
      estado.user = null;
    }
    pintarSesion();
  }

  if (!estado.user) {
    shell.appendChild(
      el('div', { className: 'vx-alert is-error', role: 'alert' }, [
        document.createTextNode('Necesitás iniciar sesión para ver tu cuenta. '),
        el('a', { href: '#acceso', text: 'Ir a #acceso →' }),
      ]),
    );
    container.appendChild(shell);
    return;
  }

  try {
    estado.zonas = await fetchShippingZones();
  } catch (error) {
    estado.zonas = null; // el formulario cae a las 3 zonas canónicas
  }

  // Un cambio de sesión (otra pestaña, token vencido) vuelve a pedir login.
  const baja = onAuthChange((user) => {
    estado.user = user;
    pintarSesion();
    bannerSesion.hidden = Boolean(user);
    if (!user) {
      // sesión caída (token vencido / logout en otra pestaña): se limpian los
      // datos cacheados para que no queden pedidos ni claves de otro usuario
      estado.direcciones = null;
      estado.pedidos = null;
      estado.biblioteca = null;
      estado.tab = 'perfil';
      pintarTab();
    }
  });
  // el listener se libera al desmontar el contenedor
  if (typeof MutationObserver === 'function' && container.isConnected !== false) {
    const observador = new MutationObserver(() => {
      if (!container.isConnected) {
        baja();
        observador.disconnect();
      }
    });
    try {
      observador.observe(container.ownerDocument.body, { childList: true, subtree: true });
    } catch (error) {
      /* ignore: sin observador, el listener vive con la página */
    }
  }

  pintarTab();
  container.appendChild(shell);
}
