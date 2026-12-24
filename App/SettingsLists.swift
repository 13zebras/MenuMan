import CoreTransferable
import MenuManCore
import SwiftUI
import UniformTypeIdentifiers

/// The Visible, Hidden, and Always Hidden lists of the settings window.
struct AppLists: View {
    let apps: MenuBarApps
    let switches: MenuBarSwitches
    @State private var dragSource = UUID()
    @State private var insertion: Int?
    /// The Hidden app whose show rules are open.
    @State private var rulesApp: MenuBarApp?
    private let rowHeight: CGFloat = 30
    /// A borderless menu draws a symbol at its own size, whatever the font of its label. It keeps the size of an image.
    private static let menuIcon = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 16, weight: .regular)) ?? NSImage()

    var body: some View {
        let all = apps.all
        let lists = [all.filter { $0.group == .visible }, apps.hiddenList, all.filter { $0.group == .alwaysHidden }]
        // All three are as high as the longest, so that the window fits every app until it is at its limit.
        let height = CGFloat(max(lists.map(\.count).max() ?? 0, 3)) * rowHeight
        VStack(alignment: .leading, spacing: 10) {
            if switches.isShowingEverything {
                Label(
                    "Show Everything is on. Turn it off to hide apps in Hidden and Always Hidden.",
                    systemImage: "eye.fill",
                )
            } else {
                Text("""
                Drag apps between lists to hide or show them. If an app has two icons, both hide together. Apple’s \
                older menu extras, such as Time Machine and VPN, are one entry and hide together.
                """)
            }
            HStack(spacing: SettingsLayout.gap) {
                column(
                    "Visible", "Command-drag icons in the menu bar to reorder them.",
                    group: .visible, rows: lists[0], height: height,
                )
                column(
                    "Hidden", "Drag apps up or down to set the order in the hidden bar.",
                    group: .hidden, rows: lists[1], height: height,
                )
                column(
                    "Always Hidden", switches.isShowingEverything
                        ? "These apps stay out of the hidden bar."
                        : "These apps stay out of the menu bar and the hidden bar.",
                    group: .alwaysHidden, rows: lists[2], height: height,
                )
            }
            if apps.littleSnitchIsUnreadable {
                Label(
                    "In Little Snitch, turn on Security > Allow GUI Scripting access to Little Snitch.",
                    systemImage: "info.circle",
                )
            }
            if let problem = switches.problem {
                HStack {
                    Label(problem.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                    Button("Try Again") { switches.retry() }
                }
            }
        }
        .sheet(item: $rulesApp) { ShowRulesEditor(app: $0, apps: apps, switches: switches) }
    }

    private func column(
        _ title: String, _ explanation: String, group: MenuBarSwitches.Group, rows: [MenuBarApp], height: CGFloat,
    ) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(title).font(.headline)
                    InfoButton(subject: title, text: explanation)
                    Spacer()
                    Text(rows.count == 1 ? "1 app" : "\(rows.count) apps").foregroundStyle(.secondary)
                }
                Divider()
                // The drag gestures of List and the row can both stay active after a drop on macOS 27.
                GeometryReader { size in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(rows) { app in
                                row(app, in: rows)
                                    .frame(height: rowHeight)
                                    .padding(.horizontal, 6)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: size.size.height, alignment: .top)
                        .contentShape(Rectangle())
                        .overlay {
                            if rows.isEmpty { Text("Drop apps here").foregroundStyle(.secondary) }
                        }
                        .overlay(alignment: .top) {
                            if group == .hidden, let insertion {
                                Rectangle().fill(.tint).frame(height: 2)
                                    .offset(y: max(0, CGFloat(insertion) * rowHeight - 2))
                            }
                        }
                        .dropDestination(for: DraggedApp.self) { items, session in
                            drop(items, into: group, at: offset(session, in: rows), in: rows)
                        }
                        .onDropSessionUpdated { session in
                            guard group == .hidden, session.localSession != nil else { return }
                            switch session.phase {
                            case .entering, .active: insertion = offset(session, in: rows)
                            default: insertion = nil
                            }
                        }
                    }
                    .accessibilityLabel(title)
                }
                .frame(minHeight: 3 * rowHeight, idealHeight: height)
            }
            .padding(6)
        }
        .frame(maxWidth: .infinity)
    }

    private func offset(_ session: DropSession, in rows: [MenuBarApp]) -> Int {
        min(rows.count, max(0, Int((session.location.y / rowHeight).rounded())))
    }

    private func drop(_ items: [DraggedApp], into group: MenuBarSwitches.Group, at offset: Int, in rows: [MenuBarApp]) {
        guard let item = items.first, item.source == dragSource,
              let app = apps.all.first(where: { $0.id == item.bundleID }) else { return }
        if group == .hidden {
            switches.dropInHidden(app.id, at: offset, in: rows)
        } else if app.group != group || app.isNew {
            switches.move(app.id, to: group)
        }
    }

    private func row(_ app: MenuBarApp, in rows: [MenuBarApp]) -> some View {
        let off = app.group == .visible && switches.isAllowed[app.id] == false
        let offLabel = switches.isWaitingToShow(app.id) ? "Still off" : "Off in System Settings"
        let index = app.group == .hidden ? rows.firstIndex(where: { $0.id == app.id }) : nil
        let waiting = "Waiting for menu bar switch"
        let status = [
            app.isNew ? "New" : nil,
            off ? offLabel : nil,
            app.isWaitingForSwitch ? waiting : nil,
            app.isInstalled ? nil : "Not installed",
            index.map { "Hidden, \($0 + 1) of \(rows.count)" },
        ].compactMap(\.self).joined(separator: ", ")
        return HStack {
            HStack {
                Image(nsImage: app.icon).resizable().scaledToFit().frame(width: 20, height: 20)
                    .accessibilityHidden(true)
                Text(app.name).lineLimit(1).help(app.name)
                Spacer()
                if app.isNew { Text("New").font(.caption.bold()).foregroundStyle(.tint) }
                if off { Text(offLabel).font(.caption).foregroundStyle(.secondary) }
                if app.isWaitingForSwitch {
                    Text(waiting).font(.caption).foregroundStyle(.secondary)
                        // It may have no icon at all, as an app from an imported file.
                        .help("macOS has no switch for \(app.name) yet. \(MenuManApp.name) can hide its icon once "
                            + "there is one.")
                }
                if !app.isInstalled { Text("Not installed").font(.caption).foregroundStyle(.secondary) }
                if index != nil { ShowRulesEditor.status(of: app, apps: apps, switches: switches) }
            }
            .contentShape(Rectangle())
            .draggable(DraggedApp(source: dragSource, bundleID: app.id))
            Menu {
                moves(of: app, off: off, index: index, in: rows)
                if index != nil {
                    Divider()
                    Button("Show Rules…") { rulesApp = app }
                }
            } label: {
                Label { Text("Move \(app.name)") } icon: { Image(nsImage: Self.menuIcon) }.labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            // VoiceOver reads it as the hint.
            .help(index == nil ? "Move \(app.name)" : "Move \(app.name), or set its show rules")
            .accessibilityValue(status)
            .fixedSize()
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func moves(of app: MenuBarApp, off: Bool, index: Int?, in rows: [MenuBarApp]) -> some View {
        if app.group != .visible {
            Button("Move to Visible") { switches.move(app.id, to: .visible) }
        } else if off || app.isNew {
            Button(off ? "Turn On in Menu Bar" : "Keep Visible") { switches.move(app.id, to: .visible) }
        }
        if app.group != .hidden {
            Button("Move to Hidden") { switches.move(app.id, to: .hidden) }
        }
        if app.group != .alwaysHidden {
            Button("Move to Always Hidden") { switches.move(app.id, to: .alwaysHidden) }
        }
        if let index {
            Divider()
            Button("Move Up") { switches.dropInHidden(app.id, at: index - 1, in: rows) }
                .disabled(index == 0)
            Button("Move Down") { switches.dropInHidden(app.id, at: index + 2, in: rows) }
                .disabled(index == rows.count - 1)
        }
    }
}

private nonisolated struct DraggedApp: Codable, Transferable {
    let source: UUID
    let bundleID: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json).visibility(.ownProcess)
    }
}
