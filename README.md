# MenuMan

A small menu bar manager for macOS 27 and later, written in Swift and SwiftUI.

MenuMan hides menu bar icons per app, through the same "Allow in Menu Bar" switches as System Settings > Menu Bar. It hides Apple's own items one by one, from a fixed list. When MenuMan quits, it puts back what it changed, and warns you if that fails.

It is built for one person's own use.

## What it does

- Puts each app with a menu bar icon in one of three lists in Settings: Visible, Hidden, or Always Hidden. Drag an app to move it.
- Keeps Always Hidden apps off, even when something else turns them back on.
- Marks new apps, so you can sort them.
- Opens a hidden bar below the menu bar, with the Hidden apps in the order of their list. A click on MenuMan's icon or a keyboard shortcut opens it. The bar is a vertical list or a horizontal row.
- Shows a selected app's icon in the menu bar, opens its menu, and hides the icon again when the menu closes.
- Closes the hidden bar when an app is selected, on a click elsewhere, after a time, or only when you close it.
- Hides Apple's own items too: Wi‑Fi, Bluetooth, Sound, Display, Focus, Screen Mirroring, AirDrop, Accessibility Shortcuts, Hearing, Music Recognition, Voice Control, Fast User Switching, Text Input, and Spotlight. The older menu extras, such as Time Machine and VPN, are one entry and hide together.
- Ends the hidden bar with a Text Input entry, to change the input source, unless Apple's Text Input item is in the bar.
- Gives the hidden bar a background and a border that you choose: the system's, glass, or your own colour.
- Shows a hidden app by rule: while it is in front, for some seconds after launch, while the Mac runs on battery or on external power, or while another app is running.
- Shows every hidden icon at once with Show Everything, from the menu or a keyboard shortcut.
- Exports the settings to a file, and imports them.
- Starts at login.
- Never hides the recording, microphone, and camera indicators, the clock, or Control Center's icon.
- Never goes online, and never asks for Screen Recording.

## Permissions

MenuMan asks for two permissions on first launch, with the steps for each:

- **Accessibility**, to list the menu bar apps.
- **Full Disk Access**, to flip the switches, which macOS keeps in the Control Center folder (`~/Library/Group Containers/group.com.apple.controlcenter`). This gives access to all files. On macOS 27.3, click Bypass System Protections: Choose Folders isn't enough, because macOS then still blocks the folder. MenuMan also changes Control Center's own settings for the items above.

## Building

You need Xcode, and [XcodeGen](https://github.com/yonaskolb/XcodeGen), [SwiftFormat](https://github.com/nicklockwood/SwiftFormat), and [SwiftLint](https://github.com/realm/SwiftLint). `setup` installs the tools that are missing.

```bash
./scripts/dev.sh setup
./scripts/dev.sh check
./scripts/dev.sh install
```

`install` builds the DEV app, signed, and puts it in `~/Applications`. To sign it, put your Apple team ID in `scripts/local.sh`, as `DEVELOPMENT_TEAM=<team ID>`.
