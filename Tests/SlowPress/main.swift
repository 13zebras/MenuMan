import AppKit

/// A test app for the UI tests: a menu bar icon whose press gets no answer for 8 seconds, longer than MenuMan waits.
final class Target: NSObject {
    @objc func pressed() {
        Thread.sleep(forTimeInterval: 8)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let target = Target()
let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
item.button?.title = "SP"
item.button?.target = target
item.button?.action = #selector(Target.pressed)
app.run()
