# Regression Checklist

## Before merge

- [ ] `./scripts/check.sh` passes.
- [ ] Changed behavior has tests (behavior via public interface, not internals).
- [ ] Existing critical flows still work.
- [ ] Error, loading, and empty states still work where relevant.
- [ ] Secrets and credentials are not logged.
- [ ] Public behavior changes are documented.
- [ ] `docs/agents/handoff.md` and the tracker are updated.
