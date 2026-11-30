#!/usr/bin/env bash
# =============================================================================
# scripts/aws/50-budgets.sh — orçamento, alertas e kill switch (T14)
# =============================================================================
# Cria/atualiza, de forma IDEMPOTENTE (rodar N vezes não aborta nem duplica):
#   - budget mensal de US$ 80
#   - alertas por e-mail (ABSOLUTE_VALUE) em US$ 20 e US$ 60
#   - Budget Action em US$ 80: RUN_SSM_DOCUMENTS / STOP_EC2_INSTANCES
#     (se a API recusar, o budget fica e o kill switch manual é o fallback)
#
# RACIONAL DOS LIMITES — spec D-001: budget_usd {alert: 20, cap: 60, kill_switch: 80}
#   US$ 20 -> alerta: gasto acima do previsto (~13-17/mês), revisar
#   US$ 60 -> teto operacional combinado: não provisionar mais sem revisar
#   US$ 80 -> kill switch: a ação automática para a EC2
#   Thresholds em ABSOLUTE_VALUE, não %: com limit 80, "20/60/80%" daria
#   US$ 16/48/64 — números que ninguém combinou.
#
# USO
#   AWS_REGION=us-east-2 BUDGET_EMAIL=dono@exemplo.com \
#     INSTANCE_ID=i-0123456789abcdef0 bash scripts/aws/50-budgets.sh
# =============================================================================
set -euo pipefail

REGION="${AWS_REGION:-us-east-2}"
BUDGET_NAME="borbolelala-monthly"
BUDGET_LIMIT="${BUDGET_LIMIT:-80}"
BUDGET_EMAIL="${BUDGET_EMAIL:-}"
INSTANCE_ID="${INSTANCE_ID:-}"
log()  { printf '[50-budget] %s\n' "$*"; }
warn() { printf '[50-budget][aviso] %s\n' "$*" >&2; }
die()  { printf '[50-budget][ERRO] %s\n' "$*" >&2; exit 1; }

[ -n "$BUDGET_EMAIL" ] || die "defina BUDGET_EMAIL"
command -v aws >/dev/null || die "aws CLI não encontrado"
ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)" || die "sem credencial"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
SUBS="[{\"SubscriptionType\":\"EMAIL\",\"Address\":\"$BUDGET_EMAIL\"}]"

cat > "$TMP/budget.json" <<JSON
{"BudgetName":"$BUDGET_NAME","BudgetLimit":{"Amount":"$BUDGET_LIMIT","Unit":"USD"},
 "TimeUnit":"MONTHLY","BudgetType":"COST","CostFilters":{},
 "CostTypes":{"IncludeTax":true,"IncludeSubscription":true,"UseBlended":false,
   "IncludeRefund":false,"IncludeCredit":false,"IncludeUpfront":true,
   "IncludeRecurring":true,"IncludeOtherSubscription":true,"IncludeSupport":true,
   "IncludeDiscount":true,"UseAmortized":false}}
JSON

log "1/3 budget $BUDGET_NAME (US\$ $BUDGET_LIMIT)"
if aws budgets describe-budget --account-id "$ACCOUNT_ID" --budget-name "$BUDGET_NAME" >/dev/null 2>&1; then
    aws budgets update-budget --account-id "$ACCOUNT_ID" --new-budget "file://$TMP/budget.json"
    log "    atualizado"
else
    aws budgets create-budget --account-id "$ACCOUNT_ID" \
        --budget "file://$TMP/budget.json" >/dev/null
    log "    criado"
fi

log "2/3 alertas ABSOLUTE_VALUE em US\$ 20 e US\$ 60"
# O corpo de --notification é FLAT: NotificationType, ComparisonOperator,
# Threshold, ThresholdType e NotificationState no TOPO. Subscribers vai SÓ em
# --subscribers — JSON aninhado em {"Notification":{...}} e/ou Subscribers
# duplicado no corpo é recusado pela API (ValidationException).
for amount in 20 60; do
    cat > "$TMP/notif.json" <<JSON
{"NotificationType":"ACTUAL",
 "ComparisonOperator":"GREATER_THAN",
 "Threshold":$amount,
 "ThresholdType":"ABSOLUTE_VALUE",
 "NotificationState":"ALARM"}
JSON
    # Idempotência: DuplicateRecordException significa que o alerta já existe
    # com esse threshold — não é falha. Qualquer outro erro aborta.
    if aws budgets create-notification --account-id "$ACCOUNT_ID" \
            --budget-name "$BUDGET_NAME" \
            --notification "file://$TMP/notif.json" \
            --subscribers "$SUBS" >/dev/null 2>"$TMP/notif.err"; then
        log "    alerta US\$ $amount criado"
    elif grep -qE 'DuplicateRecordException|already exists' "$TMP/notif.err"; then
        log "    alerta US\$ $amount já existe (idempotente)"
    else
        printf '[50-budget][ERRO] alerta US$ %s recusado pela API:\n' "$amount" >&2
        cat "$TMP/notif.err" >&2
        exit 1
    fi
done

log "3/3 kill switch em US\$ 80"
if [ -z "$INSTANCE_ID" ]; then
    warn "INSTANCE_ID vazio — ação automática não criada; use scripts/aws/killswitch.sh"
else
    ROLE="borbolelala-budget-action-role"
    cat > "$TMP/trust.json" <<'JSON'
{"Version":"2012-10-17","Statement":[{"Effect":"Allow",
 "Principal":{"Service":["budgets.amazonaws.com",
 "actions.budgets.amazonaws.com"]},"Action":"sts:AssumeRole"}]}
JSON
    if ! aws iam get-role --role-name "$ROLE" >/dev/null 2>&1; then
        aws iam create-role --role-name "$ROLE" \
            --assume-role-policy-document "file://$TMP/trust.json" >/dev/null
    fi
    # A API de Budget Action exige os DOIS principals no trust, mesmo quando
    # a role já existe (create-notification sozinho não basta).
    aws iam update-assume-role-policy --role-name "$ROLE" \
        --policy-document "file://$TMP/trust.json" >/dev/null
    # A ação RUN_SSM_DOCUMENTS/STOP_EC2_INSTANCES executa o automation
    # AWS-StopEC2Instance COM ESTA role. Sem ec2:StopInstances (e
    # ec2:DescribeInstances) a ação falha no gatilho de US$ 80.
    cat > "$TMP/perm.json" <<JSON
{"Version":"2012-10-17","Statement":[
 {"Sid":"StartStopAutomation","Effect":"Allow",
  "Action":"ssm:StartAutomationExecution",
  "Resource":"arn:aws:ssm:$REGION:$ACCOUNT_ID:automation-definition/AWS-StopEC2Instance:*"},
 {"Sid":"StopInstance","Effect":"Allow",
  "Action":["ec2:DescribeInstances","ec2:StopInstances"],
  "Resource":"*"}]}
JSON
    aws iam put-role-policy --role-name "$ROLE" \
        --policy-name "stop-ec2" --policy-document "file://$TMP/perm.json"
    ROLE_ARN="arn:aws:iam::$ACCOUNT_ID:role/$ROLE"

    cat > "$TMP/action.json" <<JSON
{"SsmActionDefinition":{"ActionSubType":"STOP_EC2_INSTANCES",
 "Region":"$REGION","InstanceIds":["$INSTANCE_ID"]}}
JSON
    # Idempotência: consulta a ação antes de criar. Se existir, atualiza pelo
    # ActionId (2ª execução não aborta nem duplica).
    ACTION_ID="$(aws budgets describe-budget-actions-for-budget \
        --account-id "$ACCOUNT_ID" --budget-name "$BUDGET_NAME" \
        --query 'Actions[?ActionType==`RUN_SSM_DOCUMENTS`].ActionId | [0]' \
        --output text 2>/dev/null || true)"
    ACTION_ARGS=(
        --account-id "$ACCOUNT_ID" --budget-name "$BUDGET_NAME"
        --notification-type ACTUAL
        --action-threshold "ActionThresholdType=ABSOLUTE_VALUE,ActionThresholdValue=80"
        --definition "file://$TMP/action.json"
        --execution-role-arn "$ROLE_ARN" --approval-model AUTOMATIC
        --subscribers "$SUBS"
    )
    if [ -n "$ACTION_ID" ] && [ "$ACTION_ID" != "None" ]; then
        if aws budgets update-budget-action "${ACTION_ARGS[@]}" \
                --action-id "$ACTION_ID" >/dev/null 2>"$TMP/action.err"; then
            log "    ação STOP_EC2_INSTANCES atualizada ($ACTION_ID)"
        else
            warn "update-budget-action recusado — use scripts/aws/killswitch.sh"
            cat "$TMP/action.err" >&2
        fi
    else
        if aws budgets create-budget-action "${ACTION_ARGS[@]}" \
                --action-type RUN_SSM_DOCUMENTS >/dev/null 2>"$TMP/action.err"; then
            log "    ação STOP_EC2_INSTANCES criada"
        else
            warn "ação automática recusada pela API — use scripts/aws/killswitch.sh"
            cat "$TMP/action.err" >&2
        fi
    fi
fi

cat <<EOF

  budget          = $BUDGET_NAME (US\$ $BUDGET_LIMIT/mês)
  alertas         = US\$ 20 e US\$ 60 (ABSOLUTE_VALUE) -> $BUDGET_EMAIL
  kill switch     = ação em US\$ 80 + bash scripts/aws/killswitch.sh (manual, 1 comando)
  teardown        = docs/runbook-deploy.md §teardown
EOF
