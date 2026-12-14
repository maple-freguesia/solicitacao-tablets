-- =====================================================================
-- Solicitação de tablets — teste da guarda dos pedidos (migração 006)
-- Regra: os pedidos ficam até a virada do ano; a partir de 1º de janeiro, os pedidos com
-- data do ano anterior (ou mais antigos) são apagados, com o histórico.
-- Como rodar: cole o arquivo inteiro no SQL Editor do Supabase.
-- Tudo roda dentro de um DO que termina com RAISE EXCEPTION: nada fica gravado.
--   "TESTES OK: <n> verificações"             -> passou
--   "FALHAS: <k> de <n> verificações" + lista -> falhou
-- =====================================================================
do $teste$
declare
  n int := 0; k int := 0; falhas text := '';
  e constant text := 't-prof@maplebearfreguesia.com.br';
  ano date := date_trunc('year', (now() at time zone 'America/Sao_Paulo')::date)::date;
  p_velho uuid := gen_random_uuid();
  p_dezembro uuid := gen_random_uuid();
  p_janeiro uuid := gen_random_uuid();
  p_feito_antes uuid := gen_random_uuid();
  v int;
begin
  -- ================= preparação =================
  delete from public.historico;
  delete from public.pedidos;
  insert into public.pedidos (id, email, professor, turma, dispositivo, quantidade, quantidade_reservada,
                              data, inicio, fim, checagem, criado_em) values
    (p_velho,      e, 'Professor Teste', 'Year 1', 'ipad', 1, 1, ano - 400, '08:00', '09:00', 'disponivel', now() - interval '400 days'),
    (p_dezembro,   e, 'Professor Teste', 'Year 1', 'ipad', 1, 1, ano - 1,   '08:00', '09:00', 'disponivel', now() - interval '20 days'),
    (p_janeiro,    e, 'Professor Teste', 'Year 1', 'ipad', 1, 1, ano,       '08:00', '09:00', 'disponivel', now()),
    -- feito no ano passado para uma data deste ano: fica
    (p_feito_antes, e, 'Professor Teste', 'Year 1', 'ipad', 1, 1, ano + 10, '08:00', '09:00', 'disponivel', now() - interval '400 days');
  insert into public.historico (pedido_id, por, de, para) values
    (p_dezembro, e, 'pendente', 'entregue'),
    (p_janeiro, e, 'pendente', 'entregue');

  -- ================= permissões =================
  n := n + 1; if has_function_privilege('anon', 'public.limpar_ano_anterior()', 'execute')
      or has_function_privilege('authenticated', 'public.limpar_ano_anterior()', 'execute') then
    k := k + 1; falhas := falhas || E'\n- limpar_ano_anterior aberta à API'; end if;

  -- ================= limpeza =================
  v := public.limpar_ano_anterior();
  n := n + 1; if v <> 2 then k := k + 1; falhas := falhas || format(E'\n- apagou %s pedidos, esperado 2', v); end if;
  n := n + 1; if exists (select 1 from public.pedidos where id in (p_velho, p_dezembro)) then
    k := k + 1; falhas := falhas || E'\n- pedido do ano anterior ficou'; end if;
  n := n + 1; if (select count(*) from public.pedidos where id in (p_janeiro, p_feito_antes)) <> 2 then
    k := k + 1; falhas := falhas || E'\n- pedido deste ano foi apagado'; end if;
  n := n + 1; if exists (select 1 from public.historico where pedido_id = p_dezembro) then
    k := k + 1; falhas := falhas || E'\n- histórico do pedido apagado ficou'; end if;
  n := n + 1; if not exists (select 1 from public.historico where pedido_id = p_janeiro) then
    k := k + 1; falhas := falhas || E'\n- histórico de pedido deste ano foi apagado'; end if;

  -- rodar de novo não apaga mais nada
  v := public.limpar_ano_anterior();
  n := n + 1; if v <> 0 then k := k + 1; falhas := falhas || format(E'\n- segunda rodada apagou %s', v); end if;

  -- ================= agendamento =================
  n := n + 1; if not exists (select 1 from cron.job where jobname = 'tablets-guarda-anual' and active) then
    k := k + 1; falhas := falhas || E'\n- rotina tablets-guarda-anual não agendada'; end if;

  -- ================= resultado (o RAISE desfaz tudo) =================
  if k > 0 then raise exception 'FALHAS: % de % verificações%', k, n, falhas; end if;
  raise exception 'TESTES OK: % verificações', n;
end
$teste$;
