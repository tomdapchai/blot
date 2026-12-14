# Blot — Design Spec

Date: 2026-12-14
Status: approved for planning

## 1. Problem

Notepad++ / NotepadNext is the right shape of tool: plain text, instant, no
chrome, autosaving, nothing to learn. But a `.txt` file cannot hold a pasted
screenshot, and screenshots are half of all quick notes.

Blot is a macOS note editor with NotepadNext's feel and one addition: images can
be pasted inline, into the same file, with no save step.

## 2. Goals

- Launch under 150 ms. No splash, no restore dialog.
- Keystroke latency indistinguishable from the OS text field.
- No animation anywhere. Nothing fades, slides, or springs.
- Autosave with no save action, no save dialog, no naming dialog.
- Paste a screenshot at the caret and have it live in the note.
- Indentation that behaves (Tab / Shift-Tab / outdent).
- Word completion drawn from the words already in the current note.
- A single `.app` under ~2 MB, no runtime dependencies.

## 3. Non-goals (v1)

Sidebar or library view, cross-note search, sync, Markdown export, syntax
highlighting, code editing features, line numbers, printing, version history,
rich text (bold/italic/colour), plugins, iOS.

## 4. Decisions

| Decision | Choice | Why |
|---|---|---|
| Language / framework | Swift + AppKit, no SwiftUI | AppKit gives the fastest text stack on macOS plus IME, find, accessibility, and image attachments for free. SwiftUI would add binary size and animation machinery we don't want. |
| Built with | `swiftc` + SPM, app bundle assembled by `build.sh` | No Xcode installed; Command Line Tools are sufficient. |
| Window shape | Tabs, one `.note` file per tab, session restored | Fidelity to NotepadNext. Storage is file-based either way, so a sidebar can be added later without migrating. |
| Images | Block on its own paragraph, auto-fit width, click to zoom | Predictable layout for screenshot-heavy notes; same attachment machinery as inline. |
| Storage | `.note` package (a directory Finder shows as one file) | Autosave rewrites only the small text file; image bytes are written once. Atomic and fast. |
| Note location | `~/Library/Application Support/Blot/Notes/` | Notes are app-owned data, not user documents. Survives reboot, is included in Time Machine, and stays out of the user's browsing. Relocatable in Preferences. |
| Text engine | TextKit 1 unless the spike shows TextKit 2 handles attachments cleanly | TextKit 2 optimises for huge documents (not our case) and is weakest at custom attachments (our core feature). |
| Theme | Light by default. The View menu can pin Light, Dark or System. Flat colours, no visual-effect views. | The reference app (NotepadNext) is a white page with grey chrome, and the user prefers writing on white. macOS 26 glass effects are opt-in via stock chrome; we draw our own titlebar strip. |

## 5. Data model

A note is an ordered list of blocks.

```swift
struct Note {
    var version: Int          // 1
    var blocks: [Block]
}

enum Block {
    case text(String)                    // newlines and tabs preserved verbatim
    case image(hash: String, width: Double?)
}
```

On-disk JSON (`content`):

```json
{
  "version": 1,
  "blocks": [
    { "type": "text",  "text": "standup notes\n- ship the parser\n" },
    { "type": "image", "hash": "a3f1c9d8e2…", "width": 640 },
    { "type": "text",  "text": "the error we saw\n" }
  ]
}
```

Rules:

- Blocks concatenate losslessly. Text blocks contribute their `text`; image
  blocks contribute one `U+FFFC` (object replacement character) carrying an
  `NSTextAttachment`. Nothing is inserted between blocks at load time.
- The "an image owns its paragraph" rule is enforced at **insert time** (a
  newline is ensured before and after the attachment), not at load time. This
  keeps the round-trip byte-exact for text.
- `width` is the display width in points chosen by the user, or `null` to fit
  the view. Aspect ratio is always preserved; only width is stored.

## 6. On-disk layout

```
~/Library/Application Support/Blot/Notes/Meeting.note/    ← one file in Finder
    content                                               ← JSON, typically < 20 KB
    content.bak                                           ← after a suspicious shrink
    assets/
        a3f1c9d8e2….png                                   ← SHA-256 of the PNG bytes
```

- `Info.plist` declares the `note` extension as a UTI conforming to
  `com.apple.package`, exported and owned by the app.
- Asset filename is the SHA-256 of the PNG file bytes. Pasting the same
  screenshot twice within a note stores one file and two references.
- The notes folder is `~/Library/Application Support/Blot/Notes/`: app-owned
  data, not something to file alongside the user's documents. It is not
  temporary storage — Application Support survives reboots and is backed up by
  Time Machine, unlike `/tmp` or `/var/folders`, which macOS clears.
- Preferences can point Blot at another folder (an iCloud Drive folder, say, if
  sync is ever wanted). Notes opened from anywhere else behave identically;
  the folder is a default, not a sandbox.

## 7. Save path

Every save is: write `content.tmp` → `fsync` → `rename()` over `content`.

Because rename is atomic, a crash or power loss mid-save leaves the previous
complete version in place. This is the reason autosave can be silent: there is
no partially written state to recover from and therefore no recovery UI.

After a successful content write, delete any file in `assets/` whose hash is not
referenced by the new content (orphan GC), but only once it has been unreferenced
and untouched for 24 hours. Assets are written before the note references them,
and undo can un-reference one temporarily, so collecting fresh assets would
delete live images. GC never runs before the content write succeeds.

**Shrink guard.** If a save would reduce the note's text length by more than
80% *and* by more than 500 characters, the previous `content` is first copied
to `content.bak`. This is the only protection against ⌘A + delete in an app
with no save step. No UI, no prompt; the file just exists.

### 7.1 Failure handling

| Situation | Behaviour |
|---|---|
| `content` is not valid JSON, or `version` > 1 | Open the note **read-only**, never write to it, and show a one-line banner: "This note was written by a newer version of Blot." If `content.bak` parses, offer it: "Open the last backup instead". |
| `content` unreadable but `content.bak` parses | Load the backup, show a banner, and keep the broken file as `content.corrupt` on the next successful save. |
| Parent folder missing at save time | Save fails, red dot or banner on the tab, retried on the next trigger. Nothing is silently lost. |
| Asset file missing at draw time | Draw a placeholder block with the note "Image missing (hash)". The note still opens and saves. |
| Disk full | Same as any failed write: old `content` remains intact, banner shown, retry on next trigger. |
## 8. Autosave triggers

| Trigger | Behaviour |
|---|---|
| 800 ms after the last edit | save if dirty |
| Every 5 s while dirty | save if dirty (safety net for long typing runs) |
| Tab switch | save the outgoing tab |
| Window resigns key, app deactivates, app terminates | save all dirty tabs |
| Image paste, image resize, image delete | save immediately (asset + content) |
| ⌘S | force save now |

Undo is `NSUndoManager` on the text view, per tab, in memory only. It does not
survive quit.

### 7.2 Why there is no session "shadow copy"

NotepadNext keeps drafts as *copies* of unsaved buffers: it writes each one with
`saveCopyAs` into `<AppData>/session/<uuid>` and records the list in
`~/.config/NotepadNext/NotepadNext.ini` under `[CurrentSession]`. On macOS that
is `~/Library/Application Support/NotepadNext/NotepadNext/session/`.

That model has three consequences Blot deliberately avoids:

1. **The draft is not the file.** Until you save, the file on disk holds old
   content and the real text lives in a side directory. Every save-session call
   clears that directory before rewriting it, so a draft that is not in the
   current tab list is destroyed silently.
2. **It is text only.** The copy is a byte-for-byte dump of a Scintilla buffer,
   which is why inline images are structurally impossible there, not merely
   unimplemented.
3. **Two sources of truth.** Restoring a draft means deciding which copy wins.

In Blot the note file *is* the draft. Autosave writes the real file atomically,
so there is no second copy to fall out of sync and nothing to restore at launch.

## 9. Editor behaviour

- One `NSTextView` per tab inside an `NSScrollView`, `usesFindBar = true`
  (native find bar for ⌘F / ⌘G / ⇧⌘G).
- Disabled: automatic quote substitution, dash substitution, text replacement,
  spelling correction, link detection, smart insert/delete, continuous spell
  checking, grammar checking. All of these corrupt pasted text or underline
  Vietnamese words.
- Word wrap on. Line height 1.2×. Ligatures off. Kerning off.
- Font: monospace by default (indentation must align), proportional available in
  Preferences. Font size is **per tab**: ⌘+ / ⌘− zoom the tab you are in, and
  the tab remembers its size across launches. Preferences holds a global
  *default* size for new tabs, so a size you like can be made the baseline
  without changing tabs that are already open.
- Tab key inserts a literal `\t`, rendered on tab stops of 4 columns. ⇧Tab
  removes one tab or up to four leading spaces from the selection. ⌘] / ⌘[
  indent / outdent the selection.
- Text pastes as plain text: incoming fonts, colours and links are stripped.
  Clipboard images (PNG, TIFF), RTFD payloads, and image file URLs are converted
  to attachments.
- Insertion point, scroll offset and zoom are persisted per tab and restored on
  launch.

## 10. Image pipeline

Insert:

1. Intercept paste; extract PNG, TIFF, RTFD attachment, or image file URL.
2. Convert to PNG. Downscale if wider than 4000 px or taller than 4000 px
   (keeps the original pixel budget bounded without visibly hurting screenshots).
3. Hash the bytes, write `assets/<hash>.png` if absent.
4. Ensure a paragraph break before and after, insert the attachment at the caret.
5. Save immediately.

Display:

- On screen, an attachment holds a **thumbnail capped at 1600 px wide**, decoded
  lazily on first draw and cached per hash in a small LRU. The full-resolution
  file is never loaded into memory for ordinary display.
- Default width is the intrinsic size capped to the text container width minus
  insets. With the caret on an image's line, ⌥⌘↓ / ⌥⌘↑ grow and shrink the
  attachment by 10% steps while preserving aspect ratio, and the right-click menu
  offers Larger / Smaller / Fit to Width / Actual Size; the chosen width is
  stored in `width`. ⌥← / ⌥→ are not used for this — they stay word movement.
  Dragging the right edge is a follow-up, not v1.
- Double-click opens an in-window overlay showing the full-resolution image
  fitted to the window, with ⌘+ for 100% and Esc to close. An overlay rather
  than a sheet, because sheets animate.

Deleting an image block deletes the attachment character; the asset file becomes
an orphan and is removed on the next successful save.

## 11. Word completion

- An index of word → occurrence count. It is rebuilt from the whole document
  **150 ms after typing stops**, never on the keystroke path. A full rebuild of a
  300 KB note costs ~2 ms, so between keystrokes it is invisible, while a
  per-paragraph incremental index would need paragraph identities that survive
  newline insertion and would be far more code for no user-visible gain.
- Word rule: a run of letters, digits and underscores, length ≥ 2, compared
  case-insensitively, with the most common original casing suggested.
- Trigger: after 2+ characters of the current word, show candidates sorted by
  descending count then alphabetical, maximum 8.
- Presentation: borderless child `NSPanel` containing a one-column table,
  positioned under the caret rectangle from `firstRect(forCharacterRange:)`.
  Appears and disappears instantly.
- Keys: Tab or Return accepts, Esc dismisses, ↑ / ↓ move the selection. Accepting
  replaces the partial word only.
- Suppressed entirely while `hasMarkedText()` is true, so input methods (notably
  Vietnamese Telex/VNI) never lose keystrokes. This is the highest-risk area of
  the app and is tested against an IME from the first commit.

## 12. Window and tabs

- Standard titled `NSWindow`, `titlebarAppearsTransparent = true`,
  `titleVisibility = .hidden`, `animationBehavior = .none`.
- Tab strip is a custom 28 pt `NSView` placed in the titlebar via an
  `NSTitlebarAccessoryViewController`, so traffic lights stay put and no stock
  tab or glass chrome is used. Fallback if the accessory controller fights
  macOS 26: `.fullSizeContentView` with content inset under the titlebar.
- Tab: 100–220 pt wide, title truncated in the middle, flat active/inactive
  backgrounds separated by 1 px rules, close button on hover, `+` button after
  the last tab.
- Switching tabs swaps the scroll view contents instantly. No cross-fade.
- Dirty state is not shown: autosave means a tab is never meaningfully dirty.
- Closing a tab with content saves first. ⇧⌘T reopens the most recently closed
  tab.
- ⌘N creates `Untitled.note` in the notes folder, then `Untitled 2.note`, and so
  on. The file exists on disk immediately, so it autosaves like any other note.
  Renaming is by double-clicking the tab title; it is optional and never
  prompted.
- ⌘W closes the current tab, after saving it. It is the macOS standard "close
  front window" shortcut and matches Notepad++'s Ctrl+W, which closes the
  current document. Nothing is lost by it: the file is on disk and ⇧⌘T brings
  the tab back.
- ⌘W on the last tab replaces it with a fresh untitled note rather than leaving
  a blank window. If the note being closed is empty and still named
  `Untitled…`, its package is deleted.
- Appearance is **light by default**; the View menu can pin Light, Dark or System.
- Session (tab order, current tab, per-tab caret and scroll) is stored in
  `UserDefaults` and restored synchronously at launch.

### 12.1 Delete and recovery

Notes live in Application Support, so there is no casual Finder browsing to
recover from. Deleting therefore never destroys anything:

- `File → Move to Trash ⌘⌫` closes the tab and moves the whole `.note` package
  to the **system Trash** with `FileManager.trashItem(at:)`. Finder lists it,
  "Put Back" restores it to its original folder, and macOS applies its own
  "remove items from Trash after 30 days" policy — the same retention the app
  would otherwise have to implement and sweep itself.
- If the move fails (volume gone, permissions), the note stays where it is, the
  tab stays open, and a banner explains why. The app never falls back to
  deleting.
- Closing an *empty, never-typed* `Untitled…` tab deletes its package directly;
  there is nothing in it to lose.
- An in-app "Recently Deleted" sheet is deliberately not built for v1: the
  system Trash already provides both the retention window and the restore path.

### Preferences

One small window, three groups, no tabs, no animation:

| Group | Setting | Default |
|---|---|---|
| Notes folder | Path + "Choose…" | `~/Library/Application Support/Blot/Notes` |
| Text | Font family (monospace / proportional list) | monospace (SF Mono) |
| Text | Default size for new tabs | 13 pt |
| Text | Behaviour | word-wrap toggle, spell-check toggle |
| Appearance | Light / Dark / System | Light |

## 13. Menus and shortcuts

- App: About, Preferences ⌘, Quit ⌘Q
- File: New ⌘N, Open ⌘O, Save ⌘S, Close Tab ⌘W, Reopen Closed Tab ⇧⌘T,
  Move to Trash ⌘⌫, Reveal in Finder
- Edit: Undo ⌘Z, Redo ⇧⌘Z, Cut/Copy/Paste, Select All, Find ⌘F, Find Next ⌘G,
  Find Previous ⇧⌘G
- View: Zoom In ⌘+, Zoom Out ⌘−, Actual Size ⌘0, Toggle Word Wrap,
  Toggle Spell Check, Appearance (System / Light / Dark)
- Window: Minimize, Zoom, Next Tab ⌃Tab / ⌥⌘→, Previous Tab ⌃⇧Tab / ⌥⌘←,
  ⌘1…⌘9
- Image (only while the caret is on an image): Larger ⌥⌘↓, Smaller ⌥⌘↑,
  Fit to Width, Actual Size — also available from the right-click menu, which
  is the discoverable path.

## 14. Module layout

```
Package.swift
Sources/NoteCore/            // Foundation only, no AppKit
    Note.swift               // Note, Block, JSON codec
    NotePackage.swift        // load, atomic save, orphan GC, shrink guard
    Assets.swift             // hashing, asset paths, image downscale helpers
    WordIndex.swift          // debounced word index over the whole document
    Indenting.swift          // tab / dedent / outdent transforms
    Deletion.swift           // move to system Trash, failure handling
Sources/BlotKit/             // AppKit, testable without a window
    EditorTextView.swift     // paste routing, key handling, indent actions
    BlockConversion.swift    // Note blocks ⇄ NSAttributedString
    ImageAttachment.swift    // attachment cell, thumbnail cache
    ImagePaste.swift         // pasteboard → PNG → asset
    ImageOverlay.swift       // full-resolution viewer
    CompletionController.swift
    AutosaveController.swift
    TabStripView.swift
    TabController.swift      // one tab: text view, saved state
    MainWindowController.swift
    Preferences.swift
    Theme.swift
    Menus.swift
    Session.swift
Sources/blot/                // executable shell
    main.swift
Tests/NoteCoreTests/
Tests/BlotKitTests/
Resources/Info.plist
build.sh
```

`BlotKit` is a library rather than part of the executable so AppKit-dependent
code (block conversion, paste extraction, indent actions on a real text view)
can be unit-tested with `swift test`; SwiftPM cannot test an executable target
reliably. `Sources/blot/main.swift` is a five-line shell that starts the app.

## 15. Build

- `Package.swift` platform: macOS 14.
- `build.sh`: `swift build -c release` → assemble
  `Blot.app/Contents/{MacOS,Resources}` → write `Info.plist` from
  `Resources/Info.plist` → copy icon → `codesign -s -` (ad-hoc) → optionally
  `open`.
- Target artifacts: arm64, ~1.5 MB bundle, no embedded Swift runtime (the OS
  provides it since 10.14.4).
- Distribution note: ad-hoc signature is fine locally. Sharing with others would
  require a Developer ID and notarization.

## 16. Testing

Unit tests in `NoteCoreTests`:

- JSON round-trip: ASCII, CJK, emoji, tabs, CRLF-free multiline text, an image
  between paragraphs, consecutive images, leading and trailing images.
- Placeholder count: number of `U+FFFC` characters equals number of image blocks.
- Atomic save: a write that fails after `content.tmp` is created leaves the old
  `content` readable and unchanged.
- Orphan GC: unreferenced assets removed, referenced assets kept, GC skipped
  when the content write fails.
- Hash dedupe: two identical pastes produce one asset file and two references.
- Shrink guard: a 90% / 600-character reduction creates `content.bak`; a 40%
  reduction does not.
- Word index: a rebuild over random text reproduces the same counts as a naive
  line-by-line tally; suggestions are case-insensitive, ranked by count then
  alphabetically, and never include words shorter than 2 characters.
- Indent: Tab, ⇧Tab and ⌘[ / ⌘] on empty selections, single lines, multi-line
  selections, already-indented lines, and lines indented with spaces.
- Failure handling: unparsable `content` opens read-only and is never
  overwritten; a note with `version: 2` is refused the same way; a missing asset
  renders a placeholder and the note still saves; a save into a deleted folder
  fails without destroying the old `content`.
- Deletion: moving a note to Trash relocates the whole package and it can be
  restored from Finder; a failed move leaves the package and the tab untouched.

Manual acceptance script (run before each release):

1. Launch. Window appears under 150 ms with the previous session.
2. Paste 20 screenshots into one note. Pastes are instant; the note stays
   responsive while scrolling.
3. Quit with ⌘Q mid-typing. Relaunch: no loss beyond the last second.
4. Paste 4K screenshots until the note holds 50 images. Check RSS stays under
   150 MB and the zoom viewer opens the original resolution.
5. Type Vietnamese with Telex for a while. No dropped keys, no stuck completion
   panel.
6. Autocomplete suggests a word that appears later in the same note.
7. Delete all text, ⌘Z restores it; `content.bak` exists on disk.
8. Force-quit during a save (SIGKILL while typing). Relaunch: note opens.
9. Zoom one tab to 18 pt, then ⌘N: the new tab uses the Preferences default, not
   18 pt. Relaunch: the zoomed tab comes back at 18 pt.
10. ⌘⌫ on a note: it appears in Finder's Trash and "Put Back" restores it with
    its images intact.

## 17. Risks

| Risk | Mitigation |
|---|---|
| TextKit 2 attachment behaviour differs from expectations | Half-day spike before committing; TextKit 1 is the fallback and is fully adequate at note sizes. |
| Custom tab strip fights macOS 26 titlebar | Spike the `NSTitlebarAccessoryViewController` route first; `.fullSizeContentView` is the documented fallback. |
| IME marked text broken by the completion panel | Suppress on `hasMarkedText()`; test Telex from the first commit. |
| Memory growth in image-heavy notes | Display-time thumbnails only, LRU cache, originals read on demand. |
| `.note` package breaks when copied by tools that don't understand packages | Documented; Finder, iCloud Drive, and Time Machine all preserve them. |

## 18. Performance budget

| Metric | Budget |
|---|---|
| Cold launch to usable window | < 150 ms measured from process start. Launching via `open -a` adds 60-120 ms of LaunchServices overhead that is not the app's cost, so it is measured and reported separately. |
| Keystroke to glyph | < 5 ms, no dropped frames |
| Paste a 4K screenshot | < 150 ms |
| Note with 200 images, scroll | 60 fps |
| RSS with 50 images open | < 150 MB settled. A transient peak of up to ~350 MB during a paste burst is accepted: each 4K screenshot is decoded, downscaled and encoded once, then released. |
| Bundle size | < 3 MB |

## 19. Future (explicitly deferred)

Sidebar / library view, cross-note search (FTS), per-note version history,
Markdown export, sync, line numbers, print, image captions, tab reordering by
drag, multiple windows.

## Appendix: test toolchain constraint

Command Line Tools ships no XCTest, so `swift test` cannot find `XCTest`, and it
does not put swift-testing's framework on SwiftPM's search path either. The
project therefore:

- writes all tests with swift-testing (`import Testing`, `@Test`, `#expect`,
  `#require`), and
- runs them through `./test.sh`, which adds `-F`/`-I`/`-rpath` for
  `/Library/Developer/CommandLineTools/Library/Developer/Frameworks` and
  `/Library/Developer/CommandLineTools/Library/Developer/usr/lib`.

Installing full Xcode would remove the need for the wrapper, but is not
required.
