import { entrar, sair, sessaoAtual, chamar, listarTurmas, listarDispositivos } from './supabase.js';
import { validarPedido, hojeEmSaoPaulo } from './regras.js';

const DOMINIO = '@maplebearfreguesia.com.br';
const $ = (id) => document.getElementById(id);
const form = $('formulario');

function mostrar(mensagens, tipo) {
  const area = $('mensagens');
  area.replaceChildren(...mensagens.map((m) => {
    const p = document.createElement('p');
    p.className = tipo;
    p.textContent = m;
    return p;
  }));
}

function telas({ carregando = false, entrada = false, formulario = false }) {
  $('carregando').hidden = !carregando;
  $('tela-entrada').hidden = !entrada;
  form.hidden = !formulario;
}

function preencher(select, itens, valor, rotulo) {
  for (const item of itens) {
    const o = document.createElement('option');
    o.value = valor(item);
    o.textContent = rotulo(item);
    select.append(o);
  }
}

async function iniciar() {
  let sessao;
  try {
    sessao = await sessaoAtual();
  } catch {
    telas({ entrada: true });
    mostrar(['Não foi possível verificar seu acesso. Tente de novo.'], 'erro');
    return;
  }
  if (!sessao) return telas({ entrada: true });

  const email = (sessao.user?.email ?? '').toLowerCase();
  if (!email.endsWith(DOMINIO)) {
    await sair().catch(() => {});
    telas({ entrada: true });
    mostrar(['E-mail errado. Use seu e-mail @maplebearfreguesia.com.br.'], 'erro');
    return;
  }

  $('email-logado').textContent = email;
  $('data').min = hojeEmSaoPaulo();
  try {
    const [turmas, dispositivos] = await Promise.all([listarTurmas(), listarDispositivos()]);
    preencher($('turma'), turmas, (t) => t.nome, (t) => t.nome);
    preencher($('dispositivo'), dispositivos, (d) => d.codigo, (d) => d.nome);
  } catch {
    telas({ entrada: true });
    mostrar(['Não foi possível carregar as turmas e os aparelhos. Tente de novo em alguns minutos.'], 'erro');
    return;
  }
  telas({ formulario: true });
}

function lerCampos() {
  const q = $('quantidade').value.trim();
  const obs = $('observacao').value.trim();
  return {
    professor: $('professor').value.trim(),
    turma: $('turma').value,
    dispositivo: $('dispositivo').value,
    quantidade: q === '' ? NaN : Number(q),
    data: $('data').value,
    inicio: $('inicio').value,
    fim: $('fim').value,
    observacao: obs === '' ? null : obs,
  };
}

function textoDoResultado(r) {
  if (r.checagem === 'disponivel') return `Pedido registrado. Há ${r.quantidade_reservada} disponíveis para você.`;
  if (r.checagem === 'parcial') return `Pedido registrado com conflito parcial: ${r.motivo} O TI vai entrar em contato.`;
  return `Pedido registrado, mas ${r.motivo} O TI vai entrar em contato.`;
}

form.addEventListener('submit', async (e) => {
  e.preventDefault();
  const campos = lerCampos();
  const erros = validarPedido(campos, hojeEmSaoPaulo());
  if (erros.length) return mostrar(erros, 'erro');

  const botao = $('botao-enviar');
  botao.disabled = true;
  mostrar([], 'erro');
  try {
    const r = await chamar('pedido', campos);
    const professor = $('professor').value;
    form.reset();
    $('professor').value = professor;
    mostrar([textoDoResultado(r)], 'ok');
  } catch (falha) {
    mostrar([falha.message], 'erro');
  } finally {
    botao.disabled = false;
  }
});

$('botao-entrar').addEventListener('click', () => {
  entrar().catch(() => mostrar(['Não foi possível abrir o login do Google. Tente de novo.'], 'erro'));
});
$('botao-sair').addEventListener('click', async () => {
  await sair().catch(() => {});
  mostrar([], 'erro');
  telas({ entrada: true });
});

iniciar();
