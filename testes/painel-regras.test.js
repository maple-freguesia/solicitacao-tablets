import { test } from 'node:test';
import assert from 'node:assert/strict';
import { usoPorHorario, rotuloData, hhmm, somarDias, agruparPorData, datasDoFiltro } from '../js/painel-regras.js';

const DISP = [
  { codigo: 'ipad', nome: 'iPad', total: 40 },
  { codigo: 'samsung', nome: 'Tablet Samsung', total: 3 },
];
const p = (o) => ({ data: '2026-11-12', inicio: '09:00:00', fim: '10:00:00', dispositivo: 'ipad', quantidade_reservada: 10, andamento: 'pendente', ...o });

test('lista vazia', () => assert.deepEqual(usoPorHorario([], DISP), []));

test('soma por dispositivo no mesmo horário', () => {
  const r = usoPorHorario([p({}), p({ quantidade_reservada: 20 }), p({ dispositivo: 'samsung', quantidade_reservada: 2 })], DISP);
  assert.equal(r.length, 1);
  assert.deepEqual(r[0], { data: '2026-11-12', inicio: '09:00', fim: '10:00', uso: { ipad: 30, samsung: 2 } });
});

test('cancelados ficam de fora', () => {
  const r = usoPorHorario([p({}), p({ andamento: 'cancelado', quantidade_reservada: 25 })], DISP);
  assert.equal(r[0].uso.ipad, 10);
  assert.deepEqual(usoPorHorario([p({ andamento: 'cancelado' })], DISP), []);
});

test('dois horários e dois dias, em ordem', () => {
  const r = usoPorHorario([
    p({ data: '2026-11-13' }),
    p({ inicio: '10:00:00', fim: '11:00:00', quantidade_reservada: 5 }),
    p({}),
  ], DISP);
  assert.deepEqual(r.map((x) => `${x.data} ${x.inicio}`), ['2026-11-12 09:00', '2026-11-12 10:00', '2026-11-13 09:00']);
  assert.equal(r[1].uso.ipad, 5);
  assert.equal(r[1].uso.samsung, 0);
});

test('rótulo da data com dia da semana', () => {
  assert.equal(rotuloData('2026-11-12'), 'quinta-feira, 12/11/2026');
  assert.equal(rotuloData('2026-11-15'), 'domingo, 15/11/2026');
});

test('hhmm e somarDias', () => {
  assert.equal(hhmm('09:05:00'), '09:05');
  assert.equal(somarDias('2026-11-25', 14), '2026-12-09');
  assert.equal(somarDias('2026-12-25', 14), '2027-01-08');
});

test('agruparPorData mantém a ordem', () => {
  const g = agruparPorData([p({ data: '2026-11-12' }), p({ data: '2026-11-12' }), p({ data: '2026-11-13' })]);
  assert.deepEqual(g.map(([d, l]) => [d, l.length]), [['2026-11-12', 2], ['2026-11-13', 1]]);
});

test('datasDoFiltro: mantém datas válidas', () =>
  assert.deepEqual(datasDoFiltro('2026-11-01', '2026-11-30', '2026-11-12'), { de: '2026-11-01', ate: '2026-11-30' }));
test('datasDoFiltro: vazio volta para hoje e hoje + 14', () =>
  assert.deepEqual(datasDoFiltro('', '', '2026-11-12'), { de: '2026-11-12', ate: '2026-11-26' }));
test('datasDoFiltro: só um campo vazio', () => {
  assert.deepEqual(datasDoFiltro('', '2026-12-01', '2026-11-12'), { de: '2026-11-12', ate: '2026-12-01' });
  assert.deepEqual(datasDoFiltro('2026-11-01', undefined, '2026-11-12'), { de: '2026-11-01', ate: '2026-11-26' });
});

test('datasDoFiltro: "de" vazio e "até" no passado não inverte', () =>
  assert.deepEqual(datasDoFiltro('', '2026-11-01', '2026-12-04'), { de: '2026-11-01', ate: '2026-11-01' }));
test('datasDoFiltro: "até" vazio e "de" no futuro não inverte', () =>
  assert.deepEqual(datasDoFiltro('2026-12-30', '', '2026-12-04'), { de: '2026-12-30', ate: '2027-01-13' }));

import { dataHoraBR } from '../js/painel-regras.js';

test('dataHoraBR usa o horário de São Paulo', () => {
  assert.equal(dataHoraBR('2026-11-12T13:05:00+00:00'), '12/11/2026 10:05');
  assert.equal(dataHoraBR('lixo'), '');
});
