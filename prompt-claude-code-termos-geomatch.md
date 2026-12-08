# Prompt para o Claude Code — Criar a página de Termos de Uso do GeoMatch

> Copie todo o texto abaixo e cole no Claude Code, dentro da pasta do projeto do site do GeoMatch (geomatchbr.com).

---

Crie a página pública de **Termos de Uso (Termos de Serviço) do GeoMatch** no projeto deste site, pronta para eu colar a URL no Google Play Console.

## Contexto — não invente estes dados

- **App:** GeoMatch — app social de conexão por proximidade. Mostra pessoas reais a até 300 metros, em tempo real, num mapa. O usuário pode mandar mensagem direta sem esperar "match". Também tem filtro por cidade/estado, chat, verificação de identidade (documento + selfie, selo de verificado), bloqueio definitivo e Central de Segurança (Modo Pânico, compartilhar localização, denúncia rápida, ligar 190).
- **Operadora:** GeoMatch Tecnologia LTDA
- **CNPJ:** 64.653.020/0001-44
- **Site / domínio:** https://geomatchbr.com/
- **Plano pago:** GeoMatch Gold — interação ilimitada no mapa, mensagens ilimitadas, lista de quem curtiu você / quem você curtiu, modo oculto (navegar invisível), ocultar idade, voltar perfil não curtido, sem anúncios, badge Gold exclusivo.
- **Público:** apenas maiores de 18 anos.
- **Motivo desta página:** o Google Play Console, na declaração de status de comerciante (conta já declarada como comerciante), pede um URL de Termos de Serviço por app. O link será exibido para usuários no mundo todo no Google Play.

## Requisitos obrigatórios do Google Play para esta URL

A página precisa cumprir todos estes pontos, sem exceção:

1. URL ativa e publicamente acessível, começando com `https://`, com certificado SSL válido.
2. Acessível no mundo todo, sem restrição geográfica, sem VPN, sem login.
3. Exibida como página web padrão, legível no navegador — **não pode ser PDF nem arquivo para download**.
4. Conteúdo específico do app GeoMatch, não genérico.
5. Conteúdo legível sem JavaScript obrigatório — o texto precisa estar no HTML servido, não carregado só via JS no cliente.
6. URL final: `https://geomatchbr.com/termos`

## Primeiro passo: inspecione o projeto antes de criar qualquer coisa

1. Descubra o framework e o roteamento do site (Next.js, React/Vite, Astro, HTML estático, etc.) e siga exatamente esse padrão. Não troque de framework nem adicione dependências novas, salvo se for indispensável e você justificar.
2. Encontre as páginas legais já existentes, principalmente a **Política de Privacidade**, e descubra: qual é a rota dela, qual é o e-mail de contato/suporte usado nela, e qual é o layout/componente usado. Reutilize esse mesmo layout, os mesmos componentes de cabeçalho/rodapé, cores, tipografia e espaçamento do site.
3. Se já existir uma página de Termos, não crie uma segunda — atualize a existente para cumprir tudo deste prompt e me avise.
4. Não altere nenhuma outra página além de adicionar o link para os Termos no rodapé (e, se fizer sentido no layout atual, no menu). Não altere a Política de Privacidade.

## O que criar

1. **Rota principal:** `/termos`
   - Título da página: "Termos de Uso — GeoMatch"
   - Data de vigência / última atualização: **8 de dezembro de 2026**
2. **Alias:** `/termos-de-uso` redirecionando (301) para `/termos`, para não existir conteúdo duplicado.
3. **Link no rodapé do site:** "Termos de Uso" apontando para `/termos`, ao lado do link da Política de Privacidade.
4. **SEO / metadados:**
   - `<html lang="pt-BR">`
   - `<title>Termos de Uso — GeoMatch</title>`
   - Meta description em pt-BR, resumindo que são os termos de uso do app GeoMatch.
   - Canonical: `https://geomatchbr.com/termos`
   - Open Graph básico (title, description, url, type `website`).
5. **Design:** mesmo visual do restante do site (geomatchbr.com), responsivo e mobile-first, texto legível, hierarquia clara com `h1` único e `h2` por seção, sumário/índice no topo com links âncora para cada seção, versão para impressão legível.

## Conteúdo da página — escreva tudo em pt-BR, em linguagem clara e direta

Escreva o texto completo dos Termos, com estes dados reais (GeoMatch Tecnologia LTDA, CNPJ 64.653.020/0001-44, app GeoMatch, 18+, Gold) e estas seções, nesta ordem:

### 1. Identificação e aceite
Quem opera o app e o site (razão social + CNPJ), que ao criar conta, baixar ou usar o GeoMatch o usuário declara que leu, entendeu e aceita estes Termos e a Política de Privacidade, e que se não concordar não deve usar o app.

### 2. O que é o GeoMatch
Descrição fiel do serviço: conexão por proximidade em tempo real (até 300 m), mapa, mensagem direta sem match obrigatório, filtro por cidade/estado, verificação de identidade, segurança. Deixe claro que o GeoMatch é uma plataforma de conexão — não garante encontros, respostas nem resultados.

### 3. Elegibilidade e conta
Apenas maiores de 18 anos. Conta pessoal, intransferível e de responsabilidade do usuário. Dados verdadeiros e atualizados. Proibido criar conta para outra pessoa, com dados falsos ou sendo menor de 18 anos. O usuário é responsável por manter suas credenciais em sigilo e por tudo feito na conta dele.

### 4. Verificação de identidade
Como funciona a verificação (análise de documento e selfie) e o selo de verificado, que a verificação reduz mas não elimina o risco de perfis falsos, e que o GeoMatch pode pedir nova verificação, suspender ou recusar a verificação a qualquer momento.

### 5. Regras de uso e conduta
Licença limitada, pessoal, não exclusiva, intransferível e revogável para usar o app. Lista de condutas proibidas, incluindo: assédio, ameaças, violência, discriminação, conteúdo sexual não consensual, exploração, tentativa de contato com menores, perfis falsos, bots, spam, golpes, scraping, engenharia reversa, uso comercial não autorizado do app, e qualquer uso ilegal.

### 6. Conteúdo do usuário
Fotos, bio, mensagens e demais conteúdos enviados pelo usuário são de responsabilidade dele. O usuário concede ao GeoMatch licença para exibir esse conteúdo dentro do app para outros usuários, conforme o funcionamento do serviço. O GeoMatch pode moderar, ocultar ou remover conteúdo que viole estes Termos, sem aviso prévio.

### 7. Segurança, localização e encontros presenciais
Explique as proteções do app: localização aproximada e oscilante (nunca exata), visibilidade só para quem está a até 300 m, bloqueio definitivo, denúncia, Central de Segurança, Modo Pânico, compartilhar localização e ligar 190. Deixe claro que encontros presenciais são decisão e responsabilidade do usuário, recomende local público e movimentado, avisar alguém de confiança, e que o GeoMatch não se responsabiliza por condutas de outros usuários fora do app.

### 8. GeoMatch Gold — assinatura e pagamentos
Descreva o Gold e os benefícios listados no contexto acima. Escreva que: a assinatura é paga, o preço é o exibido na loja (Google Play / App Store) no momento da compra, a cobrança e a renovação automática são gerenciadas pela loja, o cancelamento deve ser feito na loja, e o Gold continua ativo até o fim do período já pago. Não invente preços, valores, duração de teste grátis nem condições promocionais — se não houver essa informação no projeto, escreva apenas que vale o que estiver exibido na loja no momento da compra.

### 9. Reembolsos
Reembolsos seguem a política da loja onde a compra foi feita (Google Play / App Store). O GeoMatch não processa reembolso direto de compras feitas pela loja.

### 10. Privacidade e proteção de dados
Resumo curto + link para a Política de Privacidade já existente no projeto, usando a rota real dela. Mencione que o tratamento de dados segue a LGPD (Lei nº 13.709/2018), incluindo dados de localização e de verificação de identidade, e que o usuário pode exercer seus direitos de titular pelos canais indicados na Política de Privacidade.

### 11. Moderação, suspensão e encerramento
O GeoMatch pode advertir, suspender ou encerrar/banir contas que violem estes Termos, inclusive em caso de denúncia procedente. Explique como o usuário pode excluir a conta dele (pelo caminho existente no app; se não souber o caminho exato, use o fluxo descrito no projeto e, se não encontrar, deixe marcado como item a confirmar) e que a exclusão pode manter alguns dados pelo prazo legal.

### 12. Tolerância zero a abuso e exploração infantil
Política de tolerância zero a material e condutas de abuso e exploração sexual infantil (CSAM/CSAE), conforme os Child Safety Standards do Google Play. Conteúdos e contas serão removidos, denunciados às autoridades e às plataformas competentes.

### 13. Propriedade intelectual
Marca, nome, design, textos e código do GeoMatch pertencem à GeoMatch Tecnologia LTDA ou a seus licenciadores. Proibido copiar, reproduzir ou usar a marca sem autorização.

### 14. Disponibilidade, alterações do serviço e responsabilidade
Serviço prestado "como está", podendo passar por manutenção, alteração ou descontinuação de funcionalidades. Limitação de responsabilidade dentro do permitido pelo Código de Defesa do Consumidor (Lei nº 8.078/1990): o GeoMatch não se responsabiliza por condutas de terceiros, por encontros presenciais nem por indisponibilidade temporária, sem excluir direitos que a lei garante ao consumidor.

### 15. Declaração de comerciante (para usuários do EEE e do Reino Unido)
Identifique a GeoMatch Tecnologia LTDA, CNPJ 64.653.020/0001-44, como a comerciante responsável pelo app, com os canais de contato do projeto, e inclua a autocertificação de que os produtos e serviços oferecidos cumprem a legislação aplicável.

### 16. Alterações destes Termos
O GeoMatch pode atualizar estes Termos; mudanças relevantes serão informadas no app/site e a data de atualização no topo será alterada. O uso contínuo após a atualização significa aceite dos novos Termos.

### 17. Lei aplicável e foro
Leis da República Federativa do Brasil, em especial Código de Defesa do Consumidor (Lei nº 8.078/1990), Marco Civil da Internet (Lei nº 12.965/2014) e LGPD (Lei nº 13.709/2018).

### 18. Contato
E-mail de suporte/contato do GeoMatch.

## Regras para os dados que você não encontrar no projeto

- **Não invente** e-mail de suporte, endereço físico, telefone, preços, prazos, caminho de exclusão de conta no app, cidade/foro, nem nome de pessoa.
- Use o e-mail, o link da Política de Privacidade e os demais dados **já existentes no projeto**. Se algum dado não existir no projeto, coloque um placeholder visível no formato `[CONFIRMAR: ...]` no texto e liste todos esses placeholders no relatório final, para eu preencher antes de publicar.
- Para o foro (seção 17), se o projeto não indicar cidade/estado da empresa, escreva apenas que se aplica a legislação brasileira e deixe `[CONFIRMAR: foro]` no relatório final — não invente uma cidade.
- Data de vigência: use 8 de dezembro de 2026, sem inventar outra data.

## Validação — faça antes de terminar

1. Rode o build do projeto e corrija qualquer erro que a nova página causar. Não deixe o build quebrado.
2. Suba o servidor local de preview e confirme que `https://localhost.../termos` (ou a rota local equivalente) retorna 200, mostra o texto completo dos Termos, e que os links do sumário, do rodapé e da Política de Privacidade funcionam.
3. Confirme que a página não exige login, não baixa arquivo e não depende de JavaScript para exibir o texto (verifique o HTML servido).
4. Verifique no mobile (largura ~390 px) se o texto não corta nem transborda.

## Não faça

- Não faça deploy automático nem publique nada em produção por conta própria — só deixe o build passando e me diga o comando de deploy do projeto.
- Não crie PDF, não crie arquivo para download, não crie rota atrás de login.
- Não altere preços, planos, textos do app nem a Política de Privacidade.

## Relatório final — me devolva, de forma curta

1. Arquivos criados e arquivos alterados.
2. URL final da página: `https://geomatchbr.com/termos` (e o alias `/termos-de-uso`).
3. Resultado do build e dos testes que você fez.
4. Lista de placeholders `[CONFIRMAR: ...]` que sobraram, se houver — e onde preencher cada um.
5. O comando de deploy do projeto, sem executá-lo.
