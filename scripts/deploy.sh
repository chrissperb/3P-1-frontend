#!/usr/bin/env bash
# =============================================================================
# scripts/deploy.sh — deploy da API por SSM SendCommand (T10/T11)
# =============================================================================
# Empacota o backend, sobe o release para o S3 e manda a EC2 aplicar.
# Contrato: o host recebe `deploy.sh <SHA> <ARTIFACT_BUCKET>`, baixa
# s3://<bucket>/releases/<sha>.tgz e extrai em releases/<sha>/ antes de validar.
# O host faz: npm ci --omit=dev -> .env do SSM -> pré-flight :3001 ->
# symlink atômico -> restart -> health :3000 -> auto-revert em falha.
#
# USO
#   AWS_REGION=us-east-2 \
#   ARTIFACT_BUCKET=borbolelala-artifacts-<conta> \
#   INSTANCE_ID=i-0123456789abcdef0 \
#     bash scripts/deploy.sh [SHA]
#
# SHA default = git rev-parse HEAD.
# =============================================================================
set -euo pipefail

REGION="${AWS_REGION:-us-east-2}"
ARTIFACT_BUCKET="${ARTIFACT_BUCKET:-}"
INSTANCE_ID="${INSTANCE_ID:-}"
SHA="${1:-$(git rev-parse HEAD 2>/dev/null || true)}"
SHORT="${SHA:0:12}"
log() { printf '[deploy] %s\n' "$*"; }
die() { printf '[deploy][ERRO] %s\n' "$*" >&2; exit 1; }

[ -n "$SHA" ] || die "SHA vazio e git indisponível"
[ -n "$ARTIFACT_BUCKET" ] || die "defina ARTIFACT_BUCKET"
[ -n "$INSTANCE_ID" ] || die "defina INSTANCE_ID"
aws sts get-caller-identity >/dev/null 2>&1 || die "sem credencial AWS"

if ! git diff --quiet || ! git diff --cached --quiet; then
    log "AVISO: working tree sujo — o release sai do disco, não do commit $SHORT"
fi

TARBALL="$(mktemp -t borbolelala-release-XXXXXX.tgz)"
trap 'rm -f "$TARBALL"' EXIT

log "1/4 empacotando backend ($SHORT)"
tar -czf "$TARBALL" \
    package.json package-lock.json server.js \
    controllers models routes services middlewares \
    || die "tar falhou"
log "    $(du -h "$TARBALL" | cut -f1) — sem frontend, node_modules, .env, .crew"

log "2/4 enviando para s3://$ARTIFACT_BUCKET/releases/$SHA.tgz"
aws s3 cp "$TARBALL" "s3://$ARTIFACT_BUCKET/releases/$SHA.tgz" --only-show-errors

log "3/4 enviando comando para $INSTANCE_ID"
CMD_ID="$(aws ssm send-command --region "$REGION" \
    --document-name AWS-RunShellScript \
    --instance-ids "$INSTANCE_ID" \
    --comment "deploy $SHORT" \
    --timeout-seconds 900 \
    --parameters "commands=[\"/opt/borbolelala/bin/deploy.sh $SHA $ARTIFACT_BUCKET\"]" \
    --query 'Command.CommandId' --output text)"
log "    command-id: $CMD_ID"

log "4/4 aguardando (até 10 min)"
STATUS="Pending"
for _ in $(seq 1 60); do
    STATUS="$(aws ssm get-command-invocation --region "$REGION" \
        --command-id "$CMD_ID" --instance-id "$INSTANCE_ID" \
        --query 'Status' --output text 2>/dev/null || echo Pending)"
    case "$STATUS" in
        Success|Failed|Cancelled|TimedOut) break ;;
        *) sleep 10 ;;
    esac
done

aws ssm get-command-invocation --region "$REGION" \
    --command-id "$CMD_ID" --instance-id "$INSTANCE_ID" \
    --query '[Status,StatusDetails]' --output text 2>/dev/null || true
echo "--- stdout (tail) ---"
aws ssm get-command-invocation --region "$REGION" \
    --command-id "$CMD_ID" --instance-id "$INSTANCE_ID" \
    --query 'StandardOutputContent' --output text 2>/dev/null | tail -n 30 || true
echo "--- stderr (tail) ---"
aws ssm get-command-invocation --region "$REGION" \
    --command-id "$CMD_ID" --instance-id "$INSTANCE_ID" \
    --query 'StandardErrorContent' --output text 2>/dev/null | tail -n 20 || true

[ "$STATUS" = "Success" ] || die "deploy falhou (status=$STATUS). Rollback: bash scripts/rollback.sh"
log "deploy de $SHORT concluído"
