---
type: adr
id: ADR-001
title: Runtime da API em EC2 t4g.micro + EIP atrás do CloudFront
status: aceito
date: 2026-11-27
owner: techlead-helena
deciders: [marina-pm, helena-techlead, vitor-arquiteto, sofia-security]
supersedes: null
spec: D-001
---

> **Revisão 29/11:** a conta AWS `unyleya-ppe-iv-final` foi criada em `us-east-2`
> (Ohio). A decisão por EC2 se mantém (custo, allowlist `/32`, sem cold start).
> Custo de latência: API em Ohio ↔ usuários no Brasil ~100–150 ms por chamada;
> o Atlas precisa estar na mesma região (risco R-017).
> **T-005:** a restrição “zero alteração de código” teve uma exceção aprovada
> (D-003): auth em 3 rotas. O desenho de runtime não mudou.

# ADR-001 — Runtime da API: EC2 `t4g.micro` + EIP atrás do CloudFront

## Contexto

- Go-live em 48 h, região fixa `us-east-2`, orçamento teto US$ 80/mês, conta nova.
- Restrição dura: **zero alteração de código de aplicação** e **nenhuma credencial AWS
  no ambiente dos agentes** (todo provisionamento é executado pelo usuário).
- O backend é um processo Express 5 de longa duração (`server.js`), com `bcrypt`
  nativo, conexão Mongoose aberta no boot e Atlas M0 externo.
- Dois endpoints são **faturáveis e irreversíveis** (`/api/frete/etiqueta`,
  `/api/frete/imprimir`) e não têm auth no código → é preciso bloqueá-los na borda
  sem tocar no código.
- O Atlas aceita allowlist por CIDR: um egress **fixo** permite `/32`; egress
  dinâmico obriga `0.0.0.0/0`.

## Decisão

Executar a API em **1× EC2 `t4g.micro` (AL2023 arm64)** com **Elastic IP** fixo, atrás
do **CloudFront** (front no S3, `/api/*` no EC2), `nginx :80 → 127.0.0.1:3000`,
`systemd` com releases imutáveis em `/opt/borbolelala/releases/<sha>`.

## Alternativas

| Alternativa | Por que não |
|---|---|
| **Lambda container + Lambda Web Adapter** | Egress dinâmico → Atlas exigiria `0.0.0.0/0` ou NAT instance (+1 dia, +1 ponto de falha); bloqueio por path exigiria CloudFront Function (componente extra); cold start 1,5–3,5 s no PDV |
| **App Runner** | Disponível em `us-east-2`, mas custo 24/7 ≈ US$ 14 com wake de 2–10 s e menos controle de rede/allowlist |
| **ECS Fargate + ALB** | ALB é custo fixo de US$ 16–25/mês; task definition + target group + health check alongam o prazo |
| **EC2 + ALB** | ALB desnecessário: o CloudFront já termina TLS e faz o papel de entrada |
| **Heroku/Render/etc.** | Fora do escopo "AWS + pipeline GitHub Actions"; mantém dependência externa |

## Consequências

**Positivas**
- Egress fixo (EIP) → **allowlist do Atlas em `/32`**, não `0.0.0.0/0`.
- Runtime idêntico ao local (`node server.js`), sem camada de adaptação e sem
  cold start.
- `nginx` na frente permite bloquear rota por path **sem alterar código** (ADR-002).
- Rollback por symlink em segundos (ADR-003).
- Pipeline simples: sem build de imagem, sem ECR, sem registry.

**Negativas**
- **Single point of failure**: 1 instância, 1 AZ, sem HA e sem autoscaling.
- Responsabilidade de patch de SO e de runtime passa a ser do time.
- 1 GB de RAM: suficiente para o volume de demo, apertado para picos.
- IP público fixo é um alvo permanente (mitigado por SG restrito ao prefix list).

**Custo** (estimativa — **validar na calculadora AWS antes de criar recurso**):
`t4g.micro` US$ 8–10 + **EIP US$ 3,65** + EBS gp3 8 GB ≈ US$ 0,76 + CloudWatch
Logs 7 d US$ 0,50–1,50 + S3/CloudFront US$ 0–1,20 → **≈ US$ 13–17/mês**.

**Dívida técnica assumida**
- Sem IaC (scripts bash idempotentes), sem canário, sem multi-AZ.
- Migração para Lambda/container fica como otimização pós-go-live, quando o risco
  de etiqueta faturável já estiver fechado no código.

**Consequência de segurança**
- O EIP é o que permite `/32` no Atlas: sem ele, a única alternativa barata seria
  abrir o banco para a internet inteira.
- Em contrapartida, a instância carrega credencial de longa duração via instance
  profile — mitigado por **IMDSv2 obrigatório** (`HttpTokens=required`), ausência de
  porta 22, ausência de key pair e acesso apenas por SSM Session Manager.
- A instância é o maior raio de dano do desenho: comprometê-la expõe `.env`
  (JWT, URI do Atlas, token SuperFrete). Mitigação: `.env` `0600 root:root`,
  role de instância restrita a `s3:GetObject` em `releases/*` e
  `ssm:GetParametersByPath` em `/borbolelala/prod/*`.

## Status

**Aceito** — decisão da PM (Marina) em 2026-11-27, ratificada no conselho D-001
com o arquiteto (Vitor) e a segurança (Sofia). **Não reabrir** durante o prazo de
48 h; Lambda permanece registrado como alternativa de pós-go-live.
