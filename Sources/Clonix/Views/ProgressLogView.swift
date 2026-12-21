import SwiftUI

struct ProgressLogView: View {
    @EnvironmentObject var model: CloneViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                if model.isCloning {
                    ProgressView().controlSize(.small).scaleEffect(0.65)
                } else {
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                }
                Text(statusText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.textHi)
                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: 46)

            Hairline()

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(model.logLines.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(color(for: line))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .id(idx)
                        }
                    }
                    .padding(16)
                }
                .onChange(of: model.logLines.count) { _, count in
                    withAnimation { proxy.scrollTo(count - 1, anchor: .bottom) }
                }
            }

            Hairline()

            HStack {
                Spacer()
                Button(model.finished ? "Done" : "Close") {
                        if model.finished { model.finishAndReturnToList() } else { model.showLog = false }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .frame(width: 96)
                    .disabled(model.isCloning)
                    .opacity(model.isCloning ? 0.4 : 1)
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
        }
        .frame(width: 420, height: 340)
        .background(Color.bg)
        .preferredColorScheme(.dark)
    }

    private func color(for line: String) -> Color {
        if line.hasPrefix("⚠️") { return .statusWarn }
        if line.hasPrefix("❌") { return .statusBad }
        if line.hasPrefix("✅") { return .accent }
        return .textMid
    }

    private var statusColor: Color {
        if model.lastError != nil { return .statusBad }
        if model.finished { return .accent }
        return .textLo
    }

    private var statusText: String {
        if model.isCloning { return "Creating clone…" }
        if model.lastError != nil { return "Clone failed" }
        if model.finished { return "Clone created" }
        return "Progress"
    }
}
