# MenuMan

A small menu bar manager for macOS 27 and later, written in Swift and SwiftUI.

MenuMan hides menu bar icons per app, through the same "Allow in Menu Bar" switches as System Settings > Menu Bar. When MenuMan quits, every icon it hid comes back.

It is early work, built for one person's own use. A bar below the menu bar for the hidden apps, and the Settings lists, are still to come.

## What it does

- Puts each app with a menu bar icon in one of three lists: Visible, Hidden, or Always Hidden.
- Keeps Always Hidden apps off, even when something else turns them back on.
- Marks new apps, so you can sort them.
- Never hides the recording and microphone indicators.
- Never goes online, and never asks for Screen Recording.

## Permissions

MenuMan asks for two permissions on first launch, with the steps for each:

- **Accessibility**, to list the menu bar apps.
- **The Control Center folder** (`~/Library/Group Containers/group.com.apple.controlcenter`), through Privacy & Security > Full Disk Access > Choose Folders, to flip the switches.

## Building

You need Xcode, and [XcodeGen](https://github.com/yonaskolb/XcodeGen), [SwiftFormat](https://github.com/nicklockwood/SwiftFormat), and [SwiftLint](https://github.com/realm/SwiftLint). `setup` installs the tools that are missing.

```bash
./scripts/dev.sh setup
./scripts/dev.sh check
./scripts/dev.sh install
```

`install` builds the DEV app, signed, and puts it in `~/Applications`. To sign it, put your Apple team ID in `scripts/local.sh`, as `DEVELOPMENT_TEAM=<team ID>`.
