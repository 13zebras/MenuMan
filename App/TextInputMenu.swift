import AppKit
import MenuManCore

/// What the hidden bar's Text Input entry opens: the jobs of Apple's Text Input menu, whose icon can't be hidden.
enum TextInputMenu {
    private final class Choice: NSObject {
        private let run: () -> Void

        init(_ run: @escaping () -> Void) { self.run = run }

        @objc func choose() { run() }
    }

    private static func item(_ title: String, run: @escaping () -> Void) -> NSMenuItem {
        let choice = Choice(run)
        let item = NSMenuItem(title: title, action: #selector(Choice.choose), keyEquivalent: "")
        item.target = choice
        // A menu item doesn't keep its target.
        item.representedObject = choice
        return item
    }

    /// Built for each opening, so it always has the sources that are turned on now.
    ///
    /// - Parameters:
    ///   - emojiTarget: The app that gets the emoji: `EmojiPicker.target`, read before the menu opens.
    ///   - onChoice: Runs before the chosen item does its job.
    static func make(emojiTarget: pid_t?, onChoice: @escaping () -> Void) -> NSMenu {
        let menu = NSMenu()
        let current = InputSources.currentID
        for source in InputSources.enabled {
            let row = item(source.name) {
                onChoice()
                if !InputSources.select(source.id) { NSSound.beep() }
            }
            row.state = source.id == current ? .on : .off
            menu.addItem(row)
        }
        menu.addItem(.separator())
        menu.addItem(item("Show Emoji & Symbols") {
            onChoice()
            guard let emojiTarget else { return NSSound.beep() }
            Task { if await !EmojiPicker.open(in: emojiTarget) { NSSound.beep() } }
        })
        menu.addItem(item("Show Keyboard Viewer") {
            onChoice()
            Task { if await !KeyboardViewer.open() { NSSound.beep() } }
        })
        menu.addItem(.separator())
        menu.addItem(item("Open Keyboard Settings…") {
            onChoice()
            KeyboardSettings.open()
        })
        return menu
    }
}
