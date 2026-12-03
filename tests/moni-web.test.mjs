import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { budget, distributeExtra, estimateDebt, parseAmount, remaining } from '../web/planning.js';
import { makeReportPdf, reportInterval, reportTotals } from '../web/reports.js';

function rule(id, value, mode = 'fixed', currency = 'CRC') {
  return { id, name: id, category: 'Otro', currency, mode, value };
}

test('GitHub Pages encuentra la app y los recursos que carga', async () => {
  const root = new URL('../', import.meta.url);
  const index = await readFile(new URL('index.html', root), 'utf8');
  assert.match(index, /<title>MONI/);
  assert.match(index, /<main id="main"/);
  assert.match(index, /<script type="module" src="\.\/web\/moni\.js"/);

  const references = [...index.matchAll(/(?:src|href)="(\.\/web\/[^"]+)"/g)].map(match => match[1]);
  assert.ok(references.includes('./web/moni.css'));
  for (const path of new Set(references)) {
    assert.ok((await readFile(new URL(path, root))).length > 0, path);
  }
});

test('respeta montos fijos, prioridad y moneda', () => {
  const rules = [
    rule('Alquiler', 11000000), rule('Cuota', 2500000), rule('Comida', 2000000),
    rule('Transporte', 1000000), rule('Servicios', 2000000),
    rule('Fondo USD', 50000, 'fixed', 'USD')
  ];
  const lines = budget(18000000, 'CRC', rules);

  assert.deepEqual(lines.map(item => item.reserved), [11000000, 2500000, 2000000, 1000000, 1500000]);
  assert.equal(lines[4].requested - lines[4].reserved, 500000);
  assert.equal(remaining(18000000, lines), 0);
});

test('reparte el remanente sin perder centavos y conserva el monto libre', () => {
  const fixed = rule('Alquiler', 500);
  const parts = [rule('A', 3333, 'percent'), rule('B', 3333, 'percent'), rule('C', 3334, 'percent')];
  const lines = budget(502, 'CRC', [fixed, ...parts]);

  assert.deepEqual(lines.map(item => item.reserved), [500, 1, 0, 1]);
  assert.equal(remaining(502, lines), 0);
  assert.equal(remaining(1000, budget(1000, 'CRC', [fixed, rule('Ahorro', 5000, 'percent')])), 250);
});

test('aplica las tres estrategias de extra respetando saldos pendientes', () => {
  const debt = { id: 'debt', name: 'Tarjeta', remaining: 2000000 };
  const goal = { id: 'goal', name: 'Reserva', remaining: 5000000 };

  assert.deepEqual(distributeExtra(4000000, 'debt', debt, goal).map(item => item.reserved), [2000000]);
  assert.deepEqual(distributeExtra(4000000, 'goal', debt, goal).map(item => item.reserved), [4000000]);
  assert.deepEqual(distributeExtra(4000000, 'split', debt, goal).map(item => item.reserved), [2000000, 1500000]);
  assert.deepEqual(distributeExtra(4000000, 'split'), []);
});

test('acepta decimales y rechaza entradas ambiguas', () => {
  assert.equal(parseAmount('40,50'), 4050);
  assert.equal(parseAmount('40.5'), 4050);
  assert.equal(parseAmount('40.000'), null);
  assert.equal(parseAmount('-40,50'), null);
});

test('el ejemplo de ₡40.000 reparte ₡25.000 y ₡15.000, con porcentaje editable', () => {
  const debt = { id: 'debt', name: 'Tarjeta', remaining: 6000000 };
  const goal = { id: 'goal', name: 'Reserva', remaining: 5000000 };
  assert.deepEqual(distributeExtra(4000000, 'split', debt, goal).map(line => line.reserved), [2500000, 1500000]);
  assert.deepEqual(distributeExtra(4000000, 'split', debt, goal, 7500).map(line => line.reserved), [3000000, 1000000]);
});

test('amortiza capital e intereses y detecta cuotas insuficientes', () => {
  assert.deepEqual(estimateDebt(100000, 1200, 55000), { months:2, interest:1460 });
  assert.deepEqual(estimateDebt(100000, 0, 50000), { months:2, interest:0 });
  assert.equal(estimateDebt(100000, 1200, 1000), null);
});

test('respeta calendario y mantiene separados los pagos y las reservas', () => {
  assert.deepEqual(reportInterval('2024-02-25','half'), {start:'2024-02-16',end:'2024-02-29',before:'2024-02-15'});
  assert.deepEqual(reportInterval('2024-03-01','week'), {start:'2024-02-26',end:'2024-03-03',before:'2024-02-25'});
  assert.equal(reportInterval('2025-02-29','month'), null);
  assert.deepEqual(reportTotals([
    {type:'income',amount:50000,lines:[{reserved:20000},{reserved:10000,targetType:'goal'}]},
    {type:'expense',amount:10000},
    {type:'debt',amount:5000},
    {type:'withdrawal',amount:1000}
  ]), {income:50000,spending:15000,reserved:30000,savings:9000,categories:new Map([['Otro',10000],['Deuda',5000]])});
});

test('el PDF exportado es paginado y tiene una tabla de referencias válida', () => {
  const pdf = Buffer.from(makeReportPdf({
    title:'Resumen de MONI',period:'2026-12-01 - 2026-12-31',currency:'CRC',
    totals:[['Ingresos','CRC 180.000']],rows:Array.from({length:80},()=>['2026-12-03','Alquiler','CRC 10.000'])
  })).toString('latin1');
  assert.ok(pdf.startsWith('%PDF-1.4'));
  assert.match(pdf, /\/Type \/Pages \/Kids \[[^\]]+\] \/Count [2-9]/);
  const offset = Number(pdf.match(/startxref\n(\d+)/)[1]);
  assert.equal(pdf.slice(offset,offset+4),'xref');
});

test('un destino fijo vinculado guarda el identificador de la meta en el reparto', () => {
  const reserveRule = {...rule('reserva-por-pago',10000), targetType:'goal',targetID:'reserva'};
  const lines = budget(50000,'CRC',[reserveRule]);
  assert.equal(lines[0].id,'reserva-por-pago');
  assert.equal(lines[0].targetID,'reserva');
  assert.equal(reportTotals([{type:'income',amount:50000,lines}]).savings,10000);
});

test('coordina la misma obligación mensual y arrastra el faltante sin duplicarlo', async () => {
  const {coordinatedBudget}=await import('../web/coordination.js');
  const rent={...rule('Alquiler',100000),monthly:true};
  const payment=(id,date,amount)=>({id,date,amount,currency:'CRC',type:'income'});
  const first=payment('a','2026-12-02',45000);
  first.lines=coordinatedBudget(first,[rent],[]);
  const second=payment('b','2026-12-16',50000);
  second.lines=coordinatedBudget(second,[rent],[first]);
  assert.deepEqual(second.lines.map(x=>[x.reserved,x.requested]),[[50000,55000]]);
  const third=payment('c','2027-01-02',200000);
  assert.equal(coordinatedBudget(third,[rent],[first,second])[0].reserved,105000);
  const receipt={type:'expense',sourceEntry:'b',ruleID:rent.id,amount:55000,currency:'CRC'};
  assert.equal(coordinatedBudget(third,[rent],[first,second,receipt])[0].reserved,100000);
});

test('divide los centavos del sobrante con tope, monto libre y pausa', async () => {
  const {splitSurplus,surplusDefaults,surplusTotals,shiftReservation}=await import('../web/coordination.js');
  const payment={id:'income',type:'income',currency:'CRC',amount:100003};
  const fixed={id:'rent',reserved:40000};
  const options={...surplusDefaults,cap:5000,free:10000,emergencyTarget:15000};
  payment.lines=splitSurplus(payment,[fixed],[],options);
  assert.deepEqual(payment.lines.map(x=>x.reserved),[40000,5000,15000,30003]);
  assert.equal(remaining(payment.amount,payment.lines),10000);
  const next={...payment,id:'next',amount:60001};
  const paused=splitSurplus(next,[],[payment],{...options,pauseInvestment:true});
  assert.equal(paused.find(x=>x.bucket==='investment').reserved,0);
  const rolled=splitSurplus(next,[],[payment],options);
  assert.equal(rolled.find(x=>x.bucket==='emergency').reserved,4500);
  assert.equal(surplusTotals([payment,{id:'outflow',type:'expense',currency:'CRC',bucket:'personal',amount:567}],'CRC').personal,4433);
  assert.equal(shiftReservation(payment.lines,'rent','',30001,10000),null);
  assert.equal(shiftReservation(payment.lines,'rent','moni-surplus-personal',100,10000)[1].reserved,5100);
});

test('una factura usa reservas de dos pagos y sigue siendo un solo gasto', async () => {
  const {coordinatedBudget,sourcesForPayment,availableReservation,paidAgainst}=await import('../web/coordination.js');
  const rent={...rule('Alquiler',100000),monthly:true};
  const first={id:'a',type:'income',amount:45000,currency:'CRC',date:'2026-12-02'};
  const second={id:'b',type:'income',amount:55000,currency:'CRC',date:'2026-12-16'};
  first.lines=coordinatedBudget(first,[rent],[]);
  second.lines=coordinatedBudget(second,[rent],[first]);
  const receipt={id:'c',sourceEntry:'b',ruleID:'Alquiler',type:'expense',amount:100000,currency:'CRC',date:'2026-12-17'};
  assert.equal(availableReservation([first,second],second,second.lines[0]),100000);
  receipt.funding=sourcesForPayment(receipt,[first,second]);
  assert.deepEqual(receipt.funding.map(item=>item.amount),[45000,55000]);
  assert.equal(paidAgainst([first,second,receipt],'a','Alquiler'),45000);
  assert.equal(availableReservation([first,second,receipt],second,second.lines[0]),0);
  assert.equal(reportTotals([first,second,receipt]).spending,100000);
  assert.equal(sourcesForPayment({...receipt,amount:100001},[first,second]),null);
});

test('el calendario distingue fin de mes, cada 14 y cada 15 días',async()=>{
  const {getPayPeriod,normalizeSchedule}=await import('../web/calendar.js');
  const cfg=normalizeSchedule({fortnightAnchor:'2028-02-01'});
  assert.equal(getPayPeriod('biweekly',cfg,'2028-02-29').start,'2028-02-29');
  assert.equal(getPayPeriod('biweekly',{...cfg,fortnightMode:'every14'},'2028-02-16').start,'2028-02-15');
  assert.equal(getPayPeriod('biweekly',{...cfg,fortnightMode:'every15'},'2028-02-16').start,'2028-02-16');
});

test('cinco cobros completan el fijo sin duplicarlo y conservan los centavos',async()=>{
  const {coordinatedBudget}=await import('../web/coordination.js');
  const rent={...rule('alquiler',100003),monthly:true,prorate:true};
  const entries=[];
  const schedule={weeklyAnchor:'2026-10-01'};
  for(const day of ['01','08','15','22','29']){
    const item={id:day,type:'income',currency:'CRC',frequency:'weekly',date:'2026-10-'+day,amount:50000};
    item.lines=coordinatedBudget(item,[rent],entries,schedule);
    entries.push(item);
  }
  assert.deepEqual(entries.map(item=>item.lines[0].reserved),[20001,20000,20001,20000,20001]);
  const additional={id:'second',type:'income',currency:'CRC',frequency:'weekly',date:'2026-10-29',amount:25000};
  assert.equal(coordinatedBudget(additional,[rent],entries,schedule)[0].reserved,0);
});

test('pesos, prioridades explícitas y rubros en desuso comparten el reparto',()=>{
  const rules=[rule('fijo',100),rule('porcentaje',5000,'percent'),rule('ocio',2000,'weight'),rule('comida',3000,'weight'),rule('desuso',100,'unused')];
  const lines=budget(1101,'CRC',rules);
  assert.deepEqual(lines.map(x=>x.reserved),[100,500,200,301]);
  assert.equal(remaining(1101,lines),0);
});

test('portafolio de deudas, conversión y estrategia de extra mantienen montos',async()=>{
  const {debtPortfolio,convertCents,supplementalPlan}=await import('../web/forecast.js');
  const debts=[{name:'Capital pequeño',remaining:10000,minimum:5000,rate:0},{name:'Tasa alta',remaining:20000,minimum:5000,rate:1200}];
  assert.equal(debtPortfolio(debts,10000,'avalanche').order[0],'Tasa alta');
  assert.equal(debtPortfolio(debts,10000,'snowball').order[0],'Capital pequeño');
  assert.equal(convertCents(100,'USD',51050),51050);
  assert.equal(convertCents(51050,'CRC',51050),100);
  const result=supplementalPlan(40000,'smart',debts[1],[{requested:10000}]);
  assert.equal(result.covered[0].reserved+result.debtAmount+result.personal+result.saving,40000);
});
