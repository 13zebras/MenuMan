import MenuManCore
import SwiftUI

enum HiddenBarEntry: Identifiable, Equatable {
    case app(MenuBarApp)
    /// Opens `TextInputMenu`.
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

    var body: some View {
        VStack(alignment: .leading) {
            if let message { Text(message).foregroundStyle(.secondary) }
            if entries.isEmpty {
                Text("No hidden apps").foregroundStyle(.secondary).padding(4)
            } else {
                let axis: Axis.Set = style == .vertical ? .vertical : .horizontal
                ViewThatFits(in: axis) {
                    items
                    ScrollViewReader { proxy in
                        ScrollView(axis) { items }
                            // Let the highlight extend past the icons, but keep list rows below the message.
                            .scrollClipDisabled(style == .horizontal)
                            // A long bar shows only a part, and the keyboard can choose an entry outside it.
                            .onChange(of: selection, initial: true) {
                                if let selection, entries.indices.contains(selection) {
                                    proxy.scrollTo(entries[selection].id)
                                }
                            }
                    }
                }
            }
        }
        .padding(8)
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
                    .accessibilityAddTraits(isChosen(entry) ? .isSelected : [])
                }
            }
        case .horizontal:
            HStack(spacing: spacing.points) {
                ForEach(entries) { entry in
                    Button { bar.pick(entry) } label: {
                        icon(entry).accessibilityLabel(entry.name).help(entry.name)
                    }
                    .buttonStyle(.plain)
                    .background(highlight(entry), in: RoundedRectangle(cornerRadius: 6).inset(by: -3))
                    .accessibilityAddTraits(isChosen(entry) ? .isSelected : [])
                }
            }
        }
    }

    private func isChosen(_ entry: HiddenBarEntry) -> Bool {
        selection.map { entries.indices.contains($0) && entries[$0].id == entry.id } ?? false
    }

    private func highlight(_ entry: HiddenBarEntry) -> AnyShapeStyle {
        isChosen(entry) ? AnyShapeStyle(.selection) : AnyShapeStyle(.clear)
    }

    private func icon(_ entry: HiddenBarEntry) -> some View {
        let image = switch entry {
        case let .app(app): Image(nsImage: app.icon)
        case .textInput: Image(systemName: "keyboard")
        }
        return image.resizable().scaledToFit().frame(width: 24, height: 24)
    }
}
