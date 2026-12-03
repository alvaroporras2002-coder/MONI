import {getPayPeriod,isDateKey,normalizeSchedule} from './calendar.js';
import {convertCents,debtPortfolio,supplementalPlan} from './forecast.js';
import { budget, distributeExtra, estimateDebt, parseAmount, remaining, sum } from './planning.js';
import { availableReservation, coordinatedBudget, fundedLine, paidAgainst, paidIndex, shiftReservation, sourcesForPayment, splitSurplus, surplusDefaults, surplusNames, surplusPresets, surplusTotals } from './coordination.js';
import { animateMoni, celebrate, revealLedger, rollAmount } from './motion.js';
import { makeReportPdf, reportInterval, reportTotals } from './reports.js';

const KEY = 'moni-web-v1';
const $ = selector => document.querySelector(selector);
const main = $('#main');
const tabs = $('#tabs');
const editor = $('#editor');
const status = $('#announcement');
const objectives = ['Organizar mis pagos', 'Reducir mis deudas', 'Crear una reserva', 'Ahorrar para una meta'];
const frequencyOptions = [['weekly','Por semana'], ['biweekly','Por quincena'], ['monthly','Por mes'], ['flexible','En distintas fechas']];
const themes = [['system','Según el sistema'], ['light','Claro'], ['dark','Oscuro']];
const periods = [['week','Semana'], ['half','Quincena'], ['month','Mes']];
const extraChoices = [['debt','Reducir deuda'], ['goal','Acelerar una meta'], ['split','Repartirlo']];
const navigationPaths = new Set(['inicio','movimientos','metas','deudas','explorar','ajustes','apariencia','ayuda','reportes','informacion']);
const fold = value => String(value ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();

const currencyOptions = [['CRC', 'Colones (CRC)'], ['USD', 'Dólares (USD)']];
const categories = ['Vivienda', 'Servicios', 'Comida', 'Transporte', 'Deuda', 'Ahorro', 'Personal', 'Inversión', 'Otro'];
const colors = {
  Vivienda: '#12876f', Servicios: '#d78025', Comida: '#388c79', Transporte: '#8271c0',
  Deuda: '#5685cc', Ahorro: '#45af9e', Personal: '#aa5f96', Inversión: '#287b96', Otro: '#8997aa'
};
const typeLabels = { income: 'Pago', extra: 'Ingreso extra', expense: 'Gasto', goal: 'Aporte a meta', withdrawal: 'Retiro de meta', debt: 'Abono a deuda' };
const titles = { weekly: 'Tu semana', biweekly: 'Tu quincena', monthly: 'Tu mes', flexible: 'Tu último pago' };
const icons = {
  inicio: 'M3 10 12 3l9 7v10H3z M9 20v-6h6v6',
  movimientos: 'M4 7h16M4 12h16M4 17h10',
  metas: 'M5 22V3m0 1c5-4 8 4 15 0v10c-7 4-10-4-15 0',
  deudas: 'M3 5h18v14H3z M3 9h18 M7 15h5',
  explorar: 'M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20z M16 8l-3 5-5 3 3-5z',
  settings: 'M4 7h16M4 17h16M8 4v6m8 4v6',
  wallet: 'M4 6h16v13H4z M4 9h16 M16 14h2',
  bolt: 'M13 2 4 14h7l-1 8 10-12h-7z',
  food: 'M4 3v7c0 4 6 4 6 0V3M7 3v18M19 3c-4 4-4 8 0 9v9M19 3v9',
  bus: 'M6 4h12l2 6v8H4v-8z M4 11h16 M7 15h1m8 0h1M6 18v3m12-3v3',
  check: 'm4 12 5 5L20 6',
  warn: 'M12 3 2 21h20z M12 9v5m0 3v1',
  chart: 'M3 3v17h18M6 16l4-5 4 2 6-6',
  lock: 'M5 10h14v11H5z M8 10V6a4 4 0 0 1 8 0v4m-4 4v3',
  clock: 'M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20z M12 6v7h5',
  bell: 'M3 17h18l-2-3V9a7 7 0 0 0-14 0v5zm7 3a2 2 0 0 0 4 0',
  moon: 'M20.5 14.5A8.6 8.6 0 0 1 9.7 3 9 9 0 1 0 20.5 14.5z',
  back: 'm14 5-7 7 7 7',
  next: 'm9 5 7 7-7 7'
};
const routes = [['inicio','Inicio'], ['movimientos','Movimientos'], ['metas','Metas'], ['deudas','Deudas'], ['explorar','Explorar']];
const esc = value => String(value ?? '').replace(/[&<>"']/g, char => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]));
const id = () => globalThis.crypto?.randomUUID?.() ?? `id-${Date.now()}-${Math.random().toString(36).slice(2)}`;
const formNumber = cents => (cents / 100).toFixed(2).replace('.00','').replace('.', ',');
const money = (cents, currency) => {
  const [whole, fractional] = (Math.abs(cents)/100).toFixed(2).split('.');
  const decimals = fractional !== '00' || currency === 'USD' ? ',' + fractional : '';
  return (cents < 0 ? '−' : '') + (currency === 'USD' ? '$' : '₡') + whole.replace(/\B(?=(\d{3})+(?!\d))/g,'.') + decimals;
};
const shown = (cents, currency) => state.hideAmounts ? '••••••' : money(cents,currency);
const moneySpan = (cents, currency) => `<span class="numbers"${state.hideAmounts ? ' aria-label="Monto oculto"' : ''}>${shown(cents,currency)}</span>`;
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
const defaults = () => ({ version:1, currency:'CRC', theme:'system', frequency:'biweekly', rules:[], entries:[], goals:[], debts:[],
  onboarded:false, name:'', objective:objectives[0], nextPay:'', reminders:false, hideAmounts:false, celebrations:true, haptics:true, allocationMode:'review', surplus:{}, reduceMotion:false, forecasts:{}, schedule:normalizeSchedule(), exchangeRate:51000, fontSize:100, age:null, risk:'balanced', lowIncome:false, debtQuotas:false });
const labelIcons = {Vivienda:'inicio',Servicios:'bolt',Comida:'food',Transporte:'bus',Deuda:'deudas',Ahorro:'metas',Inversión:'chart'};
const tile = (symbol,tint='') => `<span class="symbol ${tint}">${icon(icons[symbol] ?? icons.wallet)}</span>`;
const brand = () => '<div class="brand"><img class="logo-light" src="./web/logo-claro.svg" alt="MONI"><img class="logo-dark" src="./web/logo-oscuro.svg" alt="MONI"></div>';
const cash = (label,amount,currency,caption='',body='',variant='') => `<div class="cash ${variant}"><small>${esc(label)}</small><div class="total" ${state.hideAmounts?'':`data-count="${amount}" data-currency="${currency}"`}>${moneySpan(amount,currency)}</div>${caption ? `<small>${esc(caption)}</small>` : ''}${body}</div>`;
const alertBox = (message, kind = '') => `<p class="notice ${kind}">${icon(kind === 'positive' ? icons.check : icons.warn)}${esc(message)}</p>`;
const listLink = (mainText, detail, symbol, href, tint='') => `<a href="${href}" class="list-row">${tile(symbol,tint)}<span class="row-copy"><strong>${esc(mainText)}</strong><small>${esc(detail)}</small></span>${icon(icons.next)}</a>`;
const rowButton = (mainText, detail, symbol, key, target = '', tint = '', rule = '') =>
  `<button type="button" class="list-row" data-action="${key}" data-id="${esc(target)}"${rule ? ` data-rule="${esc(rule)}"` : ""}>${tile(symbol,tint)}<span class="row-copy"><strong>${esc(mainText)}</strong><small>${esc(detail)}</small></span>${icon(icons.next)}</button>`;
const settingIcon = () => `<a href="#ajustes" class="icon-button" aria-label="Configuración">${icon(icons.settings)}</a>`;
const subHeading = (title,back) => `<div class="title-row"><a href="#${back}" class="icon-button" aria-label="Atrás">${icon(icons.back)}</a><h1>${esc(title)}</h1></div>`;
const selectors = [
  ['income','Pago'],['extra','Ingreso extra'],['expense','Gasto'],['goal','Aporte'],['withdrawal','Retiro'],['debt','Abono']
];

let state;
let storedProfile;
let unavailable = false;
try {
  storedProfile = localStorage.getItem(KEY);
  const parsed = storedProfile ? JSON.parse(storedProfile) : defaults();
  if (!validProfile(parsed)) throw new Error('Formato inválido');
  state = { ...defaults(), ...parsed, schedule:parsed.schedule??normalizeSchedule(), onboarded: parsed.onboarded ?? ['rules','entries','goals','debts'].some(key => parsed[key].length > 0) };
} catch {
  state = defaults();
  unavailable = true;
}

let toastTimer;
let lastAdjustment;
const surplusOptions = currency => ({...surplusDefaults,...state.surplus?.[currency]});
let setupStep = 0;
let setup = { name:'', frequency:'biweekly', currency:'CRC', objective:objectives[0], rules:[] };
let historyFilter = { search:'', type:'all', period:'all', date:today() };
let reportFilter = { period:'month', date:today() };
let helpSearch = '';

function playMotion(key, element = editor.querySelector('form')) {
  animateMoni(element,key);
}
function drawMotion() {
  const animations = [['.cash .total','total'],['.home-screen .bar','reserve'],['.coord-metrics','paid'],
    ['.balance-line','free'],['[data-action="surplus-view"]','savings'],['[data-action="expense-detail"] small','carry'],
    ['[data-action="due-view"]','due'],['progress','progress'],['[data-action="expense-detail"][data-rule^="moni-surplus"]','split'],
    ['[data-action="expense-detail"][data-rule$="personal"]','personal'],
    ['[data-action="expense-detail"][data-rule$="emergency"]','emergency'],
    ['[data-action="period-close"]','closePeriod'],['[data-action="details"]','history']];
  for (const [selector,key] of animations) playMotion(key,main.querySelector(selector));
}

function validProfile(data) {
  if (!data || data.version !== 1 || !['CRC','USD'].includes(data.currency) ||
      !['rules','entries','goals','debts'].every(name => Array.isArray(data[name])) || data.entries.length>50000 ||
      ['rules','goals','debts'].some(name=>data[name].length>300)) return false;
  const amount = value => Number.isSafeInteger(value) && value >= 0 && value <= 99999999999;
  const optional = (value, valid) => value === undefined || value === null || valid(value);
  const named = (value, options) => options.some(([key]) => value === key);
  const date = value => typeof value === 'string' && Boolean(reportInterval(value,'month'));
  const optionalDate = value => optional(value, value => value === '' || date(value));
  const string = value => typeof value === 'string';
  const boolean = value => typeof value === 'boolean';
  const day = value => Number.isInteger(value) && value >= 1 && value <= 31;
  const category = value => optional(value, value => categories.includes(value));
  const targetType = value => optional(value,value=>['goal','debt'].includes(value));
  const itemValid = item => item && string(item.id) && string(item.name) && named(item.currency,currencyOptions);
  const unique = items => new Set(items.map(item => item.id)).size === items.length;
  const frequency = value => named(value,frequencyOptions);
  if (!optional(data.theme,value=>named(value,themes)) || !optional(data.frequency,frequency) ||
      !optional(data.name,string) || !optional(data.objective,string) || !optionalDate(data.nextPay) ||
      !optional(data.allocationMode,value=>['review','automatic'].includes(value)) ||
      !['onboarded','reminders','hideAmounts','celebrations','haptics'].every(key=>optional(data[key],boolean))) return false;

  if (!optional(data.age,value=>Number.isInteger(value)&&value>0&&value<=120) ||
      !optional(data.risk,value=>['conservative','balanced','growth'].includes(value)) || !optional(data.lowIncome,boolean) || !optional(data.debtQuotas,boolean) ||
      !optional(data.exchangeRate,value=>amount(value) && value>0) ||
      !optional(data.fontSize,value=>[90,100,115,130].includes(value)) ||
      !optional(data.schedule,value=>value && isDateKey(value.weeklyAnchor) && isDateKey(value.fortnightAnchor) &&
        day(value.monthlyDay) && ['semimonthly','every14','every15'].includes(value.fortnightMode)) ||
      !optional(data.forecasts,value=>value && typeof value==='object' && !Array.isArray(value) &&
        Object.entries(value).every(([key,draft])=>/^(CRC|USD):(weekly|biweekly|monthly):/.test(key) &&
          isDateKey(key.split(':')[2]) && draft && amount(draft.salary) && amount(draft.extra) &&
          amount(draft.salary+draft.extra) && Array.isArray(draft.checked) && draft.checked.every(string)))) return false;
  const settingsValid = options => options && surplusPresets.some(([key])=>key===options.preset) &&
    amount(options.personal) && options.personal<=10000 && amount(options.cap) && amount(options.free) &&
    amount(options.emergencyTarget) && boolean(options.pauseInvestment);
  if (!optional(data.reduceMotion,boolean) || !optional(data.surplus,settings=>typeof settings==='object' &&
    Object.entries(settings).every(([key,options])=>named(key,currencyOptions)&&settingsValid(options)))) return false;
  const bucket = value => optional(value,value=>Object.prototype.hasOwnProperty.call(surplusNames,value));

  const rulesValid = data.rules.every(item => itemValid(item) && category(item.category) && optional(item.dueDay,day) && optional(item.monthly,boolean) && optional(item.prorate,boolean) && optional(item.emoji,string) &&
    targetType(item.targetType) && optional(item.targetID,string) &&
    ['fixed','percent','weight','unused'].includes(item.mode) && amount(item.value) && (item.mode === 'fixed' || item.value <= 10000));
  const percentValid = currencyOptions.every(([currency]) =>
    sum(data.rules.filter(item => item.currency === currency && item.mode === 'percent').map(item => item.value)) <= 10000);
  const targetsValid = data.goals.every(item => itemValid(item) && amount(item.amount) && item.amount > 0 &&
    optionalDate(item.deadline) && optional(item.paused,boolean)) &&
    data.debts.every(item => itemValid(item) && amount(item.amount) && item.amount > 0 &&
      optional(item.paused,boolean) && optional(item.minimum,amount) && optional(item.rate,value=>amount(value) && value<=100000) && optional(item.dueDay,day));
  const lineValid = line => line && string(line.label) && string(line.id) && category(line.category) &&
    bucket(line.bucket) && optional(line.emoji,string) && optional(line.cycle,value=>typeof value==='string' && /^\d{4}-\d{2}$/.test(value)) &&
    optional(line.carried,amount) && optional(line.obligation,amount) && amount(line.reserved) && amount(line.requested) && optional(line.limit,amount) &&
    targetType(line.targetType) && optional(line.targetID,string);
  const entriesValid = data.entries.every(item => itemValid(item) && amount(item.amount) && item.amount > 0 &&
    Object.prototype.hasOwnProperty.call(typeLabels,item.type) && date(item.date) && category(item.category) &&
    optional(item.frequency,frequency) && optional(item.interest,value=>amount(value) && value<=item.amount) &&
    bucket(item.bucket) && optional(item.changes,changes=>Array.isArray(changes) && changes.length<=500 &&
      changes.every(change=>change && date(change.date) && string(change.reason) && amount(change.before) && amount(change.after))) &&
    optional(item.coordinated,boolean) && optional(item.coversPending,boolean) && optional(item.pendingSource,string) && optional(item.planKey,string) &&
    optional(item.funding,parts=>Array.isArray(parts)&&parts.length<=300&&parts.every(part=>part&&string(part.entryID)&&string(part.lineID)&&amount(part.amount)&&part.amount>0)&&
      (parts.length===0||['expense','debt'].includes(item.type)&&sum(parts.map(part=>part.amount))===item.amount)) &&
    optional(item.target,string) && optional(item.sourceEntry,string) && optional(item.ruleID,string) &&
    (Array.isArray(item.lines) && item.lines.length<=300 && item.lines.every(lineValid) && unique(item.lines) && remaining(item.amount,item.lines)>=0 ||
      !['income','extra'].includes(item.type) && item.lines===undefined));
  if (!(rulesValid && percentValid && targetsValid && entriesValid &&
      ['rules','entries','goals','debts'].every(set=>unique(data[set])))) return false;

  const goals = new Map(data.goals.map(item=>[item.id,{...item,total:0}]));
  const debts = new Map(data.debts.map(item=>[item.id,{...item,total:0}]));
  for (const entry of data.entries) {
    if (['goal','withdrawal','debt'].includes(entry.type)) {
      const target = (entry.type==='debt' ? debts : goals).get(entry.target);
      if (!target || target.currency!==entry.currency) return false;
      target.total += entry.type==='withdrawal' ? -entry.amount : entry.amount-(entry.interest??0);
    }
    for (const line of entry.lines ?? []) {
      if (line.targetType!=='goal') continue;
      const target = goals.get(line.targetID ?? line.id);
      if (!target || target.currency!==entry.currency) return false;
      target.total += line.reserved;
    }
  }
  if (!data.rules.every(rule=> !rule.targetType ||
    (rule.targetType==='goal'?goals:debts).get(rule.targetID)?.currency===rule.currency)) return false;
  if (!currencyOptions.every(([currency])=>Object.values(surplusTotals(data.entries,currency)).every(value=>value>=0))) return false;
  const linkedPaid=paidIndex(data.entries);
  const paymentsByID=new Map(data.entries.map(item=>[item.id,item]));
  for (const actual of data.entries) for (const part of actual.funding??[]) {
    const payment=paymentsByID.get(part.entryID);
    if (!payment || payment.currency!==actual.currency || !payment.lines?.some(line=>line.id===part.lineID)) return false;
  }
  for (const entry of data.entries) if (entry.type==='income'||entry.type==='extra') {
    if (sum(entry.lines.map(line=>Math.max(line.reserved,linkedPaid(entry.id,line.id))))>entry.amount &&
        (entry.coordinated || entry.changes?.length)) return false;
  }
  return [...goals.values()].every(item=>item.total>=0) &&
    [...debts.values()].every(item=>item.total<=item.amount);
}
function notify(message) {
  status.textContent = message;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { status.textContent = ''; }, 4300);
}
function transact(update) {
  if (unavailable) return 'El navegador no pudo cargar los datos guardados. Revisá el acceso al almacenamiento.';
  try {
    if (localStorage.getItem(KEY)!==storedProfile) return 'El perfil cambió en otra pestaña. Volvé a abrir MONI e intentá de nuevo.';
    const next = JSON.parse(JSON.stringify(state));
    update(next);
    if (!validProfile(next)) return 'Revisá los saldos y los movimientos relacionados antes de guardar este cambio.';
    const serialized=JSON.stringify(next);
    localStorage.setItem(KEY,serialized);
    storedProfile=serialized;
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
  return navigationPaths.has(key) ? key : 'inicio';
};
let lastVisualKey;
const seenCelebrations=new Set();
function presentVisuals(current) {
  const counters=[...main.querySelectorAll('[data-count]')];
  const key=JSON.stringify([current,state.currency,...counters.map(counter=>counter.dataset.count)]);
  if (lastVisualKey!==key) {
    for (const counter of counters) rollAmount(counter.querySelector('.numbers'),Number(counter.dataset.count),value=>money(value,counter.dataset.currency));
    revealLedger(main);
    lastVisualKey=key;
  }
  const banner=main.querySelector('[data-celebrate]');
  if (banner && !seenCelebrations.has(banner.dataset.celebrate)) {
    seenCelebrations.add(banner.dataset.celebrate);
    celebrate(banner);
  }
}
function render() {
  document.documentElement.dataset.theme = state.theme;
  document.documentElement.dataset.celebrations = state.celebrations;
  document.documentElement.style.fontSize=(state.fontSize??100)+'%';
  document.documentElement.dataset.motion = state.reduceMotion ? 'reduced' : 'full';
  const current = route();
  const inside = state.onboarded && current !== 'informacion';
  tabs.hidden = !inside;
  main.classList.toggle('outside', !inside);
  tabs.innerHTML = inside ? routes.map(([key, label]) =>
    `<a class="tab" href="#${key}" aria-label="${label}" ${key === current ? 'aria-current="page"' : ''}>${icon(icons[key])}<span>${key === 'movimientos' ? 'Movs.' : label}</span></a>`
  ).join('') : '';
  const views = { inicio: home, movimientos: movements, metas: goals, deudas: debts, explorar: explore,
    ajustes: settings, apariencia: appearances, ayuda: help, reportes: reports, informacion: landing };
  const view = current === 'informacion' ? landing : inside ? views[current] : onboarding;
  main.innerHTML = (unavailable ? '<p class="notice">MONI no pudo acceder al almacenamiento. Revisá los permisos del navegador para guardar cambios.</p>' : '') + view();
  drawMotion();
  presentVisuals(current);
}
window.addEventListener('hashchange', () => {
  render();
  main.focus({preventScroll:true});
  playMotion('route',main);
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
function onboarding() {
  if (setupStep === 0) return `<div class="stack welcome">
    ${brand()}
    <div class="welcome-mark" aria-hidden="true"><svg viewBox="0 0 104 80" aria-hidden="true">
      <circle cx="21" cy="45.5" r="14" fill="var(--warn)"/>
      <path d="M40 45.5h9c12 0 20-8.9 20-20.4V14m-20 31.5c13 0 17 19 29 19h17" fill="none" stroke="var(--accent)" stroke-width="8.5" stroke-linecap="round"/>
      <path d="M70 10h25.5a2.9 2.9 0 0 1 1.9 5l-7.5 7.1a3.5 3.5 0 0 1-2.3.9H70z" fill="var(--accent)"/>
      <path d="M25.7 40.7a6.3 6.3 0 1 0 0 9.6M21.6 36.7l-4.6 17.4m9-17.4-4.6 17.4" stroke="var(--paper)" stroke-width="2.2" fill="none" stroke-linecap="round"/>
    </svg></div>
    <h1>Dale un plan<br>a tu pago.</h1>
    <p class="muted">Contanos cómo recibís tu dinero. Armamos tu primer reparto.</p>
    ${action('Empezar','setup-next')}
    ${action('Ya tengo cuenta','access','subtle')}
    <a class="foot-link" href="#informacion">Conocé MONI</a>
  </div>`;
  const choose = (label,key,chosen) => `<button class="button ${chosen ? 'selected' : 'alt'}" type="button" data-action="setup-choice" data-id="${esc(key)}" aria-pressed="${chosen}">${esc(label)}</button>`;
  let contents;
  if (setupStep === 1) contents = `${heading('¿Cómo recibís tu dinero?')}
    ${field('Tu nombre (opcional)','setup-name',`maxlength="40" autocomplete="given-name" value="${esc(setup.name)}"`)}
    <div class="stack">${frequencyOptions.map(([key,label]) => choose(label,key,setup.frequency === key)).join('')}</div>
    <label class="field-box"><span>Moneda principal</span>${select('setup-currency',currencyOptions,setup.currency)}</label>`;
  if (setupStep === 2) contents = `${heading('¿Qué cubrís primero?')}
    ${setup.rules.map((rule,i) => `<div class="line">${tile(labelIcons[rule.category])}<span class="row-copy"><strong>${esc(rule.name)}</strong><small>${money(rule.value,rule.currency)}</small></span><b>${i+1}</b>${action('Quitar','setup-remove','subtle compact',`data-id="${rule.id}"`)}</div>`).join('')}
    ${action('Agregar gasto fijo','setup-rule','alt')}
    <p class="muted">Se cubren en el orden que definás.</p>`;
  if (setupStep === 3) contents = `${heading('¿Qué querés lograr?')}
    <div class="stack">${objectives.map(value => choose(value,value,setup.objective === value)).join('')}</div>`;
  if (setupStep === 4) contents = `${heading(setup.name ? `${setup.name}, tu plan está listo.` : 'Tu plan está listo.')}
    ${alertBox('Primero cubrimos tus compromisos.','positive')}
    <div class="line">${tile('inicio')}<span class="row-copy"><strong>${esc(setup.rules[0]?.name ?? 'Gastos fijos')}</strong><small>Tu primera prioridad</small></span></div>
    <div class="line">${tile('metas')}<span class="row-copy"><strong>${esc(setup.objective)}</strong><small>Tu meta inicial</small></span></div>
    <p class="muted">Con el monto que recibás, MONI calcula cuánto podés apartar.</p>`;
  return `<div class="stack setup"><div><button class="icon-button" type="button" data-action="setup-back" aria-label="Atrás">${icon(icons.back)}</button> <span class="pill">Paso ${setupStep} de 4</span></div>
  ${contents}${action(setupStep === 4 ? 'Registrar mi pago' : 'Continuar','setup-next')}</div>`;
}
function landing() {
  const lines = demoRules().map(rule => ({ id:rule.id, label:rule.name, category:rule.category, requested:rule.value, reserved:rule.value }));
  lines[4].reserved=1500000;
  return `<div class="stack landing">${brand()}
    <div class="landing-grid"><div class="stack"><h1>Recibís tu pago.<br>Ahora tiene un plan.</h1>
      <p class="muted">Priorizá tus gastos, reservá lo que realmente podés apartar y seguí cómo avanzás hacia tus metas.</p>
      <a class="button" href="#inicio">Abrir MONI</a></div>
      ${panel(`<h2>Ejemplo de distribución</h2>${cash('Pago',18000000,'CRC')}${meter(lines,18000000)}${allocationList(lines.filter((_,i) => i===0 || i===4),'CRC')}`)}</div>
    <div class="landing-features"><p>Planificá tu pago</p><p>Revisá tus deudas</p><p>Seguí tu avance</p></div>
    <a class="foot-link" href="https://github.com/alvaroporras2002-coder/MONI">Proyecto para iPhone</a>
  </div>`;
}
function accessForm() {
  openForm('Volvé a tu plan.', `
    ${brand()}
    <p class="muted">Acceso de demostración. El perfil se guarda en este navegador.</p>
    ${field('Tu nombre (opcional)','name','maxlength="40" autocomplete="given-name"')}
    <label><span>Método de acceso simulado</span>${select('method',[['email','Correo'],['apple','Apple'],['google','Google']],'email')}</label>
    ${action('Restaurar un respaldo','import','alt')}
  `, 'Continuar', data => {
    setup.name = data.get('name').trim();
    editor.close();
    setupStep = 1;
    render();
  });
}
function homeTitle() {
  return titles[state.frequency] ?? titles.biweekly;
}
function latestIncome(currency = state.currency, until = today()) {
  return [...state.entries].reverse().filter(item => item.type === 'income' && item.currency === currency && item.date<=until)
    .sort((a,b) => b.date.localeCompare(a.date))[0];
}
function paidFor(entryID,lineID) {
  return entryID ? paidAgainst(state.entries,entryID,lineID) : 0;
}
function allocationList(lines, currency, source = null) {
  if (!lines.length) return '<p class="muted">El ingreso quedó disponible para repartir.</p>';
  return `<div class="allocation-list">${lines.map(line => {
    const missed = Math.max(0,line.requested-Math.max(line.reserved,paidFor(source?.id,line.id)));
    const paid = paidFor(source?.id,line.id);
    const covered = line.bucket ? 'Del sobrante' : line.targetType && !line.mode ? 'Reservado' :
      line.mode === 'percent' || state.rules.find(rule => rule.id === line.id)?.mode === 'percent' ? 'Porcentaje · cubierto' : 'Fijo · cubierto';
    const label = paid >= Math.max(line.requested,line.reserved) && paid > 0 ? 'Pagado' :
      missed ? 'Faltan ' + shown(missed,currency) : paid > 0 ? 'Pago parcial' : line.reserved ? covered : 'Sin reserva';
    const details = `${line.emoji?`<span class="symbol" aria-hidden="true">${esc(line.emoji)}</span>`:tile(labelIcons[line.category],missed ? 'amber' : '')}<div class="row-copy"><strong>${esc(line.label)}</strong>
      <small class="${missed && label !== 'Pagado' ? 'warn' : ''}">${label}${line.carried ? ' · Incluye pendiente' : ''}</small></div><strong>${moneySpan(line.reserved,currency)}</strong>`;
    return source ? `<button class="allocation-row ${missed?'is-short':''}" data-category="${esc(line.category)}" type="button" data-action="expense-detail" data-id="${esc(source.id)}" data-rule="${esc(line.id)}">${details}</button>` :
      `<div class="allocation-row ${missed?'is-short':''}" data-category="${esc(line.category)}">${details}</div>`;
  }).join('')}</div>`;
}
function meter(lines, amount) {
  return `<div class="bar" aria-hidden="true">${lines.filter(line => line.reserved > 0).map(line =>
    `<span style="width:${line.reserved / amount * 100}%;background:${colors[line.category] ?? colors.Otro}"></span>`
  ).join('')}</div>`;
}
function home() {
  const currency = state.currency;
  const latest = latestIncome();
  const view = latest
    ? cash('Pago registrado',latest.amount,currency,`${dateLabel(latest.date)} · ${currency}`,meter(latest.lines,latest.amount))
    : panel(`<h2>Tu primer pago</h2><p class="muted">Registrá cuánto recibiste para ver el reparto según tus prioridades.</p>${action('Registrar pago','income')}`,'soft');
  const booked = latest ? sum(latest.lines.map(line=>line.reserved)) : 0;
  const paid = latest ? sum(latest.lines.map(line=>paidFor(latest.id,line.id))) : 0;
  const available = latest ? latest.amount-sum(latest.lines.map(line=>fundedLine(state.entries,latest,line))) : 0;
  const pending = latest?.lines.find(line=>line.requested>fundedLine(state.entries,latest,line));
  const allocation = latest
    ? `<section><h2>Reparto ${state.frequency === 'biweekly' ? 'de la quincena' : 'del pago'}</h2><div class="coord-metrics">
       ${listInfo('Apartado',shown(booked,currency),'wallet')}${listInfo('Pagado desde este ingreso',shown(paid,currency),'check')}
       </div>${allocationList(latest.lines,currency,latest)}
       ${action('Ajustar este reparto','adjust-plan','alt',`data-id="${esc(latest.id)}"`)}
       <div class="line balance-line"><small>Disponible para repartir</small><strong>${moneySpan(available,currency)}</strong></div></section>`
    : '';
  return `<div class="stack home-screen">
    <div class="title-row"><h1>${esc(homeTitle())}</h1>${settingIcon()}</div>
    ${view}${allocation}
    ${action('Planear próximos cobros','forecast','alt')}
    ${pending ? rowButton('Próximo paso',pending.label+' · Faltan '+shown(pending.requested-fundedLine(state.entries,latest,pending),currency),'bolt','expense-detail',latest.id,'amber',pending.id) : ''}
    <div class="actions">${action('Sobrante y ahorro','surplus-view','alt')}${action('Vencimientos','due-view','alt')}</div>
    ${latest ? action('Registrar pago','income') : ''}
    <div class="actions">${action('Ingreso extra','extra','alt')}${action('Registrar gasto','expense','alt')}</div>
    ${currencySwitch()}
    ${state.rules.some(rule => rule.currency === currency) ? '' : listLink('Gastos y prioridades','Agregá montos fijos o porcentajes','settings','#ajustes')}
    ${state.reminders && state.nextPay ? listLink('Próximo cobro',dateLabel(state.nextPay),'bell','#ajustes') : ''}
    ${listLink('Resumen y reportes','Revisá tus movimientos por período','chart','#reportes')}
    ${!state.entries.length && !state.rules.length ? action('Cargar el ejemplo de ₡180.000','sample','subtle') : ''}
  </div>`;
}
function expenseDetail(entryID, lineID) {
  const source = state.entries.find(item => item.id === entryID);
  const line = source?.lines?.find(item => item.id === lineID);
  if (!line) return;
  const rule = state.rules.find(item => item.id === lineID);
  if (line.bucket) return bucketDetail(line.bucket);
  if (line.targetType === 'goal') return targetDetail('goal',line.targetID??line.id);
  const paid = paidFor(source.id,line.id);
  const due = rule?.dueDay ? 'Día ' + rule.dueDay + ' de cada mes' : 'Sin fecha';
  openForm(line.label,`${cash('Monto reservado',line.reserved,source.currency)}
    ${line.cycle ? listInfo('Compromiso mensual','El pago puede usar reservas de varios ingresos de '+line.cycle,'clock') : ''}
    ${listInfo('Pago registrado',paid > 0 ? shown(paid,source.currency) : 'Todavía pendiente','check')}
    ${listInfo('Asignación', rule?.mode === 'percent' ? 'Porcentaje automático' : 'Monto fijo','settings')}
    ${listInfo('Vence',due,'bell')}
    ${action('Ajustar monto','adjust-plan','alt',`data-id="${esc(source.id)}" data-rule="${esc(line.id)}"`)}
    ${rule ? action('Editar gasto','rule','alt',`data-id="${esc(rule.id)}"`) : ''}`,
    'Registrar pago', () => {
      const prefill = { amount:availableReservation(state.entries,source,line), sourceEntry:source.id, ruleID:line.id };
      if (line.targetType==='debt') return transferForm('debt',line.targetID??line.id,false,null,prefill);
      entryForm('expense', {...prefill,name:line.label,currency:source.currency,category:line.category});
    });
}
function listInfo(title,detail,symbol) {
  return `<div class="list-row">${tile(symbol)}<span class="row-copy"><strong>${esc(title)}</strong><small>${esc(detail)}</small></span></div>`;
}
function selectedEntries(filter, currency = state.currency) {
  const range = filter.period === 'all' ? null : reportInterval(filter.date,filter.period);
  return [...state.entries].reverse().filter(entry => entry.currency === currency &&
    (!range || entry.date >= range.start && entry.date <= range.end) &&
    (!filter.type || filter.type === 'all' || entry.type === filter.type) &&
    (!filter.search || fold(`${entry.name} ${entry.category ?? ''} ${typeLabels[entry.type]}`).includes(fold(filter.search))))
    .sort((a,b) => b.date.localeCompare(a.date));
}
function historyRows() {
  const rows = selectedEntries(historyFilter);
  if (!rows.length) return panel('<p class="muted">Sin movimientos para esta búsqueda.</p>');
  let previous = '';
  return rows.map(entry => {
    const group = entry.date !== previous ? `<h3 class="day-title">${dateLabel(entry.date)}</h3>` : '';
    previous = entry.date;
    const incoming = entry.type === 'income' || entry.type === 'extra' || entry.type === 'withdrawal';
    const symbol = labelIcons[entry.category] || (entry.type === 'debt' ? 'deudas' : entry.type === 'goal' ? 'metas' : 'wallet');
    return group + `<button class="allocation-row" type="button" data-action="details" data-id="${esc(entry.id)}">${tile(symbol)}
      <span class="row-copy"><strong>${esc(entry.name)}</strong><small>${esc(typeLabels[entry.type])} · ${entry.currency}</small></span>
      <strong>${state.hideAmounts ? '' : incoming ? '+' : '−'}${moneySpan(entry.amount,entry.currency)}</strong></button>`;
  }).join('');
}
function movements() {
  return heading('Movimientos') + `<div class="stack">
    ${action('Registrar movimiento','new-movement')}
    ${field('Buscar','history-search',`type="search" value="${esc(historyFilter.search)}" placeholder="Alquiler, ingreso, gasto..."`)}
    <div class="form-grid">
      <label><span>Tipo</span>${select('history-type',[['all','Todos'],...selectors],historyFilter.type)}</label>
      <label><span>Período</span>${select('history-period',[['all','Todos'],...periods],historyFilter.period)}</label>
    </div>
    ${historyFilter.period !== 'all' ? field('Fecha del período','history-date',`type="date" value="${historyFilter.date}" required`) : ''}
    ${currencySwitch()}
    <div id="history-results">${historyRows()}</div>
    ${listLink('Resumen y reportes','Exportá datos en PDF o CSV','chart','#reportes')}
  </div>`;
}

function targets(type) {
  return (type === 'goal' ? state.goals : state.debts).map(item => {
    const direct = sum(state.entries.filter(entry => entry.target === item.id &&
      (entry.type === type || type === 'goal' && entry.type === 'withdrawal'))
      .map(entry => entry.type === 'withdrawal' ? -entry.amount : entry.amount - (entry.interest ?? 0)));
    const assigned = type === 'goal' ? sum(state.entries.flatMap(entry => entry.lines ?? [])
      .filter(line => line.targetType === 'goal' && (line.targetID ?? line.id) === item.id).map(line => line.reserved)) : 0;
    return { ...item, total: direct + assigned, remaining:Math.max(0,item.amount-direct-assigned) };
  });
}
function goalBar(value) {
  return `<div class="goal-progress"><div class="goal-track" role="progressbar" aria-label="Avance de la meta" aria-valuenow="${value}">
    <span style="width:${value}%"></span></div><strong>${value}%</strong></div>`;
}
function goals() {
  const items = targets('goal').filter(item => item.currency === state.currency);
  const principal = items[0];
  const progress = item => Math.min(100,Math.floor(100*item.total/item.amount));
  return heading('Tus metas') + `<div class="stack">
    ${principal ? `<button type="button" class="cash target-card" data-action="target-goal" data-id="${esc(principal.id)}">
      <h2>${esc(principal.name)}</h2><div class="total" ${state.hideAmounts?'':`data-count="${principal.total}" data-currency="${principal.currency}"`}>${moneySpan(principal.total,principal.currency)}</div>
      <small>de ${shown(principal.amount,principal.currency)}${principal.paused ? ' · En pausa' : ''}</small>
      ${goalBar(progress(principal))}</button>
      ${items.slice(1).map(item=>`<div class="goal-secondary">${rowButton(item.name,`${shown(item.total,item.currency)} de ${shown(item.amount,item.currency)}`,'metas','target-goal',item.id)}${goalBar(progress(item))}</div>`).join('')}` :
      panel('<p class="muted">Separá plata para lo que querés lograr.</p>')}
    ${action('Crear meta','new-goal')}
    ${state.celebrations && principal && progress(principal)>=50 ?
      `<div class="goal-celebration" data-celebrate="${esc(principal.id)}:${progress(principal)>=100?100:50}">${alertBox(progress(principal)>=100?'¡Meta alcanzada!':'¡Ya llegaste a la mitad de tu meta!','positive')}</div>`:''}
    ${currencySwitch()}
  </div>`;
}
function debts() {
  const items = targets('debt').filter(item => item.currency === state.currency);
  const total = sum(items.map(item => item.remaining));
  const minimum = sum(items.filter(item => item.remaining>0).map(item => item.minimum ?? 0));
  const active = items.find(item => item.remaining>0 && !item.paused);
  const badge = item => item.remaining === 0 ? 'Cubierta' : item.paused ? 'En pausa' : item.dueDay ? 'Próximo pago · día '+item.dueDay : 'Saldo pendiente';
  return heading('Tus deudas') + `<div class="stack">
    ${cash('Saldo registrado',total,state.currency,minimum ? 'Cuota mínima mensual · '+shown(minimum,state.currency) : '',`<span class="visual-orbit" aria-hidden="true">${icon(icons.deudas)}</span>`,'debt-hero')}
    ${items.map(item => rowButton(item.name,`${badge(item)} · ${shown(item.remaining,item.currency)}`,'deudas','target-debt',item.id)).join('')}
    ${active ? action('Simular aportes','simulate-debt','',`data-id="${esc(active.id)}"`) + action('Registrar abono','transfer-debt','alt',`data-id="${esc(active.id)}"`) : ''}
    ${active && active.rate == null ? alertBox('Agregá la tasa para estimar intereses.') : ''}
    ${action('Agregar deuda','new-debt',active ? 'alt' : '')}
    ${action('Comparar avalancha y bola de nieve','portfolio','alt')}
    ${currencySwitch()}
  </div>`;
}
function targetDetail(type, key) {
  const target = targets(type).find(item => item.id === key);
  if (!target) return;
  const isGoal = type === 'goal';
  const history = [...state.entries].reverse().filter(entry => entry.target === key || entry.lines?.some(line=>line.targetType === type && (line.targetID??line.id)===key));
  const milestone = target.deadline && target.remaining > 0 && isGoal ?
    `<p class="muted">Fecha objetivo · ${dateLabel(target.deadline)}</p>` : '';
  openForm(target.name,`
    ${cash(isGoal ? 'Monto reservado' : 'Principal pendiente',isGoal ? target.total : target.remaining,target.currency,
       isGoal ? 'de '+shown(target.amount,target.currency) : target.minimum ? 'Cuota mínima · '+shown(target.minimum,target.currency) : '')}
    ${isGoal ? `<progress max="${target.amount}" value="${Math.min(target.total,target.amount)}" aria-label="Progreso de la meta"></progress>` : ''}
    ${milestone}
    <div class="stack">
      ${target.remaining && !target.paused ? action(isGoal ? 'Registrar aporte' : 'Registrar abono','transfer-'+type,'',`data-id="${esc(key)}"`) : ''}
      ${isGoal && target.total>0 ? action('Registrar retiro','withdraw-goal','alt',`data-id="${esc(key)}"`) : ''}
      ${!isGoal && target.remaining ? action('Simular aportes','simulate-debt','alt',`data-id="${esc(key)}"`) : ''}
      ${action(isGoal ? 'Editar meta' : 'Editar deuda','edit-'+type,'alt',`data-id="${esc(key)}"`)}
      ${isGoal ? action(target.paused ? 'Reanudar meta' : 'Pausar meta','pause-goal','subtle',`data-id="${esc(key)}"`) : ''}
    </div>
    <h3>Historial</h3>
    ${history.length ? history.map(entry=> `<div class="line"><span>${esc(entry.name)}<small>${dateLabel(entry.date)}</small></span>
      <strong>${moneySpan(entry.target===key ? entry.amount : sum(entry.lines.filter(line=>(line.targetID??line.id)===key && line.targetType===type).map(line=>line.reserved)),target.currency)}</strong></div>`).join('') :
      '<p class="muted">Los movimientos asociados aparecerán aquí.</p>'}
  `,'Listo',()=>editor.close());
}
function compareDebt(key) {
  const target = targets('debt').find(item => item.id === key);
  if (!target) return;
  const maxExtra=Math.max(100,target.minimum??0);
  openForm('Simulá tus abonos', `
    ${cash('Saldo registrado',target.remaining,target.currency)}
    ${field('Cuota mínima','minimum',`inputmode="decimal" required value="${target.minimum ? formNumber(target.minimum) : ''}"`)}
    ${field('Aporte extra','extra','inputmode="decimal" placeholder="0"')}
    <label><span>Ajustar el aporte extra</span><input class="debt-slider" type="range" name="extraRange" min="0" max="${maxExtra}" step="1" value="0"></label>
    ${field('Tasa anual (%)','rate',`inputmode="decimal" required value="${target.rate == null ? '' : formNumber(target.rate)}"`)}
    <p class="muted">Usá la tasa anual de tu deuda. Los resultados son estimaciones y no incluyen comisiones.</p>
    <div id="debt-results" class="stack" aria-live="polite"></div>
  `, 'Comparar escenarios',data=>{
    const minimum=parseAmount(data.get('minimum'));
    const extra=parseAmount(data.get('extra') || '0');
    const rate=parseAmount(data.get('rate'));
    if (!minimum || extra === null || rate === null || rate > 100000) return dialogueError('Revisá la cuota, el aporte y la tasa anual.');
    const desc = estimate => !estimate ? 'La cuota no cubre el interés o supera el plazo de simulación.' :
      `${estimate.months} ${estimate.months === 1 ? 'mes' : 'meses'} · Interés ${shown(estimate.interest,target.currency)}`;
    $('#debt-results').innerHTML=listInfo('Plan actual',desc(estimateDebt(target.remaining,rate,minimum)),'clock') +
       listInfo('Plan con extra',desc(estimateDebt(target.remaining,rate,minimum+extra)),'chart');
  });
  const form=editor.querySelector('form');
  form.elements.extraRange.addEventListener('input',event=>{
    form.elements.extra.value=formNumber(Number(event.target.value));
  });
  form.elements.extraRange.addEventListener('change',()=>form.requestSubmit());
  form.elements.extra.addEventListener('input',event=>{
    const amount=parseAmount(event.target.value);
    if (amount!==null) form.elements.extraRange.value=String(Math.min(amount,maxExtra));
  });
}
function guideCard(title,detail,art,key,target='') {
  return `<button type="button" class="guide-card" data-action="${key}" data-id="${target}">
    <span class="guide-art" aria-hidden="true"><img src="./web/guide-${art}.jpg" alt="" loading="lazy"></span>
    <strong>${esc(title)}</strong><small>${esc(detail)}</small>
  </button>`;
}
function explore() {
  const entry = latestIncome();
  const missed = entry?.lines.find(line => line.requested > line.reserved &&
    paidFor(entry.id,line.id) < line.requested);
  return heading('Explorar') + `<div class="stack">
    <div class="actions"><a class="pill" href="#consejos" data-action="scroll-guide" data-id="consejos">Consejos</a><a class="pill secondary" href="#inversion" data-action="scroll-guide" data-id="inversion">Inversión</a></div>
    <div id="consejos">${missed ? rowButton('Tu próximo paso',`${missed.label} sin cubrir · ${shown(missed.requested-missed.reserved,entry.currency)}`,'bolt','expense-detail',entry.id,'amber',missed.id) :
      listInfo('Tu próximo paso','Revisá tus avances para el próximo cobro','bolt')}</div>
    <h2 id="inversion">Antes de invertir</h2>
    <div class="guide-grid">
    ${guideCard('Invertir en Costa Rica','Qué comparar antes de empezar','ahorro','guide','cr')}
    ${guideCard('Invertir en el exterior','Moneda, costos y riesgos','guias','guide','ext')}
    ${guideCard('Simular aportes','Compará montos y plazos','aportes','investment-simulation')}
    </div>
    ${listLink('Resumen y reportes','Ingresos, gastos y avances','chart','#reportes')}
    ${listLink('Ayuda','Encontrá respuestas','explorar','#ayuda')}
    <a class="foot-link" href="#informacion">Acerca de MONI</a>
  </div>`;
}
function guide(region) {
  openForm('Antes de invertir', `
    <div class="actions"><span class="pill"> ${region === 'cr' ? 'Costa Rica' : 'Exterior'}</span></div>
    ${listInfo('Riesgo','¿Cuánto puede variar el valor?','warn')}
    ${listInfo('Liquidez','¿Cuándo podés retirar?','clock')}
    ${listInfo('Costos','Comisiones y cambio de moneda','wallet')}
    <a class="button alt" href="${region === 'cr' ? 'https://serviciosexternos.sugeval.fi.cr/RNVIWeb/' : 'https://www.investor.gov/introduction-investing/investing-basics/investment-products'}">${region === 'cr' ? 'Consultar SUGEVAL' : 'Consultar Investor.gov'}</a>
  `,'Abrir simulador',investmentSimulation);
}
function investmentSimulation() {
  const currency=state.currency;
  openForm('Simulá aportes', `
    ${field('Capital inicial','initial','inputmode="decimal" value="0" required')}
    ${field('Aporte mensual','deposit','inputmode="decimal" value="0" required')}
    <label><span>Escenario de referencia</span>${select('projection',[['custom','Ingresar mi tasa'],['conservative','Ejemplo conservador'],['balanced','Ejemplo equilibrado'],['growth','Ejemplo de crecimiento']],'custom')}</label>
    ${field('Plazo (meses)','months','type="number" min="1" max="600" value="24" required')}
    ${field('Rendimiento anual estimado (%)','rate','inputmode="decimal" value="0" required')}
    <p class="muted">La proyección utiliza una tasa constante y aportes al final de cada mes.</p>
    <div id="investment-result" class="stack" aria-live="polite"></div>
  `,'Comparar supuestos',data=>{
    const deposit=parseAmount(data.get('deposit'));
    const initial=parseAmount(data.get('initial'));
    const rate={conservative:500,balanced:800,growth:1100}[data.get('projection')]??parseAmount(data.get('rate'));
    const months=Number(data.get('months'));
    if (deposit===null || initial===null || !(deposit||initial) || rate === null || rate > 10000 || !Number.isInteger(months) || months < 1 || months > 600) {
      return dialogueError('Revisá el monto, el plazo y el rendimiento anual.');
    }
    const monthlyRate=rate/120000;
    const future=monthlyRate ? initial*(1+monthlyRate)**months+deposit*Math.expm1(months*Math.log1p(monthlyRate))/monthlyRate : initial+deposit*months;
    if (!Number.isSafeInteger(Math.round(future))) return dialogueError('El escenario supera el rango de la simulación.');
    $('#investment-result').innerHTML=listInfo('Aportes acumulados',shown(initial+deposit*months,currency),'wallet')+
      listInfo('Proyección con rendimiento',shown(Math.round(future),currency),'chart');
  });
}
function reports() {
  const rows = selectedEntries(reportFilter);
  const totals = reportTotals(rows);
  const range = reportInterval(reportFilter.date,reportFilter.period);
  const previous = reportTotals(selectedEntries({...reportFilter,date:range.before}));
  const categoriesUsed = [...totals.categories.entries()].sort((a,b)=>b[1]-a[1]);
  const line = (label,value) => `<div class="line"><span>${label}</span><strong>${moneySpan(value,state.currency)}</strong></div>`;
  return subHeading('Resumen del '+({'week':'período','half':'período','month':'mes'}[reportFilter.period]),'explorar')+`<div class="stack">
    ${panel(`${cash('Ahorro acumulado',totals.savings,state.currency,`${dateLabel(range.start)} – ${dateLabel(range.end)}`)}
      ${line('Ingresos',totals.income)}${line('Gastos y abonos',totals.spending)}${line('Monto reservado',totals.reserved)}
      ${line('Ahorro en el período anterior',previous.savings)}
      ${listInfo('Movimientos incluidos',String(rows.length),'movimientos')}`)}
    ${categoriesUsed.length ? panel('<h2>Gastos por categoría</h2>'+categoriesUsed.map(([name,amount])=>
      `<div>${line(esc(name),amount)}<progress value="${amount}" max="${totals.spending}" aria-label="${esc(name)}"></progress></div>`).join('')) : ''}
    <div class="form-grid"><label><span>Período</span>${select('report-period',periods,reportFilter.period)}</label>
    ${field('Fecha','report-date',`type="date" value="${reportFilter.date}" required`)}</div>
    ${currencySwitch()}
    ${action('Revisar cierre del período','period-close','alt')}
    ${action('Exportar resumen PDF','pdf')}${action('Exportar movimientos CSV','export-report','alt')}
  </div>`;
}
const answers = [
  ['¿Qué significa cubierto?','Reservado significa que apartaste el dinero. Pagado indica que ya registraste la salida real.','check'],
  ['¿Cómo cambio mis prioridades?','Desde Configuración abrí Gastos y prioridades. Usá las flechas para ordenar los destinos.','settings'],
  ['¿Puedo registrar en dólares?','Sí. Los saldos de CRC y USD se muestran por separado.','wallet'],
  ['¿Cómo hago un respaldo?','En Configuración abrí Datos para exportar o importar los registros de este dispositivo.','chart']
];
function help() {
  return subHeading('Ayuda','ajustes')+`<div class="stack">
    ${field('Buscar','help-search',`type="search" placeholder="¿Qué querés resolver?" value="${esc(helpSearch)}"`)}
    <div id="help-results">${helpRows()}</div>
    ${action('Preparar consulta de soporte','support','alt')}
  </div>`;
}
function helpRows() {
  const found=answers.filter(([title,body]) => fold(title+' '+body).includes(fold(helpSearch)));
  return found.map(([title,body,symbol])=>listInfo(title,body,symbol)).join('') || '<p class="muted">Probá otra palabra.</p>';
}
function settings() {
  return subHeading('Configuración','inicio')+`<div class="stack settings-list">
    ${rowButton('Monedas',state.currency+' · frecuencia y perfil','wallet','preferences')}
    ${rowButton('Conversión de moneda','Tipo de cambio editable','wallet','conversion')}
    ${rowButton('Calendario de cobros','Semanal, quincenal o mensual','clock','schedule')}
    ${rowButton('Prioridades','Orden y porcentajes','settings','rules')}
    ${rowButton('Recordatorios',state.reminders ? 'Cobros y vencimientos' : 'Desactivados','bell','reminders')}
    ${listLink('Apariencia',themes.find(([key])=>key===state.theme)?.[1] || 'Según el sistema','moon','#apariencia')}
    ${rowButton('Privacidad','Ocultar saldos','lock','privacy')}
    ${rowButton('Accesibilidad','Movimiento y vibración','chart','accessibility')}
    ${rowButton('Reglas del sobrante','Gastos personales, Emergencias e Inversión','wallet','surplus-settings')}
    ${rowButton('Datos','Respaldo y exportación','wallet','data')}
    ${rowButton('Modo de reparto',state.allocationMode === 'automatic' ? 'Aplicar al registrar' : 'Confirmar antes de aplicar','check','allocation-mode')}
    ${listLink('Ayuda','Guías y soporte','explorar','#ayuda')}
  </div>`;
}
function appearances() {
  return subHeading('Apariencia','ajustes')+`<div class="stack"><p class="muted">Elegí cómo querés ver MONI.</p>
    ${themes.map(([key,label])=>`<button type="button" class="list-row" data-action="theme-choice" data-id="${key}" aria-pressed="${key===state.theme}">
      ${tile(key==='dark'?'moon':key==='light'?'explorar':'settings')}<span class="row-copy"><strong>${label}</strong><small>${key==='system'?'Usa el tema de tu dispositivo':key==='dark'?'Fondo azul noche':'Fondo blanco frío'}</small></span>
      ${key===state.theme ? icon(icons.check) : ''}</button>`).join('')}
    ${alertBox('Podés cambiarlo cuando querás.','positive')}</div>`;
}
function priorities() {
  const rules=state.rules.filter(rule=> rule.currency===state.currency);
  openForm('Gastos y prioridades',`
    <p class="muted">Primero se reservan los montos fijos. Los porcentajes se aplican al remanente.</p>
    ${currencySwitch()}
    ${rules.map((rule,index)=>`<div class="line"><div><strong>${esc(rule.name)}</strong><small>${rule.mode==='fixed' ? shown(rule.value,rule.currency)+(rule.monthly?' por mes':' por pago') : rule.mode==='weight'?'Peso '+formNumber(rule.value):rule.mode==='unused'?'En desuso':formNumber(rule.value)+' % del remanente'}</small></div><div class="rule-actions">
      ${action('↑','up','subtle compact',`data-id="${esc(rule.id)}" aria-label="Subir prioridad de ${esc(rule.name)}" ${index===0 ? 'disabled' : ''}`)}
      ${action('↓','down','subtle compact',`data-id="${esc(rule.id)}" aria-label="Bajar prioridad de ${esc(rule.name)}" ${index===rules.length-1 ? 'disabled' : ''}`)}
      ${action('Editar','rule','subtle compact',`data-id="${esc(rule.id)}"`)}
    </div></div>`).join('')}
    ${action('Agregar destino','rule','alt')}
  `,'Listo',()=>editor.close());
}

function openForm(title, contents, submit, onSubmit) {
  editor.innerHTML = `<div class="dialog-top"><h2 id="dialog-title">${esc(title)}</h2>
    ${action('Cerrar','close','subtle compact')}</div>
    <form class="stack">${contents}<p class="notice warning" role="alert" data-error hidden></p>
      <button class="button" type="submit">${esc(submit)}</button>
    </form>`;
  editor.scrollTop = 0;
  editor.querySelector('form').addEventListener('submit', event => {
    event.preventDefault();
    dialogueError('');
    onSubmit(new FormData(event.currentTarget), event.currentTarget);
  });
  if (!editor.open) editor.showModal();
  playMotion(title === 'Confirmá el ajuste' ? 'compare' : title === 'Próximos vencimientos' ? 'due' : 'sheet');
}
function dialogueError(message) {
  const output = editor.querySelector('[data-error]');
  if (!editor.open || !output) { if (message) notify(message); return; }
  output.textContent = message;
  output.hidden = !message;
}
function entryForm(type, prefill = {}, existing = null) {
  const source = existing || prefill;
  const quick = !existing && !source.sourceEntry;
  if (existing && ['goal','withdrawal','debt'].includes(type)) return transferForm(type==='debt'?'debt':'goal',existing.target,type==='withdrawal',existing);
  const label = existing ? 'Editar movimiento' : type === 'income' ? 'Registrar pago' :
    type === 'extra' ? 'Registrar extra' : source.sourceEntry ? 'Registrar pago' : 'Registrar gasto';
  const forward = type === 'income' ? 'Ver distribución' : type === 'extra' ? 'Comparar estrategias' : 'Guardar';
  const fixedCurrency = Boolean(existing || source.sourceEntry);
  openForm(label,`
    ${field(type === 'expense' ? 'Monto del gasto' : 'Monto recibido','amount',`inputmode="decimal" required placeholder="0,00" value="${source.amount ? formNumber(source.amount) : ''}"`)}
    ${type==='expense' ? `<label class="field-box"><span>Categoría</span>${select('category',categories.map(x=>[x,x]),source.category??'Otro')}</label>` : ''}
    ${quick?'<details class="coord-details"><summary>Más detalles</summary>':''}
    <label class="field-box"><span>Moneda</span>${fixedCurrency ? `<strong>${source.currency}</strong>` : select('currency',currencyOptions,source.currency ?? state.currency)}</label>
    ${field(type === 'expense' ? 'Concepto' : 'Origen','name',`type="text" maxlength="100" value="${esc(source.name || '')}" placeholder="${type === 'income' ? 'Pago principal' : type === 'extra' ? 'Trabajo adicional' : 'Concepto'}"`)}
    ${field('Fecha','date',`type="date" value="${source.date ?? today()}" max="${today()}" required`)}
    ${type === 'income' ? `<label class="field-box"><span>Período</span>${select('frequency',frequencyOptions,source.frequency ?? state.frequency)}</label>` : ''}
    ${quick?'</details>':''}
    ${type !== 'expense' ? '<p class="muted">Podés editar el plan antes de confirmarlo.</p>' : ''}
  `, forward, data => {
    const amount = parseAmount(data.get('amount'));
    if (!amount) return dialogueError('Ingresá un monto mayor a ₡0.');
    const entry = { ...source, id:existing?.id ?? id(), type,
      name:data.get('name').trim() || typeLabels[type], amount,
      currency:fixedCurrency ? source.currency : data.get('currency'), date:data.get('date'),
      category:data.get('category') || source.category || 'Otro', frequency:data.get('frequency') ?? source.frequency,
      lines:existing?.lines ?? [] };
    if (type === 'expense' || type === 'debt' || type === 'goal' || type === 'withdrawal') return saveEntry(entry,existing);
    if (existing) return review(entry,entry.lines,existing);
    if (type === 'income') {
      entry.coordinated=true;
      const base=coordinatedBudget(entry,rulesForPayment(entry),state.entries,state.schedule);
      const lines=splitSurplus(entry,base,state.entries,surplusOptions(entry.currency));
      if (state.allocationMode === 'automatic' && !lines.some(line=>line.requested>line.reserved)) return saveEntry({...entry,lines},null);
      return review(entry,lines,null);
    }
    extraPicker(entry);
  });
  if (quick) playMotion('quick');
}
function rulesForPayment(entry) {
  const rules=activeRules(entry.currency);
  if (state.debtQuotas) {
    for (const debt of targets('debt').filter(item=>item.currency===entry.currency && !item.paused && item.minimum>0 && item.remaining>0)) {
      if (state.rules.some(rule=>rule.targetType==='debt'&&rule.targetID===debt.id)) continue;
      rules.push({id:'moni-monthly-debt:'+debt.id,name:debt.name,currency:entry.currency,category:'Deuda',
        mode:'fixed',value:debt.minimum,targetType:'debt',targetID:debt.id,monthly:true,prorate:true});
    }
  }
  const threshold=entry.currency==='USD'?80000:40000000;
  const parts=entry.frequency==='weekly'?4:entry.frequency==='monthly'?1:2;
  if (!state.lowIncome || entry.amount>=threshold/parts) return rules;
  return rules.map(rule=>rule.mode==='weight' && rule.category==='Personal'?
    {...rule,value:Math.max(1,Math.round(rule.value*.3))}:rule);
}
function activeRules(currency) {
  const open = new Set([...targets('goal'),...targets('debt')]
    .filter(item=>item.currency===currency && !item.paused && item.remaining>0).map(item=>item.id));
  return state.rules.filter(rule=>rule.mode!=='unused' && rule.currency===currency && (!rule.targetType || open.has(rule.targetID)));
}
function targetCandidates(currency) {
  const first = type => {
    const items=targets(type).filter(item=>item.currency===currency && !item.paused && item.remaining>0);
    const priorityID=activeRules(currency).find(rule=>rule.targetType===type)?.targetID;
    return items.find(item=>item.id===priorityID) ?? items[0];
  };
  return {goal:first('goal'),debt:first('debt')};
}
function extraPicker(entry, strategy = 'split', debtShare = 6250) {
  const {goal,debt}=targetCandidates(entry.currency);
  const fromBudget=[['smart','Inteligente · cubrir faltantes primero'],['wealth','Patrimonio · 70/30'],['paydown','Priorizar deuda · 75/25']];
  const latest=latestIncome(entry.currency,entry.date);
  const prior=latest?state.entries.filter(item=>item.pendingSource===latest.id).flatMap(item=>item.lines??[]):[];
  const pending=latest?(latest.lines??[]).map(line=>({...line,requested:Math.max(0,line.requested-fundedLine(state.entries,latest,line)-
    sum(prior.filter(item=>item.id===line.id).map(item=>item.reserved)))})).filter(line=>line.requested>0):[];
  const planFor=(key,share)=>{
    if (!fromBudget.some(([option])=>option===key)) return distributeExtra(entry.amount,key,debt,goal,share);
    const plan=supplementalPlan(entry.amount,key,debt,pending);
    const used=new Set(plan.covered.map(line=>line.id));
    const targetID='moni-extra-debt';
    const lines=plan.debtAmount&&!used.has(targetID)?[...plan.covered,{id:targetID,label:debt.name,
      category:'Deuda',targetType:'debt',targetID:debt.id,requested:0,reserved:plan.debtAmount}]:plan.covered;
    const saving=splitSurplus({...entry,amount:plan.saving},[],state.entries,
      {...surplusOptions(entry.currency),free:0,personal:0});
    const personal=saving.find(line=>line.bucket==='personal')??{id:'moni-surplus-personal',label:'Gastos personales',category:'Personal',bucket:'personal',requested:0};
    return [...lines,...saving.filter(line=>line.bucket!=='personal'),{...personal,reserved:plan.personal}].filter(line=>line.reserved>0);
  };
  openForm('Tu ingreso extra', `
    ${cash('Monto para repartir',entry.amount,entry.currency)}
    ${action('Conectar al borrador del período','connect-extra','alt')}
    ${[...extraChoices,...fromBudget].map(([key,label])=>{
      const lines = planFor(key,debtShare);
      const text = lines.map(line=>shown(line.reserved,entry.currency)+' a '+line.label).join(' · ') || 'Sin destino en esta moneda.';
      return `<label class="strategy ${key===strategy ? 'selected' : ''}"><input type="radio" name="strategy" value="${key}" ${key===strategy ? 'checked' : ''}>
        <span class="row-copy"><strong>${label}</strong><small>${esc(text)}</small></span>${key===strategy ? icon(icons.check) : ''}</label>`;
    }).join('')}
    ${strategy==='split' && goal && debt ? field('Porcentaje para deuda','debt-share',`value="${formNumber(debtShare)}" inputmode="decimal" required`) : ''}
  `, 'Revisar y confirmar', data=>{
    const share=parseAmount(data.get('debt-share') ?? formNumber(debtShare));
    if (share === null || share > 10000) return dialogueError('Ingresá un porcentaje entre 0 y 100.');
    const chosen=data.get('strategy');
    review({...entry,coversPending:chosen==='smart',pendingSource:chosen==='smart'?latest?.id:undefined},planFor(chosen,share),null);
  });
  editor.querySelector('[data-action="connect-extra"]')?.addEventListener('click',()=>{
    if (entry.currency!==state.currency) {
      const error=transact(next=>{next.currency=entry.currency;});
      if (error) return dialogueError(error);
      render();
    }
    forecastForm(entry.date,entry.amount);
  });
  editor.querySelectorAll('[name="strategy"]').forEach(input=>input.addEventListener('change',()=>{
    const share=parseAmount(editor.querySelector('[name="debt-share"]')?.value ?? formNumber(debtShare));
    extraPicker(entry,input.value,share===null || share>10000 ? debtShare : share);
    editor.querySelector('[name="strategy"]:checked')?.focus();
    playMotion('extra');
  }));
}
function review(entry, candidates, existing = null, editing = false) {
  const lines=candidates.map(line=>({...line}));
  const shortfall=lines.filter(line=>line.requested>line.reserved);
  const newDestinations=activeRules(entry.currency).filter(rule=>!lines.some(line=>line.id===rule.id));
  openForm(entry.type==='extra' ? 'Confirmá el extra' : 'Revisá el reparto',`
    ${cash(entry.type==='extra' ? 'Monto recibido' : 'Tu pago',entry.amount,entry.currency)}
    ${entry.coordinated && lines.some(line=>line.bucket) && !editing ? `<details class="coord-details"><summary>¿Por qué este reparto?</summary>
    <p>Después de tus prioridades y del monto libre que configuraste, repartimos entre Gastos personales y Ahorro. Emergencias se ajusta según tu meta y tu saldo. Tu propuesta se puede cambiar antes de guardar.</p>
    <div class="actions">${surplusPresets.map(([key,label])=>`<button type="button" class="button alt" data-preset="${key}">${label}</button>`).join('')}</div></details>` : ''}
    ${editing ? lines.map((line,index)=>`<div class="line">
      <label for="allocation-${index}"><strong>${esc(line.label)}</strong><small>${line.requested>line.reserved ? 'Faltan '+shown(line.requested-line.reserved,entry.currency) : 'Monto para reservar'}</small></label>
      <input class="allocation-input" aria-label="Monto para ${esc(line.label)}" id="allocation-${index}" name="allocation-${index}" inputmode="decimal" value="${formNumber(line.reserved)}" required></div>`).join('') : allocationList(lines,entry.currency)}
    ${editing && newDestinations.length ? `<label class="field-box"><span>Agregar destino</span>${select('add-destination',[['','Seleccioná un destino'],...newDestinations.map(rule=>[rule.id,rule.name])],'')}</label>` : ''}
    <div class="line"><small>Disponible para repartir</small><strong id="remainder">${moneySpan(remaining(entry.amount,lines),entry.currency)}</strong></div>
    ${shortfall.length ? alertBox(`${shortfall[0].label} sigue pendiente por ${shown(shortfall[0].requested-shortfall[0].reserved,entry.currency)}.`) : ''}
    ${editing ? '' : '<button class="button subtle" type="button" data-edit-plan>Editar montos</button>'}
  `,entry.type==='extra' ? 'Confirmar el reparto' : 'Confirmar reparto',data=>{
    const updated=editing ? editLines(data) : lines;
    if (!updated || remaining(entry.amount,updated)<0) return dialogueError('El reparto no puede superar el ingreso.');
    if (updated.some(line=>line.targetType && line.limit!==undefined && line.reserved>line.limit)) return dialogueError('El monto supera el saldo pendiente del destino.');
    saveEntry({...entry,lines:updated},existing);
  });
  function editLines(data) {
    const edited=lines.map((line,index)=>({...line,reserved:parseAmount(data.get(`allocation-${index}`))}));
    return edited.some(line=>line.reserved===null) ? null : edited;
  }
  const form=editor.querySelector('form');
  form.querySelectorAll('[data-preset]').forEach(button=>button.addEventListener('click',()=>{
    review(entry,splitSurplus(entry,lines,state.entries,{...surplusOptions(entry.currency),preset:button.dataset.preset}),existing);
    editor.querySelector('details')?.setAttribute('open','');
    playMotion('preset');
  }));
  form.querySelector('[data-edit-plan]')?.addEventListener('click',()=>review(entry,lines,existing,true));
  if (editing) {
    form.addEventListener('input',()=>{
      const edited=editLines(new FormData(form));
      $('#remainder').textContent=edited ? shown(remaining(entry.amount,edited),entry.currency) : '—';
    });
    form.elements['add-destination']?.addEventListener('change',event=>{
      const rule=newDestinations.find(rule=>rule.id===event.target.value);
      const edited=editLines(new FormData(form));
      if (!rule) return;
      if (!edited) { event.target.value=''; return dialogueError('Revisá los montos antes de agregar un destino.'); }
      review(entry,[...edited,{id:rule.id,label:rule.name,category:rule.category,mode:rule.mode,targetID:rule.targetID,targetType:rule.targetType,requested:0,reserved:0}],existing,true);
    });
  }
}
function saveEntry(entry, existing = null) {
  if (entry.planKey && state.entries.some(item=>item.planKey===entry.planKey&&item.id!==entry.id)) {
    return dialogueError('Este borrador ya se confirmó como cobro.');
  }
  if (entry.sourceEntry && ['expense','debt'].includes(entry.type)) {
    const sources=sourcesForPayment(entry,state.entries);
    if (!sources) return dialogueError('El pago supera las reservas y el dinero libre que podés usar en este compromiso.');
    entry={...entry,funding:sources};
  }
  const error=transact(next=>{
    if (existing) {
      if (!next.entries.some(item=>item.id===existing.id)) throw new Error('El movimiento ya no existe.');
      next.entries=next.entries.map(item=>item.id===existing.id ? entry : item);
    } else next.entries.push(entry);
    if (entry.type==='income' && entry.frequency) next.frequency=entry.frequency;
  });
  if (error) return dialogueError(error);
  render();
  if (entry.type!=='income' && entry.type!=='extra') {
    editor.close();
    return notify('Movimiento guardado.');
  }
  const covered=entry.lines.find(line=>line.category==='Vivienda' && line.requested>0 && line.reserved>=line.requested);
  const pending=entry.lines.find(line=>line.requested>line.reserved);
  const title=covered && state.celebrations ? (fold(covered.label).includes('alquiler')?'¡Alquiler cubierto!':'¡Prioridad cubierta!') : 'Reparto confirmado';
  openForm(title, `
    <div class="confirmation-mark" aria-hidden="true"><span>${icon(icons.check)}</span></div>
    <p>${covered ? 'Reservaste '+shown(covered.reserved,entry.currency)+' para '+esc(covered.label)+'.' : 'El reparto ya quedó en tus movimientos.'}</p>
    ${listInfo('Disponible',shown(remaining(entry.amount,entry.lines),entry.currency),'wallet')}
    ${pending ? alertBox('Próximo paso · Faltan '+shown(pending.requested-pending.reserved,entry.currency)+' para '+pending.label+'.') : ''}
  `,'Ir a Inicio',()=>{editor.close();location.hash='inicio';render();});
  if (state.celebrations) playMotion('milestone',editor.querySelector('.confirmation-mark'));
  if (state.haptics && typeof navigator.vibrate === 'function') navigator.vibrate(12);
}
function ruleForm(rule, onboarding = false) {
  const dataSet=onboarding ? setup : state;
  const linked=['goal','debt'].flatMap(type=>targets(type)
    .filter(item=>item.currency===dataSet.currency)
    .map(item=>[type+':'+item.id,(type==='goal'?'Meta · ':'Deuda · ')+item.name]));
  openForm(rule ? 'Editar destino' : 'Agregar destino',`
    ${field('Nombre','name',`required maxlength="100" value="${esc(rule?.name ?? '')}"`)}
    ${field('Emoji del sobre (opcional)','emoji',`maxlength="8" value="${esc(rule?.emoji??'')}"`)}
    <label class="field-box"><span>Categoría</span>${select('category',categories.map(x=>[x,x]),rule?.category ?? 'Vivienda')}</label>
    ${onboarding ? '' : `<label class="field-box"><span>Asignación</span>${select('mode',[['fixed','Monto fijo'],['percent','Porcentaje automático'],['weight','Peso relativo'],['unused','En desuso']],rule?.mode ?? 'fixed')}</label>`}
    ${field(onboarding ? 'Monto fijo' : 'Monto, porcentaje o peso','value',`required inputmode="decimal" value="${rule ? formNumber(rule.value) : ''}"`)}
    ${!onboarding && linked.length ? `<label><span>Vincular con una meta o deuda</span>${select('target',[['','Sin vínculo'],...linked],rule?.targetType ? rule.targetType+':'+rule.targetID : '')}</label>` : ''}
    ${toggle('Dividir el fijo mensual entre los cobros del calendario','prorate',rule?.prorate)}
    ${toggle('Completar este monto una vez por mes', 'monthly', rule?.monthly)}
    ${field('Día de vencimiento (opcional)','dueDay',`type="number" min="1" max="31" value="${rule?.dueDay ?? ''}"`)}
    <p class="muted">Moneda del destino · ${dataSet.currency}</p>
    ${rule ? action('Eliminar destino','delete-rule','subtle',`data-id="${esc(rule.id)}"`) : ''}
  `,'Guardar destino',data=>{
    const value=parseAmount(data.get('value'));
    const name=data.get('name').trim();
    const mode=data.get('mode') ?? 'fixed';
    if ((mode!=='unused'&&!value) || !name) return dialogueError('Ingresá un nombre y un monto o porcentaje mayor a cero.');
    const others=dataSet.rules.filter(item=>item.id!==rule?.id && item.mode==='percent' && item.currency===dataSet.currency);
    if (mode==='weight' && value>10000) return dialogueError('Ingresá un peso de hasta 100.');
    if (mode==='percent' && value+sum(others.map(item=>item.value))>10000) return dialogueError('Los porcentajes de esta moneda pueden sumar hasta 100 %.');
    const link=data.get('target');
    const targetType=link ? link.slice(0,4) : undefined;
    const targetID=link ? link.slice(5) : undefined;
    const updated={targetType,targetID,emoji:data.get('emoji').trim().slice(0,8),prorate:mode==='fixed'&&data.has('prorate'),monthly:mode==='fixed'&&(data.has('monthly')||data.has('prorate')),id:rule?.id ?? id(),name,value:mode==='unused'?(value??0):value,mode,category:data.get('category'),currency:dataSet.currency,dueDay:Number(data.get('dueDay'))||null};
    if (onboarding) {
      setup.rules.push(updated);
      editor.close();
      return render();
    }
    if (finish(next=>{
      if (rule) next.rules=next.rules.map(item=>item.id===rule.id ? updated : item);
      else next.rules.push(updated);
    },'Destino guardado.')) priorities();
  });
}
function targetForm(type, existing) {
  const goal=type==='goal';
  const label=existing ? (goal ? 'Editar meta' : 'Editar deuda') : (goal ? 'Nueva meta' : 'Nueva deuda');
  openForm(label,`
    ${field('Nombre','name',`required maxlength="100" value="${esc(existing?.name||'')}"`)}
    ${field(goal ? 'Monto objetivo' : 'Saldo registrado','amount',`inputmode="decimal" required value="${existing ? formNumber(existing.amount) : ''}"`)}
    ${existing ? '<p class="muted">Moneda · '+existing.currency+'</p>' : `<label class="field-box"><span>Moneda</span>${select('currency',currencyOptions,state.currency)}</label>`}
    ${goal ? field('Fecha objetivo (opcional)','deadline',`type="date" value="${existing?.deadline||''}"`) :
     field('Cuota mínima mensual','minimum',`inputmode="decimal" value="${existing?.minimum ? formNumber(existing.minimum) : ''}"`) +
     field('Tasa anual (%)','rate',`inputmode="decimal" value="${existing?.rate!=null ? formNumber(existing.rate) : ''}"`) +
     field('Día de pago','dueDay',`type="number" min="1" max="31" value="${existing?.dueDay||''}"`) +
     toggle('Pausar esta deuda en el reparto y la simulación conjunta','paused',existing?.paused)}
  `,goal ? 'Guardar meta' : 'Guardar deuda',data=>{
    const amount=parseAmount(data.get('amount'));
    const name=data.get('name').trim();
    const minimum=parseAmount(data.get('minimum') || '0');
    const rate=data.get('rate') ? parseAmount(data.get('rate')) : undefined;
    if (!amount || !name || minimum===null || rate===null || (rate??0)>100000) return dialogueError('Revisá el nombre, el monto y los datos de pago.');
    if (!goal && existing && amount<existing.total) return dialogueError('El saldo registrado no puede quedar por debajo del principal abonado.');
    const record={...existing,id:existing?.id ?? id(),name,amount,currency:existing?.currency ?? data.get('currency')};
    if (goal) record.deadline=data.get('deadline') || '';
    else Object.assign(record,{minimum,rate,paused:data.has('paused'),dueDay:Number(data.get('dueDay'))||null});
    const list=goal?'goals':'debts';
    finish(next=>{if(existing)next[list]=next[list].map(item=> item.id===record.id ? record : item);else next[list].push(record);},goal?'Meta guardada.':'Deuda guardada.');
  });
}
function transferForm(type, key, withdrawal = false, existing = null, prefill = {}) {
  const target=targets(type).find(item=>item.id===key);
  if (!target) return;
  const label=existing?'Editar movimiento':withdrawal?'Registrar retiro':type==='goal'?'Registrar aporte':'Registrar abono';
  openForm(label,`<p>${esc(target.name)} · ${target.currency}</p>${field('Monto','amount',`inputmode="decimal" required value="${(existing?.amount||prefill.amount)?formNumber(existing?.amount||prefill.amount):''}"`)}
    ${type==='debt' ? field('Interés incluido (opcional)','interest',`inputmode="decimal" placeholder="0" value="${existing?.interest?formNumber(existing.interest):''}"`) : ''}
    ${field('Fecha','date',`type="date" value="${existing?.date??today()}" max="${today()}" required`)}`,'Guardar',data=>{
    const amount=parseAmount(data.get('amount'));
    const interest=parseAmount(data.get('interest')||'0');
    const limit=(withdrawal ? target.total : target.remaining) + (existing ? existing.amount-(existing.interest??0) : 0);
    if (!amount || interest===null || interest>amount || amount-interest>limit) return dialogueError('Revisá el monto y el saldo pendiente.');
    const entry = { id:existing?.id??id(), type:withdrawal?'withdrawal':type, name:target.name, amount, interest,
      currency:target.currency, date:data.get('date'), target:key, category:type==='debt'?'Deuda':'Ahorro', lines:[],
      sourceEntry:existing?.sourceEntry??prefill.sourceEntry, ruleID:existing?.ruleID??prefill.ruleID };
    saveEntry(entry,existing);
  });
}
function demoRules() {
  return [
    ['Alquiler','Vivienda',110000],['Deuda','Deuda',25000],['Comida','Comida',20000],
    ['Transporte','Transporte',10000],['Servicios','Servicios',20000]
  ].map(([name,category,value])=>({id:id(),name,category,value:value*100,mode:'fixed',currency:'CRC'}));
}
function sample() {
  if (state.entries.length || state.rules.length) return;
  const rules=demoRules();
  finish(next=>{
    next.currency='CRC';next.frequency='biweekly';next.onboarded=true;
    next.rules.push(...rules);
    next.entries.push({id:id(),name:'Pago de ejemplo',type:'income',amount:18000000,currency:'CRC',date:today(),lines:budget(18000000,'CRC',rules)});
  },'Ejemplo cargado.');
}
function download(data,mime,name) {
  const url=URL.createObjectURL(new Blob([data],{type:mime}));
  const a=document.createElement('a');
  a.href=url;
  a.download=name;
  a.click();
  setTimeout(()=>URL.revokeObjectURL(url),1000);
}
function exportRows(rows) {
  const safe=value=>{
    const text=String(value??'');
    return '"' + (/^\s*[=+@-]/.test(text) ? "'"+text : text).replace(/"/g,'""') + '"';
  };
  const data=[['Fecha','Tipo','Concepto','Categoría','Moneda','Monto'],
    ...rows.map(entry=>[entry.date,typeLabels[entry.type],entry.name,entry.category,entry.currency,(entry.amount/100).toFixed(2)])];
  download('\uFEFF'+data.map(row=>row.map(safe).join(',')).join('\r\n'),'text/csv;charset=utf-8',`MONI-${state.currency}-movimientos.csv`);
}
function exportPdf() {
  const rows=selectedEntries(reportFilter);
  const total=reportTotals(rows);
  const range=reportInterval(reportFilter.date,reportFilter.period);
  const currency=state.currency;
  const amount=value=>currency+' '+money(value,currency).replace(/[₡$]/,'').replace('−','-');
  const pdf=makeReportPdf({title:'Resumen de MONI',period:`${range.start} - ${range.end}`,currency,
    totals:[['Ingresos',amount(total.income)],['Gastos y abonos',amount(total.spending)],['Monto reservado',amount(total.reserved)],['Ahorro acumulado',amount(total.savings)]],
    rows:rows.map(entry=>[entry.date,entry.name,amount(entry.amount)])});
  download(pdf,'application/pdf',`MONI-${currency}-${range.start}.pdf`);
}
function settingsForm(key) {
  if (key==='preferences') return openForm('Monedas y perfil',`
    ${field('Tu nombre','name',`maxlength="40" value="${esc(state.name)}"`)}
    ${field('Edad (opcional)','age',`type="number" min="1" max="120" value="${state.age??''}"`)}
    <label><span>Tolerancia al riesgo</span>${select('risk',[['conservative','Conservadora'],['balanced','Equilibrada'],['growth','Crecimiento']],state.risk)}</label>
    ${toggle('En ingresos bajos, reducir el peso de ocio y salidas','lowIncome',state.lowIncome)}
    <label class="field-box"><span>Moneda principal</span>${select('currency',currencyOptions,state.currency)}</label>
    <label class="field-box"><span>Frecuencia</span>${select('frequency',frequencyOptions,state.frequency)}</label>
    <label class="field-box"><span>Objetivo</span>${select('objective',objectives.map(x=>[x,x]),state.objective)}</label>`,'Guardar',data=>
      finish(next=>Object.assign(next,Object.fromEntries(data),{age:Number(data.get('age'))||null,lowIncome:data.has('lowIncome')}),'Preferencias guardadas.'));
  if (key==='reminders') return openForm('Recordatorios',`
    ${toggle('Mostrar recordatorios dentro de MONI','reminders',state.reminders)}
    ${field('Próximo cobro','nextPay',`type="date" value="${state.nextPay}"`)}
    <p class="muted">Las notificaciones del dispositivo están disponibles en la app nativa.</p>`,'Guardar',data=>
      finish(next=>{next.reminders=data.has('reminders');next.nextPay=data.get('nextPay');},'Recordatorios guardados.'));
  if (key==='privacy') return openForm('Privacidad',`
    ${toggle('Ocultar saldos','hideAmounts',state.hideAmounts)}
    <p class="muted">Los datos de la web se guardan en este navegador. Face ID y el código del dispositivo se configuran en la app nativa.</p>`,'Guardar',data=>
      finish(next=>{next.hideAmounts=data.has('hideAmounts');},'Privacidad guardada.'));
  if (key==='accessibility') return openForm('Accesibilidad',`
    <label><span>Tamaño de letra</span>${select('fontSize',[['90','Compacto'],['100','Normal'],['115','Grande'],['130','Muy grande']],String(state.fontSize??100))}</label>
    ${toggle('Reducir movimiento dentro de MONI','reduceMotion',state.reduceMotion)}
    ${toggle('Mostrar celebraciones','celebrations',state.celebrations)}
    ${toggle('Vibrar al confirmar, si el navegador lo permite','haptics',state.haptics)}
    <p class="muted">MONI respeta el ajuste de movimiento reducido de tu dispositivo.</p>`,'Guardar',data=>
      finish(next=>{next.celebrations=data.has('celebrations');next.reduceMotion=data.has('reduceMotion');next.fontSize=Number(data.get('fontSize'));next.haptics=data.has('haptics');},'Preferencias guardadas.'));
  if (key==='allocation-mode') return openForm('Modo de reparto',`
    <label class="field-box"><span>Reparto del pago</span>${select('mode',[['review','Confirmar antes de aplicar'],['automatic','Aplicar al registrar']],state.allocationMode)}</label>
    <p class="muted">Si hay faltantes o registrás un extra, siempre se muestra una revisión.</p>`,'Guardar',data=>
      finish(next=>{next.allocationMode=data.get('mode');},'Modo de reparto actualizado.'));
  if (key==='data') return openForm('Datos',`
    ${action('Guardar respaldo local','backup')}
    ${action('Empezar de cero','reset-profile','alt')}${action('Restaurar un respaldo','import','alt')}
    <a class="button alt" href="#reportes" data-close-editor>Ir a reportes</a>
    <p class="muted">Guardá tu respaldo en un lugar privado. Los datos web y nativos se almacenan por separado.</p>`,'Listo',()=>editor.close());
}
function toggle(label,name,on) {
  return `<label class="strategy"><input type="checkbox" name="${name}" ${on?'checked':''}>${esc(label)}</label>`;
}
function restoreProfile() {
  openForm('Restaurar respaldo',`
    ${field('Archivo JSON','backup','type="file" accept=".json,application/json" required')}
    <p class="muted">El respaldo reemplazará los datos de MONI de este navegador.</p>`,'Revisar archivo', async data=>{
    const file=data.get('backup');
    if (!file || file.size > 12000000) return dialogueError('Elegí un archivo JSON de hasta 12 MB.');
    try {
      const saved=JSON.parse(await file.text());
      if (!validProfile(saved)) return dialogueError('Este archivo no es un respaldo válido de MONI web.');
      openForm('¿Restaurar el respaldo?',`<p>Se restaurarán ${saved.entries.length} movimientos.</p>`,'Restaurar',()=>
        finish(next=>{
          const initial=defaults();
          for (const key of Object.keys(initial)) next[key]=saved[key]??initial[key];
          next.onboarded=true;
        },'Respaldo restaurado.'));
    } catch { dialogueError('No se pudo leer el respaldo.'); }
  });
}
function supportForm() {
  openForm('Consulta de soporte', `<p>No hay un canal de envío configurado en MONI web. Podés preparar una consulta y copiarla.</p>
    ${field('¿Qué necesitás resolver?','question','maxlength="500" required')}`,'Copiar consulta',async data=>{
    const question=data.get('question').trim();
    if (!question) return dialogueError('Escribí tu consulta.');
    try { await navigator.clipboard.writeText(question); editor.close();notify('Consulta copiada.'); }
    catch { dialogueError('Seleccioná y copiá el texto desde el campo.'); }
  });
}
function surplusSettings() {
  const currency=state.currency;
  const options=surplusOptions(currency);
  const input=(label,key)=>field(label,key,`inputmode="decimal" value="${formNumber(options[key])}" required`);
  openForm('Reglas del sobrante · '+currency,`
    <label><span>Propuesta preferida</span>${select('preset',surplusPresets,options.preset)}</label>
    ${input('Porcentaje para Gastos personales','personal')}
    ${input('Tope personal por pago (0 = sin tope)','cap')}
    ${input('Monto que querés dejar libre','free')}
    ${input('Meta de Emergencias (0 = sin meta)','emergencyTarget')}
    ${toggle('Pausar aportes a Inversión','pauseInvestment',options.pauseInvestment)}
    <p class="muted">El resto se separa para Emergencias e Inversión después de cubrir tus prioridades. Los cambios aplican a los próximos pagos.</p>
  `,'Guardar reglas',data=>{
    const values=Object.fromEntries(['personal','cap','free','emergencyTarget'].map(key=>[key,parseAmount(data.get(key))]));
    if (Object.values(values).includes(null)||values.personal>10000) return dialogueError('Revisá los montos. El porcentaje debe estar entre 0 y 100.');
    finish(next=>{next.surplus={...next.surplus,[currency]:{...values,preset:data.get('preset'),pauseInvestment:data.has('pauseInvestment')}};},'Reglas guardadas.');
  });
}
function surplusView() {
  const totals=surplusTotals(state.entries,state.currency);
  const options=surplusOptions(state.currency);
  openForm('Sobrante y ahorro',`
    ${rowButton('Gastos personales',shown(totals.personal,state.currency),'wallet','bucket-expense','personal')}
    ${cash('Ahorro apartado',totals.emergency+totals.investment,state.currency)}
    ${rowButton('Emergencias',shown(totals.emergency,state.currency)+(options.emergencyTarget?' de '+shown(options.emergencyTarget,state.currency):''),'metas','bucket-expense','emergency')}
    ${options.emergencyTarget && !state.hideAmounts ? `<progress max="${options.emergencyTarget}" value="${Math.min(totals.emergency,options.emergencyTarget)}" aria-label="Avance de Emergencias"></progress>` : ''}
    ${rowButton('Inversión',shown(totals.investment,state.currency)+(options.pauseInvestment?' · En pausa':''),'chart','bucket-expense','investment')}
    ${action('Configurar reparto','surplus-settings','alt')}
  `,'Listo',()=>editor.close());
}
function bucketDetail(bucket) {
  if (!Object.prototype.hasOwnProperty.call(surplusNames,bucket)) return;
  const currency=state.currency;
  const total=surplusTotals(state.entries,currency)[bucket];
  const latest=latestIncome(currency);
  const contribution=sum((latest?.lines??[]).filter(line=>line.bucket===bucket).map(line=>line.reserved));
  openForm(surplusNames[bucket],`
    ${cash('Saldo disponible en la categoría',total,currency)}
    ${listInfo('Último pago',shown(contribution,currency),'metas')}
    ${field(bucket==='personal'?'Monto del gasto':'Monto utilizado','amount','inputmode="decimal"')}
    ${field('Concepto','name','maxlength="100"')}
    <p class="muted">Registrá aquí una salida de esta reserva. En Inversión, apartar dinero para invertir y registrar una salida son acciones separadas.</p>
    ${action('Volver a ahorro','surplus-view','subtle')}
  `,'Registrar salida',data=>{
    const amount=parseAmount(data.get('amount'));
    if (!amount || amount>total) return dialogueError('Ingresá un monto dentro del saldo de esta categoría.');
    saveEntry({id:id(),type:'expense',bucket,amount,currency,date:today(),name:data.get('name').trim()||surplusNames[bucket],
      category:{personal:'Personal',emergency:'Ahorro',investment:'Inversión'}[bucket],lines:[]});
  });
}
function nextDueDate(day, reference) {
  const selected=new Date(reference+'T12:00:00');
  const dateFor=offset=>{
    const month=new Date(selected.getFullYear(),selected.getMonth()+offset,1,12);
    const last=new Date(month.getFullYear(),month.getMonth()+1,0).getDate();
    month.setDate(Math.min(last,day));
    return month;
  };
  return dateFor(0)<selected?dateFor(1):dateFor(0);
}
function dueView() {
  const next=state.nextPay && state.nextPay>=today() ? new Date(state.nextPay+'T12:00:00') : null;
  const formatter=new Intl.DateTimeFormat('es-CR',{dateStyle:'medium'});
  const due=state.rules.filter(rule=>rule.currency===state.currency && rule.dueDay)
    .map(rule=>({rule,date:nextDueDate(rule.dueDay,today())})).sort((a,b)=>a.date-b.date);
  openForm('Próximos vencimientos',`
    <p class="muted">${next?'Próximo cobro · '+formatter.format(next):'Configurá la fecha del próximo cobro para destacar los vencimientos que ocurren antes.'}</p>
    ${due.map(({rule,date})=>rowButton(rule.name,formatter.format(date)+(next&&date<=next?' · Antes o el día del cobro':''),'bell','rule',rule.id)).join('')||'<p>Agregá un día de vencimiento a tus gastos para verlos aquí.</p>'}
    ${action('Configurar próximo cobro','reminders','alt')}
  `,'Listo',()=>editor.close());
}
function periodClose() {
  const rows=selectedEntries(reportFilter);
  const totals=reportTotals(rows);
  const latest=rows.find(entry=>entry.type==='income');
  const lines=latest?.lines??[];
  openForm('Resumen de cierre',`
    ${listInfo('Entró',shown(totals.income,state.currency),'wallet')}
    ${listInfo('Salió',shown(totals.spending,state.currency),'movimientos')}
    ${listInfo('Apartado durante el período',shown(totals.reserved,state.currency),'metas')}
    <h3>Pendientes del último pago del período</h3>
    ${lines.filter(line=>line.requested>fundedLine(state.entries,latest,line)).map(line=>
      listInfo(line.label,shown(line.requested-fundedLine(state.entries,latest,line),state.currency),'bell')).join('')||'<p class="muted">Sin pendientes en ese pago.</p>'}
    <p class="muted">El siguiente pago toma en cuenta lo que todavía falta cubrir en tus reglas activas.</p>
  `,'Listo',()=>editor.close());
}
function adjustPlan(entry, initialRule = '') {
  if (!['income','extra'].includes(entry.type)||!entry.lines?.length) return;
  const choices=entry.lines.map(line=>[line.id,line.label]);
  const current=entry.lines.find(line=>line.id===initialRule)??entry.lines[0];
  openForm('Ajustar reparto',`
    <label><span>Operación</span>${select('operation',[['move','Mover entre destinos'],['release','Liberar reserva'],['discount','Descuento o corrección a la baja'],['charge','Cargo adicional o corrección al alza'],['assign','Repartir el dinero libre']], 'move')}</label>
    <label><span>Destino de origen o gasto a corregir</span>${select('from',choices,current.id)}</label>
    <label><span>Destino que recibe el dinero (solo al mover)</span>${select('to',[['','Seleccioná un destino'],...choices],'')}</label>
    ${field('Monto','amount','inputmode="decimal" placeholder="0,00"')}
    ${field('Motivo','reason','required maxlength="100" placeholder="Ej. corrección de la factura"')}
    ${toggle('Actualizar también el monto fijo de pagos futuros al corregir','repeat',false)}
  `,'Revisar ajuste',data=>{
    const operation=data.get('operation');
    const line=entry.lines.find(item=>item.id===data.get('from'));
    const to=data.get('to');
    const rule=state.rules.find(rule=>rule.id===line?.id && rule.mode==='fixed');
    const amount=parseAmount(data.get('amount'));
    const minimum=paidFor(entry.id,line?.id);
    const reason=data.get('reason').trim();
    const options=surplusOptions(entry.currency);
    if (!line||!reason) return dialogueError('Elegí un destino y escribí un motivo.');
    if (operation!=='assign' && !amount) return dialogueError('Ingresá un monto mayor a cero.');
    let lines;
    let ruleValue;
    if (operation==='assign') {
      const without=entry.lines.filter(line=>!line.bucket);
      const existingBuckets=entry.lines.filter(item=>item.bucket);
      const available=entry.amount-sum(entry.lines.map(item=>fundedLine(state.entries,entry,item)))-options.free;
      if (available<=0) return dialogueError('No queda dinero adicional para repartir.');
      const personal=existingBuckets.find(line=>line.bucket==='personal')?.reserved??0;
      const extra=splitSurplus({...entry,amount:available},[],state.entries,{...options,free:0},personal);
      lines=[...without,...extra.map(item=>{
        const previous=existingBuckets.find(old=>old.bucket===item.bucket);
        return {...item,reserved:(previous?.reserved??0)+item.reserved};
      })];
    } else if (operation==='move'||operation==='release') {
      if (operation==='move'&&!to) return dialogueError('Elegí el destino que recibe el dinero.');
      lines=shiftReservation(entry.lines,line.id,operation==='move'?to:'',amount,minimum);
    } else {
      if (!rule||line.bucket) return dialogueError('La corrección se aplica a un gasto fijo configurado.');
      const delta=operation==='charge'?amount:-amount;
      const requested=line.requested+delta;
      if (requested<minimum || requested>99999999999 ||
          (line.obligation!=null && (line.obligation+delta<0||line.obligation+delta>99999999999))) {
        return dialogueError('El ajuste dejaría el gasto por debajo de lo pagado o fuera del rango.');
      }
      const free=Math.max(0,entry.amount-sum(entry.lines.map(item=>fundedLine(state.entries,entry,item))));
      const reserved=Math.max(minimum,Math.min(requested,line.reserved+free));
      lines=entry.lines.map(item=>item.id===line.id?{...item,requested,reserved,
        obligation:item.obligation==null?undefined:item.obligation+delta}:item);
      if (data.has('repeat')) {
        ruleValue=rule.value+delta;
        if (ruleValue<=0||ruleValue>99999999999) return dialogueError('El monto fijo futuro debe quedar por encima de cero y dentro del rango.');
      }
    }
    if (!lines) return dialogueError('El ajuste supera la reserva disponible o afecta un pago ya registrado.');
    const before=entry.amount-sum(entry.lines.map(item=>fundedLine(state.entries,entry,item)));
    const after=entry.amount-sum(lines.map(item=>fundedLine(state.entries,entry,item)));
    if (after<0) return dialogueError('El ajuste supera el dinero del pago.');
    const compared=lines.filter(item=>{
      const old=entry.lines.find(prev=>prev.id===item.id);
      return (old?.reserved??0)!==item.reserved || (old?.requested??0)!==item.requested;
    });
    const detail=compared.map(item=>{
      const previous=entry.lines.find(prev=>prev.id===item.id);
      return listInfo(item.label,shown(previous?.reserved??0,entry.currency)+' → '+shown(item.reserved,entry.currency)+
        ((previous?.requested??0)!==item.requested?' · Por cubrir '+shown(item.requested,entry.currency):''),'movimientos');
    }).join('');
    const difference=after-before;
    openForm('Confirmá el ajuste',`
      <p>${esc(reason)}</p>${detail}
      ${listInfo('Libre antes y después',shown(Math.max(0,before),entry.currency)+' → '+shown(after,entry.currency),'wallet')}
      ${difference ? `<p class="coord-delta">${difference>0?'+':'−'}${shown(Math.abs(difference),entry.currency)} libres</p>` : ''}
      ${ruleValue!==undefined ? listInfo('Monto fijo para futuros pagos',shown(ruleValue,entry.currency),'settings') : ''}
    `,'Aplicar ajuste',()=>{
      const snapshot=JSON.parse(JSON.stringify(state));
      if (finish(next=>{
        next.entries=next.entries.map(item=>item.id===entry.id?{...item,lines,changes:[...(item.changes??[]),
          {date:today(),reason,before:Math.max(0,before),after}]}:item);
        if (ruleValue!==undefined) next.rules=next.rules.map(item=>item.id===rule.id?{...item,value:ruleValue}:item);
      },'Ajuste guardado.')) {
        lastAdjustment={snapshot,version:storedProfile};
        const undo=document.createElement('button');
        undo.type='button';
        undo.className='toast-undo';
        undo.dataset.action='undo-adjustment';
        undo.textContent='Deshacer';
        status.append(' ',undo);
        playMotion(operation==='release'?'release':'transfer',status);
      }
    });
    playMotion('delta',editor.querySelector('.coord-delta'));
  });
}
function undoAdjustment() {
  if (!lastAdjustment||lastAdjustment.version!==storedProfile) return notify('El saldo cambió después de ese ajuste.');
  const snapshot=lastAdjustment.snapshot;
  if (finish(next=>Object.assign(next,snapshot),'Ajuste deshecho.')) {
    lastAdjustment=null;
    playMotion('undo',status);
  }
}

function movementDetail(entry) {
  openForm('Movimiento registrado',`
    ${cash(typeLabels[entry.type],entry.amount,entry.currency)}
    <strong>${esc(entry.name)}</strong>
    ${entry.sourceEntry ? '<p class="muted">Vinculado a una reserva del reparto.</p>' : ''}
    ${entry.changes?.length ? `<details class="coord-details"><summary>Historial de ajustes</summary>${entry.changes.map(change=>
      listInfo(change.reason,dateLabel(change.date)+' · '+shown(change.before,entry.currency)+' → '+shown(change.after,entry.currency),'movimientos')).join('')}</details>` : ''}
    ${entry.lines?.length ? action('Ajustar reparto','adjust-plan','alt',`data-id="${esc(entry.id)}"`) : ''}
    <p class="muted">${dateLabel(entry.date)} · ${entry.currency}</p>
    ${entry.lines?.length ? allocationList(entry.lines,entry.currency,entry) : ''}
    ${action('Editar movimiento','edit-entry','alt',`data-id="${esc(entry.id)}"`)}
    ${action('Eliminar movimiento','remove-entry','subtle',`data-id="${esc(entry.id)}"`)}
  `,'Listo',()=>editor.close());
}

let forecastDate;
function forecastForm(reference = forecastDate ?? today(), suggestedExtra = null) {
  forecastDate=reference;
  const currency=state.currency;
  const frequency=state.frequency==='flexible'?'biweekly':state.frequency;
  const schedule=normalizeSchedule(state.schedule);
  const period=getPayPeriod(frequency,schedule,reference);
  const key=currency+':'+period.key;
  const saved=state.forecasts?.[key]??{salary:0,extra:0,checked:[]};
  const posted=state.entries.find(entry=>entry.planKey===key);
  if (posted && suggestedExtra!==null) return dialogueError('Este borrador ya se confirmó. Para ese período, registrá el extra por separado.');
  const planned={id:'draft:'+key,type:'income',date:period.start,frequency,currency,amount:saved.salary+saved.extra};
  const snapshot=posted?.lines??(planned.amount ? splitSurplus(planned,coordinatedBudget(planned,rulesForPayment(planned),state.entries,schedule),state.entries,surplusOptions(currency)) : []);
  const spent=sum(state.entries.filter(entry=>['expense','debt'].includes(entry.type) && entry.currency===currency &&
    entry.date>=period.start && entry.date<=period.end).map(entry=>entry.amount));
  openForm('Calendario de cobros',`
    <div class="actions">${action('Anterior','forecast-date','alt',`data-id="${period.previous}" ${period.previous<'1900-02-01'?'disabled':''}`)}
    ${action('Actual','forecast-date','alt',`data-id="${today()}"`)}
    ${action('Siguiente','forecast-date','alt',`data-id="${period.next}" ${period.next>'9998-11-30'?'disabled':''}`)}</div>
    <strong>${dateLabel(period.start)} – ${dateLabel(period.end)}</strong>
    <p class="muted">Cobro ${period.paymentIndex+1} de ${period.paymentsInMonth} en el mes · ${currency}</p>
    ${field('Ir a una fecha','forecastDate',`type="date" min="1900-02-01" max="9998-11-30" value="${reference}"`)}
    ${action('Configurar calendario','schedule','alt')}
    ${posted?listInfo('Pago registrado',shown(posted.amount,currency),'check'):''}
    ${field('Salario estimado','salary',`inputmode="decimal" required value="${formNumber(saved.salary)}"`)}
    ${field('Extra conectado al borrador','extra',`inputmode="decimal" required value="${formNumber(suggestedExtra??saved.extra)}"`)}
    ${suggestedExtra!==null?'<p class="muted">Guardá el borrador para conectar este extra. Si había un extra en ese período, este importe lo sustituye.</p>':''}
    ${saved.extra?action('Quitar extra del borrador','forecast-disconnect','subtle'):''}
    ${snapshot.map(line=>`<div class="line">${toggle(line.label,'checked',saved.checked.includes(line.id)).replace('name="checked"',`name="checked" value="${esc(line.id)}"`)}
      <strong>${moneySpan(line.reserved,currency)}</strong>${state.hideAmounts?'':action('Copiar','copy-money','subtle',`data-id="${line.reserved}"`)}</div>`).join('')}
    ${snapshot.some(line=>line.requested>line.reserved)?alertBox('El ingreso estimado no alcanza para cubrir todos los compromisos.'):''}
    ${listInfo('Gastos registrados en el período',shown(spent,currency),'wallet')}
    ${(posted||planned.amount)?listInfo('Ingreso menos gastos registrados',shown((posted?.amount??planned.amount)-spent,currency),'chart'):''}
    ${planned.amount?listInfo('Disponible sin asignar',shown(remaining(planned.amount,snapshot),currency),'wallet'):''}
    ${suggestedExtra===null&&!posted&&planned.amount&&period.start<=today()?action('Confirmar cobro con el borrador','forecast-post','alt'):''}
    <p class="muted">Guardar el borrador permite volver a revisarlo. Confirmá el cobro cuando hayas recibido el dinero.</p>
  `,'Guardar y calcular',data=>{
    const salary=parseAmount(data.get('salary'));
    const extra=parseAmount(data.get('extra'));
    if (salary===null||extra===null||salary+extra>99999999999) return dialogueError('Revisá los importes del borrador.');
    if (finish(next=>{next.forecasts={...next.forecasts,[key]:{salary,extra,checked:data.getAll('checked')}};},'Borrador actualizado.')) forecastForm(reference);
  });
  editor.querySelector('[name=forecastDate]')?.addEventListener('change',event=>{
    if (event.target.validity.valid && isDateKey(event.target.value)) forecastForm(event.target.value);
  });
  const disconnect=editor.querySelector('[data-action="forecast-disconnect"]');
  disconnect?.addEventListener('click',()=>{
    if (finish(next=>{next.forecasts[key].extra=0;},'Extra desconectado.')) forecastForm(reference);
  });
  editor.querySelector('[data-action="forecast-post"]')?.addEventListener('click',()=>{
    entryForm('income',{date:period.start,currency,frequency,amount:planned.amount,planKey:key,
      name:saved.extra?'Cobro y extra del período':'Cobro del período'});
  });
}
function scheduleForm() {
  const option=normalizeSchedule(state.schedule);
  openForm('Configurar calendario',`
    <label><span>Frecuencia</span>${select('frequency',frequencyOptions.filter(([key])=>key!=='flexible'),state.frequency)}</label>
    <label><span>Si cobrás por quincena</span>${select('fortnightMode',[['semimonthly','15 y último día del mes'],['every14','Cada 14 días'],['every15','Cada 15 días']],option.fortnightMode)}</label>
    ${field('Fecha de referencia semanal','weeklyAnchor',`type="date" value="${option.weeklyAnchor}" required`)}
    ${field('Fecha de referencia quincenal','fortnightAnchor',`type="date" value="${option.fortnightAnchor}" required`)}
    ${field('Día del cobro mensual','monthlyDay',`type="number" min="1" max="31" value="${option.monthlyDay}" required`)}
    ${toggle('Incluir las cuotas mensuales de deudas activas','debtQuotas',state.debtQuotas)}
    <p class="muted">Activá el prorrateo por calendario en cada gasto fijo mensual que querás repartir entre cobros.</p>
  `,'Guardar calendario',data=>{
    const values=Object.fromEntries(data);
    if (!isDateKey(values.weeklyAnchor)||!isDateKey(values.fortnightAnchor)) return dialogueError('Revisá las fechas de referencia.');
    if (finish(next=>{next.frequency=values.frequency;next.debtQuotas=data.has('debtQuotas');next.schedule=normalizeSchedule({...values,monthlyDay:Number(values.monthlyDay)});},'Calendario actualizado.')) forecastForm();
  });
}
function comparePortfolio() {
  const currency=state.currency;
  const accounts=targets('debt').filter(item=>item.currency===currency && item.remaining>0 && !item.paused);
  openForm('Plan conjunto de deudas',`
    ${field('Abono extra por mes','extra','inputmode="decimal" value="0" required')}
    <p class="muted">Avalancha prioriza la tasa más alta. Bola de nieve prioriza el menor saldo. La simulación usa las cuotas y tasas registradas.</p>
    <div id="portfolio-result" aria-live="polite"></div>
  `,'Comparar estrategias',data=>{
    const amount=parseAmount(data.get('extra'));
    if (amount===null) return dialogueError('Revisá el abono adicional.');
    if (!accounts.length||accounts.some(item=>!item.minimum||item.rate==null)) return dialogueError('Registrá saldo, cuota y tasa en cada deuda activa.');
    const summary=(title,strategy)=>{
      const baseline=debtPortfolio(accounts,0,strategy);
      const result=debtPortfolio(accounts,amount,strategy);
      if (!result) return listInfo(title,'La liquidación supera el horizonte de 600 meses.','clock');
      const savings=baseline?` · ${baseline.month-result.month} meses menos · ${shown(Math.max(0,baseline.interest-result.interest),currency)} de interés ahorrado`:'';
      return listInfo(title,`${result.month} meses · ${shown(result.interest,currency)} de interés`+savings,'chart')+
        `<p class="muted">${esc(result.order.join(' → '))}</p>`;
    };
    $('#portfolio-result').innerHTML=summary('Avalancha','avalanche')+summary('Bola de nieve','snowball');
  });
}
function conversionForm() {
  const currency=state.currency;
  const destination=currency==='CRC'?'USD':'CRC';
  openForm('Conversión de moneda',`
    ${field('Monto en '+currency,'amount','inputmode="decimal" required')}
    ${field('Colones por dólar','rate',`inputmode="decimal" value="${formNumber(state.exchangeRate)}" required`)}
    <p class="muted">Ingresá tu tipo de cambio. Podés usar el equivalente en un borrador en ${destination}.</p>
    <div id="conversion-result" aria-live="polite"></div>
  `,'Calcular',data=>{
    const amount=parseAmount(data.get('amount'));
    const rate=parseAmount(data.get('rate'));
    const result=convertCents(amount,currency,rate);
    if (result===null) return dialogueError('Revisá el monto y el tipo de cambio.');
    const error=transact(next=>{next.exchangeRate=rate;});
    if (error) return dialogueError(error);
    $('#conversion-result').innerHTML=listInfo('Equivalente',shown(result,destination),'wallet')+
      action('Usar como salario estimado','converted-draft','alt',`data-id="${result}"`);
    $('#conversion-result button').addEventListener('click',()=>{
      const frequency=state.frequency==='flexible'?'biweekly':state.frequency;
      const period=getPayPeriod(frequency,normalizeSchedule(state.schedule),forecastDate??today());
      const key=destination+':'+period.key;
      if (state.forecasts?.[key]?.salary) return dialogueError('Ya existe un salario estimado en ese borrador. Editalo desde su calendario.');
      if (finish(next=>{next.currency=destination;next.forecasts={...next.forecasts,[key]:{
        extra:0,checked:[],...next.forecasts?.[key],salary:result}};},'Equivalente guardado en el borrador.')) forecastForm();
    });
  });
}

document.addEventListener('toggle',event=>{
  if (event.target.matches?.('.coord-details[open]')) playMotion('explanation',event.target);
},true);
editor.addEventListener('change',event=>{
  if (event.target.name==='repeat') playMotion('repeat',event.target.closest('label'));
  if (event.target.name==='pauseInvestment') playMotion('pause',event.target.closest('label'));
});
document.addEventListener('click',event=>{
  if (event.target.closest('[data-close-editor]')) editor.close();
  const control=event.target.closest('[data-action]');
  if (!control || control.disabled) return;
  const {action:key,id:target}=control.dataset;
  const animations={'surplus-settings':'cap','pause-goal':'pause','allocation-mode':'mode','period-close':'closePeriod',
    'simulate-debt':'simulator','bucket-expense':'savings','expense-detail':'next'};
  if (animations[key]) requestAnimationFrame(()=>playMotion(animations[key],editor.open?editor.querySelector('form'):main.querySelector('.cash')));
  const entry=()=>state.entries.find(item=>item.id===target);
  if (key==='reset-profile') return openForm('¿Empezar de cero?',`
    <p>Esta acción elimina tus pagos, gastos, deudas, metas y borradores de este navegador.</p>
    ${action('Descargar respaldo primero','backup','alt')}`,'Borrar datos',()=>{
    if (finish(next=>{for (const property of Object.keys(next)) delete next[property];Object.assign(next,defaults());},'Datos reiniciados.')) {
      setupStep=0;
      setup={name:'',currency:'CRC',frequency:'biweekly',objective:objectives[0],rules:[]};
      forecastDate=undefined;
      lastAdjustment=null;
      location.hash='inicio';
      render();
    }
  });
  if (key==='forecast') return forecastForm();
  if (key==='forecast-date' && isDateKey(target)) return forecastForm(target);
  if (key==='schedule') return scheduleForm();
  if (key==='portfolio') return comparePortfolio();
  if (key==='conversion') return conversionForm();
  if (key==='copy-money' && !navigator.clipboard) return notify('Copiar requiere un navegador compatible.');
  if (key==='copy-money') return navigator.clipboard.writeText(formNumber(Number(target))).then(()=>notify('Monto copiado.'),()=>notify('El navegador no permitió copiar.'));
  if (key==='adjust-plan' && entry()) return adjustPlan(entry(),control.dataset.rule);
  if (key==='undo-adjustment') return undoAdjustment();
  if (key==='surplus-view') return surplusView();
  if (key==='surplus-settings') return surplusSettings();
  if (key==='bucket-expense') return bucketDetail(target);
  if (key==='due-view') return dueView();
  if (key==='period-close') return periodClose();
  if (key==='close') return editor.close();
  if (key==='setup-back' || key==='setup-next' && setupStep<4) {
    setupStep+=key==='setup-back' ? -1 : 1; return render();
  }
  if (key==='setup-next' && setupStep===4) {
    if (finish(next=>Object.assign(next,setup,{onboarded:true}),'Tu plan está listo.')) {
      location.hash='inicio'; entryForm('income');
    }
    return;
  }
  if (key==='setup-choice') {
    if (setupStep===1) setup.frequency=target;
    if (setupStep===3) setup.objective=target;
    return render();
  }
  if (key==='setup-rule') return ruleForm(null,true);
  if (key==='setup-remove') { setup.rules=setup.rules.filter(rule=>rule.id!==target); return render(); }
  if (key==='access') return accessForm();
  if (['income','expense','extra'].includes(key)) return entryForm(key);
  if (key==='new-movement') return openForm('Registrar movimiento',
    ['income','expense','extra'].map(kind=>action(typeLabels[kind],kind,'alt')).join(''),'Cerrar',()=>editor.close());
  if (key==='currency') {
    const rulesOpen=editor.open && $('#dialog-title')?.textContent==='Gastos y prioridades';
    if (finish(next=>{next.currency=target;},'Moneda actualizada.') && rulesOpen) priorities();
    return;
  }
  if (key==='rules') return priorities();
  if (key==='rule') return ruleForm(state.rules.find(rule=>rule.id===target));
  if (key==='delete-rule') return openForm('Eliminar destino','<p>El destino dejará de aparecer en próximos pagos. El historial se conserva.</p>','Eliminar destino',()=>{
    if (finish(next=>{next.rules=next.rules.filter(rule=>rule.id!==target);},'Destino eliminado.')) priorities();
  });
  if (key==='up' || key==='down') {
    const positions=state.rules.flatMap((rule,index)=>rule.currency===state.currency?[index]:[]);
    const index=positions.findIndex(i=>state.rules[i].id===target);
    const from=positions[index], to=positions[index+(key==='up'?-1:1)];
    if (from!==undefined && to!==undefined && finish(next=>{[next.rules[from],next.rules[to]]=[next.rules[to],next.rules[from]];},'Prioridad actualizada.')) priorities();
    return;
  }
  if (key==='new-goal'||key==='new-debt') return targetForm(key.slice(4));
  if (key==='target-goal'||key==='target-debt') return targetDetail(key.slice(7),target);
  if (key==='edit-goal'||key==='edit-debt') {
    const type=key.slice(5), item=targets(type).find(value=>value.id===target);
    if (item) return targetForm(type,item);
  }
  if (key==='pause-goal') return finish(next=>{ const item=next.goals.find(goal=>goal.id===target);item.paused=!item.paused; },'Meta actualizada.');
  if (key==='transfer-goal'||key==='transfer-debt') return transferForm(key.slice(9),target);
  if (key==='withdraw-goal') return transferForm('goal',target,true);
  if (key==='simulate-debt') return compareDebt(target);
  if (key==='expense-detail') return expenseDetail(target,control.dataset.rule);
  if (key==='sample') return sample();
  if (key==='pdf') return exportPdf();
  if (key==='export-report') return exportRows(selectedEntries(reportFilter));
  if (key==='details'&&entry()) return movementDetail(entry());
  if (key==='edit-entry'&&entry()) return entryForm(entry().type,{},entry());
  if (key==='remove-entry' && state.entries.some(item=>item.sourceEntry===target || item.funding?.some(part=>part.entryID===target))) return notify('Este pago tiene salidas vinculadas. Editá esas salidas antes de eliminarlo.');
  if (key==='remove-entry') return openForm('Eliminar movimiento','<p>MONI actualizará el plan y los saldos según tus movimientos.</p>','Eliminar movimiento',()=>finish(next=>{
    next.entries=next.entries.filter(item=>item.id!==target);
  },'Movimiento eliminado.'));
  if (key==='guide') return guide(target);
  if (key==='investment-simulation') return investmentSimulation();
  if (key==='scroll-guide') {
    event.preventDefault();
    return document.getElementById(target)?.scrollIntoView();
  }
  if (key==='theme-choice') return finish(next=>{next.theme=target;},'Preferencia guardada.');
  if (key==='backup') return download(JSON.stringify(state,null,2),'application/json','MONI-respaldo.json');
  if (key==='import') return restoreProfile();
  if (key==='support') return supportForm();
  if (['preferences','reminders','privacy','accessibility','data','allocation-mode'].includes(key)) settingsForm(key);
});
main.addEventListener('change',event=>{
  const { name,value }=event.target;
  if (name==='setup-currency') { setup.currency=value;return; }
  if (name==='history-type') historyFilter.type=value;
  else if (name==='history-period') historyFilter.period=value;
  else if (name==='history-date'&&reportInterval(value,'month')) historyFilter.date=value;
  else if (name==='report-period') reportFilter.period=value;
  else if (name==='report-date'&&reportInterval(value,'month')) reportFilter.date=value;
  else return;
  render();
});
main.addEventListener('input',event=>{
  if (event.target.name==='setup-name') setup.name=event.target.value.trim();
  else if (event.target.name==='history-search') {
    historyFilter.search=event.target.value;
    $('#history-results').innerHTML=historyRows();
  } else if (event.target.name==='help-search') {
    helpSearch=event.target.value;
    $('#help-results').innerHTML=helpRows();
  }
});
render();
