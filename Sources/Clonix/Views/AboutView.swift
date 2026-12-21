import SwiftUI
import AppKit

struct AboutView: View {
    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }
    private let linkedInURL = URL(string: "https://www.linkedin.com/in/amjadvk")!

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Clonix")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.textHi)
                        Text("Version \(appVersion)")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.textLo)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.bottom, 12)

                Text("Clone any Mac app into an independent, renamed instance, with its own icon, data, and Dock or Launchpad entry.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.textMid)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 440, alignment: .leading)
                    .padding(.bottom, 22)

                Hairline().padding(.bottom, 20)

                FieldLabel(text: "Created by")
                    .padding(.bottom, 9)

                Text("Amjad")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.textHi)
                Text("Product Designer based in Kochi, India.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.textMid)
                    .padding(.bottom, 9)

                Text("I design thoughtful, user focused digital products, sweating the small interaction details that make software feel effortless. Clonix started as a personal itch: running clean, separate instances of the apps I use every day. I care about clarity, craft, and tools that get out of your way.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.textMid)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 440, alignment: .leading)
                    .padding(.bottom, 16)

                Button {
                    NSWorkspace.shared.open(linkedInURL)
                } label: {
                    HStack(spacing: 6) {
                        Text("Connect on LinkedIn")
                        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
                .padding(.bottom, 26)

                Hairline().padding(.bottom, 10)

                Text("Made with care in Kochi, India")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.textLo)
            }
            .padding(.horizontal, 20)
            .padding(.top, 38)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.bg)
    }
}
