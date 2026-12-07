# tuck

Menu bar manager for the Mac. Native Swift, menu bar app. README.md says
what it does and how it works, including the macOS 27 behaviour it relies on.

Scope is deliberately small: two sections (visible, hidden) behind a •••
toggle, a settings window to drag items between and within them, auto-hide,
open at login. No third-party dependencies, no network.

## Layout

- `Sources/TuckCore` — pure logic, no AppKit: sections, drop points, the
  collapse plan (divider, toggle and spacer widths), auto-hide decision,
  item ids. Unit tested.
- `Sources/Tuck` — the app: `ControlItems` (Tuck's own status items:
  toggle, divider, spacers), `ItemScanner` (reads MenuBarAgent's AX tree),
  `ItemMover` (Command-drag), `MenuBarModel` (moves, spacer arranging,
  post-collapse check), `AppDelegate` (menu, auto-hide, login item, test
  hooks), `SettingsView`, `Diagnostics`.
- `Resources/Info.plist` — bundle metadata. Bundle id `io.bagels.tuck`.

## Commands

- `./scripts/test.sh` — unit tests (wraps `swift test`).
- `./scripts/install.sh` — build, install to /Applications, relaunch.
- `./scripts/build-app.sh` — build `dist/Tuck.app` only.
- `./scripts/make-signing-cert.sh` — once per Mac; see README.
- `./scripts/release.sh [version]` — build the universal disk image for a
  release. Normally run by CI when a `v*` tag is pushed.
- `./scripts/dump-live.sh <file>`, `./scripts/reorder-live.sh <id> <target id>
  <before|after>` — inspect or drive the running app. Need
  `defaults write io.bagels.tuck testHooks -bool YES` and a relaunch.
  Post other hook notifications with `swift -e`; JXA posts don't arrive.

## Gotchas

- macOS only. Must build with only the Command Line Tools: their SDK lacks
  the SwiftUI macro plugin, so `@State` and `#Preview` don't compile. Use an
  `ObservableObject` with `@StateObject` instead.
- Logic that can be tested without a screen belongs in `TuckCore`, test first.
- The Accessibility grant is tied to the code signature: keep signing with a
  stable identity or every build needs re-granting. Run the app with `open`
  (not the binary) so its own grant applies.
- macOS 27 draws all status items in MenuBarAgent; apps no longer expose
  their own items. Items come from MenuBarAgent's AX dialog windows: one
  AXGroup per item holding the owner's AXButton or a system AXMenuExtra.
- macOS 27 layout (measured): status items are laid out from the right. An
  item that doesn't fit the room left is dropped together with every item
  left of it; that's how Tuck hides. An item wider than half its screen is
  ignored outright and hides nothing.
- Every display's menu bar has a copy of Tuck's items, sharing their lengths.
  So nothing may be wider than half the narrowest screen; wider screens get
  blank spacer items between the divider and the toggle (`Layout.collapsePlan`).
- New status items land at the far left, and a hidden status item
  (`isVisible = false`) can lose its slot when others move. So the spacers a
  screen needs stay visible while expanded, at length 0 (macOS still pads
  each by ~16 pt, so unneeded ones are hidden). And
  `MenuBarModel.arrangeSpacers` Command-drags the spacers beside the toggle,
  at launch and whenever `verifyCollapsed` finds anything but Tuck's items
  left of the toggle after a collapse. Spacers stay shown (narrow) while the
  settings window is open.
- Never let Tuck's toggle reach behind the notch: macOS then draws its own
  `«` overflow button over the dots. On a notched screen room is measured
  from the notch's right edge.
- Room is measured from the screen's left edge: status items squeeze the
  app's menus, so the divider mustn't fit even over them.
- Only read sections while expanded: collapsed, hidden items aren't listed.
- MenuBarAgent's AX tree lags its drawing by ~1 s after a hide: it still
  lists hidden items at their old frames. `verifyCollapsed` re-scans until
  it settles; don't act on a single scan right after a state change.
- The app makes no network requests. Keep it that way.
