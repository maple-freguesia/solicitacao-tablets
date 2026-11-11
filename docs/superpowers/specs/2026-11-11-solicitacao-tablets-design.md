# Solicitação de iPads e Tablets — Maple Bear Freguesia (unidade Bananal)

## Intenção

Substituir o Google Forms atual de agendamento de iPads e tablets por um sistema próprio, que:
- aceita o pedido de um professor pelo mesmo formulário de hoje;
- verifica conflitos de horário e de quantidade automaticamente, na ordem de chegada;
- avisa o responsável por e-mail a cada pedido novo;
- oferece um painel para acompanhar e marcar o status de cada pedido.

## Objetivos

- Formulário próprio, com os mesmos campos e os mesmos avisos do formulário atual.
- Checagem automática de conflito por dispositivo, dia e período.
- Painel com status: disponível, conflito parcial, entregue, para amanhã, para depois.
- Aviso por e-mail para o responsável a cada pedido.
- Acesso restrito: formulário só para contas @maplebearfreguesia.com.br; painel só para o responsável.

## Não objetivos

- Não atende a unidade Quitite. Só a unidade Bananal.
- Não substitui o aviso aos professores: quem avisa continua sendo o responsável.
- Não agenda automaticamente sem decisão humana quando há conflito parcial.

## Antiobjetivos

- Dados de pessoas (professores, alunos, números de turma) nunca entram no repositório público.
- Nenhuma leitura pública do banco de dados.

## Campos do formulário

- Professor/a (texto, obrigatório)
- Turma (lista, obrigatório): Year 1, Year 2A, Year 2B, Year 3, Year 4, Year 5, Year 6, Year 7, Year 8, Year 9
- Dispositivo (escolha, obrigatório): iPad ou Tablet Samsung
- Quantidade (número, obrigatório)
- Data (obrigatório)
- Horário inicial de uso (obrigatório)
- Horário final de uso (obrigatório)
- Observação (texto, opcional)
- E-mail: preenchido pelo login Google

Avisos mantidos na tela: o educador é responsável pelos dispositivos e devolve ao TI (ramal 219) ao fim da aula. Em caso de conflito, os professores são informados e é feita uma tentativa de arranjo.

## Regras de conflito

- Estoques separados: 40 iPads e 3 Tablets Samsung.
- Um pedido é comparado com os pedidos ativos do mesmo dispositivo, no mesmo dia e período.
- Período de aula: intervalo de horário definido pelo responsável (suposição, a confirmar).
- Ordem de prioridade: data e hora do envio.
- O teto de cada pedido é o número de alunos da turma (valores guardados fora do repositório).
- Se o pedido cabe inteiro: status "disponível".
- Se não cabe inteiro: sistema sugere a quantidade que sobrou e marca "conflito parcial", com o motivo.
- Se não sobra nada: status "conflito".

## Painel

- Lista de pedidos com professor, turma, dispositivo, quantidade, data, horário e status.
- Mudança de status com um clique: disponível, conflito, entregue, para amanhã, para depois.
- Histórico de mudanças de status.
- Acesso só para o e-mail do responsável.

## Avisos por e-mail

- A cada pedido novo, e-mail com o resultado da checagem para a conta institucional da escola, enviado e recebido por ela mesma. O endereço fica só no segredo `AVISO_PARA` do Supabase, fora do repositório.

## Arquitetura

- **Página do formulário e do painel:** HTML estático no GitHub Pages, repositório público `maple-freguesia/solicitacao-tablets`.
- **Banco de dados:** Supabase (plano gratuito), projeto criado na organização da escola.
- **Funções de borda (Supabase Edge Functions):** checagem de conflito e envio do e-mail. Ficam no servidor, não no navegador.
- **Login:** Google, com credencial OAuth do tipo "Interno" no Google Workspace da escola.
- **Regras de acesso (RLS):** ninguém lê o banco sem login; só o responsável lê e altera pedidos; o envio de pedido exige conta @maplebearfreguesia.com.br.

## Segurança e privacidade

- O repositório público guarda só código e documentação.
- A chave pública do Supabase fica no código, por ser pública por desenho, desde que as regras de acesso estejam ativas.
- Chaves secretas, e-mails e números de alunos não entram no repositório.
- Antes de cada envio, checagem automática de segredos.

## O que fica por conta do responsável

- Criar o projeto no Supabase, na organização da escola.
- Criar a credencial Google OAuth "Interno" no Google Cloud da escola.
- Informar a lista de alunos por turma (teto por pedido).
- Confirmar os horários de período de aula.

## Suposições a confirmar

- O conflito é por dia e período de aula, pela ordem de envio.
- Os 3 Samsung são um estoque separado dos 40 iPads.
- Os horários de período de aula serão definidos pelo responsável.

## Próximo passo

Plano de implementação (superpowers:writing-plans), depois da aprovação deste documento.
