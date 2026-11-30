---
type: runbook
id: crew-handoff-protocol
status: active
owner: marina-pm
created: 2026-11-30
---

# Protocolo de handoff — verificação independente

Aplicado em 2026-11-30 (patch P3 da retro, aprovado pelo usuário).

## Regras

- Todo receipt novo (a partir de 2026-11-30) declara `executed_by` e
  `verified_by`; devem ser diferentes. Quem executa não verifica nem aprova
  o próprio trabalho. Verificação independente é obrigatória antes de fechar.
- Ação destrutiva (terminar recurso, apagar dado, rotacionar credencial)
  exige bloco `destructive:` com `approved_by` e `approval_quote` — a citação
  literal da aprovação humana. Sem isso, a ação não é considerada autorizada.
- Validador: `python3 tools/check-handoffs.py` (exit 0 = receipts conformes).
- Exemplos: `.crew/templates/handoff.md` (local, gitignored por T-004).

## Por que em `docs/`

`AGENTS.md` e `.crew/` estão no `.gitignore` desde T-004. Versionar aqui mantém
a regra no repositório sem reverter T-004.
