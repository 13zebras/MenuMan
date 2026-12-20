// MenuMan experiment 4: can a plain app list input sources, open Emoji & Symbols and show the
// Keyboard Viewer? Logs to /tmp/mm-input.log, then stays open 6s so a screenshot can be taken.
import AppKit
import Carbon

var lines: [String] = []

func sources(_ filter: [CFString: Any], all: Bool) -> [TISInputSource] {
    (TISCreateInputSourceList(filter as CFDictionary, all)?.takeRetainedValue() as? [TISInputSource]) ?? []
}

func string(_ source: TISInputSource, _ key: CFString) -> String {
    guard let pointer = TISGetInputSourceProperty(source, key) else { return "?" }
    return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
}

for source in sources([kTISPropertyInputSourceIsSelectCapable: true, kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any], all: false) {
    lines.append("input source: \(string(source, kTISPropertyLocalizedName)) [\(string(source, kTISPropertyInputSourceID))]")
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.activate(ignoringOtherApps: true)

// Each remaining argument is a palette id to select (which shows that palette).
for id in CommandLine.arguments.dropFirst() {
    let found = sources([kTISPropertyInputSourceID: id], all: true)
    lines.append("\(id): found \(found.count)" + (found.first.map { ", select status \(TISSelectInputSource($0))" } ?? ""))
}
try? lines.joined(separator: "\n").write(toFile: "/tmp/mm-input.log", atomically: true, encoding: .utf8)
DispatchQueue.main.asyncAfter(deadline: .now() + 6) { exit(0) }
app.run()
