<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Tuck's app icon">
</p>

<h1 align="center">Tuck</h1>

<p align="center">
  <a href="https://github.com/bagels-io/tuck/actions/workflows/ci.yml"><img src="https://github.com/bagels-io/tuck/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
</p>

A small menu bar manager for the Mac. Tuck hides the menu bar icons you don't
need all the time behind a single ••• button, and brings them back with a
click.

![Tuck's settings window: the menu bar's items in two groups, Visible and Hidden, as chips that can be dragged between the groups, and a "Hide again after showing" setting](docs/screenshot.png)

- **Two groups.** Every menu bar item is either *Visible*, always shown, or
  *Hidden*, shown when you click •••.
- **Drag to arrange.** The settings window lists every item. Drag one to the
  other group, or onto another item to put it beside that one, and Tuck moves
  it in the real menu bar.
- **Hides again by itself** a few seconds after you show the hidden items, or
  when you switch apps. It waits while you're using a menu.
- **Every screen.** Works on an external display and on a notched MacBook
  screen at the same time.
- **Small and private.** Native Swift, no dependencies, no network
  connections, no analytics.

Tuck is inspired by [Ice](https://github.com/jordanbaird/Ice),
[SaneBar](https://github.com/sane-apps/SaneBar) and
[Bartender](https://www.macbartender.com/), and does much less than they do.

## Install

Tuck is built and tested on macOS 27, where Apple changed how the menu bar
works. It may run on macOS 14 to 26 but hasn't been tested there.

### Download

1. Download `Tuck-x.y.z.dmg` from the
   [latest release](https://github.com/bagels-io/tuck/releases/latest).
2. Open it and drag Tuck into Applications.
3. Open Tuck from Applications. Releases are not yet notarised by Apple, so
   the first time macOS will say it cannot check the app and refuse to open
   it. Go to **System Settings > Privacy & Security**, scroll down to the
   message about Tuck, and click **Open Anyway**.
4. Tuck opens its settings window. Click **Grant Access…** there to give it
   the Accessibility permission, which it needs to see other apps' menu bar
   items and move them.

Two things follow from the releases not being notarised:

- macOS ties the Accessibility permission to the exact build. After
  installing an update, remove Tuck from **Privacy & Security >
  Accessibility** and let it ask again.
- Nobody but the release workflow in this repository has vouched for the
  download. You can check it against the `.sha256` file published beside it
  (`shasum -a 256 -c Tuck-x.y.z.dmg.sha256`), or build it yourself.

### Build from source

This takes about a minute and needs only the Xcode Command Line Tools
(`xcode-select --install`; full Xcode is not needed).

```sh
git clone https://github.com/bagels-io/tuck.git
cd tuck
./scripts/make-signing-cert.sh   # once per Mac
./scripts/install.sh             # builds, installs to /Applications, launches
```

`make-signing-cert.sh` creates a certificate that is for building on your own
Mac only. Read [Signing](#signing) before running it. A copy you build this
way keeps its Accessibility permission across rebuilds.

Tuck is distributed outside the Mac App Store because sandboxed apps cannot
have the Accessibility permission.

## Using Tuck

- **Click •••** to show or hide the hidden items. The dots are faded while
  everything is showing.
- **Right-click •••** (or Control-click) for **Settings…**, **Open at Login**
  and **Quit Tuck**.
- **In Settings**, drag an item between *Visible* and *Hidden*, or onto
  another item to put it before or after that one (a blue bar shows which
  side). Right-click an item to move it with a menu instead. The clock and
  Control Centre are fixed by macOS and can't be moved.
- **Hide again after showing** sets how long the hidden items stay out:
  never, or 5 seconds to a minute. They are also tucked away when you switch
  to another app. Either way Tuck waits while the pointer is in the menu bar
  or a menu is open.

You can also arrange items yourself the way macOS always allows: hold
Command and drag them along the menu bar. Everything left of the hidden
section's end is hidden.

### Things to know

- **Your pointer moves by itself sometimes.** Tuck moves items the way you
  would, with a Command-drag, so the pointer jumps briefly when you move an
  item from Settings. It also happens the first time Tuck starts with a wide
  external display, or when a display change means it needs more spacers,
  while it puts them in place (see [How it works](#how-it-works)).
- **A small gap left of the toggle.** With a wide display, the spacers stay
  in the bar while the hidden items show, so macOS never loses their place.
  macOS pads each item, so that's about 16 points of blank space per spacer.
- **The items slide.** Showing and hiding animates, more noticeably on a
  big screen. The animation belongs to macOS and Tuck can't turn it off
  (Reduce Motion doesn't either).

## Privacy

- **What Tuck reads.** With the Accessibility permission it reads the menu
  bar: each item's position and its owner's name and accessibility label (for
  example "Wi-Fi" or "1Password"). It doesn't read the contents of other apps'
  windows or anything you type.
- **What it does with that permission.** It posts mouse and keyboard events
  to move items: a Command key press and a mouse drag along the menu bar, then
  it puts the pointer back where it was.
- **What it stores.** Its settings (how long to wait before hiding again, and
  whether it has run before) in its own preferences. Nothing about the menu
  bar's items is written to disk.
- **What it sends.** Nothing. Tuck makes no network connections.

## How it works

On macOS 27 every menu bar icon ("status item") is drawn by a system process,
MenuBarAgent. Apps no longer list their own items, so Tuck reads them from
MenuBarAgent through the Accessibility API.

Tuck adds a few items of its own. Reading left to right:

    [hidden items] | divider | spacers | ••• [visible items] … clock

macOS lays status items out from the right. When one doesn't fit in the room
left, macOS drops it, together with every item to its left (measured, not
documented). To hide, Tuck makes the divider very wide so it doesn't fit, and
the hidden items go with it. Some details, all measured on macOS 27:

- An item wider than half its screen is ignored outright and hides nothing.
  That's why the old trick of a 10,000-point divider stopped working.
- Every display's menu bar has a copy of every item, sharing one width. So
  nothing Tuck adds may be wider than half the narrowest screen. A wider screen
  gets blank spacer items between the divider and the toggle, sized so the
  divider doesn't fit there either.
- macOS puts a new status item at the far left of the bar, past the hidden
  items. Tuck Command-drags its spacers next to the toggle once, and macOS
  remembers the spot. The spacers stay in the bar (at zero width while the
  hidden items show): one taken out loses its spot. After each hide Tuck checks that only its own items are
  left of the toggle and puts them back in order if anything got through.
- On a notched screen, an item that reaches behind the notch makes macOS
  draw its own "«" overflow button over it, so the toggle stays clear of the
  notch. The notch also leaves too little room on either side for a
  half-screen divider, so a notched screen needs no extra blank space.
- Status items win over the app's menus and squeeze them, so the room is
  measured from the screen's left edge, not from where the menus end. Each
  screen keeps just under half its width for the menus.

Moving an item is a Command-drag posted as mouse events, with the Command key
really held down: macOS ignores the modifier flags on the mouse events alone.

## Development

`CLAUDE.md` describes the layout of the code. The logic that can be tested
without a screen (sections, drop points, the hiding maths) lives in
`Sources/TuckCore`.

```sh
./scripts/test.sh        # unit tests
./scripts/build-app.sh   # builds dist/Tuck.app without installing
./scripts/install.sh     # builds, installs to /Applications, relaunches
```

Changes to hiding or moving need trying on a real menu bar, ideally with an
external display and a notched screen; the unit tests can't cover them.

### Test hooks

For inspecting a running copy without a screen, switch the hooks on:

```sh
defaults write io.bagels.tuck testHooks -bool YES   # then relaunch Tuck
./scripts/dump-live.sh /tmp/tuck.txt                 # what Tuck sees
./scripts/reorder-live.sh <item id> <target id> <before|after>
```

They're off by default because any app can post the notifications they
listen for. `Tuck --dump <file>` (run the binary inside the app) does the
same as `dump-live.sh` in a fresh copy.

### Signing

macOS ties the Accessibility permission to the app's code signature.
`make-signing-cert.sh` creates a self-signed certificate ("Tuck Local
Signing") in your login keychain so that every build is signed the same way
and the permission survives rebuilds. Without it builds are ad-hoc signed and
the permission must be re-granted after each one
(`tccutil reset Accessibility io.bagels.tuck`, then relaunch).

That certificate is for building on your own Mac only. So that builds do not
stop to ask for a password, its private key can be used by `codesign` without
a prompt. That means any program running as you could sign another binary as
"Tuck Local Signing" with Tuck's identifier, and macOS would give that binary
Tuck's Accessibility permission. That is an acceptable trade on a development
machine, where a program running as you can already do a great deal, but it
is the reason never to share a build signed this way, and to remove the
certificate if you stop building Tuck:

```sh
security delete-identity -c "Tuck Local Signing"
```

To sign with another identity you already have, pass it in:
`SIGN_ID="Apple Development: Name (TEAMID)" ./scripts/install.sh`.

### Releases

Pushing a tag such as `v1.2.3` runs the release workflow, which builds
`Tuck-1.2.3.dmg` (Apple silicon and Intel) with `scripts/release.sh` and
publishes it as a GitHub release. The version number comes from the tag.

A release is never signed with the local certificate. Without further setup
it is ad-hoc signed, which is why the install steps above ask users to
approve it by hand. To publish releases that macOS opens without complaint,
add a Developer ID certificate and notarisation credentials as repository
secrets; `.github/workflows/release.yml` lists them. The same works locally:

```sh
SIGN_ID="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=tuck ./scripts/release.sh 1.2.3
```

### App icon

`Resources/AppIcon.icns` is generated from `Resources/icon-source.png`, and
`docs/icon.png` (shown at the top of this file) is taken from it:

```sh
swift scripts/make-icon.swift Resources/icon-source.png Resources/AppIcon.icns
iconutil -c iconset -o /tmp/AppIcon.iconset Resources/AppIcon.icns
cp /tmp/AppIcon.iconset/icon_256x256@2x.png docs/icon.png
```

## Security

To report a security problem, see [SECURITY.md](SECURITY.md).

## Licence

MIT. See [LICENSE](LICENSE).
