---
description: Independent review of the current branch on a strong model. Reports gaps; does not fix.
argument-hint: "[optional focus area]"
model: Opus 4.8
allowed-tools: Read, Grep, Glob, Bash(git diff:*), Bash(git log:*), Bash(git status:*)
context: fork
disable-model-invocation: true
---

# Branch under review

- Status: !`git status --short`
- Commits: !`git log --oneline main..HEAD`
- Diff vs main: !`git diff main...HEAD`

# Your job

You are an **independent reviewer**, not the implementer. You **report — you do
not fix** (no edit/write tools by design). Optional focus: **$ARGUMENTS**.

Review the diff against the relevant spec/PRD and `AGENTS.md`, in priority order:

1. Correctness & requirement gaps — does it do what was specified? Unhandled edge
   cases, broken invariants, race conditions.
2. Security & privacy — auth/authz boundaries, input validation, secrets never
   logged, supply-chain/dependency risk. Hold to a high bar.
3. Test coverage — are changed behaviors covered? Behavior tests, not snapshots of
   internal shape.
4. Real defects — logic bugs, redundancy, obvious overcomplication.

Do **not** report style/formatting or speculative abstraction. A reviewer told to
find problems will invent them; resist that. If the work is sound, say so.

For each finding: file/location, what's wrong, why it matters, and whether it was
**pre-existing** or **introduced** on this branch. File follow-ups into the project
issue tracker (per `docs/agents/issue-tracker.md`) rather than fixing here.

End with a one-line verdict: **PASS** / **PASS WITH FOLLOW-UPS** / **BLOCK**.
