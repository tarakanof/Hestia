# AGENTS.md

> Cross-agent contract and the source of truth for this repo. Claude Code, Codex
> and Cursor all load it directly; there is no per-agent adapter file.

## Project

Hestia is an iPadOS app that turns a wall-mounted iPad into a home display:
clock, weather and family calendar on native screens that change with presence
(ambient → glance → active, dark at night), with the Home Assistant dashboard one
tap away. Home Assistant is optional. v2 adds an ESPHome link and an Assist
voice satellite.

## Clean-room rule (read first)

Hestia is an **independent** implementation. The idea came from the Android app
Kiosk Satellite (CC BY-NC-ND 4.0), which may not be adapted. See
`docs/adr/0002-clean-room-implementation.md`.

- Never open, copy, translate or paraphrase source code, assets, skins, UI text or
  docs from Kiosk Satellite (`jxlarrea/kiosk-satellite*`) or DashPad
  (`rafapages/dashpad`, PolyForm Noncommercial). Their public feature lists
  (README level) may inform *what* to build, never *how it looks or is written*.
- Build from public protocol specs and official docs: ESPHome native API, Home
  Assistant WebSocket/REST API, Apple developer docs, Immich API.
- Apache-2.0 / MIT code (HA iOS Companion, LiveKit wakeword, openWakeWord,
  microWakeWord) may be reused with attribution in `THIRD_PARTY_NOTICES.md`.

## Stack

Swift, SwiftUI, **iPadOS 16.0 minimum**, iPad only, landscape (ADR 0003): no
iOS 17+ APIs such as `@Observable` or SwiftData. Apple frameworks first: EventKit
(calendars), WeatherKit (weather), AVFoundation + Vision (presence), WebKit (HA
dashboard). Xcode project with synced folders + local package `HestiaKit`, tested
with Swift Testing (ADR 0007). Agents build, test and preview through Xcode's MCP
server.

## Source of truth (restart from these files, not from chat)

- This file: working agreements, security, cycle.
- Domain language & architecture: `CONTEXT.md`
- Architecture decisions: `docs/adr/`
- Design specs and research: the Obsidian vault,
  `~/Obsidian/Personal/Hestia/Specs/` (not in this repo). Work items: GitHub issues.
  The HTML prototypes there can hold private sample content: never copy them into
  the repo or GitHub; use made-up fixtures.
- Regression checklist: `docs/testing/regression-checklist.md`
- Current state & next action: `docs/agents/handoff.md`

## Working agreements

- Keep changes PR-sized; one vertical slice at a time.
- No feature without a spec/issue unless explicitly asked. Don't expand scope.
- Tests-first for behavior changes (see Development cycle).
- Update tests and docs when behavior or architecture changes.
- No new production dependency without justifying it in the PR; prefer Apple
  frameworks.
- Prefer existing project patterns over new abstractions.
- A new setting follows ADR 0009: first whether it needs one, then where.
- Durable decisions go in repo files (`docs/adr/`, `CONTEXT.md`), not chat memory.
  On conflict, repo files win over stale chat context; ask only if the conflict
  blocks safe progress.
- Conventional Commits, with a scope when useful.

## Security (review before merge)

- Secrets (HA refresh/access tokens, mobile_app webhook ID and secret, settings
  PIN) live in the **Keychain** only. Never logged, never in `UserDefaults`,
  never committed.
- Trust boundaries: Home Assistant (we call its auth and mobile_app APIs; the HA
  web view gets our token only through the external-auth bridge); the person
  standing at the panel (settings are PIN-gated). v1 opens no listening port;
  the v2 ESPHome server must be encrypted and opt-in.
- Validate every response from the network (HA, WeatherKit) before acting on it;
  fail closed on malformed data.
- Calendar data is read-only and never leaves the iPad.
- Logs: values are `privacy: .public` only when they hold no personal data
  (state names, levels, versions). Never log secrets, calendar contents, names,
  camera images or audio. The presence result (person seen / nobody seen) may be
  logged: the display state already shows it, and the logs stay on the iPad
  unless the owner pulls them over USB.
- Camera frames and microphone audio are processed on the device and never
  stored or sent anywhere, except audio streamed to the user's own Home Assistant
  during an Assist conversation.
- Dependency / supply-chain: pin and review new dependencies.
- Secret scanning: enable the hooks once per clone (pre-commit secret scan,
  post-merge cleanup): `git config core.hooksPath .githooks` (needs gitleaks).

## Build & test

```bash
./scripts/check.sh
```

Camera, microphone and Guided Access/Single App Mode need a physical iPad; the
simulator covers UI and logic only.

Tests tagged `.good` once caught a real bug (`docs/testing/good-tests.md`): don't
delete or loosen them to get a build green. Don't add tests that can't fail,
repeat what the types prove, test the framework, or check that a removed feature
is gone. Wait for the screen with `comesTrue { … }`, not a fixed pause.

Parallel agents each need their own simulator, so `check.sh` runs don't collide.
Each one grows to 3–5 GB, so manage them only through `scripts/sim.sh`:

```bash
HESTIA_DESTINATION="id=$(scripts/sim.sh up <area>)" ./scripts/check.sh
scripts/sim.sh down <area>   # when the slice is done
scripts/sim.sh prune         # coordinator, after the merges
```

A coordinator puts `up` and `down` in every brief and runs `prune` at the end.

Cleanup after merges is automatic. GitHub deletes a PR's branch when it merges.
The `.githooks/post-merge` hook runs `scripts/tidy.sh` after every pull into
`main`: it prunes stale worktree records, deletes local branches merged into
`main` (except `gh-pages` and `prototype/*`), and deletes Hestia simulators idle
for 24 hours. Run `scripts/tidy.sh` by hand any time. With `pull.rebase` the hook
does not run.

The wall iPad (iPadOS 16, USB) can't be debugged from Xcode 27. Check it through
its logs, not by asking the owner to watch it (`docs/testing/device-testing.md`):

```bash
scripts/device.sh logs --out .device/logs/<name>.log   # run in the background first
scripts/device.sh run                                  # build + install + launch
scripts/device.sh screenshot                           # PNG of the real screen; prints its path
scripts/device.sh collect --last 30m                   # stored logs, needs sudo
```

Ask the owner only for physical actions (tap the panel, stand in front of the
camera), as numbered steps, then read the log yourself. Screenshots can show the
family's calendar: keep them in `.device/`, never in a PR, an issue or the repo.
Anything you need to confirm on the device gets a `Log` message at `.notice`
(`Hestia/Platform/Log.swift`).

## Development cycle

1. Spec the work (design note in the vault, then `to-spec` / `to-tickets` into
   GitHub issues).
2. Slice into PR-sized vertical slices.
3. Implement test-first: one test -> minimal code -> repeat (`tdd`).
4. `./scripts/check.sh` green.
5. Review step: the `pr-review` skill; its profile is `docs/agents/pr-review.md`
   (`/code-review high` when the skill can't run).
6. Update `docs/agents/handoff.md` and the issue before merge.
7. End of session: leave the repo restartable.

## Review rules

Reviewers report blockers, security risks, clean-room violations and missing
tests. Do not report subjective style unless it hides a real maintainability,
security, or requirement problem.

## Handoff format

Every handoff (and `docs/agents/handoff.md`) carries: Summary, Files changed,
Tests run, Risks, **Next action**, Follow-ups, Docs updated.
