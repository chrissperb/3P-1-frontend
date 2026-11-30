#!/usr/bin/env bash
# =============================================================================
# scripts/aws/10-iam-oidc.sh — identidade do pipeline e da instância (T1)
# =============================================================================
# Cria/atualiza, de forma idempotente:
#   - provider OIDC do GitHub Actions
#   - role `gha-borbolelala-deploy` (assumida pelo workflow, SEM access key)
#   - role `borbolelala-api-role` + instance profile (runtime da EC2)
#
# Trust do deploy: SOMENTE dois `sub` exatos do repo:
#   repo:<owner>/<repo>:ref:refs/heads/main
#   repo:<owner>/<repo>:environment:production
# PR de fork, branch, tag ou outro repo não assume a role. Sem wildcard no `sub`.
#
# USO
#   AWS_REGION=us-east-2 GITHUB_REPO=chrissperb/3P-1-frontend \
#     bash scripts/aws/10-iam-oidc.sh
#
# NÃO imprime credencial. Não cria access key.
# =============================================================================
set -euo pipefail

REGION="${AWS_REGION:-us-east-2}"
GITHUB_REPO="${GITHUB_REPO:-chrissperb/3P-1-frontend}"
OIDC_HOST="token.actions.githubusercontent.com"
OIDC_THUMBPRINT="${OIDC_THUMBPRINT:-6938fd4d98bab03faadb97b34396831e3780aea1}"
DEPLOY_ROLE="gha-borbolelala-deploy"
INSTANCE_ROLE="borbolelala-api-role"
INSTANCE_PROFILE="borbolelala-api-profile"

log()  { printf '[10-iam] %s\n' "$*"; }
die()  { printf '[10-iam][ERRO] %s\n' "$*" >&2; exit 1; }

command -v aws >/dev/null || die "aws CLI não encontrado"
ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)" \
    || die "sem credencial AWS válida"
SITE_BUCKET="${SITE_BUCKET:-borbolelala-site-$ACCOUNT_ID}"
ARTIFACT_BUCKET="${ARTIFACT_BUCKET:-borbolelala-artifacts-$ACCOUNT_ID}"
OIDC_ARN="arn:aws:iam::$ACCOUNT_ID:oidc-provider/$OIDC_HOST"

TMPDIR_LOCAL="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_LOCAL"' EXIT

log "1/5 provider OIDC"
if aws iam get-open-id-connect-provider --open-id-connect-provider-arn "$OIDC_ARN" >/dev/null 2>&1; then
    log "    já existe: $OIDC_ARN"
else
    aws iam create-open-id-connect-provider \
        --url "https://$OIDC_HOST" \
        --client-id-list sts.amazonaws.com \
        --thumbprint-list "$OIDC_THUMBPRINT" >/dev/null
    log "    criado: $OIDC_ARN"
fi

log "2/5 trust policy do deploy (refs/heads/main + environment:production)"
TRUST="$TMPDIR_LOCAL/trust.json"
# Dois statements porque o GitHub NÃO emite os dois `sub` ao mesmo tempo:
#   - push/run sem `environment` -> sub = ...:ref:refs/heads/main
#   - job com `environment: production` (.github/workflows/pipeline.yml, job
#     `deploy`) -> sub = ...:environment:production, SEM o `ref`. Sem este
#     segundo statement o assume-role falha com AccessDenied no deploy.
# Ambos são StringEquals exatos: nada de `repo:...:*`, que aceitaria qualquer
# branch/PR/tag do repo.
cat > "$TRUST" <<JSON
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "PushToMain",
      "Effect": "Allow",
      "Principal": { "Federated": "$OIDC_ARN" },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "$OIDC_HOST:aud": "sts.amazonaws.com",
          "$OIDC_HOST:sub": "repo:$GITHUB_REPO:ref:refs/heads/main"
        }
      }
    },
    {
      "Sid": "DeployEnvironmentProduction",
      "Effect": "Allow",
      "Principal": { "Federated": "$OIDC_ARN" },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "$OIDC_HOST:aud": "sts.amazonaws.com",
          "$OIDC_HOST:sub": "repo:$GITHUB_REPO:environment:production"
        }
      }
    }
  ]
}
JSON
if aws iam get-role --role-name "$DEPLOY_ROLE" >/dev/null 2>&1; then
    aws iam update-assume-role-policy --role-name "$DEPLOY_ROLE" --policy-document "file://$TRUST"
    log "    role existente atualizada: $DEPLOY_ROLE"
else
    aws iam create-role --role-name "$DEPLOY_ROLE" \
        --assume-role-policy-document "file://$TRUST" \
        --description "GitHub Actions deploy (OIDC: main + environment:production)" >/dev/null
    log "    role criada: $DEPLOY_ROLE"
fi

log "3/5 política do deploy (menor privilégio)"
POLICY="$TMPDIR_LOCAL/deploy-policy.json"
cat > "$POLICY" <<JSON
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "SiteSync",
      "Effect": "Allow",
      "Action": ["s3:PutObject", "s3:DeleteObject"],
      "Resource": "arn:aws:s3:::$SITE_BUCKET/*"
    },
    {
      "Sid": "SiteList",
      "Effect": "Allow",
      "Action": "s3:ListBucket",
      "Resource": "arn:aws:s3:::$SITE_BUCKET"
    },
    {
      "Sid": "ReleaseUpload",
      "Effect": "Allow",
      "Action": "s3:PutObject",
      "Resource": "arn:aws:s3:::$ARTIFACT_BUCKET/releases/*"
    },
    {
      "Sid": "Invalidation",
      "Effect": "Allow",
      "Action": "cloudfront:CreateInvalidation",
      "Resource": "*"
    },
    {
      "Sid": "DeployDocument",
      "Effect": "Allow",
      "Action": "ssm:SendCommand",
      "Resource": [
        "arn:aws:ssm:$REGION::document/AWS-RunShellScript",
        "arn:aws:ssm:$REGION:*:document/AWS-RunShellScript"
      ]
    },
    {
      "Sid": "DeployCommand",
      "Effect": "Allow",
      "Action": "ssm:SendCommand",
      "Resource": "*",
      "Condition": { "StringEquals": { "ssm:resourceTag/Name": "borbolelala-api" } }
    },
    {
      "Sid": "ReadCommandResult",
      "Effect": "Allow",
      "Action": "ssm:GetCommandInvocation",
      "Resource": "*"
    }
  ]
}
JSON
aws iam put-role-policy --role-name "$DEPLOY_ROLE" \
    --policy-name "borbolelala-deploy" --policy-document "file://$POLICY"
log "    inline policy aplicada (sem chave estática)"

log "4/5 role + profile da instância"
INSTANCE_TRUST="$TMPDIR_LOCAL/instance-trust.json"
cat > "$INSTANCE_TRUST" <<'JSON'
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Service": "ec2.amazonaws.com" },
    "Action": "sts:AssumeRole"
  }]
}
JSON
if aws iam get-role --role-name "$INSTANCE_ROLE" >/dev/null 2>&1; then
    log "    role existente: $INSTANCE_ROLE"
else
    aws iam create-role --role-name "$INSTANCE_ROLE" \
        --assume-role-policy-document "file://$INSTANCE_TRUST" \
        --description "Runtime EC2 da API Borbolelala" >/dev/null
    log "    role criada: $INSTANCE_ROLE"
fi
aws iam attach-role-policy --role-name "$INSTANCE_ROLE" \
    --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore

INSTANCE_POLICY="$TMPDIR_LOCAL/instance-policy.json"
# Logs: os grupos reais vêm de deploy/cloudwatch/agent.json e TODOS caem sob
# /borbolelala/ (/borbolelala/nginx/access, /borbolelala/nginx/error,
# /borbolelala/api) — o prefixo do Resource cobre os três. CreateLogGroup e
# PutRetentionPolicy são necessários porque o agente cria o grupo e aplica
# retention_in_days=7 na primeira execução (nada cria os grupos antes).
cat > "$INSTANCE_POLICY" <<JSON
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ReadAppParams",
      "Effect": "Allow",
      "Action": ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"],
      "Resource": [
        "arn:aws:ssm:$REGION:$ACCOUNT_ID:parameter/borbolelala/prod",
        "arn:aws:ssm:$REGION:$ACCOUNT_ID:parameter/borbolelala/prod/*",
        "arn:aws:ssm:$REGION:$ACCOUNT_ID:parameter/borbolelala/origin-verify"
      ]
    },
    {
      "Sid": "ReadRelease",
      "Effect": "Allow",
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::$ARTIFACT_BUCKET/releases/*"
    },
    {
      "Sid": "Logs",
      "Effect": "Allow",
      "Action": [
        "logs:CreateLogGroup",
        "logs:PutRetentionPolicy",
        "logs:CreateLogStream",
        "logs:PutLogEvents"
      ],
      "Resource": [
        "arn:aws:logs:$REGION:$ACCOUNT_ID:log-group:/borbolelala/*",
        "arn:aws:logs:$REGION:$ACCOUNT_ID:log-group:/borbolelala/*:log-stream:*"
      ]
    },
    {
      "Sid": "DecryptSsmParams",
      "Effect": "Allow",
      "Action": "kms:Decrypt",
      "Resource": "arn:aws:kms:$REGION:$ACCOUNT_ID:key/*",
      "Condition": { "StringEquals": { "kms:ViaService": "ssm.$REGION.amazonaws.com" } }
    },
    {
      "Sid": "PutDailyDump",
      "Effect": "Allow",
      "Action": "s3:PutObject",
      "Resource": "arn:aws:s3:::$ARTIFACT_BUCKET/backups/daily/*"
    }
  ]
}
JSON
aws iam put-role-policy --role-name "$INSTANCE_ROLE" \
    --policy-name "borbolelala-runtime" --policy-document "file://$INSTANCE_POLICY"

if aws iam get-instance-profile --instance-profile-name "$INSTANCE_PROFILE" >/dev/null 2>&1; then
    log "    profile existente: $INSTANCE_PROFILE"
else
    aws iam create-instance-profile --instance-profile-name "$INSTANCE_PROFILE" >/dev/null
    log "    profile criado: $INSTANCE_PROFILE"
fi
if ! aws iam get-instance-profile --instance-profile-name "$INSTANCE_PROFILE" \
        --query 'InstanceProfile.Roles[].RoleName' --output text | grep -qw "$INSTANCE_ROLE"; then
    aws iam add-role-to-instance-profile \
        --instance-profile-name "$INSTANCE_PROFILE" --role-name "$INSTANCE_ROLE"
    log "    role anexada ao profile"
fi

log "5/5 resultado"
cat <<EOF
  deploy role ARN : arn:aws:iam::$ACCOUNT_ID:role/$DEPLOY_ROLE
  instance profile: $INSTANCE_PROFILE
  buckets         : $SITE_BUCKET | $ARTIFACT_BUCKET

  GitHub → Settings → Secrets and variables → Actions → Variables:
    AWS_DEPLOY_ROLE_ARN = arn:aws:iam::$ACCOUNT_ID:role/$DEPLOY_ROLE
    AWS_REGION          = $REGION
    SITE_BUCKET         = $SITE_BUCKET
    ARTIFACT_BUCKET     = $ARTIFACT_BUCKET
EOF
