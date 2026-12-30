# Blood 0.0.26 Networking, IPC, Subprocess, and Config Stack

## Verdict

Blood `0.0.26` (`#26b18274`, store vintage `#33f2e756`) provides a complete, zero-FFI, pure-Blood stack for every subsystem in `vein`, compiling to a single `1.5 MB` native Mach-O binary linked only against `/usr/lib/libSystem.B.dylib`.

- **HTTPS and WSS (`vein_channel`)**: First-party `http` (`0.1.0`, `allow_ffi: false`) includes both an HTTPS client (`http.Client` / `http.ClientFetch`) and a built-in `wss://` WebSocket client (`http.WsConn`) over pure-Blood TLS 1.3 (`tls`, `tls.io`). Live runs succeeded against Discord REST (`https://discord.com/api/v10/gateway`), Slack Web API (`https://slack.com/api/api.test`), and Discord Gateway (`wss://gateway.discord.gg/?v=10&encoding=json`, receiving Op 10 Hello). Both Slack and Discord endpoints negotiate TLS 1.3.
- **Local IPC and MCP (`vein_ipc`, `app/vein`)**: Use `std.sys.Unix.listen_with_mode(..., 0o600u32)` + `std.sys.Unix.peer(conn).uid()` + newline-delimited JSON over `std.sys.Net` for daemon-to-CLI/MCP IPC (zero TCP ports, owner-only permissions, kernel UID check, zero `http` dependency). Use first-party `mcp` (`caps: []`) and `mcp.stdio` (`caps: [.Stdio]`) for `vein mcp`.
- **Subprocess streaming and hooks (`vein_harness`, `vein_hooks`)**: Use `std.sys.spawn_io(cmd, std.sys.SpawnOptions.piped())` (`std.sys.IoChild`) for both long-lived ACP harnesses (bidirectional line streaming via `write_all` + `read_stdout_within` + `abort`) and one-shot CLI hooks (`write_all` + `close_stdin` + `IoChild.close` returning `std.sys.Output` with `stdout`, `stderr`, and `Exit.Code`). Use first-party `jsonrpc` (`caps: []`) for ACP JSON-RPC 2.0 encoding and parsing.
- **Configuration (`vein_core`, `app/vein`)**: Support both `vein.json` and `vein.toml` using a unified `std.json` schema (`@derive(std.Json)`): parse TOML via `toml.parse` -> `toml.encode_json(doc, false)` -> `std.json.decode<T>`, and overlay `.env`/environment secrets with `config.Loader` + `std.Redacted<str>`.

## Question

Before implementing Wave 2 boundary packages (`vein_harness`, `vein_channel`, `vein_ipc`, `vein_hooks`), what exact Blood `0.0.26` packages, workspace `grants`, package `caps`, API signatures, ownership patterns, and runtime constraints govern:

1. HTTPS GET/POST requests to Slack and Discord APIs?
2. Outbound `wss://` WebSocket connections for Slack Socket Mode and Discord Gateway without C FFI?
3. Local IPC between `vein` CLI / `vein mcp` and `vein daemon` (Unix domain sockets vs localhost TCP/HTTP)?
4. Bidirectional streaming subprocess pipes (ACP stdio and CLI NDJSON) and one-shot hook execution with `cwd`, filtered `env`, stdin JSON, stdout/stderr capture, and clean termination?
5. Configuration loading (`std.json`, first-party `toml`, and first-party `config`)?
6. Zero-capability isolation (`caps: []`) for `vein_core` and single-binary native linking?

## Method

All code snippets and package declarations were compiled, linted, unit-tested, live-executed, and release-built in `/tmp/vein-net-spike` (outside the repository to keep the `vein` workspace clean).

Exact commands executed:

```sh
~/.blood/bin/blood --version
~/.blood/bin/blood pkg search

# Verify TLS 1.3 negotiation on Slack and Discord endpoints
echo | openssl s_client -connect slack.com:443 -servername slack.com 2>/dev/null | grep -E "Protocol|Cipher"
echo | openssl s_client -connect wss-primary.slack.com:443 -servername wss-primary.slack.com 2>/dev/null | grep -E "Protocol|Cipher"
echo | openssl s_client -connect gateway.discord.gg:443 -servername gateway.discord.gg 2>/dev/null | grep -E "Protocol|Cipher"

# Lock, typecheck, test, lint, run live HTTPS/WSS checks, and build release binary
cd /tmp/vein-net-spike
~/.blood/bin/blood pkg lock
~/.blood/bin/blood check
~/.blood/bin/blood test
~/.blood/bin/blood lint
~/.blood/bin/blood run app.main
~/.blood/bin/blood build --release -o /tmp/vein-net-spike/vein-spike-release app.main
ls -lh /tmp/vein-net-spike/vein-spike-release
otool -L /tmp/vein-net-spike/vein-spike-release
```

## Observed Output

### Toolchain, Lock, Check, Test, Lint, and Release Binary

```text
blood 0.0.26 (#26b18274, store vintage #33f2e756)
pkg: 12 verified dependencies
ok: check
ok listed=0 picked=7 executed=7 passed=7 failed=0 skipped=0 refused=0
ok: 0 lint findings
ok: built app.main -> /tmp/vein-net-spike/vein-spike-release
-rwxr-xr-x@ 1 <user>  wheel   1.5M 12-30 16:36 /tmp/vein-net-spike/vein-spike-release
/tmp/vein-net-spike/vein-spike-release:
	/usr/lib/libSystem.B.dylib (compatibility version 1.0.0, current version 1359.40.3)
```

All 7 unit/integration tests passed:
1. `pure core package works with caps []`
2. `subprocess spawn_io bidirectional line streaming and abort`
3. `hook subprocess with cwd, filtered env, stdin JSON, stdout/stderr, and non-zero exit`
4. `unix domain socket IPC round-trip with peer credentials`
5. `localhost HTTP client fetch against raw TCP listener`
6. `config parsing: std.json, toml->json->std.json, and config.Loader`
7. `jsonrpc and mcp.Session in-memory protocol round-trip`

### TLS 1.3 Endpoint Compatibility

```text
slack.com:443             -> Protocol: TLSv1.3, Cipher: TLS_AES_128_GCM_SHA256
wss-primary.slack.com:443 -> Protocol: TLSv1.3, Cipher: TLS_AES_128_GCM_SHA256
gateway.discord.gg:443    -> Protocol: TLSv1.3, Cipher: TLS_AES_256_GCM_SHA384
```

### Live HTTPS GET, HTTPS POST, and WSS Execution (`blood run app.main`)

```text
=== 1. HTTPS GET https://discord.com/api/v10/gateway ===
discord_status=200 body={"url":"wss://gateway.discord.gg"}

=== 2. HTTPS POST https://slack.com/api/api.test (utf-8 charset) ===
slack_status=200 body={"ok":true,"args":{}}
=== 3. WSS connect wss://gateway.discord.gg/?v=10&encoding=json + non-poisoning poll timeout ===
wss connected is_tls=true
wss first text frame: {"t":null,"s":null,"op":10,"d":{"heartbeat_interval":41250,"_trace":["[\"gcp-us-east1-prd-d-85dc564688-pv2rj\",{\"micros\":0.0}]"]}}
wss short-deadline poll returned Timeout, still_open=true
```

Note on Slack POST header test: without an explicit `Content-Type` header, `with_json_body` sent `application/json` and Slack returned `{"ok":true,"args":{},"warning":"missing_charset","response_metadata":{"warnings":["missing_charset"]}}`. Adding `.with_header("Content-Type", "application/json; charset=utf-8")?` eliminated the warning cleanly (`{"ok":true,"args":{}}`).

### Verified First-Party Package Capabilities (`blood pkg info`)

All packages come from `https://github.com/anomalyco/blood.git` at `refs/tags/v0.0.26` (`commit 5e39bf1df33b`) with `allow_ffi: false`:

| Package | Version | `caps` | Transitive `deps` | `allow_ffi` | Role in `vein` |
| --- | --- | --- | --- | --- | --- |
| `http` | `0.1.0` | `[.Clock, .Fs, .Net, .Process, .Random, .Scheduler]` | `html`, `schedule`, `tls`, `tls.io` | `false` | HTTPS client + WSS client (`vein_channel`) |
| `tls` | `0.1.0` | `[.Fs]` (for `std.sys.TlsRoots`) | none | `false` | Transitive TLS 1.3 via `http` |
| `tls.io` | `0.1.0` | `[.Fs, .Net]` | `tls` | `false` | Transitive TLS socket layer via `http` |
| `jsonrpc` | `0.1.0` | `[]` | none | `false` | ACP JSON-RPC 2.0 codec (`vein_harness`) |
| `mcp` | `0.1.0` | `[]` | `jsonrpc` | `false` | Sans-I/O MCP server (`vein_ipc`) |
| `mcp.stdio` | `0.1.0` | `[.Stdio]` | `mcp` | `false` | Stdio NDJSON runner for `vein mcp` |
| `toml` | `0.1.0` | `[]` | none | `false` | Pure TOML 1.1/1.0 parser + JSON bridge |
| `config` | `0.1.0` | `[.Env, .Fs]` | `toml` | `false` | `.env` + TOML + env secret loader |
| `log` | `0.1.0` | `[.Clock, .Env, .Fs, .Stdio]` | none | `false` | Structured stderr/file logging |
| `verify` | `0.1.0` | `[]` (test-only) | none | `false` | Property/simulation tests |

## Empirical Findings by Area

### 1. Workspace Manifest, Transitive Grants, and Capability Isolation

Blood enforces transitive capability grants at the workspace level. Because `http` depends on `schedule`, `tls`, and `tls.io`, `workspace.blood` MUST explicitly list three `Grant` entries or `blood check` refuses the build.

Verified `workspace.blood`:

```blood
Workspace {
    toolchain: "0.0.26"
    members: ["app", "pkg/*"]
    grants: [
        Grant { via: ["http", "schedule"], caps: [.Clock] }
        Grant { via: ["http", "tls"], caps: [.Fs] }
        Grant { via: ["http", "tls.io"], caps: [.Fs, .Net] }
    ]
}
```

Verified pure package (`pkg/vein_core/package.blood`):

```blood
Package {
    name: "vein_core"
    version: "0.1.0"
    caps: []
}
```

Verified consumer `deps` entries:

```blood
deps: [
    Dep { name: "vein_core", source: .Path { path: "../pkg/vein_core" }, caps: [] }
    Dep { name: "http", source: .Blood, caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler] }
    Dep { name: "jsonrpc", source: .Blood }
    Dep { name: "mcp", source: .Blood }
    Dep { name: "mcp.stdio", source: .Blood, caps: [.Stdio] }
    Dep { name: "toml", source: .Blood }
    Dep { name: "config", source: .Blood, caps: [.Env, .Fs] }
    Dep { name: "log", source: .Blood, caps: [.Clock, .Env, .Fs, .Stdio] }
]
```

**Gotcha (`package.lock` ref pins)**: If a package (such as `jsonrpc`) was initially pulled into `package.lock` only as a transitive dependency (no `ref` field) and is later added as a direct `Dep { name: "jsonrpc", source: .Blood }`, `blood check` fails with `package.lock: jsonrpc exceeds its package.blood edge: the ref pin (expected refs/tags/v0.0.26)`. Running `blood pkg lock` updates the lockfile cleanly.

### 2. HTTPS Client (`http.Client`, `http.ClientFetch`)

#### Verified Signatures

```blood
// Service & Layer
pub shareable service http.Client
pub fn http.Client.execute(req: ClientRequest) -> ClientResponse needs { Client } fails { ClientError }

// Transport policy (fail-closed defaults)
pub struct http.ClientFetchConfig {
    pub allow_http: bool = false,
    pub allow_private_ips: bool = false,
}

// Request builders
pub fn http.ClientRequest.get(url: str) -> ClientRequest
pub fn http.ClientRequest.post(url: str) -> ClientRequest
pub fn http.ClientRequest.with_bearer(move r: ClientRequest, token: str) -> ClientRequest fails { InvalidHeader }
pub fn http.ClientRequest.with_header(move r: ClientRequest, name: str, value: str) -> ClientRequest fails { InvalidHeader }
pub fn http.ClientRequest.with_json<T: std.Json>(move r: ClientRequest, value: T) -> ClientRequest
pub fn http.ClientRequest.with_json_body(move r: ClientRequest, data: str) -> ClientRequest
pub fn http.ClientRequest.with_timeout(move r: ClientRequest, timeout: ClientTimeout) -> ClientRequest
pub fn http.ClientRequest.with_max_response_bytes(move r: ClientRequest, max_response_bytes: u64) -> ClientRequest

// Response helpers
pub fn http.ClientResponse.filter_status_ok(move r: ClientResponse) -> ClientResponse fails { ClientError }
pub fn http.ClientResponse.text(r: ClientResponse) -> str fails { ClientError }
pub fn http.ClientResponse.json<T: std.Json>(r: ClientResponse) -> T fails { ClientError }
pub fn http.ClientResponse.header(r: ClientResponse, name: str) -> Option<str>
pub fn http.ClientResponse.retry_after_secs(r: ClientResponse) -> Option<u64>
pub fn http.ClientError.is_retryable(err: ClientError) -> bool
pub fn http.ClientError.status(err: ClientError) -> Option<u16>
pub fn http.ClientError.describe(err: ClientError) -> str
```

#### Verified Working Snippet

```blood
// Provided at entrypoint:
provide { std.sys.Host, http.DnsLookup, http.ClientFetch(http.ClientFetchConfig.default()) } {
    let req = http.ClientRequest.post("https://slack.com/api/api.test")
        .with_json(IpcReq { op: "ping", lane: "lead" })
        .with_header("Content-Type", "application/json; charset=utf-8")?
        .with_timeout(http.ClientTimeout {
            connect_ms: 10_000u64,
            headers_ms: 10_000u64,
            total_ms: 15_000u64,
            idle_ms: 10_000u64,
        })
    let resp = http.Client.execute(req)?
    let body = resp.text()?
}
```

#### HTTPS Gotchas

1. **Fail-closed SSRF/TLS policy**: `ClientFetchConfig.default()` rejects `http://` (`RequestError.Insecure`) and loopback/RFC 6890 IPs (`RequestError.PrivateAddress`). For tests hitting `127.0.0.1`, provide `http.LiteralLookup` and `http.ClientFetch(http.ClientFetchConfig { allow_http: true, allow_private_ips: true })`.
2. **`http.InvalidHeader` is an enum, not a struct**: Matching `http.InvalidHeader { .. }` is rejected by `blood check`. Match its variants (`EmptyName | BadNameByte { .. } | BadValueByte { .. } | EmptyBearerToken`).
3. **Slack `missing_charset` warning**: `ClientRequest.with_json` defaults `Content-Type` to `application/json` (and zeroizes the encoded buffer after copying). Append `.with_header("Content-Type", "application/json; charset=utf-8")?` for Slack Web API endpoints.
4. **Unused `std.sys.Dns` lint**: Do not list `std.sys.Dns` in `needs { ... }` on functions that only call `http.Client` or `http.WsConn`; `http.HostLookup` already abstracts DNS and `blood lint` flags `std.sys.Dns` as `unused_needs`.
5. **`pkg/tls` security caveat**: Blood's pure-Blood `pkg/tls` supports TLS 1.3 only (all three RFC 8446 B.4 cipher suites, X25519/P-256, system trust store via `std.sys.TlsRoots`, SAN DNS/IP verification) and carries an upstream banner stating it is pre-alpha and unaudited. For `vein`, it meets the single-binary zero-FFI goal today and works live against Slack and Discord (both TLS 1.3). If a custom enterprise proxy only offers TLS 1.2, `pkg/tls` will refuse the handshake.

### 3. Built-In WSS WebSocket Client (`http.WsConn`)

Blood `0.0.26` has a native, pure-Blood RFC 6455 WebSocket client (`http.WsConn`) inside `pkg/http` supporting both `ws://` and TLS 1.3 `wss://`. No C FFI or external sidecar is needed for Slack Socket Mode or Discord Gateway.

#### Verified Signatures

```blood
pub struct http.WsDialConfig {
    pub allow_insecure: bool = false,
    pub allow_private_ips: bool = false,
    pub connect_timeout_ms: u64 = 10_000u64,
    pub client: WsClientConfig = WsClientConfig {},
}

pub enum http.WsEvent {
    Opened { protocol: Option<str> },
    Message(http.WsMessage),
    Ping(Vec<u8>),
    Pong(Vec<u8>),
    Closed(http.WsClosed),
}

pub enum http.WsMessage {
    Text(str),
    Binary(Vec<u8>),
}

pub enum http.WsConnError {
    Protocol(WsError),
    Transport(FetchError),
}

pub fn http.WsConn.connect(
    url: str,
    extra_headers: [(str, str)],
    protocol: Option<str>,
    config: WsDialConfig,
) -> WsConn
    needs { std.sys.Net, std.sys.Poll, std.sys.Clock, std.sys.Random, std.sys.TlsRoots, HostLookup }
    fails { WsConnError }

pub fn http.WsConn.is_tls(c: WsConn) -> bool
pub fn http.WsConn.phase(c: WsConn) -> WsPhase
pub fn http.WsConn.next_event(mut c: WsConn, deadline: u64) -> Option<WsEvent>
    needs { std.sys.Net, std.sys.Poll, std.sys.Clock, std.sys.Random } fails { WsConnError }
pub fn http.WsConn.send_text(mut c: WsConn, text: str, deadline: u64)
    needs { std.sys.Net, std.sys.Poll, std.sys.Clock, std.sys.Random } fails { WsConnError }
pub fn http.WsConn.send_ping(mut c: WsConn, data: [u8], deadline: u64)
    needs { std.sys.Net, std.sys.Poll, std.sys.Clock, std.sys.Random } fails { WsConnError }
pub fn http.WsConn.send_pong(mut c: WsConn, data: [u8], deadline: u64)
    needs { std.sys.Net, std.sys.Poll, std.sys.Clock, std.sys.Random } fails { WsConnError }
pub fn http.WsConn.close(move c: WsConn, close: WsClose, timeout_ms: u64)
    needs { std.sys.Net, std.sys.Poll, std.sys.Clock, std.sys.Random }
pub fn http.WsConn.abort(move c: WsConn)
    needs { std.sys.Net, std.sys.Poll, std.sys.Clock }
```

#### Verified Working Snippet (Live Discord Gateway + Non-Poisoning Poll Loop)

```blood
let conn = http.WsConn.connect(
    "wss://gateway.discord.gg/?v=10&encoding=json",
    [("User-Agent", "vein-spike/0.1")],
    .None,
    http.WsDialConfig { connect_timeout_ms: 10_000u64 },
)?
let dl = http.read_deadline(std.sys.Clock.now(), 10_000u64)
let ev_res: Result<Option<http.WsEvent>, http.WsConnError> = try {
    conn.next_event(dl)?
}
match ev_res {
    .Ok(.Some(http.WsEvent.Message(http.WsMessage.Text(txt)))) => {
        // Short-deadline poll for multiplexing outbound sends & heartbeats:
        let poll_dl = http.read_deadline(std.sys.Clock.now(), 150u64)
        let poll_res: Result<Option<http.WsEvent>, http.WsConnError> = try {
            conn.next_event(poll_dl)?
        }
        // poll_res is .Err(http.WsConnError.Transport(http.FetchError.Timeout {}))
        // and conn.phase() remains http.WsPhase.Open
        http.WsConn.close(move conn, http.WsClose.normal(), 2_000u64)
    },
    .Ok(_) => http.WsConn.close(move conn, http.WsClose.normal(), 2_000u64),
    .Err(err) => {
        http.WsConn.abort(move conn)
        fail err
    },
}
```

#### WSS Gotchas and Event-Loop Architecture

1. **`http.WsConn` is a linear type**: Every exit path (including error paths) must consume `conn` via `http.WsConn.close(move conn, ...)` or `http.WsConn.abort(move conn)`. Never use `?` directly on `conn.next_event(dl)` or `conn.send_text(...)` without catching and consuming `conn`.
2. **Single-owner full-duplex multiplexing**: Both `next_event` and `send_text` borrow `mut c: WsConn`, so `WsConn` cannot be split across separate reader and writer tasks. Instead, dedicate one task per WebSocket connection that loops on a short poll deadline (`100` to `250 ms`):
   - Call `conn.next_event(http.read_deadline(std.sys.Clock.now(), 150u64))` inside `try { ... }`.
   - Treat `WsConnError.Transport(FetchError.Timeout {})` as idle (verified empirically: `conn.phase()` stays `WsPhase.Open` and `WsConn` is NOT poisoned).
   - Drain outbound frames from a `std.sync.Channel<str>` via `try_recv()` and call `conn.send_text(...)`.
   - Check heartbeat deadlines (Discord Op 1 heartbeat every `heartbeat_interval` ms; Slack Socket Mode envelope `ack` within 3 seconds).
3. **Automatic Pong/Close flush protection**: `WsConn.next_event` automatically replies to server `Ping` frames and gives the Pong/Close flush at least 5 seconds even when `next_event` was called with a 150 ms poll deadline.

### 4. Local IPC (`std.sys.Unix` vs Localhost TCP/HTTP) and MCP (`mcp`, `mcp.stdio`)

#### Verified Signatures

```blood
// Unix domain sockets (std.sys.Unix is non-shareable; std.sys.Net is shareable)
pub service std.sys.Unix default std.sys.Unix.Live
  fn listen(path: str, backlog: i32) -> std.os.Fd from {} fails { IoError }
  fn listen_with_mode(path: str, backlog: i32, mode: u32) -> std.os.Fd from {} fails { IoError }
  fn connect(path: str) -> std.os.Fd from {} fails { IoError }
  fn accept(listener: std.os.Fd) -> std.os.Fd from {} fails { IoError }
  fn peer(fd: std.os.Fd) -> std.os.UnixPeer fails { IoError }

pub struct std.os.UnixPeer // private fields; use getters:
  pub fn std.os.UnixPeer.uid(peer: std.os.UnixPeer) -> u32
  pub fn std.os.UnixPeer.gid(peer: std.os.UnixPeer) -> u32
  pub fn std.os.UnixPeer.pid(peer: std.os.UnixPeer) -> Option<i32> // None on macOS, Some on Linux

// Optional managed HTTP server over Unix socket or TCP (inside pkg/http)
pub fn http.BoundServer.bind_unix(path: str, move config: ServerConfig) -> (BoundServer, ServerHandle)
pub fn http.BoundServer.bind(move config: ServerConfig) -> (BoundServer, ServerHandle)

// First-party MCP stdio server (pkg/mcp + pkg/mcp/stdio)
pub fn mcp.Schema.parse(raw: str) -> Schema fails { Error }
pub fn mcp.Catalog.new(move spec: Catalog.Spec = Catalog.Spec {}) -> Catalog fails { Error }
pub fn mcp.Tool.new(move name: str, move description: str, move input_schema: Schema) -> Tool
pub fn mcp.Session.new(move config: Session.Config, move catalog: Catalog) -> Session fails { Error }
pub fn mcp.Session.feed(mut s: Session, message: [u8]) -> Option<Event>
pub fn mcp.stdio.Runner.new(config: Config = Config {}) -> Runner
pub fn mcp.stdio.Runner.next(mut r: Runner, mut session: mcp.Session) -> Option<mcp.Event>
    needs { std.sys.Stdio } fails { Error }
```

#### Verified Unix Domain Socket IPC Snippet

```blood
let listener = std.sys.Unix.listen_with_mode(sock_path, 16i32, 0o600u32)?
defer std.sys.Net.close_quiet(move listener)

// Accept + verify peer UID + NDJSON request/response
let conn = std.sys.Unix.accept(listener)?
defer std.sys.Net.close_quiet(move conn)
let peer = std.sys.Unix.peer(conn)?
let rx = std.bytes.Bytes.with_capacity(512u64)
let _ = std.sys.Net.recv_upto(conn, mut rx, 512u64)?
let line = std.bytes.Bytes.into_str_lossy(move rx).trim()
let req = std.json.decode<IpcReq>(line)?
let resp = IpcResp { ok: true, echo: "${req.op}:${req.lane}:uid=${peer.uid()}" }
std.sys.Net.send(conn, "${std.json.encode(resp)}\n")?
```

#### IPC and Concurrency Gotchas

1. **Linear `Fd` and `Task` ownership across `fork`**:
   - Linear handles (`std.os.Fd`, `std.tasks.Task`) cannot be moved from an outer local directly into a `fork { ... }` closure (compiler error: `worker_violation: cannot move a non-copy or linear outer local into a fork job`). Keep the accept loop on the owning thread or transfer FDs via `std.sync.Channel`.
   - Every `fork` body may raise at most **one** error type (`unhandled_failure`). Map secondary errors (e.g., `std.json.Bad` -> `std.sys.IoError`) inside `fork`.
   - Because `Task` is linear, if a fallible statement after `fork` fails before `Task.join(move t)`, `blood check` rejects with `linear_not_consumed`. Wrap post-fork fallible work in `try { ... }` and call `std.tasks.Task.cancel(move t)` on the `.Err` arm.
2. **`std.sys.Unix` is not `shareable`**: Unlike `std.sys.Net` (`pub shareable service`), `std.sys.Unix` is a regular `pub service`. If called inside a `PoolTasks` `fork`, provide `{ std.sys.Host }` inside the `fork` block (verified in test 4).
3. **`UnixPeer` fields are private**: Call `peer.uid()`, `peer.gid()`, and `peer.pid()` (not `peer.uid`). On macOS (`getpeereid`), `peer.pid()` returns `.None`; authenticate local callers by comparing `peer.uid()` to the daemon's own effective UID plus `0o600` socket permissions.
4. **Why UDS NDJSON beats `http.BoundServer` for `vein_ipc`**:
   - `vein_ipc` stays lightweight with `caps: [.Fs, .Net]` and zero dependency on `http`/`tls` (faster builds, minimal capability surface per Principle 5).
   - `http.BoundServer.bind_unix` calls `Unix.listen` with process umask instead of `0o600` unless wrapped manually via `BoundServer.from_listener`.
   - Localhost TCP (`http.ClientFetch` with `allow_http: true, allow_private_ips: true`) was also verified and remains available if remote/TCP transport is ever added later.
5. **First-party `mcp` + `mcp.stdio` covers `vein mcp` out of the box**:
   - Supports dual-era MCP (`2025-06-18`, `2025-11-25`, and `2026-07-28`), `LineFramer` (4 MiB cap), `Schema` validation, and `std.sys.Stdio.write_out_no_sigpipe` (broken stdout pipe yields `StopReason.BrokenPipe` instead of `SIGPIPE`).
   - `mcp.stdio.Runner` never writes to stderr and requires only `caps: [.Stdio]`.

### 5. Subprocess Streaming (`std.sys.spawn_io`) and Hooks (`vein_hooks`)

#### Verified Signatures

```blood
pub struct std.sys.Command {
    program: str,
    args: std.Vec<str>,
    cwd: str,
    env: std.Option<std.Vec<str>> = std.Option.None,
    stdout: std.sys.Stream,
    stderr: std.sys.Stream,
    timeout_ns: u64,
    raw_win_args: std.Option<str> = std.Option.None,
}

pub fn std.sys.command(program: str) -> std.sys.Command
pub fn std.sys.arg(mut cmd: std.sys.Command, a: str)
pub fn std.sys.in_dir(mut cmd: std.sys.Command, cwd: str)
pub fn std.sys.timeout(mut cmd: std.sys.Command, ns: u64)
pub fn std.sys.SpawnOptions.piped() -> std.sys.SpawnOptions
pub fn std.sys.spawn_io(cmd: std.sys.Command, options: std.sys.SpawnOptions) -> std.sys.IoChild
    needs { std.sys.Process } fails { std.sys.IoError }

// IoChild (linear)
pub fn std.sys.IoChild.pid(c: std.sys.IoChild) -> u32
pub fn std.sys.IoChild.write_all(mut c: std.sys.IoChild, bytes: [u8]) fails { std.sys.IoError }
pub fn std.sys.IoChild.write_some(mut c: std.sys.IoChild, bytes: [u8]) -> u64 fails { std.sys.IoError }
pub fn std.sys.IoChild.close_stdin(mut c: std.sys.IoChild) needs { std.sys.Process }
pub fn std.sys.IoChild.read_stdout_some(mut c: std.sys.IoChild, mut into: std.bytes.Bytes) -> u64 fails { std.sys.IoError }
pub fn std.sys.IoChild.read_stdout_within(mut c: std.sys.IoChild, mut into: std.bytes.Bytes, timeout_ns: u64) -> u64 fails { std.sys.IoError }
pub fn std.sys.IoChild.read_stderr_some(mut c: std.sys.IoChild, mut into: std.bytes.Bytes) -> u64 fails { std.sys.IoError }
pub fn std.sys.IoChild.read_stderr_within(mut c: std.sys.IoChild, mut into: std.bytes.Bytes, timeout_ns: u64) -> u64 fails { std.sys.IoError }
pub fn std.sys.IoChild.try_wait(mut c: std.sys.IoChild) -> std.Option<std.sys.Exit> fails { std.sys.IoError }
pub fn std.sys.IoChild.wait_within(mut c: std.sys.IoChild, timeout_ns: u64) -> std.Option<std.sys.Exit> fails { std.sys.IoError }
pub fn std.sys.IoChild.close(move c: std.sys.IoChild) -> std.sys.Output needs { std.sys.Process } fails { std.sys.IoError }
pub fn std.sys.IoChild.close_exit(move c: std.sys.IoChild) -> std.sys.Exit needs { std.sys.Process } fails { std.sys.IoError }
pub fn std.sys.IoChild.abort(move c: std.sys.IoChild) needs { std.sys.Process }
```

#### Verified Working Snippet: Streaming ACP / NDJSON Child (`vein_harness`)

```blood
let sigpipe = std.sys.ignore_sigpipe_scoped() catch {
    e => fail std.sys.io_of(e.code, "sigpipe")
}
defer std.sys.SigpipeGuard.restore(move sigpipe)

let cmd = std.sys.command("/bin/sh")
std.sys.arg(mut cmd, "-c")
std.sys.arg(mut cmd, "while IFS= read -r line; do printf 'echo:%s\\n' \"$$line\"; done")
let child = std.sys.spawn_io(cmd, std.sys.SpawnOptions.piped())?
let buf = std.bytes.Bytes.with_capacity(256u64)

let stream_res: Result<(Option<str>, Option<str>, Option<str>), std.sys.IoError> = try {
    child.write_all("{\"id\":1}\n")?
    let l1 = read_child_line(mut child, mut buf, 3_000u64)?
    child.write_all("{\"id\":2}\n")?
    let l2 = read_child_line(mut child, mut buf, 3_000u64)?
    child.close_stdin()
    let eof = read_child_line(mut child, mut buf, 3_000u64)?
    (l1, l2, eof)
}
match stream_res {
    .Ok((l1, l2, eof)) => {
        let exit = std.sys.IoChild.close_exit(move child)?
        assert exit is .Code { code: 0u8 }
    }
    .Err(err) => {
        std.sys.IoChild.abort(move child)
        fail err
    }
}
```

#### Verified Working Snippet: One-Shot Hook with `cwd` and Filtered `env` (`vein_hooks`)

```blood
let cmd = std.sys.command("/bin/sh")
std.sys.arg(mut cmd, "-c")
std.sys.arg(mut cmd, "body=$$(cat); printf 'cwd=%s|cert=%s|body=%s' \"$$(pwd)\" \"$$SSL_CERT_FILE\" \"$$body\"; printf 'hook_err_detail' >&2; exit 2")
std.sys.in_dir(mut cmd, "/tmp")

// Strip SSL_CERT_FILE/SSL_CERT_DIR/NODE_EXTRA_CA_CERTS (also required for agy acp)
let filtered_env: Vec<str> = []
for (k, v) in std.sys.Env.vars() {
    if k != "SSL_CERT_FILE" && k != "SSL_CERT_DIR" && k != "NODE_EXTRA_CA_CERTS" {
        filtered_env.push("${k}=${v}")
    }
}
filtered_env.push("VEIN_HOOK=verify_done")
cmd.env = .Some(move filtered_env)

let child = std.sys.spawn_io(cmd, std.sys.SpawnOptions.piped())?
let write_res: Result<(), std.sys.IoError> = try {
    child.write_all(std.json.encode(HookInput { lane: "lane-1", action: "verify_done" }))?
    child.close_stdin()
    ()
}
match write_res {
    .Ok(()) => {
        let out = std.sys.IoChild.close(move child)?
        assert out.status == std.sys.Exit.Code { code: 2u8 }
        assert out.stderr == "hook_err_detail"
    }
    .Err(err) => {
        std.sys.IoChild.abort(move child)
        fail err
    }
}
```

#### Subprocess Gotchas

1. **Do NOT combine `errdefer IoChild.abort(move child)` with later `IoChild.close_exit(move child)`**: Blood's ownership analyzer flags `use_after_move` on the `errdefer` expression once `child` is moved later in the same scope. Instead, wrap fallible pipe operations in a `try { ... }` block and match `.Ok` (`close`/`close_exit`) vs `.Err` (`abort`) so `child` is consumed on exactly one branch.
2. **Always guard `SIGPIPE` when writing to child pipes**: Call `std.sys.ignore_sigpipe_scoped()` (with `defer std.sys.SigpipeGuard.restore(move sigpipe)`) around `spawn_io` writers so a crashed child returns `IoError` instead of killing the daemon with `SIGPIPE`.
3. **Environment stripping for `agy acp` and hooks**: `Command.env` is `Option<Vec<str>>` (when `.Some`, it replaces the entire child environment with `KEY=VALUE` strings). Build a filtered copy from `std.sys.Env.vars()` to strip `SSL_CERT_FILE`, `SSL_CERT_DIR`, and `NODE_EXTRA_CA_CERTS` (verified empirically by `harness-scout` as required for `agy acp`).
4. **String literal `$` interpolation**: In Blood string literals, `$foo` interpolates variable `foo`. Escape literal `$` characters in shell snippets as `$$`.
5. **ACP JSON-RPC 2.0 codec**: `jsonrpc` (`caps: []`) provides `jsonrpc.encode_request`, `jsonrpc.encode_notification`, `jsonrpc.encode_result`, `jsonrpc.encode_error`, and `jsonrpc.parse_message` (strict RFC 8259 + JSON-RPC 2.0 validation), directly usable inside `vein_harness` without hand-rolling JSON-RPC envelopes.

### 6. Configuration Parsing (`std.json`, `toml`, `config`)

All three configuration layers were verified in test 6:

1. **`std.json` (`caps: []`, built into stdlib)**:
   - `@derive(std.Json)` + `@std.Json(deny_unknown_fields)` gives strict typed deserialization for `vein.json`, `journal.ndjson`, IPC envelopes, and hook payloads.
2. **`toml` (`caps: []`, first-party, `allow_ffi: false`)**:
   - `toml.parse(text)` parses full TOML 1.1/1.0 (nested tables, arrays of tables `[[lanes]]`, inline tables) into `toml.Value`.
   - `toml.encode_json(doc, false)` converts a parsed `toml.Value` directly into standard untagged JSON, which decodes straight into the **same** `@derive(std.Json)` struct as `vein.json`! This avoids duplicating config structs or writing manual TOML AST walkers.
3. **`config` (`caps: [.Env, .Fs]`, first-party, `allow_ffi: false`)**:
   - `@derive(config.Config)` with `@config.Config(key: "daemon.host", env: "VEIN_HOST")` and `Option<std.Redacted<str>>` loads flat dotted keys from `.toml` + `.env` + environment variables with secret-safe error reporting (redacted values never leak into diagnostics).

#### Verified Working Snippet

```blood
// Nested config: support both vein.json and vein.toml with ONE @derive(std.Json) schema
let doc = toml.parse(raw_toml)?
let as_json = toml.encode_json(doc, false)
let cfg = std.json.decode<VeinSampleCfg>(as_json)?

// Secret/env overlay: keep Slack/Discord tokens in std.Redacted<str>
let flat = config.Loader.new()
    .with_toml_str(flat_toml, "vein.toml")
    .with_override_pairs([("SLACK_APP_TOKEN", "xapp-test-redacted")])
    .decode<FlatEnvCfg>()?
```

## Contract for Implementation (Wave 2 Package Blueprint)

Recommended workspace layout and minimal capability budgets aligned with `/design-principles` (Principle 5: pure core, minimal capabilities) and `/project-goals`:

| Package | `caps` | First-Party `deps` | Key Verified Primitives |
| --- | --- | --- | --- |
| `pkg/vein_core` | `[]` | none (test: `verify`) | Pure state machine + `std.json` (`@derive(std.Json)`) matching `spec/Vein.tla` |
| `pkg/vein_journal` | `[.Fs]` | `vein_core` | Append-only `journal.ndjson` writer/replayer using `std.sys.Fs` + `std.json` |
| `pkg/vein_hooks` | `[.Env, .Fs, .Process]` | `vein_core` | `std.sys.spawn_io` + `std.sys.in_dir` + filtered `Command.env` + `IoChild.close` (`stdout`, `stderr`, `Exit.Code`) |
| `pkg/vein_harness` | `[.Clock, .Env, .Fs, .Process]` | `vein_core`, `jsonrpc` | `std.sys.spawn_io` + `read_stdout_within` line reader + `jsonrpc` for ACP (`agy`, `mori`) and `std.json` for CLI NDJSON (`claude`, `codex`, `omo`) + `ignore_sigpipe_scoped` |
| `pkg/vein_channel` | `[.Clock, .Fs, .Net, .Process, .Random, .Scheduler]` | `vein_core`, `http` | `http.Client` (Slack Web API with `Content-Type: application/json; charset=utf-8`, Discord REST) + `http.WsConn` (Slack Socket Mode & Discord Gateway with 150 ms non-poisoning poll loop + `std.sync.Channel` outbound queue) |
| `pkg/vein_ipc` | `[.Fs, .Net, .Stdio]` | `vein_core`, `mcp`, `mcp.stdio` | `std.sys.Unix.listen_with_mode(..., 0o600u32)` + `std.sys.Unix.peer(conn).uid()` + NDJSON over `std.sys.Net` for daemon RPC; `mcp.Session` + `mcp.stdio.Runner` for `vein mcp` |
| `app/vein` | `[.Clock, .Env, .Fs, .Net, .Process, .Random, .Scheduler, .Stdio]` | all `vein_*`, `toml`, `config`, `log` | Top-level `provide { std.sys.Host, http.DnsLookup, http.ClientFetch(...), std.tasks.Tasks = std.tasks.PoolTasks }`, config loader (`vein.json` / `vein.toml` + `config.Loader` secrets), CLI dispatch (`daemon`, `mcp`, lane subcommands) |

### Mandatory Workspace `grants` in `workspace.blood`

```blood
Workspace {
    toolchain: "0.0.26"
    members: ["app/*", "pkg/*"]
    grants: [
        Grant { via: ["http", "schedule"], caps: [.Clock] }
        Grant { via: ["http", "tls"], caps: [.Fs] }
        Grant { via: ["http", "tls.io"], caps: [.Fs, .Net] }
    ]
}
```

### Verification Checklist for Wave 2 Authors

- Never use `errdefer` to consume a linear value (`IoChild`, `WsConn`, `Task`) that is also moved on the normal path; use `let res = try { ... }; match res { .Ok(...) => ..., .Err(...) => ... }`.
- Always include `Content-Type: application/json; charset=utf-8` on Slack Web API POST requests.
- Always guard `std.sys.Unix.peer(conn).uid()` against the daemon UID and create Unix sockets with `0o600u32`.
- Always run `blood pkg lock` after adding a first-party Blood dependency directly to any `package.blood`.
- Keep `vein_core` at `caps: []` and verify `blood check`, `blood test`, `blood lint` (0 findings), and `blood build --release` stay green at every wave.
