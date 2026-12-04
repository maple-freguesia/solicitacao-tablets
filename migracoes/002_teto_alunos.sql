-- Migração 002: o teto por turma só vale quando o número de alunos está cadastrado.
-- Aplicar depois da 001. Mesmas assinaturas e permissões de criar_pedido.

-- Cria o pedido já com a checagem de conflito. A trava por dispositivo e dia
-- (advisory lock) garante que dois pedidos simultâneos não reservem o mesmo estoque.
create or replace function public.criar_pedido(p_professor text, p_turma text, p_dispositivo text, p_quantidade int,
                                    p_data date, p_inicio time, p_fim time, p_observacao text)
returns public.pedidos
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_email text := public.email_da_escola();
  v_total int;
  v_teto int;
  v_livre int;
  v_res record;
  v_ped public.pedidos;
begin
  if v_email is null then
    raise exception 'Use seu e-mail @maplebearfreguesia.com.br.' using errcode = '42501';
  end if;
  if p_data < (now() at time zone 'America/Sao_Paulo')::date then
    raise exception 'A data já passou.' using errcode = '22023';
  end if;
  if p_quantidade is null or p_quantidade < 1 then
    raise exception 'Quantidade inválida.' using errcode = '22023';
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

revoke all on function public.criar_pedido(text, text, text, int, date, time, time, text) from public, anon;
grant execute on function public.criar_pedido(text, text, text, int, date, time, time, text) to authenticated;
