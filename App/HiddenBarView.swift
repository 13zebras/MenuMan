import MenuManCore
import SwiftUI

struct HiddenBarView: View, Equatable {
    let entries: [MenuBarApp]
    let style: HiddenBarStyle
    let spacing: HiddenBarSpacing
    let message: String?
    let bar: HiddenBar

    var body: some View {
        VStack(alignment: .leading) {
            if let message { Text(message).foregroundStyle(.secondary) }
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
                    Button { bar.pick(app) } label: {
                        HStack(spacing: 8) {
                            icon(app).accessibilityHidden(true)
                            Text(app.name).lineLimit(1)
                        }
                        .padding(.horizontal, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        case .horizontal:
            HStack(spacing: spacing.points) {
                ForEach(entries) { app in
                    Button { bar.pick(app) } label: {
                        icon(app).accessibilityLabel(app.name).help(app.name)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func icon(_ app: MenuBarApp) -> some View {
        Image(nsImage: app.icon).resizable().frame(width: 24, height: 24)
    }
}
