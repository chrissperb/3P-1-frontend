#!/usr/bin/env bash
# =============================================================================
# scripts/check-npm-lock.sh — gate de lockfile (P2)
# =============================================================================
# Roda npm@10 ci --dry-run em CÓPIA temporária de package.json + package-lock.json
# (root e frontend). Não toca node_modules nem os arquivos do repo.
# Usa npm@10 para bater com o gerenciador de pacotes do runner do GitHub.
# =============================================================================
set -euo pipefail

ROOT="${ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
log() { printf '[lock-check] %s\n' "$*"; }
die() { printf '[lock-check][ERRO] %s\n' "$*" >&2; exit 1; }

command -v npx >/dev/null || die "npx ausente"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

for dir in "." "frontend"; do
    src="$ROOT/$dir"
    [ -f "$src/package.json" ] || die "$dir/package.json ausente"
    [ -f "$src/package-lock.json" ] || die "$dir/package-lock.json ausente"
    dst="$TMP/${dir//\//_}"
    mkdir -p "$dst"
    cp "$src/package.json" "$src/package-lock.json" "$dst/"

    log "validando ${dir}/package-lock.json (npm@10 ci --dry-run)"
    if ! (cd "$dst" && npx --yes npm@10 ci --dry-run --ignore-scripts >"$TMP/npm.log" 2>&1); then
        tail -30 "$TMP/npm.log" >&2
        die "${dir}/package-lock.json fora de sincronia com package.json"
    fi
done

log "lockfiles sincronizados"
