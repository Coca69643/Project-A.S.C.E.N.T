#!/usr/bin/env python3
"""Checagem estática leve do código Dart (usável sem o SDK do Flutter).

Valida:
  * balanceamento de {}, (), [] respeitando strings e comentários;
  * imports `package:project_ascent/...` resolvem para arquivos existentes;
  * proibição de `dynamic`, `dart:mirrors` e — na camada de simulação
    (lib/game/**) — `dart:math` (determinismo AOT ARM64);
  * arquivo termina com newline.

Não substitui `flutter analyze`; complementa em ambientes sem toolchain.
"""
from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LIB = ROOT / "lib"

FAILURES: list[str] = []


def strip_strings_and_comments(src: str) -> str:
    out: list[str] = []
    i = 0
    n = len(src)
    while i < n:
        c = src[i]
        nxt = src[i + 1] if i + 1 < n else ""
        if c == "/" and nxt == "/":
            while i < n and src[i] != "\n":
                i += 1
        elif c == "/" and nxt == "*":
            i += 2
            while i + 1 < n and not (src[i] == "*" and src[i + 1] == "/"):
                i += 1
            i += 2
        elif c == "'" or c == '"':
            quote = c
            triple = src[i : i + 3] == quote * 3
            out.append(" " * (3 if triple else 1))
            i += 3 if triple else 1
            while i < n:
                if src[i] == "\\":
                    out.append("  ")
                    i += 2
                    continue
                if triple and src[i : i + 3] == quote * 3:
                    out.append("   ")
                    i += 3
                    break
                if not triple and src[i] == quote:
                    out.append(" ")
                    i += 1
                    break
                if src[i] == "\n" and not triple:
                    out.append("\n")
                    i += 1
                    continue
                out.append(" " if src[i] != "\n" else "\n")
                i += 1
        elif c == "$" and nxt == "{":
            # interpolação dentro de string já tratada? strings são
            # apagadas inteiras, então $ só aparece fora de string.
            out.append(c)
            i += 1
        else:
            out.append(c)
            i += 1
    return "".join(out)


def check_balance(path: Path) -> None:
    code = strip_strings_and_comments(path.read_text(encoding="utf-8"))
    pairs = {")": "(", "]": "[", "}": "{"}
    stack: list[tuple[str, int]] = []
    for line_no, line in enumerate(code.splitlines(), 1):
        for ch in line:
            if ch in "([{":
                stack.append((ch, line_no))
            elif ch in ")]}":
                if not stack or stack[-1][0] != pairs[ch]:
                    FAILURES.append(
                        f"{path}: delimitador desbalanceado '{ch}' na linha {line_no}"
                    )
                    return
                stack.pop()
    if stack:
        ch, ln = stack[-1]
        FAILURES.append(f"{path}: delimitador '{ch}' aberto na linha {ln} nunca fecha")


def check_content(path: Path) -> None:
    src = path.read_text(encoding="utf-8")
    code = strip_strings_and_comments(src)
    rel = path.relative_to(ROOT)
    if not src.endswith("\n"):
        FAILURES.append(f"{rel}: arquivo não termina com newline")
    for token in ("dynamic", "dart:mirrors"):
        if token in code:
            FAILURES.append(f"{rel}: token proibido '{token}' presente")
    if str(rel).startswith("lib/game/") and "dart:math" in code:
        FAILURES.append(
            f"{rel}: dart:math proibido na simulação (determinismo AOT) — use Mathx"
        )
    for line in code.splitlines():
        s = line.strip()
        if "package:project_ascent/" in s:
            pkg = s.split("package:project_ascent/", 1)[1]
            target = pkg.split("'")[0].split(" ")[0].rstrip(";")
            if " as " in pkg.split("'")[0]:
                target = pkg.split("'")[0].split(" as ")[0]
            candidate = LIB / target
            if not candidate.exists():
                FAILURES.append(f"{rel}: import inexistente package:project_ascent/{target}")


def main() -> int:
    dart_files = [
        p
        for p in list(LIB.rglob("*.dart")) + list((ROOT / "test").rglob("*.dart"))
        if p.exists()
    ]
    if not dart_files:
        print("nenhum arquivo Dart encontrado")
        return 1
    for path in sorted(dart_files):
        check_balance(path)
        check_content(path)
    if FAILURES:
        print(f"FALHAS ({len(FAILURES)}):")
        for f in FAILURES:
            print("  -", f)
        return 1
    print(f"OK — {len(dart_files)} arquivos Dart checados (balanceamento, imports, política)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
