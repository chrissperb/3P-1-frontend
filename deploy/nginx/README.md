---
type: runbook
id: D-001-T4-T12-nginx
title: Borda nginx da API — arquivos, geração do segredo e verificação
status: ready-for-review
owner: sofia-security
gate: helena-techlead
created: 2026-11-27
spec: docs/specs/D-001-aws-cicd.md
---

# nginx de borda (T4 + T12)

Este diretório contém **só configuração de borda**. Nenhum código de aplicação é
alterado aqui.

| Arquivo | Vai para | Versionado | Contém segredo |
|---|---|---|---|
| `borbolelala.conf` | `/etc/nginx/conf.d/borbolelala.conf` | sim | não |
| `origin_verify.map` | `/etc/nginx/conf.d/origin_verify.map` | sim, **como placeholder** | não |

O `origin_verify.map` versionado é um placeholder **fail-closed** (`default 0`):
sem valor válido, tudo recebe `444`. Em produção o user-data o **sobrescreve**
com o valor real antes de subir o nginx.

## Por que include e não variável de ambiente

nginx não interpola variáveis de ambiente em diretivas (o `env` do nginx.conf só
repassa env para os workers; não serve para `map`/`set`). As alternativas seriam
`envsubst` no boot ou módulo Lua — ambos adicionam peça móvel sem ganho. Então:

- o user-data lê o SSM Parameter Store SecureString `/borbolelala/origin-verify`
  (permissão `ssm:GetParameter` no instance profile);
- escreve o arquivo com `install -m 0640 -o root -g root`;
- roda `nginx -t && systemctl reload nginx`.

O **mesmo** valor é configurado como custom header `X-Origin-Verify` no origin da
distribuição CloudFront (T7). Um lado sem o outro = 444 em tudo.

```bash
# trecho do user-data (T4)
VALUE="$(aws ssm get-parameter --name /borbolelala/origin-verify \
          --with-decryption --query Parameter.Value --output text --region us-east-2)"
umask 077
cat > /etc/nginx/conf.d/origin_verify.map <<EOF
map \$http_x_origin_verify \$origin_ok {
    default 0;
    "$VALUE" 1;
}
EOF
chown root:root /etc/nginx/conf.d/origin_verify.map
chmod 0640 /etc/nginx/conf.d/origin_verify.map
nginx -t && systemctl reload nginx
unset VALUE
```

Cuidados:

- **Extensão `.map`, não `.conf`.** O `nginx.conf` da distro faz
  `include /etc/nginx/conf.d/*.conf`. Se o arquivo gerado for `.conf`, ele é
  incluído duas vezes (auto-include + include explícito) e o nginx morre com
  `duplicate map`.
- **Não logar `$VALUE`.** Sem `set -x` no user-data, sem `echo` do valor.
- Rotação do segredo: atualizar o param SSM **e** o header no CloudFront na mesma
  janela; regerar o map e `systemctl reload nginx`. Durante a janela, requisições
  com o valor antigo recebem 444 — atualize CloudFront primeiro, nginx depois.

## O que o arquivo faz

1. `X-Origin-Verify` ausente/errado → **444** (fecha a conexão sem resposta).
   `map` + um único `if (...) { return 444; }` — a forma de `if` considerada
   segura (rewrite phase, só `return`).
2. `403` em `^/api/usuarios/?$` e `^/api/frete/(etiqueta|imprimir)/?$`
   (case-insensitive, porque o router do Express é case-insensitive).
3. `/api/` → `proxy_pass http://127.0.0.1:3000`, `proxy_read_timeout 60s`,
   `Access-Control-Allow-*` removidos, `Cache-Control: no-store`,
   `X-Origin-Verify` removido antes de chegar na aplicação.
4. `/health` local (`200 ok`) e **todo o resto 404** — inclusive `/` e
   `/api-docs` (o Swagger não é publicado).
5. Rate limit `30 r/s`, `burst=60`, `429`.
6. Log sem headers e sem query string; `server_tokens off`.

## Rate limit: leia antes de anunciar

Com CloudFront na frente, `$binary_remote_addr` é o **IP da borda** do CloudFront,
não o do cliente. Logo:

- o limite é **por edge**, não por usuário/IP real;
- um edge movimentado pode limitar clientes legítimos dele;
- um atacante distribuído por N edges obtém ~N × 30 r/s.

Aceitável para audiência fechada neste go-live. **Não** usar
`$http_x_forwarded_for` como chave: o valor mais à esquerda é controlado pelo
cliente (bypass trivial). Se um dia for preciso limite por cliente real, a chave
tem que vir de `CloudFront-Viewer-Address` com validação — decisão separada.

## Logs

`/var/log/nginx/borbolelala_access.log` e `borbolelala_error.log`, coletados pelo
CloudWatch agent (`/var/log/nginx/*.log`, retenção 7 dias). Formato:

```
$remote_addr - $remote_user [$time_local] "$request_method $uri $server_protocol"
$status $body_bytes_sent $request_time upstream=$upstream_status urt=$upstream_response_time
```

`$uri` não carrega query string e nenhum header é logado (sem `Authorization`,
`Cookie`, `X-Origin-Verify`).

## Verificação (no host, via SSM Session Manager)

```bash
# 1. sintaxe + mapa carregado
nginx -t

# 2. origem protegida (deve fechar sem resposta; curl exit 52)
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1/api/produtos ; echo "exit=$?"

# 3. com o header correto: nginx vivo, mapa correto
curl -s -H "X-Origin-Verify: $(aws ssm get-parameter --name /borbolelala/origin-verify \
  --with-decryption --query Parameter.Value --output text --region us-east-2)" \
  http://127.0.0.1/health            # esperado: ok

# 4. bloqueios (esperado 403)
for p in /api/usuarios /api/frete/etiqueta /api/frete/imprimir; do
  curl -s -o /dev/null -w "$p -> %{http_code}\n" -X POST \
    -H "X-Origin-Verify: <valor>" "http://127.0.0.1$p"
done

# 5. cotação continua liberada (esperado 200/4xx da app, nunca 403 do nginx)
curl -s -o /dev/null -w '%{http_code}\n' -X POST -H "X-Origin-Verify: <valor>" \
  -H 'Content-Type: application/json' -d '{}' http://127.0.0.1/api/frete
```

Em dev, sem host: `docker run --rm -v "$PWD/deploy/nginx:/etc/nginx/conf.d:ro"
nginx:alpine nginx -t` (o placeholder fail-closed passa; nada é servido).

## Limites deste arquivo (risco aceito, ADR-002)

- As três rotas continuam **sem authz no código**. Quem alcançar `127.0.0.1:3000`
  (SSM, processo local, outro serviço no host) contorna o bloqueio.
- Correção definitiva: `verificarToken` + papel admin em `/api/usuarios` e
  `/api/frete/{etiqueta,imprimir}`, e remoção do `role` do body no
  `UsuarioService`. Fora do escopo "zero alteração de aplicação" — follow-up
  obrigatório.
- `/health` não é publicado pelo CloudFront (o behavior `/api/*` é o único que
  aponta para a EC2); serve para checagem local no host.
