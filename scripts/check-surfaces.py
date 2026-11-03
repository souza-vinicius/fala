#!/usr/bin/env python3
"""Surfaces import only the public types."""

import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parents[1]
surfaces = root / "src" / "surfaces"
banned_headers = (
    "internal.hpp",
    "ports.hpp",
    "engine.hpp",
    "root.hpp",
    "seams.hpp",
    "limits.hpp",
)
banned_words = (
    "State",
    "Audio",
    "Speech",
    "Pasteboard",
    "Field",
    "Phase",
    "Tray",
    "Deps",
)
banned_copy = ("ditado", "Colar", "iCloud")
bad = []

for path in sorted(surfaces.rglob("*")):
    if path.suffix not in {".hpp", ".cpp"}:
        continue
    for lineno, line in enumerate(path.read_text().splitlines(), 1):
        rel = f"{path.relative_to(root)}:{lineno}"
        if line.strip().startswith("#include") and "fala/" in line and "fala/public.hpp" not in line:
            bad.append(f"{rel} include fora de public.hpp")
        for header in banned_headers:
            if header in line:
                bad.append(f"{rel} {header}")
        for word in banned_words:
            if re.search(rf"\b{word}\b", line):
                bad.append(f"{rel} {word}")
        for token in banned_copy:
            if token in line:
                bad.append(f"{rel} {token}")

if bad:
    print("\n".join(bad), file=sys.stderr)
    sys.exit(1)

for path in sorted(surfaces.rglob("*")):
    if path.suffix not in {".hpp", ".cpp"}:
        continue
    text = path.read_text()
    name = path.name
    if name.startswith("window") and ("gesture" in text or "cola" in text):
        bad.append(f"{path.relative_to(root)} janela com gesto ou cola")
    if name.startswith("shortcut") and "cola" in text:
        bad.append(f"{path.relative_to(root)} atalho com cola")
    if name.startswith("gate") and "gesture" in text:
        bad.append(f"{path.relative_to(root)} primeiras telas com gesto")

if bad:
    print("\n".join(bad), file=sys.stderr)
    sys.exit(1)

print("surfaces ok. public types only.")
