import MenuManCore
import SwiftUI

enum HiddenBarEntry: Identifiable, Equatable {
    case app(MenuBarApp)
    /// Opens `TextInputMenu`. Every bar ends with it.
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
            if style == .horizontal { rowLabel }
        }
        .padding(8)
    }

    private var rowLabel: some View {
        let namedID = hoveredID ?? chosenID
        // Reserve the widest name so the panel stays still as the pointer moves.
        return ZStack {
            ForEach(entries) { entry in
                Text(entry.name).opacity(namedID == entry.id ? 1 : 0)
            }
        }
        .font(.callout)
        .lineLimit(1)
        .onChange(of: selection) {
            if selection != nil { hoveredID = nil }
        }
        // The label names what was chosen last, by the pointer or by a key.
        .onChange(of: arrowPresses) { hoveredID = nil }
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
