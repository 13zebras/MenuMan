import MenuManCore
import SwiftUI

struct HiddenBarView: View, Equatable {
    let entries: [MenuBarApp]
    let style: HiddenBarStyle
    let spacing: HiddenBarSpacing
    /// The entry that the keyboard has chosen.
    var selection: Int?

    var body: some View {
        Group {
            if entries.isEmpty {
                Text("No hidden apps").foregroundStyle(.secondary).padding(4)
            } else {
                let axis: Axis.Set = style == .vertical ? .vertical : .horizontal
                ViewThatFits(in: axis) {
                    items
                    ScrollView(axis) { items }
                }
            }
        }
        .padding(8)
    }

    @ViewBuilder private var items: some View {
        switch style {
        case .vertical:
            VStack(alignment: .leading, spacing: 4) {
                ForEach(entries) { app in
                    HStack(spacing: 8) {
                        icon(app).accessibilityHidden(true)
                        Text(app.name).lineLimit(1)
                    }
                    .padding(.horizontal, 4)
                    .background(highlight(app), in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isChosen(app) ? .isSelected : [])
                }
            }
        case .horizontal:
            HStack(spacing: spacing.points) {
                ForEach(entries) { app in
                    icon(app).accessibilityLabel(app.name).help(app.name)
                        .background(highlight(app), in: RoundedRectangle(cornerRadius: 6).inset(by: -3))
                        .accessibilityAddTraits(isChosen(app) ? .isSelected : [])
                }
            }
        }
    }

    // shortcut: a chosen entry outside the visible part of a long bar isn't scrolled into view. Add a
    // `ScrollViewReader` when a user hides more apps than fit on the screen.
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
