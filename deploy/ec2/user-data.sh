#!/bin/bash
# =============================================================================
# deploy/ec2/user-data.sh — bootstrap idempotente da EC2 (Amazon Linux 2023 arm64)
# =============================================================================
# Executado pelo cloud-init no primeiro boot e reexecutável via SSM.
#
# REAPLICAR nginx/unit/bin SEM recriar a EC2 (R11) — comando exato:
#   aws ssm send-command --region us-east-2 \
#     --document-name AWS-RunShellScript \
#     --instance-ids <INSTANCE_ID> \
#     --comment "reapply nginx/user-data" \
#     --parameters commands='["aws s3 cp s3://<ARTIFACT_BUCKET>/releases/bootstrap/user-data.sh /tmp/user-data.sh --region us-east-2 --only-show-errors && bash /tmp/user-data.sh --reapply"]'
#
# O modo --reapply é idempotente: reinstala unit/nginx/map/bin a partir do S3
# e NÃO toca em /opt/borbolelala/releases, no symlink current nem na API.
# Sem argumento o comportamento é o do primeiro boot (bootstrap).
#
# O QUE FAZ (idempotente, sem segredo em claro no user-data):
#   1. instala nginx, Node 20, toolchain de build do bcrypt, git, tar
#   2. cria o usuário de sistema `borbolelala` e /opt/borbolelala/{releases,bin}
#   3. instala a unit systemd (deploy/systemd/borbolelala-api.service)
#   4. instala a borda nginx (deploy/nginx/borbolelala.conf) + gera
#      /etc/nginx/conf.d/origin_verify.map a partir do SSM
#   5. instala o CloudWatch agent se o config existir
#   6. habilita nginx + unit; só inicia a API se já existir um release
#
# DE ONDE VÊM OS ARQUIVOS
#   - execução manual a partir do repo: usa deploy/... local
#   - boot da EC2 (sem repo): baixa de s3://$ARTIFACT_BUCKET/releases/bootstrap/
#     usando o instance profile (sem chave estática)
#
# SEGREDOS
#   Nenhum segredo é embutido aqui. O único valor sensível lido é o
#   X-Origin-Verify do SSM SecureString /borbolelala/origin-verify, que é escrito
#   direto no map do nginx (0640 root:root) e nunca ecoado.
#
# VARIÁVEIS (injetadas por scripts/aws/30-ec2.sh via sed nos placeholders)
#   ARTIFACT_BUCKET  bucket de artefatos
#   AWS_REGION       região (us-east-2)
#   SSM_PREFIX       prefixo dos parâmetros da app (default /borbolelala/prod)
#   ORIGIN_VERIFY_PARAM  nome do SecureString do header (default /borbolelala/origin-verify)
# =============================================================================
set -euo pipefail

ARTIFACT_BUCKET="${ARTIFACT_BUCKET:-__ARTIFACT_BUCKET__}"
AWS_REGION="${AWS_REGION:-__AWS_REGION__}"
SSM_PREFIX="${SSM_PREFIX:-/borbolelala/prod}"
ORIGIN_VERIFY_PARAM="${ORIGIN_VERIFY_PARAM:-/borbolelala/origin-verify}"

APP_USER="borbolelala"
APP_HOME="/opt/borbolelala"
BOOTSTRAP_URI="s3://${ARTIFACT_BUCKET}/releases/bootstrap"
SENTINEL="/var/lib/borbolelala-bootstrap.done"

exec > >(tee -a /var/log/borbolelala-user-data.log) 2>&1

log()  { printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }
warn() { log "AVISO: $*"; }
die()  { log "ERRO: $*"; exit 1; }

# Sentinelas montadas em runtime: o sed do 30-ec2.sh substitui o placeholder
# literal, então a comparação não pode conter o token contíguo.
PLACEHOLDER_BUCKET="__ARTIFACT""_BUCKET__"
PLACEHOLDER_REGION="__AWS""_REGION__"
case "$ARTIFACT_BUCKET" in
    ""|"$PLACEHOLDER_BUCKET") die "ARTIFACT_BUCKET não definido (placeholder não substituído)" ;;
esac
case "$AWS_REGION" in
    ""|"$PLACEHOLDER_REGION") die "AWS_REGION não definido (placeholder não substituído)" ;;
esac

MODE="bootstrap"
case "${1:-}" in
    "")         : ;;
    --reapply)  MODE="reapply" ;;
    *)          printf 'uso: user-data.sh [--reapply]\n' >&2; exit 2 ;;
esac

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." 2>/dev/null && pwd || true)"
if [ -n "$REPO_ROOT" ] && [ ! -d "$REPO_ROOT/deploy" ]; then
    REPO_ROOT=""
fi

log "$MODE iniciado (região=$AWS_REGION, bucket=$ARTIFACT_BUCKET)"

# ---------------------------------------------------------------------------
# 1. Pacotes
# ---------------------------------------------------------------------------
if [ "$MODE" = "reapply" ] && command -v nginx >/dev/null 2>&1 \
        && command -v node >/dev/null 2>&1 && command -v npm >/dev/null 2>&1; then
    log "reapply: nginx/node/npm já instalados — pulando dnf"
else
    log "instalando pacotes base"
    dnf -y install nginx git gcc-c++ make python3 tar gzip >/dev/null

    if ! dnf -y install nodejs20 >/dev/null 2>&1; then
        warn "nodejs20 indisponível; tentando pacote nodejs"
        dnf -y install nodejs >/dev/null
    fi
    if ! command -v npm >/dev/null 2>&1; then
        dnf -y install nodejs20-npm >/dev/null 2>&1 || dnf -y install npm >/dev/null 2>&1 || true
    fi
fi
command -v node >/dev/null 2>&1 || die "node não instalado"
command -v npm  >/dev/null 2>&1 || die "npm não instalado"

# A unit usa /usr/bin/node (caminho fixo do contrato de deploy).
if [ ! -x /usr/bin/node ]; then
    NODE_BIN="$(command -v node)"
    ln -sf "$NODE_BIN" /usr/bin/node
    log "symlink /usr/bin/node -> $NODE_BIN"
fi
log "node $(node --version) / npm $(npm --version)"

# ---------------------------------------------------------------------------
# 2. Usuário e diretórios
# ---------------------------------------------------------------------------
if ! id -u "$APP_USER" >/dev/null 2>&1; then
    useradd --system --home-dir "$APP_HOME" --create-home --shell /sbin/nologin "$APP_USER"
    log "usuário $APP_USER criado"
fi
install -d -m 0755 -o root -g root "$APP_HOME" "$APP_HOME/releases" "$APP_HOME/bin"
chown root:root "$APP_HOME"

# .env vazio 0600 root:root para a unit não falhar antes do primeiro deploy.
# O deploy remoto sobrescreve com os valores do SSM (nunca versionados).
if [ ! -f "$APP_HOME/.env" ]; then
    install -m 0600 -o root -g root /dev/null "$APP_HOME/.env"
    log ".env vazio criado (0600 root:root)"
fi

# ---------------------------------------------------------------------------
# Helpers de bootstrap (repo local ou S3)
# ---------------------------------------------------------------------------
bootstrap_file() {
    # bootstrap_file <nome-no-s3> <caminho-relativo-no-repo>
    local s3_name="$1" local_rel="$2" tmp
    if [ -n "$REPO_ROOT" ] && [ -f "$REPO_ROOT/$local_rel" ]; then
        printf '%s\n' "$REPO_ROOT/$local_rel"
        return 0
    fi
    tmp="$(mktemp)"
    if aws s3 cp "$BOOTSTRAP_URI/$s3_name" "$tmp" \
        --region "$AWS_REGION" --only-show-errors >/dev/null 2>&1; then
        printf '%s\n' "$tmp"
        return 0
    fi
    rm -f "$tmp"
    return 1
}

# ---------------------------------------------------------------------------
# 3. Unit systemd
# ---------------------------------------------------------------------------
UNIT_SRC="$(bootstrap_file borbolelala-api.service deploy/systemd/borbolelala-api.service || true)"
if [ -n "$UNIT_SRC" ] && [ -f "$UNIT_SRC" ]; then
    install -m 0644 -o root -g root "$UNIT_SRC" /etc/systemd/system/borbolelala-api.service
    systemctl daemon-reload
    systemctl enable borbolelala-api.service >/dev/null
    log "unit borbolelala-api.service instalada e habilitada"
else
    die "unit systemd não encontrada (repo local nem s3://$BOOTSTRAP_URI/borbolelala-api.service)"
fi

# ---------------------------------------------------------------------------
# 3b. Scripts de deploy (bin) — chamados por scripts/deploy.sh via SSM
# ---------------------------------------------------------------------------
for pair in "deploy.sh:deploy/bin/deploy.sh" "rollback.sh:deploy/bin/rollback.sh"; do
    s3_name="${pair%%:*}"
    rel="${pair#*:}"
    if src="$(bootstrap_file "$s3_name" "$rel" 2>/dev/null)" && [ -f "$src" ]; then
        install -m 0755 -o root -g root "$src" "$APP_HOME/bin/$s3_name"
        log "bin/$s3_name instalado"
    else
        warn "bin/$s3_name não encontrado (repo local nem S3) — deploy via SSM vai falhar"
    fi
done

# ---------------------------------------------------------------------------
# 4. Borda nginx
# ---------------------------------------------------------------------------
# Conflito de default_server: a config da distro pode declarar um server
# default em :80. Movemos o default para :8080 para a conf da app assumir :80.
if [ -f /etc/nginx/conf.d/default.conf ]; then
    mv -f /etc/nginx/conf.d/default.conf /etc/nginx/conf.d/default.conf.disabled
    log "default.conf da distro desabilitado"
fi
if grep -qE 'listen[[:space:]]+80[[:space:]]+default_server' /etc/nginx/nginx.conf; then
    cp -n /etc/nginx/nginx.conf /etc/nginx/nginx.conf.borbolelala.bak 2>/dev/null || true
    sed -i -E \
        -e 's/listen[[:space:]]+80[[:space:]]+default_server;/listen 8080 default_server;/' \
        -e 's/listen[[:space:]]+\[::\]:80[[:space:]]+default_server;/listen [::]:8080 default_server;/' \
        /etc/nginx/nginx.conf
    log "server default da distro movido de :80 para :8080"
fi

NGINX_SRC="$(bootstrap_file borbolelala.conf deploy/nginx/borbolelala.conf || true)"
if [ -n "$NGINX_SRC" ] && [ -f "$NGINX_SRC" ]; then
    install -m 0644 -o root -g root "$NGINX_SRC" /etc/nginx/conf.d/borbolelala.conf
    log "nginx: borbolelala.conf instalado"
else
    warn "borbolelala.conf não encontrado — nginx sobe sem a borda da app"
fi

MAP_SRC="$(bootstrap_file origin_verify.map deploy/nginx/origin_verify.map || true)"
if [ -n "$MAP_SRC" ] && [ -f "$MAP_SRC" ]; then
    install -m 0640 -o root -g root "$MAP_SRC" /etc/nginx/conf.d/origin_verify.map
fi

# Gera o map real a partir do SSM. Se o parâmetro não existir, mantém o
# placeholder fail-closed (tudo 444) — nunca falha aberto.
ORIGIN_VALUE="$(aws ssm get-parameter \
    --name "$ORIGIN_VERIFY_PARAM" --with-decryption \
    --query 'Parameter.Value' --output text \
    --region "$AWS_REGION" 2>/dev/null || true)"
if [ -n "$ORIGIN_VALUE" ] && [ "$ORIGIN_VALUE" != "None" ]; then
    umask 077
    MAP_TMP="$(mktemp)"
    {
        echo 'map $http_x_origin_verify $origin_ok {'
        echo '    default 0;'
        printf '    "%s" 1;\n' "$ORIGIN_VALUE"
        echo '}'
    } > "$MAP_TMP"
    install -m 0640 -o root -g root "$MAP_TMP" /etc/nginx/conf.d/origin_verify.map
    rm -f "$MAP_TMP"
    unset ORIGIN_VALUE MAP_TMP
    log "nginx: origin_verify.map gerado a partir de $ORIGIN_VERIFY_PARAM"
else
    warn "SSM $ORIGIN_VERIFY_PARAM ausente — map fail-closed (tudo 444) até o parâmetro existir"
fi

if [ -f /etc/nginx/conf.d/borbolelala.conf ]; then
    nginx -t
    systemctl enable nginx >/dev/null
    systemctl restart nginx
    log "nginx habilitado e reiniciado"
fi

# ---------------------------------------------------------------------------
# 5. CloudWatch agent (opcional, cortável — spec §Riscos)
# ---------------------------------------------------------------------------
CW_SRC="$(bootstrap_file agent.json deploy/cloudwatch/agent.json || true)"
if [ -n "$CW_SRC" ] && [ -f "$CW_SRC" ]; then
    if dnf -y install amazon-cloudwatch-agent >/dev/null 2>&1; then
        CW_CFG="/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json"
        install -m 0644 -o root -g root "$CW_SRC" "$CW_CFG"
        if /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
            -a fetch-config -m ec2 -s -c "file:$CW_CFG" >/dev/null 2>&1; then
            systemctl enable amazon-cloudwatch-agent >/dev/null 2>&1 || true
            log "CloudWatch agent configurado e iniciado"
        else
            warn "CloudWatch agent instalado, mas fetch-config falhou"
        fi
    else
        warn "pacote amazon-cloudwatch-agent indisponível — seguindo sem agente"
    fi
else
    log "sem deploy/cloudwatch/agent.json — CloudWatch agent não instalado"
fi

# ---------------------------------------------------------------------------
# 6. API: só inicia se já existe release (primeiro boot ainda não tem)
# ---------------------------------------------------------------------------
if [ "$MODE" = "reapply" ]; then
    log "reapply: releases e symlink current preservados; API não reiniciada"
elif [ -L "$APP_HOME/current" ]; then
    systemctl restart borbolelala-api
    log "API reiniciada (release existente)"
else
    log "sem /opt/borbolelala/current — unit habilitada, API inicia no primeiro deploy"
fi

date -u +%Y-%m-%dT%H:%M:%SZ > "$SENTINEL"
log "bootstrap concluído"
