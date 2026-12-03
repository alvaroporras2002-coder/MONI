const maximum = 99_999_999_999;
export const sum = values => values.reduce((a, b) => a + b, 0);
export const remaining = (amount, lines) => amount - sum(lines.map(line => line.reserved));

export function parseAmount(raw) {
  const value = String(raw ?? '').trim();
  if (!/^\d{1,9}(?:[.,]\d{1,2})?$/.test(value)) return null;
  const [whole, fraction = ''] = value.replace(',', '.').split('.');
  const cents = Number(whole) * 100 + Number(fraction.padEnd(2, '0'));
  return cents <= maximum ? cents : null;
}

export function budget(amount, currency, rules) {
  const applicable = rules.filter(rule => rule.currency === currency);
  let rest = amount;
  const assigned = new Map();
  for (const rule of applicable.filter(rule => rule.mode === 'fixed')) {
    const reserved = Math.min(rest, rule.value);
    assigned.set(rule.id, line(rule, reserved, rule.value));
    rest -= reserved;
  }
  const flex = applicable.filter(rule => rule.mode === 'percent');
  const parts = flex.map((rule, index) => {
    const scaled = rest * rule.value;
    return { rule, index, reserved: Math.floor(scaled / 10_000), fraction: scaled % 10_000 };
  });
  const planned = Math.floor(rest * sum(flex.map(rule => rule.value)) / 10_000);
  const rounding = planned - sum(parts.map(part => part.reserved));
  const order = [...parts].sort((a, b) => b.fraction - a.fraction || a.index - b.index);
  for (const item of order.slice(0, rounding)) item.reserved += 1;
  for (const item of parts) assigned.set(item.rule.id, line(item.rule, item.reserved, item.reserved));
  return applicable.map(rule => assigned.get(rule.id));
}

function line(rule, reserved, requested) {
  return { id: rule.id, label: rule.name, category: rule.category, reserved, requested };
}

export function distributeExtra(amount, strategy, debt, goal) {
  const toDebt = strategy === 'debt' ? amount : strategy === 'split' ? Math.floor(amount * 60 / 100) : 0;
  const toGoal = strategy === 'goal' ? amount : strategy === 'split' ? amount - toDebt : 0;
  return [[debt, 'debt', 'Deuda', toDebt], [goal, 'goal', 'Ahorro', toGoal]]
    .filter(([target, , , planned]) => target && target.remaining > 0 && planned > 0)
    .map(([target, targetType, category, planned]) => ({
      id: target.id, label: target.name, category, targetType,
      limit: target.remaining, reserved: Math.min(planned, target.remaining), requested: Math.min(planned, target.remaining)
    }));
}
