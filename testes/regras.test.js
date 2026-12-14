import { test } from 'node:test';
import assert from 'node:assert/strict';
import { validarPedido, hojeEmSaoPaulo } from '../js/regras.js';

const HOJE = '2026-11-11';
const valido = {
  professor: 'Maria Souza', turma: 'Year 3', dispositivo: 'ipad', quantidade: 10,
  data: '2026-11-12', inicio: '09:00', fim: '10:00', observacao: '',
};
const com = (mudanca) => validarPedido({ ...valido, ...mudanca }, HOJE);

test('pedido válido não tem erros', () => assert.deepEqual(com({}), []));

test('professor com menos de 2 letras', () => {
  assert.ok(com({ professor: ' a ' }).includes('Informe o nome do professor/a.'));
  assert.ok(com({ professor: '' }).includes('Informe o nome do professor/a.'));
});

test('turma e dispositivo obrigatórios', () => {
  assert.ok(com({ turma: '' }).includes('Escolha a turma.'));
  assert.ok(com({ dispositivo: '' }).includes('Escolha o dispositivo.'));
});

test('quantidade de 1 a 40', () => {
  for (const q of [0, 41, NaN, 2.5, null]) {
    assert.ok(com({ quantidade: q }).includes('Informe uma quantidade de 1 a 40.'), String(q));
  }
  assert.deepEqual(com({ quantidade: 40 }), []);
  assert.deepEqual(com({ quantidade: 1 }), []);
});

test('data', () => {
  assert.ok(com({ data: '' }).includes('Informe a data.'));
  assert.ok(com({ data: '2026-11-10' }).includes('A data já passou.'));
  assert.deepEqual(com({ data: '2026-11-11' }), []);
});

test('horários', () => {
  assert.ok(com({ inicio: '', fim: '' }).includes('Informe os dois horários.'));
  assert.ok(com({ inicio: '09:00', fim: '09:00' }).includes('O horário final precisa ser depois do inicial.'));
  assert.ok(com({ inicio: '10:00', fim: '09:00' }).includes('O horário final precisa ser depois do inicial.'));
});

test('observação até 500 caracteres', () => {
  assert.ok(com({ observacao: 'x'.repeat(501) }).includes('A observação pode ter até 500 caracteres.'));
  assert.deepEqual(com({ observacao: 'x'.repeat(500) }), []);
  assert.deepEqual(com({ observacao: null }), []);
});

test('várias mensagens, em ordem', () => {
  assert.deepEqual(validarPedido({}, HOJE), [
    'Informe o nome do professor/a.', 'Escolha a turma.', 'Escolha o dispositivo.',
    'Informe uma quantidade de 1 a 40.', 'Informe a data.', 'Informe os dois horários.',
  ]);
});

test('hojeEmSaoPaulo usa o fuso de São Paulo', () => {
  assert.equal(hojeEmSaoPaulo(new Date('2026-11-12T02:30:00Z')), '2026-11-11');
  assert.equal(hojeEmSaoPaulo(new Date('2026-11-12T03:30:00Z')), '2026-11-12');
});

import { textoDoResultado } from '../js/regras.js';

test('textoDoResultado: disponível, singular e plural', () => {
  assert.equal(textoDoResultado({ checagem: 'disponivel', quantidade_reservada: 1 }), 'Pedido registrado. Há 1 disponível para você.');
  assert.equal(textoDoResultado({ checagem: 'disponivel', quantidade_reservada: 12 }), 'Pedido registrado. Há 12 disponíveis para você.');
});

test('textoDoResultado: parcial e conflito', () => {
  assert.equal(textoDoResultado({ checagem: 'parcial', motivo: 'Só há 2 de 5 disponíveis nesse horário.' }),
    'Pedido registrado com conflito parcial: Só há 2 de 5 disponíveis nesse horário. O TI vai entrar em contato.');
  assert.equal(textoDoResultado({ checagem: 'conflito', motivo: 'Nenhum disponível nesse horário.' }),
    'Pedido registrado, mas não há aparelhos disponíveis nesse horário. O TI vai entrar em contato.');
});

test('data até 1 ano à frente', () => {
  assert.deepEqual(com({ data: '2027-11-11' }), []);
  assert.ok(com({ data: '2027-11-12' }).includes('Escolha uma data até 1 ano à frente.'));
  assert.ok(com({ data: '9999-12-31' }).includes('Escolha uma data até 1 ano à frente.'));
});
