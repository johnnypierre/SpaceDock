<p align="center"><img src="Assets/icon.png" width="128" alt="SpaceDock icon"></p>

# SpaceDock

A Dock editor for macOS: add empty spaces between icons, rearrange and remove items, and preview the result before applying it.

<p align="center"><a href="https://github.com/johnnypierre/SpaceDock/releases/latest/download/SpaceDock.dmg"><img src="Assets/download-button.svg" width="260" alt="Download SpaceDock for macOS"></a></p>

<p align="center"><img src="Assets/demo.gif" width="900" alt="Adding two spacers and a small spacer from the tray, moving an icon, then removing an icon by dragging it out of the Dock"></p>

## Features

- Preview of your current Dock: apps first, then folders and files.
- Spacer tray: drag a spacer or a small spacer into the Dock, which opens up under the pointer as you move. Clicking a block adds it after the selected item.
- Rearrange by dragging any item. Apps and folders stay in their own section; spacers go anywhere.
- Remove an item by dragging it out of the Dock.
- Right-click an item to add a spacer or a small spacer right after it. On a spacer, the menu also converts it to a small spacer, and back.
- Undo and redo (⌘Z and ⇧⌘Z).
- Everything can also be done from the keyboard through the Edit menu: ← and → move the selected item, ⌫ removes it.
- Nothing is written until you click **Apply**; the Dock then restarts.
- Automatic backup before every write, and a Restore Last Backup button in the toolbar to go back.
- A warning if the Dock was modified elsewhere since SpaceDock loaded it.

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

Demo mode shows a sample Dock instead of yours and never writes anything:

```bash
open SpaceDock.app --args --demo
```

## Backups

Before every write, SpaceDock saves the state of the Dock in `~/Library/Application Support/SpaceDock/`:

- `backup-last.plist`: the state before the last write. Restore Last Backup puts it back and saves the current state in its place, so restoring a second time brings that state back.
- `backup-original.plist`: the state before the very first write. This file is never overwritten.

To go back to the original state without the app:

```bash
defaults import com.apple.dock ~/Library/Application\ Support/SpaceDock/backup-original.plist
killall Dock
```

## How it works

SpaceDock reads and writes the `persistent-apps` and `persistent-others` keys of the `com.apple.dock` preferences, then restarts the Dock with `killall Dock`. Spacers are `spacer-tile` and `small-spacer-tile` tiles, which the Dock handles itself: no process runs in the background, and the spacers stay in place once SpaceDock is closed or deleted.

## Limitations

- The app is ad hoc signed and not notarized, hence the Gatekeeper step at installation.
- The interface is in English only.
- Open apps that are not pinned and recent apps are not shown.
- The external-change warning compares the order, type and target of the items. A change to a stack's display settings made in the meantime is not detected and will be overwritten when you apply.
- SpaceDock is developed on macOS 27. Earlier versions, from macOS 13 on, are untested.

## Development

`swift run` starts the app without the bundle, and `swift run SpaceDock --demo` starts it in demo mode.

The images in this README are regenerated from the repository root:

- `swift scripts/make-icon.swift` for the icon;
- `swift scripts/make-demo.swift`, after `./build-app.sh`, for the demo. The app replays a guided tour in demo mode, driving itself with fake mouse events, and captures its own window; [ffmpeg](https://ffmpeg.org) then encodes the GIF. Do not use the Mac during the tour: the window has to stay in front, or the recording is rejected.

## License

[MIT](LICENSE)
