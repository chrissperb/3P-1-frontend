---
type: adr
id: ADR-002
title: Bloqueio de rotas sensíveis na borda (nginx), não em middleware
status: aceito
date: 2026-11-27
owner: techlead-helena
deciders: [helena-techlead, sofia-security, marina-pm]
supersedes: null
spec: D-001
---

# ADR-002 — Bloqueio de rotas sensíveis na borda, não no código

## Contexto

Três rotas do backend estão **sem autorização** no código e são perigosas se
expostas à internet:

| Rota | Risco |
|---|---|
| `POST /api/usuarios` | cadastro público; `UsuarioService` aceita `role` do corpo → **escalada para admin** |
| `POST /api/frete/etiqueta` | compra de etiqueta na SuperFrete: **faturável e irreversível** |
| `POST /api/frete/imprimir` | impressão vinculada à etiqueta paga |

Restrições vigentes: **zero alteração de código de aplicação** em 48 h e nenhum
ambiente de staging para revalidar a suíte após mexer em `routes/`.

## Decisão

Bloquear as três rotas **no `nginx`**, com `403` e regex case-insensitive,
**antes** do `proxy_pass` para o Node:

```nginx
location ~* ^/api/usuarios/?$                 { return 403; }
location ~* ^/api/frete/(etiqueta|imprimir)/?$ { return 403; }
```

Complementos obrigatórios do mesmo controle: `merge_slashes on` (fecha
`/api//usuarios`), `if ($origin_ok = 0) { return 444; }` (só o CloudFront alcança,
via `X-Origin-Verify`), SG aceitando **apenas** o prefix list
`com.amazonaws.global.cloudfront.origin-facing` e ausência de porta 22.

## Alternativas

| Alternativa | Por que não |
|---|---|
| `verificarToken` + `apenasAdmin` nas rotas | **Correção definitiva**, mas viola a restrição de não alterar código e exigiria nova rodada de testes no prazo |
| AWS WAF no CloudFront | US$ 5+/mês por WebACL + regras; mais uma peça para configurar e depurar em 2 dias |
| API Gateway com rotas explícitas | Exige enumerar todas as rotas (frágil) e adiciona um componente de rede |
| Desligar as rotas removendo o `require` no `server.js` | Alteração de código, efeito colateral em testes e no Swagger |

## Consequências

**Positivas**
- Efeito imediato, **custo US$ 0**, reversível por configuração, sem tocar em
  `controllers/`, `routes/` ou `services/`, sem risco de regressão nos 68 testes.
- Vale para **qualquer método** e para variações de caixa e barra final.
- Fail-closed: sem o header de origem, o nginx responde `444` (não serve nada).

**Negativas**
- O bloqueio é de **borda**, não de aplicação: quem alcançar `127.0.0.1:3000`
  (SSM Session Manager, processo local) **não** é bloqueado.
- Duas fontes de verdade (código e nginx) que podem divergir em um rename de rota.
- Se o `nginx.conf` não for reaplicado após mudança, a proteção fica defasada
  (não há deploy automático de config — ver ressalva R11 do gate).

**Custo**: US$ 0 (nginx já é necessário para o proxy).

**Dívida técnica (registrada, com follow-up obrigatório)**
- Adicionar `verificarToken` e `apenasAdmin` em `/api/usuarios` e
  `/api/frete/{etiqueta,imprimir}` — correção definitiva, tarefa de código
  pós-go-live.
- Enquanto isso, o `nginx.conf` é a **segunda** barreira, nunca a única: o SG
  restrito ao prefix list do CloudFront é a primeira.

**Consequência de segurança**
- Reduz o risco de **prejuízo financeiro irreversível** (etiqueta paga) e de
  **escalada de privilégio** (auto-cadastro como admin) sem alterar o código.
- Não elimina a vulnerabilidade: ela permanece no binário. O risco residual é
  aceito explicitamente pelo usuário (aceite escrito U7 do spec D-001) e limitado
  pela topologia (origem inalcançável fora do CloudFront e do SSM).
- `POST /api/frete` (cotação) continua liberado de propósito: o PDV depende dele e
  a chamada é gratuita; ainda assim, atinge a API de produção da SuperFrete com
  token real — risco aceito e monitorado.

## Status

**Aceito** em 2026-11-27. Revisão obrigatória quando a correção de authz entrar no
código — nesse momento este ADR passa a `substituído`.
