# Empirical Research 1: `tla-blood -trace` NDJSON Contract

`tla-blood -trace` validates newline-delimited JSON (NDJSON) state snapshots directly against a TLA+ specification, ignoring extra metadata fields on each line. This allows `vein_journal` to write a single append-only `journal.ndjson` that serves as both the runtime event log and a directly verifiable TLA+ trace with zero translation layer.

## Question

What exact NDJSON line format, JSON-to-TLA+ value encoding, schema inference rules, CLI flags, and exit codes does `/Users/dnp-jidohyun/Developer/tla-blood/tla-blood -trace` require, and does `spec/Vein.tla` satisfy all `vein` safety invariants under bounded BFS in under 1 second?

## Method

1. Inspected `/Users/dnp-jidohyun/Developer/tla-blood/trace_validate.blood`, `/Users/dnp-jidohyun/Developer/tla-blood/trace_tests.blood`, `/Users/dnp-jidohyun/Developer/tla-blood/main.blood`, and `/Users/dnp-jidohyun/Developer/tla-blood/cfg.blood`.
2. Ran CLI probes against `/Users/dnp-jidohyun/Developer/tla-blood/tla-blood` covering valid traces with extra metadata and stuttering, `Init` mismatch, illegal transitions, missing variables, `null` rejection, and invariant violations.
3. Model-checked `/Users/dnp-jidohyun/Developer/vein/spec/Vein.tla` with `/Users/dnp-jidohyun/Developer/vein/spec/Vein.cfg`.
4. Validated `/Users/dnp-jidohyun/Developer/vein/spec/sample-trace.ndjson` (all 24 actions plus `Init` and stuttering) and four deliberately invalid traces against `spec/Vein.tla`.

Exact commands run:

```sh
/Users/dnp-jidohyun/Developer/tla-blood/tla-blood --help
/Users/dnp-jidohyun/Developer/tla-blood/tla-blood spec/Vein.tla -config spec/Vein.cfg -workers 4
/Users/dnp-jidohyun/Developer/tla-blood/tla-blood spec/Vein.tla -config spec/Vein.cfg -workers 4 -no-packed
/Users/dnp-jidohyun/Developer/tla-blood/tla-blood spec/Vein.tla -config spec/Vein.cfg -trace spec/sample-trace.ndjson
```

## Observed Output

### 1. CLI Flags and Exit Codes

From `tla-blood --help` and `main.blood`:

```text
Usage: tla-blood <Spec.tla> [-config <Spec.cfg>] [-workers <N>] [-deadlock | -nodeadlock] [-no-packed] [-emit-blood <path|->] [-compile <out_bin>] [-trace <trace.ndjson>]
```

- `-trace <path>` (or `--trace <path>`) cannot be combined with `-emit-blood` or `-compile`.
- `-config <Spec.cfg>` (or `--config <Spec.cfg>`) is optional. When omitted, `tla-blood` derives `<Spec>.cfg` next to `<Spec>.tla`.
- Exit codes observed empirically:

| Exit Code | Stream | Meaning | Observed Output Example |
|---:|---|---|---|
| `0` | stdout | All steps valid | `Trace validation completed. 53 steps verified.` |
| `12` | stdout | `INVARIANT` violated | `Error: Invariant ReceivedIsShort is violated at trace step 7.` |
| `13` | stderr | `InitMismatch`, `InvalidTransition`, or `ConstraintViolated` | `Error: step 3 -> 4: invalid transition (checked 7 Next successors): ...` |
| `1` | stderr | CLI, I/O, UTF-8, spec/cfg parse, `EmptyTrace`, `ParseError`, `MissingVar`, or `EvalFailure` | `Error: step 1: missing required variable 'received'` |

### 2. NDJSON Line Format and Validation Semantics

From `trace_validate.blood` (`validate_trace_ndjson`):

- Blank and whitespace-only lines are skipped. Comments are not supported; every non-empty line must parse as a JSON object.
- **Extra metadata keys are ignored.** `validate_trace_ndjson` iterates over `cm.var_names` and calls `jv.get_view(vname)`. Extra keys such as `"seq"`, `"ts"`, `"action"`, `"lane"`, or `"detail"` are accepted on every line without affecting state equality.
- **Every declared TLA+ `VARIABLE` is required** on every line. Missing any variable fails immediately with `MissingVar` (exit `1`).
- **Step 1** must equal a state produced by `eval_init(cm)` (`InitMismatch`, exit `13`).
- **Step `k >= 2`** passes if `curr == prev` (stuttering step matching `[Next]_vars`) or `curr` is in `eval_next(cm, prev)` (`InvalidTransition`, exit `13`).
- **Every step** (including step 1 and stuttering steps) is checked against all `CONSTRAINT` predicates (exit `13`) and all `INVARIANT` predicates (exit `12`).

### 3. JSON-to-TLA+ Value Encoding and Schema Inference

`tla-blood` infers a `ValSchema` for each variable from two sources: the first 256 `Init` states (`schema_from_val`) and all `INVARIANT` predicates plus any zero-arg operator named `TypeOK`, `TypeInv`, or `TypeInvariant` (`collect_predicate_schemas`).

| JSON Value | Decoded TLA+ Value | Rules and Edge Cases |
|---|---|---|
| `true` / `false` | `BOOLEAN` | Decoded directly to `Val.Bool`. |
| integer (`0`, `-2`, `42`) | `Int` | Must fit in signed 64-bit integer (`i64`). Floats such as `1.5` fail with `ParseError` (exit `1`). |
| `null` | rejected | Always fails with `ParseError`: `JSON null is not a valid TLA+ value`. |
| `"text"` | `Str` or `ModelVal` | Decoded as `Val.Str` when schema is `Str`. Decoded as `Val.ModelVal` when schema is `Model` or `Any` and the string matches an interned `.cfg` model constant. |
| `[...]` | `Seq` or `Set` | Decoded as `Val.Set` when schema is `Set(...)`, otherwise `Val.Seq`. |
| `{...}` | `Func` / `Record` | Record schemas decode keys as `Val.Str` with per-field value schemas. Function schemas decode keys by key schema (`Str`, `Model`, `Int`, `Bool`); if unknown, auto-detects all-model keys, then all-`i64` keys, else `Str`. |
| `{"$model": "x"}` | `ModelVal` | Explicit single-key override for model values; unknown name fails with `ParseError`. |
| `{"$set": [...]}` | `Set` | Explicit single-key override for sets. |
| `{"$str": "x"}` | `Str` | Explicit single-key override forcing a literal string even when `x` matches a model constant. |

Using string sets in `.cfg` (for example `Lanes = {"l1", "l2"}`) keeps JSON object keys as plain strings with zero string/model ambiguity.

### 4. `spec/Vein.tla` Model Check and Trace Validation Results

Model checking `spec/Vein.tla` with `spec/Vein.cfg` (`Lanes = {"l1", "l2"}`, `MaxQueue = 2`, `CHECK_DEADLOCK TRUE`):

```text
tla-blood v0.1.0 (native Blood TLA+ model checker)
Running breadth-first search Model-Checking with 4 worker(s)
Model checking completed. No error has been found.
60868 states generated, 7506 distinct states found, 0 states left on queue.
Finished in 18ms
```

`-no-packed` produced the exact same state count (`60868 states generated, 7506 distinct states found, 0 states left on queue`) in `15ms`.

Full lifecycle trace validation (`spec/sample-trace.ndjson`, covering `Init`, `Stutter`, and all 24 actions in `Next`):

```text
Trace validation completed. 53 steps verified.
```

Negative trace checks (all rejected with exit code `13`):

- Close from `DoneClaimed` while `laneVerified = false`: rejected at step `3 -> 4` (`invalid transition (checked 7 Next successors)`).
- `ObjectionTimeoutClose` while `laneQueue[l1] = 1`: rejected at step `5 -> 6` (`invalid transition (checked 5 Next successors)`).
- Tool execution (`laneExec = true`) while `lanePerm = "Pending"`: rejected at step `5 -> 6` (`invalid transition (checked 8 Next successors)`).
- `FinishLaneTurn` while `laneExec[l1] = true`: rejected at step `7 -> 8` (`invalid transition (checked 7 Next successors)`).
- Start lane turn while `laneState = "Paused"`: rejected at step `4 -> 5` (`invalid transition (checked 6 Next successors)`).
- `DaemonCrash` dropping a queued lead message (`leadQueue: 1 -> 0`): rejected at step `2 -> 3` (`invalid transition (checked 5 Next successors)`).

Custom `.cfg` trace check (`Lanes = {"lane-auth", "lane-billing", "lane-docs"}`, `MaxQueue = 10`):

```text
Trace validation completed. 2 steps verified.
```

## Verdict

`tla-blood -trace` satisfies Principle 1 ("Spec before code, journal equals trace") and Subsystem Eval Gate 1 with room to spare: 7,506 distinct states explored in 18 ms with 0 invariant violations, 0 deadlocks, and 100% action reachability.

## Contract for Implementation (`vein_core` and `vein_journal`)

Every line appended to `journal.ndjson` must be a single-line JSON object containing journal metadata plus all 10 top-level TLA+ state variables. Never emit JSON `null` for any TLA+ variable field.

### Required State Fields

| Field | JSON Type | Allowed Values | Notes |
|---|---|---|---|
| `daemonState` | string | `"Running"`, `"Crashed"` | Initial: `"Running"` |
| `leadActiveTurn` | integer | `0`, `1` | Initial: `0` |
| `leadQueue` | integer | `0..MaxQueue` | Initial: `0`; bounded FIFO queue depth |
| `laneState` | object (`lane -> string`) | `"Unlaunched"`, `"Active"`, `"Paused"`, `"HumanTakeover"`, `"DoneClaimed"`, `"Closed"` | Initial: `"Unlaunched"` for all lanes |
| `laneActiveTurn` | object (`lane -> int`) | `0`, `1` | Initial: `0`; must be `0` unless `Active` and `Running` |
| `laneQueue` | object (`lane -> int`) | `0..MaxQueue` | Initial: `0`; only decremented by `StartLaneTurn`; must be `0` to `ClaimDone`, `ApproveClose`, or `ObjectionTimeoutClose`; preserved across pause, takeover, crash, and recovery |
| `lanePerm` | object (`lane -> string`) | `"None"`, `"Pending"`, `"Approved"`, `"Denied"` | Initial: `"None"`; reset to `"None"` when turn ends, pauses, takes over, or crashes |
| `laneExec` | object (`lane -> bool`) | `true`, `false` | Initial: `false`; `true` only when `lanePerm = "Approved"`, `laneActiveTurn = 1`, `laneState = "Active"`, `daemonState = "Running"`; must be `false` before normal `FinishLaneTurn` |
| `laneVerified` | object (`lane -> bool`) | `true`, `false` | Initial: `false`; must be `true` before `ApproveClose` or `ObjectionTimeoutClose`; reset on `VerifyDoneFail` and `ObjectDone` |
| `laneCloseAuth` | object (`lane -> string`) | `"None"`, `"Approved"`, `"Timeout"` | Initial: `"None"`; `"Approved"` or `"Timeout"` iff `laneState = "Closed"` |

### Journal Metadata Fields (Ignored by `tla-blood -trace`)

Include these alongside the 10 state fields on every line of `journal.ndjson`:

- `"seq"`: 1-based monotonic integer step counter.
- `"ts"`: integer timestamp (epoch ms or logical tick).
- `"action"`: one of `"Init"`, `"Stutter"`, or the exact 24 TLA+ action names:
  - Lead: `"LeadEnqueue"`, `"LeadStartTurn"`, `"LeadFinishTurn"`
  - Lane lifecycle and turns: `"LaunchLane"`, `"EnqueueLaneMsg"`, `"StartLaneTurn"`, `"FinishLaneTurn"`
  - Permission gate: `"RequestPermission"`, `"ApprovePermission"`, `"DenyPermission"`, `"ExecApprovedTool"`, `"FinishApprovedTool"`
  - Pause and human takeover: `"PauseLane"`, `"ResumeLane"`, `"HumanTakeover"`, `"HandBackToDaemon"`
  - Done-claim and close: `"ClaimDone"`, `"VerifyDonePass"`, `"VerifyDoneFail"`, `"ObjectDone"`, `"ApproveClose"`, `"ObjectionTimeoutClose"`
  - Crash recovery: `"DaemonCrash"`, `"DaemonRecover"`
- `"lane"`: string lane ID for lane-scoped actions (omit on non-lane actions).

### Trace Validation Rule for Dynamic Lane Sets

- All 2-lane test runs using `{"l1", "l2"}` and queue depth `<= 2` validate directly with:
  `tla-blood spec/Vein.tla -config spec/Vein.cfg -trace <path.ndjson>`
- Runs with custom lane IDs or queue depth `> 2` generate a temporary `.cfg` listing `Lanes = { ... }` (every lane ID present in the trace, initialized to `"Unlaunched"` on step 1) and `MaxQueue = <N>`, then run `tla-blood spec/Vein.tla -config <tmp.cfg> -trace <path.ndjson>`.
