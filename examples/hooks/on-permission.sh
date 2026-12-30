#!/usr/bin/env bash
set -euo pipefail

# Deterministic on_permission policy gate hook for vein.
# Stdin JSON (vein_hooks.PermissionHookRequest):
#   {"lane_id":"...","session_id":"...","tool_call_id":"...","tool_name":"...",
#    "kind":"...","title":"...","locations":[...],"raw_input_json":"...","options":[...]}
# Stdout JSON on exit 0 (vein_hooks.PermissionHookResponse):
#   {"decision":"allow"|"deny"|"ask","reason":"..."}
# vein_hooks fails closed (Deny) on any non-zero exit or malformed response.

exec python3 -c '
import json
import re
import sys

raw = sys.stdin.read()
try:
    req = json.loads(raw) if raw.strip() else {}
except json.JSONDecodeError as exc:
    sys.stderr.write(f"on_permission: invalid JSON input: {exc}\n")
    sys.exit(1)

if not isinstance(req, dict):
    sys.stderr.write("on_permission: input must be a JSON object\n")
    sys.exit(1)

tool_name = str(req.get("tool_name", "")).strip().lower()
kind = str(req.get("kind", "")).strip().lower()
title = str(req.get("title", "")).strip()
raw_input_json = str(req.get("raw_input_json", ""))
locations = req.get("locations", [])
if not isinstance(locations, list):
    locations = []

combined = " ".join([title, raw_input_json] + [str(loc) for loc in locations])

DENY_PATTERNS = [
    ("destructive root/home deletion", re.compile(r"\brm\s+-[A-Za-z]*r[A-Za-z]*f[A-Za-z]*\s+(/|~|\$HOME)\b")),
    ("force push", re.compile(r"\bgit\s+push\b[^\n]*(?:--force|-f)\b")),
    ("hard reset", re.compile(r"\bgit\s+reset\s+--hard\b")),
    ("piped remote shell execution", re.compile(r"\b(?:curl|wget)\b[^\n]*\|\s*(?:sh|bash|zsh)\b")),
    ("raw disk overwrite", re.compile(r"\b(?:mkfs|dd\s+if=)\b")),
]

SENSITIVE_PATH_PATTERN = re.compile(
    r"(?:^|[/\s\"])(?:\.env(?:\.[^/\s\"]+)?|\.ssh(?:/|$)|id_rsa|id_ed25519|/etc/shadow|/etc/sudoers)"
)

for label, pattern in DENY_PATTERNS:
    if pattern.search(combined):
        sys.stdout.write(
            json.dumps({"decision": "deny", "reason": f"blocked by policy: {label}"}) + "\n"
        )
        sys.exit(0)

if SENSITIVE_PATH_PATTERN.search(combined):
    sys.stdout.write(
        json.dumps({"decision": "deny", "reason": "blocked by policy: sensitive credential path"}) + "\n"
    )
    sys.exit(0)

READ_ONLY_TOOLS = {
    "read_file",
    "list_dir",
    "grep_search",
    "find_by_name",
    "lane_status",
}
READ_ONLY_KINDS = {"read", "search"}

if tool_name in READ_ONLY_TOOLS or kind in READ_ONLY_KINDS:
    sys.stdout.write(
        json.dumps({"decision": "allow", "reason": f"read-only tool {tool_name or kind} allowed"}) + "\n"
    )
    sys.exit(0)

label = tool_name or kind or "unknown"
sys.stdout.write(
    json.dumps(
        {
            "decision": "ask",
            "reason": f"tool {label} requires owner approval",
        }
    )
    + "\n"
)
'
