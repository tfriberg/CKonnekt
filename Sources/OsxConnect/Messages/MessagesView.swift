import OsxConnectKit
import SwiftData
import SwiftUI

/// The conversations the phone has, and the one the user is reading.
///
/// The list is on the left and the conversation on the right, the way Mail
/// and Messages lay out a Mac window. A text sent here shows at once, with a
/// sending state, and turns into a sent bubble when the phone echoes it.
struct MessagesView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \MessageThread.lastMessageDate, order: .reverse) private var threads: [MessageThread]
    @State private var selectedThreadId: String?

    var body: some View {
        @Bindable var model = model
        return HSplitView {
            threadList
                .frame(minWidth: 240, idealWidth: 288, maxWidth: 400)
            conversation
                .frame(minWidth: 360, maxWidth: .infinity)
        }
        .gridArea("page")
        .navigationTitle("Messages")
        .toolbar {
            Button {
                model.isComposePresented = true
            } label: {
                Label("New Message", systemImage: "square.and.pencil")
            }
            .help("Start a new conversation")
        }
        .sheet(isPresented: $model.isComposePresented) {
            ComposeSheet { address, text in
                model.sendText(text, to: model.conversation(with: address))
                selectedThreadId = address
                model.isComposePresented = false
            } onCancel: {
                model.isComposePresented = false
            }
        }
        .task {
            model.requestConversations()
            selectFirstThreadIfNeeded()
        }
        .onChange(of: threads.map(\.threadId)) { _, ids in
            if let selectedThreadId, ids.contains(selectedThreadId) { return }
            self.selectedThreadId = ids.first
            openSelection()
        }
    }

    /// The list of conversations, newest first.
    private var threadList: some View {
        Group {
            if threads.isEmpty {
                ContentUnavailableView {
                    Label("No conversations", systemImage: "bubble.left.and.bubble.right")
                } description: {
                    Text("Messages will appear here when received")
                }
            } else {
                List(threads, selection: $selectedThreadId) { thread in
                    ThreadRow(thread: thread)
                        .tag(thread.threadId)
                }
                .listStyle(.sidebar)
            }
        }
        .onChange(of: selectedThreadId) { _, _ in openSelection() }
    }

    /// The conversation the user has open.
    @ViewBuilder
    private var conversation: some View {
        if let thread = threads.first(where: { $0.threadId == selectedThreadId }) {
            ConversationView(thread: thread)
        } else {
            ContentUnavailableView {
                Label("No conversation selected", systemImage: "bubble.left.and.text.bubble.right")
            } description: {
                Text("Choose a conversation to read it")
            }
        }
    }

    private func selectFirstThreadIfNeeded() {
        guard selectedThreadId == nil else { return }
        selectedThreadId = threads.first?.threadId
        openSelection()
    }

    /// Tells the app which thread is open, so a new message there is not
    /// counted as unread.
    private func openSelection() {
        guard let thread = threads.first(where: { $0.threadId == selectedThreadId }) else { return }
        model.openConversation(thread)
    }
}

/// One conversation in the list: who it is with, the newest text, and how
/// long ago it came.
private struct ThreadRow: View {
    let thread: MessageThread

    var body: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Circle()
                .fill(thread.unreadCount > 0 ? Palette.accent : .clear)
                .frame(width: 8, height: 8)
                .padding(.top, Space.xs)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    Text(thread.title)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer(minLength: Space.sm)
                    Text(RelativeTime.describe(thread.lastMessageDate))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(thread.snippet)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    /// What VoiceOver reads: the name, the newest text, and unread state.
    private var accessibilityLabel: String {
        var parts = [thread.title]
        if thread.unreadCount > 0 {
            parts.append(thread.unreadCount == 1 ? "1 unread message" : "\(thread.unreadCount) unread messages")
        }
        if thread.snippet.isEmpty == false { parts.append(thread.snippet) }
        return parts.joined(separator: ", ")
    }
}

/// One conversation: the messages, and the field for the next one.
private struct ConversationView: View {
    @Environment(AppModel.self) private var model
    let thread: MessageThread
    @State private var draft = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            messages
            Divider()
            composeBar
        }
    }

    private var header: some View {
        HStack(spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(thread.title)
                    .font(.headline)
                if thread.contactName.isEmpty == false, thread.address.isEmpty == false {
                    Text(thread.address)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: Space.sm)
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.md)
    }

    /// The bubbles, oldest at the top.
    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.sm) {
                    ForEach(Array(thread.orderedMessages.enumerated()), id: \.element.uid) { index, message in
                        MessageBubble(
                            message: message,
                            showsTime: startsGroup(at: index),
                            showsInitials: message.isOutgoing == false && startsGroup(at: index)
                        )
                        .id(message.uid)
                    }
                }
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.md)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: thread.messages.count) { _, _ in
                scrollToLast(proxy)
            }
            .onAppear { scrollToLast(proxy) }
        }
    }

    /// The field for the next text.
    private var composeBar: some View {
        HStack(alignment: .bottom, spacing: Space.sm) {
            TextField("Message", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                .onKeyPress(keys: [.return], phases: .down) { press in
                    // Shift-Return starts a new line; Return and Command-Return
                    // send, the way Messages does.
                    if press.modifiers.contains(.shift) {
                        draft += "\n"
                        return .handled
                    }
                    send()
                    return .handled
                }
            Button("Send") { send() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(SmsCompose.canSend(draft) == false)
                .help("Send the message")
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.md)
    }

    /// True when this message starts a run from one side: the first one, a
    /// change of side, or a pause of more than five minutes.
    private func startsGroup(at index: Int) -> Bool {
        let ordered = thread.orderedMessages
        guard index > 0 else { return true }
        let previous = ordered[index - 1]
        let message = ordered[index]
        if previous.isOutgoing != message.isOutgoing { return true }
        return message.date.timeIntervalSince(previous.date) > 300
    }

    private func send() {
        guard model.sendText(draft, to: thread) else { return }
        draft = ""
    }

    private func scrollToLast(_ proxy: ScrollViewProxy) {
        guard let last = thread.orderedMessages.last else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo(last.uid, anchor: .bottom)
        }
    }
}

/// One message. Sent messages are accent filled and on the right; received
/// ones are grey and on the left, with the sender's initials on the first of
/// a run.
private struct MessageBubble: View {
    @Environment(AppModel.self) private var model
    let message: Message
    let showsTime: Bool
    let showsInitials: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: Space.sm) {
            if message.isOutgoing {
                Spacer(minLength: Space.xxl)
            } else {
                avatar
            }
            VStack(alignment: message.isOutgoing ? .trailing : .leading, spacing: Space.xs) {
                Text(message.body)
                    .textSelection(.enabled)
                    .padding(.horizontal, Space.md)
                    .padding(.vertical, Space.sm)
                    .foregroundStyle(message.isOutgoing ? Palette.onAccent : Color.primary)
                    .background(
                        message.isOutgoing ? Palette.accent : Color(nsColor: .quaternaryLabelColor).opacity(0.35),
                        in: RoundedRectangle(cornerRadius: 12)
                    )
                    .accessibilityLabel(message.isOutgoing ? "You said \(message.body)" : message.body)
                if showsTime || message.deliveryState == "sending" || message.deliveryState == "failed" {
                    caption
                }
            }
            if message.isOutgoing {
                Color.clear.frame(width: 24, height: 1)
            } else {
                Spacer(minLength: Space.xxl)
            }
        }
    }

    /// The line under a bubble: when it was sent, or that it is still going.
    @ViewBuilder
    private var caption: some View {
        if message.deliveryState == "sending" {
            Text("Sending…")
                .font(.caption2)
                .foregroundStyle(.secondary)
        } else if message.deliveryState == "failed" {
            // The phone never says that a text did not go out, so the app
            // calls it failed when the echo does not come. It can be sent
            // again from here.
            HStack(spacing: Space.xs) {
                Label("Not sent", systemImage: "exclamationmark.triangle")
                Button("Try again") { model.retry(message) }
                    .buttonStyle(.link)
                    .font(.caption2)
            }
            .foregroundStyle(.secondary)
        } else if showsTime {
            Text(message.date.formatted(date: .omitted, time: .shortened))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    /// The initials of the sender, on the first message of a run.
    @ViewBuilder
    private var avatar: some View {
        if showsInitials {
            Text(initials)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Palette.accentText)
                .frame(width: 24, height: 24)
                .background(Palette.accent.opacity(0.15), in: Circle())
                .accessibilityHidden(true)
        } else {
            Color.clear.frame(width: 24, height: 1)
        }
    }

    private var initials: String {
        let name = message.thread?.title ?? ""
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "#" : String(letters).uppercased()
    }
}

/// The sheet for starting a conversation with a number that has none yet.
private struct ComposeSheet: View {
    let onSend: (String, String) -> Void
    let onCancel: () -> Void
    @State private var address = ""
    @State private var text = ""
    @FocusState private var focus: Field?

    private enum Field { case address, text }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("New Message")
                .font(.title3.weight(.semibold))
            Form {
                TextField("To", text: $address, prompt: Text("Phone number"))
                    .focused($focus, equals: .address)
                TextField("Message", text: $text, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($focus, equals: .text)
            }
            .formStyle(.grouped)
            .fitsContent()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { onCancel() }
                    .keyboardShortcut(.cancelAction)
                Button("Send") { onSend(address, text) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(canSend == false)
            }
        }
        .padding(Space.xl)
        .frame(width: 420)
        .noInitialFocus()
        .onAppear { focus = .address }
    }

    private var canSend: Bool {
        SmsCompose.canSend(text)
            && address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }
}
