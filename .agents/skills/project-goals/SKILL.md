---
name: project-goals
description: Measurable success criteria and deterministic eval gates for vein and every subsystem. Use to decide whether work is complete and whether changes improve the system.
---

# vein Project Goals and Eval Gates

Nothing is done until its measurable gate passes with recorded command output.

## Overall Project Goals

1. **Single native binary**: `blood build` produces one `vein` executable with zero external runtime dependencies (no Node, Bun, Python, or external database server required at runtime).
2. **5-minute onboarding**: A new user clones or installs `vein`, writes one config file (`vein.json` or `vein.toml`), and connects Slack or Discord to at least one harness (`agy`, `claude`, `codex`, `omo`, or `mori`) in under 5 minutes.
3. **Low idle footprint**: With 50 registered idle lanes in state, daemon resident memory stays at or below 50 MB RSS and idle CPU stays below 1%.

## Subsystem Eval Gates

### 1. Formal Specification (`spec/Vein.tla`)
- `tla-blood spec/Vein.tla -config spec/Vein.cfg -workers 4` exits 0 with 0 invariant violations and 0 unexpected deadlocks.
- Model check completes in under 1 second on Apple Silicon.
- Every action in `Next` is reachable (no vacuous transitions).
- Verified invariants:
  - `SingleActiveTurn`: at most one active turn per session (lead or lane).
  - `NoSendWhenPausedOrTakenOver`: paused or human-taken-over lanes never start turns or auto-close.
  - `VerifiedCloseOnly`: a lane reaches `Closed` only after `verify_done` passes and either lead approval or objection timeout completes.
  - `PermissionBeforeExec`: tools requiring approval never execute before transitioning `PendingApproval -> Approved`.
  - `CrashRecoverable`: daemon crash + replay leaves no phantom running turns and preserves queued inbound messages.

### 2. Core State Machine and Journal (`pkg/vein_core`, `pkg/vein_journal`)
- `pkg/vein_core` builds with `caps: []` and passes `blood check`, `blood test`, and `blood lint`.
- 100% of simulation traces (happy path, concurrent message race, pause/resume, human takeover, done-claim objection, hook failure, permission deny, mid-turn crash replay) pass `tla-blood -trace`.

### 3. Harness Adapters (`pkg/vein_harness`)
- ACP adapter passes live round-trip against `agy acp`: `initialize` -> `session/new` -> turn -> suspend -> `session/resume` (or `session/load`) -> second turn.
- Declarative CLI/NDJSON adapter passes live or deterministic stub round-trip for at least 2 real presets (`claude`, `codex`, `omo`).
- Injecting 10 concurrent inbound messages to the same thread yields 0 overlapping turns and preserves FIFO order.

### 4. Messenger Channels (`pkg/vein_channel`)
- Slack (Socket Mode) and Discord (Gateway) adapters handle inbound mention/thread events, typing indicators, threaded replies, and permission approval callbacks.
- Daemon internal routing overhead (event received -> adapter dispatch) is under 500 ms.
- Reconnect replay produces 0 duplicate turns (idempotent event deduplication by message ID).

### 5. Deterministic Hooks (`pkg/vein_hooks`)
- Non-zero exit from `verify_done` blocks lane close 100% of the time and transitions the lane back with the failure reason.
- Deny decision from `on_permission` blocks tool execution 100% of the time.
- `pre_post` transforms or rejects outbound messages deterministically without crashing the daemon.

### 6. Control Plane (`pkg/vein_ipc`, `app/vein`)
- Both `vein mcp` (stdio MCP server) and `vein <subcommand>` CLI execute `lane_launch`, `lane_send`, `lane_status`, `lane_pause`, `lane_resume`, `lane_claim_done`, `lane_object_done`, `lane_close`, and `messenger_reply` against a live daemon.
- `blood check`, `blood test`, `blood lint`, and `blood build --release` all exit 0 cleanly.
