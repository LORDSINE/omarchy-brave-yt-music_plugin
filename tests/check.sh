#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "==> Validating manifest..."
omarchy plugin validate "$DIR"

echo "==> Checking shell and python script syntax..."
bash -n "$DIR/launch.sh"
python3 -m py_compile "$DIR/lyrics.py"

echo "==> Checking lyrics helper normalization & bounds..."
python3 - "$DIR/lyrics.py" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("lyrics", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

assert mod.clean_artist("The Script - Topic") == "The Script"
assert mod.clean_title("Hall of Fame (Official Video) | HQ Videoclip") == "Hall of Fame"
art, song = mod.split_artist_title("The Script - Hall Of Fame (Official Audio) | HQ")
assert art == "The Script" and song == "Hall Of Fame"

cleaned = mod.sanitize_lyrics_block("<img src='x'> Hello\x07\nWorld")
assert "<" not in cleaned and ">" not in cleaned and "\x07" not in cleaned

# Unrelated track must be rejected by candidate scoring.
assert mod.score_candidate(
    {"trackName": "Totally Different Song", "artistName": "Someone Else", "plainLyrics": "abc"},
    "Hall of Fame",
    "The Script",
    202,
) < 0
print("Verified lyrics.py cleaning, sanitization, and candidate filtering.")
PY

echo "==> Checking translation JSON..."
jq -e . "$DIR/i18n/en.json" >/dev/null

echo "==> Checking QML plain-text safety..."
# Every Text item owned by Panel.qml should explicitly declare textFormat: Text.PlainText
python3 - "$DIR/Panel.qml" <<'PY'
import re, sys

src = open(sys.argv[1], encoding="utf-8").read()
# Find each `Text {` block (non-greedy up to first nested `{` or matching `}`)
blocks = list(re.finditer(r'\bText\s*\{', src))
assert len(blocks) > 0, "Expected Text items in Panel.qml"
missing = []
for m in blocks:
    start = m.end()
    depth = 1
    i = start
    while i < len(src) and depth > 0:
        if src[i] == '{':
            depth += 1
        elif src[i] == '}':
            depth -= 1
        i += 1
    body = src[start:i-1]
    if "textFormat: Text.PlainText" not in body:
        line = src[:m.start()].count("\n") + 1
        missing.append(line)
assert not missing, f"Text blocks missing textFormat: Text.PlainText at lines: {missing}"
print(f"Verified {len(blocks)} Text blocks all set textFormat: Text.PlainText.")
PY

echo "==> Running unit tests..."
node "$DIR/tests/model.test.mjs"

echo "==> All checks passed!"
