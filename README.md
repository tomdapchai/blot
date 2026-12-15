# Blot

Blot is a fast, native macOS notepad for plain-text notes with inline pasted screenshots and word completion. It is built with Swift and AppKit, uses no third-party dependencies, and keeps notes as self-contained `.note` packages on disk.

## Features

- **NotepadNext-style tabs:** numbered drafts (`New 1`, `New 2`, …), unsaved `*` marker, rename, close, reopen closed tab, wheel-scrolling overflow, and a separate tab panel under a dark draggable header.
- **Local-first storage:** notes are autosaved crash-safely in Blot's own folder. **⌘S** on a draft opens a native Save dialog to choose where it lives; later saves write in place. **⇧⌘S** saves a copy elsewhere.
- **Inline screenshots:** paste an image into the editor, resize it by dragging its edge, double-click to open the full-size overlay, or delete/undo it. Pasted images are compressed to HEIC (max 2048 px, quality 0.8) with JPEG/PNG fallback and alpha preservation.
- **Word completion:** suggestions come from words already in the note, shown in a compact list at the caret. `Tab`/`Return` accepts, arrows navigate, `Esc` dismisses.
- **Editing:** auto-indent on Return, multi-line Tab/Shift-Tab indentation, native find bar, per-tab undo/redo, word wrap, line numbers, current-line highlight, spell check.
- **Typography:** configurable font family, default size, monospaced or proportional system fonts, and adjustable scroll speed with eased scrolling.
- **Window and chrome:** session restore (tabs, caret, scroll position), constant dark-grey header/footer, light or dark editor appearance, native save/open panels, and a custom app icon.
- **Privacy:** no network calls, telemetry, or accounts.

## Requirements

- macOS 14 (Sonoma) or later
- Swift 5.9+ / Xcode Command Line Tools (the project builds without Xcode)

## Build and run

```sh
./build.sh
open Blot.app
```

To install it for everyday use, copy it to Applications:

```sh
ditto Blot.app /Applications/Blot.app
open /Applications/Blot.app
```

On first launch Blot creates its notes folder at `~/Library/Application Support/Blot/Notes`. New notes start as drafts there; the first **Save** lets you choose a destination.

## Tests

```sh
./test.sh
```

The suite uses Swift Testing (`import Testing`) because Command Line Tools does not ship XCTest. It covers the note format, asset compression, autosave, completion, images, tabs, Save/Save As, session restore, appearance, scrolling, and editor behavior.


## Releases and DMG packaging

Build a drag-to-install disk image with an Applications shortcut:

```sh
./make-dmg.sh
# -> dist/Blot-0.1.0-arm64.dmg   (or -universal.dmg with UNIVERSAL=1)
```

Open the `.dmg`, drag **Blot** into **Applications**, and launch it. On another Mac, ad-hoc signed builds may need a right-click → **Open** the first time (Gatekeeper). With an Apple Developer ID certificate, sign and notarize in one step:

```sh
CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE=blot-notary \
./make-dmg.sh
```

Pushing a version tag (for example `git tag v0.1.0 && git push origin v0.1.0`) runs the GitHub Actions **Release** workflow, builds a universal arm64 + x86_64 DMG on a macOS runner, and attaches it to the GitHub Release. `workflow_dispatch` can also trigger a build manually.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘N` | New draft |
| `⌘O` | Open note |
| `⌘S` | Save (prompts for a destination on a draft) |
| `⇧⌘S` | Save As… |
| `⌘W` | Close tab |
| `⇧⌘T` | Reopen closed tab |
| `⌘F` / `⌘G` / `⇧⌘G` | Find / Find Next / Find Previous |
| `⌘Z` / `⇧⌘Z` | Undo / Redo |
| `⌘]` / `⌘[` | Indent / Outdent selection |
| `⌘+` / `⌘-` / `⌘0` | Zoom in / out / actual size |
| `⌥⌘↑` / `⌥⌘↓` | Resize image under the caret |
| `⌘⌥→` / `⌘⌥←` | Next / previous tab |
| `⌘1`–`⌘9` | Select tab |
| `⌘⌫` | Move note to Trash |
| `⌘,` | Settings |
| `⌘Q` | Quit |

## How notes are stored

Each note is a package directory:

```text
My Note.note/
  content             # JSON: { "version": 1, "blocks": [...] }
  assets/             # content-addressed images (SHA-256 filenames)
```

Text blocks carry plain text; image blocks carry an asset hash and optional width. Images use HEIC assets when written by Blot; legacy PNG assets still load. Autosave writes content atomically and preserves the previous version as `content.bak` for recovery.

## Project layout

```text
Sources/
  NoteCore/           # Note model, package format, asset compression, word index, indentation
  BlotKit/            # AppKit UI: editor, tabs, preferences, images, completion, status bar
  blot/               # Executable entry point
Tests/
  NoteCoreTests/      # Model and storage tests
  BlotKitTests/       # Editor, tab, save, session, and UI-behavior tests
Resources/            # Info.plist, app icon, demo fixture
docs/                 # Design spec and implementation plan
build.sh              # Builds Blot.app (release)
test.sh               # Runs the Swift Testing suite
uicheck.sh            # Isolated demo-window screenshot capture (optional, needs Cap)
```

`BLOT_SUPPORT_DIR` overrides the notes folder, session, and preferences for isolated runs and UI checks.
