# 2. Clean-room implementation

Date: 2026-12-08

## Status

Accepted

## Context

Hestia was inspired by Kiosk Satellite, an Android Home Assistant kiosk app. Its
license is CC BY-NC-ND 4.0: adapted material (a port or a translation into another
language counts) may be made privately but not shared, and commercial use is not
allowed. DashPad, an iPad kiosk app, is PolyForm Noncommercial. Hestia is meant to
be a public repository and possibly an App Store app.

Ideas, feature lists and the use of open protocols are not protected; source
code, assets, skins, UI text and documentation are.

## Decision

Hestia is written from scratch in Swift. Contributors and agents do not open,
copy, translate or paraphrase the source, assets, UI text or docs of Kiosk
Satellite or DashPad. Their public, README-level feature lists may inform what
to build, never how it looks or how it is written. Designs come from Apple's
documentation and open protocol specs (ESPHome native API, Home Assistant APIs,
Immich API). Permissively licensed code (Apache-2.0, MIT), such as the HA iOS
Companion app's kiosk code, may be reused with attribution in
`THIRD_PARTY_NOTICES.md`. Hestia uses its own name, artwork and wording.

## Consequences

- Hestia can be published openly and distributed on the App Store.
- Some behaviour has to be designed from first principles instead of copied,
  which is slower for the hard parts (wake word, echo cancellation).
- Reviews check for clean-room violations alongside bugs.
