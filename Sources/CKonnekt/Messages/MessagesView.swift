import AppKit
import CKonnektKit
import SwiftData
import SwiftUI

/// The split between the thread list and the conversation.
///
/// The list and the conversation are the same width to begin with, and the
/// divider between them can be dragged, so the list can be made narrower or
/// wider.
enum MessagesLayout {
    /// The width of the line between the two columns.
    ///
    /// The line is thin and the area around it is wider, so it is easy to
    /// take hold of.
    static let dividerWidth: CGFloat = 8
    /// The narrowest the thread list may become.
    ///
    /// A name still has to fit in it, even when the window is made narrow.
    static let listMinWidth: CGFloat = 260
    /// The narrowest the conversation may become.
    ///
    /// The bubbles need room to be read in.
    static let conversationMinWidth: CGFloat = 320
    /// The width at which the two columns fit side by side.
    ///
    /// The list keeps 260 points and the conversation 320, so the columns
    /// need 580 points and a little room for the divider. Every window the
    /// app allows is wide enough for them, so the conversations are beside
    /// the list and not under it.
    static let twoColumnWidth: CGFloat = 600

    /// The name of the space the two columns are measured in.
    ///
    /// The space belongs to the two columns and not to the line between
    /// them, so the place of the pointer does not move when the line is
    /// dragged.
    static let columnsSpace = "messages-columns"

    /// The width of the thread list.
    ///
    /// The list takes the share the divider leaves it, within the room the
    /// two columns have. The width sits on the 4 pt grid, so the edge of
    /// the conversation sits on it too.
    static func listWidth(fraction: CGFloat, room: CGFloat) -> CGFloat {
        let wanted = room * fraction
        let upper = max(listMinWidth, room - conversationMinWidth)
        let clamped = min(max(wanted, listMinWidth), upper)
        return (clamped / 4).rounded(.down) * 4
    }
}

/// The conversations the phone has, and the one the user is reading.
///
/// The list is on the left and the conversation on the right, the way Mail
/// and Messages lay out a Mac window. A text sent here shows at once, with a
/// sending state, and turns into a sent bubble when the phone echoes it.
struct MessagesView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \MessageThread.lastMessageDate, order: .reverse) private var threads: [MessageThread]
    @State private var selectedThreadUid: UUID?

    var body: some View {
        @Bindable var model = model
        return GeometryReader { proxy in
            if proxy.size.width >= MessagesLayout.twoColumnWidth {
                wideLayout(width: proxy.size.width)
            } else {
                // At the smallest window the two columns do not fit side by
                // side. The list then sits above the conversation, so the
                // sidebar keeps its width and nothing is cut off.
                VStack(spacing: 0) {
                    threadList
                        .frame(height: 180)
                    Divider()
                    conversation
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .gridArea("page")
        .navigationTitle("Messages")
        .toolbar {
            Button {
                model.beginCompose()
            } label: {
                Label("New Message", systemImage: "square.and.pencil")
            }
            .help("Start a new conversation")
        }
        .task {
            // Opening the message list acknowledges every unread message.
            model.markAllMessagesRead()
            model.requestConversations()
            selectFirstThreadIfNeeded()
        }
        .onChange(of: threads.map(\.uid)) { _, ids in
            if let selectedThreadUid, ids.contains(selectedThreadUid) { return }
            if let openThreadUid = model.openThreadUid, ids.contains(openThreadUid) {
                self.selectedThreadUid = openThreadUid
            } else {
                self.selectedThreadUid = ids.first
            }
            openSelection()
        }
    }

    /// The two columns side by side.
    ///
    /// The list and the conversation are the same width to begin with, and
    /// the divider between them can be dragged, so the list can be made
    /// narrower or wider. The list keeps a width that fits a name, even
    /// when the window is made narrow, and the conversation keeps enough
    /// room to read.
    private func wideLayout(width: CGFloat) -> some View {
        let room = max(0, width - MessagesLayout.dividerWidth)
        let listWidth = MessagesLayout.listWidth(
            fraction: model.messagesListFraction,
            room: room
        )
        return HStack(spacing: 0) {
            threadList
                .frame(width: listWidth)
                .gridProbe("thread-list", area: "messages-columns", edge: nil)
            MessagesDivider(
                listWidth: listWidth,
                onMove: { newWidth in
                    let width = MessagesLayout.listWidth(fraction: newWidth / room, room: room)
                    model.messagesListFraction = width / room
                }
            )
            .frame(width: MessagesLayout.dividerWidth)
            conversation
                .frame(maxWidth: .infinity)
                .gridProbe("conversation", area: "messages-columns", edge: nil)
        }
        .coordinateSpace(name: MessagesLayout.columnsSpace)
        .gridArea("messages-columns", inset: 0)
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
                List(threads, selection: $selectedThreadUid) { thread in
                    ThreadRow(thread: thread)
                        .tag(thread.uid)
                }
                .listStyle(.sidebar)
            }
        }
        .onChange(of: selectedThreadUid) { _, _ in openSelection() }
    }

    /// The conversation the user has open.
    @ViewBuilder
    private var conversation: some View {
        if let thread = threads.first(where: { $0.uid == selectedThreadUid }) {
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
        guard selectedThreadUid == nil else { return }
        if let openThreadUid = model.openThreadUid,
           threads.contains(where: { $0.uid == openThreadUid }) {
            selectedThreadUid = openThreadUid
        } else {
            selectedThreadUid = threads.first?.uid
        }
        openSelection()
    }

    /// Tells the app which thread is open, so a new message there is not
    /// counted as unread.
    private func openSelection() {
        guard let thread = threads.first(where: { $0.uid == selectedThreadUid }) else { return }
        model.openConversation(thread)
    }
}

/// The line between the thread list and the conversation.
///
/// Dragging it gives the list more room or less. The list keeps a width
/// that fits a name, and the conversation keeps enough room to read.
private struct MessagesDivider: View {
    /// The width the list has now.
    let listWidth: CGFloat
    /// What happens when the line is moved.
    let onMove: (CGFloat) -> Void
    /// How far from the edge of the list the line was taken hold of.
    @State private var grabOffset: CGFloat?
    /// Whether the pointer is on the line.
    @State private var isHovering = false

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(width: 1)
            .frame(width: Self.hitWidth)
            .background(Color.clear)
            .contentShape(Rectangle())
            .onHover { inside in
                guard inside != isHovering else { return }
                isHovering = inside
                if inside {
                    NSCursor.resizeLeftRight.push()
                } else {
                    NSCursor.pop()
                }
            }
            .onDisappear {
                guard isHovering else { return }
                isHovering = false
                NSCursor.pop()
            }
            .gesture(
                DragGesture(
                    minimumDistance: 1,
                    coordinateSpace: .named(MessagesLayout.columnsSpace)
                )
                    .onChanged { value in
                        // The place of the pointer is measured in the space
                        // of the two columns, which does not move when the
                        // line is dragged. The line therefore stays under
                        // the pointer, and the list follows it exactly.
                        let offset = grabOffset ?? (value.startLocation.x - listWidth)
                        if grabOffset == nil { grabOffset = offset }
                        onMove(value.location.x - offset)
                    }
                    .onEnded { _ in grabOffset = nil }
            )
    }

    /// The area around the line that can be taken hold of.
    private static let hitWidth: CGFloat = 8
}

/// One conversation in the list: who it is with, the newest text, and how
/// long ago it came.
private struct ThreadRow: View {
    @Environment(AppModel.self) private var model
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
                        // The name is what the row is for, so it gets the
                        // room when the list is narrow.
                        .layoutPriority(1)
                    Spacer(minLength: Space.sm)
                    Text(RelativeTime.describe(thread.lastMessageDate))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                HStack(spacing: Space.xs) {
                    Text(thread.snippet)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if thread.deviceId.isEmpty == false {
                        Text("· \(model.deviceName(for: thread.deviceId))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    /// What VoiceOver reads: the name, the newest text, and unread state.
    private var accessibilityLabel: String {
        var parts = [thread.title]
        if thread.deviceId.isEmpty == false {
            parts.append("From \(model.deviceName(for: thread.deviceId))")
        }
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
    @FocusState private var draftIsFocused: Bool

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
                if thread.deviceId.isEmpty == false {
                    Text("From \(model.deviceName(for: thread.deviceId))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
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
                .focused($draftIsFocused)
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
            EmojiPickerButton { draftIsFocused = true }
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
    @State private var imagePreview: MessageImagePreview?

    var body: some View {
        HStack(alignment: .bottom, spacing: Space.sm) {
            if message.isOutgoing {
                Spacer(minLength: Space.xxl)
            } else {
                avatar
            }
            VStack(alignment: message.isOutgoing ? .trailing : .leading, spacing: Space.xs) {
                if message.attachments.isEmpty == false || message.body.isEmpty == false {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        if message.attachments.isEmpty == false {
                            VStack(spacing: Space.xs) {
                                ForEach(message.attachments, id: \.uid) { attachment in
                                    MessageAttachmentView(attachment: attachment) { image in
                                        imagePreview = MessageImagePreview(
                                            image: image,
                                            name: attachment.filename
                                        )
                                    }
                                }
                            }
                        }
                        if message.body.isEmpty == false {
                            Text(message.body)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.horizontal, Space.md)
                    .padding(.vertical, Space.sm)
                    .foregroundStyle(message.isOutgoing ? Palette.onAccent : Color.primary)
                    .background(
                        message.isOutgoing ? Palette.accent : Color(nsColor: .quaternaryLabelColor).opacity(0.35),
                        in: RoundedRectangle(cornerRadius: 12)
                    )
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(accessibilityLabel)
                }
                if showsTime || message.isOutgoing {
                    caption
                }
            }
            if message.isOutgoing {
                Color.clear.frame(width: 24, height: 1)
            } else {
                Spacer(minLength: Space.xxl)
            }
        }
        .sheet(item: $imagePreview) { preview in
            MessageImageSheet(preview: preview)
        }
    }

    /// What VoiceOver reads for the whole message.
    private var accessibilityLabel: String {
        var parts: [String] = []
        if message.body.isEmpty == false {
            parts.append(message.isOutgoing ? "You said \(message.body)" : message.body)
        }
        if message.attachments.contains(where: \.isImage) {
            parts.append("Image attachment")
        }
        if message.attachments.contains(where: { $0.isImage == false }) {
            parts.append("File attachment")
        }
        return parts.isEmpty ? "Message" : parts.joined(separator: ", ")
    }

    /// The line under a bubble: what the Mac knows, and what can be done.
    @ViewBuilder
    private var caption: some View {
        if let status = SmsDelivery.status(
            for: message.deliveryState,
            isOutgoing: message.isOutgoing
        ) {
            switch status {
            case .queued:
                Text("Queued…")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            case .sending:
                Label(SmsDelivery.title(for: status.rawValue), systemImage: "clock")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            case .androidSending:
                VStack(alignment: .trailing, spacing: Space.xs) {
                    Label(SmsDelivery.title(for: status.rawValue), systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                    Text(SmsDelivery.androidSendingReason)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                    Button(SmsDelivery.resendTitle(for: status.rawValue)) { model.retry(message) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .help("Send this text again. Android is still sending it, so the phone can receive it twice.")
                }
            case .sent:
                Label(SmsDelivery.title(for: status.rawValue), systemImage: "checkmark.circle")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .help("Android reported its local SMS record as sent. This is not recipient delivery confirmation.")
            case .draft:
                Label(SmsDelivery.title(for: status.rawValue), systemImage: "doc.text")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            case .failed, .androidFailed:
                VStack(alignment: .trailing, spacing: Space.xs) {
                    Label(SmsDelivery.title(for: status.rawValue), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.red)
                    if message.deliveryError.isEmpty == false {
                        Text(message.deliveryError)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    Button(SmsDelivery.resendTitle(for: status.rawValue)) { model.retry(message) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .help("Send this text again from this bubble")
                }
            case .unconfirmed:
                VStack(alignment: .trailing, spacing: Space.xs) {
                    Label(SmsDelivery.title(for: status.rawValue), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                    Text(SmsDelivery.unconfirmedReason)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                    Button(SmsDelivery.resendTitle(for: status.rawValue)) { model.retry(message) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .help("Send this text again. It may still send, so the phone can receive it twice.")
                }
            }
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

/// A picture attached to a message.
///
/// The phone sends a small preview with the message and the full picture
/// follows when it is ready. The preview is shown right away.
private struct MessageAttachmentView: View {
    let attachment: MessageAttachment
    let onOpen: (NSImage) -> Void

    /// The largest a picture is shown at in a conversation.
    private let maxWidth: CGFloat = 260
    private let maxHeight: CGFloat = 320

    var body: some View {
        if attachment.isImage,
           let data = attachment.displayData,
           let image = NSImage(data: data) {
            Button {
                onOpen(image)
            } label: {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    // The size is worked out here, so a big picture does not
                    // make the whole conversation column too wide to read.
                    .frame(width: displaySize(for: image).width, height: displaySize(for: image).height)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .help("Open picture")
            .accessibilityLabel(attachment.filename.isEmpty ? "Picture" : attachment.filename)
        } else {
            Label(
                attachment.filename.isEmpty ? "Attachment" : attachment.filename,
                systemImage: attachment.isImage ? "photo" : "paperclip"
            )
            .font(.subheadline)
            .lineLimit(1)
        }
    }

    /// The size the picture is shown at, with its shape kept.
    private func displaySize(for image: NSImage) -> CGSize {
        let size = image.size
        guard size.width > 0, size.height > 0 else {
            return CGSize(width: maxWidth, height: maxHeight)
        }
        let scale = min(maxWidth / size.width, maxHeight / size.height, 1)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}

/// The full picture, opened from a message.
private struct MessageImagePreview: Identifiable {
    let id = UUID()
    let image: NSImage
    let name: String
}

private struct MessageImageSheet: View {
    @Environment(\.dismiss) private var dismiss
    let preview: MessageImagePreview

    var body: some View {
        VStack(spacing: Space.md) {
            HStack {
                Text(preview.name.isEmpty ? "Picture" : preview.name)
                    .font(.headline)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            Image(nsImage: preview.image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 900, maxHeight: 640)
                .accessibilityLabel(preview.name.isEmpty ? "Picture" : preview.name)
        }
        .padding(Space.lg)
        .frame(minWidth: 560, minHeight: 440)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// The sheet for starting a conversation with a number that has none yet.
///
/// The recipient field looks up the phone's contacts as the user types, and
/// offers the conversations they had lately when the field is empty. Both
/// fields have a label of their own and are left aligned, the way a compose
/// sheet on a Mac is.
struct ComposeSheet: View {
    /// The app's model, for the contacts and the conversations.
    let model: AppModel
    /// The phone captured when the sheet opened.
    let deviceId: String?
    /// The name of that phone, shown above the fields.
    let deviceName: String
    /// What the recipient field starts with.
    ///
    /// The snapshot mode puts a name in here, so the sheet can be seen with
    /// its list of matches.
    let preset: String
    /// What the message field starts with.
    let textPreset: String
    let onSend: (String, String) -> Void
    let onCancel: () -> Void
    @State private var address = ""
    @State private var text = ""
    /// The name of the contact that was picked.
    @State private var pickedName = ""
    /// The number of the contact that was picked.
    @State private var pickedNumber = ""
    /// The row the arrow keys are on.
    @State private var highlighted = 0
    @FocusState private var focus: Field?

    private enum Field { case address, text }

    /// How many people the list holds.
    private static let recentCount = 4
    private static let matchCount = 6
    /// How many people the panel has room for.
    ///
    /// The room is there from the start, so the sheet keeps its shape while
    /// the user types.
    private static let panelRows = 4
    /// The height of one person in the list.
    private static let rowHeight: CGFloat = 40
    /// How many lines the text field has room for.
    private static let messageLines = 3
    /// The height of the text field.
    ///
    /// It is the room for three lines, and it stays that size, so the sheet
    /// does not move when the text grows.
    private static let messageHeight: CGFloat = 52

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack(alignment: .firstTextBaseline) {
                Text("New Message")
                    .font(.title3.weight(.semibold))
                Spacer()
                Label(
                    deviceId?.isEmpty == false ? "From: \(deviceName)" : "No phone selected",
                    systemImage: "iphone.gen3"
                )
                .font(.caption)
                .foregroundStyle(deviceId?.isEmpty == false ? .secondary : Color.red)
            }
            recipient
            recipientList
            message
            buttons
        }
        .padding(Space.xl)
        .frame(width: 480)
        .noInitialFocus()
        .onAppear {
            address = preset
            text = textPreset
            if PhoneNumber.digits(preset).isEmpty == false {
                // A contact was picked on another page. The person is known,
                // so the message field can take the cursor at once.
                pickedNumber = preset
                pickedName = model.nameOfContact(with: preset, deviceId: deviceId)
                focus = .text
            } else {
                focus = .address
            }
        }
    }

    /// The field for who the text is to.
    private var recipient: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("To")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("To", text: $address, prompt: Text("Name or number"))
                .focused($focus, equals: .address)
                .onChange(of: address) { _, value in
                    highlighted = 0
                    // Typing over a picked contact starts the search again.
                    if pickedNumber.isEmpty == false, value != pickedNumber {
                        pickedNumber = ""
                        pickedName = ""
                    }
                }
                .onKeyPress(keys: [.downArrow, .upArrow], phases: .down) { press in
                    handle(press)
                }
                .onSubmit { submit() }
            // The line is always there, so the sheet does not move when the
            // name of the person comes or goes.
            Text(recipientName.isEmpty ? " " : recipientName)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(recipientName.isEmpty)
                .accessibilityLabel("Recipient \(recipientName)")
        }
    }

    /// The name of the person the text is going to.
    ///
    /// It is shown under the field, so a number is never sent without the
    /// person behind it being seen.
    private var recipientName: String {
        if pickedName.isEmpty == false { return pickedName }
        let number = resolvedAddress
        guard number.isEmpty == false else { return "" }
        return model.nameOfContact(with: number, deviceId: deviceId)
    }

    /// The people who can be texted.
    ///
    /// The phone knows a thousand contacts, and most of them are not who the
    /// user is writing to. An empty field offers the conversations they had
    /// lately, and a field with something in it offers the contacts that
    /// fit, the best ones first.
    private var recipients: [SmsRecipient] {
        // A contact that was picked is set: the list is out of the way.
        guard pickedName.isEmpty else { return [] }
        let query = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            return model.recentRecipients(limit: Self.recentCount, deviceId: deviceId)
        }
        return model.contactRecipients(
            for: query,
            limit: Self.matchCount,
            deviceId: deviceId
        )
    }

    /// The list of people under the recipient field.
    ///
    /// The panel has room for a few people from the start, so the sheet
    /// does not move when the list of matches grows or shrinks. What is left
    /// over stays empty, and a longer list is scrolled.
    private var recipientList: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            // The caption is always there, so the sheet keeps its shape.
            Text(recipientCaption.isEmpty ? " " : recipientCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(recipientCaption.isEmpty)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(recipients.enumerated()), id: \.element.id) { index, recipient in
                        RecipientRow(
                            name: recipient.name,
                            number: recipient.number,
                            isHighlighted: index == highlighted,
                            height: Self.rowHeight
                        ) {
                            pick(recipient)
                        }
                    }
                }
                .padding(.vertical, Space.xs)
            }
            .frame(height: CGFloat(Self.panelRows) * Self.rowHeight)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
            }
        }
    }

    /// What the list of people says above it.
    private var recipientCaption: String {
        // A contact that was picked is set: the list is out of the way.
        guard pickedName.isEmpty else { return "" }
        let query = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { return recipients.isEmpty ? "" : "Recent" }
        return recipients.isEmpty ? "No matches" : "Matches"
    }

    /// The field for the text.
    ///
    /// The field has the room for three lines from the start and never
    /// grows, so the sheet keeps its shape while the text is written. A
    /// longer text is scrolled inside the field.
    private var message: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Message")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: Space.sm) {
                TextField("Message", text: $text, axis: .vertical)
                    .lineLimit(Self.messageLines)
                    .frame(height: Self.messageHeight)
                    .focused($focus, equals: .text)
                    .onKeyPress(.return, phases: .down) { press in
                        // Shift-Return starts a new line; Return sends, the way
                        // the conversation does it.
                        if press.modifiers.contains(.shift) {
                            text += "\n"
                            return .handled
                        }
                        send()
                        return .handled
                    }
                EmojiPickerButton { focus = .text }
            }
        }
    }

    /// The buttons at the bottom.
    private var buttons: some View {
        HStack {
            Spacer()
            Button("Cancel", role: .cancel) { onCancel() }
                .keyboardShortcut(.cancelAction)
            Button("Send") { send() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(canSend == false)
        }
    }

    /// The arrow keys walk the list, and the highlighted row is the one
    /// that is on.
    private func handle(_ press: KeyPress) -> KeyPress.Result {
        let rows = recipients
        switch press.key {
        case .downArrow:
            guard rows.isEmpty == false else { return .ignored }
            highlighted = min(highlighted + 1, rows.count - 1)
            return .handled
        case .upArrow:
            guard rows.isEmpty == false else { return .ignored }
            highlighted = max(highlighted - 1, 0)
            return .handled
        default:
            return .ignored
        }
    }

    /// What Return does in the recipient field.
    ///
    /// A name that was written takes the person from the list, so a text
    /// never goes to a name. A number that was written is used as it is,
    /// and the writing of the text starts.
    private func submit() {
        let typed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if PhoneNumber.digits(typed).isEmpty == false {
            if canSend {
                send()
            } else {
                focus = .text
            }
            return
        }
        let rows = recipients
        guard rows.isEmpty == false else { return }
        pick(rows[min(highlighted, rows.count - 1)])
    }

    /// Sends the text, when there is a person to send it to.
    private func send() {
        guard canSend else { return }
        onSend(resolvedAddress, text)
    }

    /// Takes a person from the list.
    private func pick(_ recipient: SmsRecipient) {
        address = recipient.number
        pickedNumber = recipient.number
        pickedName = recipient.name
        highlighted = 0
        focus = .text
    }

    /// The number the text goes to.
    ///
    /// A contact that was picked has a number. A number that was written is
    /// used as it is. A name that was written is looked up in the phone's
    /// contacts, so a text never goes to a name.
    private var resolvedAddress: String {
        if pickedNumber.isEmpty == false { return pickedNumber }
        let typed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard typed.isEmpty == false else { return "" }
        if PhoneNumber.digits(typed).isEmpty == false { return typed }
        return model.contactNumber(named: typed, deviceId: deviceId)
    }

    private var canSend: Bool {
        deviceId?.isEmpty == false
            && SmsCompose.canSend(text)
            && resolvedAddress.isEmpty == false
    }
}

/// One person in the list under the recipient field.
private struct RecipientRow: View {
    let name: String
    let number: String
    let isHighlighted: Bool
    /// The height every row has, so the list does not move while it changes.
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.md) {
                PersonAvatar(name: name, size: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.body)
                        .lineLimit(1)
                    if number.isEmpty == false, number != name {
                        Text(number)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: Space.md)
            }
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.xs)
            .frame(height: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(
            isHighlighted ? Color.accentColor.opacity(0.12) : Color.clear,
            in: RoundedRectangle(cornerRadius: 4)
        )
        .accessibilityLabel(number.isEmpty ? name : "\(name), \(number)")
    }
}
