import CKonnektKit
import SwiftData
import SwiftUI

/// The first page: whether the phone is connected, how much battery it has,
/// and when it was last seen.
struct DashboardView: View {
    @Environment(AppModel.self) private var model
    @State private var deviceToRemove: LiveDevice?
    @Bindable private var seasonal = SeasonalStore.shared
    @State private var fireworkStart: Date?
    @State private var fireworkTask: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if let theme = seasonal.theme {
                    SeasonalGarland(theme: theme)
                }
                VStack(alignment: .leading, spacing: Space.md) {
                    if seasonal.theme == .newyear, seasonal.greetingVisible {
                        Text("Happy New Year")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    if model.pairedDevices.isEmpty {
                        NoDeviceView()
                    } else {
                        DeviceSection(devices: model.pairedDevices) { device in
                            deviceToRemove = device
                        }
                    }
                    RuntimeStatusSection()
                }
                .padding(Space.margin)
                // The page is as wide as the window. The scroll view then covers
                // the whole panel, so the page can be scrolled with the mouse
                // anywhere over it, and nothing is cut off on a narrow window.
                .frame(maxWidth: .infinity, alignment: .leading)
                .gridArea("page")
            }
            .frame(maxWidth: .infinity)
        }
        .background(alignment: .top) {
            if let fireworkStart {
                NewYearFirework(startedAt: fireworkStart)
            }
        }
        .navigationTitle("Dashboard")
        .task(id: seasonal.newYearBurstPending) {
            guard seasonal.newYearBurstPending, seasonal.consumeNewYearBurst() else { return }
            fireworkStart = Date()
            fireworkTask?.cancel()
            fireworkTask = Task {
                try? await Task.sleep(for: .seconds(SeasonalMotion.fireworkDuration))
                guard Task.isCancelled == false else { return }
                fireworkStart = nil
            }
        }
        .onDisappear {
            fireworkTask?.cancel()
            fireworkTask = nil
        }
        .alert(
            "Remove Device?",
            isPresented: Binding(
                get: { deviceToRemove != nil },
                set: { if $0 == false { deviceToRemove = nil } }
            ),
            presenting: deviceToRemove
        ) { device in
            Button("Remove", role: .destructive) {
                model.unpair(deviceId: device.id)
                deviceToRemove = nil
            }
            Button("Cancel", role: .cancel) {
                deviceToRemove = nil
            }
        } message: { device in
            Text("\(model.deviceDisplayName(for: device.id)) will be unpaired and its trusted certificate will be removed. Other paired devices will keep working.")
        }
    }
}

/// The four runtime paths that matter now: the device, the clipboard, the
/// messages, and the alerts.
private struct RuntimeStatusSection: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Message.attemptedAt, order: .reverse) private var messages: [Message]

    /// The state shown beside a runtime feature.
    private enum RuntimeState {
        case ready
        case attention
        case unavailable

        var title: String {
            switch self {
            case .ready: "Ready"
            case .attention: "Needs attention"
            case .unavailable: "Unavailable"
            }
        }

        var symbol: String {
            switch self {
            case .ready: "checkmark.circle.fill"
            case .attention: "exclamationmark.triangle.fill"
            case .unavailable: "minus.circle"
            }
        }

        var color: Color {
            switch self {
            case .ready: Palette.accent
            case .attention: .orange
            case .unavailable: .secondary
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Runtime status")
                .font(.headline)
                .gridProbe("runtime-section", area: "page", edge: nil)
            VStack(alignment: .leading, spacing: Space.md) {
                runtimeRow(
                    title: "Device",
                    detail: deviceDetail,
                    symbol: deviceSymbol,
                    state: deviceState
                )
                runtimeRow(
                    title: "Clipboard",
                    detail: clipboardDetail,
                    symbol: "doc.on.clipboard",
                    state: clipboardState
                )
                runtimeRow(
                    title: "Text messages",
                    detail: messageDetail,
                    symbol: "message",
                    state: messageState
                )
                runtimeRow(
                    title: "Notifications",
                    detail: notificationDetail,
                    symbol: "bell",
                    state: notificationState
                )
            }
            .padding(Space.lg)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: Radius.card))
            .gridArea("runtime-card", inset: Space.lg)
        }
    }

    private func runtimeRow(
        title: String,
        detail: String,
        symbol: String,
        state: RuntimeState
    ) -> some View {
        HStack(alignment: .top, spacing: Space.md) {
            Image(systemName: symbol)
                .foregroundStyle(state.color)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.md)
            Label(state.title, systemImage: state.symbol)
                .font(.caption)
                .foregroundStyle(state.color)
                .labelStyle(.iconOnly)
                .accessibilityLabel(state.title)
        }
    }

    private var deviceState: RuntimeState {
        guard let device = model.primaryDevice else { return .unavailable }
        switch device.status {
        case .connected: return .ready
        case .connecting, .discovered: return .attention
        case .offline: return .attention
        }
    }

    /// The icon of the kind of device that is selected.
    private var deviceSymbol: String {
        DeviceKind(rawType: model.selectedDevice?.type ?? "").symbol
    }

    /// The device line of the runtime status.
    ///
    /// One sentence is enough. The card above says which device is the
    /// selected one, so this line does not say it again.
    private var deviceDetail: String {
        guard let device = model.selectedDevice else {
            return "No device is paired."
        }
        let name = model.deviceDisplayName(for: device.id)
        switch device.status {
        case .connected:
            return "\(name) is connected."
        case .connecting, .discovered:
            return "\(name) is connecting."
        case .offline:
            return "\(name) is offline."
        }
    }

    private var clipboardState: RuntimeState {
        if model.clipboardDeliveryIsFailed { return .attention }
        switch model.clipboardDelivery {
        case .sending:
            return .attention
        case .sent:
            return .ready
        case .idle:
            guard model.primaryDevice?.status == .connected else { return .attention }
            return model.canSendClipboard ? .ready : .unavailable
        case .failed:
            return .attention
        }
    }

    /// The clipboard line of the runtime status.
    ///
    /// One sentence is enough. The Clipboard page says the rest.
    private var clipboardDetail: String {
        switch model.clipboardDelivery {
        case .idle:
            guard model.primaryDevice?.status == .connected else {
                return "The device is not connected."
            }
            guard model.canSendClipboard else {
                return "The Mac clipboard is empty."
            }
            return model.sharesClipboardAutomatically
                ? "New copied text is sent automatically."
                : "Manual Send is ready."
        case .sending, .sent, .failed(_):
            return model.clipboardDeliveryDescription
        }
    }

    private var selectedOutgoingMessages: [Message] {
        let selectedId = model.selectedDeviceId ?? ""
        return messages.filter { message in
            guard message.isOutgoing else { return false }
            let deviceId = message.thread?.deviceId ?? ""
            return selectedId.isEmpty
                ? deviceId.isEmpty
                : deviceId == selectedId
        }
    }

    private var messageState: RuntimeState {
        guard model.selectedDevice?.status == .connected else { return .attention }
        guard let outgoing = selectedOutgoingMessages.first else { return .ready }
        switch outgoing.deliveryState {
        case "sent": return .ready
        case "sending", "androidSending", "queued", "unconfirmed", "failed", "androidFailed", "draft":
            return .attention
        default: return .ready
        }
    }

    /// The message line of the runtime status.
    ///
    /// One sentence is enough. The bubble in the conversation says the rest.
    private var messageDetail: String {
        guard model.selectedDevice?.status == .connected else {
            return "The device is not connected."
        }
        guard let outgoing = selectedOutgoingMessages.first else {
            return "No text has been sent from this Mac yet."
        }
        switch outgoing.deliveryState {
        case "sent":
            return "Android reported the last text as sent."
        case "sending":
            return "Sent from Mac."
        case "androidSending":
            return "Android is sending the last text."
        case "queued":
            return "The last text is waiting to go out."
        case "failed":
            return "Not sent."
        case "androidFailed":
            return "Android reported the last text as failed."
        case "unconfirmed":
            return "Android status unavailable."
        case "draft":
            return "Android still has the last text as a draft."
        default:
            return "Ready."
        }
    }

    private var notificationState: RuntimeState {
        if model.usesAdHocCodeSignature { return .attention }
        switch model.notificationPermission {
        case .allowed, .provisional: return .ready
        case .denied: return .unavailable
        case .notDetermined, .unknown: return .attention
        }
    }

    /// The notification line of the runtime status.
    ///
    /// One sentence is enough. The Settings page says the rest.
    private var notificationDetail: String {
        if model.usesAdHocCodeSignature {
            return "Alerts are recorded in CKonnekt, but Notification Center delivery needs a signed build."
        }
        switch model.notificationPermission {
        case .allowed:
            return "Alerts can be delivered to Notification Center."
        case .provisional:
            return "Alerts can be delivered quietly to Notification Center."
        case .denied:
            return "macOS blocks Notification Center delivery."
        case .notDetermined:
            return "Notification Center permission has not been requested."
        case .unknown:
            return "Notification Center permission is being checked."
        }
    }
}

/// The paired devices and the controls that choose or remove one.
private struct DeviceSection: View {
    @Environment(AppModel.self) private var model
    let devices: [LiveDevice]
    let onRemove: (LiveDevice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text(devices.count == 1 ? "Device" : "Paired Devices")
                    .font(.headline)
                Spacer()
                Button("Pair Another Device…") { model.showFindPhone() }
                    .help("Pair another device without removing the devices already paired")
            }
            .gridProbe("phone-section", area: "page")
            ForEach(devices) { device in
                DeviceCard(device: device) { onRemove(device) }
            }
        }
    }
}

/// The card that shows the device: who it is, whether it is connected, how
/// much battery it has, and when it was last seen.
struct DeviceCard: View {
    @Environment(AppModel.self) private var model
    @Bindable private var seasonal = SeasonalStore.shared
    let device: LiveDevice
    let onRemove: () -> Void

    private var isSelected: Bool {
        model.selectedDeviceId == device.id
    }

    /// What kind of device this is.
    ///
    /// The icon beside the name says it too, so the actions do not have to
    /// name the kind again.
    private var kind: DeviceKind {
        DeviceKind(rawType: device.type)
    }

    var body: some View {
        HStack(alignment: .center, spacing: Space.md) {
            DeviceGlyph(type: device.type)
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.sm) {
                    Text(model.deviceDisplayName(for: device.id))
                        .font(.headline)
                        // The name is cut off rather than wrapped. A name
                        // that is too long for the card must not push the
                        // other things out of it.
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(1)
                        .help(model.deviceDisplayName(for: device.id))
                        .gridProbe("name", area: "card")
                    if isSelected {
                        Label("Selected", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(Palette.accent)
                            .fixedSize()
                    } else {
                        // The choice of device sits with the name it is
                        // about, so the actions on the right of the card keep
                        // their places on every card.
                        Button("Use") { model.selectDevice(device.id) }
                            .buttonStyle(.link)
                            .fixedSize()
                            .help("Use this device for new clipboard sends, messages, and file transfers")
                    }
                }
                HStack(spacing: Space.sm) {
                    ConnectionStateLabel(status: device.status)
                        .fixedSize()
                        // The egg hangs beside the pill without taking part in
                        // the row's layout, so the actions on every card keep
                        // their places. The proposal floats it in the page
                        // head; this app has no pill there, so the card's
                        // Connected pill is where it hangs instead.
                        .overlay(alignment: .leading) {
                            if seasonal.theme == .easter, isSelected, device.status == .connected {
                                HiddenEggButton(egg: .connectionPill, kind: .lavender, width: 13, height: 17) // grid: ok hidden egg artwork
                                    .offset(x: -16) // grid: ok hangs in the card's own leading padding, clear of the pill
                            }
                        }
                        .gridProbe("state", area: "card")
                    LastSeenLabel(date: device.lastSeen)
                        // The time sits beside the state, so its place in the
                        // row is given by the text next to it.
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .gridProbe("last-seen", area: "card", edge: "=meta")
                }
            }
            // The name and the state come before the actions when the card
            // is too narrow, so the card never squeezes them into a column
            // of single letters.
            .layoutPriority(1)
            Spacer(minLength: Space.md)
            // The Mac does not keep trying a device it cannot reach, so an
            // offline device is tried again by hand. A device that is there
            // gets the Locate action, when it has a ringer.
            switch kind.action(for: device.status) {
            case .locate:
                LocateButton(device: device)
                    .frame(width: deviceActionWidth, alignment: .leading)
                    .gridProbe("locate", area: "card", edge: "=action")
            case .reconnect:
                ReconnectButton(device: device)
                    .frame(width: deviceActionWidth, alignment: .leading)
                    .gridProbe("reconnect", area: "card", edge: "=action")
            case nil:
                // The slot keeps its place, so the buttons after it do not
                // move when a card has no action of its own.
                Color.clear
                    .frame(width: deviceActionWidth)
            }
            // What the device can do is read, not set, so the entry is a
            // small button and not another word on the card. The name of the
            // device keeps its room.
            Button {
                model.showDeviceFeatures(for: device.id)
            } label: {
                Image(systemName: "info.circle")
            }
            .help("What this device can do")
            .accessibilityLabel("Features")
            .gridProbe("features", area: "card", edge: "=features")
            Button("Remove…", role: .destructive) {
                onRemove()
            }
            .fixedSize()
            .help("Unpair this device and remove only this device")
            BatteryPill(device: device)
                // The battery says a number or says that it is unknown, and
                // the two are not the same length. The column keeps its
                // width, so the actions before it stay in the same place.
                .frame(width: deviceBatteryWidth, alignment: .trailing)
                .gridProbe("battery", area: "card", edge: "=trail>")
        }
        .padding(Space.lg)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card)
                .stroke(isSelected ? Palette.accent : .clear, lineWidth: 2)
        }
        .overlay(alignment: .bottomTrailing) {
            if seasonal.theme == .easter, isSelected {
                HiddenEggButton(egg: .deviceCardCorner, kind: .mint, width: 14, height: 18) // grid: ok hidden egg artwork
                    .padding(.trailing, Space.xs)
                    .padding(.bottom, 2)
            }
        }
        .gridArea("card", inset: Space.lg)
    }
}

/// The width of the action column on a device card.
///
/// The action is Locate or Reconnect, and the two words are not the same
/// length. The column keeps its width, so the button sits in the same place
/// on every card. It is as wide as the widest of them.
private let deviceActionWidth: CGFloat = 108

/// The width of the battery column on a device card.
///
/// The battery says a number or says that it is unknown, and the two are not
/// the same length. The column keeps its width, so the actions before it
/// sit in the same place on every card. It is as wide as the widest of them.
private let deviceBatteryWidth: CGFloat = 124

/// The action that tries an offline device again.
private struct ReconnectButton: View {
    @Environment(AppModel.self) private var model
    let device: LiveDevice

    var body: some View {
        Button {
            model.reconnect(deviceId: device.id)
        } label: {
            Label("Reconnect", systemImage: "arrow.clockwise")
        }
        .help("Try the device again now. The Mac does not keep trying a device it cannot reach.")
    }
}

/// The Locate action, with a short confirmation while the phone rings.
private struct LocateButton: View {
    @Environment(AppModel.self) private var model
    let device: LiveDevice
    @State private var justLocated = false

    var body: some View {
        Button {
            guard model.locate(deviceId: device.id) else { return }
            justLocated = true
            Task {
                try? await Task.sleep(for: .seconds(3))
                justLocated = false
            }
        } label: {
            Label(justLocated ? "Locating…" : "Locate", systemImage: "bell")
        }
        .disabled(device.status != .connected || justLocated)
        .help("Make the phone ring and show its Found it banner, so you can find it")
        .accessibilityLabel(justLocated ? "The device is ringing" : "Locate the device")
    }
}

/// The square with the kind of device in it.
private struct DeviceGlyph: View {
    let type: String

    var body: some View {
        Image(systemName: DeviceKind(rawType: type).symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Palette.accent)
            .frame(width: 32, height: 32)
            .background(Palette.accent.opacity(0.15), in: RoundedRectangle(cornerRadius: Radius.control))
    }
}

/// The state of the link to the phone.
///
/// The state is a word, so it reads the same for everyone and never depends
/// on seeing a color.
private struct ConnectionStateLabel: View {
    let status: LiveDevice.Status

    var body: some View {
        HStack(spacing: Space.xs) {
            if isWorking {
                // The spinner is small, so the line keeps its height when it
                // appears and the card does not move.
                ProgressView()
                    .controlSize(.mini)
            }
            Text(label)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    /// True while the link is being made.
    private var isWorking: Bool {
        status == .connecting || status == .discovered
    }

    private var label: String {
        switch status {
        case .connected: "Connected"
        case .connecting: "Connecting..."
        case .discovered: "Connecting..."
        case .offline: "Offline"
        }
    }
}

/// The battery, as a pill with a glyph and a number.
private struct BatteryPill: View {
    let device: LiveDevice

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: symbol)
            Text(text)
                .monospacedDigit()
        }
        .font(.caption)
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
        .background(.quaternary, in: Capsule())
        .help("Battery level of the device")
    }

    /// The glyph. A charging phone gets the bolt, the rest get the level.
    private var symbol: String {
        if device.isCharging == true { return "bolt.fill" }
        guard let percent = device.batteryPercent else { return "questionmark.circle" }
        return switch percent {
        case ..<25: "battery.0"
        case 25..<50: "battery.25"
        case 50..<75: "battery.50"
        case 75..<100: "battery.75"
        default: "battery.100"
        }
    }

    private var text: String {
        guard let percent = device.batteryPercent else { return "Battery unknown" }
        if device.isCharging == true { return "Charging \(percent)%" }
        return "\(percent)%"
    }
}

/// When the phone was last seen.
private struct LastSeenLabel: View {
    let date: Date?

    var body: some View {
        Text("Last seen \(RelativeTime.describe(date))")
            .font(.caption)
            .foregroundStyle(.tertiary)
    }
}

/// The state before a device has been found.
private struct NoDeviceView: View {
    @Environment(AppModel.self) private var model
    @Bindable private var seasonal = SeasonalStore.shared

    private var artName: String? {
        switch seasonal.theme {
        case .christmas: "decor_gingerbread"
        case .newyear: "decor_firework"
        case .easter: "decor_nest"
        case .midsummer: "decor_maypole"
        case nil: nil
        }
    }

    var body: some View {
        // The proposal hangs the egg on the empty card's right side, halfway
        // down, in free space.
        ZStack(alignment: .trailing) {
            VStack(spacing: Space.md) {
                if seasonal.theme != nil, let artName {
                    SeasonalArtImage(name: artName, size: 48)
                }
                ContentUnavailableView {
                    Label("No device paired", systemImage: "square.dashed")
                } description: {
                    Text("Look for a device on this network to get started.")
                } actions: {
                    Button("Pair a Device") { model.showFindPhone() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .frame(maxWidth: .infinity)

            if seasonal.theme == .easter {
                HiddenEggButton(egg: .emptyState, kind: .peach)
                    .padding(Space.md)
            }
        }
    }
}

/// The single New Year firework. It blooms once, for four seconds, behind
/// the Dashboard on the first draw after local midnight. Reduce Motion
/// keeps it still and lets it fade out with the timer.
private struct NewYearFirework: View {
    let startedAt: Date
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    private var reduceMotion: Bool {
        systemReduceMotion || SeasonalMotionPreference.forceReduced
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: SeasonalMotion.frameInterval, paused: reduceMotion)) { timeline in
            let elapsed = timeline.date.timeIntervalSince(startedAt)
            let progress = min(max(elapsed / SeasonalMotion.fireworkDuration, 0), 1)
            let opacity: Double = if reduceMotion {
                0.85
            } else if progress < 0.12 {
                progress / 0.12
            } else if progress < 0.55 {
                1 - (progress - 0.12) / 0.43 * 0.25
            } else {
                0.75 * (1 - (progress - 0.55) / 0.45)
            }
            let scale: Double = reduceMotion ? 1 : 0.72 + 0.56 * min(progress / 0.55, 1)
            SeasonalArtImage(name: "decor_firework", size: 128)
                .scaleEffect(scale)
                .opacity(opacity)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, Space.xl)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
