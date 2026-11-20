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
                    Text(contacts.isEmpty ? "Contacts will appear here" : "No contact matches that search")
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
            Text(initials)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.accentText)
                .frame(width: 28, height: 28)
                .background(Palette.accent.opacity(0.15), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(contact.name)
                    .font(.headline)
                Text(contact.number.isEmpty ? "No phone number" : contact.number)
                    .font(.subheadline)
                    .foregroundStyle(contact.number.isEmpty ? .secondary : .secondary)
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

    /// The first letters of the name, for the circle.
    private var initials: String {
        let letters = contact.name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "#" : String(letters).uppercased()
    }
}
