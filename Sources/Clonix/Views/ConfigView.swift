import SwiftUI

/// Step 2: name, icon colour, location — then save back to the clones list.
struct ConfigView: View {
    @EnvironmentObject var model: CloneViewModel

    private var blocked: Bool { model.compatibility?.isBlocked ?? false }
    private var nameEmpty: Bool {
        model.config.displayName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let app = model.selectedApp { header(app) }
                    if let compat = model.compatibility { CompatibilityNote(compat: compat) }

                    if model.editingWhileRunning {
                        Text("This clone is open. Icon changes apply now; to change its name or location, quit it first.")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.textLo)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    field("Name") {
                        QuietField(placeholder: "Clone name", text: $model.config.displayName)
                            .disabled(model.editingWhileRunning)
                            .opacity(model.editingWhileRunning ? 0.5 : 1)
                    }

                    field("Icon") { IconEditorView() }

                    field("Location") {
                        VStack(alignment: .leading, spacing: 6) {
                            QuietRadio(title: "Clonix folder", on: !model.useCustomDirectory) {
                                model.useCustomDirectory = false
                            }
                            QuietRadio(title: "Custom folder", on: model.useCustomDirectory) {
                                model.chooseCustomDirectory()
                            }
                            Text(model.useCustomDirectory
                                 ? model.config.destinationDirectory.path
                                 : "~/Applications/Clonix")
                                .font(.system(size: 10))
                                .foregroundStyle(Color.textLo)
                                .lineLimit(1).truncationMode(.middle)
                                .padding(.leading, 21)
                        }
                        .disabled(model.editingWhileRunning)
                        .opacity(model.editingWhileRunning ? 0.5 : 1)
                    }

                    field("Options") {
                        VStack(alignment: .leading, spacing: 8) {
                            QuietToggle(isOn: $model.config.addToDock, label: "Add to Dock")
                            QuietToggle(isOn: $model.config.launchAfterCreate, label: "Open after saving")
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 14)
            }

            Divider().overlay(Color.hairline)

            HStack(spacing: 10) {
                if blocked {
                    Text("This app can’t be cloned.")
                        .font(.system(size: 10.5)).foregroundStyle(Color.statusBad)
                }
                Spacer(minLength: 0)
                Button { model.save() } label: {
                    Text(model.isEditing ? "Save Changes" : "Create Clone")
                }
                .buttonStyle(PrimaryButtonStyle(height: 30))
                .frame(width: 140)
                .disabled(blocked || model.isCloning || nameEmpty)
                .opacity(blocked || model.isCloning || nameEmpty ? 0.4 : 1)
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
        }
    }

    private func header(_ app: InstalledApp) -> some View {
        HStack(spacing: 10) {
            if let icon = app.icon {
                Image(nsImage: icon).resizable().frame(width: 30, height: 30)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.textHi)
                Text(model.config.proposedBundleID)
                    .font(.system(size: 10)).foregroundStyle(Color.textLo)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(text: title)
            content()
        }
    }
}

private struct CompatibilityNote: View {
    let compat: Compatibility
    @State private var expanded = false

    private var color: Color {
        switch compat.level {
        case .green: return .statusOK
        case .yellow: return .statusWarn
        case .red: return .statusBad
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                StatusDot(color: color, text: compat.headline)
                Spacer(minLength: 0)
                Button(expanded ? "Hide" : "Details") {
                    withAnimation(.easeOut(duration: 0.14)) { expanded.toggle() }
                }
                .buttonStyle(QuietButtonStyle())
            }
            if expanded {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(compat.reasons, id: \.self) { reason in
                        Text(reason)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.textMid)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }
}
