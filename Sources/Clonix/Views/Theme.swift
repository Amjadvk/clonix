import SwiftUI
import AppKit

// MARK: - Palette
//
// Quiet dark UI in the Raycast idiom: muted greys, hairline separation, small
// radii, and accent used sparingly. Depth comes from very slight value shifts,
// not borders, shadows, or colour.

extension Color {
    static let bg         = Color(red: 0.106, green: 0.106, blue: 0.114)  // window
    static let bgElevated = Color(red: 0.137, green: 0.137, blue: 0.149)  // panels
    static let bgField    = Color(red: 0.165, green: 0.165, blue: 0.180)  // inputs

    static let hairline   = Color.white.opacity(0.075)
    static let rowHover   = Color.white.opacity(0.045)
    static let rowActive  = Color.white.opacity(0.085)

    static let accent     = Color(red: 0.64, green: 0.89, blue: 0.22)     // lime, restrained

    static let textHi     = Color(red: 0.93, green: 0.93, blue: 0.94)
    static let textMid    = Color(red: 0.60, green: 0.60, blue: 0.63)
    static let textLo     = Color(red: 0.42, green: 0.42, blue: 0.45)

    static let statusOK   = Color(red: 0.40, green: 0.80, blue: 0.47)
    static let statusWarn = Color(red: 0.90, green: 0.70, blue: 0.28)
    static let statusBad  = Color(red: 0.90, green: 0.42, blue: 0.40)
}

// MARK: - Metrics

enum UI {
    static let radius: CGFloat = 8
    static let rowRadius: CGFloat = 6
}

// MARK: - Building blocks

/// Screen title. Small and plain — the layout carries the hierarchy, not the type.
struct ScreenTitle: View {
    let text: String
    var trailing: String?

    var body: some View {
        HStack(spacing: 8) {
            Text(text)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.textHi)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.textLo)
            }
            Spacer(minLength: 0)
        }
    }
}

/// Small muted group label.
struct FieldLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Color.textMid)
    }
}

/// Hairline divider.
struct Hairline: View {
    var body: some View {
        Rectangle().fill(Color.hairline).frame(height: 1)
    }
}

/// Panel: subtle elevated fill with a hairline edge.
extension View {
    func panel(radius: CGFloat = UI.radius) -> some View {
        self
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.bgElevated))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.hairline, lineWidth: 1))
    }
}

// MARK: - Buttons

/// Primary action: filled accent, small radius, no shadow.
struct PrimaryButtonStyle: ButtonStyle {
    var height: CGFloat = 32

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(Color.black.opacity(0.85))
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: UI.rowRadius, style: .continuous)
                .fill(Color.accent.opacity(configuration.isPressed ? 0.78 : 1)))
    }
}

/// Secondary action: quiet fill, hairline edge.
struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color = .textHi
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11.5 : 12, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, compact ? 9 : 12)
            .padding(.vertical, compact ? 4 : 6)
            .background(RoundedRectangle(cornerRadius: UI.rowRadius, style: .continuous)
                .fill(Color.white.opacity(configuration.isPressed ? 0.12 : 0.06)))
            .overlay(RoundedRectangle(cornerRadius: UI.rowRadius, style: .continuous)
                .strokeBorder(Color.hairline, lineWidth: 1))
    }
}

/// Borderless text button for inline actions.
struct QuietButtonStyle: ButtonStyle {
    var tint: Color = .textMid
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(configuration.isPressed ? Color.textHi : tint)
    }
}

// MARK: - Controls

/// Compact segmented control with a soft moving selection.
struct QuietSegmented<T: Hashable & Identifiable>: View {
    let options: [T]
    let title: (T) -> String
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let on = option == selection
                Text(title(option))
                    .font(.system(size: 11.5, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? Color.textHi : Color.textMid)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(on ? Color.white.opacity(0.10) : Color.clear)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { selection = option }
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(Color.black.opacity(0.22)))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .strokeBorder(Color.hairline, lineWidth: 1))
    }
}

/// Checkbox with a small accent fill.
struct QuietToggle: View {
    @Binding var isOn: Bool
    let label: String

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(isOn ? Color.accent : Color.white.opacity(0.07))
                .frame(width: 15, height: 15)
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(isOn ? Color.clear : Color.hairline, lineWidth: 1))
                .overlay(
                    Image(systemName: "checkmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.black.opacity(0.85))
                        .opacity(isOn ? 1 : 0)
                )
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(Color.textHi)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { isOn.toggle() }
    }
}

/// Radio row.
struct QuietRadio: View {
    let title: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .strokeBorder(on ? Color.accent : Color.white.opacity(0.22),
                              lineWidth: on ? 4 : 1)
                .frame(width: 13, height: 13)
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(Color.textHi)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
    }
}

/// Text field with a quiet fill and focus ring.
struct QuietField: View {
    let placeholder: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(Color.textHi)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: UI.rowRadius, style: .continuous)
                .fill(Color.bgField))
            .overlay(RoundedRectangle(cornerRadius: UI.rowRadius, style: .continuous)
                .strokeBorder(focused ? Color.accent.opacity(0.55) : Color.hairline, lineWidth: 1))
            .focused($focused)
    }
}

/// Small status dot + label.
struct StatusDot: View {
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.textHi)
        }
    }
}

/// Subtle inline tag.
struct Tag: View {
    let text: String
    var tint: Color = .textMid

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(tint.opacity(0.13)))
    }
}
