import MenuManCore
import SwiftUI

struct HiddenBarView: View, Equatable {
    let entries: [MenuBarApp]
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
                            // The highlight of an icon is larger than the icon, and would be cut off.
                            .scrollClipDisabled()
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
        // The bar reads the keys itself, and shows its own highlight. A focus ring would mark another entry.
        .focusEffectDisabled()
    }

    @ViewBuilder private var items: some View {
        switch style {
        case .vertical:
            VStack(alignment: .leading, spacing: 4) {
                ForEach(entries) { app in
                    Button { bar.pick(app) } label: {
                        HStack(spacing: 8) {
                            icon(app).accessibilityHidden(true)
                            Text(app.name).lineLimit(1)
                        }
                        .padding(.horizontal, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .background(highlight(app), in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityAddTraits(isChosen(app) ? .isSelected : [])
                }
            }
        case .horizontal:
            HStack(spacing: spacing.points) {
                ForEach(entries) { app in
                    Button { bar.pick(app) } label: {
                        icon(app).accessibilityLabel(app.name).help(app.name)
                    }
                    .buttonStyle(.plain)
                    .background(highlight(app), in: RoundedRectangle(cornerRadius: 6).inset(by: -3))
                    .accessibilityAddTraits(isChosen(app) ? .isSelected : [])
                }
            }
        }
    }

    private func isChosen(_ app: MenuBarApp) -> Bool {
        selection.map { entries.indices.contains($0) && entries[$0].id == app.id } ?? false
    }

    private func highlight(_ app: MenuBarApp) -> AnyShapeStyle {
        isChosen(app) ? AnyShapeStyle(.selection) : AnyShapeStyle(.clear)
    }

    private func icon(_ app: MenuBarApp) -> some View {
        Image(nsImage: app.icon).resizable().frame(width: 24, height: 24)
    }
}
