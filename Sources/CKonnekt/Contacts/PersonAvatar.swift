import SwiftUI

/// The circle with the first letters of a name.
///
/// A contact without a name shows a person, the way the phone's own list
/// shows it.
struct PersonAvatar: View {
    let name: String
    var size: CGFloat = 28

    var body: some View {
        if name.isEmpty {
            Image(systemName: "person.crop.circle")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            Text(initials)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.accentText)
                .frame(width: size, height: size)
                .background(Palette.accent.opacity(0.15), in: Circle())
                .accessibilityHidden(true)
        }
    }

    /// The first letters of the name.
    private var initials: String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "#" : String(letters).uppercased()
    }
}
