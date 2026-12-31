# 4. Lockdown with Single App Mode

Date: 2026-12-08

## Status

Accepted

## Context

A wall panel must start by itself after a reboot and must not let people switch
apps. iOS offers no API for an app to launch at boot. Single App Mode
(`com.apple.app.lock`) on a supervised device reopens the app after every restart;
Guided Access needs no supervision but isn't documented to survive a reboot.
Autonomous Single App Mode (`requestGuidedAccessSession`) needs supervision and
MDM, and is reported to fail on iOS 26.5.x.

## Decision

- Recommended setup: supervise the iPad with Apple Configurator (no MDM server),
  then start Single App Mode for Hestia with auto-lock disabled.
- Documented alternative: Guided Access.
- Hestia does not call `requestGuidedAccessSession` in v1, and behaves the same in
  either mode. It keeps the screen awake itself (`isIdleTimerDisabled`).
- Settings inside Hestia open from the rail's SETUP item, behind a PIN.

## Consequences

- Supervising erases the iPad once; the setup guide must say so up front.
- Leaving Single App Mode needs the Mac with Apple Configurator.
