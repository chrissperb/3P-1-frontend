#!/usr/bin/env bash
#
# scripts/smoke.sh — smoke externo do go-live (spec D-001, tarefa T13)
#
# USO
#   bash scripts/smoke.sh <BASE_URL> [EMAIL] [SENHA]
#
#   BASE_URL  URL pública do site (ex.: https://d111111abcdef8.cloudfront.net)
#             sem barra final; http:// também é aceito.
#   EMAIL     e-mail de um usuário real (necessário para as checagens 5 e 9)
#   SENHA     senha desse usuário
#
# VARIÁVEIS DE AMBIENTE
#   SMOKE_TIMEOUT  timeout por requisição em segundos (default: 15)
#
# EXIT CODES
#   0  todas as checagens executadas passaram
#   1  pelo menos uma checagem FALHOU (precede o código 2)
#   2  inconclusivo: checagem pulada por falta de credenciais (SKIP)
#      ou uso incorreto do script (sem <BASE_URL>)
#
# CHECAGENS (9)
#   1  GET  /                     → 200        (site no ar)
#   2  GET  /pdv                  → 200        (deep link SPA)
#   3  GET  /estoque              → 200        (deep link SPA)
#   4  GET  /api/produtos         → 401        (sem token)
#   5  POST /api/login            → 200 + token no corpo
#   6  POST /api/usuarios         → 403        (cadastro público bloqueado)
#   7  POST /api/frete/etiqueta   → 403        (etiqueta bloqueada)
#   8  POST /api/frete/imprimir   → 403        (impressão bloqueada)
#   9  GET  /api/produtos (token) → sem header Access-Control-Allow-Origin
#
# SEGURANÇA
#   Token e senha nunca são impressos: a senha só aparece dentro do corpo JSON
#   enviado ao curl, e o token só é usado no header Authorization. Nenhum
#   `set -x`, nenhum echo de credencial, nenhum header dumpado integralmente.
#
# DEPENDÊNCIAS
#   curl (obrigatório). jq (opcional — melhora o parse do login; fallback grep).
#
# NOTA SOBRE PRECEDÊNCIA
#   Se houver SKIP *e* FAIL na mesma execução, o exit é 1 (falha real não pode
#   ser mascarada por credencial ausente).
#
set -euo pipefail

TIMEOUT="${SMOKE_TIMEOUT:-15}"

usage() {
    cat >&2 <<'EOF'
uso: bash scripts/smoke.sh <BASE_URL> [EMAIL] [SENHA]

  <BASE_URL>  URL pública (ex.: https://d111111abcdef8.cloudfront.net)
  [EMAIL]     usuário real — habilita as checagens 5 e 9
  [SENHA]     senha desse usuário

exit: 0 = tudo passou | 1 = alguma checagem falhou | 2 = pulado/uso incorreto
EOF
}

if [ "$#" -lt 1 ] || [ -z "${1:-}" ]; then
    echo "ERRO: BASE_URL é obrigatório." >&2
    usage
    exit 2
fi

BASE_URL="${1%/}"
EMAIL="${2:-}"
SENHA="${3:-}"

case "$BASE_URL" in
    http://*|https://*) : ;;
    *)
        echo "ERRO: BASE_URL deve começar com http:// ou https:// (recebido: $BASE_URL)" >&2
        usage
        exit 2
        ;;
esac

if ! command -v curl >/dev/null 2>&1; then
    echo "ERRO: curl não encontrado no PATH." >&2
    exit 2
fi

HAS_JQ=0
if command -v jq >/dev/null 2>&1; then
    HAS_JQ=1
fi

PASS=0
FAIL=0
SKIP=0
FAILED_LIST=""
SKIPPED_LIST=""

TMPDIR_SMOKE="$(mktemp -d)"
cleanup() { rm -rf "$TMPDIR_SMOKE"; }
trap cleanup EXIT

# http_code METHOD URL [curl args...] -> imprime o status HTTP, ou 000 se a
# requisição não completou (DNS, TLS, timeout). Nunca aborta o script.
http_code() {
    local method="$1" url="$2"
    shift 2
    curl -s -o /dev/null -w '%{http_code}' --max-time "$TIMEOUT" \
        -X "$method" "$@" "$url" 2>/dev/null || true
}

pass() {
    PASS=$((PASS + 1))
    printf 'PASS  %-52s %s\n' "$1" "$2"
}

fail() {
    FAIL=$((FAIL + 1))
    FAILED_LIST="${FAILED_LIST}    - $1 ($2)"$'\n'
    printf 'FAIL  %-52s %s\n' "$1" "$2"
}

skip() {
    SKIP=$((SKIP + 1))
    SKIPPED_LIST="${SKIPPED_LIST}    - $1 ($2)"$'\n'
    printf 'SKIP  %-52s %s\n' "$1" "$2"
}

# expect_status NAME EXPECTED ACTUAL [EXTRA]
expect_status() {
    local name="$1" expected="$2" actual="$3" extra="${4:-}"
    if [ "$actual" = "$expected" ]; then
        pass "$name" "HTTP $actual${extra:+ | $extra}"
    else
        if [ "$actual" = "000" ]; then
            fail "$name" "esperado $expected, sem resposta (DNS/TLS/timeout)"
        else
            fail "$name" "esperado $expected, recebido $actual${extra:+ | $extra}"
        fi
    fi
}

json_escape() {
    # escape mínimo de string JSON (caminho sem jq)
    printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

login_body() {
    if [ "$HAS_JQ" -eq 1 ]; then
        jq -n --arg e "$EMAIL" --arg s "$SENHA" '{email:$e,senha:$s}'
    else
        printf '{"email":"%s","senha":"%s"}' "$(json_escape "$EMAIL")" "$(json_escape "$SENHA")"
    fi
}

printf 'smoke D-001 — alvo: %s (timeout %ss, jq: %s)\n' \
    "$BASE_URL" "$TIMEOUT" "$([ "$HAS_JQ" -eq 1 ] && echo sim || echo nao)"
printf -- '-----------------------------------------------------------------\n'

# ---- 1-3: site e deep links SPA -------------------------------------------
expect_status "1. GET /" \
    "200" "$(http_code GET "$BASE_URL/")"

expect_status "2. GET /pdv (deep link SPA)" \
    "200" "$(http_code GET "$BASE_URL/pdv")"

expect_status "3. GET /estoque (deep link SPA)" \
    "200" "$(http_code GET "$BASE_URL/estoque")"

# ---- 4: API protegida sem token ------------------------------------------
expect_status "4. GET /api/produtos sem token" \
    "401" "$(http_code GET "$BASE_URL/api/produtos")"

# ---- 5: login real -------------------------------------------------------
TOKEN=""
if [ -z "$EMAIL" ] || [ -z "$SENHA" ]; then
    skip "5. POST /api/login" "SKIP: EMAIL/SENHA não informados"
else
    BODY_FILE="$TMPDIR_SMOKE/login.json"
    LOGIN_CODE="$(curl -s -o "$BODY_FILE" -w '%{http_code}' --max-time "$TIMEOUT" \
        -X POST -H 'Content-Type: application/json' \
        --data "$(login_body)" "$BASE_URL/api/login" 2>/dev/null || true)"

    if [ "$LOGIN_CODE" != "200" ]; then
        if [ "$LOGIN_CODE" = "000" ]; then
            fail "5. POST /api/login" "sem resposta (DNS/TLS/timeout)"
        else
            fail "5. POST /api/login" "esperado 200, recebido $LOGIN_CODE"
        fi
    else
        if [ "$HAS_JQ" -eq 1 ]; then
            TOKEN="$(jq -r 'if type=="object" then (.token // "") else "" end' "$BODY_FILE" 2>/dev/null || true)"
        else
            TOKEN="$(grep -o '"token"[[:space:]]*:[[:space:]]*"[^"]*"' "$BODY_FILE" 2>/dev/null \
                | head -n 1 | sed -e 's/.*"token"[[:space:]]*:[[:space:]]*"//' -e 's/"$//' || true)"
        fi

        if [ -n "$TOKEN" ] && [ "$TOKEN" != "null" ]; then
            pass "5. POST /api/login" "HTTP 200 + token presente"
        else
            TOKEN=""
            fail "5. POST /api/login" "HTTP 200 mas corpo sem 'token'"
        fi
    fi
fi

# ---- 6-8: rotas bloqueadas na borda --------------------------------------
expect_status "6. POST /api/usuarios (cadastro bloqueado)" \
    "403" "$(http_code POST "$BASE_URL/api/usuarios" \
        -H 'Content-Type: application/json' --data '{}')"

expect_status "7. POST /api/frete/etiqueta (bloqueado)" \
    "403" "$(http_code POST "$BASE_URL/api/frete/etiqueta" \
        -H 'Content-Type: application/json' --data '{}')"

expect_status "8. POST /api/frete/imprimir (bloqueado)" \
    "403" "$(http_code POST "$BASE_URL/api/frete/imprimir" \
        -H 'Content-Type: application/json' --data '{}')"

# ---- 9: CORS não exposto ------------------------------------------------
# O header só pode ser afirmado numa resposta autenticada; sem token a
# checagem é pulada — não se conclui "origem não exposta" de uma resposta 401.
if [ -z "$TOKEN" ]; then
    skip "9. /api/produtos sem Access-Control-Allow-Origin" \
        "SKIP: requer token (checagem 5 sem credencial)"
else
    HEAD_FILE="$TMPDIR_SMOKE/headers.txt"
    PROD_CODE="$(curl -s -o /dev/null -D "$HEAD_FILE" -w '%{http_code}' \
        --max-time "$TIMEOUT" -H "Authorization: Bearer $TOKEN" \
        "$BASE_URL/api/produtos" 2>/dev/null || true)"

    if [ "$PROD_CODE" = "000" ]; then
        fail "9. /api/produtos sem Access-Control-Allow-Origin" \
            "sem resposta (DNS/TLS/timeout)"
    elif grep -qi '^access-control-allow-origin' "$HEAD_FILE" 2>/dev/null; then
        fail "9. /api/produtos sem Access-Control-Allow-Origin" \
            "header presente (CORS vazando, HTTP $PROD_CODE)"
    else
        pass "9. /api/produtos sem Access-Control-Allow-Origin" \
            "HTTP $PROD_CODE, header ausente"
    fi
fi

# ---- resumo -------------------------------------------------------------
printf -- '-----------------------------------------------------------------\n'
printf 'resumo: %d PASS | %d FAIL | %d SKIP\n' "$PASS" "$FAIL" "$SKIP"

if [ -n "$FAILED_LIST" ]; then
    printf '\nfalhas:\n%s' "$FAILED_LIST"
fi
if [ -n "$SKIPPED_LIST" ]; then
    printf '\npuladas:\n%s' "$SKIPPED_LIST"
fi

if [ "$FAIL" -gt 0 ]; then
    printf '\nRESULTADO: FAIL\n'
    exit 1
fi

if [ "$SKIP" -gt 0 ]; then
    printf '\nRESULTADO: INCONCLUSIVO (pulado) — repita com EMAIL e SENHA\n'
    exit 2
fi

printf '\nRESULTADO: PASS\n'
exit 0
