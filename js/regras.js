// Regras puras do formulário (sem acesso a tela nem a rede), testadas em testes/regras.test.js.

// Data de hoje em São Paulo, no formato AAAA-MM-DD.
export function hojeEmSaoPaulo(agora = new Date()) {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Sao_Paulo' }).format(agora);
}

// Devolve as mensagens de erro, em ordem; lista vazia se estiver tudo certo.
export function validarPedido(campos, hojeIso) {
  const c = campos ?? {};
  const erros = [];
  const letras = String(c.professor ?? '').replace(/[^\p{L}]/gu, '');

  if (letras.length < 2) erros.push('Informe o nome do professor/a.');
  if (!c.turma) erros.push('Escolha a turma.');
  if (!c.dispositivo) erros.push('Escolha o dispositivo.');
  if (!Number.isInteger(c.quantidade) || c.quantidade < 1 || c.quantidade > 40) {
    erros.push('Informe uma quantidade de 1 a 40.');
  }
  if (!c.data) erros.push('Informe a data.');
  else if (c.data < hojeIso) erros.push('A data já passou.');
  if (!c.inicio || !c.fim) erros.push('Informe os dois horários.');
  else if (c.fim <= c.inicio) erros.push('O horário final precisa ser depois do inicial.');
  if (String(c.observacao ?? '').length > 500) erros.push('A observação pode ter até 500 caracteres.');
  return erros;
}

// Texto mostrado ao professor depois do envio, conforme a checagem do banco.
export function textoDoResultado(r) {
  if (r.checagem === 'disponivel') {
    const n = r.quantidade_reservada;
    return `Pedido registrado. ${n === 1 ? 'Há 1 disponível' : `Há ${n} disponíveis`} para você.`;
  }
  if (r.checagem === 'parcial') return `Pedido registrado com conflito parcial: ${r.motivo} O TI vai entrar em contato.`;
  return 'Pedido registrado, mas não há aparelhos disponíveis nesse horário. O TI vai entrar em contato.';
}
