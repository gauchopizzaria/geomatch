---
description: Pega um card do Trello e leva até "Pronto p/ Deploy" com o time de desenvolvimento (plano → branch → implementação → specs → revisão → docs)
argument-hint: <link ou id do card do Trello>
---

Execute o fluxo completo do escritório GeoMatch para o card: $ARGUMENTS

1. **Ler o card** pelo conector Trello (título, descrição, checklist, comentários). Se o
   conector não estiver conectado, pare e peça para conectar o Trello.
2. **Planejar** com o agente `gm-tech-lead`. Mostre o plano e as perguntas em aberto e
   **espere minha aprovação** antes de alterar código.
3. **Branch**: `git switch main`, `git pull`, `git switch -c card/<id-curto>-<slug>`.
   Mova o card para `Em Desenvolvimento` e comente o nome da branch.
4. **Implementar** delegando para os agentes que o plano indicar
   (`gm-backend-rails`, `gm-frontend-hotwire`, `gm-pagamentos`). Pagamento sempre com `gm-pagamentos`.
5. **Testar** com `gm-qa-rspec` (resultado real dos comandos).
6. **Revisar** com `gm-revisor-seguranca`. Se BLOQUEADO, volte ao passo 4.
7. **Documentar** com `gm-documentador`.
8. **Commit** na branch com mensagem `[#<id-curto>] <resumo>` (nunca na `main`; não faça push
   sem eu pedir). Mova o card para `Em Revisão/QA` e comente: specs, veredito, arquivos.
9. Termine com o resumo e a pergunta: "Abrir PR / fazer push?"
