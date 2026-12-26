# Timelist

[Visit Timelist](https://timelistapp.com)

A native macOS menu-bar timer for focused work. Timelist keeps a countdown in the menu bar and offers a floating HUD and task-based sessions.

![Timelist timer controls](docs/images/features/single-timer-view.png)

## Features

- Adjust a countdown with a ruler, preset buttons, or direct time entry.
- Pause, resume, restart, or cancel a session from the menu bar.
- Display the countdown in a floating HUD with configurable placement and appearance.
- Organize focus tasks and display the current task alongside the timer.
- Customize presets, appearance, and completion sounds in Settings.

### Interface previews

| Floating HUD | Task view |
| --- | --- |
| ![Floating timer HUD](docs/images/features/single-timer-hud.png) | ![Task view](docs/images/features/tasks-view.png) |

## Getting started

Requirements are macOS 13 or later and Xcode with Swift 5.9 or later.

Clone the repository, then run the following commands from its root.

```bash
swift build
swift run Timelist
```

To create a standalone app bundle, run

```bash
./scripts/build.sh
open Timelist.app
```

The build script creates a locally signed app bundle. App Store packaging and public distribution require separate signing and distribution setup.

## Tests

```bash
swift test
```

The XCTest suite covers timer duration behavior, HUD placement, and layout transitions. Some HUD tests require a macOS graphical session.

## Project layout

```text
Sources/Timelist/
  AppMain.swift          Application lifecycle and menus
  Models/                Timer state and app services
  StatusBar/             Menu-bar item and popover coordination
  Views/                 SwiftUI controls and HUD
  Resources/            Bundled app images
Tests/TimelistTests/      XCTest suite
Resources/               Packaging assets
scripts/                 Local build and distribution scripts
docs/                    Website and interface images
```

## Distribution

Version and build numbers are defined in `VERSION`. To create a disk image, run

```bash
./scripts/package_release.sh
```

This creates `docs/Timelist.dmg` and replaces any existing image at that path. The default build uses local signing. Public distribution requires an appropriate Apple signing identity and notarization setup.

### Cloudflare website

The static website lives in `docs/`. Its download buttons point to `Timelist.dmg` in the same directory.

For a Git-connected Cloudflare Pages deployment, publish `docs/` as the output directory. The repository ignores DMG files by default. If you intend to include the image in that deployment, add `!docs/Timelist.dmg` after the `*.dmg` rule in `.gitignore` and commit the image. Cloudflare Pages limits individual assets to 25 MiB. Larger downloads can be hosted separately and linked from the site.

For a direct upload, include the DMG alongside `index.html` in the uploaded folder.
