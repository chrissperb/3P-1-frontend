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
    [ -n "$TARGET" ] || die "nenhum release anterior disponível para rollback"
fi

log "rollback: $CURRENT_TARGET -> $TARGET"
ln -sfn "$TARGET" "$APP_HOME/current.new"
mv -Tf "$APP_HOME/current.new" "$CURRENT"
systemctl restart borbolelala-api

if health_ok; then
    log "rollback concluído; API saudável em $(basename "$TARGET")"
else
    warn "API não respondeu ao health check após o rollback"
    exit 1
fi
