import {paymentDates,normalizeSchedule} from './calendar.js';

export function monthlyMilestone(payment, schedule) {
  if (!schedule || !['weekly','biweekly','monthly'].includes(payment.frequency)) return null;
  const [year,month]=payment.date.split('-').map(Number);
  const dates=paymentDates(year,month-1,payment.frequency,normalizeSchedule(schedule,payment.date));
  const elapsed=dates.filter(date=>date<=payment.date).length;
  return {count:dates.length,elapsed:Math.max(1,elapsed)};
}

export function debtPortfolio(accounts, extra, strategy) {
  if (!accounts.length || accounts.some(account=>account.minimum<=0 || account.rate==null)) return null;
  const debts=accounts.map(account=>({...account,balance:account.remaining}));
  const budget=debts.reduce((n,d)=>n+d.minimum,extra);
  const order=[...debts].sort(strategy==='snowball'?(a,b)=>a.balance-b.balance||b.rate-a.rate:(a,b)=>b.rate-a.rate||a.balance-b.balance);
  let interest=0;
  for(let month=1;month<=600;month++){
    let left=budget;
    for(const debt of debts){
      const cost=Number((BigInt(debt.balance)*BigInt(debt.rate)+60000n)/120000n);
      interest+=cost;
      debt.balance+=cost;
      const applied=Math.min(debt.balance,debt.minimum);
      debt.balance-=applied;
      left-=applied;
      if (!Number.isSafeInteger(interest)||!Number.isSafeInteger(debt.balance)) return null;
    }
    for(const debt of order){
      const applied=Math.min(debt.balance,left);
      debt.balance-=applied;
      left-=applied;
    }
    if(debts.every(debt=>!debt.balance)) return {month,interest,order:order.map(debt=>debt.name)};
  }
  return null;
}

export function convertCents(amount,from,rate) {
  if (!Number.isSafeInteger(amount)||amount<0||!Number.isSafeInteger(rate)||rate<=0) return null;
  const numerator=BigInt(amount)*BigInt(from==='USD'?rate:100);
  const denominator=BigInt(from==='USD'?100:rate);
  const result=Number((numerator+denominator/2n)/denominator);
  return result<=99999999999?result:null;
}

export function supplementalPlan(amount,strategy,debt,pending) {
  let remaining=amount;
  const covered=[];
  if(strategy==='smart'){
    for(const line of pending){
      const reserved=Math.min(remaining,line.requested);
      if(reserved){
        covered.push({...line,reserved});
        remaining-=reserved;
      }
    }
  }
  const debtShare=strategy==='paydown'?.75:strategy==='smart'?.30:0;
  const debtAmount=debt?Math.min(debt.remaining,Math.floor(remaining*debtShare)):0;
  const personal=strategy==='wealth'?Math.floor(remaining*.30):
    strategy==='smart'?Math.floor(remaining*(debt?.remaining>0?.30:.40)):0;
  return {covered,debtAmount,personal,saving:remaining-debtAmount-personal};
}
