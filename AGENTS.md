# vein

`vein` is a formally verified, harness-agnostic messenger-to-agent orchestrator written in Blood (`0.0.26`) and verified with `tla-blood`.

## Mandatory Project Skills

Before making any design decision, adding a feature, or modifying architecture, read and follow the three elemental project skills:

1. `.agents/skills/design-principles/SKILL.md` (`/design-principles`) - durable principles used to make decisions.
2. `.agents/skills/project-goals/SKILL.md` (`/project-goals`) - measurable success criteria and eval gates for the project and each subsystem.
3. `.agents/skills/empirical-research/SKILL.md` (`/empirical-research`) - how to validate new ideas, protocols, and libraries empirically before committing them to code.

## Non-Negotiable Constraints

- Language: Blood `0.0.26` (`~/.blood/bin/blood`).
- Formal verification: `tla-blood` (`/Users/dnp-jidohyun/Developer/tla-blood/tla-blood`).
- Do not use em dashes in code, docs, or strings.
- No TODOs, stubs, placeholders, or unverified claims.
- Every state transition in `vein_core` must correspond to `spec/Vein.tla` and pass `tla-blood -trace`.
