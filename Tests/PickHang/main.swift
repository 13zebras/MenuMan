import AppKit

final class Hang: NSObject {
    @objc func block() {
        // The test can tell when the action is running without asking the blocked app over Accessibility.
        let marker = ProcessInfo.processInfo.environment["PICK_HANG_MARKER"].map { URL(filePath: $0) }
        let created = marker.flatMap { try? Data().write(to: $0, options: .withoutOverwriting) } != nil
        // Outlast both the press timeout and the grace period for a manual click.
        Thread.sleep(forTimeInterval: 20)
        if created, let marker { try? FileManager.default.removeItem(at: marker) }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let hang = Hang()
let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
item.button?.title = "PH"
item.button?.target = hang
item.button?.action = #selector(Hang.block)
app.run()
