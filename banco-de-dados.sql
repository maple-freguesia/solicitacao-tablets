-- =====================================================================
-- Solicitação de tablets — banco de dados (Supabase)
-- Seção 001: tabelas, acesso (RLS e GRANT) e funções auxiliares.
-- Todo o acesso de escrita em pedidos e historico passa por funções
-- (tarefas seguintes); aqui só há leitura pela API.
-- =====================================================================

-- ---------- tabelas ----------

-- Estoque de equipamentos por tipo.
create table public.dispositivos (
  codigo text primary key check (codigo in ('ipad', 'samsung')),
  nome   text not null,
  total  int  not null check (total >= 0)
);

-- Turmas; "alunos" é preenchido pelo responsável (usado para sugerir quantidade).
create table public.turmas (
  nome   text primary key,
  ordem  int  not null,
  alunos int  check (alunos > 0)
);

-- E-mails (em minúsculas) de quem cuida dos pedidos. Sem acesso pela API.
create table public.responsaveis (
  email text primary key check (email = lower(email))
);

-- Pedidos de tablets feitos pelos professores.
create table public.pedidos (
  id                   uuid primary key default gen_random_uuid(),
  criado_em            timestamptz not null default now(),
  email                text not null,
  professor            text not null check (length(trim(professor)) between 2 and 120),
  turma                text not null references public.turmas (nome),
  dispositivo          text not null references public.dispositivos (codigo),
  quantidade           int  not null check (quantidade between 1 and 40),
  quantidade_reservada int  not null check (quantidade_reservada between 0 and quantidade),
  data                 date not null,
  inicio               time not null,
  fim                  time not null check (fim > inicio),
  observacao           text check (length(observacao) <= 500),
  checagem             text not null check (checagem in ('disponivel', 'parcial', 'conflito')),
  motivo               text,
  andamento            text not null default 'pendente'
                       check (andamento in ('pendente', 'entregue', 'para_amanha', 'para_depois', 'cancelado')),
  aviso_enviado        boolean not null default false
);

-- Usado na checagem de conflito: pedidos ativos por dispositivo e dia.
create index pedidos_dispositivo_data_idx on public.pedidos (dispositivo, data)
  where andamento <> 'cancelado';

-- Registro das mudanças de andamento.
create table public.historico (
  id        bigint generated always as identity primary key,
  pedido_id uuid references public.pedidos (id) on delete cascade,
  em        timestamptz default now(),
  por       text not null,
  de        text,
  para      text not null
);
create index historico_pedido_idx on public.historico (pedido_id);
-- Usado no limite de pedidos por conta (criar_pedido).
create index pedidos_email_criado_idx on public.pedidos (email, criado_em);

-- ---------- dados iniciais ----------

insert into public.dispositivos (codigo, nome, total) values
  ('ipad', 'iPad', 37),
  ('samsung', 'Tablet Samsung', 3);

insert into public.turmas (nome, ordem) values
  ('Year 1', 1), ('Year 2A', 2), ('Year 2B', 3), ('Year 3', 4), ('Year 4', 5),
  ('Year 5', 6), ('Year 6', 7), ('Year 7', 8), ('Year 8', 9), ('Year 9', 10),
  ('Year 10', 11);

-- ---------- permissões padrão ----------
-- Nada criado depois no schema public fica aberto à API sem um GRANT explícito.
-- o EXECUTE para PUBLIC é padrão global do Postgres: só sai com o comando sem "in schema"
alter default privileges for role postgres revoke execute on functions from public;
alter default privileges for role postgres in schema public revoke execute on functions from anon, authenticated;
alter default privileges for role postgres in schema public revoke all on tables from anon, authenticated;
alter default privileges for role postgres in schema public revoke all on sequences from anon, authenticated;

-- ---------- funções de acesso ----------
-- "Verificado" = auth.users.email_confirmed_at preenchido, lido pelo auth.uid() do JWT.
-- NÃO usar user_metadata do JWT: o próprio usuário pode alterá-lo (auth.updateUser).
-- A conferência é sempre no servidor.

-- E-mail da conta em minúsculas, se for @maplebearfreguesia.com.br (exato) e confirmado; senão, null.
create function public.email_da_escola() returns text
language sql stable security definer set search_path = ''
as $$
  select lower(u.email)
  from auth.users u
  where u.id = auth.uid()
    and u.email_confirmed_at is not null
    and lower(u.email) ~ '^[^@[:space:]]+@maplebearfreguesia\.com\.br$'
$$;

-- Verdadeiro se o e-mail confirmado da pessoa está em responsaveis.
create function public.eh_responsavel() returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.responsaveis r where r.email = public.email_da_escola())
$$;

revoke all on function public.email_da_escola() from public, anon, authenticated;
revoke all on function public.eh_responsavel() from public, anon, authenticated;
grant execute on function public.email_da_escola() to authenticated;
grant execute on function public.eh_responsavel() to authenticated;

-- ---------- RLS e permissões ----------

alter table public.dispositivos enable row level security;
alter table public.turmas       enable row level security;
alter table public.responsaveis enable row level security;
alter table public.pedidos      enable row level security;
alter table public.historico    enable row level security;

revoke all on public.dispositivos, public.turmas, public.responsaveis,
              public.pedidos, public.historico from anon, authenticated;

grant select on public.dispositivos to authenticated;
grant select on public.turmas to authenticated;
grant update (alunos) on public.turmas to authenticated;
grant select on public.pedidos to authenticated;
grant select on public.historico to authenticated;
-- responsaveis: nenhum privilégio pela API (as funções security definer leem a tabela).

create policy dispositivos_ler on public.dispositivos for select to authenticated
  using (public.email_da_escola() is not null);

create policy turmas_ler on public.turmas for select to authenticated
  using (public.email_da_escola() is not null);
create policy turmas_alunos on public.turmas for update to authenticated
  using (public.eh_responsavel()) with check (public.eh_responsavel());

create policy pedidos_ler on public.pedidos for select to authenticated
  using (public.eh_responsavel());

create policy historico_ler on public.historico for select to authenticated
  using (public.eh_responsavel());

-- =====================================================================
-- Seção 002: regra de conflito (ordem de chegada)
-- Funções internas (ocupado, resultado_checagem) não têm grant para a API;
-- só criar_pedido é chamada pelo app (authenticated).
-- =====================================================================

-- Maior quantidade reservada em uso ao mesmo tempo dentro de [p_inicio, p_fim),
-- entre pedidos não cancelados (exceto p_ignorar). Os instantes testados são o
-- início da janela e todo início de pedido que caia dentro dela.
create function public.ocupado(p_dispositivo text, p_data date, p_inicio time, p_fim time,
                               p_ignorar uuid default null) returns int
language sql stable security definer set search_path = ''
as $$
  with candidatos as (
    select p_inicio as t
    union
    select p.inicio
    from public.pedidos p
    where p.dispositivo = p_dispositivo and p.data = p_data
      and p.andamento <> 'cancelado'
      and p.id is distinct from p_ignorar
      and p.inicio > p_inicio and p.inicio < p_fim
  )
  select coalesce(max(s.soma), 0)::int
  from (
    select (select coalesce(sum(p.quantidade_reservada), 0)
            from public.pedidos p
            where p.dispositivo = p_dispositivo and p.data = p_data
              and p.andamento <> 'cancelado'
              and p.id is distinct from p_ignorar
              and p.inicio <= c.t and c.t < p.fim) as soma
    from candidatos c
  ) s
$$;

-- Resultado da checagem a partir do que está livre e do que foi pedido.
-- Reaproveitada por criar_pedido e pela nova checagem (tarefa seguinte).
create function public.resultado_checagem(p_livre int, p_quantidade int)
returns table (checagem text, quantidade_reservada int, motivo text)
language sql immutable set search_path = ''
as $$
  select case when p_livre >= p_quantidade then 'disponivel'
              when p_livre > 0 then 'parcial'
              else 'conflito' end,
         case when p_livre >= p_quantidade then p_quantidade
              when p_livre > 0 then p_livre
              else 0 end,
         case when p_livre >= p_quantidade then null
              when p_livre > 0 then 'Só há ' || p_livre || ' de ' || p_quantidade || ' disponíveis nesse horário.'
              else 'Nenhum disponível nesse horário.' end
$$;

-- Cria o pedido já com a checagem de conflito. A trava por dispositivo e dia
-- (advisory lock) garante que dois pedidos simultâneos não reservem o mesmo estoque.
-- Limites contra abuso (migração 005): data até 1 ano à frente e até 25 pedidos por conta em 24 h.
create function public.criar_pedido(p_professor text, p_turma text, p_dispositivo text, p_quantidade int,
                                    p_data date, p_inicio time, p_fim time, p_observacao text)
returns public.pedidos
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_email text := public.email_da_escola();
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_total int;
  v_teto int;
  v_livre int;
  v_res record;
  v_ped public.pedidos;
begin
  if v_email is null then
    raise exception 'Use seu e-mail @maplebearfreguesia.com.br.' using errcode = '42501';
  end if;
  if p_data < v_hoje then
    raise exception 'A data já passou.' using errcode = '22023';
  end if;
  if p_data > v_hoje + 365 then
    raise exception 'Escolha uma data até 1 ano à frente.' using errcode = '22023';
  end if;
  if p_quantidade is null or p_quantidade < 1 then
    raise exception 'Quantidade inválida.' using errcode = '22023';
  end if;

  -- limite por conta (cada pedido gera dois e-mails); a trava evita passar do limite com envios simultâneos
  perform pg_advisory_xact_lock(hashtext('limite:' || v_email));
  if (select count(*) from public.pedidos p
      where p.email = v_email and p.criado_em > now() - interval '24 hours') >= 25 then
    raise exception 'Você fez muitos pedidos nas últimas 24 horas. Fale com o TI (ramal 219).' using errcode = '22023';
  end if;

  select d.total, t.alunos into v_total, v_teto
  from public.dispositivos d
  left join public.turmas t on t.nome = p_turma
  where d.codigo = p_dispositivo;
  if v_total is null then
    raise exception 'Dispositivo inválido.' using errcode = '22023';
  end if;
  -- sem número de alunos cadastrado não há teto de turma: o que passa do estoque vira parcial/conflito
  if v_teto is not null and p_quantidade > v_teto then
    raise exception 'A quantidade passa do número de alunos da turma (%).', v_teto using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtext(p_dispositivo || p_data::text));

  v_livre := greatest(v_total - public.ocupado(p_dispositivo, p_data, p_inicio, p_fim), 0);
  select * into v_res from public.resultado_checagem(v_livre, p_quantidade);

  insert into public.pedidos (email, professor, turma, dispositivo, quantidade, quantidade_reservada,
                              data, inicio, fim, observacao, checagem, motivo)
  values (v_email, trim(p_professor), p_turma, p_dispositivo, p_quantidade, v_res.quantidade_reservada,
          p_data, p_inicio, p_fim, p_observacao, v_res.checagem, v_res.motivo)
  returning * into v_ped;
  return v_ped;
end
$$;

revoke all on function public.ocupado(text, date, time, time, uuid) from public, anon, authenticated;
revoke all on function public.resultado_checagem(int, int) from public, anon, authenticated;
revoke all on function public.criar_pedido(text, text, text, int, date, time, time, text) from public, anon;
grant execute on function public.criar_pedido(text, text, text, int, date, time, time, text) to authenticated;

-- =====================================================================
-- Seção 003: ações do painel (só o responsável)
-- marcar_andamento e checar_de_novo: authenticated, com conferência de eh_responsavel().
-- marcar_aviso: só service_role (chamada pela função de e-mail no servidor).
-- =====================================================================

-- Interna (sem grant para a API): refaz a checagem de um pedido não cancelado com o estoque
-- de agora, sem contar o próprio pedido. Mesma trava e mesma conta de criar_pedido; as
-- regras vêm de resultado_checagem. Usada por checar_de_novo e pela reativação.
create function public.recalcular_reserva(p_id uuid) returns public.pedidos
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_ped public.pedidos;
  v_total int;
  v_livre int;
  v_res record;
begin
  select * into v_ped from public.pedidos where id = p_id;
  if not found then
    raise exception 'Pedido não encontrado.' using errcode = '22023';
  end if;

  -- dispositivo e data não mudam; a trava vem antes de reler o pedido
  perform pg_advisory_xact_lock(hashtext(v_ped.dispositivo || v_ped.data::text));

  select * into v_ped from public.pedidos where id = p_id for update;
  if v_ped.andamento = 'cancelado' then
    raise exception 'Pedido cancelado.' using errcode = '22023';
  end if;

  select d.total into v_total from public.dispositivos d where d.codigo = v_ped.dispositivo;
  v_livre := greatest(v_total - public.ocupado(v_ped.dispositivo, v_ped.data, v_ped.inicio, v_ped.fim, p_id), 0);
  select * into v_res from public.resultado_checagem(v_livre, v_ped.quantidade);

  update public.pedidos
     set checagem = v_res.checagem,
         quantidade_reservada = v_res.quantidade_reservada,
         motivo = v_res.motivo
   where id = p_id
  returning * into v_ped;
  return v_ped;
end
$$;

-- Muda o andamento do pedido e registra no histórico (quem = e-mail da conta, nunca parâmetro).
-- Sair de 'cancelado' devolve o pedido à fila: a reserva é recalculada (o estoque pode ter
-- sido dado a outros enquanto estava cancelado), com a mesma trava de criar_pedido.
create function public.marcar_andamento(p_id uuid, p_andamento text) returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_de text;
  v_disp text;
  v_data date;
  v_reativa boolean;
begin
  if not public.eh_responsavel() then
    raise exception 'Acesso só do responsável.' using errcode = '42501';
  end if;
  if p_andamento is null
     or p_andamento not in ('pendente', 'entregue', 'para_amanha', 'para_depois', 'cancelado') then
    raise exception 'Andamento inválido.' using errcode = '22023';
  end if;

  select p.andamento, p.dispositivo, p.data into v_de, v_disp, v_data
  from public.pedidos p where p.id = p_id;
  if not found then
    raise exception 'Pedido não encontrado.' using errcode = '22023';
  end if;

  -- trava antes do bloqueio da linha (mesma ordem de checar_de_novo, sem risco de deadlock)
  if v_de = 'cancelado' and p_andamento <> 'cancelado' then
    perform pg_advisory_xact_lock(hashtext(v_disp || v_data::text));
  end if;

  select p.andamento into v_de from public.pedidos p where p.id = p_id for update;
  v_reativa := v_de = 'cancelado' and p_andamento <> 'cancelado';

  update public.pedidos set andamento = p_andamento where id = p_id;
  insert into public.historico (pedido_id, por, de, para)
  values (p_id, public.email_da_escola(), v_de, p_andamento);

  if v_reativa then
    perform public.recalcular_reserva(p_id);
  end if;
end
$$;

-- Refaz a checagem do pedido com o estoque de agora, sem contar o próprio pedido.
create function public.checar_de_novo(p_id uuid) returns public.pedidos
language plpgsql volatile security definer set search_path = ''
as $$
begin
  if not public.eh_responsavel() then
    raise exception 'Acesso só do responsável.' using errcode = '42501';
  end if;
  return public.recalcular_reserva(p_id);
end
$$;

-- Marca que o e-mail de aviso foi enviado (chamada só pelo servidor).
create function public.marcar_aviso(p_id uuid) returns void
language plpgsql volatile security definer set search_path = ''
as $$
begin
  update public.pedidos set aviso_enviado = true where id = p_id;
  if not found then
    raise exception 'Pedido não encontrado.' using errcode = '22023';
  end if;
end
$$;

revoke all on function public.recalcular_reserva(uuid) from public, anon, authenticated;
revoke all on function public.marcar_andamento(uuid, text) from public, anon, authenticated;
revoke all on function public.checar_de_novo(uuid) from public, anon, authenticated;
revoke all on function public.marcar_aviso(uuid) from public, anon, authenticated;
grant execute on function public.marcar_andamento(uuid, text) to authenticated;
grant execute on function public.checar_de_novo(uuid) to authenticated;
grant execute on function public.marcar_aviso(uuid) to service_role;

-- =====================================================================
-- Seção 004: guarda dos pedidos até a virada do ano (migração 006, decisão de 14/12/2026)
-- A partir de 1º de janeiro, os pedidos com data do ano anterior (ou mais antigos) são apagados,
-- com o histórico (on delete cascade). A rotina roda todo dia, para alcançar a virada mesmo se o
-- projeto estiver pausado nela. Teste: testes/guarda.sql.
-- =====================================================================

create extension if not exists pg_cron;

-- Apaga os pedidos com data antes de 1º de janeiro do ano corrente (horário de São Paulo).
-- Devolve quantos pedidos saíram. Só a rotina do banco chama (sem acesso pela API).
create function public.limpar_ano_anterior() returns int
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_qtd int;
begin
  delete from public.pedidos
  where data < date_trunc('year', (now() at time zone 'America/Sao_Paulo')::date)::date;
  get diagnostics v_qtd = row_count;
  return v_qtd;
end
$$;

revoke all on function public.limpar_ano_anterior() from public, anon, authenticated;

-- Todo dia às 03:10 UTC (00:10 em São Paulo).
select cron.schedule('tablets-guarda-anual', '10 3 * * *', 'select public.limpar_ano_anterior()');
