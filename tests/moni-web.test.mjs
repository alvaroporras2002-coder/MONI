import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { budget, distributeExtra, parseAmount, remaining } from '../web/planning.js';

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
  assert.deepEqual(distributeExtra(4000000, 'split', debt, goal).map(item => item.reserved), [2000000, 1600000]);
  assert.deepEqual(distributeExtra(4000000, 'split'), []);
});

test('acepta decimales y rechaza entradas ambiguas', () => {
  assert.equal(parseAmount('40,50'), 4050);
  assert.equal(parseAmount('40.5'), 4050);
  assert.equal(parseAmount('40.000'), null);
  assert.equal(parseAmount('-40,50'), null);
});
