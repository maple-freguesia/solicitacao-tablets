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

-- ---------- dados iniciais ----------

insert into public.dispositivos (codigo, nome, total) values
  ('ipad', 'iPad', 40),
  ('samsung', 'Tablet Samsung', 3);

insert into public.turmas (nome, ordem) values
  ('Year 1', 1), ('Year 2A', 2), ('Year 2B', 3), ('Year 3', 4), ('Year 4', 5),
  ('Year 5', 6), ('Year 6', 7), ('Year 7', 8), ('Year 8', 9), ('Year 9', 10);

-- ---------- funções de acesso ----------
-- O e-mail verificado vem do JWT: auth.jwt() -> 'user_metadata' ->> 'email_verified'
-- (onde o Supabase coloca o email_verified do Google). A conferência é sempre no servidor.

-- E-mail do JWT em minúsculas, se for @maplebearfreguesia.com.br (exato) e verificado; senão, null.
create function public.email_da_escola() returns text
language sql stable security definer set search_path = ''
as $$
  select case
    when lower(auth.jwt() ->> 'email') ~ '^[^@[:space:]]+@maplebearfreguesia\.com\.br$'
     and coalesce((auth.jwt() -> 'user_metadata' ->> 'email_verified')::boolean, false)
    then lower(auth.jwt() ->> 'email')
  end
$$;

-- Verdadeiro se o e-mail verificado da pessoa está em responsaveis.
create function public.eh_responsavel() returns boolean
language sql stable security definer set search_path = ''
as $$
  select coalesce(
    exists (select 1 from public.responsaveis r where r.email = public.email_da_escola()),
    false)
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
