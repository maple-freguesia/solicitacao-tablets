// As páginas não podem ser abertas dentro de outro site (o GitHub Pages não deixa mandar o cabeçalho
// que proíbe isso): se estiver num iframe, esconde tudo e para.
if (window.top !== window.self) {
  document.documentElement.style.display = 'none';
  throw new Error('Página aberta dentro de outro site.');
}

// A chave publicável pode ficar no navegador: quem protege os dados é o RLS do banco.
const URL_SUPABASE = 'https://jjvrtnkipgkirldkkslg.supabase.co';
const CHAVE_PUBLICAVEL = 'sb_publishable_CMI4tf70Y0vTZLDZVBJH_Q_Dkb_xJbx';

export const sb = window.supabase.createClient(URL_SUPABASE, CHAVE_PUBLICAVEL, {
  auth: { flowType: 'pkce', persistSession: true, autoRefreshToken: true, detectSessionInUrl: true },
});

export async function sessaoAtual() {
  const { data, error } = await sb.auth.getSession();
  if (error) throw error;
  return data.session;
}

// Volta para esta mesma página (sem query nem hash) depois do login.
export async function entrar() {
  const { error } = await sb.auth.signInWithOAuth({
    provider: 'google',
    options: {
      redirectTo: window.location.origin + window.location.pathname,
      queryParams: { hd: 'maplebearfreguesia.com.br', prompt: 'select_account' },
    },
  });
  if (error) throw error;
}

export async function sair() {
  await sb.auth.signOut();
}

// Chama uma Edge Function com o login da pessoa. Erro vira exceção com mensagem para a tela.
export async function chamar(funcao, corpo) {
  const { data, error } = await sb.functions.invoke(funcao, { body: corpo });
  if (error) {
    const detalhe = await error.context?.json?.().catch(() => null);
    const falha = new Error(detalhe?.erro || 'Não foi possível concluir agora. Tente de novo em alguns minutos.');
    falha.status = error.context?.status ?? 0;
    throw falha;
  }
  if (data?.erro) throw new Error(data.erro);
  return data;
}

export async function listarTurmas() {
  const { data, error } = await sb.from('turmas').select('nome, ordem, alunos').order('ordem');
  if (error) throw error;
  return data;
}

export async function listarDispositivos() {
  const { data, error } = await sb.from('dispositivos').select('codigo, nome, total').order('nome');
  if (error) throw error;
  return data;
}

const SEM_ACESSO = 'Acesso só do responsável.';

function erroDoBanco(error) {
  if (error.code === '42501') return new Error(SEM_ACESSO);
  if (error.code === '22023' && error.message) return new Error(error.message);
  return new Error('Não foi possível concluir agora. Tente de novo em alguns minutos.');
}

export async function ehResponsavel() {
  const { data, error } = await sb.rpc('eh_responsavel');
  if (error) throw erroDoBanco(error);
  return data === true;
}

// andamento: lista de valores aceitos (omitida = todos).
export async function listarPedidos({ de, ate, andamento }) {
  let q = sb.from('pedidos').select('*').gte('data', de).lte('data', ate)
    .order('data').order('inicio').order('criado_em');
  if (Array.isArray(andamento)) q = q.in('andamento', andamento);
  else if (andamento) q = q.eq('andamento', andamento);
  const { data, error } = await q;
  if (error) throw erroDoBanco(error);
  return data;
}

// Mudanças de andamento de um pedido, da mais antiga para a mais nova.
export async function listarHistorico(pedidoId) {
  const { data, error } = await sb.from('historico').select('em, por, de, para')
    .eq('pedido_id', pedidoId).order('em');
  if (error) throw erroDoBanco(error);
  return data;
}

export async function marcarAndamento(id, andamento) {
  const { error } = await sb.rpc('marcar_andamento', { p_id: id, p_andamento: andamento });
  if (error) throw erroDoBanco(error);
}

export async function checarDeNovo(id) {
  const { data, error } = await sb.rpc('checar_de_novo', { p_id: id });
  if (error) throw erroDoBanco(error);
  return data;
}

// alunos = null limpa o teto. RLS que recusa devolve 0 linhas, sem erro.
export async function salvarAlunos(nome, alunos) {
  const { data, error } = await sb.from('turmas').update({ alunos }).eq('nome', nome).select('nome');
  if (error) throw erroDoBanco(error);
  if (!data || data.length === 0) throw new Error(SEM_ACESSO);
}
