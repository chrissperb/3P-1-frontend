#!/usr/bin/env bash
# =============================================================================
# scripts/aws/30-ec2.sh — SG, EC2, EIP (T5)
# =============================================================================
# Pré-requisitos: 10-iam-oidc.sh (instance profile) e 20-storage-cdn.sh
# (bootstrap no S3 + parâmetro /borbolelala/origin-verify).
#
# Cria, idempotente:
#   - SG `borbolelala-api-sg`: ingress 80 SOMENTE do prefix list do CloudFront
#     (tenta com.amazonaws.global.cloudfront.origin-facing e, se não resolver,
#     com.amazonaws.us-east-2.cloudfront.origin-facing); sem porta 22;
#     egress padrão (all) — necessário para Atlas 27017, S3/SSM/npm 443 e DNS 53
#   - EC2 t4g.micro AL2023 arm64, sem key pair, IMDSv2 obrigatório,
#     gp3 8 GB cifrado, CpuCredits=standard (sem cobrança de surplus)
#   - EIP com tag Name=borbolelala-api (IP fixo para o allowlist /32 do Atlas)
#
# USO
#   AWS_REGION=us-east-2 ARTIFACT_BUCKET=borbolelala-artifacts-<conta> \
#     bash scripts/aws/30-ec2.sh
# =============================================================================
set -euo pipefail

REGION="${AWS_REGION:-us-east-2}"
log()  { printf '[30-ec2] %s\n' "$*"; }
die()  { printf '[30-ec2][ERRO] %s\n' "$*" >&2; exit 1; }

command -v aws >/dev/null || die "aws CLI não encontrado"
ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)" || die "sem credencial"
ARTIFACT_BUCKET="${ARTIFACT_BUCKET:-borbolelala-artifacts-$ACCOUNT_ID}"
INSTANCE_PROFILE="borbolelala-api-profile"
SG_NAME="borbolelala-api-sg"
INSTANCE_NAME="borbolelala-api"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# --- gates estáticos (antes de qualquer chamada mutante) --------------------
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
bash "$ROOT_DIR/scripts/aws/05-static-check.sh" || die "gate estático falhou"

# --- pré-requisitos ---------------------------------------------------------
aws s3api head-bucket --bucket "$ARTIFACT_BUCKET" >/dev/null 2>&1 \
    || die "bucket $ARTIFACT_BUCKET não existe — rode 20-storage-cdn.sh primeiro"
aws ssm get-parameter --region "$REGION" --name /borbolelala/origin-verify >/dev/null 2>&1 \
    || die "parâmetro /borbolelala/origin-verify ausente — rode 20-storage-cdn.sh primeiro"
aws iam get-instance-profile --instance-profile-name "$INSTANCE_PROFILE" >/dev/null 2>&1 \
    || die "instance profile $INSTANCE_PROFILE ausente — rode 10-iam-oidc.sh primeiro"

# --- rede -------------------------------------------------------------------
VPC_ID="$(aws ec2 describe-vpcs --region "$REGION" \
    --filters Name=is-default,Values=true \
    --query 'Vpcs[0].VpcId' --output text 2>/dev/null || true)"
[ -n "$VPC_ID" ] && [ "$VPC_ID" != "None" ] \
    || die "VPC default não encontrada em $REGION — crie uma VPC default ou ajuste o script"
SUBNET_ID="$(aws ec2 describe-subnets --region "$REGION" \
    --filters "Name=vpc-id,Values=$VPC_ID" Name=default-for-az,Values=true \
    --query 'Subnets[0].SubnetId' --output text)"
[ -n "$SUBNET_ID" ] && [ "$SUBNET_ID" != "None" ] \
    || die "subnet default não encontrada na VPC $VPC_ID"
log "VPC $VPC_ID / subnet $SUBNET_ID"

# --- SG ---------------------------------------------------------------------
SG_ID="$(aws ec2 describe-security-groups --region "$REGION" \
    --filters "Name=group-name,Values=$SG_NAME" "Name=vpc-id,Values=$VPC_ID" \
    --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null || true)"
if [ -z "$SG_ID" ] || [ "$SG_ID" = "None" ]; then
    SG_ID="$(aws ec2 create-security-group --region "$REGION" \
        --group-name "$SG_NAME" --vpc-id "$VPC_ID" \
        --description "API Borbolelala - ingress somente CloudFront" \
        --query GroupId --output text)"
    log "SG criado: $SG_ID"
else
    log "SG existe: $SG_ID"
fi

# O nome global pode não resolver em algumas regiões; tenta o regional antes de abortar.
PL_ID=""
for PL_NAME in \
    com.amazonaws.global.cloudfront.origin-facing \
    com.amazonaws.us-east-2.cloudfront.origin-facing; do
    PL_ID="$(aws ec2 describe-managed-prefix-lists --region "$REGION" \
        --filters "Name=prefix-list-name,Values=$PL_NAME" \
        --query 'PrefixLists[0].PrefixListId' --output text 2>/dev/null || true)"
    if [ -n "$PL_ID" ] && [ "$PL_ID" != "None" ]; then
        log "prefix list CloudFront: $PL_NAME -> $PL_ID"
        break
    fi
    PL_ID=""
done
[ -n "$PL_ID" ] || die "prefix list do CloudFront não encontrada em $REGION. Confira: (1) aws ec2 describe-managed-prefix-lists --region $REGION --query \"PrefixLists[?contains(PrefixListName,'cloudfront')].PrefixListName\"; (2) se o nome é com.amazonaws.global.cloudfront.origin-facing ou com.amazonaws.<região>.cloudfront.origin-facing; (3) se a credencial tem ec2:DescribeManagedPrefixLists. Nenhum ID é inventado."

if ! aws ec2 describe-security-group-rules --region "$REGION" \
        --filters "Name=group-id,Values=$SG_ID" \
        --query "SecurityGroupRules[?IsEgress==\`false\` && PrefixListId=='$PL_ID' && FromPort==\`80\`].SecurityGroupRuleId" \
        --output text 2>/dev/null | grep -q .; then
    aws ec2 authorize-security-group-ingress --region "$REGION" --group-id "$SG_ID" \
        --ip-permissions "IpProtocol=tcp,FromPort=80,ToPort=80,PrefixListIds=[{PrefixListId=$PL_ID,Description=CloudFront-origin-facing}]" >/dev/null
    log "ingress 80 liberado SOMENTE para $PL_ID"
fi
if ! aws ec2 describe-security-group-rules --region "$REGION" \
        --filters "Name=group-id,Values=$SG_ID" \
        --query "SecurityGroupRules[?IsEgress==\`false\` && FromPort==\`22\`].SecurityGroupRuleId" \
        --output text 2>/dev/null | grep -q .; then
    log "porta 22 fechada (acesso só por SSM Session Manager)"
fi
aws ec2 revoke-security-group-ingress --region "$REGION" --group-id "$SG_ID" \
    --ip-permissions 'IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges=[{CidrIp=0.0.0.0/0}]' >/dev/null 2>&1 || true

# --- AMI + user-data --------------------------------------------------------
AMI_ID="$(aws ssm get-parameter --region "$REGION" \
    --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64 \
    --query 'Parameter.Value' --output text)"
log "AMI arm64: $AMI_ID"

[ -f deploy/ec2/user-data.sh ] || die "deploy/ec2/user-data.sh ausente"
sed -e "s|__ARTIFACT_BUCKET__|$ARTIFACT_BUCKET|g" \
    -e "s|__AWS_REGION__|$REGION|g" \
    deploy/ec2/user-data.sh > "$TMP/user-data.sh"
bash -n "$TMP/user-data.sh" || die "user-data renderizado com erro de sintaxe"

# --- instância --------------------------------------------------------------
INSTANCE_ID="$(aws ec2 describe-instances --region "$REGION" \
    --filters "Name=tag:Name,Values=$INSTANCE_NAME" \
              "Name=instance-state-name,Values=pending,running,stopping,stopped" \
    --query 'Reservations[0].Instances[0].InstanceId' --output text 2>/dev/null || true)"

if [ -z "$INSTANCE_ID" ] || [ "$INSTANCE_ID" = "None" ]; then
    INSTANCE_ID="$(aws ec2 run-instances --region "$REGION" \
        --count 1 \
        --image-id "$AMI_ID" \
        --instance-type t4g.micro \
        --credit-specification CpuCredits=standard \
        --iam-instance-profile "Name=$INSTANCE_PROFILE" \
        --security-group-ids "$SG_ID" \
        --subnet-id "$SUBNET_ID" \
        --metadata-options "HttpTokens=required,HttpEndpoint=enabled,HttpPutResponseHopLimit=2" \
        --block-device-mappings '[{"DeviceName":"/dev/xvda","Ebs":{"VolumeSize":8,"VolumeType":"gp3","Encrypted":true,"DeleteOnTermination":true}}]' \
        --user-data "file://$TMP/user-data.sh" \
        --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$INSTANCE_NAME},{Key=Project,Value=unyleya-ppe-iv-final}]" \
        --query 'Instances[0].InstanceId' --output text)"
    log "instância criada: $INSTANCE_ID (aguardando running)"
    aws ec2 wait instance-running --region "$REGION" --instance-ids "$INSTANCE_ID"
else
    log "instância existente: $INSTANCE_ID (não recriada)"
fi

# --- EIP --------------------------------------------------------------------
EIP_ALLOC="$(aws ec2 describe-addresses --region "$REGION" \
    --filters "Name=tag:Name,Values=$INSTANCE_NAME" \
    --query 'Addresses[0].AllocationId' --output text 2>/dev/null || true)"
if [ -z "$EIP_ALLOC" ] || [ "$EIP_ALLOC" = "None" ]; then
    EIP_ALLOC="$(aws ec2 allocate-address --region "$REGION" --domain vpc \
        --tag-specifications "ResourceType=elastic-ip,Tags=[{Key=Name,Value=$INSTANCE_NAME},{Key=Project,Value=unyleya-ppe-iv-final}]" \
        --query AllocationId --output text)"
    log "EIP alocado: $EIP_ALLOC"
else
    log "EIP existente: $EIP_ALLOC"
fi

CURRENT_ASSOC="$(aws ec2 describe-addresses --region "$REGION" \
    --allocation-ids "$EIP_ALLOC" \
    --query 'Addresses[0].InstanceId' --output text 2>/dev/null || true)"
if [ "$CURRENT_ASSOC" != "$INSTANCE_ID" ]; then
    aws ec2 associate-address --region "$REGION" \
        --allocation-id "$EIP_ALLOC" --instance-id "$INSTANCE_ID" >/dev/null
    log "EIP associado à instância"
fi
EIP="$(aws ec2 describe-addresses --region "$REGION" --allocation-ids "$EIP_ALLOC" \
    --query 'Addresses[0].PublicIp' --output text)"

# --- SSM online (aviso, não bloqueia) ---------------------------------------
log "aguardando SSM ficar Online (até ~3 min)"
for _ in $(seq 1 18); do
    PING="$(aws ssm describe-instance-information --region "$REGION" \
        --filters "Key=InstanceIds,Values=$INSTANCE_ID" \
        --query 'InstanceInformationList[0].PingStatus' --output text 2>/dev/null || true)"
    [ "$PING" = "Online" ] && break
    sleep 10
done
[ "${PING:-}" = "Online" ] && log "SSM: Online" || log "SSM ainda não Online — verifique o user-data em /var/log/borbolelala-user-data.log via Session Manager"

EC2_DOMAIN="ec2-$(printf '%s' "$EIP" | tr '.' '-').$REGION.compute.amazonaws.com"
cat <<EOF

  INSTANCE_ID      = $INSTANCE_ID
  EIP              = $EIP
  EC2_ORIGIN_DOMAIN= $EC2_DOMAIN
  SG_ID            = $SG_ID

  ATLAS: adicione $EIP/32 no allowlist (IP Access List) do cluster.
  PRÓXIMO: rode 20-storage-cdn.sh de novo para criar a distribuição CloudFront.
EOF
