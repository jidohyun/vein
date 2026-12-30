---
name: design-principles
description: Durable engineering and product principles for vein. Consult before every architectural decision, interface change, or tradeoff.
---

# vein Design Principles

These seven principles resolve design tradeoffs across the entire codebase. When an idea conflicts with a principle, reject or redesign the idea rather than adding a workaround.

## 1. Spec before code, journal equals trace

Every orchestration state transition (lead/lane lifecycle, turn serialization, done-claim, objection, pause, human takeover, permission approval, crash recovery) is modeled in `spec/Vein.tla` and checked by `tla-blood` before implementation. The runtime append-only NDJSON event journal (`journal.ndjson`) uses the exact schema accepted by `tla-blood -trace` so tests and live runs are verified against the specification.

## 2. Structure over prompts

Safety and operational guarantees (read-only boundaries, no messages while paused or under human takeover, verified close only, serialized turns) are enforced by the daemon state machine, Blood package capabilities (`caps`), ACP permission callbacks, and deterministic CLI hooks. Never rely on system prompt rules to enforce invariants.

## 3. Protocol first, never PTY scraping

Harness communication uses structured protocols only: Agent Client Protocol (ACP) over stdio, declarative CLI stream-json/NDJSON, and local IPC/MCP. Terminal emulation, screen scraping, status-bar string matching, and keystroke injection are explicitly out of scope.

## 4. Harness-agnostic 2-tier control plane

`vein` implements the 2-tier Dori model (one Lead session orchestrating N Worker Lanes) without coupling either tier to any specific agent runtime. Any configured harness (`agy`, `mori`, `claude`, `codex`, `omo`, or custom) can serve as the Lead or as a Worker Lane. All lane control flows through one unified surface (`vein mcp` and `vein` CLI) backed by the daemon.

## 5. Pure core, minimal capabilities

`pkg/vein_core` declares `caps: []` in `package.blood` so Blood's compiler forbids I/O, network, process spawning, and clock access inside the state reducer. All side effects live in thin boundary packages (`vein_journal`, `vein_harness`, `vein_channel`, `vein_hooks`, `vein_ipc`).

## 6. Zero idle tax, crash-safe by replay

Idle lanes do not keep resident heavyweight processes running. ACP harnesses suspend after an idle timeout and resume by `sessionId`; CLI harnesses run on-demand per turn using session resume flags. If the daemon dies at any point, replaying `journal.ndjson` restores consistent state with zero lost queued turns and zero phantom active turns.

## 7. Thin core, domain rules in hooks

Team-specific formatting rules, PR policy checks, and custom approval logic do not belong in the core binary. The core exposes three deterministic CLI hook points (`verify_done`, `pre_post`, `on_permission`) with clean JSON stdin/stdout contracts and exit-code semantics.
