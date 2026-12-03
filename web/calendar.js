const DAY = 86400000;
const dateFormatter = new Intl.DateTimeFormat('es-CR', {
  day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC'
});

export function todayDate(now = new Date()) {
  return [now.getFullYear(), String(now.getMonth() + 1).padStart(2, '0'),
    String(now.getDate()).padStart(2, '0')].join('-');
}

function toKey(time) {
  return new Date(time).toISOString().slice(0, 10);
}

export function isDateKey(value) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const time = Date.parse(value);
  return value >= '1900-01-01' && value <= '9998-12-31' && Number.isFinite(time) && toKey(time) === value;
}

export function addDays(date, days) {
  return toKey(Date.parse(date) + days * DAY);
}

export function formatDate(date) {
  return dateFormatter.format(new Date(date));
}

export function normalizeSchedule(value = {}, today = todayDate()) {
  return {
    weeklyAnchor: isDateKey(value?.weeklyAnchor) ? value.weeklyAnchor : today,
    fortnightAnchor: isDateKey(value?.fortnightAnchor) ? value.fortnightAnchor : today,
    fortnightMode: ['semimonthly', 'every15', 'every14'].includes(value?.fortnightMode)
      ? value.fortnightMode : 'semimonthly',
    monthlyDay: Number.isInteger(value?.monthlyDay) && value.monthlyDay >= 1 && value.monthlyDay <= 31
      ? value.monthlyDay : 31
  };
}

export function paymentDates(year, month, frequency, schedule) {
  const first = toKey(Date.UTC(year, month, 1));
  const last = toKey(Date.UTC(year, month + 1, 0));
  if (frequency === 'monthly') {
    const day = Math.min(schedule.monthlyDay, Number(last.slice(-2)));
    return [addDays(first, day - 1)];
  }
  if (frequency === 'biweekly' && schedule.fortnightMode === 'semimonthly') {
    return [addDays(first, 14), last];
  }

  const interval = frequency === 'weekly' ? 7 : schedule.fortnightMode === 'every14' ? 14 : 15;
  const anchor = frequency === 'weekly' ? schedule.weeklyAnchor : schedule.fortnightAnchor;
  const firstOffset = (Date.parse(first) - Date.parse(anchor)) / DAY;
  const daysUntilPay = (interval - (firstOffset % interval)) % interval;
  const result = [];
  for (let date = addDays(first, daysUntilPay); date <= last; date = addDays(date, interval)) {
    result.push(date);
  }
  return result;
}

export function getPayPeriod(frequency, schedule, reference = todayDate()) {
  const date = new Date(reference);
  const year = date.getUTCFullYear();
  const month = date.getUTCMonth();
  const dates = paymentDates(year, month, frequency, schedule);
  const previous = paymentDates(year, month - 1, frequency, schedule);
  const following = paymentDates(year, month + 1, frequency, schedule);
  const start = [...previous, ...dates].reverse().find(payDate => payDate <= reference);
  const next = [...dates, ...following].find(payDate => payDate > reference);
  const payDates = dates.includes(start) ? dates : previous;
  return {
    key: `${frequency}:${start}`,
    start,
    end: addDays(next, -1),
    next,
    previous: addDays(start, -1),
    paymentsInMonth: payDates.length,
    paymentIndex: payDates.indexOf(start)
  };
}

export function monthlyShare(amount, period) {
  const { paymentIndex, paymentsInMonth } = period;
  return Math.round(amount * (paymentIndex + 1) / paymentsInMonth)
    - Math.round(amount * paymentIndex / paymentsInMonth);
}
