import Carbon.HIToolbox
import MenuManCore
import SwiftUI

/// A button that takes the next key press as the shortcut.
struct ShortcutRecorder: View {
    let setting: String
    @Binding var shortcut: Shortcut?
    @State private var monitor: Any?
    private static var stopRecording: (() -> Void)?

    var body: some View {
        HStack {
            Button(monitor != nil ? "Press the keys…" : shortcut?.description ?? "Record Shortcut") {
                if monitor == nil { start() } else { stop() }
            }
            .accessibilityLabel("Record \(setting)")
            .accessibilityValue(monitor != nil ? "Press the keys…" : shortcut?.description ?? "Not set")
            if shortcut != nil, monitor == nil {
                Button("Remove \(setting)", systemImage: "xmark.circle.fill") { shortcut = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
        }
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func start() {
        // Only one recorder can receive the next key press.
        Self.stopRecording?()
        Self.stopRecording = stop
        // A registered shortcut never reaches this window, so the user couldn't choose the same one again.
        GlobalShortcut.isSuspended = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let recorded = Shortcut(
                keyCode: event.keyCode, modifiers: event.modifierFlags,
                characters: event.characters(byApplyingModifiers: []),
            ) {
                // First, since no shortcut can be set while they are all suspended.
                stop()
                shortcut = recorded
            } else if Int(event.keyCode) == kVK_Escape {
                stop()
            }
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        Self.stopRecording = nil
        GlobalShortcut.isSuspended = false
    }
}
