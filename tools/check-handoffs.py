#!/usr/bin/env python3
"""Valida receipts de crew: executor ≠ verificador e aprovação destrutiva.

Uso: python3 tools/check-handoffs.py [--root /caminho/do/repo]
Receipts sem `date` ou com data anterior a 2026-11-30 são ignorados
(receipts históricos, criados antes da regra).
"""
import argparse
import pathlib
import re
import sys

CUTOFF = '2026-11-30'
# Emitidos por subagentes antes do patch P3, na mesma data.
LEGACY_IDS = {'SEC-T005-SIGNOFF', 'V1-DEPLOY-READY', 'V2-SMOKE-VERIFY'}


def frontmatter(text):
    if not text.startswith('---\n'):
        return None
    end = text.find('\n---', 4)
    if end < 0:
        return None
    return text[4:end]


def field(fm, name):
    m = re.search(r'^\s*' + re.escape(name) + r':\s*(.*)$', fm, re.M)
    return m.group(1).strip() if m else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=str(pathlib.Path(__file__).resolve().parent.parent))
    args = ap.parse_args()
    root = pathlib.Path(args.root)
    errors = []
    checked = 0
    for p in sorted((root / '.crew' / 'handoffs').glob('*.md')):
        fm = frontmatter(p.read_text(encoding='utf-8', errors='replace'))
        if fm is None:
            continue
        date = field(fm, 'date')
        rid = field(fm, 'id')
        if not date or date < CUTOFF or rid in LEGACY_IDS:
            continue
        checked += 1
        name = p.relative_to(root)
        executed = field(fm, 'executed_by')
        verified = field(fm, 'verified_by')
        if not executed:
            errors.append(f'{name}: falta executed_by')
        if not verified:
            errors.append(f'{name}: falta verified_by')
        if executed and verified and executed == verified:
            errors.append(f'{name}: executed_by == verified_by')
        if re.search(r'^destructive:\s*$', fm, re.M):
            if not field(fm, 'approved_by'):
                errors.append(f'{name}: ação destrutiva sem approved_by')
            if not field(fm, 'approval_quote'):
                errors.append(f'{name}: ação destrutiva sem approval_quote')
    if errors:
        for e in errors:
            print('ERRO: ' + e, file=sys.stderr)
        print(f'{len(errors)} erro(s) em {checked} receipt(s)', file=sys.stderr)
        return 1
    print(f'{checked} receipt(s) conformes')
    return 0


if __name__ == '__main__':
    sys.exit(main())
