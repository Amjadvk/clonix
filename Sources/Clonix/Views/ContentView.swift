import SwiftUI

/// One compact window that walks through: clones → pick app → configure → clones.
struct ContentView: View {
    @EnvironmentObject var model: CloneViewModel

    var body: some View {
        VStack(spacing: 0) {
            // Strip reserved for the traffic lights, so the header below can sit
            // on the normal 16pt margin like everything else.
            Color.clear.frame(height: 30)

            header
            Divider().overlay(Color.hairline)

            ZStack {
                switch model.route {
                case .clones:    ClonesListView()
                case .pickApp:   AppPickerView()
                case .configure: ConfigView()
                case .about:     AboutView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if model.route == .clones {
                Divider().overlay(Color.hairline)
                footer
            }
        }
        .background(Color.bg)
        .preferredColorScheme(.dark)
        .animation(.easeOut(duration: 0.16), value: model.route)
        .sheet(isPresented: $model.showLog) { ProgressLogView() }
        .onAppear { WindowSizer.fit(route: model.route, cloneCount: model.store.records.count) }
        .onChange(of: model.route) { _, r in
            WindowSizer.fit(route: r, cloneCount: model.store.records.count)
        }
        .onChange(of: model.store.records.count) { _, c in
            WindowSizer.fit(route: model.route, cloneCount: c)
        }
        .onPreferenceChange(ContentHeightKey.self) { h in
            guard model.route == .clones, h > 0 else { return }
            WindowSizer.fit(contentHeight: h)
        }
    }

    // MARK: - Header

    private var title: String {
        switch model.route {
        case .clones:    return "My Clones"
        case .pickApp:   return "Choose an app"
        case .configure: return model.isEditing ? "Edit clone" : "Configure"
        case .about:     return "About"
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            if model.route == .clones {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 20, height: 20)
            } else {
                Button { model.back() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.textMid)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.textHi)

            Spacer(minLength: 8)

            if model.route == .clones {
                Button { model.startNewClone() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus").font(.system(size: 10, weight: .bold))
                        Text("Clone an App")
                    }
                }
                .buttonStyle(SecondaryButtonStyle(tint: .accent, compact: true))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 6) {
            Text("Clonix")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.textMid)
            Text(appVersion)
                .font(.system(size: 11))
                .foregroundStyle(Color.textLo)
            Spacer()
            Button("About") { model.route = .about }
                .buttonStyle(QuietButtonStyle())
        }
        .padding(.horizontal, 16)
        .frame(height: 32)
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }
}

/// Keeps the window snug around whatever step is showing, without letting it get
/// so small that an empty list looks broken.
enum WindowSizer {
    static let width: CGFloat = 430
    static let minHeight: CGFloat = 470
    static let chrome: CGFloat = 30 + 44 + 1 + 33   // lights strip + header + divider + footer

    static func height(route: Route, cloneCount: Int) -> CGFloat? {
        switch route {
        case .clones:    return nil          // measured
        case .pickApp:   return 560
        case .configure: return 600
        case .about:     return 540
        }
    }

    static func fit(contentHeight: CGFloat) {
        apply(height: min(max(chrome + contentHeight, minHeight), 660))
    }

    static func fit(route: Route, cloneCount: Int) {
        guard let h = height(route: route, cloneCount: cloneCount) else { return }
        apply(height: h)
    }

    static func apply(height: CGFloat) {
        let target = NSSize(width: width, height: height)
        DispatchQueue.main.async {
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil })
            else { return }
            window.minSize = NSSize(width: 400, height: minHeight)
            window.maxSize = NSSize(width: 520, height: 900)
            guard abs(window.frame.size.height - target.height) > 2
                    || abs(window.frame.size.width - target.width) > 2 else { return }
            var frame = window.frame
            let top = frame.origin.y + frame.size.height
            frame.size = target
            frame.origin.y = top - target.height
            window.setFrame(frame, display: true, animate: true)
        }
    }
}

/// Reports a subview's laid-out height so the window can hug it.
struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

extension View {
    func measureContentHeight() -> some View {
        background(GeometryReader { geo in
            Color.clear.preference(key: ContentHeightKey.self, value: geo.size.height)
        })
    }
}
