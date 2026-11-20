import AppKit
import SwiftData
import SwiftUI

/// The contacts on the phone.
///
/// The list is searched as you type. A contact with a number can be called
/// from the Mac or copied; one without shows "No phone number".
struct ContactsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Contact.name) private var contacts: [Contact]
    @State private var search = ""

    var body: some View {
        VStack(spacing: 0) {
            searchField
            Divider()
            if matching.isEmpty {
                ContentUnavailableView {
                    Label("No contacts", systemImage: "person.crop.circle")
                } description: {
                    Text(emptyMessage)
                }
            } else {
                List(matching) { contact in
                    ContactRow(contact: contact)
                }
            }
        }
        .gridArea("page")
        .navigationTitle("Contacts")
        .toolbar {
            Button {
                model.requestContacts()
            } label: {
                Label("Reload Contacts", systemImage: "arrow.clockwise")
            }
            .help("Ask the phone for its contacts again")
        }
        .task {
            // The phone is asked for its contacts, so the page has something
            // to show.
            model.requestContacts()
        }
    }

    /// What the empty page says.
    ///
    /// The phone only sends its contacts when the user has let this Mac read
    /// them, so the page says where to say yes.
    private var emptyMessage: String {
        guard search.isEmpty else { return "No contact matches that search" }
        return "The phone sends its contacts when you let it. On the phone, open Settings, then Plugins, then Contacts, and allow this Mac to read them. On GrapheneOS, allow contact access there, or use Contact Scopes to share only the contacts you choose."
    }

    /// The search field at the top of the page.
    private var searchField: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search", text: $search)
                .textFieldStyle(.plain)
                .accessibilityLabel("Search contacts")
            if search.isEmpty == false {
                Button {
                    search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Clear the search")
            }
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.md)
    }

    /// The contacts that match the search.
    private var matching: [Contact] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.isEmpty == false else { return contacts }
        return contacts.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.number.localizedCaseInsensitiveContains(query)
        }
    }
}

/// One contact: the name, the number, and a way to take the number.
private struct ContactRow: View {
    @Environment(AppModel.self) private var model
    let contact: Contact

    var body: some View {
        HStack(spacing: Space.md) {
            avatar
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                // A contact without a name shows its number as the name,
                // so the number is not written twice.
                if contact.name.isEmpty == false || contact.number.isEmpty {
                    Text(contact.number.isEmpty ? "No phone number" : contact.number)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: Space.md)
            if contact.number.isEmpty == false {
                Button("Call") { model.call(contact.number) }
                    .help("Call this number on the Mac")
                Button("Copy") { model.copyNumber(contact.number) }
                    .help("Put the number on the clipboard")
            }
        }
        .padding(.vertical, Space.xs)
    }

    /// The name of the contact.
    ///
    /// A contact the phone knows only by its number shows the number, the
    /// way the phone's own list shows it.
    private var title: String {
        if contact.name.isEmpty == false { return contact.name }
        return contact.number.isEmpty ? "No name" : contact.number
    }

    /// The circle with the first letters of the name.
    @ViewBuilder
    private var avatar: some View {
        if contact.name.isEmpty {
            Image(systemName: "person.crop.circle")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
        } else {
            Text(initials)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.accentText)
                .frame(width: 28, height: 28)
                .background(Palette.accent.opacity(0.15), in: Circle())
                .accessibilityHidden(true)
        }
    }

    /// The first letters of the name, for the circle.
    private var initials: String {
        let letters = contact.name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "#" : String(letters).uppercased()
    }
}
