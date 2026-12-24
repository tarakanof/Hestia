# Regression Checklist

## Before merge

- [ ] `./scripts/check.sh` passes.
- [ ] Changed behavior has tests (behavior via public interface, not internals).
- [ ] Existing critical flows still work.
- [ ] Error, loading, and empty states still work where relevant.
- [ ] Secrets and credentials are not logged.
- [ ] Public behavior changes are documented.
- [ ] `docs/agents/handoff.md` and the tracker are updated.

## Camera and lock on the wall iPad (#135)

1. In Terminal, in the repo's folder, run `scripts/device.sh run`; wait for
   "Installed.".
2. On the iPad, tap the **Hestia** icon.
3. Open **Settings**, tap **Screen** and set **Screensaver after** to
   **30 seconds**. Tap **Done**.
4. Stand out of the camera's sight. Within a minute the panel shows the clock
   alone. The log says `camera looking`.
5. Stand in front of the panel. Home comes up. The log says `camera stopped`,
   and no `frame` lines follow. Stay where you are.
6. Without touching, wait 30 s. The clock comes back, then, as you are still
   there, Home again.
7. Tap Home, then keep tapping every 10 s for a minute. It stays.
8. In Home Assistant, the panel's **Presence** stays on all through 5–7.
9. In **Settings › Screen**, set **Screensaver after** back to **15 minutes**.
