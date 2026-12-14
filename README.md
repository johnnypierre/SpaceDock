<p align="center"><img src="Assets/icon.png" width="128" alt="SpaceDock icon"></p>

# SpaceDock

A Dock editor for macOS: add empty spaces between icons, add, rearrange and remove items, and preview the result before applying it.

<p align="center"><a href="https://github.com/johnnypierre/SpaceDock/releases/latest/download/SpaceDock.dmg"><img src="Assets/download-button.svg" width="260" alt="Download SpaceDock for macOS"></a></p>

<p align="center"><img src="Assets/demo.gif" width="900" alt="Adding two spacers and a small spacer from the tray, moving an icon, then removing an icon by dragging it out of the Dock"></p>

## Features

- Preview of your current Dock, where it actually is: at the bottom, or down the left or right edge. Apps first, then folders and files.
- Open apps that are not kept in the Dock, and recent apps if the Dock shows them, appear dimmed after your apps. Right-click one and choose Keep in Dock to add it.
- Spacer tray: drag a spacer, a small spacer or a flexible spacer into the Dock, which opens up under the pointer as you move. Clicking a block adds it after the selected item. A flexible spacer stretches the Dock to the full width of the screen and takes the remaining room, pushing what comes before it to one end and what comes after it to the other; the preview shows it that way.
- Add apps, folders and files with the **+** button, with Edit → Add Apps or Folders…, or by dragging them from the Finder onto the preview. Something already in the Dock is selected instead of being added twice.
- Rearrange by dragging any item. Apps and folders stay in their own section; spacers go anywhere.
- Select several items with ⌘-click or ⇧-click, then drag, move or remove them together.
- Remove an item by dragging it out of the Dock. Edit → Remove All Spacers clears every spacer in one step.
- Right-click an item to add a spacer, a small spacer or a flexible spacer right after it. On a spacer, the menu also converts it to either of the other two kinds.
- Undo and redo (⌘Z and ⇧⌘Z).
- Everything can also be done from the keyboard through the Edit menu: ← and → (↑ and ↓ when the Dock is on the side) move the selection, ⌫ removes it.
- Nothing is written until you click **Apply**; the Dock then restarts.
- Automatic backup before every write. The Restore Backup menu in the toolbar lists the most recent backups by date (10 by default, up to 50 in Settings), plus the Dock as it was before SpaceDock first changed it.
- Saved layouts: save the layout shown under a name and load it back from the Layouts menu. Loading is an edit like any other: it can be undone, and reaches the Dock only when you click **Apply**.
- A warning if the Dock was modified elsewhere since SpaceDock loaded it.
- A notice when a newer version is available.
- Settings window (SpaceDock → Settings…, ⌘,): the language of the interface, the automatic update check, and how many backups are kept.
- Available in English, French, German, Spanish, Italian, Brazilian Portuguese, Dutch, Japanese and Simplified Chinese, following the language of the system unless you pick one in Settings. The choice applies the next time SpaceDock opens; the Relaunch Now button in the window does it right away. It is the same per-app language that System Settings → Language & Region → Applications sets.

## Installation

### Download the app

1. Download [SpaceDock.dmg](https://github.com/johnnypierre/SpaceDock/releases/latest/download/SpaceDock.dmg), the latest version. Earlier versions are on the [Releases](https://github.com/johnnypierre/SpaceDock/releases) page.
2. Open the disk image and drag SpaceDock to Applications.
3. On first launch, macOS refuses to open the app because it is not notarized by Apple. Open System Settings → Privacy & Security, then click "Open Anyway". On macOS 13 and 14, right-clicking the app and choosing "Open" is enough.

### Build from source

You need macOS 13 or later and Xcode.

```bash
git clone https://github.com/johnnypierre/SpaceDock.git
cd SpaceDock
./build-app.sh
open SpaceDock.app
```

The script produces `SpaceDock.app` (universal binary, Apple Silicon and Intel) and `SpaceDock.dmg`. An app built on your own Mac is not blocked by Gatekeeper.

### Try it without touching your Dock

Demo mode shows a sample Dock instead of yours and never writes anything; the Settings window opens but is read-only:

```bash
open SpaceDock.app --args --demo
```

## Backups and layouts

Before every write, SpaceDock saves the state of the Dock in `~/Library/Application Support/SpaceDock/`:

- `Backups/`: the state before each of the most recent writes (10 by default, 5 to 50 in Settings), one file per write, named after its date and time in UTC (for example `2026-12-13T22-15-04Z.plist`). Older backups are deleted when the next backup is made. Restoring one first backs up the current state, so a restore can itself be undone from the same menu.
- `backup-original.plist`: the state before the very first write, shown as Original Dock in the menu. This file is never overwritten or deleted.

The `backup-last.plist` file of version 1.1 is moved into `Backups/` on first launch.

Saved layouts are in `Layouts/`, one file per layout, in the same format. Deleting a layout moves its file to the Trash.

To go back to the original state without the app:

```bash
defaults import com.apple.dock ~/Library/Application\ Support/SpaceDock/backup-original.plist
killall Dock
```

Any backup or layout can be imported the same way.

## How it works

SpaceDock reads and writes the `persistent-apps` and `persistent-others` keys of the `com.apple.dock` preferences, then restarts the Dock with `killall Dock`. Spacers are `spacer-tile`, `small-spacer-tile` and `flex-spacer-tile` tiles, which the Dock handles itself: no process runs in the background, and the spacers stay in place once SpaceDock is closed or deleted. A flexible spacer is sized by the Dock, not by SpaceDock: it stretches the Dock to the full width of the screen and takes the room the other tiles leave. The preview draws it that way, with an arrow to tell it apart. Observed in a Dock at the bottom, with one flexible spacer and with two. The preview assumes, without having checked, that several split the room exactly equally, and that the same holds on a side Dock (along its height) and in the folders section.

At launch, at most once a day, SpaceDock asks GitHub whether a newer release exists: a single anonymous HTTPS request to `api.github.com`, and nothing else. Turn it off with Automatically Check for Updates in SpaceDock → Settings….

## Limitations

- The app is ad hoc signed and not notarized, hence the Gatekeeper step at installation.
- The translations were not reviewed by native speakers.
- Open and recent apps are shown as SpaceDock reads them: their order and number may differ slightly from the real Dock. The Finder and the Trash are not shown.
- The external-change warning compares the order, type and target of the items. A change to a stack's display settings made in the meantime is not detected and will be overwritten when you apply.
- SpaceDock is developed on macOS 27. Earlier versions, from macOS 13 on, are untested.

## Development

`swift run` starts the app without the bundle, and `swift run SpaceDock --demo` starts it in demo mode. Without the bundle the interface is always in English.

`swift test` runs the unit tests. They work on an in-memory Dock and temporary directories, never on the real Dock.

The translations are in `Resources/<language>.lproj/Localizable.strings`, keyed by the English text of the sources; `build-app.sh` copies them into the app. A test fails if a language lacks a key or changes the arguments of one.

The images in this README are regenerated from the repository root:

- `swift scripts/make-icon.swift` for the icon;
- `swift scripts/make-demo.swift`, after `./build-app.sh`, for the demo. The app replays a guided tour in demo mode, driving itself with fake mouse events, and captures its own window; [ffmpeg](https://ffmpeg.org) then encodes the GIF. Do not use the Mac during the tour: the window has to stay in front, or the recording is rejected.

## License

[MIT](LICENSE)
