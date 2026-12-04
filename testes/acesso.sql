-- =====================================================================
-- Solicitação de tablets — teste das regras de acesso (seção 001)
-- Como rodar: cole o arquivo inteiro no SQL Editor do Supabase.
-- Tudo roda dentro de um DO que termina com RAISE EXCEPTION: nada fica gravado.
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
  v int; v_txt text; v_ped uuid; u_caso uuid;
  caso record;
begin
  -- ================= preparação =================
  perform set_config('request.jwt.claims', '', true);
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
  if v is distinct from 40 then k := k + 1; falhas := falhas || E'\n- estoque de iPad diferente de 40'; end if;
  n := n + 1; select total into v from public.dispositivos where codigo = 'samsung';
  if v is distinct from 3 then k := k + 1; falhas := falhas || E'\n- estoque de Samsung diferente de 3'; end if;
  n := n + 1; select string_agg(nome, ',' order by ordem) into v_txt from public.turmas;
  if v_txt is distinct from 'Year 1,Year 2A,Year 2B,Year 3,Year 4,Year 5,Year 6,Year 7,Year 8,Year 9' then
    k := k + 1; falhas := falhas || E'\n- turmas ou ordem incorretas: ' || coalesce(v_txt, 'nulo'); end if;
  n := n + 1; if exists (select 1 from public.turmas where alunos is not null) then
    k := k + 1; falhas := falhas || E'\n- turma com número de alunos preenchido'; end if;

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
  n := n + 1; if v <> 10 then k := k + 1; falhas := falhas || format(E'\n- professor viu %s turmas, esperado 10', v); end if;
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
