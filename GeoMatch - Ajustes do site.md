# GeoMatch: ajustes do site para colar no Claude Code

Coloque este arquivo e a imagem geomatch-compartilhamento.png na pasta do projeto. Depois, cole o bloco abaixo.

```text
Leia o arquivo "GeoMatch - Ajustes do site.md" inteiro e o CLAUDE.md antes de mudar qualquer coisa. Ele é a lista de ajustes do site e vale no lugar de pedidos anteriores sobre a landing.
Regras:
- Não altere o título principal nem as faixas .hl, os depoimentos e o botão "Baixar para iPhone / App Store".
- Trabalhe na branch ajustes-site. Não faça deploy, push nem merge.
- Faça em 4 partes e pare ao fim de cada uma para eu aprovar: (A) itens 1, 2, 3, 7, 11 e 13; (B) itens 4, 5, 6, 8 e 10; (C) item 9; (D) item 12.
- O item 14 é manual, no Google Play Console: só me lembre dele.
- Em produção as migrations não rodam sozinhas. Para cada mudança de banco, crie a migration, me dê o SQL e garanta que o site não quebre se a tabela ou coluna ainda não existir.
- Use só regras e números que existem no código ou neste arquivo. Se faltar algo, pergunte.
- Escreva testes. Ao fim de cada parte, mostre prints em 375 px e 1280 px, os arquivos alterados e o resultado dos testes.
- Na parte D, antes de redirecionar, liste tudo o que usa cada domínio e me espere confirmar o principal.
Comece pela parte A.
```

---

# Lista completa de ajustes

### Regras para este trabalho

**Este documento vale no lugar do pedido anterior sobre a página inicial.**

**Não mexer:**

- no título "Veja quem está aqui agora" e nas faixas douradas: o corte é proposital;
- nos depoimentos;
- no botão "Baixar para iPhone / App Store".

**Prioridade:** as falhas de segurança dos passos 1, 2 e 3 do documento "Prompts para o Claude Code" vêm antes deste, porque o app já está público no Google Play.

### 1. Corrigir textos e preços

| Onde | Hoje | Trocar por |
|---|---|---|
| Página inicial, preço do Gold | R$ 47,90/mês | R$ 47,99/mês, lido do banco |
| Página inicial, texto final | "de qualquer idade" | "para maiores de 18 anos (18+)" |
| `/suporte`, renovação | "Os planos pagos não renovam sozinhos..." | Texto abaixo |
| Encerrar conta, no app | "os planos não renovam sozinhos" | "A assinatura no cartão será cancelada e não haverá novas cobranças." |

**Resposta nova em `/suporte`, "Como cancelar minha assinatura?":**

> Depende de como você pagou. No cartão, a assinatura renova todo mês até você cancelar em Meu Perfil › Cancelar assinatura. O plano continua até o fim do período já pago. No Pix ou débito, você paga só 1 mês e o plano não renova. Para pedir reembolso, escreva para suporte@geomatchbr.com.

O texto da tela de encerrar conta só deve ir ao ar se a assinatura for mesmo cancelada no Mercado Pago.

### 2. Página de planos

- **Modo oculto aparece bloqueado no Gold.** A página inicial vende esse recurso, e o código o libera para o Gold. Falta a chave `allow_invisible: true` nos recursos do plano no banco. Corrigir e testar com uma conta Gold.
- **Mensagens no Plus:** a página mostra como não incluídas, mas o código (`User#can_send_message?`) libera sem limite. **O Samuel precisa decidir qual vale.** Até lá, não anunciar mensagens ilimitadas no Plus.
- **Rodapé com links mortos.** Vagas, Acessibilidade, Informações Gerais, Blog, Centro de Segurança, Relatório de Confiança, Contato, Regras de Participação, Política de Cookies, Facebook, LinkedIn e Instagram apontam para `#`. Usar o rodapé do item 7 em todas as páginas públicas.
- **"GeoMatch Inc."** no mesmo rodapé: remover.

### 3. Mostrar o Plus na página inicial

Colocar o Plus ao lado do Gold, com preço e recursos lidos do banco.

> **GeoMatch Plus · R$ 19,99/mês**
>
> Descubra quem curtiu você e aproveite o mapa sem limites.
>
> - Interação ilimitada no mapa
> - Veja quem curtiu você
> - Veja quem você curtiu
>
> Botão: **Assinar Plus**

No Gold, tirar "A partir de" e deixar **R$ 47,99/mês**.

### 4. Nova seção: Mimos

> **Mimos: um jeito carinhoso de chamar atenção**
>
> Envie um presente virtual para quem chamou sua atenção.
>
> 1. **Escolha o Mimo.** Tem opções prontas ou do seu jeito.
> 2. **A pessoa recebe na carteira.** De cada Mimo, 88% ficam com ela e 12% com o GeoMatch.
> 3. **Ela usa ou saca.** O saldo serve para enviar Mimos e assinar planos, ou para sacar via Pix a partir de R$ 300, 2 dias após o recebimento.
>
> *Mimos são presentes simbólicos em forma de valor. Você não compra o produto ilustrado, e enviar um Mimo não obriga ninguém a responder.*

Ler a taxa, o mínimo e o prazo da configuração, sem fixar no texto.

### 5. Nova seção: perguntas frequentes

**Preciso pagar para usar?** Não. Dá para usar de graça, com limites diários. Os planos Plus e Gold liberam mais recursos.

**Quem pode me ver?** No mapa, só quem está a até 300 metros. Seu perfil também pode aparecer nas sugestões e na busca por cidade.

**Minha localização exata aparece no mapa?** Não. O mapa mostra um ponto aproximado, que muda de tempos em tempos.

**Posso sair do mapa?** Sim, quando quiser, em Privacidade e localização.

**Preciso dar match para conversar?** Não. Você pode mandar mensagem direto, dentro dos limites do seu plano.

**Qual é a idade mínima?** 18 anos. O GeoMatch é proibido para menores.

**O que é o selo de verificado?** Ele indica que a pessoa enviou documento e selfie e que eles foram analisados.

**Como denuncio ou bloqueio alguém?** Abra o perfil da pessoa e toque em Denunciar ou Bloquear. Em perigo, ligue 190.

**Tem para iPhone e Android?** Sim. No Android, pelo Google Play. No iPhone, a versão atual é um teste, instalado pelo TestFlight.

**Como excluo minha conta?** No app, em Perfil › Configurações › Encerrar conta, ou na página de exclusão de conta do site.

### 6. Nova seção: empresas e imprensa

> **Quer o GeoMatch no seu evento ou estabelecimento?**
>
> Bares, festas, academias, faculdades, marcas e imprensa: fale com a gente.
>
> Botão: **Falar com a equipe**

O botão abre um e-mail para **suporte@geomatchbr.com** com o assunto "Parceria ou imprensa".

### 7. Rodapé único

Usar em todas as páginas públicas:

- **18+ · Proibido para menores de 18 anos**
- Termos de Uso · Política de Privacidade · Ajuda · Exclusão de conta
- Empresas e imprensa · suporte@geomatchbr.com (clicável) · @geomatchbr
- CNPJ 64.653.020/0001-44 · © 2026 GeoMatch

### 8. Imagem ao compartilhar o link

A imagem atual é SVG, formato que muitos aplicativos não mostram. Usar o arquivo **geomatch-compartilhamento.png** (1200 × 630), que vai junto.

- Salvar em endereço fixo e público, como `/geomatch-compartilhamento.png`.
- Usar em `og:image` e `twitter:image`, com largura, altura e texto alternativo.
- Título: **GeoMatch: veja quem está perto de você agora**
- Descrição: **Pessoas a até 300 metros, num mapa em tempo real. Converse sem esperar match. 18+**
- Testar enviando o link no WhatsApp.

### 9. Medidor interno de visitas

O medidor será **nosso, dentro da Central de administração**, sem Google Analytics nem outra empresa.

**O que mostrar:**

- visitas e visitantes estimados por dia, semana e mês;
- páginas mais vistas;
- de onde a pessoa veio: Instagram, WhatsApp, Google, outdoor, direto;
- celular ou computador;
- cliques em Baixar para iPhone, Baixar para Android, Cadastrar, Assinar e Empresas;
- quantas visitas viraram cadastro, por origem.

**Como proteger a privacidade:**

- não usar cookie de rastreamento;
- não gravar IP, nome, e-mail nem localização;
- para estimar visitantes, usar um código embaralhado que muda todo dia e não permite voltar à pessoa;
- guardar os registros detalhados por 90 dias e, depois, só os totais;
- não contar robôs, administradores nem áreas com login.

**Link do outdoor:** criar o endereço `/outdoor`, que leva à página inicial e marca a visita como "outdoor". O QR Code usa esse endereço. Fazer o mesmo com `/insta`.

**Texto para a Política de Privacidade:**

> Medimos visitas ao site com uma ferramenta própria, sem cookies de rastreamento. Registramos a página, a origem da visita, o tipo de aparelho e os cliques nos botões, sem guardar seu IP nem identificar você.

### 10. Tela do chat

Na parte "Sem match. Sem espera.", trocar a imagem `app-perfil.png`, que mostra um perfil, por uma tela real de conversa. Usar conta de teste, com nome, foto e mensagens fictícios.

### 11. Tirar o blog

O blog está vazio. Redirecionar `/blog` e os endereços abaixo dele para a página inicial, com redirecionamento temporário (302), e tirar do rodapé e do mapa do site. Manter o código para o futuro.

### 12. Um endereço só

Hoje `geomatchbr.com` e `geomatchbr.com.br` mostram o mesmo site. **Fica como principal o que está no link do Instagram @geomatchbr.** Conferir na bio antes de começar.

- Redirecionar o outro para o principal, mantendo a página e os parâmetros.
- **Antes, atualizar e testar:** login com Google, Mercado Pago, Banco Inter, avisos de pagamento (webhooks), apps de iPhone e Android, link dos Termos no Google Play e e-mails.
- Não redirecionar os endereços de webhook e de API: aviso de pagamento pode se perder.
- Não cancelar nenhum domínio. O e-mail **suporte@geomatchbr.com** depende do `.com`.
- Usar só o endereço principal no mapa do site, no `robots.txt` e nas páginas.
- Trocar `suporte@geomatch.com.br` por `suporte@geomatchbr.com` em todo o projeto.

### 13. Ajustes gerais

- Traduzir as páginas de erro (400, 404, 422, 500 e navegador antigo) e colocar um botão para voltar ao início.
- Dar título e descrição próprios a Planos, Ajuda, Cadastro, Entrar e Privacidade.
- Tirar do mapa do site as páginas que pedem login (`/safety_center` e `/discover_3d`).
- Não carregar as bibliotecas de mapa (Mapbox e Turf) na página inicial.

### 14. Questionário do Google Play

O Google Play mostra **"Compras no aplicativo (inclui itens aleatórios)"**. Isso indica sorteio ou caixa surpresa, que não encontramos no app. Quem tem acesso ao Play Console deve:

1. Abrir o app no Play Console e entrar em **Conteúdo do app › Classificação de conteúdo**.
2. Iniciar um novo questionário.
3. Responder **não** sobre compra de itens aleatórios, confirmando antes que não existe sorteio nem recompensa surpresa.
4. Responder **sim** quando perguntar sobre interação entre usuários, compartilhamento de localização e compras no app.
5. Conferir o resumo, manter 18 anos e enviar.
6. Revisar também a **Segurança dos dados**. Ela diz que os dados não são compartilhados com terceiros. Comparar com a regra do Google e com os serviços usados: Google, Cloudinary, Mapbox, Mercado Pago e Banco Inter.

Os nomes dos menus podem variar.

### Conferência antes de publicar

- [ ] Título, depoimentos e botão da App Store continuam iguais
- [ ] Preços iguais na página inicial e em Planos
- [ ] Modo oculto liberado no Gold
- [ ] Nenhum link leva a `#`
- [ ] O link mostra a imagem no WhatsApp
- [ ] `/outdoor` aparece no medidor de visitas
- [ ] Login, Pix, cartão e avisos de pagamento funcionam no endereço principal
- [ ] Testado em iPhone, Android e computador
