/* Create the same report the user sees, with a real, downloadable PDF. */
const cleanPdfText = value => String(value ?? '')
  .replace(/[\r\n\u0000-\u001f]/g, ' ')
  .replace(/[^\u0020-\u00ff]/g, '?')
  .replace(/[\\()]/g, '\\$&');

function dateFrom(value) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return null;
  const [year, month, day] = value.split('-').map(Number);
  const date = new Date(Date.UTC(year, month - 1, day));
  return date.getUTCFullYear() === year && date.getUTCMonth() === month - 1 && date.getUTCDate() === day ? date : null;
}
const dayString = date => date.toISOString().slice(0, 10);
const shift = (date, days) => new Date(date.getTime() + days * 86400000);

export function reportInterval(value, period) {
  const day = dateFrom(value);
  if (!day) return null;
  const year = day.getUTCFullYear();
  const month = day.getUTCMonth();
  const second = day.getUTCDate() > 15;
  const start = period === 'week' ? shift(day, -((day.getUTCDay() + 6) % 7)) :
    new Date(Date.UTC(year, month, period === 'half' && second ? 16 : 1));
  const end = period === 'week' ? shift(start, 7) : period === 'half' && !second ?
    new Date(Date.UTC(year, month, 16)) : new Date(Date.UTC(year, month + 1, 1));
  return { start: dayString(start), end: dayString(shift(end, -1)), before: dayString(shift(start, -1)) };
}

export function reportTotals(rows) {
  return rows.reduce((totals, row) => {
    if (row.type === 'income' || row.type === 'extra') {
      totals.income += row.amount;
      totals.savings += (row.lines ?? []).filter(line => line.targetType === 'goal' || ['emergency','investment'].includes(line.bucket))
        .reduce((amount, line) => amount + line.reserved, 0);
      totals.reserved += (row.lines ?? []).reduce((amount, line) => amount + line.reserved, 0);
    } else if (row.type === 'expense' || row.type === 'debt') {
      totals.spending += row.amount;
      if (['emergency','investment'].includes(row.bucket)) totals.savings -= row.amount;
      const key = row.category || (row.type === 'debt' ? 'Deuda' : 'Otro');
      totals.categories.set(key, (totals.categories.get(key) || 0) + row.amount);
    } else if (row.type === 'goal') totals.savings += row.amount;
    else if (row.type === 'withdrawal') totals.savings -= row.amount;
    return totals;
  }, { income:0, spending:0, savings:0, reserved:0, categories:new Map() });
}

export function makeReportPdf({ title, period, currency, totals, rows }) {
  const objects = ['', '', '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>'];
  const pages = [];
  const rowsPerPage = 23;
  for (let page = 0; page < Math.max(1, Math.ceil(rows.length / rowsPerPage)); page++) {
    let stream = '0.063 0.102 0.173 rg\n';
    const draw = (text,x,y,size=10,bold=false) => {
      stream += `BT /F${bold ? '2' : '1'} ${size} Tf 1 0 0 1 ${x} ${y} Tm (${cleanPdfText(text)}) Tj ET\n`;
    };
    draw('MONI', 44, 794, 12, true);
    draw(title, 44, 753, 29, true);
    draw(`${period}  |  ${currency}`, 44, 726, 11);
    draw('Concepto', 44, 689, 10, true);
    draw('Monto', 428, 689, 10, true);
    totals.forEach(([label,value],i) => {
      draw(label,44,663 - i*21);
      draw(value,428,663 - i*21,10,true);
    });
    draw('Movimientos registrados',44,542,13,true);
    const items = rows.slice(page*rowsPerPage, (page+1)*rowsPerPage);
    if (!items.length) draw('Sin movimientos en este período.',44,517);
    items.forEach(([date,label,value],i) => {
      draw(date,44,517-i*19,9);
      draw(label.slice(0,49),113,517-i*19,9);
      draw(value,428,517-i*19,9);
    });
    draw(`Fuente: movimientos registrados  |  Página ${page + 1}`,44,45,9);
    const pageID = objects.length + 1;
    pages.push(pageID);
    objects.push(`<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents ${pageID + 1} 0 R >>`);
    objects.push(`<< /Length ${stream.length} >>\nstream\n${stream}endstream`);
  }

  objects[0] = '<< /Type /Catalog /Pages 2 0 R >>';
  objects[1] = `<< /Type /Pages /Kids [${pages.map(page => page + ' 0 R').join(' ')}] /Count ${pages.length} >>`;
  let pdf = '%PDF-1.4\n';
  const offsets = objects.map((object,i) => {
    const pos = pdf.length;
    pdf += `${i + 1} 0 obj\n${object}\nendobj\n`;
    return pos;
  });
  const startxref = pdf.length;
  pdf += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
  for (const pos of offsets) pdf += String(pos).padStart(10,'0') + ' 00000 n \n';
  pdf += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${startxref}\n%%EOF\n`;
  return Uint8Array.from(pdf, char => char.charCodeAt(0));
}
