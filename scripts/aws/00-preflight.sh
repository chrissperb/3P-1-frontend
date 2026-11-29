#!/usr/bin/env bash
# =============================================================================
# scripts/aws/00-preflight.sh — checagens read-only antes de provisionar (T1)
# =============================================================================
# NÃO cria, altera nem apaga nada. Só lê.
#
# VERIFICA
#   1. AWS CLI presente e credenciais válidas (sts get-caller-identity)
#   2. região == us-east-2
#   3. plano da conta (aws freetier get-account-plan-state) — FREE bloqueia
#   4. disponibilidade dos serviços usados na região
#   5. prefix list do CloudFront (necessária para o SG sem porta 22)
#   6. AMI AL2023 arm64 no SSM público
#   7. inventário do que já existe (idempotência dos scripts seguintes)
#
# USO
#   bash scripts/aws/00-preflight.sh [--region us-east-2] [--allow-free] [--help]
#
#   --allow-free  continua mesmo com plano FREE (só para inspeção)
#
# EXIT
#   0  pode provisionar (avisos não bloqueiam)
#   1  bloqueador encontrado (sem credencial, região errada, serviço ausente)
# =============================================================================
set -euo pipefail

REGION="${AWS_REGION:-us-east-2}"
ALLOW_FREE=0
FAIL=0
WARN=0

usage() {
    cat >&2 <<'EOF'
uso: bash scripts/aws/00-preflight.sh [--region us-east-2] [--allow-free]

  --region <r>   região alvo (default: $AWS_REGION ou us-east-2)
  --allow-free   não falha se o plano da conta for FREE
  --help         esta ajuda

Somente leitura: não cria nem altera recursos.
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --help|-h) usage; exit 0 ;;
        --region)  [ "$#" -ge 2 ] || { echo "ERRO: --region exige valor" >&2; exit 2; }; REGION="$2"; shift 2 ;;
        --allow-free) ALLOW_FREE=1; shift ;;
        *) echo "ERRO: argumento desconhecido: $1" >&2; usage; exit 2 ;;
    esac
done

ok()   { printf '  [ok]    %s\n' "$*"; }
warn() { WARN=$((WARN + 1)); printf '  [aviso] %s\n' "$*"; }
bad()  { FAIL=$((FAIL + 1)); printf '  [FALHA] %s\n' "$*"; }
info() { printf '  [info]  %s\n' "$*"; }

echo "== Preflight D-001 (somente leitura) =="
echo

# ---------------------------------------------------------------------------
echo "-- 1. AWS CLI e credenciais"
if ! command -v aws >/dev/null 2>&1; then
    bad "AWS CLI não encontrado no PATH"
else
    ok "AWS CLI: $(aws --version 2>&1 | head -n 1)"
    IDENTITY="$(aws sts get-caller-identity --query '[Account,Arn]' --output text 2>/dev/null || true)"
    if [ -z "$IDENTITY" ]; then
        bad "sts get-caller-identity falhou (sem credencial/SSO expirado)"
    else
        ACCOUNT_ID="$(printf '%s' "$IDENTITY" | awk '{print $1}')"
        ok "conta $ACCOUNT_ID — $(printf '%s' "$IDENTITY" | cut -f2)"
    fi
fi

# ---------------------------------------------------------------------------
echo
echo "-- 2. Região"
if [ "$REGION" != "us-east-2" ]; then
    bad "região '$REGION' != us-east-2 (exigência da spec D-001)"
else
    ok "região: $REGION"
fi
AZS="$(aws ec2 describe-availability-zones --region "$REGION" \
    --query 'AvailabilityZones[?State==`available`].ZoneName' --output text 2>/dev/null || true)"
if [ -n "$AZS" ]; then
    ok "AZs disponíveis: $AZS"
else
    warn "não foi possível listar AZs em $REGION"
fi

# ---------------------------------------------------------------------------
echo
echo "-- 3. Plano da conta (FREE/PAID)"
PLAN="$(aws freetier get-account-plan-state --output json 2>/dev/null \
    || aws freetier get-account-plan-state --region us-east-1 --output json 2>/dev/null || true)"
if [ -z "$PLAN" ]; then
    warn "aws freetier indisponível nesta CLI — confirme manualmente em AWS Settings > Billing"
else
    PLAN_TYPE="$(printf '%s' "$PLAN" | python3 -c \
        'import json,sys;print(json.load(sys.stdin).get("accountPlanType","DESCONHECIDO"))' 2>/dev/null || echo DESCONHECIDO)"
    case "$PLAN_TYPE" in
        PAID) ok "plano: PAID" ;;
        FREE)
            if [ "$ALLOW_FREE" -eq 1 ]; then
                warn "plano FREE aceito via --allow-free — EC2/CloudFront constam na lista Free Tier; confirme o spend limit"
            else
                bad "plano FREE — ative os serviços avançados/plano pago antes de provisionar"
            fi
            ;;
        *) warn "plano: $PLAN_TYPE — confirme manualmente" ;;
    esac
fi

# ---------------------------------------------------------------------------
echo
echo "-- 4. Serviços usados, disponíveis em $REGION"
SCP_NOTE=0
for svc in ec2 s3 cloudfront ssm iam budgets; do
    REGIONS_PARAM="/aws/service/global-infrastructure/services/$svc/regions"
    LIST="$(aws ssm get-parameter --name "$REGIONS_PARAM" --region us-east-1 \
        --query 'Parameter.Value' --output text 2>/dev/null || true)"
    if [ -z "$LIST" ] || [ "$LIST" = "None" ]; then
        if [ "$SCP_NOTE" -eq 0 ]; then
            warn "listas globais indisponíveis: SCP da conta bloqueia us-east-1 (esperado, single-region)"
            SCP_NOTE=1
        fi
    elif printf '%s\n' "$LIST" | tr '\t' '\n' | grep -qx "$REGION"; then
        ok "$svc disponível em $REGION"
    else
        bad "$svc NÃO listado em $REGION"
    fi
done

# ---------------------------------------------------------------------------
echo
echo "-- 5. Prefix list do CloudFront (ingress do SG)"
PL_ID="$(aws ec2 describe-managed-prefix-lists --region "$REGION" \
    --filters Name=prefix-list-name,Values=com.amazonaws.global.cloudfront.origin-facing \
    --query 'PrefixLists[0].PrefixListId' --output text 2>/dev/null || true)"
if [ -n "$PL_ID" ] && [ "$PL_ID" != "None" ]; then
    ENTRIES="$(aws ec2 get-managed-prefix-list-entries --region "$REGION" \
        --prefix-list-id "$PL_ID" --query 'length(Entries)' --output text 2>/dev/null || echo '?')"
    ok "prefix list $PL_ID ($ENTRIES entradas)"
else
    bad "prefix list com.amazonaws.global.cloudfront.origin-facing não encontrada em $REGION"
fi

# ---------------------------------------------------------------------------
echo
echo "-- 6. AMI AL2023 arm64 (SSM público)"
AMI_ID="$(aws ssm get-parameter --region "$REGION" \
    --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64 \
    --query 'Parameter.Value' --output text 2>/dev/null || true)"
if [ -n "$AMI_ID" ] && [ "$AMI_ID" != "None" ]; then
    ok "AMI arm64: $AMI_ID"
else
    bad "parâmetro de AMI AL2023 arm64 indisponível em $REGION"
fi

# ---------------------------------------------------------------------------
echo
echo "-- 7. Inventário do que já existe (idempotência)"
BUCKETS="$(aws s3api list-buckets --query 'Buckets[?starts_with(Name, `borbolelala-`)].Name' --output text 2>/dev/null || true)"
[ -n "$BUCKETS" ] && info "buckets: $(printf '%s' "$BUCKETS" | tr '\t' ' ')" || info "buckets: nenhum"
DISTS="$(aws cloudfront list-distributions \
    --query "DistributionList.Items[?Comment=='borbolelala-prod'].Id" --output text 2>/dev/null || true)"
[ -n "$DISTS" ] && info "distribuição CloudFront: $DISTS" || info "distribuição CloudFront: nenhuma"
INSTANCES="$(aws ec2 describe-instances --region "$REGION" \
    --filters Name=tag:Name,Values=borbolelala-api \
    --query 'Reservations[].Instances[].[InstanceId,State.Name]' --output text 2>/dev/null || true)"
[ -n "$INSTANCES" ] && info "EC2: $(printf '%s' "$INSTANCES" | tr '\t\n' '  ')" || info "EC2: nenhuma"
EIPS="$(aws ec2 describe-addresses --region "$REGION" \
    --filters Name=tag:Name,Values=borbolelala-api \
    --query 'Addresses[].PublicIp' --output text 2>/dev/null || true)"
[ -n "$EIPS" ] && info "EIP: $EIPS" || info "EIP: nenhum"

# ---------------------------------------------------------------------------
echo
echo "-- 8. Checklist para seguir"
cat <<'EOF'
  [ ] Plano pago confirmado (AWS Settings > Billing / spend limit revisado)
  [ ] Credenciais do operador com permissão de IAM/EC2/S3/CloudFront/SSM/Budgets
  [ ] Variáveis exportadas no shell:
        AWS_REGION=us-east-2
        ARTIFACT_BUCKET=borbolelala-artifacts-<conta>
        SITE_BUCKET=borbolelala-site-<conta>
        GITHUB_REPO=chrissperb/3P-1-frontend
  [ ] Segredos da app disponíveis localmente (JWT_SECRET, MONGODB_URI,
      SUPER_FRETE_TOKEN, SUPER_FRETE_URL) — nunca em prompt/commit
  [ ] E-mail do dono para o budget (BUDGET_EMAIL)
  [ ] Atlas: allowlist será o EIP/32 (rodar após 30-ec2.sh)

  Ordem dos scripts (20 roda DUAS vezes):
    00-preflight.sh -> 10-iam-oidc.sh -> 20-storage-cdn.sh (buckets/bootstrap)
    -> 40-ssm-params.sh -> 30-ec2.sh -> 20-storage-cdn.sh (distribuição)
    -> 50-budgets.sh
EOF

echo
if [ "$FAIL" -gt 0 ]; then
    echo "RESULTADO: $FAIL bloqueador(es), $WARN aviso(s) — corrija antes de provisionar."
    exit 1
fi
echo "RESULTADO: ok ($WARN aviso(s)) — pode provisionar."
