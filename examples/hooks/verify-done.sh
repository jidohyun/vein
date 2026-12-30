#!/usr/bin/env bash
set -euo pipefail

# Deterministic verify_done hook for vein.
# Stdin JSON (vein_hooks.VerifyDoneRequest):
#   {"lane_id":"...","summary":"...","cwd":"...","artifacts":["..."]}
# Exit 0 allows VerifyDonePass; any non-zero exit blocks lane close via VerifyDoneFail.

exec python3 -c '
import json
import os
import subprocess
import sys

raw = sys.stdin.read()
try:
    req = json.loads(raw) if raw.strip() else {}
except json.JSONDecodeError as exc:
    sys.stderr.write(f"verify_done: invalid JSON input: {exc}\n")
    sys.exit(1)

if not isinstance(req, dict):
    sys.stderr.write("verify_done: input must be a JSON object\n")
    sys.exit(1)

lane_id = str(req.get("lane_id", "")).strip()
summary = str(req.get("summary", "")).strip()
cwd = str(req.get("cwd", "")).strip() or os.getcwd()
artifacts = req.get("artifacts", [])

if not lane_id:
    sys.stderr.write("verify_done: missing lane_id\n")
    sys.exit(1)

if not summary:
    sys.stderr.write(f"verify_done: lane {lane_id} provided empty completion evidence\n")
    sys.exit(1)

if not os.path.isdir(cwd):
    sys.stderr.write(f"verify_done: lane {lane_id} cwd does not exist: {cwd}\n")
    sys.exit(1)

if not isinstance(artifacts, list):
    sys.stderr.write("verify_done: artifacts must be a JSON array\n")
    sys.exit(1)

missing_artifacts = []
for item in artifacts:
    path = str(item).strip()
    if not path:
        continue
    resolved = path if os.path.isabs(path) else os.path.join(cwd, path)
    if not os.path.exists(resolved):
        missing_artifacts.append(path)

if missing_artifacts:
    sys.stderr.write(
        f"verify_done: missing declared artifacts for lane {lane_id}: " + ", ".join(missing_artifacts) + "\n"
    )
    sys.exit(1)

probe = subprocess.run(
    ["git", "-C", cwd, "rev-parse", "--is-inside-work-tree"],
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    text=True,
    check=False,
)
if probe.returncode == 0 and probe.stdout.strip() == "true":
    status = subprocess.run(
        ["git", "-C", cwd, "status", "--porcelain"],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=False,
    )
    if status.returncode != 0:
        sys.stderr.write(f"verify_done: git status failed in {cwd}: {status.stderr.strip()}\n")
        sys.exit(1)
    dirty_lines = [line for line in status.stdout.splitlines() if line.strip()]
    if dirty_lines:
        preview = "; ".join(dirty_lines[:5])
        sys.stderr.write(
            f"verify_done: git working tree is dirty in {cwd} ({len(dirty_lines)} entry/entries): {preview}\n"
        )
        sys.exit(1)

sys.stdout.write(f"verify_done ok: lane={lane_id} cwd={cwd}\n")
'
