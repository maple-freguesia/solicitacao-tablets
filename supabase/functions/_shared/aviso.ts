// Monta o aviso por e-mail de um pedido. TypeScript puro, sem APIs do Deno.

export type Pedido = {
  id: string;
  criado_em: string;
  email: string;
  professor: string;
  turma: string;
  dispositivo: string;
  quantidade: number;
  quantidade_reservada: number;
  data: string; // aaaa-mm-dd
  inicio: string; // HH:MM:SS
  fim: string; // HH:MM:SS
  observacao: string | null;
  checagem: "disponivel" | "parcial" | "conflito";
  motivo: string | null;
  andamento: string;
  aviso_enviado: boolean;
};

const NOMES_DISPOSITIVO: Record<string, string> = {
  ipad: "iPad",
  samsung: "Tablet Samsung",
};

const TEXTO_CHECAGEM: Record<Pedido["checagem"], string> = {
  disponivel: "Disponível",
  parcial: "Conflito parcial",
  conflito: "Conflito",
};

function dataBr(d: string): string {
  const [a, m, dia] = d.slice(0, 10).split("-");
  return `${dia}/${m}/${a}`;
}

function hora(t: string): string {
  return t.slice(0, 5);
}

function paraBase64(bytes: Uint8Array): string {
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin);
}

export function montarAviso(p: Pedido, painelUrl: string): { assunto: string; texto: string } {
  const assunto = `[Tablets] ${TEXTO_CHECAGEM[p.checagem]} — ${p.turma}, ${dataBr(p.data)} ${hora(p.inicio)}–${hora(p.fim)}`;
  const linhas = [
    `Professor: ${p.professor}`,
    `E-mail: ${p.email}`,
    `Turma: ${p.turma}`,
    `Dispositivo: ${NOMES_DISPOSITIVO[p.dispositivo] ?? p.dispositivo}`,
    `Pedidos: ${p.quantidade}`,
    `Reservados: ${p.quantidade_reservada} de ${p.quantidade}`,
    `Data: ${dataBr(p.data)}`,
    `Horário: ${hora(p.inicio)}–${hora(p.fim)}`,
    `Observação: ${p.observacao && p.observacao.trim() ? p.observacao : "—"}`,
  ];
  if (p.motivo) linhas.push(`Motivo: ${p.motivo}`);
  linhas.push("", `Painel: ${painelUrl}`);
  return { assunto, texto: linhas.join("\n") };
}

export function mensagemRfc2822(de: string, para: string, assunto: string, texto: string): string {
  const enc = new TextEncoder();
  const corpo = (paraBase64(enc.encode(texto)).match(/.{1,76}/g) ?? []).join("\r\n");
  const mensagem = [
    `From: ${de}`,
    `To: ${para}`,
    `Subject: =?UTF-8?B?${paraBase64(enc.encode(assunto))}?=`,
    "MIME-Version: 1.0",
    "Content-Type: text/plain; charset=UTF-8",
    "Content-Transfer-Encoding: base64",
    "",
    corpo,
  ].join("\r\n");
  return paraBase64(enc.encode(mensagem)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
