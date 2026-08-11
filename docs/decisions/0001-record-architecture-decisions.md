# ADR-0001: Record architecture decisions and keep a living issue register

- **Status:** Accepted
- **Date:** 2026-08-11
- **Deciders:** Candidate (VexarDrive DevOps assessment)

## Context

The assessment is graded partly on the *record* of decisions, not just the final
state of the code — specifically "what I chose not to change and why" is called out
as explicitly graded. Reconstructing that record on the last day loses fidelity.

## Decision

Maintain three living documents from the start, updated as work happens:

1. **`docs/ISSUES.md`** — an issue register. Every finding gets a stable ID,
   severity × likelihood, a disposition (Fix now / Defer / Won't fix), and a
   rationale column. Live-proven findings link to `docs/evidence/`.
2. **`docs/decisions/`** — short ADRs (this format) for decisions with trade-offs.
3. **`docs/AI_USAGE.md`** — an AI-usage log, required by the assessment rules,
   written incrementally with a human-verification note per entry.

ADRs are numbered, immutable once Accepted (superseded by new ADRs rather than
edited), and kept short.

## Consequences

- **+** A defensible audit trail for D4; grading criteria directly addressed.
- **+** Deferred/won't-fix decisions are captured with reasoning at the moment they
  are made, when the context is freshest.
- **−** Small ongoing documentation overhead. Accepted as worthwhile.
