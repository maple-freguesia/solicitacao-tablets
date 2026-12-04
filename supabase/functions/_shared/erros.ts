// Traduz erros do banco em respostas para o professor. TypeScript puro.

export type ErroProfessor = { status: number; erro: string };

// Nomes de regras gerados pelo Postgres a partir de banco-de-dados.sql (conferidos no banco em 04/12/2026).
// "pedidos_check1" é fim > inicio; "pedidos_check" é da reserva (feita pela função) e fica no texto genérico.
const CONFIRA = "Confira os dados do pedido.";

export function erroParaProfessor(code: string, message: string, details?: string): ErroProfessor {
  const texto = `${message ?? ""} ${details ?? ""}`;
  if (code === "42501") {
    // Só o texto em português levantado por criar_pedido passa; o do Postgres (inglês) é trocado.
    if ((message ?? "").startsWith("Use seu e-mail")) return { status: 403, erro: message };
    return { status: 403, erro: "Use seu e-mail @maplebearfreguesia.com.br." };
  }
  if (code === "22023") return { status: 400, erro: message };
  if (code === "23514") {
    if (texto.includes('"pedidos_check1"')) {
      return { status: 400, erro: "O horário final precisa ser depois do inicial." };
    }
    if (texto.includes("pedidos_quantidade_check")) return { status: 400, erro: "Informe uma quantidade de 1 a 40." };
    if (texto.includes("pedidos_observacao_check")) return { status: 400, erro: "A observação pode ter até 500 caracteres." };
    if (texto.includes("pedidos_professor_check")) return { status: 400, erro: "Informe o nome do professor/a." };
    return { status: 400, erro: CONFIRA };
  }
  if (code === "23503") {
    if (texto.includes("pedidos_turma_fkey")) return { status: 400, erro: "Escolha a turma." };
    if (texto.includes("pedidos_dispositivo_fkey")) return { status: 400, erro: "Escolha o dispositivo." };
    return { status: 400, erro: CONFIRA };
  }
  if (code === "22P02" || code === "22007" || code === "22008") return { status: 400, erro: CONFIRA };
  return { status: 500, erro: "Não foi possível registrar agora. Tente de novo em alguns minutos." };
}

export function formatoValido(b: { quantidade: number; data: string; inicio: string; fim: string }): boolean {
  const hora = /^([01]\d|2[0-3]):[0-5]\d(:[0-5]\d)?$/;
  return Number.isInteger(b.quantidade) && /^\d{4}-\d{2}-\d{2}$/.test(b.data) && hora.test(b.inicio) && hora.test(b.fim);
}
