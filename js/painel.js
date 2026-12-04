import {
  entrar, sair, sessaoAtual, ehResponsavel, listarPedidos, marcarAndamento, checarDeNovo,
  listarTurmas, listarDispositivos, salvarAlunos, listarHistorico,
} from './supabase.js';
import { hojeEmSaoPaulo } from './regras.js';
import { usoPorHorario, rotuloData, hhmm, somarDias, agruparPorData, datasDoFiltro, dataHoraBR } from './painel-regras.js';

const $ = (id) => document.getElementById(id);
const ROTULO_CHECAGEM = { disponivel: 'Disponível', parcial: 'Conflito parcial', conflito: 'Conflito' };
const ANDAMENTOS = ['pendente', 'entregue', 'para_amanha', 'para_depois'];
const ROTULO_ANDAMENTO = { pendente: 'Pendente', entregue: 'Entregue', para_amanha: 'Para amanhã', para_depois: 'Para depois', cancelado: 'Cancelado' };
let dispositivos = [];

function el(tag, classe, texto) {
  const e = document.createElement(tag);
  if (classe) e.className = classe;
  if (texto !== undefined) e.textContent = texto;
  return e;
}

function mostrar(mensagem, tipo) {
  const area = $('mensagens');
  if (!mensagem) { area.replaceChildren(); return; }
  area.replaceChildren(el('p', tipo, mensagem));
}

// Erro com botão para repetir a carga dos dados, sem sair do painel.
function mostrarErroComRetentar(mensagem) {
  const area = $('mensagens');
  const p = el('p', 'erro', `${mensagem} `);
  const b = botao('Tentar de novo', () => { mostrar(''); carregarTudo(); });
  p.append(b);
  area.replaceChildren(p);
}

function telas(qual) {
  for (const t of ['carregando', 'tela-entrada', 'tela-negado', 'tela-painel']) $(t).hidden = t !== qual;
}

function nomeDispositivo(codigo) {
  return dispositivos.find((d) => d.codigo === codigo)?.nome ?? codigo;
}

function filtroAndamento() {
  const v = $('f-andamento').value;
  if (v === 'ativos') return [...ANDAMENTOS];
  if (v === 'todos') return undefined;
  return v;
}

// Desativa os botões da linha enquanto a ação roda, para não disparar duas vezes.
async function acao(fazer, sucesso, acoes) {
  const botoes = acoes ? [...acoes.querySelectorAll('button')] : [];
  if (acoes?.dataset.ocupado) return;
  if (acoes) acoes.dataset.ocupado = '1';
  for (const b of botoes) b.disabled = true;
  try {
    const resultado = await fazer();
    mostrar(typeof sucesso === 'function' ? sucesso(resultado) : sucesso, 'ok');
  } catch (e) {
    mostrar(e.message, 'erro');
  } finally {
    if (acoes) delete acoes.dataset.ocupado;
    for (const b of botoes) b.disabled = false;
  }
  await carregarLista();
}

function botao(texto, aoClicar) {
  const b = el('button', 'botao', texto);
  b.type = 'button';
  b.addEventListener('click', aoClicar);
  return b;
}

// Cartão do pedido: horário à esquerda; a faixa e o selo levam a cor do andamento.
function cartaoPedido(p) {
  const c = el('article', `pedido and-${p.andamento}`);
  const hora = el('div', 'hora');
  hora.append(el('span', 'inicio', hhmm(p.inicio)), el('span', 'fim', `até ${hhmm(p.fim)}`));
  const corpo = el('div', 'corpo');
  c.append(hora, corpo);

  const cabeca = el('div', 'cabeca');
  cabeca.append(el('p', 'titulo', p.turma), el('span', `estado and-${p.andamento}`, ROTULO_ANDAMENTO[p.andamento] ?? p.andamento));
  corpo.append(cabeca, el('p', 'quem', p.professor));
  corpo.append(el('p', 'detalhe', `${nomeDispositivo(p.dispositivo)}: ${p.quantidade_reservada} de ${p.quantidade} reservados`));

  const linha = el('p', 'detalhe');
  linha.append(el('span', `selo ${p.checagem}`, ROTULO_CHECAGEM[p.checagem] ?? p.checagem));
  if (p.motivo) linha.append(el('span', 'motivo', p.motivo));
  if (p.aviso_enviado === false) {
    const aviso = el('span', 'sem-aviso', '✉!');
    aviso.title = 'Aviso por e-mail não enviado';
    aviso.setAttribute('role', 'img');
    aviso.setAttribute('aria-label', 'Aviso por e-mail não enviado');
    linha.append(aviso);
  }
  corpo.append(linha);
  if (p.observacao) corpo.append(el('p', 'obs', `Obs.: ${p.observacao}`));

  const acoes = el('div', 'acoes');
  const marcar = (valor, msg) => () => acao(() => marcarAndamento(p.id, valor), msg, acoes);
  const marca = (texto, valor, msg) => {
    const b = botao(texto, marcar(valor, msg));
    b.classList.add('marca', `and-${valor}`);
    b.setAttribute('aria-pressed', String(p.andamento === valor));
    return b;
  };
  acoes.append(marca('Entregue', 'entregue', 'Marcado como entregue.'));
  acoes.append(marca('Para amanhã', 'para_amanha', 'Marcado para amanhã.'));
  acoes.append(marca('Para depois', 'para_depois', 'Marcado para depois.'));
  acoes.append(botao('Cancelar', () => {
    if (acoes.dataset.ocupado || !window.confirm('Cancelar este pedido?')) return;
    acao(() => marcarAndamento(p.id, 'cancelado'), 'Pedido cancelado.', acoes);
  }));
  if (p.checagem === 'parcial' || p.checagem === 'conflito') {
    acoes.append(botao('Checar de novo', () => acao(() => checarDeNovo(p.id),
      (r) => `Checagem refeita: ${ROTULO_CHECAGEM[r?.checagem] ?? 'concluída'}.`, acoes)));
  }
  const historico = el('ul', 'historico');
  historico.hidden = true;
  const botaoHistorico = botao('Histórico', async () => {
    if (!historico.hidden) { historico.hidden = true; botaoHistorico.setAttribute('aria-expanded', 'false'); return; }
    botaoHistorico.disabled = true;
    try {
      const linhas = await listarHistorico(p.id);
      const itens = linhas.map((h) => {
        const de = h.de ? (ROTULO_ANDAMENTO[h.de] ?? h.de) : 'início';
        return el('li', '', `${dataHoraBR(h.em)} · ${h.por} · ${de} → ${ROTULO_ANDAMENTO[h.para] ?? h.para}`);
      });
      historico.replaceChildren(...(itens.length ? itens : [el('li', '', 'Sem mudanças registradas.')]));
      historico.hidden = false;
      botaoHistorico.setAttribute('aria-expanded', 'true');
    } catch (e) {
      mostrar(e.message, 'erro');
    } finally {
      botaoHistorico.disabled = false;
    }
  });
  botaoHistorico.setAttribute('aria-expanded', 'false');
  botaoHistorico.classList.add('discreto');
  acoes.append(botaoHistorico);
  corpo.append(acoes, historico);
  return c;
}

// Faixa de uso por horário, com uma barra por dispositivo.
function blocoUso(f) {
  const bloco = el('p', 'uso');
  bloco.append(el('span', 'uso-hora', `${f.inicio}–${f.fim}`));
  for (const d of dispositivos) {
    const usados = f.uso[d.codigo] ?? 0;
    const medidor = el('span', 'medidor');
    const barra = el('span', `barra${usados >= d.total ? ' cheia' : ''}`);
    const preenchido = el('span');
    preenchido.style.width = `${Math.min(100, Math.round((usados / d.total) * 100))}%`;
    barra.append(preenchido);
    barra.setAttribute('aria-hidden', 'true');
    medidor.append(el('span', '', d.codigo === 'ipad' ? 'iPads' : d.nome), barra, el('span', '', `${usados} de ${d.total}`));
    bloco.append(medidor);
  }
  return bloco;
}

async function carregarLista() {
  const lista = $('lista');
  try {
    const datas = datasDoFiltro($('f-de').value, $('f-ate').value, hojeEmSaoPaulo());
    $('f-de').value = datas.de;
    $('f-ate').value = datas.ate;
    const pedidos = await listarPedidos({ de: datas.de, ate: datas.ate, andamento: filtroAndamento() });
    if (pedidos.length === 0) {
      lista.replaceChildren(el('p', 'apoio', 'Nenhum pedido neste filtro.'));
      return true;
    }
    const usos = usoPorHorario(pedidos, dispositivos);
    const blocos = [];
    for (const [data, doDia] of agruparPorData(pedidos)) {
      blocos.push(el('h2', 'dia', rotuloData(data)));
      for (const f of usos.filter((u) => u.data === data)) blocos.push(blocoUso(f));
      for (const p of doDia) blocos.push(cartaoPedido(p));
    }
    lista.replaceChildren(...blocos);
    return true;
  } catch (e) {
    mostrarErroComRetentar(e.message);
    return false;
  }
}

// Carrega dispositivos (se faltarem) e a lista; erros ficam no painel, com "Tentar de novo".
async function carregarTudo() {
  try {
    if (dispositivos.length === 0) dispositivos = await listarDispositivos();
  } catch (e) {
    mostrarErroComRetentar(e.message);
    return;
  }
  await carregarLista();
}

async function carregarTurmas() {
  const turmas = await listarTurmas();
  $('lista-turmas').replaceChildren(...turmas.map((t) => {
    const linha = el('div', 'turma-linha');
    const id = `alunos-${t.ordem}`;
    const rotulo = el('span', '', t.nome);
    const campo = document.createElement('input');
    campo.type = 'number'; campo.min = '1'; campo.max = '60'; campo.step = '1'; campo.id = id;
    campo.inputMode = 'numeric';
    campo.setAttribute('aria-label', `Alunos da turma ${t.nome}`);
    campo.value = t.alunos ?? '';
    const salvar = botao('Salvar', async () => {
      const bruto = campo.value.trim();
      const n = bruto === '' ? null : Number(bruto);
      if (n !== null && (!Number.isInteger(n) || n < 1 || n > 60)) {
        mostrar('Informe de 1 a 60 alunos, ou deixe em branco.', 'erro');
        return;
      }
      try {
        await salvarAlunos(t.nome, n);
        mostrar(`Turma ${t.nome} salva.`, 'ok');
      } catch (e) {
        mostrar(e.message, 'erro');
      }
    });
    linha.append(rotulo, campo, salvar);
    return linha;
  }));
}

function aba(qual) {
  const pedidos = qual === 'pedidos';
  $('painel-pedidos').hidden = !pedidos;
  $('painel-turmas').hidden = pedidos;
  $('aba-pedidos').classList.toggle('ativa', pedidos);
  $('aba-turmas').classList.toggle('ativa', !pedidos);
  $('aba-pedidos').setAttribute('aria-selected', String(pedidos));
  $('aba-turmas').setAttribute('aria-selected', String(!pedidos));
  mostrar('');
}

async function iniciar() {
  $('botao-entrar').addEventListener('click', () => entrar().catch((e) => mostrar(e.message, 'erro')));
  for (const id of ['botao-sair', 'sair-negado']) {
    $(id).addEventListener('click', async () => { await sair(); window.location.reload(); });
  }
  $('aba-pedidos').addEventListener('click', () => aba('pedidos'));
  $('aba-turmas').addEventListener('click', () => { aba('turmas'); carregarTurmas().catch((e) => mostrar(e.message, 'erro')); });
  for (const id of ['f-de', 'f-ate', 'f-andamento']) $(id).addEventListener('change', carregarTudo);

  try {
    const sessao = await sessaoAtual();
    if (!sessao) { telas('tela-entrada'); return; }
    if (!(await ehResponsavel())) { telas('tela-negado'); return; }
    $('email-logado').textContent = sessao.user.email;
    const hoje = hojeEmSaoPaulo();
    $('f-de').value = hoje;
    $('f-ate').value = somarDias(hoje, 14);
    telas('tela-painel');
    await carregarTudo();
  } catch (e) {
    telas('tela-entrada');
    mostrar(e.message, 'erro');
  }
}

iniciar();
