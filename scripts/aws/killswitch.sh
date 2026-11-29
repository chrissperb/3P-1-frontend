#!/usr/bin/env bash
# =============================================================================
# scripts/aws/killswitch.sh — para a EC2 imediatamente (contenção de custo)
# =============================================================================
# USO
#   bash scripts/aws/killswitch.sh            # para a instância
#   bash scripts/aws/killswitch.sh --status   # só mostra o estado
#
# Não apaga nada: para a instância e mantém EIP, disco e releases.
# Religar: aws ec2 start-instances --instance-ids <id>
# =============================================================================
set -euo pipefail
REGION="${AWS_REGION:-us-east-2}"
log() { printf '[killswitch] %s\n' "$*"; }

ID="${INSTANCE_ID:-}"
if [ -z "$ID" ]; then
    ID="$(aws ec2 describe-instances --region "$REGION" \
        --filters Name=tag:Name,Values=borbolelala-api \
                  Name=instance-state-name,Values=pending,running \
        --query 'Reservations[0].Instances[0].InstanceId' --output text)"
fi
[ -n "$ID" ] && [ "$ID" != "None" ] || { echo "instância não encontrada" >&2; exit 1; }

if [ "${1:-}" = "--status" ]; then
    aws ec2 describe-instances --region "$REGION" --instance-ids "$ID" \
        --query 'Reservations[0].Instances[0].[InstanceId,State.Name,PublicIpAddress]' \
        --output table
    exit 0
fi
log "parando $ID"
aws ec2 stop-instances --region "$REGION" --instance-ids "$ID" >/dev/null
aws ec2 wait instance-stopped --region "$REGION" --instance-ids "$ID"
log "parada concluída. Custo de compute zerado (EIP e disco continuam cobrando)."
