#!/usr/bin/env bash
# =============================================================================
# scripts/aws/05-static-check.sh — gates estáticos antes de provisionar (P1)
# =============================================================================
# Chamado por 30-ec2.sh. Falha ANTES de qualquer chamada mutante à AWS.
#   - argumentos de API AWS não podem conter não-ASCII (retro: descrição SG)
#   - o guard --reapply do user-data precisa sobreviver ao sed (retro: guard reescrito)
#   - nginx.conf precisa de map_hash_bucket_size >= 128 (retro: nginx -t falhou)
#
# USO
#   ROOT=/caminho/do/repo bash scripts/aws/05-static-check.sh
# =============================================================================
set -euo pipefail

ROOT="${ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
log() { printf '[05-static] %s\n' "$*"; }
die() { printf '[05-static][ERRO] %s\n' "$*" >&2; exit 1; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# 1) não-ASCII em argumentos de API ------------------------------------------
python3 - "$ROOT" <<'PY' || die "argumento AWS com não-ASCII"
import pathlib, re, sys
root = pathlib.Path(sys.argv[1])
flags = ('--description', '--group-name', '--comment', '--tag-value')
pat = re.compile(r'[^\x20-\x7e]')
bad = []
for p in list((root / 'scripts').rglob('*.sh')) + list((root / 'deploy').rglob('*.sh')):
    txt = p.read_text(encoding='utf-8', errors='replace')
    for n, line in enumerate(txt.splitlines(), 1):
        if any(f in line for f in flags) and pat.search(line):
            bad.append(f'{p.relative_to(root)}:{n}')
if bad:
    print('não-ASCII em argumento de API: ' + ', '.join(bad), file=sys.stderr)
    sys.exit(1)
PY
log "argumentos AWS: ASCII ok"

# 2) user-data renderizado: sintaxe + guard ---------------------------------
UD="$ROOT/deploy/ec2/user-data.sh"
[ -f "$UD" ] || die "deploy/ec2/user-data.sh ausente"
sed -e "s|__ARTIFACT_BUCKET__|borbolelala-artifacts-test|g" \
    -e "s|__AWS_REGION__|us-east-2|g" "$UD" > "$TMP/user-data.sh"
bash -n "$TMP/user-data.sh" || die "user-data renderizado inválido"
grep -Eq '\-\-reapply\)[[:space:]]*MODE="reapply"' "$TMP/user-data.sh" \
    || die "guard --reapply do user-data ausente"
grep -Eq 'MODE" = "reapply".*command -v nginx' "$TMP/user-data.sh" \
    || die "guard nginx do --reapply não sobreviveu ao sed"
log "user-data: guard --reapply preservado"

# 3) nginx: bucket do map ----------------------------------------------------
CONF="$ROOT/deploy/nginx/borbolelala.conf"
[ -f "$CONF" ] || die "deploy/nginx/borbolelala.conf ausente"
SIZE="$(grep -E '^[[:space:]]*map_hash_bucket_size[[:space:]]+[0-9]+' "$CONF" \
        | awk '{print $2}' | tr -d ';' | head -1 || true)"
[ -n "$SIZE" ] || die "map_hash_bucket_size ausente em borbolelala.conf"
[ "$SIZE" -ge 128 ] || die "map_hash_bucket_size=$SIZE (<128); nginx -t falha"
log "nginx: map_hash_bucket_size=$SIZE"

if command -v nginx >/dev/null 2>&1; then
    sed -e 's|__ORIGIN_VERIFY__|teste|g' "$CONF" > "$TMP/borbolelala.conf"
    nginx -t -c "$TMP/borbolelala.conf" -p "$TMP" >/dev/null 2>"$TMP/nginx.err" \
        || { cat "$TMP/nginx.err" >&2; die "nginx -t falhou"; }
    log "nginx: nginx -t passou"
else
    log "nginx: binário ausente — validação estática aplicada (fail-closed no tamanho do bucket)"
fi

log "gates estáticos OK"
