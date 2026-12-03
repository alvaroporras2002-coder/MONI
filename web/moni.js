import { budget, distributeExtra, parseAmount, remaining, sum } from './planning.js';

const KEY = 'moni-web-v1';
const $ = selector => document.querySelector(selector);
const main = $('#main');
const tabs = $('#tabs');
const editor = $('#editor');
const status = $('#announcement');

const currencyOptions = [['CRC', 'Colones (CRC)'], ['USD', 'Dólares (USD)']];
const categories = ['Vivienda', 'Servicios', 'Comida', 'Transporte', 'Deuda', 'Ahorro', 'Personal', 'Otro'];
const colors = {
  Vivienda: '#12876f', Servicios: '#d78025', Comida: '#388c79', Transporte: '#8271c0',
  Deuda: '#5685cc', Ahorro: '#45af9e', Personal: '#aa5f96', Otro: '#8997aa'
};
const typeLabels = { income: 'Pago', extra: 'Ingreso extra', expense: 'Gasto', goal: 'Aporte a meta', debt: 'Abono a deuda' };
const titles = { weekly: 'Tu semana', biweekly: 'Tu quincena', monthly: 'Tu mes', flexible: 'Tu último pago' };
const icons = {
  inicio: 'M3 10 12 3l9 7v10H3z M9 20v-6h6v6',
  movimientos: 'M4 7h16M4 12h16M4 17h10',
  metas: 'M5 22V3m0 1c5-4 8 4 15 0v10c-7 4-10-4-15 0',
  deudas: 'M3 5h18v14H3z M3 9h18 M7 15h5',
  explorar: 'M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20z M16 8l-3 5-5 3 3-5z'
};
const routes = [['inicio','Inicio'], ['movimientos','Movimientos'], ['metas','Metas'], ['deudas','Deudas'], ['explorar','Explorar']];
const esc = value => String(value ?? '').replace(/[&<>"']/g, char => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]));
const id = () => globalThis.crypto?.randomUUID?.() ?? `id-${Date.now()}-${Math.random().toString(36).slice(2)}`;
const formNumber = cents => (cents / 100).toFixed(2).replace('.00','').replace('.', ',');
const formatter = Object.fromEntries(currencyOptions.map(([key]) => [
  key, new Intl.NumberFormat('es-CR', {minimumFractionDigits:key === 'USD' ? 2 : 0,maximumFractionDigits:2})
]));
const money = (cents, currency) => (currency === 'USD' ? '$' : '₡') + formatter[currency].format(cents / 100);
const moneySpan = (cents, currency) => `<span class="numbers">${money(cents,currency)}</span>`;
const today = () => {
  const now = new Date();
  return `${now.getFullYear()}-${String(now.getMonth()+1).padStart(2,'0')}-${String(now.getDate()).padStart(2,'0')}`;
};
const dateLabel = date => new Intl.DateTimeFormat('es-CR',{day:'numeric', month:'short', year:'numeric'})
  .format(new Date(date+'T12:00:00'));
const icon = path => `<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linejoin="round" stroke-linecap="round"><path d="${path}"/></svg>`;
const action = (label, key, look = '', extra = '') => `<button type="button" class="button ${look}" data-action="${key}" ${extra}>${esc(label)}</button>`;
const heading = (title, detail = '') => `<div class="heading"><h1>${esc(title)}</h1>${detail ? `<p class="muted">${esc(detail)}</p>` : ''}</div>`;
const panel = (body, classes = '') => `<section class="panel stack ${classes}">${body}</section>`;
const select = (name, options, value) => `<select name="${name}">${options.map(([key,label]) => (
  `<option value="${esc(key)}"${key === value ? ' selected' : ''}>${esc(label)}</option>`
)).join('')}</select>`;
const field = (label, name, options = '') => `<label><span>${esc(label)}</span><input name="${name}" ${options}></label>`;
const defaults = () => ({ version:1, currency:'CRC', theme:'system', frequency:'biweekly', rules:[], entries:[], goals:[], debts:[] });

let state;
let unavailable = false;
try {
  const stored = localStorage.getItem(KEY);
  state = stored ? JSON.parse(stored) : defaults();
  if (state.version !== 1 || !formatter[state.currency] ||
      !['rules','entries','goals','debts'].every(name => Array.isArray(state[name]))) throw new Error('Formato inválido');
} catch {
  state = defaults();
  unavailable = true;
}

let toastTimer;
function notify(message) {
  status.textContent = message;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { status.textContent = ''; }, 4300);
}
function transact(update) {
  if (unavailable) return 'El navegador no pudo cargar los datos guardados. Revisá el acceso al almacenamiento.';
  try {
    const next = JSON.parse(JSON.stringify(state));
    update(next);
    localStorage.setItem(KEY, JSON.stringify(next));
    state = next;
    return '';
  } catch { return 'No se pudo guardar. Revisá el almacenamiento del navegador y volvé a intentar.'; }
}
function finish(update, message) {
  const error = transact(update);
  if (error) { dialogueError(error); return false; }
  if (editor.open) editor.close();
  render();
  notify(message);
  return true;
}

const route = () => {
  const key = location.hash.slice(1);
  return routes.some(([value]) => value === key) || key === 'ajustes' ? key : 'inicio';
};
function render() {
  document.documentElement.dataset.theme = state.theme;
  const current = route();
  tabs.innerHTML = routes.map(([key, label]) =>
    `<a class="tab" href="#${key}" ${key === current ? 'aria-current="page"' : ''}>${icon(icons[key])}<span>${label}</span></a>`
  ).join('');
  const views = { inicio: home, movimientos: movements, metas: goals, deudas: debts, explorar: explore, ajustes: settings };
  main.innerHTML = (unavailable ? '<p class="notice">MONI no pudo acceder al almacenamiento. Revisá los permisos de Safari para guardar cambios.</p>' : '') + views[current]();
}
window.addEventListener('hashchange', () => {
  render();
  main.focus();
  window.scrollTo(0,0);
});
window.addEventListener('storage', event => {
  if (event.key === KEY) window.location.reload();
});

function currencySwitch() {
  return `<div class="segment" aria-label="Moneda del panel">${currencyOptions.map(([key]) =>
    `<button type="button" data-action="currency" data-id="${key}" aria-pressed="${state.currency === key}">${key}</button>`
  ).join('')}</div>`;
}
function allocationList(lines, currency) {
  if (!lines.length) return '<p class="muted">El ingreso quedó disponible para repartir.</p>';
  return `<div>${lines.map(line => {
    const missed = Math.max(0,line.requested-line.reserved);
    return `<div class="line"><div><strong><span class="dot" style="background:${colors[line.category] ?? colors.Otro}"></span>${esc(line.label)}</strong>
      <small class="${missed ? 'warn' : ''}">${missed ? 'Faltan ' + money(missed,currency) : line.reserved ? 'Reservado' : 'Sin asignación'}</small></div>
      <strong>${moneySpan(line.reserved,currency)}</strong></div>`;
  }).join('')}</div>`;
}
function meter(lines, amount) {
  return `<div class="bar" aria-hidden="true">${lines.filter(line => line.reserved > 0).map(line =>
    `<span style="width:${line.reserved / amount * 100}%;background:${colors[line.category] ?? colors.Otro}"></span>`
  ).join('')}</div>`;
}
function home() {
  const currency = state.currency;
  const latest = [...state.entries].reverse().filter(entry => entry.currency === currency && entry.type === 'income')
    .sort((a,b) => b.date.localeCompare(a.date))[0];
  const view = latest
    ? panel(`<p class="muted">Pago registrado · ${currency}</p><div class="total">${moneySpan(latest.amount,currency)}</div><small>${dateLabel(latest.date)}</small>${meter(latest.lines,latest.amount)}`, 'tint')
    : panel(`<h2>Dale un plan a tu pago</h2><p class="muted">Registrá cuánto recibiste para ver el reparto según tus gastos y tus prioridades.</p>${action('Registrar mi primer pago','income')}`,'soft');
  const allocation = latest
    ? panel(`<h2>Reparto del pago</h2>${allocationList(latest.lines,currency)}
       <div class="line"><span>Disponible para repartir</span><strong>${moneySpan(remaining(latest.amount,latest.lines),currency)}</strong></div>`)
    : '';
  return heading(titles[state.frequency] ?? titles.biweekly, 'Organizá tu dinero en cada cobro.') + `<div class="stack">
    <div class="actions">${currencySwitch()}<a class="button alt compact" href="#ajustes">Configuración</a></div>
    ${view}${allocation}
    <div class="actions">${action('Ingreso extra','extra','alt')}${action('Registrar gasto','expense','alt')}</div>
    ${state.rules.some(rule => rule.currency === currency)
      ? ''
      : panel(`<h2>Tus prioridades</h2><p class="muted">Agregá montos fijos o porcentajes para ${currency}.</p><a class="button alt" href="#ajustes">Configurar reparto</a>`)}
    ${!state.entries.length && !state.rules.length
      ? action('Cargar el ejemplo de ₡180.000','sample','subtle') : ''}
  </div>`;
}
function movements() {
  const rows = [...state.entries].reverse().filter(entry => entry.currency === state.currency)
    .sort((a,b) => b.date.localeCompare(a.date));
  return heading('Movimientos','Historial en la moneda seleccionada.') + `<div class="stack">${currencySwitch()}
    <div class="actions">${action('Registrar pago','income')}${action('Registrar gasto','expense','alt')}${action('Ingreso extra','extra','alt')}</div>
    ${panel(rows.length ? rows.map(entry => `<div class="line">
      <div><strong>${esc(entry.name)}</strong><small>${esc(typeLabels[entry.type])} · ${dateLabel(entry.date)}</small></div>
      <div><strong>${moneySpan(entry.amount,entry.currency)}</strong>${entry.lines?.length
        ? `<small>${action('Ver reparto','details','subtle',`data-id="${esc(entry.id)}"`)}</small>` : ''}</div></div>`).join('')
       : '<p class="muted">Tus movimientos aparecerán aquí cuando los registrés.</p>')}
    ${rows.length ? action('Exportar movimientos CSV','export','alt') : ''}
  </div>`;
}
function targets(type) {
  return (type === 'goal' ? state.goals : state.debts).map(item => {
    const direct = sum(state.entries.filter(entry => entry.type === type && entry.target === item.id).map(entry => entry.amount));
    const assigned = type === 'goal' ? sum(state.entries.flatMap(entry => entry.lines ?? [])
      .filter(line => line.targetType === 'goal' && line.id === item.id).map(line => line.reserved)) : 0;
    return { ...item, total: direct + assigned, remaining:Math.max(0,item.amount-direct-assigned) };
  });
}
function goals() { return targetView('goal'); }
function debts() { return targetView('debt'); }
function targetView(type) {
  const isGoal = type === 'goal';
  const word = isGoal ? 'meta' : 'deuda';
  const items = targets(type);
  return heading(isGoal ? 'Metas' : 'Deudas', isGoal ? 'Separá plata para lo que querés lograr.' : 'Revisá saldos y registrá tus abonos.') +
    `<div class="stack">${action(isGoal ? 'Crear meta' : 'Agregar deuda', 'new-'+type)}
    ${items.length ? items.map(item => panel(`<h2>${esc(item.name)}</h2>
      <div class="total">${moneySpan(isGoal ? item.total : item.remaining,item.currency)}</div>
      <small>${isGoal ? 'De ' + money(item.amount,item.currency) : 'Saldo pendiente'} · ${item.currency}</small>
      <progress max="${item.amount}" value="${Math.min(item.total,item.amount)}" aria-label="${esc(isGoal ? 'Avance de la meta' : 'Principal abonado')}"></progress>
      ${item.remaining ? action(isGoal ? 'Registrar aporte' : 'Registrar abono','transfer-'+type,'alt',`data-id="${esc(item.id)}"`) : '<p class="muted">Completada</p>'}
    `)).join('') : panel(`<p class="muted">Agregá tu primera ${word} para usarla en el reparto de ingresos extra.</p>`)}</div>`;
}
function explore() {
  return heading('Explorar','Un vistazo a tus números y al proyecto de iPhone.') + `<div class="stack">
    ${currencySwitch()}
    ${panel(`<h2>Resumen de este mes</h2>${summary()}`)}
    ${panel(`<h2>Antes de invertir</h2><p class="muted">Compará plazo, disponibilidad del dinero, riesgo y comisiones.</p>
      <a href="https://serviciosexternos.sugeval.fi.cr/RNVIWeb/">Consultar el registro de SUGEVAL</a>`)}
    ${panel(`<h2>MONI para iPhone</h2><p class="muted">Los datos de esta vista se guardan en este navegador. La app de Xcode tiene su propio almacenamiento.</p>
      <a class="button alt" href="https://github.com/alvaroporras2002-coder/MONI/archive/refs/heads/main.zip">Descargar el proyecto nativo</a>`)}
  </div>`;
}
function summary() {
  const rows = state.entries.filter(entry => entry.currency === state.currency && entry.date.startsWith(today().slice(0,7)));
  const total = types => sum(rows.filter(entry => types.includes(entry.type)).map(entry => entry.amount));
  return [['Ingresos', total(['income','extra'])], ['Gastos y abonos', total(['expense','debt'])], ['Aportes registrados', total(['goal'])]]
    .map(([label,value]) => `<div class="line"><span>${label}</span><strong>${moneySpan(value,state.currency)}</strong></div>`).join('');
}
function settings() {
  const rules = state.rules.filter(rule => rule.currency === state.currency);
  return heading('Configuración','Elegí el tema, la frecuencia y el orden de tus destinos.') + `<div class="stack">
    ${panel(`<label><span>Apariencia</span>${select('theme',[['system','Según el sistema'],['light','Clara'],['dark','Oscura']],state.theme)}</label>
      <label><span>Frecuencia del pago</span>${select('frequency',[['weekly','Semanal'],['biweekly','Quincenal'],['monthly','Mensual'],['flexible','Variable']],state.frequency)}</label>`)}
    ${currencySwitch()}
    ${panel(`<h2>Gastos y prioridades</h2>
      <p class="muted">Primero se reservan los montos fijos de arriba hacia abajo. Los porcentajes se calculan sobre lo que queda.</p>
      <div>${rules.map((rule,index) => `<div class="line"><div><strong>${esc(rule.name)}</strong><small>${rule.mode === 'fixed' ? money(rule.value,rule.currency)+' por pago' : formNumber(rule.value)+' % del remanente'}</small></div>
        <div class="rule-actions">
          ${action('↑','up','subtle compact',`data-id="${esc(rule.id)}" aria-label="Subir prioridad de ${esc(rule.name)}" ${index === 0 ? 'disabled' : ''}`)}
          ${action('↓','down','subtle compact',`data-id="${esc(rule.id)}" aria-label="Bajar prioridad de ${esc(rule.name)}" ${index === rules.length-1 ? 'disabled' : ''}`)}
          ${action('Editar','rule','subtle compact',`data-id="${esc(rule.id)}"`)}
        </div></div>`).join('')}</div>
      ${action('Agregar destino','rule')}`)}
  </div>`;
}

function openForm(title, contents, submit, onSubmit) {
  editor.innerHTML = `<div class="dialog-top"><h2 id="dialog-title">${esc(title)}</h2>
    ${action('Cerrar','close','subtle compact')}</div>
    <form class="stack">${contents}<p class="notice" role="alert" data-error hidden></p>
      <button class="button" type="submit">${esc(submit)}</button>
    </form>`;
  const form = editor.querySelector('form');
  form.addEventListener('submit', event => {
    event.preventDefault();
    dialogueError('');
    onSubmit(new FormData(form), form);
  });
  if (!editor.open) editor.showModal();
}
function dialogueError(message) {
  const output = editor.querySelector('[data-error]');
  if (!editor.open || !output) { if (message) notify(message); return; }
  output.textContent = message;
  output.hidden = !message;
}
function entryForm(type) {
  openForm('Registrar '+typeLabels[type].toLowerCase(), `
    ${field('Concepto','name','type="text" required maxlength="100"')}
    ${field('Monto','amount','inputmode="decimal" required placeholder="0,00"')}
    <div class="form-grid"><label><span>Moneda</span>${select('currency',currencyOptions,state.currency)}</label>
    ${field('Fecha','date',`type="date" value="${today()}" max="${today()}" required`)}</div>
    ${type === 'expense' ? `<label><span>Categoría</span>${select('category',categories.map(x => [x,x]),'Otro')}</label>` : ''}
  `, type === 'expense' ? 'Guardar gasto' : 'Ver reparto', data => {
    const amount = parseAmount(data.get('amount'));
    const name = data.get('name').trim();
    if (!amount || !name) return dialogueError('Ingresá un concepto y un monto mayor a cero.');
    const entry = { id:id(), type, name, amount, currency:data.get('currency'), date:data.get('date'), category:data.get('category'), lines:[] };
    if (type === 'expense') return finish(next => next.entries.push(entry),'Gasto guardado.');
    if (type === 'income') return review(entry, budget(amount,entry.currency,state.rules));
    extraPicker(entry);
  });
}
function extraPicker(entry) {
  const goal = targets('goal').find(item => item.currency === entry.currency && item.remaining > 0);
  const debt = targets('debt').find(item => item.currency === entry.currency && item.remaining > 0);
  const options = [['debt','Reducir deuda'],['goal','Acelerar una meta'],['split','Repartirlo']];
  openForm('Tu ingreso extra', `
    <strong class="total">${moneySpan(entry.amount,entry.currency)}</strong>
    ${options.map(([key,label]) => `<label class="strategy"><input type="radio" name="strategy" value="${key}" ${key === 'split' ? 'checked' : ''}>${label}</label>`).join('')}
    <p class="muted">${goal || debt ? 'La opción Repartirlo propone 60 % para deuda y 40 % para una meta. Podés editar los montos.' : 'Si todavía no hay una deuda o una meta en esta moneda, el extra queda disponible.'}</p>
  `, 'Revisar estrategia', data => review(entry, distributeExtra(entry.amount,data.get('strategy'),debt,goal)));
}
function review(entry, candidates) {
  const lines = candidates.map(line => ({...line}));
  openForm('Revisá el reparto', `
    <div class="total">${moneySpan(entry.amount,entry.currency)}</div>
    ${lines.map((line,index) => `<div class="line"><label for="allocation-${index}"><strong>${esc(line.label)}</strong>
       <small>${line.requested > line.reserved ? 'Faltan '+money(line.requested-line.reserved,entry.currency) : 'Monto para reservar'}</small></label>
       <input class="allocation-input" aria-label="Monto para ${esc(line.label)}" id="allocation-${index}" name="allocation-${index}" inputmode="decimal" value="${esc(formNumber(line.reserved))}" required></div>`).join('')}
    <div class="line"><span>Disponible para repartir</span><strong id="remainder">${moneySpan(remaining(entry.amount,lines),entry.currency)}</strong></div>
    ${entry.type === 'extra' ? '<p class="muted">Reservar para una deuda deja el dinero apartado. Registrá el abono cuando hagás el pago.</p>' : ''}
  `, 'Confirmar reparto', data => {
    const updated = editLines(data);
    if (!updated || remaining(entry.amount,updated) < 0) return dialogueError('Revisá los montos. El reparto no puede superar el ingreso.');
    if (updated.some(line => line.targetType && line.reserved > line.limit)) {
      return dialogueError('El monto supera el saldo pendiente sugerido del destino.');
    }
    finish(next => next.entries.push({...entry,lines:updated}), 'Reparto guardado.');
  });
  function editLines(data) {
    const edited = lines.map((line,index) => ({...line,reserved:parseAmount(data.get(`allocation-${index}`))}));
    return edited.some(line => line.reserved === null) ? null : edited;
  }
  editor.querySelector('form').addEventListener('input', event => {
    const edited = editLines(new FormData(event.currentTarget));
    $('#remainder').textContent = edited ? money(remaining(entry.amount,edited),entry.currency) : '—';
  });
}
function ruleForm(rule) {
  openForm(rule ? 'Editar destino' : 'Agregar destino', `
    ${field('Nombre','name',`required maxlength="100" value="${esc(rule?.name ?? '')}"`)}
    <label><span>Categoría</span>${select('category',categories.map(x => [x,x]),rule?.category ?? 'Vivienda')}</label>
    <label><span>Tipo de reparto</span>${select('mode',[['fixed','Monto fijo por pago'],['percent','Porcentaje del remanente']],rule?.mode ?? 'fixed')}</label>
    ${field('Monto fijo o porcentaje','value',`required inputmode="decimal" value="${rule ? formNumber(rule.value) : ''}"`)}
    <p class="muted">Moneda del destino: ${state.currency}.</p>
    ${rule ? action('Eliminar destino','delete-rule','subtle',`data-id="${esc(rule.id)}"`) : ''}
  `, 'Guardar destino', data => {
    const value = parseAmount(data.get('value'));
    const name = data.get('name').trim();
    const mode = data.get('mode');
    if (!value || !name) return dialogueError('Ingresá un nombre y un monto o porcentaje mayor a cero.');
    const others = state.rules.filter(item => item.id !== rule?.id && item.mode === 'percent' && item.currency === state.currency);
    if (mode === 'percent' && value + sum(others.map(item => item.value)) > 10000) return dialogueError('Los porcentajes de esta moneda pueden sumar hasta 100 %.');
    const updated = {id:rule?.id ?? id(),name,value,mode,category:data.get('category'),currency:state.currency};
    finish(next => {
      if (rule) next.rules = next.rules.map(item => item.id === rule.id ? updated : item);
      else next.rules.push(updated);
    },'Destino guardado.');
  });
}
function targetForm(type) {
  const goal = type === 'goal';
  openForm(goal ? 'Nueva meta' : 'Nueva deuda', `
    ${field('Nombre','name','required maxlength="100"')}
    ${field(goal ? 'Monto objetivo' : 'Saldo pendiente','amount','inputmode="decimal" required')}
    <label><span>Moneda</span>${select('currency',currencyOptions,state.currency)}</label>
  `, goal ? 'Guardar meta' : 'Guardar deuda', data => {
    const amount = parseAmount(data.get('amount'));
    const name = data.get('name').trim();
    if (!amount || !name) return dialogueError('Ingresá un nombre y un monto mayor a cero.');
    const list = goal ? 'goals' : 'debts';
    finish(next => next[list].push({id:id(),name,amount,currency:data.get('currency')}),'Guardada.');
  });
}
function transferForm(type, key) {
  const target = targets(type).find(item => item.id === key);
  if (!target) return;
  openForm(type === 'goal' ? 'Registrar aporte' : 'Registrar abono',
    `<p>${esc(target.name)} · ${target.currency}</p>${field('Monto','amount','inputmode="decimal" required')}`, 'Guardar', data => {
    const amount = parseAmount(data.get('amount'));
    if (!amount || amount > target.remaining) return dialogueError('Ingresá un monto positivo hasta el saldo pendiente.');
    finish(next => next.entries.push({id:id(),type,name:target.name,amount,currency:target.currency,date:today(),target:key,lines:[]}), 'Movimiento guardado.');
  });
}
function sample() {
  if (state.entries.length || state.rules.length) return;
  const rules = [
    ['Alquiler','Vivienda',110000],['Cuota de deuda','Deuda',25000],['Comida','Comida',20000],
    ['Transporte','Transporte',10000],['Servicios','Servicios',20000]
  ].map(([name,category,value]) => ({id:id(),name,category,value:value*100,mode:'fixed',currency:'CRC'}));
  finish(next => {
    next.currency = 'CRC';
    next.rules.push(...rules);
    next.entries.push({id:id(),name:'Pago de ejemplo',type:'income',amount:18000000,currency:'CRC',date:today(),lines:budget(18000000,'CRC',rules)});
  },'Ejemplo cargado.');
}
function exportRows() {
  const safe = value => {
    const text = String(value ?? '');
    return '"' + (/^\s*[=+@-]/.test(text) ? "'" + text : text).replace(/"/g,'""') + '"';
  };
  const rows = [['Fecha','Tipo','Concepto','Moneda','Monto'],
    ...state.entries.filter(entry => entry.currency === state.currency).map(entry =>
      [entry.date,typeLabels[entry.type],entry.name,entry.currency,(entry.amount/100).toFixed(2)])];
  const data = new Blob(['\uFEFF'+ rows.map(row => row.map(safe).join(',')).join('\r\n')], {type:'text/csv;charset=utf-8'});
  const url = URL.createObjectURL(data);
  const a = document.createElement('a');
  a.href = url;
  a.download = `MONI-${state.currency}-movimientos.csv`;
  a.click();
  setTimeout(() => URL.revokeObjectURL(url),1000);
}
document.addEventListener('click', event => {
  const control = event.target.closest('[data-action]');
  if (!control || control.disabled) return;
  const {action:key,id:target} = control.dataset;
  if (key === 'close') return editor.close();
  if (key === 'income' || key === 'expense' || key === 'extra') return entryForm(key);
  if (key === 'currency') return finish(next => { next.currency = target; }, 'Moneda actualizada.');
  if (key === 'rule') return ruleForm(state.rules.find(rule => rule.id === target));
  if (key === 'delete-rule') {
    return openForm('Eliminar destino','<p>El historial de repartos se conserva. El destino dejará de aparecer en próximos pagos.</p>', 'Eliminar destino', () =>
      finish(next => { next.rules = next.rules.filter(rule => rule.id !== target); }, 'Destino eliminado.'));
  }
  if (key === 'up' || key === 'down') {
    const indices = state.rules.flatMap((rule,index) => rule.currency === state.currency ? [index] : []);
    const position = indices.findIndex(index => state.rules[index].id === target);
    const from = indices[position];
    const to = indices[position + (key === 'up' ? -1 : 1)];
    if (from !== undefined && to !== undefined) {
      finish(next => { [next.rules[from],next.rules[to]] = [next.rules[to],next.rules[from]]; }, 'Prioridad actualizada.');
    }
    return;
  }
  if (key === 'new-goal' || key === 'new-debt') return targetForm(key.slice(4));
  if (key === 'transfer-goal' || key === 'transfer-debt') return transferForm(key.slice(9),target);
  if (key === 'sample') return sample();
  if (key === 'export') return exportRows();
  if (key === 'details') {
    const entry = state.entries.find(item => item.id === target);
    if (!entry) return;
    openForm('Reparto registrado',`<strong class="total">${moneySpan(entry.amount,entry.currency)}</strong>${allocationList(entry.lines,entry.currency)}`,'Listo',() => editor.close());
  }
});
main.addEventListener('change', event => {
  if (!['theme','frequency'].includes(event.target.name)) return;
  finish(next => { next[event.target.name] = event.target.value; },'Preferencia guardada.');
});
render();
