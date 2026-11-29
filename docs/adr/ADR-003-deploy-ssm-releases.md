---
type: adr
id: ADR-003
title: Deploy por SSM SendCommand com releases imutáveis, sem CodeDeploy nem container
status: aceito
date: 2026-11-27
owner: techlead-helena
deciders: [helena-techlead, andre-devops, marina-pm]
supersedes: null
spec: D-001
---

# ADR-003 — Deploy por SSM SendCommand + `releases/<sha>`

## Contexto

- Prazo de 2 dias, **sem credencial AWS no ambiente dos agentes** e sem runner
  self-hosted: o deploy precisa nascer do GitHub Actions via OIDC.
- O host é uma EC2 única, sem Docker e sem agente de deploy instalado.
- Requisito de DoD: **rollback em ≤ 5 min**, comprovado em drill.
- O artefato tem de ser reproduzível e auditável: o que está no ar tem de
  corresponder a um commit identificável.
- Deploy não pode tocar dados: `seed.js` e migrações ficam **fora** do pipeline.

## Decisão

1. O CI empacota o backend em `release-<sha>.tgz` e envia para
   `s3://borbolelala-artifacts-<conta>/releases/<sha>.tgz`.
2. O deploy chama o host por **SSM SendCommand** (`AWS-RunShellScript`),
   executando `/opt/borbolelala/bin/deploy.sh <SHA> <ARTIFACT_BUCKET>`.
3. No host: baixar o `.tgz` do S3 → extrair em `releases/<sha>/` → `npm ci --omit=dev`
   → renderizar `.env` a partir do SSM (`0600 root:root`) → **pré-flight na porta
   3001** → troca **atômica** do symlink `current` → `systemctl restart` → health
   em `:3000` → **auto-revert** do symlink em falha → podar mantendo 5 releases.
4. Rollback = `rollback.sh` (troca de symlink + restart, sem build e sem download),
   acionado por `scripts/rollback.sh` via SSM.

## Alternativas

| Alternativa | Por que não |
|---|---|
| **AWS CodeDeploy** | Exige agente no host, `appspec.yml`, deployment group e mais IAM; mais peças para depurar em 48 h |
| **CodePipeline** | Mesmo custo de configuração do CodeDeploy, mais um orquestrador para explicar |
| **Container + ECR** | Build de imagem com `bcrypt` nativo, registry e pull no host; +1 dia e nenhum ganho no prazo |
| **`git pull` no host** | Sem artefato imutável nem trilha de auditoria; rollback vira `git checkout` |
| **PM2 em vez de systemd** | Dependência extra, menos integrado a journald e a `systemd-run` (usado no pré-flight) |

## Consequências

**Positivas**
- Rollback em **~10 s** (symlink + restart), muito abaixo do limite de 5 min.
- **Um único caminho** de deploy para CI e para execução manual — o mesmo script
  roda nos dois casos, o que reduz divergência entre "funciona no pipeline" e
  "funciona na mão".
- Nenhum serviço extra (CodeDeploy/CodePipeline/ECR) → custo US$ 0.
- O `.tgz` no S3 é o artefato auditável: SHA → objeto → conteúdo no ar.
- Pré-flight na **3001** valida o release novo **antes** de trocar o symlink.

**Negativas**
- Script bash próprio para manter (validação, poda, permissões).
- `npm ci` roda **no host** (1–3 min por deploy, dependendo do `bcrypt`).
- Sem deploy canário, sem blue/green, sem tráfego gradual.
- Janela de indisponibilidade de ~2–5 s durante `systemctl restart`.
- O artefato não é assinado nem verificado por hash no host.

**Custo**: US$ 0 além do S3 de artefatos (lifecycle 30 d) e do CloudWatch Logs.

**Dívida técnica**
- Sem canário/blue-green e sem verificação de assinatura do artefato.
- O `deploy.sh` remoto é código crítico e não tem teste automatizado; a cobertura
  é o drill de rollback (T13).
- Se o time crescer, migrar para CodeDeploy ou para container + ECS.

**Consequência de segurança**
- O artefato **não contém segredo**: `.env` é renderizado no host a partir do SSM
  SecureString, com `umask 077`, `chmod 0600`, `chown root:root`, `mv -f` atômico e
  sem `echo` de valor.
- A role do GitHub (`gha-borbolelala-deploy`) não tem `iam:*`, `ec2:*` nem acesso a
  segredos: só `s3:PutObject/DeleteObject` no site, `s3:PutObject` em
  `releases/*`, `cloudfront:CreateInvalidation` e `ssm:SendCommand` **condicionado**
  a `ssm:resourceTag/Name = borbolelala-api`.
- Risco residual: `SendCommand` executa como **root** no host — o raio de dano de um
  comando malicioso é a instância inteira (e o `.env` que ela contém). Mitigação:
  trust OIDC restrito a dois `sub` exatos (`refs/heads/main` e
  `environment:production`), sem `repo:...:*`, e nenhuma chave estática.
- Rollback não reverte **dados**: não há migração no pipeline, e o snapshot do
  Atlas (`mongodump`) é pré-requisito do go-live, não parte do deploy.

## Status

**Aceito** em 2026-11-27. Substituir se o time adotar CodeDeploy ou container.
