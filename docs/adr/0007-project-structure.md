# 7. Project structure and tooling

Date: 2026-12-08

## Status

Accepted

## Context

The project should follow Apple's current practice and work well with Xcode's
MCP server for agents.

## Decision

- A normal Xcode project using synchronized folders. XcodeGen was used once to
  create it; no `project.yml` is kept, and the project is edited in Xcode from
  then on.
- Shared build settings in `Config/Base.xcconfig`; the signing team goes in a
  git-ignored `Config/Local.xcconfig`, so the public repo carries no team ID.
- A local Swift package **HestiaKit** for logic with no UIKit dependency: display
  state machine, presence policy, calendar and weather models, HA client. The app
  target holds SwiftUI screens and thin adapters over Apple frameworks, behind
  protocols defined in HestiaKit.
- Tests use **Swift Testing**.
- `scripts/check.sh` and CI run `xcodebuild test` on an iPad simulator.

## Consequences

- Logic is tested without a simulator or camera, through fakes.
- `.pbxproj` changes still appear in diffs, but synced folders keep them small.
