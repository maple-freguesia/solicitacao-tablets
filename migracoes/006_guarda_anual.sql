-- Migração 006: guarda dos pedidos até a virada do ano (decisão do responsável em 14/12/2026).
-- A partir de 1º de janeiro, os pedidos com data do ano anterior (ou mais antigos) são apagados,
-- e o histórico deles sai junto (on delete cascade). A rotina roda todo dia: se o projeto estiver
-- pausado na virada, a limpeza acontece no primeiro dia em que ele voltar.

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
