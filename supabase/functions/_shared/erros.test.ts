import { test } from "node:test";
import assert from "node:assert/strict";
import { erroParaProfessor, formatoValido } from "./erros.ts";

const viola = (c: string) => `new row for relation "pedidos" violates check constraint "${c}"`;

test("22023 repassa a mensagem; 42501 só repassa o texto próprio de criar_pedido", () => {
  assert.deepEqual(erroParaProfessor("42501", "Use seu e-mail @x."), { status: 403, erro: "Use seu e-mail @x." });
  assert.deepEqual(erroParaProfessor("22023", "Data no passado."), { status: 400, erro: "Data no passado." });
});

test("23514 por constraint, na mensagem ou nos detalhes", () => {
  const casos: [string, string][] = [
    ["pedidos_check1", "O horário final precisa ser depois do inicial."],
    ["pedidos_quantidade_check", "Informe uma quantidade de 1 a 40."],
    ["pedidos_observacao_check", "A observação pode ter até 500 caracteres."],
    ["pedidos_professor_check", "Informe o nome do professor/a."],
  ];
  for (const [c, erro] of casos) {
    assert.deepEqual(erroParaProfessor("23514", viola(c)), { status: 400, erro });
    assert.deepEqual(erroParaProfessor("23514", "falha", `Failing row violates "${c}"`), { status: 400, erro });
  }
  assert.deepEqual(erroParaProfessor("23514", viola("outra_check")), { status: 400, erro: "Confira os dados do pedido." });
});

test("23503 por chave estrangeira", () => {
  const fk = (c: string) => `insert or update on table "pedidos" violates foreign key constraint "${c}"`;
  assert.deepEqual(erroParaProfessor("23503", fk("pedidos_turma_fkey")), { status: 400, erro: "Escolha a turma." });
  assert.deepEqual(erroParaProfessor("23503", fk("pedidos_dispositivo_fkey")), { status: 400, erro: "Escolha o dispositivo." });
  assert.deepEqual(erroParaProfessor("23503", fk("x")), { status: 400, erro: "Confira os dados do pedido." });
});

test("erros de tipo viram 400 e o resto 500", () => {
  for (const c of ["22P02", "22007", "22008"]) {
    assert.deepEqual(erroParaProfessor(c, "invalid input syntax"), { status: 400, erro: "Confira os dados do pedido." });
  }
  assert.equal(erroParaProfessor("XX000", "boom").status, 500);
});

test("formatoValido", () => {
  const ok = { quantidade: 5, data: "2026-12-01", inicio: "08:30", fim: "09:30:00" };
  assert.equal(formatoValido(ok), true);
  assert.equal(formatoValido({ ...ok, quantidade: 2.5 }), false);
  assert.equal(formatoValido({ ...ok, data: "01/12/2026" }), false);
  assert.equal(formatoValido({ ...ok, inicio: "8:30" }), false);
  assert.equal(formatoValido({ ...ok, fim: "25:00" }), false);
});

test("regra de horário real do Postgres e regra da reserva", () => {
  assert.deepEqual(erroParaProfessor("23514", viola("pedidos_check1")), { status: 400, erro: "O horário final precisa ser depois do inicial." });
  assert.deepEqual(erroParaProfessor("23514", viola("pedidos_check")), { status: 400, erro: "Confira os dados do pedido." });
  assert.deepEqual(erroParaProfessor("23514", viola("pedidos_check10")), { status: 400, erro: "Confira os dados do pedido." });
});

test("42501: texto próprio passa, o do Postgres vira português", () => {
  assert.deepEqual(erroParaProfessor("42501", "Use seu e-mail @maplebearfreguesia.com.br."), { status: 403, erro: "Use seu e-mail @maplebearfreguesia.com.br." });
  assert.deepEqual(erroParaProfessor("42501", "permission denied for function criar_pedido"), { status: 403, erro: "Use seu e-mail @maplebearfreguesia.com.br." });
});
