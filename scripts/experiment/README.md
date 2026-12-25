# Experiment scripts

Throwaway scripts from the hiding experiment (13Z-994). They are for reference, and are not part of the app. Run them only in a test VM: they change the real menu bar switches.

| File | What it does |
| --- | --- |
| `Probe.swift`, `build-probe.sh` | The method that works: an app that flips a switch through `CFPreferences`. Needs Full Disk Access for all files. Access to only the folder, through Choose Folders, was not enough for MenuMan on macOS 27.3.1 (13Z-1027). |
| `watch.py` | Times how fast the menu bar changes after a flip. |
| `flip.py`, `flip.swift`, `flip2.swift` | Command-line attempts. They do not change the menu bar live. |
| `add.py` | Adds a record for an app by writing the file directly. |
| `Input.swift`, `build-input.sh`, `palettes.swift` | Input source tests. Selecting a palette input source shows nothing. Emoji & Symbols opens when the front app's own menu item is pressed through Accessibility. Keyboard Viewer has no reliable public way: setting `virtualKeyboardOnOff` in `com.apple.universalaccess` to true opens it only after Apple's own menu item has opened it since login, and not again after its close button (13Z-1005). |
