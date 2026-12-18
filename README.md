# SevenZip for macOS

A native macOS GUI front end for the official [7-Zip](https://7-zip.org) console engine (`7zz`), built with SwiftUI + AppKit.

7-Zip itself does not ship a macOS GUI (only the `7zz` command line tool). This project wraps the official engine in a Finder-like archive browser and dialogs similar to the Windows 7-Zip File Manager.

> Unofficial project — not affiliated with or endorsed by 7-zip.org or Igor Pavlov. All archive work is done by the official `7zz` binary (GNU LGPL), bundled in `Vendor/` and inside the built app.

## Features

- **Multiple independent windows**: each window owns its own archive state, history, selection and password. Use File › New Window (⌘N) or open another archive to get a second window; files opened from Finder go to the active blank window or open a new window when the active one already shows an archive.
- **Archive browser**: open `.7z`, `.zip`, `.rar` (read-only), `.tar`, `.gz`, `.xz`, `.bz2`, `.zst`, `.iso`, `.dmg`, `.wim` and more; browse folders inside the archive with breadcrumbs, back/forward/up history and a filter field.
- **Table view**: name, size, packed size, modified date, method, CRC, lock icon for encrypted entries; sortable columns; folder totals; implicit folders synthesized when an archive has no directory entries.
- **Open files** directly from an archive: double-click extracts the single file to a temp folder and opens it with the default app.
- **Extract**: destination picker, overwrite / skip / auto-rename modes, extract selection only, password field, optional "Show in Finder"; progress overlay with cancel; `Extract Here` (⇧⌘E).
- **New archive**: 7z, ZIP, TAR, GZIP, BZIP2, XZ, WIM; compression level, method, solid mode, split volumes, CPU threads; password protection with AES-256 for 7z, file-name encryption (`-mhe=on`), ZIP ZipCrypto/AES-256.
- **Add files / folders** to the current archive (toolbar, menu, or drag & drop onto the window).
- **Delete entries** from the archive (context menu).
- **Test archive** integrity with live progress.
- **Archive Info** sheet with header properties, totals and engine info.
- **Password handling**: prompts when opening header-encrypted archives or extracting encrypted content, retries on wrong password, stores the password for the session only.
- **Finder-like integration**: double-click an archive (alternate handler), drag archives onto the app to open, drag files/folders onto the welcome window to create a new archive, recent archives list.
- **Cancel** long running jobs; progress parsed from 7zz `-bsp1` output.
- **English UI**, native dark mode support.

## Requirements

- macOS 14 or later (Apple Silicon; built with the bundled arm64 `7zz`).
- Swift 6 toolchain (Command Line Tools are enough — full Xcode is **not** required).
  - Note: the macOS 27 SDK in Command Line Tools declares SwiftUI's `@State` etc. as external macros whose plugin ships only with full Xcode. `scripts/build_app.sh` detects this and automatically falls back to the newest SDK that still uses property wrappers (`MacOSX26.5.sdk` on the tested machine). With full Xcode installed, the default SDK is used.
- `Vendor/7zz` is already present; `scripts/fetch_7zz.sh` re-downloads it from the official GitHub release if needed.

## Build & run

```bash
# Build dist/SevenZip.app (release by default)
scripts/build_app.sh

# Build a debug bundle
scripts/build_app.sh debug

# Launch
open dist/SevenZip.app

# Open an archive directly
open -a "$PWD/dist/SevenZip.app" ~/Downloads/something.7z
```

The app bundle is ad-hoc signed (`codesign --sign -`) for local use; it is not notarized.

Menu shortcuts: New Window ⌘N (SwiftUI default), New Archive… ⇧⌘N, Open Archive… ⌘O, Close Archive ⇧⌘W, Extract… ⌘E, Extract Here ⇧⌘E, Test Archive ⌘T, Archive Info ⌘I, Add Files… ⇧⌘A.

## Tests

```bash
scripts/test.sh
```

Uses Swift Testing (bundled with the toolchain). The suite covers:

- `7zz l -slt` parser (7z, zip, encrypted entries, dates with fractional seconds)
- Archive tree building (implicit folders, aggregated sizes, encrypted flags)
- Progress parser against 7zz's backspace-redraw output
- Command builders (list/extract/create/add/test/delete, passwords, AES, volumes)
- Engine integration tests against the real bundled `Vendor/7zz`: create → list → extract → test → add → delete round trip, header-encrypted 7z flow, AES ZIP, non-archive error handling, live progress.

## Project layout

```
Package.swift              Root package: SevenZipCore library + tests (no SwiftUI)
Sources/SevenZipCore/      Engine wrapper, command builders, listing/tree/progress parsers
Tests/SevenZipCoreTests/   Swift Testing suites (unit + integration)
App/Package.swift          App package (depends on root package by path)
App/Sources/SevenZipMac/   SwiftUI + AppKit app (AppModel, views, sheets)
Resources/Info.plist       App bundle metadata + document types
Resources/AppIcon.icns     Generated app icon
Tools/make_icon.swift      Renders the app icon programmatically
Vendor/7zz                 Official 7-Zip 26.06 console binary (arm64) + license
scripts/build_app.sh       Builds Swift package and assembles dist/SevenZip.app
scripts/fetch_7zz.sh       Downloads official 7zz into Vendor/
scripts/test.sh            Runs Swift Testing suite
```

### Quick look at the code

- `SevenZipCore/SevenZipEngine.swift`: locates `7zz` (bundled in `Contents/Resources/bin/7zz`, Homebrew, PATH, or custom path), runs it with pipes, parses progress, classifies password errors and cancellation.
- `SevenZipCore/ArchiveListingParser.swift`: parses `7zz l -slt -sccUTF-8` output.
- `SevenZipCore/ArchiveTree.swift`: builds the navigable folder tree and aggregate sizes.
- `App/Sources/SevenZipMac/AppModel.swift`: all app state and actions (open, extract, create, add, delete, test, password prompting).
- `App/Sources/SevenZipMac/Views/`: welcome screen, archive browser, extract/new archive/password/info sheets, progress overlay.

## Notes & limitations

- RAR can be browsed/extracted but not created or modified (same as 7-Zip).
- `GZIP`, `BZIP2` and `XZ` are single-file formats; the New Archive sheet validates this and suggests 7z/ZIP/TAR for folders. (TAR.GZ multi-step packing is not implemented.)
- No Finder Sync context menu, no self-extracting archives, no two-pane file system browser — it browses archives only; use Finder for the file system.
- Passwords are kept in memory for the session only (`archivePassword` in `AppModel`), never written to disk.
- If `7zz` is not found, the welcome screen shows a “Locate 7zz…” button to choose a binary manually; the custom path is stored in `UserDefaults` as `Custom7zzPath`.
- `Vendor/7zz` and the copy inside the built app are the same official 26.06 arm64 binary (SHA-256 `56cf8eb2fdc6f9c0ac5d7a3cd238505814ac8ed6b88a7c64a7e3256036252c60`).
