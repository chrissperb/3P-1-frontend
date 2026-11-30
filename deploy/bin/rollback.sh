#!/bin/bash
# =============================================================================
# deploy/bin/rollback.sh — rollback remoto na EC2 (symlink + restart)
# =============================================================================
# Copiado para /opt/borbolelala/bin/rollback.sh e chamado por
# scripts/rollback.sh via SSM SendCommand. Não rodar na máquina local.
#
# USO
#   rollback.sh              -> volta para o release imediatamente anterior
#   rollback.sh <sha>        -> volta para um release específico
#
# Sem build, sem download: só troca o symlink /opt/borbolelala/current e
# reinicia a unit. Alvo: ≤ 5 min (spec DoD #10); normalmente < 30 s.
# =============================================================================
set -euo pipefail

APP_HOME="/opt/borbolelala"
RELEASES="$APP_HOME/releases"
CURRENT="$APP_HOME/current"
HEALTH_URL="http://127.0.0.1:3000/"

log()  { printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }
die()  { log "ERRO: $*"; exit 1; }
warn() { log "AVISO: $*"; }

health_ok() {
    curl -fsS --max-time 3 "$HEALTH_URL" 2>/dev/null | grep -q '"online"'
}

wait_health() {
    local tentativas="${1:-10}" i
    for i in $(seq 1 "$tentativas"); do
        if health_ok; then
            return 0
        fi
        sleep 3
    done
    return 1
}

CURRENT_TARGET="$(readlink -f "$CURRENT" 2>/dev/null || true)"

if [ "$#" -ge 1 ] && [ -n "${1:-}" ]; then
    TARGET="$RELEASES/$1"
    [ -d "$TARGET" ] || die "release alvo não existe: $TARGET"
else
    TARGET=""
    while IFS= read -r dir; do
        [ -n "$dir" ] || continue
        [ "$dir" = "$CURRENT_TARGET" ] && continue
        TARGET="$dir"
        break
    done < <(ls -1dt "$RELEASES"/*/ 2>/dev/null | sed 's:/$::')
fi

[ -n "$TARGET" ] || die "nenhum release anterior utilizável para rollback"
[ -d "$TARGET" ] || die "release alvo não utilizável: $TARGET"
if [ -n "$CURRENT_TARGET" ] && [ "$TARGET" = "$CURRENT_TARGET" ]; then
    die "rollback recusado: alvo $(basename "$TARGET") já é o release atual"
fi

log "rollback: $CURRENT_TARGET -> $TARGET"
ln -sfn "$TARGET" "$APP_HOME/current.new"
mv -Tf "$APP_HOME/current.new" "$CURRENT"
systemctl restart borbolelala-api

if wait_health 10; then
    log "rollback concluído; API saudável em $(basename "$TARGET")"
else
    die "API não respondeu ao health check após rollback para $(basename "$TARGET")"
fi
