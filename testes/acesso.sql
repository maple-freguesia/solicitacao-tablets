-- =====================================================================
-- Solicitação de tablets — teste das regras de acesso (seção 001)
-- Como rodar: cole o arquivo inteiro no SQL Editor do Supabase.
-- Tudo roda dentro de um DO que termina com RAISE EXCEPTION: nada fica gravado.
-- Pode rodar com pedidos reais no banco: eles são tirados só dentro da transação.
--   "TESTES OK: <n> verificações"             -> passou
--   "FALHAS: <k> de <n> verificações" + lista -> falhou
-- Todos os e-mails são fictícios.
-- O JWT simulado só leva o "sub" (id do usuário). E-mail e confirmação vêm da linha
-- em auth.users (email, email_confirmed_at). user_metadata do JWT é ignorado de propósito:
-- o usuário pode alterá-lo.
-- =====================================================================
do $teste$
declare
  n int := 0; k int := 0; falhas text := '';
  d constant text := '@maplebearfreguesia.com.br';
  u_prof uuid := gen_random_uuid();
  u_resp uuid := gen_random_uuid();
  v int; v_txt text; v_ped uuid; u_caso uuid; v_turmas int;
  v_a uuid; v_b uuid; v_c uuid; v_d uuid; v_chk text;
  caso record;
begin
  -- ================= preparação =================
  perform set_config('request.jwt.claims', '', true);
  -- o teste conta linhas: começa de pedidos, histórico e alunos vazios dentro da transação
  -- (o RAISE final desfaz isto, então os dados reais voltam intactos)
  delete from public.historico;
  delete from public.pedidos;
  update public.turmas set alunos = null;
  insert into auth.users (id, email, aud, role, email_confirmed_at) values
    (u_prof, 't-prof' || d, 'authenticated', 'authenticated', now()),
    (u_resp, 't-resp' || d, 'authenticated', 'authenticated', now());

  insert into public.responsaveis (email) values ('t-resp' || d);
  insert into public.pedidos (id, email, professor, turma, dispositivo, quantidade, quantidade_reservada,
                              data, inicio, fim, checagem)
    values (gen_random_uuid(), 't-prof' || d, 'Professor Teste', 'Year 1', 'ipad', 5, 5,
            current_date + 1, '08:00', '09:00', 'disponivel')
    returning id into v_ped;
  insert into public.historico (pedido_id, por, de, para) values (v_ped, 't-resp' || d, 'pendente', 'entregue');

  -- ================= dados iniciais e regras gravadas =================
  n := n + 1; select total into v from public.dispositivos where codigo = 'ipad';
  if v is distinct from 37 then k := k + 1; falhas := falhas || E'\n- estoque de iPad diferente de 37'; end if;
  n := n + 1; select total into v from public.dispositivos where codigo = 'samsung';
  if v is distinct from 3 then k := k + 1; falhas := falhas || E'\n- estoque de Samsung diferente de 3'; end if;
  -- os cenários abaixo foram calculados com 40 iPads; o RAISE final desfaz esta troca
  update public.dispositivos set total = 40 where codigo = 'ipad';
  -- a lista de turmas muda a cada ano: o teste só exige que exista e que a ordem não se repita
  n := n + 1; select count(*) into v_turmas from public.turmas;
  if v_turmas = 0 or exists (select 1 from public.turmas group by ordem having count(*) > 1) then
    k := k + 1; falhas := falhas || E'\n- turmas vazias ou com ordem repetida'; end if;

  n := n + 1; begin
    insert into public.responsaveis (email) values ('T-Maius' || d);
    k := k + 1; falhas := falhas || E'\n- responsável com maiúsculas foi aceito';
  exception when check_violation then null; end;

  n := n + 1; begin
    insert into public.pedidos (email, professor, turma, dispositivo, quantidade, quantidade_reservada,
                                data, inicio, fim, checagem)
      values ('t-prof' || d, 'Professor Teste', 'Year 1', 'ipad', 5, 5, current_date, '10:00', '09:00', 'disponivel');
    k := k + 1; falhas := falhas || E'\n- pedido com fim antes do início foi aceito';
  exception when check_violation then null; end;

  n := n + 1; begin
    insert into public.pedidos (email, professor, turma, dispositivo, quantidade, quantidade_reservada,
                                data, inicio, fim, checagem)
      values ('t-prof' || d, 'Professor Teste', 'Year 1', 'ipad', 5, 6, current_date, '08:00', '09:00', 'disponivel');
    k := k + 1; falhas := falhas || E'\n- reservada maior que quantidade foi aceita';
  exception when check_violation then null; end;

  n := n + 1; if exists (select 1 from pg_tables where schemaname = 'public'
      and tablename in ('dispositivos', 'turmas', 'responsaveis', 'pedidos', 'historico') and not rowsecurity) then
    k := k + 1; falhas := falhas || E'\n- tabela sem RLS'; end if;

  n := n + 1; if has_table_privilege('anon', 'public.pedidos', 'select')
      or has_table_privilege('anon', 'public.turmas', 'select')
      or has_table_privilege('anon', 'public.dispositivos', 'select')
      or has_table_privilege('anon', 'public.historico', 'select')
      or has_table_privilege('authenticated', 'public.responsaveis', 'select')
      or has_table_privilege('authenticated', 'public.pedidos', 'insert')
      or has_table_privilege('authenticated', 'public.pedidos', 'update')
      or has_table_privilege('authenticated', 'public.pedidos', 'delete')
      or has_table_privilege('authenticated', 'public.historico', 'insert') then
    k := k + 1; falhas := falhas || E'\n- permissões de tabela largas demais'; end if;

  n := n + 1; if has_function_privilege('anon', 'public.eh_responsavel()', 'execute')
      or has_function_privilege('anon', 'public.email_da_escola()', 'execute') then
    k := k + 1; falhas := falhas || E'\n- anon executa função de acesso'; end if;

  -- ================= anon =================
  set local role anon;
  foreach v_txt in array array['pedidos', 'turmas', 'dispositivos'] loop
    n := n + 1; begin
      execute format('select count(*) from public.%I', v_txt);
      k := k + 1; falhas := falhas || format(E'\n- anon leu %s', v_txt);
    exception when insufficient_privilege then null; end;
  end loop;
  reset role;

  -- ================= professor da escola (verificado) =================
  perform set_config('request.jwt.claims', json_build_object('sub', u_prof, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into v from public.turmas;
  n := n + 1; if v <> v_turmas then k := k + 1; falhas := falhas || format(E'\n- professor viu %s turmas, esperado %s', v, v_turmas); end if;
  select count(*) into v from public.dispositivos;
  n := n + 1; if v <> 2 then k := k + 1; falhas := falhas || format(E'\n- professor viu %s dispositivos, esperado 2', v); end if;
  select count(*) into v from public.pedidos;
  n := n + 1; if v <> 0 then k := k + 1; falhas := falhas || format(E'\n- professor viu %s pedidos, esperado 0', v); end if;
  select count(*) into v from public.historico;
  n := n + 1; if v <> 0 then k := k + 1; falhas := falhas || format(E'\n- professor viu %s linhas de histórico, esperado 0', v); end if;
  n := n + 1; if public.eh_responsavel() then k := k + 1; falhas := falhas || E'\n- professor é responsável'; end if;

  update public.turmas set alunos = 10 where nome = 'Year 1';
  reset role;
  select count(*) into v from public.turmas where alunos is not null;
  n := n + 1; if v <> 0 then k := k + 1; falhas := falhas || E'\n- professor alterou alunos de turma'; end if;

  set local role authenticated;
  n := n + 1; begin
    insert into public.pedidos (email, professor, turma, dispositivo, quantidade, quantidade_reservada,
                                data, inicio, fim, checagem)
      values ('t-prof' || d, 'Professor Teste', 'Year 1', 'ipad', 1, 1, current_date, '08:00', '09:00', 'disponivel');
    k := k + 1; falhas := falhas || E'\n- insert direto em pedidos foi aceito';
  exception when insufficient_privilege then null; end;
  reset role;

  -- ================= responsável (verificado) =================
  perform set_config('request.jwt.claims', json_build_object('sub', u_resp, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into v from public.pedidos;
  n := n + 1; if v <> 1 then k := k + 1; falhas := falhas || format(E'\n- responsável viu %s pedidos, esperado 1', v); end if;
  select count(*) into v from public.historico;
  n := n + 1; if v <> 1 then k := k + 1; falhas := falhas || format(E'\n- responsável viu %s linhas de histórico, esperado 1', v); end if;
  update public.turmas set alunos = 10 where nome = 'Year 1';
  reset role;
  select count(*) into v from public.turmas where alunos = 10;
  n := n + 1; if v <> 1 then k := k + 1; falhas := falhas || E'\n- responsável não conseguiu alterar alunos'; end if;

  set local role authenticated;
  n := n + 1; begin
    perform 1 from public.responsaveis;
    k := k + 1; falhas := falhas || E'\n- authenticated leu responsaveis';
  exception when insufficient_privilege then null; end;
  reset role;

  -- ================= ações do painel (seção 003) =================
  -- pedido A (30, pendente) na frente; B (40) logo depois do mesmo horário, parcial com 10;
  -- C (40) sozinho em outro dia, disponível.
  insert into public.pedidos (id, email, professor, turma, dispositivo, quantidade, quantidade_reservada,
                              data, inicio, fim, checagem)
    values (gen_random_uuid(), 't-prof' || d, 'Professor Teste', 'Year 1', 'ipad', 30, 30,
            current_date + 2, '10:00', '11:00', 'disponivel')
    returning id into v_a;
  insert into public.pedidos (id, email, professor, turma, dispositivo, quantidade, quantidade_reservada,
                              data, inicio, fim, checagem, motivo)
    values (gen_random_uuid(), 't-prof' || d, 'Professor Teste', 'Year 2A', 'ipad', 40, 10,
            current_date + 2, '10:00', '11:00', 'parcial', 'Só há 10 de 40 disponíveis nesse horário.')
    returning id into v_b;
  insert into public.pedidos (id, email, professor, turma, dispositivo, quantidade, quantidade_reservada,
                              data, inicio, fim, checagem)
    values (gen_random_uuid(), 't-prof' || d, 'Professor Teste', 'Year 3', 'ipad', 40, 40,
            current_date + 3, '10:00', '11:00', 'disponivel')
    returning id into v_c;

  -- permissões das funções
  n := n + 1; if not has_function_privilege('authenticated', 'public.marcar_andamento(uuid, text)', 'execute')
      or not has_function_privilege('authenticated', 'public.checar_de_novo(uuid)', 'execute')
      or has_function_privilege('anon', 'public.marcar_andamento(uuid, text)', 'execute')
      or has_function_privilege('anon', 'public.checar_de_novo(uuid)', 'execute') then
    k := k + 1; falhas := falhas || E'\n- grants de marcar_andamento/checar_de_novo incorretos'; end if;
  n := n + 1; if has_function_privilege('authenticated', 'public.marcar_aviso(uuid)', 'execute')
      or has_function_privilege('anon', 'public.marcar_aviso(uuid)', 'execute')
      or not has_function_privilege('service_role', 'public.marcar_aviso(uuid)', 'execute') then
    k := k + 1; falhas := falhas || E'\n- grants de marcar_aviso incorretos (só service_role)'; end if;

  -- professor não pode usar as ações
  perform set_config('request.jwt.claims', json_build_object('sub', u_prof, 'role', 'authenticated')::text, true);
  set local role authenticated;
  n := n + 1; begin perform public.marcar_andamento(v_a, 'entregue'); v_txt := 'sem erro';
  exception when others then v_txt := sqlstate; end;
  if v_txt is distinct from '42501' then k := k + 1; falhas := falhas || E'\n- professor executou marcar_andamento: ' || v_txt; end if;
  n := n + 1; begin perform public.checar_de_novo(v_b); v_txt := 'sem erro';
  exception when others then v_txt := sqlstate; end;
  if v_txt is distinct from '42501' then k := k + 1; falhas := falhas || E'\n- professor executou checar_de_novo: ' || v_txt; end if;
  -- authenticated (mesmo responsável) não executa marcar_aviso
  n := n + 1; begin perform public.marcar_aviso(v_a); v_txt := 'sem erro';
  exception when others then v_txt := sqlstate; end;
  if v_txt is distinct from '42501' then k := k + 1; falhas := falhas || E'\n- authenticated executou marcar_aviso: ' || v_txt; end if;
  reset role;
  n := n + 1; select andamento into v_txt from public.pedidos where id = v_a;
  if v_txt <> 'pendente' then k := k + 1; falhas := falhas || E'\n- professor alterou o andamento'; end if;

  -- responsável usa as ações
  perform set_config('request.jwt.claims', json_build_object('sub', u_resp, 'role', 'authenticated')::text, true);
  set local role authenticated;
  n := n + 1; begin perform public.marcar_aviso(v_a); v_txt := 'sem erro';
  exception when others then v_txt := sqlstate; end;
  if v_txt is distinct from '42501' then k := k + 1; falhas := falhas || E'\n- responsável (authenticated) executou marcar_aviso: ' || v_txt; end if;

  perform public.marcar_andamento(v_a, 'entregue');
  reset role;
  n := n + 1; select andamento into v_txt from public.pedidos where id = v_a;
  if v_txt <> 'entregue' then k := k + 1; falhas := falhas || E'\n- andamento não virou entregue'; end if;
  n := n + 1; select count(*) into v from public.historico
    where pedido_id = v_a and de = 'pendente' and para = 'entregue' and por = 't-resp' || d;
  if v <> 1 then k := k + 1; falhas := falhas || E'\n- histórico da mudança pendente -> entregue ausente ou com "por" errado'; end if;

  set local role authenticated;
  n := n + 1; begin perform public.marcar_andamento(v_a, 'xyz'); v_txt := 'sem erro';
  exception when others then v_txt := sqlstate; end;
  if v_txt is distinct from '22023' then k := k + 1; falhas := falhas || E'\n- andamento inválido: ' || v_txt; end if;
  n := n + 1; begin perform public.marcar_andamento(gen_random_uuid(), 'entregue'); v_txt := 'sem erro';
  exception when others then v_txt := sqlstate; end;
  if v_txt is distinct from '22023' then k := k + 1; falhas := falhas || E'\n- pedido inexistente em marcar_andamento: ' || v_txt; end if;
  n := n + 1; begin perform public.checar_de_novo(gen_random_uuid()); v_txt := 'sem erro';
  exception when others then v_txt := sqlstate; end;
  if v_txt is distinct from '22023' then k := k + 1; falhas := falhas || E'\n- pedido inexistente em checar_de_novo: ' || v_txt; end if;
  reset role;
  n := n + 1; select andamento into v_txt from public.pedidos where id = v_a;
  if v_txt <> 'entregue' then k := k + 1; falhas := falhas || E'\n- andamento inválido alterou o pedido'; end if;

  -- checar_de_novo: o pedido não conta contra si mesmo (C, 40 sozinho, continua disponível)
  set local role authenticated;
  select checagem, quantidade_reservada, motivo into v_chk, v, v_txt from public.checar_de_novo(v_c);
  reset role;
  n := n + 1; if v_chk is distinct from 'disponivel' or v is distinct from 40 or v_txt is not null then
    k := k + 1; falhas := falhas || format(E'\n- pedido sozinho contou contra si mesmo: %s/%s/%s', v_chk, v, v_txt); end if;

  -- com A ainda na frente (30), B continua parcial com 10
  set local role authenticated;
  select checagem, quantidade_reservada, motivo into v_chk, v, v_txt from public.checar_de_novo(v_b);
  reset role;
  n := n + 1; if v_chk is distinct from 'parcial' or v is distinct from 10
      or v_txt is distinct from 'Só há 10 de 40 disponíveis nesse horário.' then
    k := k + 1; falhas := falhas || format(E'\n- B deveria seguir parcial/10: %s/%s/%s', v_chk, v, v_txt); end if;

  -- cancelado o pedido de 30 da frente, B passa a disponível com 40
  set local role authenticated;
  perform public.marcar_andamento(v_a, 'cancelado');
  select checagem, quantidade_reservada, motivo into v_chk, v, v_txt from public.checar_de_novo(v_b);
  reset role;
  n := n + 1; if v_chk is distinct from 'disponivel' or v is distinct from 40 or v_txt is not null then
    k := k + 1; falhas := falhas || format(E'\n- B deveria virar disponível/40: %s/%s/%s', v_chk, v, v_txt); end if;
  n := n + 1; select checagem || '/' || quantidade_reservada into v_txt from public.pedidos where id = v_b;
  if v_txt <> 'disponivel/40' then k := k + 1; falhas := falhas || E'\n- checar_de_novo não regravou o pedido'; end if;

  -- pedido cancelado não é checado de novo
  set local role authenticated;
  n := n + 1; begin perform public.checar_de_novo(v_a); v_txt := 'sem erro';
  exception when others then v_txt := sqlstate || ' ' || sqlerrm; end;
  reset role;
  if v_txt is distinct from '22023 Pedido cancelado.' then k := k + 1; falhas := falhas || E'\n- checar_de_novo em cancelado: ' || v_txt; end if;

  -- reativar o pedido cancelado A (30): B já ficou com os 40, então A volta sem estoque
  set local role authenticated;
  perform public.marcar_andamento(v_a, 'pendente');
  reset role;
  n := n + 1; select checagem || '/' || quantidade_reservada || '/' || andamento into v_txt
    from public.pedidos where id = v_a;
  if v_txt <> 'conflito/0/pendente' then k := k + 1; falhas := falhas || E'
- reativação de A: ' || v_txt; end if;
  n := n + 1; select coalesce(sum(quantidade_reservada), 0) into v from public.pedidos
    where dispositivo = 'ipad' and data = current_date + 2 and andamento <> 'cancelado';
  if v > 40 then k := k + 1; falhas := falhas || format(E'
- reativação reservou %s de 40 iPads', v); end if;
  n := n + 1; select count(*) into v from public.historico
    where pedido_id = v_a and de = 'cancelado' and para = 'pendente' and por = 't-resp' || d;
  if v <> 1 then k := k + 1; falhas := falhas || E'
- histórico da reativação ausente'; end if;

  -- reativação que cabe: D (20) cancelado, sozinho no horário, volta disponível com tudo
  insert into public.pedidos (id, email, professor, turma, dispositivo, quantidade, quantidade_reservada,
                              data, inicio, fim, checagem, andamento)
    values (gen_random_uuid(), 't-prof' || d, 'Professor Teste', 'Year 4', 'ipad', 20, 20,
            current_date + 4, '10:00', '11:00', 'disponivel', 'cancelado')
    returning id into v_d;
  set local role authenticated;
  perform public.marcar_andamento(v_d, 'para_amanha');
  reset role;
  n := n + 1; select checagem || '/' || quantidade_reservada || '/' || andamento into v_txt
    from public.pedidos where id = v_d;
  if v_txt <> 'disponivel/20/para_amanha' then k := k + 1; falhas := falhas || E'
- reativação que cabe: ' || v_txt; end if;

  -- a função interna não é chamável pela API
  n := n + 1; if has_function_privilege('authenticated', 'public.recalcular_reserva(uuid)', 'execute')
      or has_function_privilege('anon', 'public.recalcular_reserva(uuid)', 'execute') then
    k := k + 1; falhas := falhas || E'
- recalcular_reserva exposta à API'; end if;

  -- marcar_aviso só pelo service_role
  set local role service_role;
  perform public.marcar_aviso(v_b);
  reset role;
  n := n + 1; if not (select aviso_enviado from public.pedidos where id = v_b) then
    k := k + 1; falhas := falhas || E'\n- marcar_aviso não marcou o aviso'; end if;

  -- responsável com e-mail NÃO confirmado em auth.users perde o poder, mesmo que o JWT
  -- traga user_metadata.email_verified = true (ou um valor inválido, que não pode dar erro)
  update auth.users set email_confirmed_at = null where id = u_resp;
  perform set_config('request.jwt.claims', json_build_object('sub', u_resp, 'role', 'authenticated',
    'email', 't-resp' || d, 'user_metadata', json_build_object('email_verified', true))::text, true);
  set local role authenticated;
  select count(*) into v from public.pedidos;
  n := n + 1; if v <> 0 then k := k + 1; falhas := falhas || E'\n- responsável não verificado leu pedidos'; end if;
  select count(*) into v from public.turmas;
  n := n + 1; if v <> 0 then k := k + 1; falhas := falhas || E'\n- e-mail não verificado leu turmas'; end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u_resp, 'role', 'authenticated',
    'user_metadata', json_build_object('email_verified', 'x'))::text, true);
  set local role authenticated;
  n := n + 1; begin
    select count(*) into v from public.pedidos;
    if v <> 0 then k := k + 1; falhas := falhas || E'\n- responsável não confirmado leu pedidos (metadata inválido)'; end if;
  exception when others then
    k := k + 1; falhas := falhas || E'\n- metadata inválido causou erro: ' || sqlerrm;
  end;
  reset role;

  -- ================= email_da_escola() =================
  for caso in select * from (values
      ('domínio falso',      't1@maplebearfreguesia.com.br.evil.com', true,  null::text),
      ('domínio antigo',     't2@maplebear.com.br',                   true,  null),
      ('não confirmado',     't3' || d,                               false, null),
      ('dois arrobas',       'a@evil.com@maplebearfreguesia.com.br',  true,  null),
      ('sem parte local',    '@maplebearfreguesia.com.br',            true,  null),
      ('maiúsculas',         'T-Maius@MapleBearFreguesia.com.br',     true,  't-maius' || d),
      ('confirmado normal',  't4' || d,                               true,  't4' || d)
    ) as t(nome, email, confirmado, esperado)
  loop
    insert into auth.users (id, email, aud, role, email_confirmed_at)
      values (gen_random_uuid(), caso.email, 'authenticated', 'authenticated',
              case when caso.confirmado then now() end)
      returning id into u_caso;
    -- metadata do JWT dizendo "verificado" não pode ajudar
    perform set_config('request.jwt.claims', json_build_object('sub', u_caso, 'role', 'authenticated',
      'user_metadata', json_build_object('email_verified', true))::text, true);
    set local role authenticated;
    v_txt := public.email_da_escola();
    reset role;
    n := n + 1; if v_txt is distinct from caso.esperado then
      k := k + 1; falhas := falhas || format(E'\n- email_da_escola (%s): devolveu %s, esperado %s',
        caso.nome, coalesce(v_txt, 'null'), coalesce(caso.esperado, 'null')); end if;
  end loop;

  -- sub sem linha em auth.users
  perform set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_txt := public.email_da_escola();
  reset role;
  n := n + 1; if v_txt is not null then k := k + 1; falhas := falhas || E'\n- email_da_escola devolveu valor para usuário inexistente'; end if;

  -- ================= resultado (o RAISE desfaz tudo) =================
  if k > 0 then raise exception 'FALHAS: % de % verificações%', k, n, falhas; end if;
  raise exception 'TESTES OK: % verificações', n;
end
$teste$;
