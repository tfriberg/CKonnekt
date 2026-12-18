import SwiftUI

/// The Settings panel's card language.
///
/// It is the Dashboard's language: a heading, a card with room inside it,
/// and rows whose names sit in the lighter color so the values stand out.
///
/// A grouped Form cannot do this. It draws the name and the value in the
/// same ink, and it packs the rows tight against each other, so a panel
/// reads as a wall of text instead of a list of things.
///
/// The panels are cards, not rows in a list, because a Settings window is
/// read and not scanned: the person is looking for one thing, and the
/// card that holds it should be the one that stands out.
struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            content
        }
        .padding(Space.margin)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One group of settings: a heading, a card, and a line under the card
/// that says what the group means.
struct SettingsSection<Content: View>: View {
    let title: String
    var footer: String?
    @ViewBuilder var content: Content

    init(_ title: String, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(title)
                .font(.headline)
            VStack(alignment: .leading, spacing: Space.md) {
                content
            }
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: Radius.card))
            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The measurements of a settings card.
enum SettingsLayout {
    /// The width of the name column. Every row in a card uses it, so the
    /// values line up under each other and the eye can run down the column.
    static let nameWidth: CGFloat = 176
}

/// One row in a settings card: the name on the left in the lighter color,
/// the value or the control beside it.
struct SettingsRow<Value: View>: View {
    let name: String
    @ViewBuilder var value: Value

    init(_ name: String, @ViewBuilder value: () -> Value) {
        self.name = name
        self.value = value()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.md) {
            Text(name)
                .foregroundStyle(.secondary)
                .frame(width: SettingsLayout.nameWidth, alignment: .leading)
            value
        }
    }
}

/// A switch at the trailing edge of a settings row.
///
/// The name of the setting is the row's own name, so the switch carries
/// no label of its own. It keeps the name for the screen reader.
///
/// The switch is small. A row in a card is a line of text, and a full-size
/// switch is taller than the line it sits on, so the row grows and the
/// values stop lining up. A small switch is the size of the text beside it.
struct SettingsSwitch: View {
    let name: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityLabel(name)
        }
        .frame(maxWidth: .infinity)
    }
}
