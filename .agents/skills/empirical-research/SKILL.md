---
name: empirical-research
description: Protocol for validating new ideas, libraries, harness behaviors, and protocol assumptions empirically against vein's design principles and project goals before implementation.
---

# vein Empirical Research Protocol

Never commit an unverified assumption to architecture or code. Docs, memory, and inference are hypotheses until proven by running real commands on the target toolchain and runtimes.

## Procedure

1. **Gate against principles and goals**:
   - Check `/design-principles`: does this idea violate any of the 7 principles? If yes, reject or redesign immediately.
   - Check `/project-goals`: which measurable gate does this unlock or improve?
2. **Run the smallest real spike (5 to 15 minutes)**:
   - Test against the actual local binary or API (`blood 0.0.26`, `tla-blood`, `agy acp`, `claude`, `codex`, `omo`, Slack/Discord wire formats).
   - Capture exact command lines, exit codes, latency/RSS numbers, and verbatim JSON/protocol payloads.
   - Never expose secrets, tokens, or personal emails in recorded outputs.
3. **Record durable evidence**:
   - Write findings to `docs/research/<topic>.md` with: Question, Method (exact commands), Observed Output (verbatim key facts), Verdict, and Contract for Implementation.
4. **Promote only verified facts**:
   - Update interfaces, `spec/Vein.tla`, or `package.blood` strictly from observed behavior. If a capability is missing or behaves differently than expected, document the exact constraint and pick the simplest principle-compliant alternative.
