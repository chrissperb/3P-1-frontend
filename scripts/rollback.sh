#!/usr/bin/env bash
# =============================================================================
# scripts/rollback.sh — rollback da API por SSM (DoD #10, ≤5 min)
# =============================================================================
# USO
#   AWS_REGION=us-east-2 INSTANCE_ID=i-... bash scripts/rollback.sh [SHA]
#
# Sem SHA: volta para o release imediatamente anterior.
# Com SHA: volta para um release existente em /opt/borbolelala/releases/<sha>.
# Não faz build nem download: troca o symlink e reinicia.
# =============================================================================
set -euo pipefail
REGION="${AWS_REGION:-us-east-2}"
INSTANCE_ID="${INSTANCE_ID:-}"
TARGET="${1:-}"
log() { printf '[rollback] %s\n' "$*"; }
die() { printf '[rollback][ERRO] %s\n' "$*" >&2; exit 1; }

[ -n "$INSTANCE_ID" ] || die "defina INSTANCE_ID"
aws sts get-caller-identity >/dev/null 2>&1 || die "sem credencial AWS"
START="$(date +%s)"

CMD_ID="$(aws ssm send-command --region "$REGION" \
    --document-name AWS-RunShellScript \
    --instance-ids "$INSTANCE_ID" \
    --comment "rollback ${TARGET:-previous}" \
    --timeout-seconds 300 \
    --parameters "commands=[\"/opt/borbolelala/bin/rollback.sh $TARGET\"]" \
    --query 'Command.CommandId' --output text)"
log "command-id: $CMD_ID"

STATUS="Pending"
for _ in $(seq 1 30); do
    STATUS="$(aws ssm get-command-invocation --region "$REGION" \
        --command-id "$CMD_ID" --instance-id "$INSTANCE_ID" \
        --query 'Status' --output text 2>/dev/null || echo Pending)"
    case "$STATUS" in
        Success|Failed|Cancelled|TimedOut) break ;;
        *) sleep 5 ;;
    esac
done

aws ssm get-command-invocation --region "$REGION" \
    --command-id "$CMD_ID" --instance-id "$INSTANCE_ID" \
    --query 'StandardOutputContent' --output text 2>/dev/null | tail -n 20 || true

ELAPSED=$(( $(date +%s) - START ))
[ "$STATUS" = "Success" ] || die "rollback falhou (status=$STATUS) após ${ELAPSED}s"
log "rollback concluído em ${ELAPSED}s"
