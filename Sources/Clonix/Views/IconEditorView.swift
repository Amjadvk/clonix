import SwiftUI

struct IconEditorView: View {
    @EnvironmentObject var model: CloneViewModel
    @State private var preview: NSImage?

    private let presets: [Color] = [
        Color(red: 0.64, green: 0.89, blue: 0.22),
        Color(red: 0.24, green: 0.80, blue: 0.55),
        Color(red: 0.25, green: 0.68, blue: 0.92),
        Color(red: 0.40, green: 0.45, blue: 0.94),
        Color(red: 0.63, green: 0.40, blue: 0.93),
        Color(red: 0.91, green: 0.38, blue: 0.65),
        Color(red: 0.90, green: 0.36, blue: 0.34),
        Color(red: 0.93, green: 0.61, blue: 0.24),
    ]

    /// Colours that suit an icon's white artwork: neutrals, plus deep tones
    /// that read well on gold.
    private let markPresets: [Color] = [
        Color(red: 1.00, green: 1.00, blue: 1.00),   // white
        Color(red: 1.00, green: 0.97, blue: 0.91),   // ivory
        Color(red: 0.16, green: 0.10, blue: 0.03),   // espresso
        Color(red: 0.08, green: 0.07, blue: 0.06),   // onyx
        Color(red: 0.36, green: 0.05, blue: 0.10),   // garnet
        Color(red: 0.05, green: 0.14, blue: 0.30),   // navy
    ]

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            preview_

            VStack(alignment: .leading, spacing: 9) {
                QuietSegmented(options: TintMode.allCases,
                               title: { $0.title },
                               selection: $model.config.tintMode)

                switch model.config.tintMode {
                case .hue, .monochrome, .overlay:
                    swatches(presets, selection: $model.config.tintColor)
                case .metal:
                    metalSwatches(selection: $model.config.metal)
                case .none:
                    caption("Keeps the original colours.")
                }

                HStack(spacing: 8) {
                    Text("White parts")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.textMid)
                    QuietSegmented(options: MarkStyle.allCases,
                                   title: { $0.title },
                                   selection: $model.config.markStyle)
                }
                switch model.config.markStyle {
                case .color: swatches(markPresets, selection: $model.config.markColor)
                case .metal: metalSwatches(selection: $model.config.markMetal)
                case .keep: EmptyView()
                }
            }
            Spacer(minLength: 0)
        }
        .onChange(of: model.config.tintMode) { _, _ in regenerate() }
        .onChange(of: model.config.tintColor) { _, _ in regenerate() }
        .onChange(of: model.config.markStyle) { _, _ in regenerate() }
        .onChange(of: model.config.markColor) { _, _ in regenerate() }
        .onChange(of: model.config.metal) { _, _ in regenerate() }
        .onChange(of: model.config.markMetal) { _, _ in regenerate() }
        .onChange(of: model.selectedApp) { _, _ in regenerate() }
        .onAppear { regenerate() }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Color.textLo)
    }

    private func swatches(_ colors: [Color], selection: Binding<Color>) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(colors.enumerated()), id: \.offset) { _, c in
                let on = matches(selection.wrappedValue, c)
                Circle()
                    .fill(c)
                    .frame(width: 15, height: 15)
                    .overlay(Circle().strokeBorder(Color.hairline, lineWidth: 1))
                    .overlay(Circle().strokeBorder(Color.textHi, lineWidth: on ? 2 : 0))
                    .contentShape(Circle())
                    .onTapGesture { selection.wrappedValue = c }
            }
            ColorPicker("", selection: selection, supportsOpacity: false)
                .labelsHidden()
                .frame(width: 28)
        }
    }

    /// One gradient chip per metal, with the selected metal's name beside them.
    private func metalSwatches(selection: Binding<Metal>) -> some View {
        HStack(spacing: 6) {
            ForEach(Metal.allCases) { m in
                let on = selection.wrappedValue == m
                Circle()
                    .fill(LinearGradient(stops: m.stops.map {
                        .init(color: Color(red: Double(($0.1 >> 16) & 255) / 255,
                                           green: Double(($0.1 >> 8) & 255) / 255,
                                           blue: Double($0.1 & 255) / 255),
                              location: $0.0)
                    }, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 15, height: 15)
                    .overlay(Circle().strokeBorder(Color.hairline, lineWidth: 1))
                    .overlay(Circle().strokeBorder(Color.textHi, lineWidth: on ? 2 : 0))
                    .contentShape(Circle())
                    .help(m.rawValue)
                    .onTapGesture { selection.wrappedValue = m }
            }
            Text(selection.wrappedValue.rawValue)
                .font(.system(size: 11))
                .foregroundStyle(Color.textLo)
        }
    }

    private var preview_: some View {
        ZStack {
            RoundedRectangle(cornerRadius: UI.rowRadius, style: .continuous)
                .fill(Color.bgField)
            if let preview {
                Image(nsImage: preview).resizable().frame(width: 44, height: 44)
            } else if let icon = model.selectedApp?.icon {
                Image(nsImage: icon).resizable().frame(width: 44, height: 44)
            }
        }
        .frame(width: 68, height: 68)
        .overlay(RoundedRectangle(cornerRadius: UI.rowRadius, style: .continuous)
            .strokeBorder(Color.hairline, lineWidth: 1))
    }

    private func matches(_ a: Color, _ b: Color) -> Bool {
        guard let a = NSColor(a).usingColorSpace(.sRGB),
              let b = NSColor(b).usingColorSpace(.sRGB) else { return false }
        return abs(a.redComponent - b.redComponent) < 0.04
            && abs(a.greenComponent - b.greenComponent) < 0.04
            && abs(a.blueComponent - b.blueComponent) < 0.04
    }

    private func regenerate() {
        guard let app = model.selectedApp else { preview = nil; return }
        let appURL = app.bundleURL
        let style = model.config.iconStyle
        Task.detached(priority: .userInitiated) {
            let img = IconProcessor.preview(for: appURL, style: style)
            await MainActor.run { self.preview = img }
        }
    }
}
