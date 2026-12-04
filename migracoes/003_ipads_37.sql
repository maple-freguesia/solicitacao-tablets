-- Migração 003: a escola tem 37 iPads para os alunos (antes 40).
update public.dispositivos set total = 37 where codigo = 'ipad';
