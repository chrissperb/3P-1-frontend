#!/bin/bash
# =============================================================================
# deploy/bin/deploy.sh — deploy remoto na EC2 (executado pelo SSM SendCommand)
# =============================================================================
# NÃO rodar na máquina local: este script é copiado para
# /opt/borbolelala/bin/deploy.sh e chamado por scripts/deploy.sh via SSM.
#
# Sequência (spec D-001 · T10):
#   0. materializa o release: baixa s3://<bucket>/releases/<sha>.tgz e extrai
#      em /opt/borbolelala/releases/<sha>/ (o artefato NÃO vem no user-data)
#   1. valida o release extraído em /opt/borbolelala/releases/<sha>
#   2. npm ci --omit=dev (build uma vez; release imutável)
#   3. renderiza /opt/borbolelala/.env a partir do SSM (0600 root:root)
#   4. pré-flight em :3001 via unit transiente do systemd (mesmo EnvironmentFile)
#   5. troca atômica do symlink current + restart da unit
#   6. health check em :3000; em falha, reverte o symlink e reinicia
#   7. poda releases antigos (mantém 5)
#
# SEGREDOS: nenhum valor de parâmetro é impresso. O .env é escrito por redireção
# para arquivo temporário 0600 e movido com `mv -f` (nunca por argv/echo).
#
# USO: /opt/borbolelala/bin/deploy.sh <sha> <artifact-bucket>
#   Ex.: /opt/borbolelala/bin/deploy.sh 3f2a1b0c9d8e borbolelala-artifacts-123456789012
# =============================================================================
set -euo pipefail

APP_HOME="/opt/borbolelala"
RELEASES="$APP_HOME/releases"
CURRENT="$APP_HOME/current"
ENV_FILE="$APP_HOME/.env"
SSM_PREFIX="${SSM_PREFIX:-/borbolelala/prod}"
AWS_REGION="${AWS_REGION:-us-east-2}"
HEALTH_URL="http://127.0.0.1:3000/"
KEEP_RELEASES="${KEEP_RELEASES:-5}"
PARAM_KEYS="JWT_SECRET MONGODB_URI SUPER_FRETE_TOKEN SUPER_FRETE_URL"

log()  { printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }
die()  { log "ERRO: $*"; exit 1; }
warn() { log "AVISO: $*"; }

[ "$#" -ge 2 ] && [ -n "${1:-}" ] && [ -n "${2:-}" ] \
    || { echo "uso: deploy.sh <sha> <artifact-bucket>" >&2; exit 2; }
SHA="$1"
BUCKET="$2"
case "$SHA" in
    ""|*[!A-Za-z0-9._-]*|*..*) die "SHA inválido: '$SHA'" ;;
esac
RELEASE="$RELEASES/$SHA"
TARBALL=""

cleanup_tarball() { [ -z "$TARBALL" ] || rm -f "$TARBALL"; }
trap cleanup_tarball EXIT

# ---------------------------------------------------------------------------
# 0. Materializa o release no host: S3 -> /opt/borbolelala/releases/<sha>/
# ---------------------------------------------------------------------------
install -d -m 0755 -o root -g root "$RELEASES"
if [ -f "$RELEASE/server.js" ] && [ -f "$RELEASE/package.json" ]; then
    log "release já materializado: $RELEASE (download ignorado)"
else
    rm -rf "$RELEASE"
    log "baixando s3://$BUCKET/releases/$SHA.tgz"
    TARBALL="$(mktemp "$APP_HOME/release-$SHA.XXXXXX.tgz")"
    if ! aws s3 cp "s3://$BUCKET/releases/$SHA.tgz" "$TARBALL" \
            --region "$AWS_REGION" --only-show-errors; then
        die "download falhou: s3://$BUCKET/releases/$SHA.tgz (confira bucket, região e a policy do instance profile)"
    fi
    install -d -m 0755 -o root -g root "$RELEASE"
    log "extraindo em $RELEASE"
    if ! tar -xzf "$TARBALL" -C "$RELEASE"; then
        rm -rf "$RELEASE"
        die "extract falhou: $TARBALL -> $RELEASE (tar corrompido ou incompatível)"
    fi
    rm -f "$TARBALL"
    TARBALL=""
    log "release materializado: $RELEASE"
fi

[ -d "$RELEASE" ] || die "release não encontrado: $RELEASE"
[ -f "$RELEASE/server.js" ] || die "release inválido (sem server.js): $RELEASE"
[ -f "$RELEASE/package.json" ] || die "release inválido (sem package.json): $RELEASE"

health_ok() {
    curl -fsS --max-time 3 "$HEALTH_URL" 2>/dev/null | grep -q '"online"'
}

wait_health() {
    local tentativas="${1:-20}" i
    for i in $(seq 1 "$tentativas"); do
        if health_ok; then
            return 0
        fi
        sleep 3
    done
    return 1
}

# ---------------------------------------------------------------------------
# 1-2. Dependências de produção (bcrypt compila com gcc-c++/make/python3)
# ---------------------------------------------------------------------------
log "instalando dependências de produção em $RELEASE"
cd "$RELEASE"
if [ -f package-lock.json ]; then
    npm ci --omit=dev --no-audit --no-fund >/dev/null
else
    npm install --omit=dev --no-audit --no-fund >/dev/null
fi
log "dependências instaladas"

# ---------------------------------------------------------------------------
# 3. .env a partir do SSM (nunca imprime valores)
# ---------------------------------------------------------------------------
render_env() {
    local tmp key value
    umask 077
    tmp="$(mktemp "$APP_HOME/.env.XXXXXX")"
    {
        for key in $PARAM_KEYS; do
            value="$(aws ssm get-parameter \
                --name "$SSM_PREFIX/$key" --with-decryption \
                --query 'Parameter.Value' --output text \
                --region "$AWS_REGION" 2>/dev/null || true)"
            if [ -z "$value" ] || [ "$value" = "None" ]; then
                rm -f "$tmp"
                die "parâmetro SSM ausente ou vazio: $SSM_PREFIX/$key"
            fi
            case "$value" in
                *$'\n'*) rm -f "$tmp"; die "parâmetro $key contém quebra de linha" ;;
            esac
            printf '%s=%s\n' "$key" "$value"
        done
    } > "$tmp"
    chmod 0600 "$tmp"
    chown root:root "$tmp"
    mv -f "$tmp" "$ENV_FILE"
    log ".env renderizado do SSM (0600 root:root)"
}
render_env

# ---------------------------------------------------------------------------
# 4. Pré-flight em :3001 com unit transiente (mesmo EnvironmentFile da unit)
# ---------------------------------------------------------------------------
PREFLIGHT_UNIT="borbolelala-preflight-$$"
cleanup_preflight() {
    systemctl stop "$PREFLIGHT_UNIT" >/dev/null 2>&1 || true
    systemctl reset-failed "$PREFLIGHT_UNIT" >/dev/null 2>&1 || true
}
trap cleanup_preflight EXIT

log "pré-flight em :3001"
systemd-run --unit="$PREFLIGHT_UNIT" --collect \
    --property=Type=simple \
    --property="EnvironmentFile=$ENV_FILE" \
    --property="WorkingDirectory=$RELEASE" \
    --property=User=borbolelala \
    --property=Group=borbolelala \
    /usr/bin/env PORT=3001 NODE_ENV=production /usr/bin/node server.js >/dev/null

PREFLIGHT_OK=0
for _ in $(seq 1 20); do
    if curl -fsS --max-time 3 http://127.0.0.1:3001/ 2>/dev/null | grep -q '"online"'; then
        PREFLIGHT_OK=1
        break
    fi
    sleep 3
done
if [ "$PREFLIGHT_OK" -ne 1 ]; then
    log "pré-flight falhou; journal $PREFLIGHT_UNIT (tail 80):"
    journalctl -u "$PREFLIGHT_UNIT" -n 80 --no-pager >&2 || true
    cleanup_preflight
    trap - EXIT
    die "pré-flight em :3001 falhou (release não foi aplicado)"
fi
cleanup_preflight
trap - EXIT

# ---------------------------------------------------------------------------
# 5-6. Troca atômica do symlink + restart + health, com auto-revert
# ---------------------------------------------------------------------------
PREV_TARGET="$(readlink -f "$CURRENT" 2>/dev/null || true)"

log "aplicando release $SHA"
ln -sfn "$RELEASE" "$APP_HOME/current.new"
mv -Tf "$APP_HOME/current.new" "$CURRENT"
systemctl restart borbolelala-api

if ! wait_health 20; then
    warn "health check em :3000 falhou após aplicar $SHA"
    if [ -n "$PREV_TARGET" ] && [ -d "$PREV_TARGET" ]; then
        ln -sfn "$PREV_TARGET" "$APP_HOME/current.new"
        mv -Tf "$APP_HOME/current.new" "$CURRENT"
        systemctl restart borbolelala-api
        if wait_health 10; then
            warn "revertido para $PREV_TARGET (API saudável)"
        else
            warn "revertido para $PREV_TARGET, mas health check continua falhando"
        fi
    else
        warn "sem release anterior para reverter"
    fi
    die "deploy de $SHA falhou"
fi

log "deploy de $SHA concluído (health :3000 ok)"

# ---------------------------------------------------------------------------
# 7. Poda de releases antigos (mantém os N mais recentes)
# ---------------------------------------------------------------------------
CURRENT_TARGET="$(readlink -f "$CURRENT" 2>/dev/null || true)"
mapfile -t OLD_RELEASES < <(ls -1dt "$RELEASES"/*/ 2>/dev/null | sed 's:/$::' | tail -n "+$((KEEP_RELEASES + 1))")
for dir in "${OLD_RELEASES[@]:-}"; do
    [ -n "$dir" ] || continue
    [ "$dir" = "$CURRENT_TARGET" ] && continue
    rm -rf "$dir"
    log "release antigo removido: $(basename "$dir")"
done
