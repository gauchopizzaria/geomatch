---
description: Revisão de segurança e qualidade da branch atual antes do merge (brakeman, bundler-audit, rubocop, specs e checklist das Regras Críticas)
---

Na branch atual:
1. `gm-qa-rspec`: rode as specs das áreas alteradas em `git diff main...HEAD --stat` e reporte o resultado real.
2. `gm-revisor-seguranca`: parecer completo sobre o diff.
3. Resuma o veredito. Se houver card do Trello ligado à branch (`card/<id>-...`), pergunte se
   devo comentar o veredito no card. $ARGUMENTS
