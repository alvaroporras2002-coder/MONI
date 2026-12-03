import {monthlyMilestone} from './forecast.js';
import {budget, remaining, sum} from './planning.js';

export const surplusNames = {personal:'Gastos personales', emergency:'Emergencias', investment:'Inversión'};
export const surplusPresets = [['emergency','Más para Emergencias'],['balanced','Equilibrado'],['investment','Más para Inversión']];
export const surplusDefaults = {preset:'balanced', personal:2000, cap:0, free:0, emergencyTarget:0, pauseInvestment:false};
const maxMoney = 99999999999;

function paymentParts(item) {
  if (!['expense','debt'].includes(item.type)) return [];
  if (item.funding?.length) return item.funding;
  return item.sourceEntry && item.ruleID ? [{entryID:item.sourceEntry,lineID:item.ruleID,amount:item.amount}] : [];
}

export function paidAgainst(entries, entryID, lineID) {
  return sum(entries.flatMap(paymentParts).filter(part=>part.entryID===entryID && part.lineID===lineID).map(part=>part.amount));
}

export function paidIndex(entries) {
  const paid = new Map();
  for (const item of entries) for (const part of paymentParts(item)) {
    const key=JSON.stringify([part.entryID,part.lineID]);
    paid.set(key,(paid.get(key)??0)+part.amount);
  }
  return (entryID,lineID)=>paid.get(JSON.stringify([entryID,lineID]))??0;
}

export function availableReservation(entries,source,line) {
  const paid=paidIndex(entries);
  if (!line.cycle) return Math.max(0,line.reserved-paid(source.id,line.id));
  return sum(entries.filter(entry=>entry.currency===source.currency)
    .flatMap(entry=>(entry.lines??[]).filter(item=>item.id===line.id&&item.cycle===line.cycle)
      .map(item=>Math.max(0,item.reserved-paid(entry.id,item.id)))));
}

export function sourcesForPayment(actual, entries) {
  const prior=entries.filter(entry=>entry.id!==actual.id);
  const source=prior.find(entry=>entry.id===actual.sourceEntry);
  const line=source?.lines?.find(line=>line.id===actual.ruleID);
  if (!line || source.currency!==actual.currency) return null;
  if (!line.cycle) return [];
  const paid=paidIndex(prior);
  const eligible=prior.filter(entry=>entry.currency===actual.currency && entry.date<=actual.date)
    .flatMap(entry=>(entry.lines??[]).filter(item=>item.id===line.id && item.cycle===line.cycle)
      .map(item=>({entry,item}))).sort((a,b)=>a.entry.date.localeCompare(b.entry.date));
  let owed=actual.amount;
  const funding=[];
  for (const {entry,item} of eligible) {
    const amount=Math.min(owed,Math.max(0,item.reserved-paid(entry.id,item.id)));
    if (!amount) continue;
    funding.push({entryID:entry.id,lineID:item.id,amount});
    owed-=amount;
  }
  if (owed>0) {
    const paidOrReserved=sum(source.lines.map(item=>Math.max(item.reserved,paid(source.id,item.id))));
    if (owed>source.amount-paidOrReserved || source.date>actual.date) return null;
    const part=funding.find(item=>item.entryID===source.id);
    if (part) part.amount+=owed;
    else funding.push({entryID:source.id,lineID:line.id,amount:owed});
  }
  return funding;
}

export function fundedLine(entries, entry, line) {
  return Math.max(line.reserved,paidAgainst(entries,entry.id,line.id));
}

export function coordinatedBudget(entry, rules, entries, schedule) {
  const history = entries.filter(item=>(item.type==='income'||item.type==='extra'&&item.coversPending) && item.currency===entry.currency &&
    item.date<=entry.date && item.id!==entry.id);
  const cycle = entry.date.slice(0,7);
  const applicable = rules.filter(rule=>rule.currency===entry.currency).map(rule=>{
    if (rule.mode!=='fixed') return rule;
    const past = [...history].reverse().flatMap(payment=>(payment.lines??[]).filter(line=>line.id===rule.id)
      .map(line=>({line,payment}))).sort((a,b)=>b.payment.date.localeCompare(a.payment.date));
    const same = rule.monthly ? past.filter(({line})=>line.cycle===cycle) : [];
    const earlier = past.filter(({line})=>!rule.monthly || line.cycle!==cycle);
    const last = earlier[0];
    const previousCycle=last?.line.cycle;
    const historicalMonthly=rule.prorate && previousCycle && last.line.obligation!=null;
    const carried = historicalMonthly ? Math.max(0,last.line.obligation-sum(earlier.filter(({line})=>line.cycle===previousCycle)
      .map(({line,payment})=>fundedLine(entries,payment,line)))) : last ? Math.max(0,last.line.requested-fundedLine(entries,last.payment,last.line)) : 0;
    const requested = same.length ? same[0].line.obligation : Math.min(maxMoney,rule.value+carried);
    const funded = sum(same.map(({line,payment})=>fundedLine(entries,payment,line)));
    const point=rule.monthly && rule.prorate ? monthlyMilestone(entry,schedule) : null;
    const due=point ? Math.round(requested*point.elapsed/point.count) : requested;
    return {...rule,value:Math.max(0,due-funded),carried,cycle:rule.monthly?cycle:undefined,obligation:rule.monthly?requested:undefined};
  });
  const indexed = new Map(applicable.map(rule=>[rule.id,rule]));
  return budget(entry.amount,entry.currency,applicable).map(line=>{
    const rule = indexed.get(line.id);
    return {...line,carried:rule.carried,cycle:rule.cycle,obligation:rule.obligation};
  });
}

export function surplusTotals(entries,currency,excluding) {
  const totals = {personal:0,emergency:0,investment:0};
  for (const entry of entries) if (entry.currency===currency && entry.id!==excluding) {
    for (const line of entry.lines??[]) if (Object.prototype.hasOwnProperty.call(totals,line.bucket)) {
      totals[line.bucket] += line.reserved;
    }
    if (entry.type==='expense' && Object.prototype.hasOwnProperty.call(totals,entry.bucket)) totals[entry.bucket]-=entry.amount;
  }
  return totals;
}

export function splitSurplus(entry, lines, entries, options = surplusDefaults, existingPersonal = 0) {
  const base = lines.filter(line=>!line.bucket);
  const available = Math.max(0,remaining(entry.amount,base)-options.free);
  if (!available) return base;
  const saved = surplusTotals(entries,entry.currency,entry.id).emergency;
  const targetGap = Math.max(0,options.emergencyTarget-saved);
  const cap = options.cap ? Math.max(0,options.cap-existingPersonal) : available;
  const personal = Math.min(Math.floor(available*options.personal/10000),cap);
  const saving = available-personal;
  const ratios = {emergency:8000,balanced:6000,investment:3000};
  const ratio = options.emergencyTarget && !targetGap ? 1000 : ratios[options.preset];
  const suggested = Math.floor(saving*ratio/10000);
  const emergency = options.pauseInvestment ? saving : options.emergencyTarget && targetGap ?
    Math.min(targetGap,suggested) : suggested;
  return [...base,...Object.entries({personal,emergency,investment:saving-emergency}).map(([bucket,reserved])=>({
    id:'moni-surplus-'+bucket,label:surplusNames[bucket],category:{personal:'Personal',emergency:'Ahorro',investment:'Inversión'}[bucket],
    bucket,reserved,requested:0
  }))];
}

export function shiftReservation(lines, from, to, amount, minimum = 0) {
  const source = lines.find(line=>line.id===from);
  if (!source || from===to || amount<=0 || source.reserved-amount<minimum ||
      (to && !lines.some(line=>line.id===to))) return null;
  return lines.map(line=>line.id===from?{...line,reserved:line.reserved-amount}:
    line.id===to?{...line,reserved:line.reserved+amount}:line);
}
