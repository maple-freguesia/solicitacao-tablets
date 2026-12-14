// POST /functions/v1/pedido: registra o pedido com o login do professor e avisa por e-mail.
import { createClient } from "npm:@supabase/supabase-js@2.118.0";
import { mensagemRfc2822, montarAviso, montarConfirmacao } from "../_shared/aviso.ts";
import type { Pedido } from "../_shared/aviso.ts";
import { enviarGmail } from "../_shared/gmail.ts";
import { erroParaProfessor, formatoValido } from "../_shared/erros.ts";

declare const EdgeRuntime: { waitUntil(p: Promise<unknown>): void };

const ORIGENS = ["https://maple-freguesia.github.io", "http://localhost:5173"];

function cabecalhos(req: Request): Record<string, string> {
  const origem = req.headers.get("Origin") ?? "";
  const h: Record<string, string> = {
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
    "Content-Type": "application/json",
  };
  if (ORIGENS.includes(origem)) h["Access-Control-Allow-Origin"] = origem;
  return h;
}

function resposta(req: Request, status: number, corpo: unknown): Response {
  return new Response(JSON.stringify(corpo), { status, headers: cabecalhos(req) });
}

async function avisar(p: Pedido): Promise<void> {
  try {
    const para = Deno.env.get("AVISO_PARA") ?? "";
    const { assunto, texto } = montarAviso(p, Deno.env.get("PAINEL_URL") ?? "");
    await enviarGmail(mensagemRfc2822(para, para, assunto, texto));
    const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    const { error } = await admin.rpc("marcar_aviso", { p_id: p.id });
    if (error) throw new Error(error.code ?? "marcar_aviso");
  } catch (e) {
    console.error("Falha no aviso do pedido", p.id, e instanceof Error ? e.message : "erro");
  }
}

// Confirmação para o professor, no e-mail da escola com que ele entrou. Falha aqui não afeta o pedido.
async function confirmar(p: Pedido): Promise<void> {
  try {
    const de = Deno.env.get("AVISO_PARA") ?? "";
    const { assunto, texto } = montarConfirmacao(p);
    await enviarGmail(mensagemRfc2822(de, p.email, assunto, texto));
  } catch (e) {
    console.error("Falha na confirmação ao professor", p.id, e instanceof Error ? e.message : "erro");
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cabecalhos(req) });
  if (req.method !== "POST") return resposta(req, 405, { erro: "Método não permitido." });

  let b: Record<string, unknown>;
  try {
    b = await req.json();
  } catch {
    return resposta(req, 400, { erro: "Corpo da requisição inválido." });
  }
  const textos = ["professor", "turma", "dispositivo", "data", "inicio", "fim"];
  const valido = b && typeof b === "object" &&
    textos.every((k) => typeof b[k] === "string") &&
    typeof b.quantidade === "number" &&
    (b.observacao === undefined || b.observacao === null || typeof b.observacao === "string");
  if (!valido) return resposta(req, 400, { erro: "Preencha todos os campos do pedido." });
  if (!formatoValido(b as { quantidade: number; data: string; inicio: string; fim: string })) {
    return resposta(req, 400, { erro: "Confira os dados do pedido." });
  }

  const autorizacao = req.headers.get("Authorization") ?? "";
  if (!autorizacao.startsWith("Bearer ")) {
    return resposta(req, 401, { erro: "Entre com seu e-mail da escola para fazer o pedido." });
  }

  const usuario = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: autorizacao } },
  });
  const { data, error } = await usuario.rpc("criar_pedido", {
    p_professor: b.professor,
    p_turma: b.turma,
    p_dispositivo: b.dispositivo,
    p_quantidade: b.quantidade,
    p_data: b.data,
    p_inicio: b.inicio,
    p_fim: b.fim,
    p_observacao: (b.observacao as string | null | undefined) || null,
  });

  if (error) {
    const r = erroParaProfessor(error.code ?? "", error.message ?? "", error.details ?? "");
    if (r.status === 500) console.error("Falha ao criar pedido", error.code ?? "sem código");
    return resposta(req, r.status, { erro: r.erro });
  }

  const pedido = data as Pedido;
  EdgeRuntime.waitUntil(Promise.all([avisar(pedido), confirmar(pedido)]));
  return resposta(req, 200, {
    id: pedido.id,
    checagem: pedido.checagem,
    quantidade_reservada: pedido.quantidade_reservada,
    motivo: pedido.motivo,
  });
});
