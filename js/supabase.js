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
