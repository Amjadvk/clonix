import SwiftUI

/// Step 1: choose which installed app to clone.
struct AppPickerView: View {
    @EnvironmentObject var model: CloneViewModel
    @State private var hovered: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11)).foregroundStyle(Color.textLo)
                TextField("Search apps", text: $model.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.textHi)
                if model.isScanning { ProgressView().controlSize(.small).scaleEffect(0.55) }
            }
            .padding(.horizontal, 12)
            .frame(height: 36)

            Divider().overlay(Color.hairline)

            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(model.filteredApps) { app in
                        row(app)
                            .onHover { inside in
                                hovered = inside ? app.id : (hovered == app.id ? nil : hovered)
                            }
                            .onTapGesture { model.choose(app) }
                    }
                }
                .padding(8)
            }

            Divider().overlay(Color.hairline)

            HStack {
                Text("\(model.filteredApps.count) apps")
                    .font(.system(size: 10.5)).foregroundStyle(Color.textLo)
                Spacer()
                Button("Choose manually…") { model.chooseSourceApp() }
                    .buttonStyle(QuietButtonStyle())
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
        }
    }

    private func row(_ app: InstalledApp) -> some View {
        HStack(spacing: 9) {
            if let icon = app.icon {
                Image(nsImage: icon).resizable().frame(width: 22, height: 22)
            } else {
                Image(systemName: "app.dashed").frame(width: 22, height: 22)
            }
            Text(app.name)
                .font(.system(size: 12.5))
                .foregroundStyle(Color.textHi)
                .lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(hovered == app.id ? Color.textMid : Color.clear)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: UI.rowRadius, style: .continuous)
            .fill(hovered == app.id ? Color.rowHover : Color.clear))
        .contentShape(Rectangle())
    }
}
