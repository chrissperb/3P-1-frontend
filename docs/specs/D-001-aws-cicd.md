---
ty
> **Revisão 29/11:** conta AWS `unyleya-ppe-iv-final`, região **`us-east-2`**.
> Todos os defaults e comandos deste documento foram atualizados. O plano
> original era `sa-east-1`; a mudança é da conta, não do desenho.
pe: spec
id: D-001
title: Go-live Borbolêlalá na AWS (us-east-2) + pipeline GitHub Actions
status: approved
owner: techlead-helena
pm: marina-pm
date: 2026-11-27
deadline: 2026-11-29
region: us-east-2
budget_usd: {limit: 80, alerts_abs: [20, 60], action: 80}
---

# Spec D-001 — Go-live em 48 h

## REASONS

| | |
|---|---|
| **Requisitos** | App no ar em 2 dias, `us-east-2`, audiência fechada (sem cadastro público), etiqueta/imprimir bloqueados, orçamento 20/60/80, zero credencial AWS em agente, zero alteração de código de aplicação |
| **Entidades** | S3 site · CloudFront · EC2 t4g.micro · EIP · SG · instance profile · role OIDC · SSM params · Budgets · Atlas M0 (user + allowlist) · S3 artifacts |
| **Abordagem** | EC2 + EIP atrás de CloudFront; nginx na borda; systemd `releases/<sha>`; deploy por SSM SendCommand |
| **Estrutura** | `deploy/`, `scripts/`, `.github/workflows/`, `docs/adr/`, `docs/runbook-deploy.md` |
| **Operações** | 15 tarefas em 4 janelas (DAG abaixo) |
| **Normas** | pt-BR em commits/docs; sem Docker; scripts bash idempotentes; segredo nunca impresso; `feat|fix|chore|docs|ci:` |
| **Salvaguardas** | Não-objetivos: Lambda, domínio próprio, WAF, multi-AZ, autoscaling, CodeDeploy. Proibido editar `controllers/`, `routes/`, `services/`; proibido afrouxar teste. Rollback: symlink + re-run |

## Arquitetura

```
Browser ──HTTPS──> CloudFront (*.cloudfront.net, TLS gerenciado)
                     ├── *      → S3 borbolelala-site-<ACCT> (OAC, privado)
                     │            assets immutable 1 ano · index.html no-cache
                     │            SOMENTE 404 → /index.html 200 (SPA)
                     │            403 NUNCA é reescrito (deny da API continua 403)
                     └── /api/* → ec2-<EIP-dashed>.us-east-2.compute.amazonaws.com:80
                                  cache disabled · AllViewerExceptHostHeader
                                  header X-Origin-Verify: <128-bit random>
                                     │
                              SG borbolelala-api-sg (ingress 80 ← prefix list
                              com.amazonaws.global.cloudfront.origin-facing; sem 22)
                                     │
                              nginx :80 → 127.0.0.1:3000
                                · X-Origin-Verify inválido → 444
                                · /api/usuarios e /api/frete/{etiqueta,imprimir} → 403
                                · limit_req 30 r/s · hide Access-Control-Allow-*
                                     │
                              node server.js (systemd, Restart=always)
                                     │
                              Atlas M0 (allowlist <EIP>/32, user borbolelala_app)
```

- Front e API no mesmo domínio CloudFront → `VITE_API_URL=https://<dist>/api`, sem CORS em runtime.
- Health check: `GET /` → `{"status":"online"}`. Usado no pré-flight (porta 3001), pós-restart (3000) e smoke externo.
- Origin por DNS (`ec2-<ip>.us-east-2.compute.amazonaws.com`); fallback `sslip.io` se a VPC não tiver DNS hostnames.

## Recursos e custo (estimativa — validar na calculadora AWS)

| Recurso | Spec | US$/mês |
|---|---|---|
| S3 site + artifacts | privados, BPA ON, versioning, lifecycle 30d | 0–0,20 |
| CloudFront | 2 origins, OAC, SPA fallback, security headers | 0–1,00 |
| EC2 | `t4g.micro`, AL2023 arm64, sem key pair, IMDSv2, gp3 8 GB cifrado | 8–10 |
| EIP | IPv4 público cobrado desde 2024 | 3,65 |
| SG / IAM / OIDC / SSM / Budgets | — | 0 |
| CloudWatch Logs | retenção 7d | 0,50–1,50 |
| Atlas | M0 existente | 0 |
| **Total** | | **≈ 13–17** |

**Budget (semântica final):** limite mensal de **US$ 80**; alertas **absolutos** em
**US$ 20** e **US$ 60**; **ação** (`STOP_EC2_INSTANCES`) no limite de **US$ 80**.
Os alertas são `ABSOLUTE_VALUE`, não percentual (20 % de 80 = 16 ≠ 20). Fallback
manual: `scripts/aws/killswitch.sh`.

## DAG 48 h (15 tarefas)

| ID | Janela | Tarefa | Dono | Deps |
|---|---|---|---|---|
| **T0** | D1 08–09 | Lint frontend verde (erro em `Relatorios.test.jsx`, dep do `useMemo`) + ignore de `coverage/` | Beatriz | — |
| T1 | D1 08–10 | Preflight: plano/região/serviços, provider OIDC, role deploy, role/profile instância | André | — |
| T2 | D1 10–12 | Buckets, OAC, distribuição CloudFront (behaviors, SPA fallback, headers policy) | André | T1 |
| T3 | D1 10–11 | Atlas: user `borbolelala_app` + `mongodump` para S3 | Diego | T1 |
| T4 | D1 08–10 | nginx.conf, unit systemd, user-data.sh, CloudWatch agent | Sofia | — |
| T5 | D1 13–15 | SG + prefix list + EC2 + EIP + instance profile | André | T1, T4 |
| T6 | D1 15–16 | Atlas allowlist `<EIP>/32` + teste de conexão da EC2 | Diego | T5, T3 |
| T7 | D1 15:30–17:30 | Behavior `/api/*` → EC2 + X-Origin-Verify + invalidation inicial | André | T2, T5 |
| T8 | D1 13–14 | 4 params SSM SecureString de app (`JWT_SECRET` 48 bytes, `MONGODB_URI`, `SUPER_FRETE_TOKEN`, `SUPER_FRETE_URL`) + `/borbolelala/origin-verify` criado pelo `20-storage-cdn.sh` | Sofia | T1 |
| T9 | D1 14–15:30 | Build front (`VITE_API_URL`) + guarda de segredo + upload inicial | Beatriz | T2 |
| T10 | D2 08–10 | `deploy.sh` remoto (S3 → pré-flight 3001 → symlink → restart → auto-revert) | André | T5, T8 |
| T11 | D2 10–11:30 | `pipeline.yml` (PR sem AWS; main com OIDC → S3 → SSM → smoke) | André | T1, T10 |
| T12 | D2 08–09:30 | nginx deny + rate limit + hide CORS + log sem headers | Sofia | T4, T5 |
| T13 | D2 13–15 | `smoke.sh` + drills (deploy ruim → rollback, cadastro 403, deep links) | Camila | T9–T12 |
| T14 | D2 15–16 | Budgets + ação de kill switch + ADRs + runbook + sign-off | Sofia, André | T13 |

**Caminho crítico:** T1 → T5 → T10 → T11 → T13 → T14 (≈10,5 h). Folga de 1 h no fim do D2.

**T0 não estava no plano original da Helena** e é pré-requisito do job `lint` do pipeline: sem ele o deploy nasce bloqueado.

## Pipeline

| Job | Gatilho | AWS | Passos |
|---|---|---|---|
| `lint` | PR + main | não | `cd frontend && npm ci && npx eslint .` |
| `test-back` | PR + main | não | `JWT_SECRET=test NODE_ENV=test npm run test:coverage` |
| `test-front` | PR + main | não | `cd frontend && npx vitest run --coverage` |
| `build-front` | PR + main | não | `VITE_API_URL=${{ vars.API_URL }} npx vite build` + guarda de segredo |
| `deploy` | push `main` apenas | sim | S3 sync + invalidation → tar do release → S3 → SSM SendCommand → smoke → rollback em falha |

- OIDC: `permissions: id-token: write` só no job `deploy`. O trust da role aceita **exatamente dois `sub`**, nunca `repo:...:*`:
  - `repo:chrissperb/3P-1-frontend:ref:refs/heads/main` (run sem `environment`);
  - `repo:chrissperb/3P-1-frontend:environment:production` (job com `environment: production` — o GitHub **não** emite `ref` nesse caso).
- `concurrency: deploy-prod`, `cancel-in-progress: false`; `environment: production`.
- Contrato de deploy: `scripts/deploy.sh` chama o host como
  `/opt/borbolelala/bin/deploy.sh <SHA> <ARTIFACT_BUCKET>`. O script remoto **baixa**
  `s3://<ARTIFACT_BUCKET>/releases/<SHA>.tgz` e **extrai** em
  `/opt/borbolelala/releases/<SHA>/` antes de validar — o `.tgz` no S3 não é
  suficiente sozinho.
- Rollback: `scripts/rollback.sh` (symlink + restart, ≤5 min); front por re-run do workflow no SHA bom.
- **Não substitui** `.github/workflows/ci.yml`: o fluxo atual (GitHub Pages + Render) continua ativo. O `pipeline.yml` é **aditivo** e publica apenas a stack AWS. Ver `D-002`.

## Deploy paralelo — GitHub Pages + Render (D-002)

Diretriz do usuário (28/11): **manter** o fluxo atual do GitHub Actions que publica
em GitHub Pages + Render. O pipeline AWS é **aditivo**. Ao final, dois deploys
apontam para o **mesmo cluster Atlas M0**.

```
push main ──┬─ ci.yml ────────► GitHub Pages (front) + Render (API) ─┐
            └─ pipeline.yml ──► S3/CloudFront + EC2 (API) ──────────┤
                                                                     ▼
                                                              Atlas M0 (único)
```

Regras obrigatórias:

1. **Schema compatível para trás**: as duas instâncias rodam o mesmo commit, mas
   podem ficar dessincronizadas durante deploy/rollback. Nada destrutivo
   (drop/rename) sem duas fases.
2. **`seed.js` proibido** em qualquer ambiente: apagaria dados dos dois.
3. **Usuários de banco distintos**: `borbolelala_app` (AWS) e o usuário atual do
   Render. Revogar um não derruba o outro.
4. **JWT_SECRET separados**: tokens não são intercambiáveis entre os domínios;
   o hash de senha (bcrypt) é compartilhado, então o login funciona nos dois.
5. **Sem jobs/cron/uploads locais**: verificado no código (nenhum `setInterval`,
   cron, `multer` ou escrita em disco). Se entrar depois, só uma instância pode
   executar.
6. **Rollback acoplado**: `git revert` + push republica **os dois**. Rollback só
   da AWS usa `scripts/rollback.sh` (symlink), sem tocar no Render.
7. **Kill switch** para apenas a EC2; o Render continua no ar e continua usando
   o banco (custo AWS zerado, Atlas não).
8. **Allowlist**: não remover as entradas do Render. Se o Render for free (sem
   IP de saída fixo), `0.0.0.0/0` permanece — risco aceito e registrado.

**Achado de segurança (bloqueia sign-off):** o Render mantém
`POST /api/usuarios` (aceita `role` no corpo) e `/api/frete/{etiqueta,imprimir}`
**sem autenticação**. O deny do nginx/CloudFront protege só a AWS; qualquer um
com a URL do Render cria admin ou dispara etiqueta billable. Opções em `D-002`.

## Segurança mínima

1. nginx: `403` em `^/api/usuarios/?$` e `^/api/frete/(etiqueta|imprimir)/?$`; `444` se `X-Origin-Verify` errado. **Defesa em profundidade:** desde o T-005 as mesmas rotas exigem `Bearer` no Express (401 sem token; `apenasAdmin` em `/usuarios`). No Render, só o auth do código protege.
2. Origem inalcançável direto: SG só aceita prefix list do CloudFront; sem porta 22; acesso por SSM Session Manager; sem key pair.
3. Atlas: allowlist **`<EIP>/32`** + entradas do Render preservadas; user `readWrite` escopado e **distinto** do Render. Render é free → `0.0.0.0/0` **permanece** (risco aceito, D-002); exige senha forte do admin, TLS, alertas do Atlas e rotação. GitHub Pages e AWS são **públicos**: o controle é login na aplicação, não rede.
4. SSM SecureString; `.env` no host `0600 root:root`; nada em tar, log ou PR.
5. CORS: same-origin + `proxy_hide_header Access-Control-Allow-*`; HSTS, nosniff, DENY frame, referrer policy.
6. Rate limit no nginx. **Atenção:** com CloudFront na frente, `$binary_remote_addr` é o IP da borda, não do cliente — o limite é por edge, não por usuário. Aceitável para este volume; não anunciar como limite por IP real.
7. Logs sem headers e sem query string; retenção 7 dias.
8. IMDSv2 obrigatório; EBS cifrado; buckets com BPA; OAC.
9. OIDC sem chave estática; PR de fork nunca recebe token.

## Definition of Done

| # | Critério | Verificação |
|---|---|---|
| 1 | Front em HTTPS no `*.cloudfront.net` | `curl -sI https://<dist>/` → 200 |
| 2 | Deep links do React Router | `curl -o /dev/null -w '%{http_code}' https://<dist>/pdv` → 200 |
| 3 | API pelo mesmo domínio | `curl -s https://<dist>/api/produtos` → 401 |
| 4 | Login real | `POST /api/login` → 200 + token |
| 5 | Cadastro público bloqueado | `POST /api/usuarios` → 403 |
| 6 | Etiqueta/impressão bloqueadas | `POST /api/frete/etiqueta` e `/imprimir` → 403 |
| 7 | Origem não exposta — **manual**: rodar de fora da AWS e colar a saída no handoff | `curl -m 5 http://<EIP>/` → timeout/refused |
| 8 | Atlas com o EIP **e** o Render — **manual**: print do IP Access List | `<EIP>/32` presente; entradas do Render intactas; `0.0.0.0/0` só se Render free (D-002) |
| 9 | Push na main publica | run `success` + SHA novo no `index.html` |
| 10 | Rollback ≤5 min | drill cronometrado com registro em `.crew/handoffs/` |
| 11 | Render continua funcionando após o go-live AWS | login 200 no Render e no CloudFront; mesmo usuário/senha nos dois |
| 12 | T-005 vale no Render | `bash scripts/verify-auth.sh https://<render>` → 401 nas 3 e cotação não-401 |

Gate: Helena aprova com os 12 itens comprovados; Sofia assina 5, 6, 7, 8, 11, 12 e segredos.

## Riscos e ordem de corte

| Risco | Mitigação / corte |
|---|---|
| Plano AWS `FREE` bloqueia EC2/EIP/CloudFront | U1 às 08:00 do D1, antes de qualquer script |
| `bcrypt` sem prebuild arm64 | user-data instala `gcc-c++ make python3`; fallback `t3.micro` x86 |
| CloudFront origin exige DNS | `ec2-<ip>.us-east-2.compute.amazonaws.com`; fallback `sslip.io` |
| 502 por Host header | origin request policy `AllViewerExceptHostHeader`; teste T7 no D1 |
| SSM offline | T5 valida `Online`; fallback Session Manager |
| Segredo no `dist/` | guarda `grep` no CI + revisão Sofia |

Corte, nesta ordem: CloudWatch agent → rate limit por IP (vira global) → upload inicial manual → primeiro deploy manual → ADRs resumidos. **Nunca cortar:** allowlist `/32`, deny das 3 rotas, SSM para segredos, rollback, budget em US$ 80, smoke de login.

## ADRs

- **ADR-001** — Runtime EC2 + EIP (alternativas: Lambda/LWA, App Runner indisponível em `us-east-2`, Fargate+ALB). Consequência: +US$ 12–17/mês, `/32`, sem cold start; dívida: patch de SO, single point.
- **ADR-002** — Bloqueio na borda (nginx) em vez de middleware. Dívida: código continua expondo as rotas se o host for acessado fora do CloudFront; follow-up obrigatório de `verificarToken` em `/api/frete/*`.
- **ADR-003** — Deploy por SSM + `releases/<sha>`, sem CodeDeploy/container. Consequência: rollback ~10 s, script próprio, sem canário.

## Ações do usuário (sem credencial nos agentes)

1. Confirmar plano e região; ativar serviços avançados se `FREE`.
2. Executar `scripts/aws/*.sh` (ou colar os comandos) — provisionamento.
3. Colar segredos nos params SSM (nunca por prompt/agente).
4. Atlas: DB name, user, allowlist `<EIP>/32`, dump.
5. GitHub → Variables: `AWS_DEPLOY_ROLE_ARN`, `AWS_REGION`, `SITE_BUCKET`, `ARTIFACT_BUCKET`, `CF_DIST_ID`, `CF_DOMAIN` (**sem** `https://`, só o `*.cloudfront.net`), `API_URL` (`https://<CF_DOMAIN>/api`), `INSTANCE_ID`. Secrets: `SMOKE_EMAIL`, `SMOKE_PASSWORD`.
6. Merge do PR do pipeline; aprovar environment `production`.
7. Aceite escrito: `POST /api/frete` (cotação) continua na API de produção da SuperFrete.
8. Dry-run do kill switch.

## Estado do gate (atualizado 2026-11-28)

### Bloqueios do gate

| ID | Estado | Evidência |
|---|---|---|
| **B1** — deploy remoto não baixa/extrai o release | **ABERTO** — contrato registrado na seção *Pipeline* (`deploy.sh <SHA> <ARTIFACT_BUCKET>`), mas **a correção não está nos arquivos**: `deploy/bin/deploy.sh:42` ainda aborta com `release não encontrado` e `scripts/deploy.sh:55` ainda envia só `$SHA` | leitura dos dois arquivos em 28/11 |
| **B2** — trust OIDC só aceitava `refs/heads/main` | **CORRIGIDO** — `scripts/aws/10-iam-oidc.sh` passou a ter dois statements (`PushToMain` + `environment:production`), ambos `StringEquals` exatos | leitura de `10-iam-oidc.sh:53-80` em 28/11 |

### Ressalvas abertas

| ID | Ressalva | Assina |
|---|---|---|
| R1 | Correção do B1 nos arquivos (download + extração + `ARTIFACT_BUCKET` no host) | André |
| R3 | `CF_DOMAIN` com esquema na saída do `20-storage-cdn.sh`, sem esquema no runbook e prefixado no `pipeline.yml` | André |
| R4 | Response Headers Policy do CloudFront re-adiciona `Access-Control-Allow-Origin: *` e reprova a checagem 9 do smoke | Sofia |
| R5 | Budget em percentual (12/36/48) ≠ alertas absolutos 20/60 exigidos | Sofia |
| R6 | `create-notification` com `Subscribers` duplicado pode falhar em silêncio | André |
| R7 | Ação de budget sem `ec2:StopInstances` — fallback é o `killswitch.sh` manual | André |
| R8 | Usuário de smoke sem dono; precisa existir **antes** do T12 (deny de `/api/usuarios`) | Camila + usuário |
| R9 | T3/T6 (Atlas: dump, allowlist, ping) sem comando executável versionado | Diego |
| R11 | Mudança de `nginx.conf` no D2 sem caminho de reaplicação no host | André |

### Fechadas nesta rodada

- **R10** — criados `docs/adr/ADR-001-runtime-ec2.md`, `ADR-002-bloqueio-na-borda.md`,
  `ADR-003-deploy-ssm-releases.md`; corrigidos no spec: 4 params de app +
  `origin-verify`, `404` (e nunca `403`) → `/index.html`, `CF_DOMAIN` sem esquema
  nas variables, contrato `deploy.sh <SHA> <ARTIFACT_BUCKET>`, os dois `sub` do
  trust OIDC e a semântica do budget (limite 80, alertas absolutos 20/60, ação 80).
- **R2** — fechada junto com B2 (mesma correção).

### Validar no provisionamento (não afirmado aqui)

VPC default existente em `us-east-2`; pacote `nodejs20` no AL2023 arm64; prebuild do
`bcrypt` para arm64; existência do prefix list
`com.amazonaws.global.cloudfront.origin-facing` na região; aceitação da Budget
Action `STOP_EC2_INSTANCES` pela API; comportamento do CloudFront com bucket vazio
antes do primeiro deploy.

**Gate:** provisioning liberado (`00 → 20`); go-live **continua bloqueado** até R1
fechar e um run verde de ponta a ponta comprovar DoD #9 e #10.
Assinaturas: **Helena** (gate, R10) · **Sofia** (R4, R5, R9) · **Camila** (R8 e DoD
1–6, 10) · **André** (R1, R3, R6, R7, R11).
