-- =====================================================================
-- Solicitação de tablets — teste da regra de conflito (seção 002)
-- Como rodar: cole o arquivo inteiro no SQL Editor do Supabase (depois da seção 001).
-- Tudo roda dentro de um DO que termina com RAISE EXCEPTION: nada fica gravado.
--   "TESTES OK: <n> verificações"             -> passou
--   "FALHAS: <k> de <n> verificações" + lista -> falhou
-- E-mails fictícios. O JWT simulado só leva o "sub"; e-mail e confirmação vêm de auth.users.
-- Cada caso começa apagando os pedidos (tudo é desfeito no RAISE final).
-- =====================================================================
do $teste$
declare
  n int := 0; k int := 0; falhas text := '';
  d constant text := '@maplebearfreguesia.com.br';
  u_prof uuid := gen_random_uuid();
  u_fora uuid := gen_random_uuid();
  dia date := current_date + 1;
  r public.pedidos; r2 public.pedidos; r3 public.pedidos;
  v int;
begin
  -- ================= preparação =================
  perform set_config('request.jwt.claims', '', true);
  -- os casos foram calculados com 40 iPads; o RAISE final desfaz esta troca
  update public.dispositivos set total = 40 where codigo = 'ipad';
  insert into auth.users (id, email, aud, role, email_confirmed_at) values
    (u_prof, 't-prof' || d, 'authenticated', 'authenticated', now()),
    (u_fora, 't-fora@example.com', 'authenticated', 'authenticated', now());

  -- permissões padrão (migração 005): função e tabela novas não ficam abertas à API
  execute 'create function public.teste_padrao() returns int language sql as ''select 1''';
  execute 'create table public.teste_padrao_t (x int)';
  n := n + 1; if has_function_privilege('anon', 'public.teste_padrao()', 'execute')
      or has_function_privilege('authenticated', 'public.teste_padrao()', 'execute')
      or has_table_privilege('anon', 'public.teste_padrao_t', 'select')
      or has_table_privilege('authenticated', 'public.teste_padrao_t', 'select') then
    k := k + 1; falhas := falhas || E'\n- objeto novo ficou aberto à API'; end if;

  n := n + 1; if has_function_privilege('anon', 'public.criar_pedido(text,text,text,int,date,time,time,text)', 'execute')
      or has_function_privilege('anon', 'public.ocupado(text,date,time,time,uuid)', 'execute')
      or has_function_privilege('authenticated', 'public.ocupado(text,date,time,time,uuid)', 'execute')
      or has_function_privilege('anon', 'public.resultado_checagem(int,int)', 'execute')
      or has_function_privilege('authenticated', 'public.resultado_checagem(int,int)', 'execute')
      or not has_function_privilege('authenticated', 'public.criar_pedido(text,text,text,int,date,time,time,text)', 'execute') then
    k := k + 1; falhas := falhas || E'\n- permissões de função incorretas'; end if;

  perform set_config('request.jwt.claims', json_build_object('sub', u_prof, 'role', 'authenticated')::text, true);

  -- ================= disponível, parcial, conflito (ordem de chegada) =================
  delete from public.pedidos;
  set local role authenticated;
  r := public.criar_pedido('  Professor Teste ', 'Year 1', 'ipad', 30, dia, '08:00', '09:00', null);
  reset role;
  n := n + 1; if r.checagem is distinct from 'disponivel' or r.quantidade_reservada <> 30 or r.motivo is not null then
    k := k + 1; falhas := falhas || format(E'\n- 30 iPads: %s/%s/%s', r.checagem, r.quantidade_reservada, r.motivo); end if;
  n := n + 1; if r.email is distinct from 't-prof' || d or r.professor is distinct from 'Professor Teste' then
    k := k + 1; falhas := falhas || format(E'\n- e-mail/professor gravados: %s / %s', r.email, r.professor); end if;

  set local role authenticated;
  r := public.criar_pedido('Professor Teste', 'Year 1', 'ipad', 20, dia, '08:30', '09:30', null);
  reset role;
  n := n + 1; if r.checagem is distinct from 'parcial' or r.quantidade_reservada <> 10
      or r.motivo is distinct from 'Só há 10 de 20 disponíveis nesse horário.' then
    k := k + 1; falhas := falhas || format(E'\n- parcial: %s/%s/%s', r.checagem, r.quantidade_reservada, r.motivo); end if;

  set local role authenticated;
  r := public.criar_pedido('Professor Teste', 'Year 1', 'ipad', 5, dia, '08:00', '09:00', null);
  reset role;
  n := n + 1; if r.checagem is distinct from 'conflito' or r.quantidade_reservada <> 0
      or r.motivo is distinct from 'Nenhum disponível nesse horário.' then
    k := k + 1; falhas := falhas || format(E'\n- conflito: %s/%s/%s', r.checagem, r.quantidade_reservada, r.motivo); end if;

  -- ================= horários que só se tocam (Foco 1) =================
  delete from public.pedidos;
  set local role authenticated;
  r  := public.criar_pedido('Professor Teste', 'Year 1', 'ipad', 40, dia, '08:00', '09:00', null);
  r2 := public.criar_pedido('Professor Teste', 'Year 2A', 'ipad', 40, dia, '09:00', '10:00', null);
  reset role;
  n := n + 1; if r.checagem <> 'disponivel' or r2.checagem <> 'disponivel' then
    k := k + 1; falhas := falhas || format(E'\n- 08-09 e 09-10 de 40: %s e %s', r.checagem, r2.checagem); end if;

  -- ================= pico, não soma =================
  delete from public.pedidos;
  set local role authenticated;
  r  := public.criar_pedido('Professor Teste', 'Year 1', 'ipad', 20, dia, '08:00', '09:00', null);
  r2 := public.criar_pedido('Professor Teste', 'Year 2A', 'ipad', 20, dia, '09:00', '10:00', null);
  r3 := public.criar_pedido('Professor Teste', 'Year 3', 'ipad', 20, dia, '08:00', '10:00', null);
  reset role;
  n := n + 1; if r3.checagem <> 'disponivel' or r3.quantidade_reservada <> 20 then
    k := k + 1; falhas := falhas || format(E'\n- pico 20 (não 40): %s/%s', r3.checagem, r3.quantidade_reservada); end if;

  -- ================= cancelado não ocupa =================
  delete from public.pedidos;
  set local role authenticated;
  r := public.criar_pedido('Professor Teste', 'Year 1', 'ipad', 30, dia, '08:00', '09:00', null);
  reset role;
  update public.pedidos set andamento = 'cancelado' where id = r.id;
  set local role authenticated;
  r2 := public.criar_pedido('Professor Teste', 'Year 2A', 'ipad', 40, dia, '08:00', '09:00', null);
  reset role;
  n := n + 1; if r2.checagem <> 'disponivel' or r2.quantidade_reservada <> 40 then
    k := k + 1; falhas := falhas || format(E'\n- cancelado ocupou estoque: %s/%s', r2.checagem, r2.quantidade_reservada); end if;

  -- ================= estoques separados =================
  delete from public.pedidos;
  set local role authenticated;
  r  := public.criar_pedido('Professor Teste', 'Year 1', 'samsung', 3, dia, '08:00', '09:00', null);
  r2 := public.criar_pedido('Professor Teste', 'Year 2A', 'ipad', 40, dia, '08:00', '09:00', null);
  r3 := public.criar_pedido('Professor Teste', 'Year 3', 'samsung', 1, dia, '08:00', '09:00', null);
  reset role;
  n := n + 1; if r.checagem <> 'disponivel' or r2.checagem <> 'disponivel' then
    k := k + 1; falhas := falhas || format(E'\n- estoques misturados: %s e %s', r.checagem, r2.checagem); end if;
  n := n + 1; if r3.checagem <> 'conflito' then
    k := k + 1; falhas := falhas || format(E'\n- 4º Samsung: %s, esperado conflito', r3.checagem); end if;

  -- ================= duas chamadas seguidas (Foco 2) =================
  delete from public.pedidos;
  set local role authenticated;
  r  := public.criar_pedido('Professor Teste', 'Year 1', 'ipad', 30, dia, '08:00', '09:00', null);
  r2 := public.criar_pedido('Professor Teste', 'Year 2A', 'ipad', 30, dia, '08:00', '09:00', null);
  reset role;
  select sum(quantidade_reservada) into v from public.pedidos;
  n := n + 1; if v <> 40 then k := k + 1; falhas := falhas || format(E'\n- soma reservada de dois pedidos de 30: %s, esperado 40', v); end if;

  -- ================= teto da turma: só com alunos cadastrados =================
  delete from public.pedidos;
  update public.turmas set alunos = null where nome = 'Year 1';
  set local role authenticated;
  r := public.criar_pedido('Professor Teste', 'Year 1', 'samsung', 5, dia, '08:00', '09:00', null);
  reset role;
  n := n + 1; if r.checagem is distinct from 'parcial' or r.quantidade_reservada <> 3 then
    k := k + 1; falhas := falhas || format(E'\n- Samsung 5 sem alunos: %s/%s, esperado parcial/3', r.checagem, r.quantidade_reservada); end if;

  delete from public.pedidos;
  update public.turmas set alunos = 20 where nome = 'Year 1';
  set local role authenticated;
  n := n + 1; begin
    perform public.criar_pedido('Professor Teste', 'Year 1', 'ipad', 25, dia, '08:00', '09:00', null);
    k := k + 1; falhas := falhas || E'\n- 25 acima dos 20 alunos foi aceito';
  exception when sqlstate '22023' then
    if sqlerrm <> 'A quantidade passa do número de alunos da turma (20).' then
      k := k + 1; falhas := falhas || E'\n- mensagem do teto (20): ' || sqlerrm; end if;
  end;
  reset role;

  -- ================= erros =================
  delete from public.pedidos;
  update public.turmas set alunos = 25 where nome = 'Year 5';
  set local role authenticated;
  n := n + 1; begin
    perform public.criar_pedido('Professor Teste', 'Year 5', 'ipad', 26, dia, '08:00', '09:00', null);
    k := k + 1; falhas := falhas || E'\n- 26 acima dos 25 alunos foi aceito';
  exception when sqlstate '22023' then
    if sqlerrm <> 'A quantidade passa do número de alunos da turma (25).' then
      k := k + 1; falhas := falhas || E'\n- mensagem do teto: ' || sqlerrm; end if;
  end;
  n := n + 1; begin
    perform public.criar_pedido('Professor Teste', 'Year 1', 'ipad', 5, current_date - 2, '08:00', '09:00', null);
    k := k + 1; falhas := falhas || E'\n- data passada foi aceita';
  exception when sqlstate '22023' then null; end;
  n := n + 1; begin
    perform public.criar_pedido('Professor Teste', 'Year 1', 'ipad', 5, dia, '09:00', '09:00', null);
    k := k + 1; falhas := falhas || E'\n- fim igual ao início foi aceito';
  exception when check_violation then null; end;
  reset role;

  -- ================= limites contra abuso (migração 005) =================
  set local role authenticated;
  n := n + 1; begin
    perform public.criar_pedido('Professor Teste', 'Year 1', 'ipad', 5, current_date + 366, '08:00', '09:00', null);
    k := k + 1; falhas := falhas || E'\n- data a mais de 1 ano foi aceita';
  exception when sqlstate '22023' then
    if sqlerrm <> 'Escolha uma data até 1 ano à frente.' then
      k := k + 1; falhas := falhas || E'\n- mensagem da data longe: ' || sqlerrm; end if;
  end;
  reset role;
  delete from public.pedidos;
  -- 25 pedidos nas últimas 24 h: o 26º é recusado
  insert into public.pedidos (email, professor, turma, dispositivo, quantidade, quantidade_reservada,
                              data, inicio, fim, checagem)
    select 't-prof' || d, 'Professor Teste', 'Year 1', 'samsung', 1, 0, dia + 30, '08:00', '09:00', 'conflito'
    from generate_series(1, 25);
  set local role authenticated;
  n := n + 1; begin
    perform public.criar_pedido('Professor Teste', 'Year 1', 'ipad', 1, dia, '08:00', '09:00', null);
    k := k + 1; falhas := falhas || E'\n- 26º pedido em 24 h foi aceito';
  exception when sqlstate '22023' then
    if sqlerrm <> 'Você fez muitos pedidos nas últimas 24 horas. Fale com o TI (ramal 219).' then
      k := k + 1; falhas := falhas || E'\n- mensagem do limite: ' || sqlerrm; end if;
  end;
  reset role;
  -- os mesmos 25 com mais de 24 h não contam
  update public.pedidos set criado_em = now() - interval '25 hours';
  set local role authenticated;
  n := n + 1; begin
    perform public.criar_pedido('Professor Teste', 'Year 1', 'ipad', 1, dia, '08:00', '09:00', null);
  exception when others then
    k := k + 1; falhas := falhas || E'\n- pedido recusado com pedidos antigos: ' || sqlerrm;
  end;
  reset role;
  delete from public.pedidos;

  -- ================= e-mail de fora do domínio (Foco 3) =================
  perform set_config('request.jwt.claims', json_build_object('sub', u_fora, 'role', 'authenticated')::text, true);
  set local role authenticated;
  n := n + 1; begin
    perform public.criar_pedido('Professor Teste', 'Year 1', 'ipad', 5, dia, '08:00', '09:00', null);
    k := k + 1; falhas := falhas || E'\n- e-mail de fora do domínio foi aceito';
  exception when sqlstate '42501' then null; end;
  reset role;
  select count(*) into v from public.pedidos;
  n := n + 1; if v <> 0 then k := k + 1; falhas := falhas || E'\n- pedido de e-mail de fora foi gravado'; end if;

  -- ================= resultado (o RAISE desfaz tudo) =================
  if k > 0 then raise exception 'FALHAS: % de % verificações%', k, n, falhas; end if;
  raise exception 'TESTES OK: % verificações', n;
end
$teste$;
