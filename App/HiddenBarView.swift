import MenuManCore
import SwiftUI

enum HiddenBarEntry: Identifiable, Equatable {
    case app(MenuBarApp)
    /// Opens `TextInputMenu`. Every bar ends with it, unless Apple's Text Input item is in the bar.
    case textInput

    /// No bundle ID has a space.
    var id: String {
        switch self {
        case let .app(app): app.id
        case .textInput: "Text Input"
        }
    }

    var name: String {
        switch self {
        case let .app(app): app.name
        case .textInput: "Text Input"
        }
    }
}

struct HiddenBarView: View, Equatable {
    let entries: [HiddenBarEntry]
    let style: HiddenBarStyle
    let spacing: HiddenBarSpacing
    let message: String?
    let bar: HiddenBar
    /// The entry that the keyboard has chosen.
    var selection: Int?
    /// How many arrow keys the bar got. One at either end of the row changes no selection.
    var arrowPresses = 0
    @State private var hoveredID: String?
    /// Where each icon of the row is, in the coordinates of the bar, from its top left.
    @State private var iconFrames: [String: CGRect] = [:]

    /// The name of an icon of the row, and where that icon is.
    struct RowLabel: Equatable {
        let name: String
        let icon: CGRect
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        (lhs.entries, lhs.style, lhs.spacing, lhs.message, lhs.bar) == (
            rhs.entries, rhs.style, rhs.spacing, rhs.message, rhs.bar,
        ) && (lhs.selection, lhs.arrowPresses) == (rhs.selection, rhs.arrowPresses)
    }

    var body: some View {
        VStack(alignment: style == .vertical ? .leading : .center) {
            if let message { Text(message).foregroundStyle(.secondary) }
            let axis: Axis.Set = style == .vertical ? .vertical : .horizontal
            ViewThatFits(in: axis) {
                items
                ScrollViewReader { proxy in
                    ScrollView(axis) { items }
                        // Let the highlight extend past the icons, but keep list rows below the message.
                        .scrollClipDisabled(style == .horizontal)
                        // A long bar shows only a part, and the keyboard can choose an entry outside it.
                        .onChange(of: selection, initial: true) {
                            if let chosenID { proxy.scrollTo(chosenID) }
                        }
                }
            }
        }
        .padding(.vertical, 8)
        // The ends of the row grow with the room between its icons. 8 keeps room for the highlight.
        .padding(.horizontal, style == .horizontal ? max(8, spacing.points * 2 / 3) : 8)
        .onChange(of: selection) {
            if selection != nil { hoveredID = nil }
        }
        // The label names what was chosen last, by the pointer or by a key.
        .onChange(of: arrowPresses) { hoveredID = nil }
        .onChange(of: rowLabel, initial: true) { bar.showRowLabel(rowLabel) }
    }

    /// The row has no room for names. The bar shows this one below itself, so that the row is no taller for it.
    private var rowLabel: RowLabel? {
        guard style == .horizontal, let id = hoveredID ?? chosenID, let icon = iconFrames[id],
              let entry = entries.first(where: { $0.id == id }) else { return nil }
        return RowLabel(name: entry.name, icon: icon)
    }

    @ViewBuilder private var items: some View {
        switch style {
        case .vertical:
            VStack(alignment: .leading, spacing: 4) {
                ForEach(entries) { entry in
                    Button { bar.pick(entry) } label: {
                        HStack(spacing: 8) {
                            icon(entry).accessibilityHidden(true)
                            Text(entry.name).lineLimit(1)
                        }
                        .padding(.horizontal, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .background(highlight(entry), in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityAddTraits(chosenID == entry.id ? .isSelected : [])
                }
            }
        case .horizontal:
            HStack(spacing: spacing.points) {
                ForEach(entries) { entry in
                    Button { bar.pick(entry) } label: {
                        icon(entry).accessibilityLabel(entry.name)
                    }
                    .buttonStyle(.plain)
                    .background(highlight(entry), in: RoundedRectangle(cornerRadius: 6).inset(by: -3))
                    .accessibilityAddTraits(chosenID == entry.id ? .isSelected : [])
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                        iconFrames[entry.id] = $0
                    }
                    .onContinuousHover { phase in
                        switch phase {
                        case .active: hoveredID = entry.id
                        case .ended:
                            if hoveredID == entry.id { hoveredID = nil }
                        }
                    }
                }
            }
        }
    }

    private var chosenID: String? {
        guard let selection, entries.indices.contains(selection) else { return nil }
        return entries[selection].id
    }

    private func highlight(_ entry: HiddenBarEntry) -> AnyShapeStyle {
        chosenID == entry.id ? AnyShapeStyle(.selection) : AnyShapeStyle(.clear)
    }

    private func icon(_ entry: HiddenBarEntry) -> some View {
        let image = switch entry {
        case let .app(app): Image(nsImage: app.icon)
        case .textInput: Image(systemName: "keyboard")
        }
        return image.resizable().scaledToFit().frame(width: 24, height: 24)
    }
}
