import { test } from "node:test";
import assert from "node:assert/strict";
import { mensagemRfc2822, montarAviso } from "./aviso.ts";
import type { Pedido } from "./aviso.ts";

const pedido: Pedido = {
  id: "00000000-0000-0000-0000-000000000001",
  criado_em: "2026-11-30T12:00:00Z",
  email: "professor.teste@exemplo.com",
  professor: "Professor Teste",
  turma: "Year 6",
  dispositivo: "ipad",
  quantidade: 20,
  quantidade_reservada: 10,
  data: "2026-12-01",
  inicio: "08:30:00",
  fim: "09:30:00",
  observacao: "",
  checagem: "parcial",
  motivo: "Só há 10 aparelhos livres nesse horário.",
  andamento: "novo",
  aviso_enviado: false,
};
const painel = "https://painel.exemplo.com/";

function decodificarRaw(raw: string): string {
  const b64 = raw.replace(/-/g, "+").replace(/_/g, "/");
  return new TextDecoder().decode(Uint8Array.from(atob(b64), (c) => c.charCodeAt(0)));
}

test("assunto de conflito parcial", () => {
  const { assunto } = montarAviso(pedido, painel);
  assert.equal(assunto, "[Tablets] Conflito parcial — Year 6, 01/12/2026 08:30–09:30");
});

test("assunto para disponivel e conflito", () => {
  assert.match(montarAviso({ ...pedido, checagem: "disponivel" }, painel).assunto, /^\[Tablets\] Disponível — /);
  assert.match(montarAviso({ ...pedido, checagem: "conflito" }, painel).assunto, /^\[Tablets\] Conflito — /);
});

test("texto traz dispositivo, reservados, motivo e link", () => {
  const { texto } = montarAviso(pedido, painel);
  assert.ok(texto.includes("iPad"));
  assert.ok(texto.includes("Reservados: 10 de 20"));
  assert.ok(texto.includes("Só há 10 aparelhos livres"));
  assert.ok(texto.includes(painel));
});

test("observação vazia vira travessão e samsung tem nome", () => {
  const { texto } = montarAviso({ ...pedido, dispositivo: "samsung" }, painel);
  assert.ok(texto.includes("Observação: —"));
  assert.ok(texto.includes("Tablet Samsung"));
});

test("mensagem RFC 2822 em base64url com assunto codificado", () => {
  const { assunto, texto } = montarAviso(pedido, painel);
  const raw = mensagemRfc2822("a@exemplo.com", "b@exemplo.com", assunto, texto);
  assert.match(raw, /^[A-Za-z0-9_-]+$/);
  const msg = decodificarRaw(raw);
  assert.ok(msg.includes("Subject: =?UTF-8?B?"));
  assert.ok(msg.includes("From: a@exemplo.com"));
  assert.ok(msg.includes("To: b@exemplo.com"));
  const corpo = msg.split("\r\n\r\n")[1].replace(/\r\n/g, "");
  assert.equal(new TextDecoder().decode(Uint8Array.from(atob(corpo), (c) => c.charCodeAt(0))), texto);
});
