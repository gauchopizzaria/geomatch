# Saques automáticos pelo Banco Inter

Quando um admin aprova um saque, o GeoMatch manda o Pix pela API do Banco Inter (conta PJ) para a chave do usuário. O saque é dado como pago sozinho quando o Inter confirma.

Código: `app/services/pix_payout/inter_adapter.rb`. A escolha do provedor fica em `PixPayoutService`, o envio em `ProcessWithdrawalJob` e a confirmação em `CheckPendingPayoutsJob`, que roda a cada 10 minutos.

## Como funciona

1. O usuário pede o saque no app. O valor fica reservado na carteira.
2. O admin aprova em `/admin/saques` ou na Central (Carteira e saques).
3. O `ProcessWithdrawalJob` chama `POST /banking/v2/pix` no Inter com uma chave de idempotência por tentativa (`x-id-idempotente`). Repetir a mesma tentativa nunca gera dois Pix.
4. O Inter devolve um `codigoSolicitacao`, que fica salvo no saque (`payout_external_id`).
5. A cada 10 minutos, ou ao clicar em "Atualizar status", o sistema consulta `GET /banking/v2/pix/{codigoSolicitacao}`:
   - `PAGO`: o saque é marcado como pago e sai do saldo do usuário.
   - `FALHA`, `REPROVADO`, `EXPIRADO`, `CANCELADO`, `CANCELADO_SEM_SALDO`, `NAO_DEBITADO` ou `AGENDAMENTO_CANCELADO`: o envio falhou e o valor continua reservado. O admin resolve e clica em "Tentar de novo".
   - Qualquer outro status: continua esperando.

Se o Inter não responder (queda de rede ou erro 5xx), o sistema não reenvia sozinho, porque o Pix pode ter saído. O admin confere no app do Inter e só então clica em "Tentar de novo".

## Passo a passo

### 1. Criar a integração no Inter (Internet Banking PJ)

1. Entre no Internet Banking do Inter Empresas pelo computador, com um usuário que tenha permissão de administrador da conta.
2. Vá em **Soluções para sua empresa → Nova integração** (o menu também pode se chamar "API" ou "Integrações").
3. Dê um nome, por exemplo "GeoMatch saques", e marque as permissões (escopos):
   - **Pagamento Pix — escrita** (`pagamento-pix.write`): enviar Pix.
   - **Pagamento Pix — leitura** (`pagamento-pix.read`): consultar se o Pix saiu.
   - **Consulta de extrato e saldo** (`extrato.read`): opcional. Mostra o saldo do Inter no painel de saques.
4. Conclua. O Inter gera e baixa um arquivo `.zip` com:
   - o **Client ID** e o **Client Secret**;
   - o **certificado** (`.crt`) e a **chave** (`.key`), usados para o banco reconhecer o servidor (mTLS).

   Guarde o `.zip` em lugar seguro. Quem tem esses arquivos consegue enviar Pix da conta.
5. Nas configurações da integração (ou em **Aprovações**), defina se pagamentos pela API precisam de aprovação no app:
   - **Com aprovação (recomendado no começo):** cada Pix fica em "Aprovar → Gestão de Aprovações" no app do Inter até alguém aprovar. O painel do GeoMatch mostra "Aprovar no app do Inter".
   - **Sem aprovação:** o Pix sai assim que o admin aprova no GeoMatch. Defina limites de valor por transação e por dia no Inter.
6. O certificado tem validade, em geral de 1 ano. Anote a data e gere outro antes de vencer.

### 2. Colocar o dinheiro na conta do Inter

O dinheiro dos mimos e depósitos continua entrando pelo Mercado Pago. Os saques passam a sair da conta do Inter, então transfira do Mercado Pago para o Inter o suficiente para os saques da semana.

Com `extrato.read` marcado, `/admin/saques` mostra o saldo do Inter e avisa em vermelho quando ele não cobre os saques aprovados. Sem saldo, o Inter cancela o Pix (`CANCELADO_SEM_SALDO`), o saque fica como "Envio falhou" e o valor continua reservado para o usuário.

### 3. Configurar no Render (ambiente do servidor web e do worker)

As variáveis precisam ir para todos os serviços que rodam jobs.

**Certificado:** use **Secret Files** do Render, que é o jeito mais seguro:

| Secret File | Conteúdo |
|---|---|
| `inter.crt` | o arquivo `.crt` do `.zip` |
| `inter.key` | o arquivo `.key` do `.zip` |

O Render monta esses arquivos em `/etc/secrets/`.

**Variáveis de ambiente, ainda sem ligar o envio:**

```
INTER_CLIENT_ID=<client id>
INTER_CLIENT_SECRET=<client secret>
INTER_CERT_PATH=/etc/secrets/inter.crt
INTER_KEY_PATH=/etc/secrets/inter.key
```

Também existem estas, para casos específicos:
- `INTER_CERT_PEM` / `INTER_KEY_PEM`: o conteúdo dos arquivos colado direto, com as quebras de linha como `\n`. Use no lugar dos caminhos se não puder usar Secret Files.
- `INTER_CONTA_CORRENTE`: só se a integração tiver mais de uma conta. Apenas números, com o dígito.
- `INTER_ENV=sandbox`: para testar no sandbox do Inter, com as credenciais do sandbox.

### 4. Conferir antes de ligar

No Shell do Render:

```
bin/rails inter:check
```

O comando mostra a configuração, pede um token e lê o saldo. Nenhum dinheiro se move. Se o token falhar, confira o Client ID e o Secret, os arquivos do certificado e os escopos da integração.

Se aparecer `No unique index found for key_hash`, o problema é a tabela de cache do banco de produção (`solid_cache_entries`), que foi criada sem o índice único. Rode `bin/rails cache:repair` (só esvazia e reindexa o cache; não toca em dados de usuários nem saldos) e reinicie o serviço no Render. Mesmo sem esse conserto, o saque pelo Inter funciona; ele só deixa de guardar o token em cache.

Depois, mande um Pix pequeno para uma chave sua:

```
CHAVE=<seu CPF só números> TIPO=cpf VALOR=0.10 CONFIRMAR=sim bin/rails inter:pix_teste
CODIGO=<codigoSolicitacao que apareceu> bin/rails inter:status
```

Se a integração exige aprovação, aprove o Pix no app do Inter antes de consultar. Rode o `inter:status` até aparecer `PAGO → succeeded`.

O GeoMatch considera pago o status `PAGO`. Se no seu teste o Pix chegou e o status final foi outro, coloque esse status em `INTER_SUCCESS_STATUSES` (por exemplo `PAGO,ENVIADO`).

### 5. Ligar o envio automático

```
PIX_PAYOUT_PROVIDER=inter
PIX_PAYOUT_ENABLED=true
```

Faça o redeploy. Em `/admin/saques`, o aviso deve mostrar **"Envio automático ligado (Banco Inter, produção)"**.

Se alguma peça faltar (certificado, ID ou segredo), o sistema volta sozinho para o **envio manual** em vez de quebrar: o admin manda o Pix pelo app do banco e clica em "Marcar como pago".

### 6. Primeiro saque real

1. Faça um saque com uma conta de teste sua. O mínimo é R$ 300; dá para baixar temporariamente na Central, em Mimos → Regras.
2. Aprove em `/admin/saques`. Se houver aprovação no Inter, aprove no app do Inter também.
3. Clique em "Atualizar status", ou espere até 10 minutos. O saque deve ir para **Pagos**.

## Desligar ou voltar ao manual

Apague `PIX_PAYOUT_ENABLED`, ou troque `PIX_PAYOUT_PROVIDER=manual`, e faça o redeploy. Os saques que já estavam com o Inter continuam sendo consultados enquanto o provedor for `inter`.

Se você trocar de provedor com um saque ainda em andamento, o painel avisa e libera a baixa manual depois que você conferir no provedor anterior.

## Segurança

- O Client Secret e o certificado dão acesso a enviar dinheiro. Nunca coloque esses dados no git; use Secret Files ou variáveis do Render.
- Mantenha a exigência de verificação de identidade para sacar (Central → Mimos → Regras) e confira os sinais de risco na fila antes de aprovar.
- Defina limites diários de Pix pela API no Inter.
- O token do Inter vale 1 hora e fica em cache (Solid Cache). O endpoint de token aceita poucas chamadas por minuto.

## Detalhes técnicos da API

Os nomes abaixo foram conferidos em implementações abertas da API Banking v2 do Inter (o portal oficial carrega a especificação por JavaScript). Confirme no primeiro teste.

| Item | Valor |
|---|---|
| Produção | `https://cdpj.partners.bancointer.com.br` |
| Sandbox | `https://cdpj-sandbox.partners.uatinter.co` |
| Token | `POST /oauth/v2/token` (form: `client_id`, `client_secret`, `grant_type=client_credentials`, `scope`) com o certificado |
| Enviar Pix | `POST /banking/v2/pix`, cabeçalho `x-id-idempotente` (UUID). Corpo: `{"valor": 323.4, "descricao": "...", "destinatario": {"tipo": "CHAVE", "chave": "..."}}` |
| Resposta | `tipoRetorno` (`PROCESSADO`, `AGENDADO`, `APROVACAO`), `codigoSolicitacao`, `dataPagamento`, `dataOperacao` |
| Consultar | `GET /banking/v2/pix/{codigoSolicitacao}`, campo `transacaoPix.status`. Só cobre os últimos 90 dias. |
| Saldo | `GET /banking/v2/saldo`, campo `disponivel` |
| Várias contas | cabeçalho `x-conta-corrente` |

## Titular do saque e tipos de chave

- Aceita chave **CPF, celular, e-mail ou aleatória**. A chave precisa ser do próprio titular.
- No 1º saque a pessoa informa **nome completo e CPF**. O primeiro nome precisa ser o mesmo do perfil. Depois disso os dados ficam travados (o CPF fica criptografado no banco).
- Chave CPF precisa ser igual ao CPF do titular. Para celular, e-mail e aleatória, o app não consegue conferir o dono antes de pagar (o Inter não oferece consulta de chave). Por isso:
  - **Recomendado:** deixe "exigir aprovação" ligado na integração do Inter. Antes de aprovar, o app do Inter mostra o nome de quem vai receber. Se não bater com o "Titular" mostrado em `/admin/saques`, recuse lá no Inter.
- O saque pede a **senha do GeoMatch** (contas só Google/Apple pulam este passo). Cinco senhas erradas seguram novos saques por 15 minutos.
- Quando o Pix é pago, a pessoa recebe a notificação "Saque concluído 💰".

### Devolver para a carteira

Se o Pix falhou ou a chave era de outra pessoa, use **"Devolver para a carteira"** em `/admin/saques` (ou na Central, em Receita → Saques). O valor volta para o saldo do usuário, que recebe uma notificação com o motivo.

Antes de devolver, **confira no app do Inter que o Pix não saiu**. O sistema bloqueia a devolução se o Inter já confirmou o pagamento ou se o envio ainda está em andamento (nesse caso, clique em "Atualizar status" primeiro).

## Cobrança Pix (depósito, Mimo e mensagem avulsa)

Colocar dinheiro na carteira, comprar Mimo e comprar mensagem avulsa por **Pix** passa a ser pelo Inter: o QR Code aparece dentro do app e o pagamento é confirmado sozinho. **Cartão continua no Mercado Pago**, assim como **assinaturas e planos**.

Na tela do Pix (`/pix/...`) há o botão **"Pagar com cartão"**, que leva ao checkout do Mercado Pago do mesmo pagamento. Se o Inter estiver fora do ar ou desligado, tudo segue só pelo Mercado Pago, como antes.

### Ligar

1. No Inter, na mesma integração dos saques, marque também os escopos **cob.write**, **cob.read**, **webhook.write** e **webhook.read** (cartão "Pix" da integração). A conta PJ precisa ter uma **chave Pix cadastrada**.
2. No Render (web e worker):
   ```
   PIX_CHARGE_PROVIDER=inter
   INTER_PIX_KEY=<chave Pix da conta PJ no Inter: CNPJ, e-mail ou aleatória>
   ```
   As credenciais e o certificado são os mesmos dos saques.
3. Rode `bin/rails db:migrate` (colunas novas em `payments`) e depois `bin/rails inter:check`. A seção "Cobrança Pix" deve mostrar **LIGADA**, e os escopos `cob.*` devem aparecer como **OK**.
4. Registre o aviso de pagamento: `bin/rails inter:webhook` (usa `APP_BASE_URL/webhooks/inter`). Para conferir o que ficou registrado: `MOSTRAR=sim bin/rails inter:webhook`.
5. Faça um depósito pequeno com uma conta sua e pague o QR Code.

### Como a confirmação funciona

- O aviso do Inter (webhook) **só dispara uma consulta**. Quem decide se foi pago é a resposta do próprio Inter (`GET /pix/v2/cob/{txid}`, status `CONCLUIDA` com o valor completo).
- Mesmo sem o webhook, a tela consulta a cada 5 segundos e o `ReconcilePixChargesJob` confere tudo a cada 5 minutos.
- O QR Code vale 24 horas. Vencido sem pagamento, a compra é cancelada (Mimo marcado como falho), a menos que a pessoa tenha ido para o cartão.
- Pago no cartão, o QR Code do Inter é encerrado na hora, para não ser pago duas vezes.
- Mimo pago por Pix no Inter não passa pela transferência entre contas do Mercado Pago (o dinheiro já está no Inter, de onde saem os saques).

| Item | Valor |
|---|---|
| Criar cobrança | `PUT /pix/v2/cob/{txid}`, com txid = UUID do Payment sem hífens. Corpo: `calendario.expiracao` (86400), `valor.original` ("50.00"), `chave`, `solicitacaoPagador` |
| Consultar | `GET /pix/v2/cob/{txid}`: `ATIVA`, `CONCLUIDA` (com `pix[]`), `REMOVIDA_PELO_USUARIO_RECEBEDOR`, `REMOVIDA_PELO_PSP` |
| Encerrar | `PATCH /pix/v2/cob/{txid}` com `{"status": "REMOVIDA_PELO_USUARIO_RECEBEDOR"}` |
| Webhook | `PUT /pix/v2/webhook/{chave}` com `{"webhookUrl": "..."}`. O Inter chama `<url>/pix`. |
