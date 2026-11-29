#!/usr/bin/env bash
# =============================================================================
# scripts/aws/20-storage-cdn.sh — S3, bootstrap, OAC, CloudFront (T2/T7)
# =============================================================================
# IDEMPOTENTE e executável DUAS vezes:
#   1ª (antes da EC2): cria buckets, sobe o bootstrap, cria OAC + response
#      headers policy + parâmetro /borbolelala/origin-verify. Sem EIP, para aqui.
#   2ª (depois de 30-ec2.sh): cria a distribuição CloudFront, aplica a bucket
#      policy com SourceArn e espera Deployed.
#
# ORDEM RECOMENDADA
#   10-iam-oidc.sh -> 20-storage-cdn.sh -> 40-ssm-params.sh
#   -> 30-ec2.sh -> 20-storage-cdn.sh -> 50-budgets.sh
#
# CUIDADO DELIBERADO: o SPA fallback mapeia SOMENTE 404 -> /index.html.
# Nunca mapear 403: as rotas bloqueadas respondem 403 e precisam continuar 403.
# Para o S3 devolver 404 (e não 403) em chave ausente, a bucket policy concede
# s3:ListBucket ao CloudFront além de s3:GetObject.
# =============================================================================
set -euo pipefail

REGION="${AWS_REGION:-us-east-2}"
log()  { printf '[20-cdn] %s\n' "$*"; }
warn() { log "AVISO: $*"; }
die()  { printf '[20-cdn][ERRO] %s\n' "$*" >&2; exit 1; }

command -v aws >/dev/null || die "aws CLI não encontrado"
command -v python3 >/dev/null || die "python3 não encontrado (necessário para gerar JSON)"
ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)" || die "sem credencial"
SITE_BUCKET="${SITE_BUCKET:-borbolelala-site-$ACCOUNT_ID}"
ARTIFACT_BUCKET="${ARTIFACT_BUCKET:-borbolelala-artifacts-$ACCOUNT_ID}"
OAC_NAME="borbolelala-oac"
RHP_NAME="borbolelala-security-headers"
OV_PARAM="/borbolelala/origin-verify"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

ensure_bucket() {
    local b="$1"
    if aws s3api head-bucket --bucket "$b" >/dev/null 2>&1; then
        log "bucket existe: $b"
    else
        if [ "$REGION" = "us-east-1" ]; then
            aws s3api create-bucket --bucket "$b" >/dev/null
        else
            aws s3api create-bucket --bucket "$b" \
                --create-bucket-configuration "LocationConstraint=$REGION" >/dev/null
        fi
        log "bucket criado: $b"
    fi
    aws s3api put-public-access-block --bucket "$b" \
        --public-access-block-configuration \
        "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"
    aws s3api put-bucket-versioning --bucket "$b" \
        --versioning-configuration Status=Enabled
    aws s3api put-bucket-encryption --bucket "$b" \
        --server-side-encryption-configuration \
        '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
}

log "1/7 buckets"
ensure_bucket "$SITE_BUCKET"
ensure_bucket "$ARTIFACT_BUCKET"
cat > "$TMP/lifecycle.json" <<'JSON'
{"Rules":[
 {"ID":"expire-releases","Filter":{"Prefix":"releases/"},"Status":"Enabled",
  "Expiration":{"Days":30},"NoncurrentVersionExpiration":{"NoncurrentDays":7}},
 {"ID":"expire-backups","Filter":{"Prefix":"backups/"},"Status":"Enabled",
  "Expiration":{"Days":30}}
]}
JSON
aws s3api put-bucket-lifecycle-configuration --bucket "$ARTIFACT_BUCKET" \
    --lifecycle-configuration "file://$TMP/lifecycle.json"
log "    lifecycle 30d em releases/ e backups/"

log "2/7 bootstrap para o user-data"
BOOTSTRAP="s3://$ARTIFACT_BUCKET/releases/bootstrap"
for pair in \
    "borbolelala-api.service:deploy/systemd/borbolelala-api.service" \
    "borbolelala.conf:deploy/nginx/borbolelala.conf" \
    "origin_verify.map:deploy/nginx/origin_verify.map" \
    "user-data.sh:deploy/ec2/user-data.sh" \
    "agent.json:deploy/cloudwatch/agent.json" \
    "deploy.sh:deploy/bin/deploy.sh" \
    "rollback.sh:deploy/bin/rollback.sh"; do
    src="${pair#*:}"; dst="${pair%%:*}"
    [ -f "$src" ] || die "arquivo ausente: $src"
    aws s3 cp "$src" "$BOOTSTRAP/$dst" --only-show-errors
done
log "    enviado para $BOOTSTRAP/"

log "3/7 OAC"
OAC_ID="$(aws cloudfront list-origin-access-controls \
    --query "OriginAccessControlList.Items[?Name=='$OAC_NAME'].Id" --output text 2>/dev/null || true)"
if [ -z "$OAC_ID" ] || [ "$OAC_ID" = "None" ]; then
    cat > "$TMP/oac.json" <<JSON
{"Name":"$OAC_NAME","Description":"OAC do site estatico Borbolêlalá",
 "SigningProtocol":"sigv4","SigningBehavior":"always",
 "OriginAccessControlOriginType":"s3"}
JSON
    OAC_ID="$(aws cloudfront create-origin-access-control \
        --origin-access-control-config "file://$TMP/oac.json" \
        --query 'OriginAccessControl.Id' --output text)"
    log "    criado: $OAC_ID"
else
    log "    existe: $OAC_ID"
fi

# SEM CorsConfig: o CloudFront não deve emitir Access-Control-Allow-Origin.
# O site é same-origin (/api/* no mesmo domínio) e o nginx remove qualquer
# CORS vindo da aplicação. RHP com CorsConfig:* reintroduziria o header (R4).
log "4/7 response headers policy"
RHP_ID="$(aws cloudfront list-response-headers-policies \
    --query "ResponseHeadersPolicyList.Items[?ResponseHeadersPolicy.ResponseHeadersPolicyConfig.Name=='$RHP_NAME'].ResponseHeadersPolicy.Id" \
    --output text 2>/dev/null || true)"
if [ -z "$RHP_ID" ] || [ "$RHP_ID" = "None" ]; then
    cat > "$TMP/rhp.json" <<JSON
{"Name":"$RHP_NAME","Comment":"HSTS + nosniff + frame deny",
 "SecurityHeadersConfig":{
   "StrictTransportSecurity":{"Override":true,"AccessControlMaxAgeSec":31536000,"IncludeSubdomains":false,"Preload":false},
   "ContentTypeOptions":{"Override":true},
   "FrameOptions":{"Override":true,"FrameOption":"DENY"},
   "ReferrerPolicy":{"Override":true,"ReferrerPolicy":"strict-origin-when-cross-origin"}}}
JSON
    RHP_ID="$(aws cloudfront create-response-headers-policy \
        --response-headers-policy-config "file://$TMP/rhp.json" \
        --query 'ResponseHeadersPolicy.Id' --output text)"
    log "    criada: $RHP_ID"
else
    log "    existe: $RHP_ID"
fi

log "5/7 origin verify (SSM SecureString)"
if aws ssm get-parameter --region "$REGION" --name "$OV_PARAM" >/dev/null 2>&1; then
    log "    parâmetro existe (valor não impresso)"
else
    OV_VALUE="$(python3 -c 'import secrets;print(secrets.token_hex(24))')"
    aws ssm put-parameter --region "$REGION" --name "$OV_PARAM" \
        --type SecureString --value "$OV_VALUE" >/dev/null
    log "    criado $OV_PARAM (valor não impresso)"
fi
OV_VALUE="$(aws ssm get-parameter --region "$REGION" --name "$OV_PARAM" \
    --with-decryption --query 'Parameter.Value' --output text)"

log "6/7 distribuição CloudFront"
DIST_ID="$(aws cloudfront list-distributions \
    --query "DistributionList.Items[?Comment=='borbolelala-prod'].Id" --output text 2>/dev/null || true)"
if [ -n "$DIST_ID" ] && [ "$DIST_ID" != "None" ]; then
    log "    já existe: $DIST_ID"
else
    EIP="$(aws ec2 describe-addresses --region "$REGION" \
        --filters Name=tag:Name,Values=borbolelala-api \
        --query 'Addresses[0].PublicIp' --output text 2>/dev/null || true)"
    if [ -z "$EIP" ] || [ "$EIP" = "None" ]; then
        log "    sem EIP ainda — rode 30-ec2.sh e execute este script de novo."
        log "    buckets/bootstrap/OAC/policy/OV prontos."
        exit 0
    fi
    # A origem do CloudFront precisa de um DNS que resolva. O DNS público
    # ec2-*.compute.amazonaws.com só existe com dns-hostnames habilitado na VPC;
    # habilitamos (idempotente) e, se o nome ainda não estiver disponível,
    # usamos o fallback documentado <ip-com-hifens>.sslip.io.
    EIP_INSTANCE="$(aws ec2 describe-addresses --region "$REGION" \
        --filters Name=tag:Name,Values=borbolelala-api \
        --query 'Addresses[0].InstanceId' --output text 2>/dev/null || true)"
    VPC_ID=""
    if [ -n "$EIP_INSTANCE" ] && [ "$EIP_INSTANCE" != "None" ]; then
        VPC_ID="$(aws ec2 describe-instances --region "$REGION" \
            --instance-ids "$EIP_INSTANCE" \
            --query 'Reservations[0].Instances[0].VpcId' --output text 2>/dev/null || true)"
    fi
    if [ -n "$VPC_ID" ] && [ "$VPC_ID" != "None" ]; then
        if aws ec2 modify-vpc-attribute --region "$REGION" \
                --vpc-id "$VPC_ID" --enable-dns-hostnames >/dev/null 2>&1; then
            log "    dns-hostnames habilitado na VPC $VPC_ID"
        else
            warn "não foi possível habilitar dns-hostnames na VPC $VPC_ID"
        fi
    else
        warn "VPC da instância não identificada (EIP=$EIP) — dns-hostnames não verificado"
    fi

    EC2_DOMAIN=""
    if [ -n "$EIP_INSTANCE" ] && [ "$EIP_INSTANCE" != "None" ]; then
        EC2_DOMAIN="$(aws ec2 describe-instances --region "$REGION" \
            --instance-ids "$EIP_INSTANCE" \
            --query 'Reservations[0].Instances[0].PublicDnsName' --output text 2>/dev/null || true)"
    fi
    if [ -n "$EC2_DOMAIN" ] && [ "$EC2_DOMAIN" != "None" ]; then
        log "    origem via DNS público da EC2: $EC2_DOMAIN"
    else
        EC2_DOMAIN="$(printf '%s' "$EIP" | tr '.' '-').sslip.io"
        warn "DNS público da EC2 indisponível; usando fallback sslip.io: $EC2_DOMAIN"
    fi
    S3_DOMAIN="$SITE_BUCKET.s3.$REGION.amazonaws.com"
    export S3_DOMAIN EC2_DOMAIN OAC_ID OV_VALUE RHP_ID
    python3 - "$TMP/dist.json" <<'PY'
import json, os, sys
cfg = {
 "CallerReference": "borbolelala-prod-v1",
 "Comment": "borbolelala-prod",
 "Enabled": True,
 "DefaultRootObject": "index.html",
 "HttpVersion": "http2and3",
 "IsIPV6Enabled": True,
 "PriceClass": "PriceClass_All",
 "Restrictions": {"GeoRestriction": {"RestrictionType": "none", "Quantity": 0}},
 "ViewerCertificate": {"CloudFrontDefaultCertificate": True, "MinimumProtocolVersion": "TLSv1.2_2021"},
 "Origins": {"Quantity": 2, "Items": [
   {"Id": "s3-site", "DomainName": os.environ["S3_DOMAIN"], "OriginPath": "",
    "CustomHeaders": {"Quantity": 0},
    "S3OriginConfig": {"OriginAccessIdentity": ""},
    "OriginAccessControlId": os.environ["OAC_ID"],
    "ConnectionAttempts": 3, "ConnectionTimeout": 10,
    "OriginShield": {"Enabled": False}},
   {"Id": "ec2-api", "DomainName": os.environ["EC2_DOMAIN"], "OriginPath": "",
    "CustomHeaders": {"Quantity": 1, "Items": [
      {"HeaderName": "X-Origin-Verify", "HeaderValue": os.environ["OV_VALUE"]}]},
    "CustomOriginConfig": {"HTTPPort": 80, "HTTPSPort": 443,
      "OriginProtocolPolicy": "http-only",
      "OriginSslProtocols": {"Quantity": 1, "Items": ["TLSv1.2"]},
      "OriginReadTimeout": 60, "OriginKeepaliveTimeout": 5},
    "ConnectionAttempts": 3, "ConnectionTimeout": 10}
 ]},
 "DefaultCacheBehavior": {
   "TargetOriginId": "s3-site",
   "ViewerProtocolPolicy": "redirect-to-https",
   "AllowedMethods": {"Quantity": 2, "Items": ["GET", "HEAD"],
                      "CachedMethods": {"Quantity": 2, "Items": ["GET", "HEAD"]}},
   "Compress": True,
   "CachePolicyId": "658327ea-f89d-4fab-a63d-7e88639e58f6",
   "ResponseHeadersPolicyId": os.environ["RHP_ID"],
   "FunctionAssociations": {"Quantity": 0},
   "LambdaFunctionAssociations": {"Quantity": 0},
   "FieldLevelEncryptionId": ""},
 "CacheBehaviors": {"Quantity": 1, "Items": [{
   "PathPattern": "/api/*",
   "TargetOriginId": "ec2-api",
   "ViewerProtocolPolicy": "redirect-to-https",
   "AllowedMethods": {"Quantity": 7,
     "Items": ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"],
     "CachedMethods": {"Quantity": 2, "Items": ["GET", "HEAD"]}},
   "Compress": False,
   "CachePolicyId": "4135ea2d-6df8-44a3-9df3-4b5a84be39ad",
   "OriginRequestPolicyId": "b689b0a8-53d0-40ab-baf2-68738e2966ac",
   "ResponseHeadersPolicyId": os.environ["RHP_ID"],
   "SmoothStreaming": False,
   "FieldLevelEncryptionId": "",
   "FunctionAssociations": {"Quantity": 0},
   "LambdaFunctionAssociations": {"Quantity": 0}}]},
 "CustomErrorResponses": {"Quantity": 1, "Items": [{
   "ErrorCode": 404, "ResponsePagePath": "/index.html",
   "ResponseCode": "200", "ErrorCachingMinTTL": 0}]}
}
json.dump(cfg, open(sys.argv[1], "w"), indent=1)
PY
    if DIST_ID="$(aws cloudfront create-distribution \
            --distribution-config "file://$TMP/dist.json" \
            --query 'Distribution.Id' --output text 2>"$TMP/create.err")"; then
        log "    criada: $DIST_ID"
    elif grep -q 'DistributionAlreadyExists' "$TMP/create.err"; then
        # CallerReference é fixo: uma execução anterior já criou a distribuição.
        # Recupera o ID pelo Comment em vez de abortar.
        DIST_ID="$(aws cloudfront list-distributions \
            --query "DistributionList.Items[?Comment=='borbolelala-prod'].Id" --output text 2>/dev/null || true)"
        if [ -z "$DIST_ID" ] || [ "$DIST_ID" = "None" ]; then
            cat "$TMP/create.err" >&2
            die "DistributionAlreadyExists, mas nenhuma distribuição com Comment=borbolelala-prod foi encontrada"
        fi
        log "    já existia (CallerReference fixo): $DIST_ID"
    else
        cat "$TMP/create.err" >&2
        die "create-distribution falhou"
    fi
    aws cloudfront wait distribution-deployed --id "$DIST_ID" \
        || warn "wait distribution-deployed não concluiu; seguindo"
fi

log "7/7 bucket policy (OAC + ListBucket para 404 correto)"
DIST_ARN="arn:aws:cloudfront::$ACCOUNT_ID:distribution/$DIST_ID"
python3 - "$TMP/bucket-policy.json" "$SITE_BUCKET" "$DIST_ARN" <<'PY'
import json, sys
out, bucket, arn = sys.argv[1], sys.argv[2], sys.argv[3]
policy = {"Version": "2012-10-17", "Statement": [
 {"Sid": "AllowCloudFrontOAC", "Effect": "Allow",
  "Principal": {"Service": "cloudfront.amazonaws.com"},
  "Action": "s3:GetObject",
  "Resource": f"arn:aws:s3:::{bucket}/*",
  "Condition": {"StringEquals": {"AWS:SourceArn": arn}}},
 {"Sid": "AllowListBucketFor404", "Effect": "Allow",
  "Principal": {"Service": "cloudfront.amazonaws.com"},
  "Action": "s3:ListBucket",
  "Resource": f"arn:aws:s3:::{bucket}",
  "Condition": {"StringEquals": {"AWS:SourceArn": arn}}}]}
json.dump(policy, open(out, "w"))
PY
aws s3api put-bucket-policy --bucket "$SITE_BUCKET" \
    --policy "file://$TMP/bucket-policy.json"

DOMAIN="$(aws cloudfront get-distribution --id "$DIST_ID" \
    --query 'Distribution.DomainName' --output text)"
# CF_DOMAIN é o domínio PURO (sem https://): runbook e pipeline prefixam.
# API_URL é a URL completa, já com /api.
cat <<EOF

  SITE_BUCKET      = $SITE_BUCKET
  ARTIFACT_BUCKET  = $ARTIFACT_BUCKET
  CF_DIST_ID       = $DIST_ID
  CF_DOMAIN        = $DOMAIN
  API_URL          = https://$DOMAIN/api
  OAC_ID           = $OAC_ID

  Próximo: GitHub Variables + primeiro deploy.
EOF
