# 3. Platform and device floor

Date: 2026-12-08

## Status

Accepted

## Context

The first panel is an iPad (5th generation, A1823): A9 chip, 2 GB RAM, and
iPadOS 16.7 is its last supported version. Xcode 27 still builds for iOS 15+ but
can't debug on devices below iOS 17.

## Decision

- Minimum deployment target: **iPadOS 16.0**. No APIs that require iOS 17+
  (`@Observable`, SwiftData, iOS 17-only SwiftUI); use `ObservableObject` and plain
  storage, with `if #available` only for optional extras.
- iPad only, **landscape only**.
- Daily development and tests run in the iPad simulator. Builds reach the device
  through TestFlight or Apple Configurator. Xcode 26.6 is kept alongside Xcode 27
  for on-device debugging.
- Memory budget is treated as a constraint: the HA web view is loaded only while
  the dashboard screen is open.

## Consequences

- Hestia runs on old iPads that are otherwise retired, which suits a wall panel.
- Newer Swift/SwiftUI conveniences wait until the floor is raised (a new ADR).
- On-device debugging needs a second Xcode install.
