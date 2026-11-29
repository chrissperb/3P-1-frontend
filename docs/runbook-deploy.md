---
type: runbook
id: D-001
title: Deploy e operação — Borbolêlalá na AWS (us-east-2)
status: ready-for-provisioning
owner: devops-andre
pm: marina-pm
date: 2026-11-28
deadline: 2026-11-29
spec: docs/specs/D-001-aws-cicd.md
---

# Runbook de deploy — D-001

> Estado: artefatos prontos, **nada provisionado**. Nenhuma credencial AWS existe
> no ambiente dos agentes. Todos os comandos abaixo rodam no seu terminal.

## 0. Pré-requisitos

| Item | Como conferir |
|---|---|
| Conta AWS em `us-east-2` | AWS Settings → Overview → Additional Info → Region |
| Plano da conta (PAID/FREE) | `aws freetier get-account-plan-state` |
| Credencial com IAM/EC2/S3/CloudFront/SSM/Budgets | `aws sts get-caller-identity` |
| CLI v2 + python3 + jq + curl | `aws --version; python3 -V; jq --version` |
| Atlas: owner do projeto M0 | painel do Atlas |
| Repo admin (variables/secrets) | GitHub → Settings |

Se o plano for **FREE**, ative os serviços avançados/plano pago antes de tudo.
O preflight falha de propósito nesse caso.

## 1. Variáveis do shell

```bash
export AWS_REGION=us-east-2
export GITHUB_REPO=chrissperb/3P-1-frontend
export BUDGET_EMAIL=dono@exemplo.com
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export SITE_BUCKET=borbolelala-site-$ACCOUNT_ID
export ARTIFACT_BUCKET=borbolelala-artifacts-$ACCOUNT_ID
```

## 2. Provisionamento (ordem importa)

```bash
bash scripts/aws/00-preflight.sh --region us-east-2 --allow-free   # read-only; tem que sair 0
bash scripts/aws/10-iam-oidc.sh             # OIDC + roles + instance profile
bash scripts/aws/20-storage-cdn.sh          # buckets + bootstrap + OAC + OV (para sem EIP)
bash scripts/aws/40-ssm-params.sh --env-file .env.deploy   # 4 segredos
bash scripts/aws/30-ec2.sh                  # SG + EC2 + EIP
bash scripts/aws/20-storage-cdn.sh          # agora cria a distribuição
bash scripts/aws/50-budgets.sh              # budget 60 + alertas + kill switch
```

`20-storage-cdn.sh` roda **duas vezes** de propósito: na primeira não existe EIP
para ser a origem da API. Ele é idempotente.

### 2.1 Segredos (nunca por prompt)

```bash
install -m 600 /dev/null .env.deploy
$EDITOR .env.deploy     # JWT_SECRET, MONGODB_URI, SUPER_FRETE_TOKEN, SUPER_FRETE_URL
bash scripts/aws/40-ssm-params.sh --env-file .env.deploy
shred -u .env.deploy
```

`JWT_SECRET` precisa de **≥ 32 caracteres**. `SUPER_FRETE_URL` default é produção;
etiqueta/imprimir estão bloqueados na borda **da AWS**, mas a cotação usa a API
real. **O Render continua com o usuário e o JWT_SECRET atuais** — crie um usuário
Atlas dedicado só para a AWS (`borbolelala_app`) e não mexa no do Render (D-002).

**`MONGODB_URI` aqui é a URI do usuário `borbolelala_app` (§3.2), não a do owner
do Atlas.** A URI do owner fica só no shell do operador (§3.0) e nunca vai para
SSM, `.env` do host ou log. Crie o usuário dedicado **antes** de rodar
`40-ssm-params.sh`.

## 3. Atlas (M0 existente) — executável

**T3** = 3.1, 3.2, 3.4 · **T6** = 3.3. Ordem de execução:

```
3.1 tamanho → 3.2 usuário → 3.4 dump + teste de restore   (T3, ainda com o IP de dev no allowlist)
→ 3.3 allowlist <EIP>/32 + remoção do dev + ping da EC2   (T6)
→ 3.5 cron diário (depois do primeiro deploy) → 3.6/3.7/3.8
```

Depois da 3.3 **nenhum comando de banco sai do laptop**: só da EC2 via SSM
Session Manager. O laptop perde acesso ao banco no instante em que a entrada de
dev é removida (o painel do Atlas continua acessível — é outro caminho).

### 3.0 Variáveis e credenciais

| Variável | Quem usa | Onde vive |
|---|---|---|
| `$MONGODB_URI` | **owner/admin** do Atlas: `db.stats`, `mongodump`, `mongorestore`, contagens | só no shell do operador. **Nunca** vai para SSM |
| `$MONGODB_URI_APP` | usuário `borbolelala_app` — a aplicação | `.env.deploy` → SSM `/borbolelala/prod/MONGODB_URI` |
| `<DB>` | nome do banco da app (o mesmo no fim da URI) | console |
| `<EIP>` | IPv4 público fixo da EC2 (saída do `30-ec2.sh`) | console |
| `<CLUSTER>` | host do cluster Atlas, ex. `cluster0.abcde.mongodb.net` | console |
| `<EMAIL_ADMIN>` | admin real já existente (3.7) | console |

Regras:

- Nenhum valor real neste documento; URI sempre entre aspas duplas.
- Senha nunca como argumento de linha de comando (`ps` mostra). Use `read -rs`
  ou arquivo `0600` + `shred -u`.
- A URI **precisa** terminar em `/<DB>?…`. Se `db.getName()` devolver `test`,
  pare: a app estaria escrevendo no banco errado.
- O usuário que vai para o SSM é o `borbolelala_app` (3.2), nunca o owner.
- `mongosh`, `mongodump` e `mongorestore` na máquina do operador: instale
  `mongodb-mongosh` + `mongodb-database-tools` (na EC2 o comando está em 3.3).

### 3.0.1 Permissões da instância (uma vez, antes do primeiro deploy)

> O `10-iam-oidc.sh` **já inclui** as duas permissões abaixo. O bloco desta
> seção é fallback para roles criadas antes da correção (R-011).

A role `borbolelala-api-role` precisa de duas permissões além do runtime:

- `kms:Decrypt` no alias `aws/ssm` — o `deploy/bin/deploy.sh` renderiza o `.env`
  com `aws ssm get-parameter --with-decryption`. Sem isso o deploy morre com
  `parâmetro SSM ausente ou vazio` mesmo com o parâmetro existindo (o
  `2>/dev/null || true` do script engole o `AccessDenied`).
- `s3:PutObject` em `backups/daily/*` — dump diário (3.5).

```bash
KMS_ARN=$(aws kms describe-key --region "$AWS_REGION" --key-id alias/aws/ssm \
  --query KeyMetadata.Arn --output text)
cat > /tmp/borbolelala-backup-policy.json <<JSON
{"Version":"2012-10-17","Statement":[
 {"Sid":"PutDailyDump","Effect":"Allow","Action":"s3:PutObject",
  "Resource":"arn:aws:s3:::$ARTIFACT_BUCKET/backups/daily/*"},
 {"Sid":"DecryptSsmParams","Effect":"Allow","Action":"kms:Decrypt",
  "Resource":"$KMS_ARN",
  "Condition":{"StringEquals":{"kms:ViaService":"ssm.$AWS_REGION.amazonaws.com"}}}]}
JSON
aws iam put-role-policy --role-name borbolelala-api-role \
  --policy-name borbolelala-backup \
  --policy-document file:///tmp/borbolelala-backup-policy.json
rm -f /tmp/borbolelala-backup-policy.json
```

`put-role-policy` com **nome diferente** é aditivo: não substitui
`borbolelala-runtime`. **Aceite:**
`aws iam get-role-policy --role-name borbolelala-api-role --policy-name borbolelala-backup`
mostra as duas statements.

### 3.1 Tamanho (T3) — aceite: < 60% de 512 MB

```bash
read -rs MONGODB_URI; echo; export MONGODB_URI   # cola a URI do owner; não fica no histórico
mongosh "$MONGODB_URI" --quiet --eval 'db.stats()'
```

`db.stats()` vê **um** banco; a cota do M0 é a soma de todos. Medida que vale:

```bash
mongosh "$MONGODB_URI" --quiet --eval '
const LIM = 512*1024*1024, PCT = 0.60;
if (db.getName() === "test") { print("ERRO: URI sem /<DB>"); quit(2); }
let tot = 0;
for (const d of db.adminCommand({listDatabases:1, nameOnly:false}).databases) {
  if (["admin","local","config"].includes(d.name)) continue;
  tot += d.sizeOnDisk;
  print(d.name.padEnd(28), (d.sizeOnDisk/1048576).toFixed(2), "MB");
}
print("TOTAL", (tot/1048576).toFixed(2), "MB =", (100*tot/LIM).toFixed(1), "% de 512 MB");
quit(tot < PCT*LIM ? 0 : 1);
'
echo "exit=$?"
```

**Aceite:** `exit=0` e `TOTAL < 307 MB`. Guarde a saída no handoff (data, TOTAL,
%). `sizeOnDisk` = dados + índices, que é o que o Atlas cobra.

**Se estourar (exit 1)** — três saídas, em ordem de preferência:

| Saída | Custo | Consequência |
|---|---|---|
| **Flex** (5 GB, 500 ops/s) | **US$ 8–30/mês** (US$ 0,011/h base) | nenhuma perda; M0 → Flex é upgrade no painel; cabe no budget de US$ 60 |
| **M10** (10 GB, 2 GB RAM, dedicado) | **US$ 56,94/mês** em us-east-1; **mais caro em us-east-2** — confirmar em mongodb.com/pricing com a região AWS | **sozinho estoura o budget de US$ 60** → decisão explícita do owner, não do operador |
| Arquivar pedidos antigos | US$ 0 | **destrutivo e mexe em regra de negócio** — só com aprovação escrita do owner |

Arquivamento (último recurso, nunca sem o dump de 3.4 verificado):

```bash
CUTOFF='<AAAA-MM-DD>'   # data de corte acordada com o owner
# 1) quantos seriam afetados
mongosh "$MONGODB_URI" --quiet --eval "
print(db.getSiblingDB('<DB>').pedidos.countDocuments({createdAt:{\$lt:new Date('$CUTOFF')}}))"
# 2) exporta SÓ o recorte (o arquivo é o único registro depois do delete)
mongodump --uri "$MONGODB_URI" --db '<DB>' --collection pedidos \
  --query '{"createdAt":{"$lt":{"$date":"<AAAA-MM-DD>T00:00:00Z"}}}' \
  --gzip --archive=/tmp/pedidos-arquivados.gz
# 3) sobe para o S3 ANTES de apagar
aws s3 cp /tmp/pedidos-arquivados.gz \
  "s3://$ARTIFACT_BUCKET/backups/arquivo-pedidos-<AAAA-MM-DD>.gz"
```

Só depois de o objeto existir no S3, apagar em lotes de 500 (nunca um
`deleteMany` único no M0):

```bash
mongosh "$MONGODB_URI" --quiet --eval '
const col = db.getSiblingDB("<DB>").pedidos;
const q = {createdAt:{$lt:new Date("<AAAA-MM-DD>")}};
let n = 0;
for (;;) {
  const ids = col.find(q,{_id:1}).limit(500).toArray().map(d=>d._id);
  if (!ids.length) break;
  n += col.deleteMany({_id:{$in:ids}}).deletedCount;
  print("apagados", n);
}'
```

**Aviso de negócio (não é detalhe técnico):** `DELETE /api/pedidos/:id` estorna
estoque; apagar em `mongosh` **não** estorna. O estoque fica inconsistente e a
app não tem tela de arquivo — o pedido deixa de existir para o operador. Por
isso Flex/M10 vêm antes. Se o owner escolher arquivar, registre em
`.crew/decisions/` o corte, a contagem e o objeto S3.

### 3.2 Usuário dedicado `borbolelala_app` (T3)

Painel: **Project → Database Access → Add New Database User**.

| Campo | Valor |
|---|---|
| Authentication Method | Password (SCRAM-SHA-256) |
| Username | `borbolelala_app` |
| Password | gerado abaixo (40 chars alfanuméricos, sem caractere que exija URL-encode) |
| Database User Privileges | **Specific Privilege** → role `readWrite`, database `<DB>` |
| — | **não** usar `readWriteAnyDatabase`, `atlasAdmin` ou `dbAdmin` |

```bash
umask 077
LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 40 > /tmp/atlas-app.pw
cat /tmp/atlas-app.pw      # cole no campo Password do painel; o arquivo é 0600
```

Salve em gerenciador de senhas (é a credencial que vai para o SSM). Teste de
conexão com o usuário dedicado:

```bash
export MONGODB_URI_APP="mongodb+srv://borbolelala_app:$(cat /tmp/atlas-app.pw)@<CLUSTER>/<DB>?retryWrites=true&w=majority&appName=borbolelala"
mongosh "$MONGODB_URI_APP" --quiet --eval '
printjson(db.runCommand({connectionStatus:1}).authInfo);
printjson(db.runCommand({ping:1}));
const c = db.getCollection("__t3_rw");
c.insertOne({ok:true, at:new Date()}); print("write=ok");
c.drop(); print("drop=ok");
'
shred -u /tmp/atlas-app.pw
```

**Aceite:**

- `ping: { ok: 1 }`.
- `authenticatedUserRoles` = **exatamente** `[{ role: "readWrite", db: "<DB>" }]`.
  (`authenticatedUsers[].db` aparece como `admin` porque no Atlas o usuário de
  banco é criado no auth DB `admin`; o que importa são os **roles**.)
- `write=ok` e `drop=ok` (a coleção `__t3_rw` é criada e removida na hora; não
  sobra nada).
- Nenhum role `atlasAdmin`, `userAdminAnyDatabase`, `readWriteAnyDatabase`.
- `$MONGODB_URI_APP` é o valor que entra em `.env.deploy` como `MONGODB_URI`
  (§2.1). O owner **não** entra no SSM.

### 3.3 Allowlist com o EIP + ping da EC2 (T6)

Pré-requisito: T5 concluída e o EIP impresso pelo `30-ec2.sh`.

```bash
EIP=$(aws ec2 describe-addresses --region "$AWS_REGION" \
  --filters Name=tag:Name,Values=borbolelala-api \
  --query 'Addresses[0].PublicIp' --output text)
echo "$EIP"    # este é o valor que vai para o painel
```

Painel: **Project → Network Access → Add IP Address → Access List Entry**:

| Campo | Valor |
|---|---|
| IP Address | `<EIP>/32` |
| Comment | `EC2 borbolelala-api D-001 (T6)` |

Confirme e espere o status **Active** (leva < 1 min).

**Não remova as entradas do Render.** O Render continua em produção e usa o mesmo
cluster (D-002). Remover o IP do Render derruba o deploy atual. Se o Render for
free (sem IP de saída fixo), a entrada `0.0.0.0/0` **permanece** — é risco aceito
por escrito; registre no checklist. Só remova entradas de dev identificadas e o
IP do laptop depois da 3.4.

Ping a partir da EC2, via SSM Session Manager:

```bash
aws ssm start-session --target "$INSTANCE_ID" --region "$AWS_REGION"
```

Dentro da sessão:

```bash
# 1) prova que o tráfego de saída usa o EIP
curl -s https://checkip.amazonaws.com          # tem que imprimir exatamente <EIP>

# 2) ferramentas (uma vez por host; repo oficial MongoDB p/ AL2023 arm64)
sudo tee /etc/yum.repos.d/mongodb-org-8.0.repo >/dev/null <<'EOF'
[mongodb-org-8.0]
name=MongoDB Repository
baseurl=https://repo.mongodb.org/yum/amazon/2023/mongodb-org/8.0/aarch64/
gpgcheck=1
enabled=1
gpgkey=https://pgp.mongodb.com/server-8.0.asc
EOF
sudo dnf -y install mongodb-mongosh mongodb-database-tools

# 3) ping com a URI da app, lida do SSM (a role da instância tem ssm:GetParameter)
URI=$(aws ssm get-parameter --region us-east-2 \
  --name /borbolelala/prod/MONGODB_URI --with-decryption \
  --query Parameter.Value --output text)
mongosh "$URI" --quiet --eval 'printjson(db.runCommand({ping:1})); quit(db.runCommand({ping:1}).ok===1?0:1)'
echo "exit=$?"
```

**Controle negativo (obrigatório):** antes de adicionar `<EIP>/32` (ou depois de
removê-lo), o mesmo comando tem que **falhar** com
`MongoServerSelectionError` / timeout de seleção de servidor — não com erro de
autenticação. Isso prova que quem barra é o allowlist, não a senha.

**Aceite:**

- `curl checkip` = `<EIP>`.
- `ping: { ok: 1 }` e `exit=0` **da EC2**.
- Allowlist com **1 entrada** `<EIP>/32`, **zero** `0.0.0.0/0`.
- Controle negativo reproduzido e anotado.

### 3.4 Backup pré-go-live + teste de restore (T3)

Roda no laptop do operador **enquanto** a entrada de dev ainda está no
allowlist. Depois da 3.3, dump só da EC2 com `$MONGODB_URI_APP` (o restore de
teste continua exigindo o owner, porque `readWrite` não cria outro banco).

**Dump:**

```bash
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
mongodump --uri "$MONGODB_URI" --gzip --archive=/tmp/pre-go-live.gz
ls -l /tmp/pre-go-live.gz
aws s3 cp /tmp/pre-go-live.gz "s3://$ARTIFACT_BUCKET/backups/pre-go-live-$STAMP.gz"
aws s3api head-object --bucket "$ARTIFACT_BUCKET" \
  --key "backups/pre-go-live-$STAMP.gz" \
  --query '{bytes:ContentLength,etag:ETag}' --output json
stat -c '%s bytes (local)' /tmp/pre-go-live.gz
```

**Aceite:** objeto existe, `ContentLength` == tamanho local. Se o cluster estiver
ocupado, acrescente `--numParallelCollections 1` (M0 tem 500 ops/s).

```bash
USED_MB=$(mongosh "$MONGODB_URI" --quiet --eval \
  'print(Math.ceil(db.stats().dataSize/1048576))' | tr -d '\r')
echo "usado=${USED_MB} MB — restore de teste exige ~$(( USED_MB * 2 + 32 )) MB de 512"
```

**Teste de restore em DB temporário.** Regra de espaço (o M0 tem 512 MB e o
restore duplica): se `usado × 2 + 32 MB < 512 MB`, restaure o banco inteiro;
senão, só `pedidos`, `produtos` e `usuarios`.

```bash
DEST="<DB>_restore_$(date -u +%Y%m%d)"
echo "DEST=$DEST"     # use este valor; os comandos abaixo já o interpolam

# banco inteiro (quando cabe)
mongorestore --uri "$MONGODB_URI" --gzip --archive=/tmp/pre-go-live.gz \
  --nsInclude '<DB>.*' --nsFrom '<DB>.*' --nsTo "$DEST.*" --drop

# OU só o essencial (quando não cabe)
mongorestore --uri "$MONGODB_URI" --gzip --archive=/tmp/pre-go-live.gz \
  --nsInclude '<DB>.pedidos' --nsInclude '<DB>.produtos' --nsInclude '<DB>.usuarios' \
  --nsFrom '<DB>.*' --nsTo "$DEST.*" --drop
```

**Contagem antes/depois** (rode com a API parada — antes do primeiro deploy —,
senão pedidos novos criam divergência legítima):

```bash
mongosh "$MONGODB_URI" --quiet --eval "
const src = db.getSiblingDB('<DB>');
const dst = db.getSiblingDB('$DEST');
let bad = 0, n = 0;
for (const c of dst.getCollectionNames().sort()) {
  if (c.startsWith('system.')) continue;
  const a = src.getCollection(c).countDocuments();
  const b = dst.getCollection(c).countDocuments();
  n++; if (a !== b) bad++;
  print(c.padEnd(20), String(a).padStart(8), String(b).padStart(8), a === b ? 'OK' : 'DIVERGE');
}
print(bad === 0 ? 'RESTORE_OK (' + n + ' coleções)' : 'RESTORE_FALHOU (' + bad + '/' + n + ')');
quit(bad === 0 ? 0 : 1);
"
echo "exit=$?"
```

**Aceite:** `exit=0`, `RESTORE_OK`, toda linha `OK`. Amostra de sanidade:

```bash
mongosh "$MONGODB_URI" --quiet --eval \
  "printjson(db.getSiblingDB('$DEST').produtos.findOne())"
```

**Limpeza** (irreversível — os guardas impedem rodar no banco de produção):

```bash
mongosh "$MONGODB_URI" --quiet --eval "
const n = '$DEST';
if (n.indexOf('<DB>_restore_') !== 0) throw new Error('fora do padrão: ' + n);
if (n.length !== '<DB>_restore_'.length + 8) throw new Error('sufixo inesperado: ' + n);
printjson(db.getSiblingDB(n).dropDatabase());
"
```

### 3.5 Pós-go-live: dump diário, retenção 30 d, verificação

**Escolha: cron no host.** Motivo não é só preço — é o allowlist:

| | **cron na EC2 (escolhido)** | EventBridge + Lambda |
|---|---|---|
| Custo | **US$ 0** de compute (EC2 já ligada 24/7) + ~US$ 0,01–0,05/mês de S3 | US$ 0 de Lambda, mas IP de saída **não é fixo** |
| Allowlist | IP fixo `<EIP>/32`, já liberado na 3.3 | exigiria `0.0.0.0/0` (proibido) ou NAT Gateway + EIP (~US$ 35/mês) |
| Ferramentas | `mongodb-database-tools` no host (1 install, 3.3) | layer/binário + VPC config |
| Segredo | `.env` 0600 root no host | variável de ambiente da função |

Pré-requisitos: 3.0.1 (PutObject) e 3.3 (tools). Instalação:

```bash
sudo install -d -m 0755 /opt/borbolelala/bin
sudo tee /opt/borbolelala/bin/backup-atlas.sh >/dev/null <<'SH'
#!/usr/bin/env bash
set -euo pipefail
set -a; . /opt/borbolelala/.env; set +a
: "${MONGODB_URI:?MONGODB_URI ausente em /opt/borbolelala/.env}"
BUCKET="__ARTIFACT_BUCKET__"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT="/tmp/atlas-${STAMP}.gz"
trap 'rm -f "$OUT"' EXIT
mongodump --uri "$MONGODB_URI" --gzip --archive="$OUT" --quiet
[ -s "$OUT" ] || { echo "dump vazio" >&2; exit 1; }
aws s3 cp "$OUT" "s3://${BUCKET}/backups/daily/atlas-${STAMP}.gz" --only-show-errors
echo "$(date -u +%FT%TZ) ok $(stat -c%s "$OUT") bytes"
SH
sudo sed -i "s|__ARTIFACT_BUCKET__|$ARTIFACT_BUCKET|" /opt/borbolelala/bin/backup-atlas.sh
sudo chmod 0755 /opt/borbolelala/bin/backup-atlas.sh

sudo tee /etc/cron.d/borbolelala-backup >/dev/null <<'CRON'
SHELL=/bin/bash
PATH=/usr/local/bin:/usr/bin:/bin
# 03:10 UTC = 00:10 America/Sao_Paulo (loja fechada). Retenção via lifecycle do bucket.
10 3 * * * root /opt/borbolelala/bin/backup-atlas.sh >> /var/log/borbolelala-backup.log 2>&1
CRON
sudo chmod 0644 /etc/cron.d/borbolelala-backup

sudo /opt/borbolelala/bin/backup-atlas.sh   # primeira execução à mão
```

O script roda como root e lê `/opt/borbolelala/.env` (0600 root) — nenhum
segredo no crontab. **Retenção de 30 dias já está no lifecycle** aplicado pelo
`20-storage-cdn.sh` (prefixo `backups/`), incluindo `backups/daily/`. Verifique:

```bash
aws s3api get-bucket-lifecycle-configuration --bucket "$ARTIFACT_BUCKET" \
  --query 'Rules[?Filter.Prefix==`backups/`].{id:ID,days:Expiration.Days}'
```

**Aceite:** `[{ "id": "expire-backups", "days": 30 }]`.

**Verificação diária (operador):**

```bash
aws s3 ls "s3://$ARTIFACT_BUCKET/backups/daily/" --human-readable
LATEST=$(aws s3 ls "s3://$ARTIFACT_BUCKET/backups/daily/" | awk '{print $4}' | sort | tail -1)
aws s3 cp "s3://$ARTIFACT_BUCKET/backups/daily/$LATEST" /tmp/latest.gz --only-show-errors
gzip -t /tmp/latest.gz && echo GZIP_OK
rm -f /tmp/latest.gz
```

**Aceite:** ≥ 1 objeto/dia, tamanho > 0, `GZIP_OK`. Um dump que nunca foi
restaurado não é backup: **mensalmente**, repita o restore de 3.4 com o arquivo
mais recente de `backups/daily/`. RPO = 24 h (M0 não tem point-in-time recovery);
RTO ≈ 5 min para < 100 MB.

### 3.6 Janela de risco: EIP fora do allowlist

O que acontece de fato (código em `server.js:54-58` e `:78-83`): o
`mongoose.connect()` **não** é aguardado e o `.catch()` só loga. Então:

| Sinal | Sem o EIP no allowlist |
|---|---|
| `systemctl status borbolelala-api` | **active (running)** — o processo não morre |
| `GET /` (health) | **200** — o health não toca no banco |
| pre-flight do deploy (`:3001`) | **passa** — não prova banco |
| `POST /api/login` | **401** após ~10 s (buffer do Mongoose estoura) |
| `GET /api/produtos` com token | 500 / timeout |
| `journalctl -u borbolelala-api` | `Erro ao conectar no MongoDB: Could not connect to any servers…` / `MongooseServerSelectionError` |

Ou seja: o site abre, o login falha, o PDV não vende. `Restart=always` **não**
ajuda (nada saiu). Quem detecta é o **smoke check 5 (login)**, não o health.

Diagnóstico:

```bash
aws ssm start-session --target "$INSTANCE_ID" --region "$AWS_REGION"
# dentro:
sudo systemctl status borbolelala-api --no-pager
sudo journalctl -u borbolelala-api -n 120 --no-pager | grep -iE 'mongo|selection|whitelist|timed out'
curl -s -o /dev/null -w 'health=%{http_code}\n' http://127.0.0.1:3000/
curl -s https://checkip.amazonaws.com     # tem que ser <EIP>
```

Correção: adicionar `<EIP>/32` no Network Access, esperar **Active** e
**reiniciar** o serviço — o Mongoose não repete a conexão inicial que falhou:

```bash
sudo systemctl restart borbolelala-api
sudo journalctl -u borbolelala-api -f    # esperar "Conectado ao MongoDB com sucesso!"
```

Depois: `bash scripts/smoke.sh "https://<CF_DOMAIN>" "$SMOKE_EMAIL" "$SMOKE_PASSWORD"`
tem que voltar com check 5 PASS.

### 3.7 Credenciais do smoke — admin existente, nunca o seed

- `SMOKE_EMAIL` / `SMOKE_PASSWORD` = **usuário admin real já existente**.
- **Proibido rodar `seed.js` contra produção**: ele cria
  `admin@borbolelala.com` / `senhaSegura123` com `role: admin` — credencial
  pública conhecida. Não existe `seed.js` no deploy (nem no tar, nem no SSM).
- **Prazo:** `POST /api/usuarios` passa a devolver **403 às 08:00 do D2** (deny
  do nginx, T12). Depois disso não há como criar usuário pela aplicação até o
  follow-up de código. Crie/valide o admin **antes** desse horário. Smoke rodado
  antes de 08:00 do D2 **falha no check 6** (recebe 201/400) — não é bug.

Conferir que o admin existe, sem imprimir hash de senha:

```bash
mongosh "$MONGODB_URI" --quiet --eval '
const u = db.getSiblingDB("<DB>").usuarios.findOne({email:"<EMAIL_ADMIN>"},{email:1,role:1});
u ? printjson(u) : print("AUSENTE");
quit(u && u.role === "admin" ? 0 : 1);'
echo "exit=$?"
```

**Aceite:** `exit=0`, `role: "admin"`. Guarde e-mail e senha no gerenciador de
senhas; no GitHub, só como secret `SMOKE_EMAIL` / `SMOKE_PASSWORD`. O
`smoke.sh` não imprime credencial nem token (evidência em T13).

### 3.8 Checklist de aceite T3/T6

| # | Critério | Evidência |
|---|---|---|
| 1 | `db.stats` + soma do cluster < 60% de 512 MB | saída do eval de 3.1 com `exit=0` |
| 2 | `borbolelala_app` com `readWrite` só em `<DB>` | `authInfo` de 3.2 + painel |
| 3 | `$MONGODB_URI_APP` pinga e escreve | `ping ok:1`, `write=ok` (3.2) |
| 4 | SSM guarda a URI do **app**, não a do owner | `40-ssm-params.sh` + `aws ssm get-parameter --name /borbolelala/prod/MONGODB_URI` (sem imprimir valor) |
| 5 | `<EIP>/32` presente e entradas do Render intactas | painel + `checkip` = `<EIP>` (3.3); `0.0.0.0/0` só se Render free (D-002) |
| 6 | Ping da EC2 ok e controle negativo reproduzido | `exit=0` dentro do SSM (3.3) |
| 7 | `mongodump` no S3 com tamanho conferido | `head-object` (3.4) |
| 8 | Restore em DB temporário com contagem igual | `RESTORE_OK` + `exit=0` (3.4) |
| 9 | Cron diário instalado e 1ª execução ok | log + objeto em `backups/daily/` (3.5) |
| 10 | Lifecycle de 30 d em `backups/` | `get-bucket-lifecycle-configuration` (3.5) |
| 11 | Diagnóstico de allowlist documentado e testado | `journalctl` + restart (3.6) |
| 12 | Smoke usa admin existente; `seed.js` ausente | `find /opt/borbolelala -name seed.js` vazio (3.7) |

## 4. GitHub (variables e secrets)

Variables (Settings → Secrets and variables → Actions → **Variables**):

| Nome | Valor |
|---|---|
| `AWS_DEPLOY_ROLE_ARN` | `arn:aws:iam::<conta>:role/gha-borbolelala-deploy` |
| `AWS_REGION` | `us-east-2` |
| `SITE_BUCKET` | `borbolelala-site-<conta>` |
| `ARTIFACT_BUCKET` | `borbolelala-artifacts-<conta>` |
| `CF_DIST_ID` | id da distribuição (saída do 20) |
| `CF_DOMAIN` | domínio `*.cloudfront.net` (sem `https://`) |
| `API_URL` | `https://<CF_DOMAIN>/api` |
| `INSTANCE_ID` | id da EC2 (saída do 30) |

Secrets (**Secrets**): `SMOKE_EMAIL`, `SMOKE_PASSWORD` — **admin real já
existente** (§3.7). Nunca o usuário do `seed.js`; `seed.js` não roda em produção.
Sem eles o job de smoke falha de propósito (não existe deploy verde sem smoke).
Lembrete: `POST /api/usuarios` fica bloqueado (403) às 08:00 do D2 — credencial de
smoke criada depois disso não existe.

## 5. Primeiro deploy

```bash
git push origin main     # dispara lint + testes + build + deploy + smoke
```

Acompanhe em Actions. O deploy da API faz, no host:

`npm ci --omit=dev` → `.env` do SSM (0600 root) → pré-flight em `:3001` →
symlink atômico → restart → health em `:3000` → auto-revert se falhar.

## 6. Verificação (Definition of Done)

```bash
bash scripts/smoke.sh "https://$CF_DOMAIN" "$SMOKE_EMAIL" "$SMOKE_PASSWORD"
curl -m 5 "http://$EIP/"                       # tem que dar timeout (origem fechada)
curl -s -o /dev/null -w '%{http_code}\n' "https://$CF_DOMAIN/api/usuarios" -X POST   # 403
```

- [ ] front 200 e deep link `/pdv` 200
- [ ] `/api/produtos` sem token 401
- [ ] login real 200
- [ ] cadastro 403
- [ ] etiqueta e impressão 403
- [ ] origem direta inalcançável
- [ ] Atlas allowlist só com o EIP `/32`
- [ ] push na main publica
- [ ] rollback ≤ 5 min (drill abaixo)

## 7. Rollback

```bash
AWS_REGION=us-east-2 INSTANCE_ID=<id> bash scripts/rollback.sh          # release anterior
AWS_REGION=us-east-2 INSTANCE_ID=<id> bash scripts/rollback.sh <sha>    # release específico
```

Front: Actions → Pipeline → Run workflow no commit bom (ou `git revert` + push).
Nunca `git revert` direto em produção sem passar pelo pipeline.

**Atenção (D-002):** `git revert` + push republica **AWS e Render**. Para reverter
só a AWS, use o `rollback.sh` (symlink). O Render tem rollback próprio no painel.

## 8. Troubleshooting

| Sintoma | Causa provável | Ação |
|---|---|---|
| `502` em `/api/*` | API não subiu, porta errada ou Host header | `aws ssm start-session --target <id>`; `systemctl status borbolelala-api`; `journalctl -u borbolelala-api -n 100` |
| `504` em `/api/frete` | SuperFrete lenta (axios sem timeout) | nginx corta em 60 s; repetir; não é bloqueante da venda |
| SSM `PingStatus` != Online | user-data falhou ou instance profile ausente | `/var/log/borbolelala-user-data.log` via Session Manager |
| `npm ci` falha no `bcrypt` | sem prebuild arm64 | user-data instala toolchain; se persistir, trocar para `t3.micro` x86 |
| CloudFront `403` no site | bucket policy sem SourceArn correto | reaplicar `20-storage-cdn.sh` |
| Deep link 404 | SPA fallback ausente | conferir CustomErrorResponses 404 → `/index.html` 200 |
| `444` em tudo | `X-Origin-Verify` divergente | conferir `/borbolelala/origin-verify` e o header no origin |
| Deploy verde mas site velho | invalidation falhou | `aws cloudfront create-invalidation --paths "/*"` |

## 9. Custo e contenção

- Budget: `borbolelala-monthly`, US$ 60, alertas 20/60/80% + 100% previsto.
- Kill switch manual (1 comando):
  ```bash
  bash scripts/aws/killswitch.sh
  ```
- Se a Budget Action `STOP_EC2_INSTANCES` tiver sido recusada pela API, o kill
  switch manual é o fallback documentado.

## 10. Teardown (fim do mês / fim do crédito)

Ordem, ~20 min:

1. `aws ec2 terminate-instances --instance-ids <id>`
2. `aws ec2 release-address --allocation-id <alloc>`
3. `aws cloudfront update-distribution --id <id> --if-match <etag> ... Enabled=false` e depois `delete-distribution`
4. `aws s3 rm s3://$SITE_BUCKET --recursive` e `aws s3 rb s3://$SITE_BUCKET`
5. `aws s3 rm s3://$ARTIFACT_BUCKET --recursive` **depois de baixar** o último
   `mongodump` e o último release para fora da AWS
6. `aws ssm delete-parameters --names /borbolelala/prod/JWT_SECRET ...`
7. Manter Atlas (M0 é grátis) ou exportar dump e pausar — **não apague o cluster enquanto o Render estiver ativo** (D-002)
8. Budgets/SNS ficam (grátis)

Antes de desligar: `aws ce get-cost-and-usage` do mês como evidência.

## 11. Dívidas registradas

- Rotas `/api/frete/*` e `POST /api/usuarios` continuam **sem auth no código**;
  o bloqueio é de borda (ADR-002). Follow-up obrigatório: `verificarToken`.
- EC2 é single point; sem autoscaling nem multi-AZ (ADR-001).
- `bcrypt` arm64 depende de toolchain no host.
- Rate limit é por edge do CloudFront, não por usuário.


## 12. Dois deploys, um banco (D-002)

O fluxo atual (GitHub Pages + Render) **permanece**. O `pipeline.yml` é aditivo.
Consequências operacionais:

| Tema | Regra |
|---|---|
| Dados | um único Atlas M0; escrita dos dois lados é consistente |
| Schema | mudanças retrocompatíveis; nada destrutivo sem duas fases |
| Seed | `seed.js` proibido nos dois ambientes |
| Segredos | usuário Atlas e `JWT_SECRET` separados por deploy |
| Allowlist | `<EIP>/32` + entradas do Render; `0.0.0.0/0` só se Render free |
| Rollback | `rollback.sh` = só AWS; `git revert` = os dois |
| Kill switch | para só a EC2; Render continua no ar |
| Jobs/uploads | nenhum no código hoje; se entrar, só uma instância executa |
| CI | `ci.yml` e `pipeline.yml` rodam em paralelo no push (minutos duplicados) |

### 12.1 T-005 — auth nas 3 rotas (Render)

O código agora exige `Bearer` em `POST /api/usuarios` (admin) e em
`/api/frete/{etiqueta,imprimir}`. **Só vale no Render depois do deploy.**

```bash
# no Render, depois do push:
bash scripts/verify-auth.sh https://<render-host>
# esperado: 401 nas 3 e /api/frete NÃO-401
```

Na AWS o nginx responde `403` antes do Express — o smoke continua esperando `403`.
Quando etiqueta for validada, **remover** os dois denies de frete do nginx e
ajustar o smoke; o deny de `/usuarios` pode ficar (cadastro público segue proibido).

**P0 — rotacionar a senha default do seed** (`senhaSegura123`):

```bash
HASH=$(node -e "console.log(require('bcrypt').hashSync(process.argv[1],10))" 'SENHA_FORTE_AQUI')
mongosh "$MONGODB_URI" --quiet --eval \
  "db.getSiblingDB('<DB>').usuarios.updateOne({email:'admin@borbolelala.com'},{\$set:{senha:'$HASH'}})"
```

Aceite: login com a senha antiga → 401; com a nova → 200. Evidência no handoff.

**Atlas com `0.0.0.0/0` (Render free):** exija senha forte, TLS (SRV já usa),
alertas de acesso no Atlas, usuário least-privilege por deploy e rotação. Sem
esses controles, o risco não está aceito.
