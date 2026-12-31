# PR review profile

The repo's half of the `pr-review` skill: read by the reviewer every round and by
the fixer at self-check and census time. Hard rules live in `AGENTS.md`
(Clean-room, Stack, Security, Review rules); this file says how they show up in
review.

## Product

Hestia runs unattended on a family's wall-mounted iPad (iPadOS 16, 2 GB RAM, USB
power), showing clock, weather and calendar by display state, with an optional
link to the family's own Home Assistant. The user is **the owner** who set it up;
**the person at the panel** may be anyone in the house. The wrong action on the
owner's behalf: leaking an HA token or webhook secret, logging calendar or
personal data, locking the iPad out of HA (IP ban), showing a stale or wrong
state all night, or a crash or memory kill nobody sees until someone looks at
the wall.

## Severity

- **blocker**:
  - A secret (HA access or refresh token, mobile_app webhook ID or secret, settings PIN) written anywhere but the Keychain, logged, or sent to any host other than the signed-in HA.
  - Code, assets, UI text or docs adapted from Kiosk Satellite or DashPad (ADR 0002).
  - An API above iPadOS 16 without an availability fallback (`@Observable`, SwiftData, iOS 17 SwiftUI modifiers).
  - The project leaving iPad-only or landscape (ADR 0003).
  - A listening port.
  - Camera frames or audio stored or sent.
  - A new production dependency with no justification in the PR.
- **should-fix**:
  - A network answer (HA REST/WebSocket, WeatherKit) acted on without validation. Fail closed: a malformed answer must not be stored or applied.
  - A retry loop that re-sends credentials HA refused. HA counts each refused login (including WebSocket `auth_invalid`) toward its IP ban, so a refused token must be renewed or the panel signed out before the next try.
  - A log line with personal data marked `privacy: .public` (names, calendar text, banner or notification text, addresses).
  - Behaviour added without a test, when the logic sits in HestiaKit or a testable model.
  - Unbounded growth (caches, event buffers, web views, images) on a 2 GB device that runs for weeks.
  - State that only an edge between two inputs clears (see Defect classes).
- **nit**: a log message that won't help on the device; a missing `.notice` for something the owner's check relies on.

## Do not flag

- Formatting, test counts, build success: the author runs `./scripts/check.sh` locally on the final commit and reports it in the PR (GitHub workflows are disabled). Do flag a PR that doesn't report a passing run.
- Logging the presence result (person seen / nobody seen) or display state. AGENTS.md allows it; it was declined in #16.
- No payload encryption for mobile_app webhooks, and only the signed-in address used (ADR 0006).
- `@unchecked Sendable` on test fakes guarded by a lock.
- `docs/agents/handoff.md` wording, and design notes kept in the owner's vault rather than the repo.
- SourceKit "No such module" diagnostics: Xcode's indexer, not the build.
- Hardware-only behaviour (camera, battery, Single App Mode, brightness) the simulator can't show. Check instead that the PR gives the owner numbered steps and a `.notice` log line to read (see Defect classes).

## Defect classes

- **Main-actor isolation across Combine/async** (`Hestia/App/*`, `RootView`): a closure created in a `@MainActor` type and run by Combine `.values`, `URLSession` or an actor runs off the main thread and traps (`dispatch_assert_queue`). Check every `map`, `sink` and callback passed out of a main-actor type: it is `nonisolated`/static, or hops with `MainActor.run`.
- **Superseded async work** (`CalendarModel.reload`, `HAPanelDevice` workers, HA listeners): a result from an older start, sign-in or server must not publish. Check the generation or server it started under on every path: start, sign-out, sign-in elsewhere, cancel, error, retry. Search `generation`, `Task {`, `.task(id:`.
- **Scene and launch re-entry** (`RootView` `scenePhase`, `load()`, `start()`): work started on launch must also run, once, on return to the foreground and after a sign-in. Check every `start`/`run` is idempotent and re-entered on `.active`.
- **Time edges vs time points** (`DisplayStateMachine`, timeouts, throttles, banners): ticks stop while the app is suspended. State that ends "when night hours end" or "after N s" must store the time it ends and compare with the input's time; it must not wait for an input to see the edge. Clock set backwards: never stretch a timeout.
- **Connection lifecycle** (`HAWebSocket`, `HAPushListener`, `HAPanelDevice`): on drop, every waiter and subscription fails, the keepalive stops, and the reconnect backs off (`HABackoff`). Auth refusal ends the loop or renews the token (see Severity). Check close, error, cancel and sign-out.
- **Keychain reads** (`Hestia/Platform/Keychain.swift` and its users): a read error is not "missing". Never create or overwrite an item (device ID, credentials) unless the Keychain confirmed it absent (`errSecItemNotFound`). `SecItemAdd` never overwrites.
- **Device-only checks** (camera, battery, brightness, lockdown, HA on the LAN): each behaviour that only the iPad shows has a `Log` `.notice` line and owner steps in the PR body. The steps are numbered, start with getting the build, and say what to send back (AGENTS.md, Build & test).

## Self-check

Use the PR's base for `<base>` (stacked PRs aren't based on `main`).

```sh
./scripts/check.sh
git diff origin/<base>...HEAD | grep -nE 'privacy: \.public' || true      # read each: no personal data
gitleaks git --log-opts="origin/<base>..HEAD" --no-banner --redact       # the branch's commits
```

## Checks before a re-check

```sh
swift test --package-path HestiaKit        # fixes in HestiaKit
./scripts/check.sh                         # any app-target change (one simulator at a time)
```

## Settings

- rounds: 4
- reviewer_model: opus
- reviewer_effort: medium
- lite_model: sonnet
- lite_effort: low
- lite_max_lines: 40
- sensitive_paths: *auth*, *login*, *secret*, *credential*, *keychain*, *crypto*, *token*, *migration*, *.sql, .github/workflows/*, *session*, *pinguard*, *settingslock*, *mobileapp*, *paneldeviceplatform*, *log.swift, *info.plist, *.entitlements, config/*, .githooks/*, scripts/*
- codex: codex review --base origin/{base}
