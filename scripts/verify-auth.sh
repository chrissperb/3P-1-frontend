#!/usr/bin/env bash
# =============================================================================
# scripts/verify-auth.sh — prova T-005 no alvo (Render ou host sem deny de borda)
# =============================================================================
# Espera 401 SEM token nas 3 rotas e cotação (/api/frete) NÃO-401.
# Na AWS o nginx responde 403 antes do Express: use este script no Render.
#
# USO: bash scripts/verify-auth.sh https://<host>
# EXIT: 0 ok | 1 falha | 2 uso
# =============================================================================
set -euo pipefail
BASE="${1:-}"
[ -n "$BASE" ] || { echo "uso: bash scripts/verify-auth.sh https://<host>" >&2; exit 2; }
BASE="${BASE%/}"

code() {
    curl -s -o /dev/null -w '%{http_code}' -m 10 \
        -X POST -H 'Content-Type: application/json' -d '{}' "$BASE$1" || echo "000"
}

fail=0
for p in /api/usuarios /api/frete/etiqueta /api/frete/imprimir; do
    c="$(code "$p")"
    if [ "$c" = "401" ]; then
        printf '  [ok]   %-26s -> 401 (sem token)\n' "$p"
    else
        printf '  [FAIL] %-26s -> %s (esperado 401)\n' "$p" "$c"; fail=1
    fi
done
c="$(code /api/frete)"
if [ "$c" = "401" ]; then
    printf '  [FAIL] %-26s -> 401 (cotação deve ser pública)\n' "/api/frete"; fail=1
else
    printf '  [ok]   %-26s -> %s (cotação pública)\n' "/api/frete" "$c"
fi
[ $fail -eq 0 ] && echo "T-005 OK em $BASE" || echo "T-005 FALHOU em $BASE"
exit $fail
