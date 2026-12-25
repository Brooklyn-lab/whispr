#!/usr/bin/env python3
"""Replacement dictionary for words Whisper gets wrong. CLI: `vibe fix`."""

import json
import os
import re
import sys
import unicodedata
from pathlib import Path

PATH = Path(__file__).resolve().parent.parent / ".vibe.fixes.json"
APOSTROPHES = "'’ʼ"
USAGE = 'Usage: vibe fix                    list replacements\n' \
        '       vibe fix "heard" "correct"  add or change one\n' \
        '       vibe fix -d "heard"         delete one'


def _key(text):
    text = " ".join(unicodedata.normalize("NFC", text).lower().split())
    return re.sub(f"[{APOSTROPHES}]", "'", text)


def load(path=PATH):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return {}


def save(fixes, path=PATH):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(fixes, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, path)


def apply(text, fixes):
    """Replace whole words, ignoring case, in one pass so results are not replaced again."""
    if not fixes:
        return text

    def pattern(key):
        return re.escape(key).replace("\\ ", r"\s+").replace("'", f"[{APOSTROPHES}]")

    words = "|".join(pattern(k) for k in sorted(fixes, key=len, reverse=True))
    edge = rf"[\w{APOSTROPHES}]"

    def replace(match):
        found, new = match.group(), fixes[_key(match.group())]
        return new[:1].upper() + new[1:] if found[:1].isupper() else new

    text = unicodedata.normalize("NFC", text)
    return re.sub(rf"(?<!{edge})(?:{words})(?!{edge})", replace, text, flags=re.IGNORECASE)


def main(args):
    fixes = load()
    if not args:
        for heard, correct in sorted(fixes.items()):
            print(f"{heard} → {correct}")
        if not fixes:
            print("No replacements yet.\n" + USAGE)
    elif len(args) == 2 and args[0] == "-d":
        if fixes.pop(_key(args[1]), None) is None:
            sys.exit(f"Not found: {args[1]}")
        save(fixes)
        print(f"Deleted: {args[1]}")
    elif len(args) == 2 and not args[0].startswith("-") and all(a.strip() for a in args):
        heard, correct = _key(args[0]), unicodedata.normalize("NFC", args[1].strip())
        fixes[heard] = correct
        save(fixes)
        print(f"{heard} → {correct}")
    else:
        sys.exit(USAGE)


if __name__ == "__main__":
    main(sys.argv[1:])
