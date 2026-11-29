#!/usr/bin/env bash
# =============================================================================
# scripts/aws/40-ssm-params.sh — segredos da aplicação no SSM (T8)
# =============================================================================
# Grava 4 parâmetros SecureString em /borbolelala/prod/:
#   JWT_SECRET, MONGODB_URI, SUPER_FRETE_TOKEN, SUPER_FRETE_URL
# PORT é escrito pelo deploy.sh no host (PORT=3000) — não é segredo.
#
# Os valores vêm de um arquivo local OU do ambiente. O arquivo NUNCA é impresso,
# nunca é versionado e é apagado por você ao final.
#
# USO (recomendado: arquivo com permissão 600)
#   install -m 600 /dev/null .env.deploy
#   $EDITOR .env.deploy        # preencha as 4 chaves
#   bash scripts/aws/40-ssm-params.sh --env-file .env.deploy
#   shred -u .env.deploy
#
# SEM --env-file, lê do ambiente:
#   JWT_SECRET=... MONGODB_URI=... SUPER_FRETE_TOKEN=... \
#     bash scripts/aws/40-ssm-params.sh
# =============================================================================
set -euo pipefail

REGION="${AWS_REGION:-us-east-2}"
PREFIX="/borbolelala/prod"
ENV_FILE=""
log()  { printf '[40-ssm] %s\n' "$*"; }
warn() { printf '[40-ssm][aviso] %s\n' "$*" >&2; }
die()  { printf '[40-ssm][ERRO] %s\n' "$*" >&2; exit 1; }

while [ "$#" -gt 0 ]; do
    case "$1" in
        --env-file) [ "$#" -ge 2 ] || die "--env-file exige caminho"; ENV_FILE="$2"; shift 2 ;;
        --help|-h) sed -n '2,30p' "$0"; exit 0 ;;
        *) die "argumento desconhecido: $1" ;;
    esac
done

command -v aws >/dev/null || die "aws CLI não encontrado"
aws sts get-caller-identity >/dev/null 2>&1 || die "sem credencial AWS válida"

if [ -n "$ENV_FILE" ]; then
    [ -f "$ENV_FILE" ] || die "arquivo não encontrado: $ENV_FILE"
    perms="$(stat -c '%a' "$ENV_FILE" 2>/dev/null || echo '?')"
    [ "$perms" = "600" ] || warn "permissão do arquivo é $perms (recomendado 600)"
    # shellcheck disable=SC1090
    set -a; . "$ENV_FILE"; set +a
fi

JWT_SECRET="${JWT_SECRET:-}"
MONGODB_URI="${MONGODB_URI:-}"
SUPER_FRETE_TOKEN="${SUPER_FRETE_TOKEN:-}"
SUPER_FRETE_URL="${SUPER_FRETE_URL:-https://api.superfrete.com}"

[ -n "$JWT_SECRET" ]      || die "JWT_SECRET vazio"
[ -n "$MONGODB_URI" ]     || die "MONGODB_URI vazio"
[ -n "$SUPER_FRETE_TOKEN" ] || die "SUPER_FRETE_TOKEN vazio"
[ "${#JWT_SECRET}" -ge 32 ] || die "JWT_SECRET precisa de >= 32 caracteres (tem ${#JWT_SECRET})"
case "$MONGODB_URI" in
    mongodb://*|mongodb+srv://*) : ;;
    *) die "MONGODB_URI não parece uma URI Mongo (mongodb:// ou mongodb+srv://)" ;;
esac

put() {
    local name="$1" value="$2"
    aws ssm put-parameter --region "$REGION" --name "$PREFIX/$name" \
        --type SecureString --value "$value" --overwrite >/dev/null
    log "  $name gravado (valor não impresso)"
}

log "gravando em $PREFIX (região $REGION)"
put JWT_SECRET "$JWT_SECRET"
put MONGODB_URI "$MONGODB_URI"
put SUPER_FRETE_TOKEN "$SUPER_FRETE_TOKEN"
put SUPER_FRETE_URL "$SUPER_FRETE_URL"

log "conferindo (apenas nomes)"
COUNT="$(aws ssm get-parameters-by-path --region "$REGION" --path "$PREFIX" \
    --with-decryption --query 'Parameters[].Name' --output text | wc -w)"
[ "$COUNT" -eq 4 ] || die "esperava 4 parâmetros, encontrei $COUNT"
log "ok: 4 parâmetros SecureString"

if [ "$SUPER_FRETE_URL" = "https://api.superfrete.com" ]; then
    warn "SUPER_FRETE_URL aponta para PRODUÇÃO. Etiqueta/imprimir estão bloqueados"
    warn "na borda; a cotação (POST /api/frete) continua usando a API real."
    warn "Mantenha o token com saldo zero até a validação."
fi
