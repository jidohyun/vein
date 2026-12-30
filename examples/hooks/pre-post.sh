#!/usr/bin/env bash
set -euo pipefail

# Deterministic pre_post hook for vein.
# Stdin JSON (vein_hooks.PrePostRequest):
#   {"channel_id":"...","thread_id":"...","lane_id":"...","text":"..."}
# Stdout JSON on exit 0 (vein_hooks.PrePostResponse):
#   {"text":"..."}
# Non-zero exit rejects the outbound message without crashing the daemon.

exec python3 -c '
import json
import re
import sys

raw = sys.stdin.read()
try:
    req = json.loads(raw) if raw.strip() else {}
except json.JSONDecodeError as exc:
    sys.stderr.write(f"pre_post: invalid JSON input: {exc}\n")
    sys.exit(1)

if not isinstance(req, dict) or "text" not in req:
    sys.stderr.write("pre_post: missing required text field\n")
    sys.exit(1)

text = str(req["text"])

SECRET_PATTERNS = [
    ("slack bot/user token", re.compile(r"\bxox[baprs]-[A-Za-z0-9-]{10,}\b")),
    ("slack app token", re.compile(r"\bxapp-[A-Za-z0-9-]{10,}\b")),
    ("anthropic/openai key", re.compile(r"\bsk-(?:ant|proj|live|test)-[A-Za-z0-9_-]{12,}\b")),
    ("github token", re.compile(r"\bgh[pousr]_[A-Za-z0-9]{20,}\b")),
    ("aws access key", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
    ("private key block", re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----")),
]

for label, pattern in SECRET_PATTERNS:
    if pattern.search(text):
        sys.stderr.write(f"pre_post: blocked outbound message containing potential {label}\n")
        sys.exit(1)

# Normalize em dash (U+2014) and en dash (U+2013) to ASCII hyphen spacing.
cleaned = text.replace(" \u2014 ", " - ").replace("\u2014", " - ")
cleaned = cleaned.replace(" \u2013 ", " - ").replace("\u2013", "-")
cleaned = "\n".join(line.rstrip() for line in cleaned.splitlines()).strip()

if not cleaned:
    sys.stderr.write("pre_post: outbound message is empty after normalization\n")
    sys.exit(1)

sys.stdout.write(json.dumps({"text": cleaned}, ensure_ascii=False) + "\n")
'
