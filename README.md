# vein

`vein` is a formally verified, harness-agnostic 2-tier (Lead + Lanes) messenger-to-agent orchestrator written in Blood (`0.0.26`) and verified with `tla-blood`.

Slack Socket Mode and Discord Gateway connect to one native binary. A Lead agent dispatches and supervises N Worker Lanes across `agy`, `mori`, `claude`, `codex`, and `omo` over structured protocols, while every state transition is constrained by a TLA+ specification and recorded in a directly verifiable `journal.ndjson`.

## Architecture

```text
  Slack (Socket Mode) / Discord (Gateway v10)
                      |
                      v  pure-Blood TLS 1.3 + http.WsConn + REST
            +--------------------------------------------------+
            |                   vein daemon                    |
            |                                                  |
            |  +--------------------------------------------+  |
            |  | pkg/vein_core  (caps: [], pure reducer)    |  |
            |  | 24 Vein.tla actions, 6 safety invariants   |  |
            |  +---------------------+----------------------+  |
            |                        |                         |
            |       +----------------+----------------+        |
            |       v                                 v        |
            |  journal.ndjson                  Deterministic   |
            |  (== tla-blood -trace)           CLI Hooks:      |
            |  + atomic snapshot.json          - verify_done   |
            |                                  - pre_post      |
            |  Unix socket (0o600, UID auth)   - on_permission |
            +---------+----------------------------+-----------+
                      |                            |
       +--------------+--------------+             v
       | vein mcp (stdio, 9 tools)   |       Tier 1: Lead
       | vein lane / reply / health  |       (ACP or CLI NDJSON)
       +--------------+--------------+             |
                      |                            | controls via vein mcp / CLI
                      v                            v
                +------------------------------------------+
                | Tier 2: Worker Lanes (serialized FIFO)   |
                |  - ACP v1: agy, mori (suspend & resume)  |
                |  - CLI NDJSON: agy, claude, codex, omo   |
                +------------------------------------------+
```

## Why vein

### Three-layer formal verification

1. **Model checking before code**: [`spec/Vein.tla`](spec/Vein.tla) specifies lead and lane lifecycles, FIFO turn serialization, permission gates, pause, human takeover, done-claim verification, objection windows, and crash recovery. `tla-blood` exhaustively checks the bounded state space with zero violations and zero deadlocks.
2. **Compiler-enforced pure core**: [`pkg/vein_core`](pkg/vein_core/package.blood) declares `caps: []`. The Blood compiler forbids filesystem, network, clock, environment, and subprocess access inside state transitions.
3. **Runtime journal equals TLA+ trace**: [`pkg/vein_journal`](pkg/vein_journal) appends every transition to `journal.ndjson` using the exact JSON schema accepted by `tla-blood -trace`. Any live run can be audited against `spec/Vein.tla` with zero translation step.

### Structural properties

- **Zero PTY scraping**: Harnesses speak structured protocols only: ACP JSON-RPC 2.0 over stdio or declarative CLI NDJSON. No terminal emulation, screen scraping, or keystroke injection exists in the codebase.
- **Zero C FFI**: All networking, TLS 1.3, RFC 6455 WebSockets (`http.WsConn`), Unix domain socket IPC, MCP stdio framing, JSON, and TOML parsing run in pure Blood `0.0.26` (`allow_ffi: false`), compiling to a single native binary.
- **Zero idle tax**: Idle ACP harnesses exit after `idle_timeout_secs` and wake on demand via `session/resume` (or `session/load` with replay suppression), re-applying configured `model`, `thought_level`, and `mode`. CLI harnesses spawn per turn with native session-resume flags.
- **Crash-safe replay**: If the daemon stops mid-turn, restarting replays `journal.ndjson`, clears phantom active turns without dropping queued messages or paused/takeover states, and overlays persisted `session_id` metadata from `snapshot.json`.

## Verified Facts

### Formal specification (`spec/Vein.tla` + `spec/Vein.cfg`)

| Metric | Verified Result |
| --- | --- |
| Bounded state space (`Lanes = {"l1", "l2"}`, `MaxQueue = 2`) | `7,506` distinct states (`60,868` generated) |
| Model-check runtime | `15 ms` (`-no-packed`), `< 50 ms` (`-workers 4`) |
| Non-stuttering actions in `Next` | `24` (100% covered by `spec/sample-trace.ndjson`, `53` steps verified) |
| Checked invariants (`0` violations, `0` deadlocks) | `6`: `TypeOK`, `SingleActiveTurn`, `NoSendWhenPausedOrTakenOver`, `VerifiedCloseOnly`, `PermissionBeforeExec`, `CrashRecoverable` |
| Native release binary (`blood build --release`) | `3.0 MB` single Mach-O executable, dynamically linked only against `/usr/lib/libSystem.B.dylib` |
| Workspace test and lint suite | `46/46` tests passed, `0` lint findings |

### Blood package capability boundaries

| Package | Declared `caps` | Responsibility |
| --- | --- | --- |
| `pkg/vein_core` | `[]` | Pure TLA+ state machine, invariants, trace encoder, config validation |
| `pkg/vein_journal` | `[.Fs, .Clock]` | Durable `journal.ndjson` writer, replay, atomic snapshots, TLA+ export, TOML/JSON loader |
| `pkg/vein_hooks` | `[.Process, .Clock, .Fs, .Env]` | Deterministic `verify_done`, `pre_post`, `on_permission` runner with CA env scrubbing |
| `pkg/vein_harness` | `[.Process, .Fs, .Env, .Clock]` | ACP v1 client (`session/resume`, `session/load`, permission callbacks), CLI NDJSON adapter, FIFO turn queue |
| `pkg/vein_channel` | `[.Clock, .Fs, .Net, .Process, .Random, .Scheduler]` | Slack Socket Mode + Web API and Discord Gateway v10 + REST with idempotent event deduplication |
| `pkg/vein_ipc` | `[.Fs, .Net, .Stdio, .Clock]` | `0o600` Unix domain socket IPC with kernel UID check and 9-tool stdio MCP server |
| `app/vein` | `[.Clock, .Env, .Fs, .Net, .Process, .Random, .Scheduler, .Stdio]` | Single binary entrypoint (`daemon`, `mcp`, `init`, `config check`, `verify-trace`, control CLI) |

### Supported harnesses

| Harness | Config `kind` | Config `preset` | Session Persistence |
| --- | --- | --- | --- |
| Antigravity (`agy acp`) | `acp` | `agy` | Cold suspend + `session/resume` (auto-strips CA override env vars) |
| Mori (`mori_acp`) | `acp` | `mori` | Cold suspend + `session/load` with history replay suppression |
| Antigravity CLI | `cli_ndjson` | `agy` | Per-turn `--conversation {{session_id}}` |
| Claude Code | `cli_ndjson` | `claude` | Per-turn `-p --resume {{session_id}} --output-format stream-json --verbose --` |
| OpenAI Codex CLI | `cli_ndjson` | `codex` | Turn 1 `codex exec --json`; Turn 2+ `codex exec resume --json {{session_id}}` |
| OmO (`senpi`) | `cli_ndjson` | `omo` | Per-turn `-p --mode json --session-dir {{session_dir}} --session {{session_id}}` |
| Custom | `acp` or `cli_ndjson` | `""` (set `command`) | Custom `args` and `resume_args` templates |

## 5-Minute Quickstart

### 1. Prerequisites

- Blood `0.0.26` (`blood --version`)
- At least one harness binary on `PATH` (`agy`, `claude`, `codex`, `omo`, or `mori`)
- Optional for trace auditing: `tla-blood`

### 2. Build the native binary

```sh
blood check
blood test
blood lint
blood build --release -o vein vein.main
./vein version
```

### 3. Create and validate a configuration

Generate a starter file with `vein init`, or start from the tested examples:

- [`examples/vein.quickstart.toml`](examples/vein.quickstart.toml): Slack/Discord + `agy` ACP Lead + `claude` CLI Worker
- [`examples/vein.chadori-style.toml`](examples/vein.chadori-style.toml): Slack multi-harness setup (`agy` Lead + `agy`/`claude`/`codex`/`omo` Workers + all 3 deterministic hooks + `read_only`, `workspace_write`, `ask_owner` profiles)

```sh
# Generate a new starter config (TOML or JSON)
./vein init --format toml --out vein.toml

# Validate any config before starting the daemon
./vein config check --config examples/vein.quickstart.toml
./vein config check --config examples/vein.chadori-style.toml
```

### 4. Export channel credentials and run the daemon

```sh
# Slack Socket Mode
export SLACK_BOT_TOKEN="xoxb-..."
export SLACK_APP_TOKEN="xapp-..."

# Or Discord Gateway (enable the discord channel in config)
# export DISCORD_BOT_TOKEN="..."

./vein daemon --config examples/vein.quickstart.toml
```

For local testing without external messenger tokens, start with `--dry-run`:

```sh
./vein daemon --config examples/vein.quickstart.toml --dry-run
```

### 5. Control lanes via CLI or MCP

Every control subcommand resolves the daemon socket in order: `--socket` > `VEIN_SOCKET` > config `socket_path` > `/tmp/vein.sock`.

```sh
./vein health
./vein lane launch --id lane-auth --harness claude-worker --cwd /path/to/repo --brief "Fix token refresh"
./vein lane send --id lane-auth --text "Add a regression test for expired tokens"
./vein lane status --id lane-auth
./vein lane pause --id lane-auth --reason "Reviewing diff"
./vein lane resume --id lane-auth
./vein lane takeover --id lane-auth --reason "Human debugging locally"
./vein lane resume --id lane-auth
./vein lane claim-done --id lane-auth --evidence "All tests pass and diff is committed"
./vein lane object-done --id lane-auth --reason "Missing edge case for empty header"
./vein lane close --id lane-auth --note "Verified and approved"
./vein reply --channel C01234567 --thread 1700000000.000100 --text "lane-auth closed."
```

Run the stdio MCP server for any MCP-capable Lead harness:

```sh
./vein mcp --config examples/vein.quickstart.toml
```

### 6. Verify a live journal against `spec/Vein.tla`

```sh
./vein verify-trace --journal .vein/journal.ndjson --spec spec/Vein.tla
```

## Deterministic Hooks

Domain policy stays outside the core binary in three executable CLI hooks configured under `[hooks]` (`pkg/vein_hooks/types.blood`). Each hook receives one JSON object on `stdin` with `VEIN_HOOK` set in a scrubbed environment (`SSL_CERT_FILE`, `SSL_CERT_DIR`, and `NODE_EXTRA_CA_CERTS` removed).

| Hook | Stdin JSON Fields | Exit `0` Stdout Contract | Non-Zero / Timeout Semantics | Example |
| --- | --- | --- | --- | --- |
| `verify_done` | `lane_id`, `summary`, `cwd`, `artifacts` | Plain text confirmation -> `VerifyDonePass` | `VerifyDoneFail` (blocks `Closed` 100% of the time; stderr becomes failure reason) | [`examples/hooks/verify-done.sh`](examples/hooks/verify-done.sh) |
| `pre_post` | `channel_id`, `thread_id`, `lane_id`, `text` | `{"text": "..."}` (or empty stdout to keep original) -> `Allow` | `Reject` with stderr reason; daemon does not crash | [`examples/hooks/pre-post.sh`](examples/hooks/pre-post.sh) |
| `on_permission` | `lane_id`, `session_id`, `tool_call_id`, `tool_name`, `kind`, `title`, `locations`, `raw_input_json`, `options` | `{"decision": "allow" \| "deny" \| "ask", "reason": "..."}` | Strictly fail-closed `Deny` on non-zero exit, timeout, malformed JSON, or unknown decision | [`examples/hooks/on-permission.sh`](examples/hooks/on-permission.sh) |

## `vein mcp` Control Plane (9 Tools)

`vein mcp` exposes nine validated JSON-Schema tools over stdio NDJSON (zero stdout logging) and forwards every call to `vein daemon` over the owner-only `0o600` Unix socket. Domain state-machine refusals return MCP `isError: true` with structured error JSON.

| MCP Tool | `Vein.tla` Action(s) | Required Arguments | Optional Arguments |
| --- | --- | --- | --- |
| `lane_launch` | `LaunchLane` | `lane_id`, `harness`, `cwd` | `thread_id`, `channel_id`, `brief`, `model`, `thought_level`, `mode`, `permission_profile` |
| `lane_send` | `EnqueueLaneMsg` | `lane_id`, `text` | none |
| `lane_status` | Read-only snapshot | none | `lane_id` |
| `lane_pause` | `PauseLane` | `lane_id` | `reason` |
| `lane_resume` | `ResumeLane` or `HandBackToDaemon` | `lane_id` | `reason` |
| `lane_claim_done` | `ClaimDone` -> `verify_done` -> `VerifyDonePass` / `VerifyDoneFail` | `lane_id`, `evidence` | none |
| `lane_object_done` | `ObjectDone` | `lane_id`, `reason` | none |
| `lane_close` | `ApproveClose` (`ObjectionTimeoutClose` is internal timer only) | `lane_id` | `note` |
| `messenger_reply` | `pre_post` hook + channel REST delivery | `channel_id`, `text` | `thread_id`, `lane_id` |

## Engineering Methodology

Development in this repository follows a 3-skill engineering loop documented in [`AGENTS.md`](AGENTS.md):

1. [`.agents/skills/design-principles/SKILL.md`](.agents/skills/design-principles/SKILL.md): Seven durable architectural principles (spec before code, structure over prompts, protocol first, harness-agnostic 2-tier control plane, pure core with minimal caps, zero idle tax, domain rules in hooks).
2. [`.agents/skills/project-goals/SKILL.md`](.agents/skills/project-goals/SKILL.md): Measurable subsystem evaluation gates with recorded command outputs.
3. [`.agents/skills/empirical-research/SKILL.md`](.agents/skills/empirical-research/SKILL.md): Validate every protocol, harness flag, and Blood standard library assumption empirically before coding.

Recorded empirical evidence lives under [`docs/research/`](docs/research/):

- [`docs/research/tla-blood-trace.md`](docs/research/tla-blood-trace.md): `tla-blood -trace` NDJSON contract, exit codes, and `Vein.tla` verification results
- [`docs/research/blood-network-stack.md`](docs/research/blood-network-stack.md): Blood `0.0.26` TLS 1.3, `http.WsConn`, Unix IPC, `spawn_io`, and TOML/JSON config verification
- [`docs/research/harness-protocols.md`](docs/research/harness-protocols.md): Live ACP v1 (`agy`, `mori`) and CLI NDJSON (`agy`, `claude`, `codex`, `omo`) protocol captures

## License

MIT. See [`LICENSE`](LICENSE).
