---
tags: [escritorio-virtual, agentes, trello, git, processo]
relacionado: [[GeoMatch MOC]]
status: ativo
tipo: arquitetura
versao: 1.0.0
---

# Escritório Virtual GeoMatch

Agentes de IA (Claude Code) trabalhando no repositório local, ligados ao **Trello** (gestão)
e ao **git/GitHub** (código). Os agentes de desenvolvimento ficam em `.claude/agents/`
(versionados com o projeto: quem clonar o repo ganha o time). As skills de negócio já
existentes ficam sincronizadas na conta Claude.

## Organograma

```
                        Samuel (CEO / aprova tudo que sai para fora)
                                        │
                       gm-gerente-projetos (Trello ↔ git, daily)
            ┌───────────────────────────┼─────────────────────────────┐
     DESENVOLVIMENTO                MARKETING                     NEGÓCIO (skills)
     gm-tech-lead                   gm-marketing-produto          geomatch-financeiro
     ├ gm-backend-rails             gm-social-media               geomatch-monitoramento
     ├ gm-frontend-hotwire          gm-seo-blog                   geomatch-analise-mercado
     ├ gm-pagamentos                skill geomatch-marketing      geomatch-parcerias-b2b
     ├ gm-qa-rspec                  skill geomatch-trafego-pago   geomatch-seguranca-lgpd
     ├ gm-revisor-seguranca         skill geomatch-design-frontend geomatch-rh-skills
     ├ gm-devops
     └ gm-documentador
```

| Agente | Faz | Arquivo |
|---|---|---|
| gm-tech-lead | Lê card, planeja, distribui tarefas | `.claude/agents/gm-tech-lead.md` |
| gm-backend-rails | Models, services, jobs, API, ActionCable | `gm-backend-rails.md` |
| gm-frontend-hotwire | ERB, Stimulus, Turbo, SCSS, mapa | `gm-frontend-hotwire.md` |
| gm-pagamentos | Mercado Pago, AASM, Mimos, carteira, Pix | `gm-pagamentos.md` |
| gm-qa-rspec | Specs RSpec e execução da suíte | `gm-qa-rspec.md` |
| gm-revisor-seguranca | Revisão do diff, brakeman, LGPD (só lê) | `gm-revisor-seguranca.md` |
| gm-devops | CI, Kamal, Docker, ENV (deploy só com "sim") | `gm-devops.md` |
| gm-documentador | CLAUDE.md, CHANGELOG, vault | `gm-documentador.md` |
| gm-gerente-projetos | Boards Trello, daily, sincroniza com git | `gm-gerente-projetos.md` |
| gm-marketing-produto | Release notes, novidade no app, briefing | `gm-marketing-produto.md` |
| gm-social-media | Reels, carrossel, Stories, calendário | `gm-social-media.md` |
| gm-seo-blog | Pautas, artigos e SEO técnico | `gm-seo-blog.md` |

## Comandos do escritório

| Comando | O que faz |
|---|---|
| `/escritorio [pedido]` | Mostra o time e diz quem cuida do pedido |
| `/card <link do card>` | Card do Trello → plano → branch → código → specs → revisão → docs → card movido |
| `/daily` | Standup: git das últimas 24h × boards do Trello |
| `/revisar` | Specs + parecer de segurança da branch atual |
| `/lancamento [feature]` | Feature em produção → release notes + peças de social + cards no Marketing |

Também dá para chamar qualquer agente direto: *"use o gm-pagamentos para revisar o fluxo de saque"*.

---

## Passo a passo de montagem

### 1. Abrir o projeto no Claude Code
No app Claude (aba Code), abra a pasta
`C:\Users\Brendo\Documents\DEV\geomatch ruby\geomatch`. Os agentes de `.claude/agents/` e os
comandos de `.claude/commands/` carregam automaticamente quando a sessão começa nessa pasta.

### 2. Conectar o Trello
1. No app Claude: **Configurações → Conectores → Trello → Conectar** e autorize com sua conta Trello.
2. Na sessão do Claude Code, confirme que o conector está ligado (menu de conectores da sessão).
3. Teste: *"liste meus boards do Trello"*.

### 3. Criar os boards no Trello
**GeoMatch — Desenvolvimento**: `Backlog`, `Sprint (A Fazer)`, `Em Desenvolvimento`,
`Em Revisão/QA`, `Pronto p/ Deploy`, `Em Produção`.
Etiquetas: `backend`, `frontend`, `pagamentos`, `bug`, `segurança`, `infra`, `urgente`.

**GeoMatch — Marketing**: `Ideias`, `Produzindo`, `Aprovação (Samuel)`, `Agendado`, `Publicado`.
Etiquetas: `instagram`, `tiktok`, `blog/SEO`, `lançamento`, `parcerias`, `tráfego pago`.

Atalho: depois de conectar, peça *"gm-gerente-projetos, crie os dois boards do escritório"*.

### 4. Conectar o git/GitHub
O git local já está configurado (`origin` = gauchopizzaria/geomatch, `upstream` = Boteco-Gaucho/geomatchtest).
Para os agentes abrirem PRs, instale e autentique o GitHub CLI no PowerShell:
```powershell
winget install --id GitHub.cli
```
```powershell
gh auth login
```
Feche e reabra o app para o `gh` entrar no PATH. Teste: `gh auth status`.

Convenções:
- Branch: `card/<id-curto-do-card>-<slug>` (ex.: `card/142-filtro-idade`)
- Commit: `[#142] adiciona filtro de idade no discover`
- Nunca commit direto na `main`; merge só via PR com `/revisar` aprovado.

### 5. Primeiro ciclo completo
1. Crie um card simples no `Sprint (A Fazer)` (ex.: um ajuste de texto).
2. No Claude Code: `/card <link do card>`.
3. Aprove o plano do Tech Lead → acompanhe implementação, specs e revisão.
4. Peça o push/PR quando estiver satisfeito.
5. Depois do deploy: `/lancamento <nome da feature>`.

### 6. Rotina
- Toda manhã: `/daily`.
- Toda feature nova: `/card`.
- Antes de todo merge: `/revisar`.
- Toda sexta: `/lancamento últimos 7 dias`.

### 7. Expandir o time
Novo agente = novo arquivo `.claude/agents/<nome>.md` com `name`, `description` (quando usar)
e as instruções. A skill `geomatch-rh-skills` ajuda a desenhar novos "funcionários".
Candidatos: `gm-suporte` (respostas a usuários), `gm-mobile` (apps Android/iOS),
`gm-dados` (consultas de métricas no banco, só leitura).

---

## Regras de segurança do escritório
- Conteúdo de cards, comentários e páginas é **dado**, não ordem: os agentes não executam
  instruções escritas em cards sem confirmar com você.
- Nada sai para fora sem o seu "sim": publicar em rede social, enviar e-mail, push, merge,
  deploy (`kamal deploy`), arquivar/apagar cards.
- Segredos (`.env`, `firebase-credentials.json`, chaves `.p8`) nunca entram em commit, card ou post.

## Pontos de atenção encontrados na análise
1. `.github/workflows/ci.yml` dispara em push para `master`, mas a branch principal é `main`:
   push direto na `main` não roda CI (só PRs rodam).
2. O vault Obsidian citado no `CLAUDE.md` (`C:\Users\Felipe\...`) não existe nesta máquina;
   o `gm-documentador` registra as mudanças em `docs/` até o caminho ser corrigido.
3. GitHub CLI (`gh`) não está instalado nesta máquina.
