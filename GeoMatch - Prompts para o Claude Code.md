# GeoMatch: correções no Claude Code

Copie um bloco por vez, na ordem. Os textos do passo 12 estão no fim deste arquivo.

### Antes de começar

1. **Peça ao Felipe para acompanhar.** As correções mexem em login, dinheiro e dados pessoais.
2. **Tire o código do público.** O repositório `gauchopizzaria/geomatch` está aberto e é um *fork* (cópia) de outro. O GitHub normalmente não deixa tornar privado um fork de repositório público. O caminho mais seguro é criar um repositório novo, já privado, enviar o código para ele e religar o Render. Confira também se o repositório original está público.
3. **Faça backup do banco** no Render antes de cada mudança.
4. **Teste primeiro na homologação**, nunca direto no app real.
5. **Cole um passo por vez** no Claude Code, na ordem. Só avance quando o "Como conferir" der certo.

**Atenção ao banco:** as anotações do código dizem que, no Render, as mudanças de banco (*migrations*) não rodam sozinhas. Por isso, os prompts pedem o comando para aplicar à mão.

### Passo 0 · Regras para a sessão

Cole uma vez, no início:

```text
Você vai corrigir falhas de privacidade e segurança no GeoMatch (Rails). Regras para toda esta sessão:
- Leia o CLAUDE.md e os arquivos citados antes de mudar qualquer coisa.
- Trabalhe em uma branch nova chamada correcoes-lgpd. Não faça deploy, push nem merge.
- Faça só o que cada passo pedir. Se achar outro problema, me avise em vez de corrigir.
- Em produção as migrations não rodam sozinhas: para cada mudança de banco, crie a migration e me dê também o SQL para aplicar à mão, com aviso se ele travar ou alterar dados existentes. O código não pode quebrar se a coluna ainda não existir.
- Escreva testes para cada correção e rode a suíte.
- Nunca mostre nem grave senhas, tokens ou dados reais de usuários.
- Ao final de cada passo, explique em linguagem simples o que mudou, os arquivos, o resultado dos testes e o que preciso testar.
Responda apenas "Entendido" e aguarde o passo 1.
```

### Passo 1 · Exigir login para mudar a localização · URGENTE

**Problema:** qualquer pessoa pode alterar a posição de um usuário só com o número dele.

```text
Passo 1. A rota POST /api/atualizar_localizacao (app/controllers/api/locations_controller.rb) aceita qualquer user_id sem autenticação.
1. Exija Authorization: Bearer com o token do JwtService, como em UsersController#authenticate_for_location!.
2. Use sempre o usuário do token e ignore o user_id enviado.
3. Sem token, com token inválido ou expirado, responda 401 sem dizer se o usuário existe. Recuse também conta banida.
4. Valide latitude (-90 a 90) e longitude (-180 a 180) e recuse 0,0.
5. Adicione limite de requisições por usuário e por IP, sem bloquear o envio normal do app.
6. O JavaScript já passa o apiToken para window.Android.iniciarRastreioSegundoPlano(userId, apiToken). Me diga exatamente o que o app Android precisa enviar no cabeçalho, para eu conferir no código dele. Se versões antigas não enviarem o token, elas vão parar de atualizar a posição em segundo plano: me avise.
Teste: sem token, token inválido, token de A com user_id de B (não pode mudar B) e caso normal.
```

**Como conferir:** sem token, a resposta é 401. O mapa do Android continua funcionando.

### Passo 2 · Barrar menores de 18 anos · URGENTE

**Problema:** o limite de idade existe só na tela.

```text
Passo 2. A idade mínima de 18 anos só é conferida no campo HTML do onboarding.
1. Valide no model User: se houver data de nascimento, a pessoa precisa ter 18 anos completos. Recuse data futura ou anterior a 1900. Vale no onboarding, na edição de perfil e em qualquer API.
2. Não quebre contas antigas: liste em um rake task, só com IDs, as contas sem data ou com menos de 18 anos, para revisão manual. Não apague nada.
3. Depois do onboarding, a data de nascimento só pode ser corrigida pelo suporte.
4. Remova o fallback de idade 25 em app/javascript/map_3d.js: sem data, não mostre idade.
5. Na verificação de documentos (ImageModerationService), tente ler a data de nascimento. Se indicar menor de 18 ou for diferente do cadastro, mande para revisão manual e não aprove sozinho.
6. Proponha, sem implementar, 2 ou 3 formas de comprovar a idade antes de a pessoa aparecer no mapa, com custo, esforço e dados coletados. Considere que o ECA Digital (Lei 15.211/2025, art. 9º) não aceita autodeclaração em serviço impróprio para menores.
Teste: 17 anos e 364 dias, 18 anos hoje, data vazia e tentativa de burlar o formulário.
```

**Como conferir:** uma data de menor de idade é recusada mesmo mexendo no formulário.

### Passo 3 · Esconder a posição exata nos stories · URGENTE

**Problema:** a resposta dos stories inclui latitude e longitude exatas.

```text
Passo 3. Em app/models/story.rb, as_json chama super e devolve latitude, longitude e demais colunas. StoriesController#index entrega isso a quem está a até 50 km.
1. Troque por uma lista fechada: id, caption, created_at, user_id, primeiro nome, avatar, media_url e media_type. Nunca latitude, longitude, distance ou bearing.
2. No index, exclua bloqueados nos dois sentidos, contas ocultas, congeladas, banidas e quem desligou a localização.
3. Story não tem as colunas city e country que o reverse_geocoded_by tenta gravar. Remova essa parte se não for usada.
4. Limite tipo e tamanho do arquivo enviado.
5. Crie uma tarefa que apague story e arquivo após um prazo configurável, padrão de 30 dias.
6. Procure no projeto todo outras respostas a usuários comuns que devolvam coordenadas exatas e me liste.
Teste que nenhuma coordenada aparece no JSON.
```

**Como conferir:** peça ao Claude Code para mostrar um exemplo da resposta. Não pode haver `latitude` nem `longitude`.

### Passo 4 · Fechar a lista pública de perfis

**Problema:** a página `/profiles` mostra nomes completos de usuários a quem não tem conta e os chama de "anonimizados".

```text
Passo 4. PublicController#profiles (/profiles) exibe username, que é o nome completo, sem login.
1. Remova a página e redirecione /profiles para a home. Tire do sitemap e de links, se houver.
2. Verifique se outras telas mostram o nome completo a outros usuários. Onde só o primeiro nome basta, use o primeiro nome. No mapa (DiscoveryService devolve u.username) e nos stories, use o primeiro nome.
3. Me liste onde o nome completo ainda aparece e por quê.
```

**Como conferir:** abra `/profiles` sem login. Deve ir para a página inicial.

### Passo 5 · Guardar a prova do aceite e trocar as caixinhas

**Problema:** o app não registra quando a pessoa aceitou nem qual versão.

```text
Passo 5. Hoje terms_of_use e data_policy são só validados, sem registro.
1. Crie a tabela user_consents: user_id, kind (terms, privacy, marketing, background_location, interested_in, identity_verification), version, granted (boolean), created_at, ip, user_agent, source. Os registros são só de inclusão: retirar uma autorização cria uma nova linha.
2. Crie um único lugar no código para a versão atual dos Termos e da Política (comece em "2.0").
3. No cadastro, deixe três caixas, todas desmarcadas:
   - obrigatória: "Tenho 18 anos ou mais e li e aceito os Termos de Uso."
   - obrigatória: "Li a Política de Privacidade e sei como meus dados são usados."
   - opcional: "Quero receber novidades e promoções."
   Mantenha os links abrindo em outra aba.
4. A validação precisa falhar também quando o parâmetro não é enviado (hoje acceptance aceita nil). Aplique só na criação da conta e não quebre contas criadas por seeds, testes ou admin.
5. Grave os aceites na mesma transação que cria a conta, inclusive no cadastro iniciado pelo Google.
6. Quem já tem conta, ou aceitou versão antiga, vê uma tela de novo aceite antes de continuar, com opção de sair ou encerrar a conta. Não bloqueie suporte, Termos, Política nem exclusão de conta.
7. Em Privacidade e localização, mostre as autorizações dadas e permita retirar as opcionais.
8. Avisos promocionais (Announcement) só para quem autorizou. Separe de avisos de serviço ou segurança.
```

**Como conferir:** crie uma conta de teste e peça para ver o registro com data e versão.

### Passo 6 · Pedir a localização do jeito certo

**Problema:** o app rastreia em segundo plano, mas o texto diz que é só com o app aberto.

```text
Passo 6. live_location.js inicia rastreio em segundo plano no iPhone e no Android.
1. Antes do pedido do sistema, mostre uma tela explicando o uso. Texto: "Autorizo o uso da minha localização, inclusive com o app em segundo plano, para aparecer de forma aproximada a quem está a até 300 m. Posso desligar quando quiser." Botões: "Autorizar em segundo plano", "Só com o app aberto" e "Agora não".
2. Só chame startTracking ou iniciarRastreioSegundoPlano com autorização registrada em user_consents. Com "Só com o app aberto", não use segundo plano.
3. share_location nil hoje vale como ligado. Passe a exigir autorização, sem deixar o app inutilizável para quem negar.
4. Ao desligar a localização, apague latitude, longitude e last_location_updated_at, e pare o rastreio nativo.
5. No logout, pare o rastreio nativo e remova os tokens de notificação daquele aparelho.
6. UsersController#lead grava uma posição fixa quando a pessoa não tem localização. Restrinja isso ao ambiente de desenvolvimento e trate a falta de posição na tela.
7. Me diga o que precisa mudar nos apps nativos do iPhone e do Android, que não estão neste repositório.
```

**Como conferir:** negue a localização e veja se o app continua abrindo. Desligue-a e confirme que você some do mapa.

### Passo 7 · Autorização para "Quem quero conhecer"

```text
Passo 7. interested_in pode revelar orientação sexual e hoje é obrigatório e enviado aos outros usuários.
1. No onboarding, junto da pergunta, inclua uma caixa desmarcada: "Autorizo o uso dessa informação, que pode revelar minha orientação sexual, para sugerir perfis."
2. Inclua a opção "Prefiro não informar", que não exige a caixa e mostra sugestões gerais.
3. Crie uma opção separada "Mostrar no meu perfil", desligada por padrão. Só envie interested_in a outros usuários (mapa, broadcast, perfil e APIs) quando ela estiver ligada.
4. Registre em user_consents. Ao retirar a autorização, apague o valor.
5. Para quem já tem o dado salvo, esconda dos outros até a pessoa responder.
```

**Como conferir:** no perfil visto por outra conta, essa informação só aparece se você ligou a opção.

### Passo 8 · Documentos da verificação

**Problema:** a tela diz que os documentos não são compartilhados, mas eles vão ao Google e continuam guardados depois da aprovação. A aprovação manual também aponta para um arquivo que não existe mais.

```text
Passo 8.
1. Na tela de verificação, troque o aviso por uma caixa obrigatória e desmarcada: "Autorizo a análise do meu documento e da minha selfie, inclusive por serviço automatizado do Google, só para confirmar minha identidade. Eles serão apagados em até 30 dias." Use uma configuração para o prazo e registre em user_consents.
2. Apague document_front, document_back e selfie_with_document após a decisão (aprovação automática, manual ou recusa), respeitando o prazo. Crie uma tarefa diária e um comando para limpar os antigos, com modo de simulação primeiro.
3. ModerationController#verify_user usa user.verification_photo, que não existe no model User. Corrija e teste a aprovação manual.
4. Confirme que os documentos não ficam acessíveis por link público no Cloudinary ou no Active Storage. Só administradores podem abri-los, com link de curta duração. Hoje rails_blob_path pode ser aberto por quem tiver o link: avalie e proponha a solução antes de implementar.
5. Registre em admin_logs quem abriu ou decidiu cada verificação.
6. Na recusa, explique o motivo e permita pedir revisão humana.
7. O nome só precisa bater com o primeiro nome (name_present?). Exija nome e sobrenome ou mande para revisão manual.
```

**Como conferir:** aprove uma conta de teste e confirme que os três arquivos somem no prazo.

### Passo 9 · Parar de analisar o texto das conversas

**Problema:** um relatório do administrador conta palavras de conversas privadas, sem aviso.

```text
Passo 9.
1. Remova a rota e o controller word_cloud, o MessageAnalyzer e o SentimentAnalyzer (confirme antes que este não é usado). Tire a tela da Central em admin_central e do arquivo gerado em public/admin.
2. Remova political_interests de update_survey e das respostas da API. Opinião política é dado sensível. Me mostre quantas contas têm valor preenchido, sem mostrar os valores, e proponha a limpeza.
3. Em bi_export, aplique o mínimo de 50 pessoas por grupo, como em MarketReport. Hoje um grupo pode ter 1 pessoa.
4. Em live_map, mostre posição aproximada por padrão. A posição exata só com motivo informado e registro em admin_logs.
```

**Como conferir:** a "nuvem de palavras" não aparece mais no painel.

### Passo 10 · Encerrar conta sem perder dinheiro nem registros

**Problema:** a exclusão apaga a carteira sem avisar do saldo e apaga também os registros financeiros.

```text
Passo 10.
1. Se houver saldo, saque pendente ou Mimo em prazo de liberação, avise antes de encerrar e ofereça o saque via Pix ao titular, mesmo abaixo do mínimo. Não apague a carteira com valor a pagar.
2. Não destrua payments, mimo_transactions, withdrawal_requests e subscriptions junto com o usuário. Guarde o necessário por obrigação legal, separado e com acesso restrito, sem perfil, fotos ou conversas. Proponha o modelo antes de implementar.
3. Garanta que a exclusão de uma pessoa não apague o histórico financeiro da outra.
4. Corrija o texto do app: a tela de encerrar conta diz "os planos não renovam sozinhos", mas a assinatura no cartão renova. Escreva: "A assinatura no cartão será cancelada e não haverá novas cobranças."
5. Confirme que a assinatura foi cancelada no Mercado Pago. Se falhar, crie um alerta e tente de novo.
6. Na página pública de exclusão, confirme a posse da conta por e-mail antes de excluir.
7. Teste a exclusão de uma conta com conversas, Mimos, denúncias, saque e assinatura.
```

**Como conferir:** tente encerrar uma conta de teste com R$ 10 na carteira. O app precisa avisar.

### Passo 11 · Regras dos Mimos e da carteira

```text
Passo 11.
1. O Mimo para telefone (phone_gift_enabled) é cobrado, mas não encontrei o código que faz o resgate nem a devolução após gift_claim_days. Confirme. Se for isso, desligue o recurso por padrão e liste pagamentos já feitos nessa situação, para eu devolver.
2. MimoRefundService: quando o pagamento foi por Pix do Inter, não há mercado_pago_payment_id. O código pula o estorno externo, e credit_sender_wallet! também não credita, porque existe payment. Assim, quem recebeu perde o valor e quem pagou não recebe de volta. Confirme com um teste e corrija.
3. Em "Adicionar saldo", o texto "você pode sacar via Pix quando quiser" contradiz o mínimo de R$ 300. Troque por: "Saque via Pix a partir de R$ 300", lendo o valor da configuração.
4. Antes do primeiro envio, mostre: taxa de 12%, quanto a outra pessoa recebe, que não há obrigação de resposta e que é um presente simbólico.
5. Proponha limites diários e exigência de verificação para saque (kyc_required_to_withdraw), hoje desligada. Não mude sem eu aprovar.
```

**Como conferir:** faça um Mimo de teste na homologação, estorne e veja se o dinheiro volta a quem pagou.

### Passo 12 · Publicar os novos textos

**Só depois dos passos 1 a 11 e da revisão do advogado.** Preencha antes todos os campos [CONFIRMAR] e [DECIDIR].

```text
Passo 12. Vou colar os textos aprovados dos Termos e da Política.
1. Substitua o conteúdo de app/views/pages/terms.html.erb e app/views/pages/privacy.html.erb, mantendo o visual, o sumário, o acesso sem login e a leitura sem JavaScript.
2. Deixe uma política só: remova app/views/public/privacy.html.erb e redirecione /privacy (301) para /politica-de-privacidade.
3. Atualize os tópicos curtos em app/helpers/privacy_settings_helper.rb para dizerem o mesmo que a política.
4. Use suporte@geomatchbr.com em todo o projeto no lugar de suporte@geomatch.com.br.
5. Use a razão social exata que eu informar, inclusive na página de exclusão de conta e nos metadados.
6. Se ainda houver qualquer [CONFIRMAR] ou [DECIDIR] no texto, pare e me avise. Não publique.
7. Na landing:
   - tire "de qualquer idade" e escreva "maiores de 18 anos";
   - troque "garante que você está falando com uma pessoa real" por "indica que os documentos foram analisados";
   - tire "Sem perfis falsos";
   - corrija "Quem está longe não te vê", porque o perfil pode aparecer em sugestões e na busca por cidade;
   - me liste os depoimentos. Só podem ficar os reais e autorizados.
8. No Modo Pânico, deixe claro: "Prepara uma mensagem para alguém de confiança. Não chama a polícia nem a equipe do GeoMatch."
```

**Como conferir:** abra `/termos`, `/privacy` e `/politica-de-privacidade` sem login, no celular.

### Passo 13 · Registros e logs

```text
Passo 13.
1. config/environments/production.rb usa log_level :debug, que pode gravar dados pessoais. Mude para :info.
2. Em filter_parameter_logging, inclua latitude, longitude, phone, cpf, pix_key, birthdate, zip_code, street, document, selfie, content e message. Confira se isso não esconde erros úteis demais.
3. Tire dos logs e-mails, telefones e coordenadas escritos direto no código, inclusive nos console.log do navegador.
4. Proponha como guardar data, hora e IP de acesso por 6 meses, com acesso restrito (Marco Civil da Internet, art. 15), e apagar depois.
5. Crie uma tarefa que aplique os prazos de retenção da Política.
```

### Passo 14 · Conferência final

```text
Passo 14. Não altere código. Revise a branch correcoes-lgpd inteira.
1. Compare cada promessa dos Termos e da Política com o código e faça uma tabela: promessa, arquivo que cumpre, situação (cumpre, parcial ou não cumpre).
2. Rode os testes, o Brakeman e o bundler-audit e resuma os resultados.
3. Liste todas as mudanças de banco em ordem, com o SQL, e como voltar atrás.
4. Liste o que falta nos apps nativos do iPhone e do Android.
5. Liste os riscos que sobraram, do mais grave para o menos grave.
```

**Só publique quando a tabela não tiver nenhum "não cumpre".**

---

# Termos de Uso

> MINUTA. Só publique depois das correções e da revisão do advogado. Preencha todos os [CONFIRMAR] e [DECIDIR].

**Versão 2.0 · Vigente a partir de [CONFIRMAR: data da publicação]**

Estes Termos valem para o aplicativo e o site **GeoMatch**, operados por **[CONFIRMAR: razão social exata do cartão CNPJ]**, CNPJ 64.653.020/0001-44, com sede em [CONFIRMAR: endereço completo] ("GeoMatch", "nós").

### 1. Aceite

1.1. Ao marcar a caixa de aceite no cadastro, você declara que leu e aceita estes Termos. Se não concordar, não use o app.

1.2. A Política de Privacidade explica como usamos seus dados. As autorizações para localização em segundo plano, preferência de quem você quer conhecer e verificação de identidade são pedidas separadamente.

1.3. Guardamos a data, a hora e a versão do que você aceitou.

### 2. O que é o GeoMatch

2.1. O GeoMatch é um app de conexão por proximidade, que serve para amizade, networking, companhia para atividades e relacionamento. Ele mostra num mapa, de forma aproximada, pessoas que estão a até 300 metros.

2.2. **Seu perfil também pode aparecer fora desse raio**, para pessoas mais distantes:

- na tela inicial de sugestões, com uma distância aproximada;
- na busca por cidade e estado ("Explorar cidades").

2.3. Você pode mandar mensagem sem esperar um "match", dentro dos limites do seu plano. Outras pessoas também podem escrever para você. Bloqueie ou denuncie quem incomodar.

2.4. Não garantimos encontros, respostas nem resultados.

### 3. Quem pode usar

3.1. O GeoMatch é **só para maiores de 18 anos**. É proibido criar conta ou usar o app antes disso.

3.2. Podemos pedir prova de idade a qualquer momento e limitar ou suspender a conta até a confirmação.

3.3. Conta de menor de idade é encerrada assim que identificada.

3.4. A conta é pessoal e intransferível. Informe dados verdadeiros e mantenha-os atualizados.

3.5. Proteja sua senha. Se desconfiar de uso indevido, avise [suporte@geomatchbr.com](mailto:suporte@geomatchbr.com).

### 4. Verificação de identidade

4.1. Para se verificar, você envia fotos da frente e do verso de um documento e uma selfie segurando esse documento.

4.2. A análise é feita por **serviço automatizado** e, quando necessário, por nossa equipe. Você pode pedir que uma pessoa revise uma recusa.

4.3. **O selo indica que os documentos foram analisados. Ele não garante o caráter, as intenções nem o comportamento de ninguém.** Mantenha os cuidados da seção 7.

4.4. Podemos pedir nova verificação, recusar ou retirar o selo se houver indício de fraude.

### 5. Regras de conduta

É proibido usar o GeoMatch para:

- assediar, perseguir, ameaçar, intimidar ou praticar violência;
- discriminar por raça, cor, etnia, religião, origem, gênero, identidade de gênero, orientação sexual, deficiência ou qualquer outra condição;
- enviar conteúdo sexual sem o consentimento de quem recebe, ou divulgar imagem íntima de alguém sem autorização;
- oferecer ou contratar serviços sexuais, ou explorar pessoas de qualquer forma;
- procurar contato com menores de 18 anos;
- criar perfil falso ou se passar por outra pessoa;
- descobrir, registrar ou divulgar onde alguém mora, trabalha ou está;
- gravar, copiar ou divulgar conversas, fotos ou perfis de outras pessoas para expô-las;
- aplicar golpes, pedir dinheiro ou dados bancários, ou usar Mimos para lavagem de dinheiro ou outra fraude;
- usar robôs, contas em massa, coleta automática de dados ou localização falsa;
- enviar spam ou fazer publicidade sem autorização;
- burlar a segurança, a localização ou a moderação do app;
- qualquer finalidade ilegal.

### 6. Seu conteúdo

6.1. Você é responsável pelas fotos, vídeos, textos, áudios e mensagens que envia e deve ter o direito de usá-los.

6.2. Você continua dono do seu conteúdo. Você nos dá uma licença gratuita e não exclusiva para guardá-lo e exibi-lo dentro do app, só para o serviço funcionar. **Não usamos suas fotos em publicidade sem autorização separada.**

6.3. A licença termina quando o conteúdo é apagado, salvo cópias que a lei nos obrigue a guardar.

6.4. Podemos remover conteúdo que viole estes Termos. Você será informado do motivo e poderá contestar, salvo se o aviso atrapalhar uma investigação ou colocar alguém em risco.

### 7. Segurança, localização e encontros

7.1. Sua posição exata não é mostrada a outros usuários. O mapa exibe um ponto aproximado, que muda de tempos em tempos. **Mesmo assim, quem está perto pode reconhecer você ou deduzir onde você está.**

7.2. Com sua autorização, a localização também é usada com o app em segundo plano. Você pode desligá-la em Privacidade e localização ou nas configurações do celular.

7.3. **O Modo Pânico não chama a polícia nem a nossa equipe.** Ele prepara uma mensagem, com sua localização quando disponível, para você enviar a alguém de confiança. A opção de ligar para o 190 usa o telefone do seu aparelho. Em perigo, ligue 190.

7.4. Essas ferramentas dependem de internet, GPS, bateria e do aparelho e podem falhar. Não conte só com elas.

7.5. Encontrar alguém é uma decisão sua. Marque em lugar público e movimentado, avise uma pessoa de confiança e vá por conta própria.

7.6. Não fazemos checagem de antecedentes criminais dos usuários.

### 8. Planos e pagamentos

8.1. O GeoMatch tem um plano gratuito, com limites, e os planos pagos **Plus** e **Gold**. Os recursos, limites e preços de cada um são os mostrados na tela de planos no momento da compra.

8.2. **Assinatura mensal no cartão:** é cobrada **automaticamente todo mês** pelo Mercado Pago até você cancelar. Não recebemos o número do seu cartão.

8.3. **Pagamento de um período só** (Pix, débito ou saldo da carteira): não renova sozinho.

8.4. **Compra pela loja de aplicativos, se disponível:** cobrança, renovação, cancelamento e reembolso seguem as regras da loja.

8.5. Você pode cancelar quando quiser em Meu Perfil. O plano continua até o fim do período pago, sem novas cobranças.

8.6. Mudanças de preço da assinatura serão avisadas com pelo menos 30 dias de antecedência. Você pode cancelar antes de o novo valor valer.

8.7. Se a cobrança falhar após novas tentativas, a conta volta ao plano gratuito.

8.8. Também podemos vender créditos de mensagem avulsa, pelo preço mostrado na compra.

### 9. Mimos e carteira

9.1. **O que são.** Mimos são presentes simbólicos em forma de valor. Você não está comprando o produto ilustrado (uma flor, um jantar etc.).

9.2. **Taxa.** De cada Mimo, a GeoMatch fica com **12%** e quem recebe fica com 88%. Exemplo: um Mimo de R$ 100 gera R$ 88 na carteira de quem recebeu.

9.3. **Sem obrigação.** Enviar um Mimo não dá direito a resposta, conversa, encontro ou qualquer contrapartida. É proibido exigir algo em troca.

9.4. **Mimo do seu jeito.** O valor vai de R$ 5 a R$ 500, salvo outro limite mostrado no app.

9.5. **Carteira.** O saldo pode ser usado no app, para Mimos e planos, ou sacado. **A carteira não é conta bancária nem investimento, e o saldo não rende juros para você.**

9.6. **Saque:**

- mínimo de **R$ 300**;
- Mimos recebidos podem ser sacados **2 dias** após o recebimento;
- um pedido a cada 24 horas;
- só para chave Pix do **seu próprio CPF**;
- o pagamento é feito depois da nossa conferência, em geral em até 1 dia útil.

9.7. Podemos pedir verificação de identidade antes de liberar um saque.

9.8. **Estorno.** Se um pagamento for contestado, cancelado ou fraudulento, podemos estornar o Mimo e retirar o valor da carteira de quem recebeu, com aviso e direito de contestar.

9.9. **Suspeita de fraude.** Podemos reter um valor pelo tempo necessário à apuração, informando o motivo quando a lei permitir.

9.10. **Encerramento da conta.** Antes de encerrar, você será avisado se tiver saldo. **O valor disponível será pago via Pix ao titular, mesmo abaixo de R$ 300**, descontados apenas valores contestados ou sob apuração. [DECIDIR: confirmar esta regra]

9.11. Você é responsável por eventuais tributos sobre os valores que receber.

### 10. Arrependimento e reembolso

10.1. Em compras feitas pelo app ou site, você pode desistir em até **7 dias**, conforme o art. 49 do Código de Defesa do Consumidor, quando aplicável.

10.2. Peça pelo e-mail [suporte@geomatchbr.com](mailto:suporte@geomatchbr.com), informando a data e o valor. Compras feitas na loja de aplicativos devem ser tratadas com ela.

10.3. Se houver cobrança indevida ou falha nossa, corrigiremos ou devolveremos o valor, na forma da lei.

### 11. Moderação e encerramento

11.1. Podemos advertir, limitar, suspender ou banir contas que violem estes Termos. Em caso grave, a medida pode ser imediata.

11.2. Informaremos o motivo, e você poderá pedir revisão em [suporte@geomatchbr.com](mailto:suporte@geomatchbr.com), salvo restrição legal ou risco a alguém.

11.3. O banimento não elimina seu direito a valores legítimos da carteira.

11.4. Você pode **congelar** a conta, que fica oculta com os dados guardados, ou **encerrar** a conta em Perfil › Configurações ou na página de exclusão de conta.

11.5. A exclusão é concluída em até 30 dias. Alguns registros ficam guardados pelo prazo exigido por lei, como explica a Política de Privacidade.

### 12. Proteção de crianças e adolescentes

12.1. Temos **tolerância zero** com abuso e exploração sexual de crianças e adolescentes.

12.2. O conteúdo é removido, a conta é banida e o caso é comunicado às autoridades. Denuncie no app ou em [suporte@geomatchbr.com](mailto:suporte@geomatchbr.com).

### 13. Propriedade intelectual

A marca, o nome, o logotipo, o design, os textos e o código do GeoMatch pertencem à GeoMatch ou a seus licenciadores. É proibido copiá-los ou usá-los sem autorização por escrito.

### 14. Responsabilidade

14.1. Trabalhamos para manter o app seguro e disponível, mas pode haver falhas, manutenção e mudanças.

14.2. Nos limites da lei, não respondemos pela conduta de outros usuários, por encontros presenciais nem por problemas do seu aparelho, da sua internet ou de serviços de terceiros fora do nosso controle.

14.3. **Nada nestes Termos exclui ou reduz direitos que a lei garante a você como consumidor, nem nossa responsabilidade quando a lei a prevê.**

### 15. Mudanças nestes Termos

15.1. Mudanças relevantes serão avisadas no app ou por e-mail com pelo menos 15 dias de antecedência.

15.2. Quando a mudança afetar seus direitos ou obrigações, pediremos **novo aceite**. Se não concordar, você pode encerrar a conta sem custo.

### 16. Comerciante (usuários do EEE e do Reino Unido)

O comerciante responsável é [CONFIRMAR: razão social], CNPJ 64.653.020/0001-44, [CONFIRMAR: endereço], [suporte@geomatchbr.com](mailto:suporte@geomatchbr.com). Declaramos que oferecemos somente produtos e serviços que cumprem a legislação aplicável.

### 17. Lei e foro

Valem as leis brasileiras. Fica eleito o foro de Itabuna (BA) [CONFIRMAR: a sede informada é em Salvador], sem prejuízo do seu direito, como consumidor, de propor ação no foro do seu domicílio.

### 18. Contato

[suporte@geomatchbr.com](mailto:suporte@geomatchbr.com) · geomatchbr.com

---

# Política de Privacidade

> MINUTA. Só publique depois das correções e da revisão do advogado. Preencha todos os [CONFIRMAR] e [DECIDIR].

**Versão 2.0 · Vigente a partir de [CONFIRMAR: data da publicação]**

Esta Política explica quais dados o GeoMatch usa, por que usa, com quem compartilha e como você controla isso. Seguimos a Lei Geral de Proteção de Dados (LGPD, Lei nº 13.709/2018).

**Em resumo**

- Outros usuários veem um ponto aproximado no mapa, nunca sua posição exata.
- Seu perfil também pode aparecer em sugestões e na busca por cidade, além dos 300 metros.
- Com sua autorização, usamos a localização em segundo plano. Você desliga quando quiser.
- Seus documentos servem só para a verificação e são apagados depois.
- Não vendemos seus dados pessoais.

### 1. Quem cuida dos seus dados

A controladora é **[CONFIRMAR: razão social]**, CNPJ 64.653.020/0001-44, [CONFIRMAR: endereço].

Encarregado pela proteção de dados: [CONFIRMAR: nome], [suporte@geomatchbr.com](mailto:suporte@geomatchbr.com).

### 2. Dados que você informa

| Dado | Para quê |
|---|---|
| Nome, e-mail, celular e senha | Criar, acessar e proteger a conta |
| Data de nascimento | Confirmar que você tem 18 anos e mostrar sua idade |
| Gênero e quem você quer conhecer | Sugerir perfis e exibir no seu perfil |
| CEP, bairro, cidade e estado | Sugestões e busca por região |
| Fotos, bio, escolaridade, profissão, interesses, hábitos, filhos, pets, signo e outras respostas | Montar seu perfil. A escolaridade é pedida no cadastro; as demais são opcionais |
| Mensagens, áudios, fotos e stories | Entregar suas conversas e publicações |
| Documento e selfie | Verificar sua identidade |
| Nome completo, CPF e chave Pix | Pagar saques ao titular certo |
| Denúncias e fotos anexadas | Apurar o que aconteceu |

Se você entrar com o Google, recebemos seu nome, e-mail e identificador da conta.

### 3. Dados coletados durante o uso

- **Localização precisa do aparelho (GPS)**, detalhada na seção 4.
- **Uso do app:** último acesso, curtidas, conversas, bloqueios, planos e Mimos.
- **Dados técnicos:** endereço IP, data e hora de acesso, tipo de aparelho e identificador para notificações.
- **Central de Segurança:** registramos que você usou o Modo Pânico ou compartilhou a localização, a data, sua cidade e se havia localização. Não registramos para quem você enviou.
- **Cookies:** usamos os necessários para manter você conectado e guardar preferências. [CONFIRMAR: se passar a usar cookies de publicidade ou medição, incluir aqui e pedir autorização]

### 4. Localização

4.1. Usamos o GPS para mostrar quem está perto e para você aparecer no mapa.

4.2. **Segundo plano.** Se você autorizar, a localização continua sendo atualizada com o app minimizado ou a tela bloqueada, para você seguir visível no mapa. Isso pode gastar mais bateria.

4.3. **O que os outros veem.** No mapa, só pessoas a até 300 metros veem você, num ponto aproximado que muda periodicamente. Na tela inicial, pessoas mais distantes podem ver seu perfil com uma distância aproximada.

4.4. **O que nós guardamos.** Guardamos sua última posição, não um histórico do seu trajeto. Administradores autorizados podem acessá-la para segurança e funcionamento do serviço. Stories guardam a posição de onde foram publicados, sem mostrá-la a outros usuários.

4.5. **Como parar.** Desligue em Meu Perfil › Privacidade e localização ou retire a permissão nas configurações do celular. Ao desligar, apagamos sua última posição.

### 5. Dados sensíveis

5.1. **Quem você quer conhecer** pode revelar sua orientação sexual. Só usamos essa informação com sua autorização específica, para sugerir perfis e, se você permitir, exibi-la no seu perfil.

5.2. **Documento e selfie** são usados só para confirmar identidade e idade. Um serviço automatizado do Google verifica se as imagens são adequadas, se o nome aparece no documento e se há um rosto na selfie. **Não fazemos reconhecimento facial.**

5.3. Você pode retirar essas autorizações quando quiser. Sem a primeira, as sugestões ficam mais genéricas. Sem a segunda, você não recebe o selo.

5.4. Não use a bio, as respostas ou o chat para informar dados sensíveis que não queira compartilhar.

### 6. Por que podemos usar seus dados

| Finalidade | Base legal |
|---|---|
| Conta, perfil, conversas, planos e Mimos | Execução do contrato |
| Localização, inclusive em segundo plano | Consentimento |
| Quem você quer conhecer | Consentimento específico |
| Verificação de identidade | Consentimento específico e prevenção à fraude |
| Confirmação de idade | Obrigação legal |
| Segurança, denúncias e combate a fraudes | Legítimo interesse e proteção da vida |
| Saques, notas e registros fiscais | Obrigação legal e execução do contrato |
| Registros de acesso | Obrigação legal (Marco Civil da Internet) |
| Novidades e promoções | Consentimento |
| Estatísticas para melhorar o app | Legítimo interesse, com dados agregados |

### 7. Suas conversas

7.1. As mensagens ficam guardadas em nossos servidores para funcionarem. Elas não têm criptografia de ponta a ponta.

7.2. **Não lemos suas conversas por rotina e não as usamos para publicidade.** Podemos acessar um trecho específico para apurar denúncia, proteger alguém em risco ou cumprir ordem judicial.

### 8. Com quem compartilhamos

- **Outros usuários:** o que está no seu perfil, sua idade (se não estiver oculta), cidade, ponto aproximado e o que você envia a eles.
- **Prestadores que fazem o app funcionar:**

| Serviço | O que recebe |
|---|---|
| Render | Hospedagem do app e do banco de dados |
| Cloudinary | Fotos, áudios e documentos enviados |
| Google | Login, notificações e análise dos documentos |
| Apple | Notificações no iPhone |
| Mapbox | Dados necessários para carregar o mapa |
| OpenStreetMap (Nominatim) | Endereço ou posição, para localizar a região |
| Mercado Pago e Banco Inter | Pagamentos, depósitos e saques |

- **Autoridades:** quando a lei ou uma ordem válida exigir, ou para proteger a vida de alguém.
- **Parceiros comerciais:** apenas estatísticas agregadas, sem identificar ninguém e sem conteúdo de mensagens.
- **Compra ou fusão da empresa:** os dados podem ser transferidos, com aviso e as mesmas proteções.

### 9. Dados fora do Brasil

Alguns prestadores guardam ou processam dados em outros países, como os Estados Unidos. Exigimos deles proteção compatível com a LGPD, pelos mecanismos que ela permite. [CONFIRMAR com advogado: contrato ou cláusula usada com cada prestador]

### 10. Por quanto tempo guardamos

| Dado | Prazo |
|---|---|
| Conta e perfil | Enquanto a conta existir; apagados em até 30 dias após a exclusão |
| Última localização | Até ser substituída, você desligar ou excluir a conta |
| Documento e selfie | Até [DECIDIR: sugestão de 30 dias] após a decisão |
| Conversas | Enquanto a conversa existir ou até a exclusão da conta |
| Stories | Exibidos por 24 horas; arquivo apagado em até [DECIDIR: sugestão de 30 dias] |
| Registros de acesso (IP, data e hora) | No mínimo 6 meses, como exige a lei |
| Pagamentos, Mimos e saques | [CONFIRMAR com contador: em geral, ao menos 5 anos] |
| Denúncias e banimentos | [DECIDIR: sugestão de até 5 anos] |
| Registro dos seus aceites | Enquanto a conta existir e pelo prazo necessário para defesa de direitos |

### 11. Seus direitos

Você pode, sem custo:

- confirmar se usamos seus dados e receber uma cópia;
- corrigir dados errados;
- pedir exclusão, bloqueio ou anonimização;
- pedir a portabilidade;
- saber com quem compartilhamos;
- retirar uma autorização;
- opor-se a um uso;
- pedir revisão de decisão automatizada, como a recusa da verificação.

Escreva para [suporte@geomatchbr.com](mailto:suporte@geomatchbr.com). Podemos pedir confirmação de identidade. Você também pode reclamar à Autoridade Nacional de Proteção de Dados (ANPD).

### 12. Segurança

Usamos conexão criptografada, senhas protegidas, controle de acesso e criptografia do CPF usado nos saques. Nenhum sistema é 100% seguro. Se houver um incidente com risco relevante, avisaremos você e a ANPD nos prazos legais.

### 13. Menores de 18 anos

O GeoMatch é proibido para menores de 18 anos. Se identificarmos uma conta de menor, vamos encerrá-la e apagar os dados, salvo o que a lei mandar guardar. Viu alguém menor de idade? Denuncie no app.

### 14. Notificações e promoções

Avisos sobre conta, segurança e pagamentos fazem parte do serviço. Promoções só chegam se você autorizar, e você pode cancelar a qualquer momento.

### 15. Mudanças nesta Política

Avisaremos mudanças relevantes com pelo menos 15 dias de antecedência. Se surgir uma nova finalidade que dependa de autorização, pediremos seu consentimento antes.

### 16. Contato

[suporte@geomatchbr.com](mailto:suporte@geomatchbr.com) · geomatchbr.com
