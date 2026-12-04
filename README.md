# Solicitação de iPads e Tablets

Sistema de agendamento de iPads e tablets da unidade Bananal, Maple Bear Freguesia.

- Formulário dos professores: https://maple-freguesia.github.io/solicitacao-tablets/
- Painel do responsável: https://maple-freguesia.github.io/solicitacao-tablets/painel.html

Só entram contas @maplebearfreguesia.com.br; o painel só abre para quem está cadastrado como responsável.

## Como funciona

- Páginas em HTML, CSS e JS sem build, publicadas pelo GitHub Pages (ramo `main`, pasta raiz).
- Banco, login com Google e regras de acesso no Supabase (`banco-de-dados.sql` + `migracoes/`).
- Função `supabase/functions/pedido`: registra o pedido, aponta conflitos (quem pediu primeiro tem prioridade)
  e avisa o responsável por e-mail.

## Testes

- App e funções: `npm test` (Node 24).
- Banco: `testes/acesso.sql` e `testes/conflito.sql`, cada um colado inteiro no SQL Editor; tudo se desfaz no final.

Documento de desenho: `docs/superpowers/specs/2026-11-11-solicitacao-tablets-design.md`.

Repositório com código e documentação apenas. Dados de pessoas ficam no banco da escola.
