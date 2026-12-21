import SwiftUI

/// Default screen: the clones you already made.
struct ClonesListView: View {
    @EnvironmentObject var model: CloneViewModel
    @State private var pendingDelete: CloneRecord?

    var body: some View {
        Group {
            if model.store.records.isEmpty {
                empty
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(model.store.records) { record in
                            CloneRow(record: record,
                                     needsRebuild: model.needsRebuild(record),
                                     updateAvailable: model.updateAvailable(record),
                                     update: { model.updateClone(record) },
                                     launch: { model.launch(record) },
                                     reveal: { model.reveal(record) },
                                     rebuild: { model.beginRebuild(record) },
                                     delete: { pendingDelete = record })
                        }
                    }
                    .padding(10)
                    .measureContentHeight()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .alert("Delete “\(pendingDelete?.displayName ?? "")”?",
               isPresented: Binding(get: { pendingDelete != nil },
                                    set: { if !$0 { pendingDelete = nil } })) {
            Button("Cancel", role: .cancel) { pendingDelete = nil }
            Button("Delete", role: .destructive) {
                if let r = pendingDelete { model.delete(r, removeData: true) }
                pendingDelete = nil
            }
        } message: {
            Text("Removes the cloned app and its data. The original app is not affected.")
        }
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.on.square.dashed")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Color.textLo)
            Text("No clones yet")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.textMid)
            Button("Create your first clone") { model.startNewClone() }
                .buttonStyle(PrimaryButtonStyle())
                .frame(width: 180)
        }
        .frame(maxWidth: .infinity, minHeight: 150)
        .measureContentHeight()
    }
}

private struct CloneRow: View {
    let record: CloneRecord
    let needsRebuild: Bool
    let updateAvailable: Bool
    let update: () -> Void
    let launch: () -> Void
    let reveal: () -> Void
    let rebuild: () -> Void
    let delete: () -> Void
    @State private var hovered = false

    private var icon: NSImage? {
        record.stillExists ? NSWorkspace.shared.icon(forFile: record.clonePath) : nil
    }

    var body: some View {
        HStack(spacing: 10) {
            if let icon {
                Image(nsImage: icon).resizable().frame(width: 28, height: 28)
            } else {
                Image(systemName: "questionmark.app.dashed")
                    .font(.system(size: 15)).frame(width: 28, height: 28)
                    .foregroundStyle(Color.textLo)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(record.displayName)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.textHi)
                        .lineLimit(1)
                    if !record.stillExists { Tag(text: "missing", tint: .statusBad) }
                    if needsRebuild { Tag(text: "needs rebuild", tint: .statusWarn) }
                    else if updateAvailable { Tag(text: "update available", tint: .accent) }
                }
                Text(record.sourceName)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.textLo)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)

            HStack(spacing: 5) {
                // Stays put whether or not the row is hovered, so it never
                // trades places with the hover actions.
                if updateAvailable && !needsRebuild {
                    Button("Update", action: update)
                        .buttonStyle(SecondaryButtonStyle(tint: .accent, compact: true))
                        .help("The original app was updated. This brings the clone up to the same version — if it’s open, it quits and reopens.")
                }
                if needsRebuild {
                    Button("Rebuild", action: rebuild)
                        .buttonStyle(SecondaryButtonStyle(tint: .statusWarn, compact: true))
                        .help("This clone was made by an older version of Clonix. Rebuilding recreates it with the current engine and keeps its data.")
                }
                if hovered {
                    Button("Open", action: launch)
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                        .disabled(!record.stillExists)
                    Menu {
                        Button("Reveal in Finder", action: reveal)
                        Button("Edit…", action: rebuild)
                        Divider()
                        Button("Delete…", role: .destructive, action: delete)
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 11, weight: .semibold))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: 20)
                    .foregroundStyle(Color.textMid)
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: UI.rowRadius, style: .continuous)
            .fill(hovered ? Color.rowHover : Color.clear))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }
}
