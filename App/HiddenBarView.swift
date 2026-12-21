import MenuManCore
import SwiftUI

struct HiddenBarView: View, Equatable {
    let entries: [MenuBarApp]
    let style: HiddenBarStyle
    let spacing: HiddenBarSpacing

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
                    .accessibilityElement(children: .combine)
                }
            }
        case .horizontal:
            HStack(spacing: spacing.points) {
                ForEach(entries) { app in
                    icon(app).accessibilityLabel(app.name).help(app.name)
                }
            }
        }
    }

    private func icon(_ app: MenuBarApp) -> some View {
        Image(nsImage: app.icon).resizable().frame(width: 24, height: 24)
    }
}
