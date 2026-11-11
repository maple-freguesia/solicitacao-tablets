# Solicitação de iPads e Tablets — Plano de implementação

> **Para agentes:** SUB-SKILL OBRIGATÓRIA: use superpowers:subagent-driven-development (recomendado) ou superpowers:executing-plans para executar este plano tarefa por tarefa. Os passos usam checkbox (`- [ ]`).

**Objetivo:** formulário de agendamento de iPads e tablets da unidade Bananal, com checagem automática de conflito, aviso por e-mail ao responsável e painel de acompanhamento.

**Arquitetura:** páginas estáticas (HTML + JavaScript em módulos, sem framework) no GitHub Pages. Os dados ficam no Supabase. A regra de conflito é uma função do Postgres, que roda no servidor e numa transação única. Uma Edge Function recebe o pedido, chama essa função com o login do professor e manda o e-mail pela API do Gmail.

**Tecnologia:** HTML/CSS/JS (ES modules), `@supabase/supabase-js@2` por CDN, Postgres 17 (Supabase), Supabase Edge Functions (Deno), Gmail API, `node --test`, `deno test`.

**Desenho:** `docs/superpowers/specs/2026-11-11-solicitacao-tablets-design.md`

## Restrições globais

- Projeto Supabase: `Ipads-tablets`, ref `jjvrtnkipgkirldkkslg`, região São Paulo, organização da escola.
- Repositório público `maple-freguesia/solicitacao-tablets`. Nada de e-mail real, nome de pessoa, número de alunos ou chave secreta em arquivo do repositório.
- Interface, textos e comentários em português do Brasil.
- Unidade fixa: Bananal.
- Domínio aceito: `@maplebearfreguesia.com.br`, comparado em minúsculas e com `email_verified = true`, sempre no servidor.
- Turmas: `Year 1`, `Year 2A`, `Year 2B`, `Year 3`, `Year 4`, `Year 5`, `Year 6`, `Year 7`, `Year 8`, `Year 9`.
- Estoques: `ipad` = 40 (nome "iPad"), `samsung` = 3 (nome "Tablet Samsung").
- Fuso: `America/Sao_Paulo`. Data guardada como `date`, horários como `time`, sem fuso.
- Toda mudança no banco entra em `banco-de-dados.sql`, com GRANT e RLS, e é testada em `testes/*.sql`. Testes SQL: colar no SQL Editor ou no `execute_sql`; tudo roda num `DO` que termina em `RAISE EXCEPTION` e se desfaz.
- Antes de aplicar migração, publicar segredo, ativar o GitHub Pages ou fazer `git push`, confirmar com o responsável.
- Commits com `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Push só com o login da escola: `git -c credential.helper= -c "credential.helper=!gh auth git-credential" push`. Não alterar a configuração global do git.
- Avisos fixos na tela, copiados do formulário atual:
  - "O educador é responsável pelos iPads e deve garantir que os alunos tenham um manejo cuidadoso e adequado durante a sua aula. Ao finalizar a aula, os iPads devem ser devolvidos imediatamente ao TI (ramal 219) para que sejam verificados e recarregados."
  - "No caso de haver conflitos de horários de agendamento, os professores(as) serão informados sobre tal situação e será feita uma tentativa de arranjo para que nenhuma turma seja prejudicada."

## Decisões deste plano (não estavam no desenho)

- **Período = intervalo de horário.** Dois pedidos disputam o mesmo estoque quando os intervalos se sobrepõem: `a.inicio < b.fim and b.inicio < a.fim`. Intervalos que só se encostam (08:00–09:00 e 09:00–10:00) não conflitam.
- **Uso no pico, não soma simples.** O que está ocupado num intervalo é o maior número de unidades em uso ao mesmo tempo dentro dele.
- **Dois campos de estado.** `checagem` é o resultado automático (`disponivel`, `parcial`, `conflito`). `andamento` é a marcação do responsável (`pendente`, `entregue`, `para_amanha`, `para_depois`, `cancelado`).
- **O que reserva unidades** é `quantidade_reservada` de todo pedido com `andamento <> 'cancelado'`.
- **Cancelamento** libera unidades para pedidos novos. Pedidos antigos em `parcial` ou `conflito` não são recalculados sozinhos; o responsável usa "Checar de novo" no painel.
- **Ordem de chegada garantida no banco** por `pg_advisory_xact_lock` por dispositivo e data. Dois envios ao mesmo tempo nunca reservam a mesma unidade.
- **Teto por turma** fica na tabela `turmas.alunos`. Enquanto estiver vazio, o teto é o estoque do dispositivo. Os números são preenchidos pelo responsável no painel, nunca no repositório.
- **Responsável** fica na tabela `responsaveis`, preenchida à mão no SQL Editor. O e-mail não entra no repositório.
- **E-mail** sai pela Gmail API, com um refresh token da conta institucional da escola, que envia para ela mesma. O app é "Interno" no projeto Google Cloud `tablets-ipads`, com escopo `https://www.googleapis.com/auth/gmail.send`. Se o e-mail falhar, o pedido continua gravado e fica com `aviso_enviado = false`.

## Estrutura de arquivos

```
banco-de-dados.sql            tabelas, funções, GRANT e RLS (fonte da verdade do banco)
testes/acesso.sql             RLS e permissões
testes/conflito.sql           regra de conflito e ordem de chegada
supabase/functions/pedido/index.ts         recebe o pedido, chama criar_pedido, avisa
supabase/functions/_shared/aviso.ts        monta o e-mail (puro, testável)
supabase/functions/_shared/aviso_test.ts   deno test
supabase/functions/_shared/gmail.ts        token + envio pela Gmail API
index.html                    formulário
painel.html                   painel do responsável
css/estilo.css
js/supabase.js                cliente, login, chamadas
js/regras.js                  validações puras do formulário (testáveis)
js/formulario.js              tela do formulário
js/painel.js                  tela do painel
testes/regras.test.js         node --test
package.json                  { "type": "module", "scripts": { "test": "node --test testes/" } }
.gitignore                    node_modules, .env*, supabase/.temp
```

## Foco da revisão

1. **Pedidos que se encostam:** 08:00–09:00 e 09:00–10:00 de 40 iPads cada devem ser ambos `disponivel`. Teste em `testes/conflito.sql`.
2. **Envio simultâneo:** dois pedidos de 30 iPads no mesmo horário nunca ficam ambos `disponivel`. O lock cobre isso; o teste confere a soma reservada ≤ 40 depois de dois `criar_pedido` seguidos.
3. **Conta de fora do domínio ou e-mail parecido:** `x@maplebearfreguesia.com.br.evil.com`, `x@maplebear.com.br` e e-mail não verificado são recusados por `criar_pedido`. Teste em `testes/acesso.sql`.
4. **Horário invertido e data passada:** `fim <= inicio` e data anterior a hoje em São Paulo são recusados no navegador (`js/regras.js`) e no banco (CHECK e `criar_pedido`).
5. **Falha no e-mail:** com o Gmail fora do ar, o professor vê "Pedido registrado" e o pedido fica com `aviso_enviado = false`, visível no painel.

---

### Tarefa 1: Tabelas, acesso e testes de acesso

**Arquivos:**
- Criar: `banco-de-dados.sql`, `testes/acesso.sql`, `.gitignore`

**Interfaces:**
- Produz:
  - `public.dispositivos(codigo text pk check in ('ipad','samsung'), nome text not null, total int not null check (total >= 0))`, com as linhas `('ipad','iPad',40)` e `('samsung','Tablet Samsung',3)`.
  - `public.turmas(nome text pk, ordem int not null, alunos int check (alunos > 0))`, com as dez turmas das restrições globais e `alunos` nulo.
  - `public.responsaveis(email text pk check (email = lower(email)))`, sem linhas no arquivo.
  - `public.pedidos(id uuid pk default gen_random_uuid(), criado_em timestamptz not null default now(), email text not null, professor text not null check (length(trim(professor)) between 2 and 120), turma text not null references turmas(nome), dispositivo text not null references dispositivos(codigo), quantidade int not null check (quantidade between 1 and 40), quantidade_reservada int not null check (quantidade_reservada between 0 and quantidade), data date not null, inicio time not null, fim time not null check (fim > inicio), observacao text check (length(observacao) <= 500), checagem text not null check in ('disponivel','parcial','conflito'), motivo text, andamento text not null default 'pendente' check in ('pendente','entregue','para_amanha','para_depois','cancelado'), aviso_enviado boolean not null default false)`.
  - `public.historico(id bigint identity pk, pedido_id uuid references pedidos on delete cascade, em timestamptz default now(), por text not null, de text, para text not null)`.
  - `public.eh_responsavel() returns boolean` (security definer, `stable`): e-mail do JWT em minúsculas está em `responsaveis` e `email_verified` é verdadeiro.
  - `public.email_da_escola() returns text` (security definer, `stable`): e-mail do JWT em minúsculas se terminar exatamente em `@maplebearfreguesia.com.br` e `email_verified` for verdadeiro; senão, `null`.
- Índice: `pedidos (dispositivo, data) where andamento <> 'cancelado'`.

**Regras de acesso:**
- RLS ligado em todas as tabelas. `anon` sem nenhum privilégio.
- `dispositivos` e `turmas`: `select` para `authenticated` com `email_da_escola() is not null`. `update (alunos)` em `turmas` só quando `eh_responsavel()`.
- `responsaveis`: nenhum acesso pela API.
- `pedidos`: `select` só quando `eh_responsavel()`. Sem `insert`, `update` ou `delete` direto: tudo passa pelas funções das tarefas 2 e 3.
- `historico`: `select` só quando `eh_responsavel()`.

- [ ] **Passo 1: Escrever `testes/acesso.sql`** no formato do Reunião: `DO` com contadores `n` e `k`, usuários fictícios em `auth.users` com `raw_user_meta_data`/claims simulados por `set_config('request.jwt.claims', ...)` e `set local role authenticated`, e `RAISE EXCEPTION` no final com "TESTES OK: <n> verificações" ou "FALHAS: <k> de <n>". Casos:
  - `anon` não lê `pedidos`, `turmas` nem `dispositivos`.
  - Professor da escola lê `turmas` e `dispositivos` e não lê `pedidos` (0 linhas).
  - `t-resp@maplebearfreguesia.com.br`, inserido em `responsaveis` no próprio teste, lê `pedidos` e `historico`.
  - Professor não consegue `update turmas set alunos = 10`; responsável consegue.
  - `insert into pedidos` direto por `authenticated` dá `42501`.
  - `email_da_escola()` devolve `null` para `t@maplebearfreguesia.com.br.evil.com`, `t@maplebear.com.br` e e-mail não verificado; devolve minúsculas para `T-Maius@MapleBearFreguesia.com.br`.
- [ ] **Passo 2: Rodar o teste** no SQL Editor do projeto `jjvrtnkipgkirldkkslg`, antes de aplicar o banco. Esperado: erro de relação inexistente.
- [ ] **Passo 3: Escrever `banco-de-dados.sql`** com as interfaces acima, `revoke all ... from anon, authenticated` antes dos `grant` explícitos, e `search_path = ''` nas funções security definer.
- [ ] **Passo 4: Pedir confirmação ao responsável e aplicar** `banco-de-dados.sql` com `apply_migration` (nome `001_base`).
- [ ] **Passo 5: Rodar `testes/acesso.sql`.** Esperado: "TESTES OK".
- [ ] **Passo 6: Rodar `get_advisors` (security).** Esperado: nenhum aviso de RLS desligado ou função com `search_path` mutável.
- [ ] **Passo 7: Commit** "Banco: tabelas, acesso e testes".

### Tarefa 2: Regra de conflito

**Arquivos:**
- Modificar: `banco-de-dados.sql`
- Criar: `testes/conflito.sql`

**Interfaces:**
- Consome: tabelas da Tarefa 1, `email_da_escola()`.
- Produz:
  - `public.ocupado(p_dispositivo text, p_data date, p_inicio time, p_fim time, p_ignorar uuid default null) returns int` (`stable`, security definer, sem grant para a API): maior soma de `quantidade_reservada` em uso ao mesmo tempo dentro de `[p_inicio, p_fim)`, entre pedidos não cancelados, exceto `p_ignorar`.
  - `public.criar_pedido(p_professor text, p_turma text, p_dispositivo text, p_quantidade int, p_data date, p_inicio time, p_fim time, p_observacao text) returns public.pedidos` (security definer, grant `execute` para `authenticated`).

**Algoritmo de `ocupado`:** os instantes candidatos são `p_inicio` mais todo `inicio` de pedido sobreposto que caia dentro de `(p_inicio, p_fim)`. Para cada candidato `t`, some `quantidade_reservada` dos pedidos com `inicio <= t and t < fim`. Devolve o maior valor, ou 0.

**`criar_pedido`, nesta ordem:**
1. `email_da_escola()` nulo → `raise exception 'Use seu e-mail @maplebearfreguesia.com.br.' using errcode = '42501'`.
2. `p_data < (now() at time zone 'America/Sao_Paulo')::date` → erro `22023` "A data já passou.".
3. Teto: `coalesce(turmas.alunos, dispositivos.total)`. Se `p_quantidade` passar do teto → erro `22023` "A quantidade passa do número de alunos da turma (<teto>).".
4. `perform pg_advisory_xact_lock(hashtext(p_dispositivo || p_data::text))`.
5. `livre := total - ocupado(...)`, com piso 0.
6. Se `livre >= p_quantidade`: `checagem 'disponivel'`, `quantidade_reservada = p_quantidade`, `motivo null`. Se `0 < livre < p_quantidade`: `'parcial'`, reserva `livre`, `motivo` "Só há <livre> de <p_quantidade> disponíveis nesse horário.". Se `livre = 0`: `'conflito'`, reserva 0, `motivo` "Nenhum disponível nesse horário.".
7. Insere com `email = email_da_escola()` e `professor = trim(p_professor)`, e devolve a linha.

- [ ] **Passo 1: Escrever `testes/conflito.sql`** (mesmo formato, um professor fictício, data `current_date + 1`). Casos, cada um começando com `delete from pedidos`:
  - 30 iPads 08:00–09:00 → `disponivel`, reserva 30.
  - Depois, 20 iPads 08:30–09:30 → `parcial`, reserva 10, motivo "Só há 10 de 20 disponíveis nesse horário.".
  - Depois, 5 iPads 08:00–09:00 → `conflito`, reserva 0.
  - 40 iPads 08:00–09:00 e 40 iPads 09:00–10:00 → os dois `disponivel` (Foco 1).
  - 20 iPads 08:00–09:00, 20 iPads 09:00–10:00, depois 20 iPads 08:00–10:00 → `disponivel` (pico 20, não soma 40).
  - Pedido de 30 cancelado (`andamento = 'cancelado'`) não ocupa: novo pedido de 40 no mesmo horário → `disponivel`.
  - Estoques separados: 3 Samsung e 40 iPads no mesmo horário → ambos `disponivel`; 4º Samsung → `conflito`.
  - Dois `criar_pedido` de 30 iPads no mesmo horário → soma de `quantidade_reservada` = 40 (Foco 2).
  - `turmas.alunos = 25` para `Year 5` e pedido de 26 → erro `22023`.
  - Data de ontem → erro `22023`. `fim = inicio` → `check_violation`.
  - E-mail de fora do domínio → `42501` (Foco 3).
- [ ] **Passo 2: Rodar.** Esperado: falha, função inexistente.
- [ ] **Passo 3: Implementar** `ocupado` e `criar_pedido` em `banco-de-dados.sql`.
- [ ] **Passo 4: Pedir confirmação e aplicar** a migração `002_conflito`.
- [ ] **Passo 5: Rodar `testes/conflito.sql` e `testes/acesso.sql`.** Esperado: os dois "TESTES OK".
- [ ] **Passo 6: Commit** "Banco: regra de conflito por ordem de chegada".

### Tarefa 3: Ações do painel no banco

**Arquivos:**
- Modificar: `banco-de-dados.sql`, `testes/acesso.sql`

**Interfaces:**
- Produz (todas security definer, grant `execute` para `authenticated`, erro `42501` "Acesso só do responsável." quando `not eh_responsavel()`):
  - `public.marcar_andamento(p_id uuid, p_andamento text) returns void`: atualiza `andamento` e grava em `historico (por = email do JWT, de, para)`. Valor fora da lista → `22023`.
  - `public.checar_de_novo(p_id uuid) returns public.pedidos`: com o mesmo lock da Tarefa 2, recalcula `livre` com `ocupado(..., p_ignorar = p_id)` e regrava `checagem`, `quantidade_reservada` e `motivo` pelas regras do passo 6 da Tarefa 2. Pedido cancelado → `22023` "Pedido cancelado.".
  - `public.marcar_aviso(p_id uuid) returns void`: põe `aviso_enviado = true`. Grant só para `service_role`.

- [ ] **Passo 1: Acrescentar casos a `testes/acesso.sql`:** professor chamando `marcar_andamento` → `42501`; responsável marca `entregue` → linha em `historico` com `de = 'pendente'`; `p_andamento = 'xyz'` → `22023`; depois de cancelar o pedido de 30 da frente, `checar_de_novo` no `parcial` passa para `disponivel`; `authenticated` chamando `marcar_aviso` → `42501`.
- [ ] **Passo 2: Rodar.** Esperado: falha, funções inexistentes.
- [ ] **Passo 3: Implementar** as três funções.
- [ ] **Passo 4: Pedir confirmação e aplicar** `003_painel`.
- [ ] **Passo 5: Rodar os dois testes SQL.** Esperado: "TESTES OK".
- [ ] **Passo 6: Commit** "Banco: ações do painel".

### Tarefa 4: Edge Function `pedido` e aviso por e-mail

**Arquivos:**
- Criar: `supabase/functions/_shared/aviso.ts`, `supabase/functions/_shared/aviso_test.ts`, `supabase/functions/_shared/gmail.ts`, `supabase/functions/pedido/index.ts`

**Interfaces:**
- Consome: `criar_pedido` (Tarefa 2), `marcar_aviso` (Tarefa 3).
- Produz:
  - `montarAviso(p: Pedido, painelUrl: string): { assunto: string; texto: string }` em `aviso.ts`. `Pedido` tem os campos da tabela `pedidos`.
    - Assunto: `[Tablets] <checagem em texto> — <turma>, <dd/mm/aaaa> <HH:MM>–<HH:MM>`, com `disponivel` → "Disponível", `parcial` → "Conflito parcial", `conflito` → "Conflito".
    - Texto: professor, e-mail, turma, dispositivo pelo nome, quantidade pedida e reservada, data, horário, observação (ou "—"), motivo quando houver e o link do painel.
  - `mensagemRfc2822(de: string, para: string, assunto: string, texto: string): string` em `aviso.ts`, com assunto em `=?UTF-8?B?...?=`, corpo `text/plain; charset=UTF-8` em base64, saída em base64url.
  - `enviarGmail(raw: string): Promise<void>` em `gmail.ts`: troca `GMAIL_REFRESH_TOKEN` por access token em `https://oauth2.googleapis.com/token` (usando `GOOGLE_CLIENT_ID` e `GOOGLE_CLIENT_SECRET`) e faz `POST https://gmail.googleapis.com/gmail/v1/users/me/messages/send` com `{ raw }`. Lança erro se a resposta não for 2xx.
  - `POST /functions/v1/pedido` com corpo `{ professor, turma, dispositivo, quantidade, data, inicio, fim, observacao }` e o JWT do professor. Resposta 200: `{ id, checagem, quantidade_reservada, motivo }`. Erro do banco `42501` → 403 `{ erro: <mensagem> }`; `22023` ou `23514` → 400 `{ erro: <mensagem> }`; outros → 500 `{ erro: "Não foi possível registrar agora. Tente de novo em alguns minutos." }`.
- Segredos (Supabase, nunca no repositório): `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `GMAIL_REFRESH_TOKEN`, `AVISO_PARA` (conta institucional da escola), `PAINEL_URL`.
- O e-mail sai depois da resposta ao professor estar garantida: chamar `criar_pedido` com o cliente do usuário (header `Authorization` repassado), depois `EdgeRuntime.waitUntil(avisar(...))`, que envia e chama `marcar_aviso` com o cliente `service_role`. Falha no envio só gera `console.error` com o id do pedido, sem dados pessoais.

- [ ] **Passo 1: Escrever `aviso_test.ts`:** `montarAviso` com um pedido `parcial` fictício (professor "Professor Teste", `Year 6`, `ipad`, 20 pedidos, 10 reservados, `2026-12-01`, `08:30`–`09:30`) gera o assunto `[Tablets] Conflito parcial — Year 6, 01/12/2026 08:30–09:30`, e o texto contém "iPad", "Reservados: 10 de 20" e o link do painel. Observação vazia vira "—". `mensagemRfc2822` decodificada contém `Subject: =?UTF-8?B?` e o texto original.
- [ ] **Passo 2: Rodar** `deno test supabase/functions/_shared/aviso_test.ts`. Esperado: FAIL, módulo inexistente. Se o Deno não estiver instalado, avisar o responsável antes de instalar.
- [ ] **Passo 3: Implementar** `aviso.ts`, `gmail.ts` e `pedido/index.ts`, com CORS liberado só para `https://maple-freguesia.github.io`.
- [ ] **Passo 4: Rodar o teste.** Esperado: PASS.
- [ ] **Passo 5: Passo do responsável, fora do repositório:** no projeto Google Cloud `tablets-ipads`, ativar a Gmail API, incluir o escopo `gmail.send`, criar um client OAuth separado `aviso-email` (Aplicativo da Web, redirecionamento `https://developers.google.com/oauthplayground`) e gerar o refresh token pelo OAuth Playground com esse client, logado na conta institucional da escola. `GOOGLE_CLIENT_ID` e `GOOGLE_CLIENT_SECRET` são os do `aviso-email`, não os do login. Depois, cadastrar os cinco segredos em Supabase → Edge Functions → Secrets.
- [ ] **Passo 6: Pedir confirmação e publicar** a função `pedido` com `deploy_edge_function` (`verify_jwt = true`).
- [ ] **Passo 7: Commit** "Função de pedido e aviso por e-mail".

### Tarefa 5: Formulário

**Arquivos:**
- Criar: `index.html`, `css/estilo.css`, `js/supabase.js`, `js/regras.js`, `js/formulario.js`, `testes/regras.test.js`, `package.json`

**Interfaces:**
- Produz:
  - `js/supabase.js`: `sb` (cliente com `URL_SUPABASE = 'https://jjvrtnkipgkirldkkslg.supabase.co'` e a chave publicável do projeto, PKCE), `entrar(): Promise` (`signInWithOAuth` Google com `queryParams: { hd: 'maplebearfreguesia.com.br', prompt: 'select_account' }` e `redirectTo` igual à página atual), `sair()`, `sessaoAtual()`, `chamar(funcao, corpo)` (como no Reunião), `listarTurmas()`, `listarDispositivos()`.
  - `js/regras.js`: `validarPedido(campos, hojeIso: string): string[]`, que devolve as mensagens de erro em ordem, vazio se estiver tudo certo. `hojeEmSaoPaulo(agora?: Date): string` (`YYYY-MM-DD`, via `Intl.DateTimeFormat('en-CA', { timeZone: 'America/Sao_Paulo' })`).
- Mensagens exatas de `validarPedido`:
  - "Informe o nome do professor/a." (vazio ou menos de 2 letras)
  - "Escolha a turma."
  - "Escolha o dispositivo."
  - "Informe uma quantidade de 1 a 40." (vale também para Samsung; o teto real é do banco)
  - "Informe a data." / "A data já passou."
  - "Informe os dois horários." / "O horário final precisa ser depois do inicial."
  - "A observação pode ter até 500 caracteres."
- Tela:
  - Título "Agendamento de iPads e Tablets — Unidade Bananal".
  - Sem login: botão "Entrar com Google". Logado com e-mail de fora do domínio: `sair()` e "E-mail errado. Use seu e-mail @maplebearfreguesia.com.br.".
  - Logado: e-mail mostrado (não editável), campos na ordem do desenho, turmas e dispositivos vindos do banco, os dois avisos fixos e o botão "Enviar pedido" (desabilitado durante o envio).
  - Resultado: `disponivel` → "Pedido registrado. Há <n> disponíveis para você."; `parcial` → "Pedido registrado com conflito parcial: <motivo> O TI vai entrar em contato."; `conflito` → "Pedido registrado, mas <motivo> O TI vai entrar em contato.". Erro → mensagem `erro` da função.

- [ ] **Passo 1: Escrever `testes/regras.test.js`** com `hojeIso = '2026-11-11'`: pedido válido → `[]`; professor `' a '` → contém "Informe o nome do professor/a."; quantidade `0` e `41` → "Informe uma quantidade de 1 a 40."; data `2026-11-10` → "A data já passou."; data `2026-11-11` → válido; `inicio '09:00'`, `fim '09:00'` → "O horário final precisa ser depois do inicial."; observação com 501 caracteres → erro. `hojeEmSaoPaulo(new Date('2026-11-12T02:30:00Z'))` → `'2026-11-11'` (ainda dia 11 em São Paulo).
- [ ] **Passo 2: Rodar `npm test`.** Esperado: FAIL, módulo inexistente.
- [ ] **Passo 3: Implementar** `regras.js`.
- [ ] **Passo 4: Rodar `npm test`.** Esperado: PASS.
- [ ] **Passo 5: Implementar** `index.html`, `estilo.css`, `supabase.js` e `formulario.js`. A chave publicável vem de `get_publishable_keys`.
- [ ] **Passo 6: Testar no navegador** com um servidor local (`.claude/launch.json`, `npx serve -l 5173`). Incluir `http://localhost:5173` nas Redirect URLs do Supabase e nas origens do client OAuth: é um passo do responsável. Conferir login, envio de um pedido fictício, mensagem de resultado e o e-mail recebido. Depois, apagar o pedido de teste pelo SQL Editor.
- [ ] **Passo 7: Commit** "Formulário de pedido".

### Tarefa 6: Painel do responsável

**Arquivos:**
- Criar: `painel.html`, `js/painel.js`
- Modificar: `js/supabase.js`, `css/estilo.css`

**Interfaces:**
- Consome: `marcar_andamento`, `checar_de_novo` (Tarefa 3), `turmas.alunos`.
- Produz em `js/supabase.js`: `listarPedidos({ de: string, ate: string, andamento?: string }): Promise<Pedido[]>`, ordenado por `data, inicio, criado_em`; `marcarAndamento(id, andamento)`; `checarDeNovo(id)`; `salvarAlunos(nome, alunos)`. Erro `42501` → "Acesso só do responsável.".
- Tela:
  - Sem responsável logado: "Acesso só do responsável." e nenhum dado.
  - Filtro de período (padrão: hoje até +14 dias) e de andamento (padrão: todos menos `cancelado`).
  - Pedidos agrupados por data. Cada linha mostra horário, turma, professor, dispositivo, "reservados/pedidos", selo de checagem (Disponível / Conflito parcial / Conflito, com o motivo) e um ícone quando `aviso_enviado = false` (Foco 5).
  - Botões por linha: "Entregue", "Para amanhã", "Para depois", "Cancelar" (pede confirmação) e "Checar de novo" (só em `parcial` ou `conflito`).
  - Para cada horário do dia, o total em uso por dispositivo ("iPads: 30/40").
  - Aba "Turmas": editar `alunos` por turma.

- [ ] **Passo 1: Implementar** as funções de `supabase.js` e a tela.
- [ ] **Passo 2: Testar no navegador** com o responsável cadastrado em `responsaveis` (passo do responsável, no SQL Editor). Criar três pedidos fictícios que formem `disponivel`, `parcial` e `conflito`, marcar `entregue`, cancelar o primeiro e usar "Checar de novo" no `parcial` (deve virar `disponivel`). Entrar com outra conta da escola e confirmar "Acesso só do responsável.". Apagar os pedidos de teste.
- [ ] **Passo 3: Commit** "Painel do responsável".

### Tarefa 7: Publicação

- [ ] **Passo 1: Pedir confirmação e fazer o push** dos commits.
- [ ] **Passo 2: Pedir confirmação e ativar o GitHub Pages** (`main`, pasta raiz) com `gh api -X POST repos/maple-freguesia/solicitacao-tablets/pages -f "source[branch]=main" -f "source[path]=/"`.
- [ ] **Passo 3: Passo do responsável:** em Supabase → Authentication → URL Configuration, conferir a Site URL e a Redirect URL `https://maple-freguesia.github.io/solicitacao-tablets/` (e `.../painel.html`). Conferir `PAINEL_URL` nos segredos.
- [ ] **Passo 4: Conferir em produção:** um pedido fictício pelo formulário publicado, o e-mail recebido e o pedido no painel. Apagar o pedido de teste.
- [ ] **Passo 5: Verificar segredos no repositório:** `git grep -nE "sb_secret|service_role|GOCSPX|refresh_token\"?\s*[:=]|@maplebearfreguesia\.com\.br"`. Esperado: só o domínio em textos e regras, nenhum e-mail de pessoa e nenhuma chave secreta.
- [ ] **Passo 6: Atualizar o README** com o link do formulário e do painel, e fazer o commit "Publicação".
