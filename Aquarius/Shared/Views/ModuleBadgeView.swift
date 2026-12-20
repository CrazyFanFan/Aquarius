import SwiftUI

struct ModuleBadgeView: View {
    enum Role { case count, version }

    @Environment(\.colorScheme) private var colorScheme
    let value: String
    let role: Role

    var body: some View {
        Text(value)
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(foregroundColor)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background((role == .count ? Color.blue : Color.teal).opacity(0.1), in: Capsule())
    }

    private var foregroundColor: Color {
        switch (role, colorScheme) {
        case (.count, .light): Color(red: 0.22, green: 0.39, blue: 0.65)
        case (.count, _): Color(red: 0.52, green: 0.69, blue: 0.91)
        case (.version, .light): Color(red: 0.14, green: 0.43, blue: 0.46)
        case (.version, _): Color(red: 0.48, green: 0.77, blue: 0.8)
        }
    }
}

struct VersionBadgeView: View {
    let version: String?

    var body: some View {
        if let version, !version.isEmpty {
            ModuleBadgeView(
                value: version.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: "()"))),
                role: .version
            )
            .help(version)
        }
    }
}
