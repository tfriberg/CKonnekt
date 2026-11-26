import SwiftData
import SwiftUI

/// The calls the phone has reported.
///
/// The protocol has no packet for the phone's call log. The phone reports
/// calls as they happen, so the list is what the Mac has seen the phone
/// report.
struct CallsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \CallRecord.date, order: .reverse) private var calls: [CallRecord]

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Live incoming-call history")
                    .font(.headline)
                Text("CKonnekt saves incoming calls as the phone reports them. Entries can be from earlier app sessions; this is not the phone's full call log.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Label(statusText, systemImage: statusSymbol)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
            Divider()
            if calls.isEmpty {
                ContentUnavailableView {
                    Label("No calls yet", systemImage: "phone.down")
                } description: {
                    Text("The phone reports the calls that come in, so they show up here as they happen. Turn on the Telephony plugin on the phone and allow KDE Connect the Phone and Call log permissions, then call the phone once.")
                }
            } else {
                List(calls) { call in
                    CallRow(call: call)
                }
            }
        }
        .navigationTitle("Calls")
        .onAppear {
            // Opening the call history acknowledges the calls in it.
            model.markCallsRead()
        }
    }

    /// What the page knows about call events in this app session.
    private var statusText: String {
        if let lastEvent = model.lastCallEventReceivedAt {
            return "Last call event received this session: \(RelativeTime.describe(lastEvent))"
        }
        if model.pairedDevices.contains(where: { $0.status == .connected }) {
            return "No call events received in this session"
        }
        return "No paired phone is connected — no call events can arrive"
    }

    /// The symbol that goes with the status.
    private var statusSymbol: String {
        if model.lastCallEventReceivedAt != nil {
            return "antenna.radiowaves.left.and.right"
        }
        if model.pairedDevices.contains(where: { $0.status == .connected }) {
            return "clock"
        }
        return "wifi.slash"
    }
}

/// One call in the list.
private struct CallRow: View {
    @Environment(AppModel.self) private var model
    let call: CallRecord

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(call.title)
                    .font(.headline)
                Text(label)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if call.deviceId.isEmpty == false {
                    Text(model.deviceName(for: call.deviceId))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: Space.md)
            Text(RelativeTime.describe(call.date))
                .font(.caption)
                .foregroundStyle(.tertiary)
            if call.kind == "ringing", call.isActive {
                Button("Mute Ringer") { model.muteRinger(deviceId: call.deviceId) }
                    .disabled(!phoneIsConnected)
                    .help(phoneIsConnected
                          ? "Ask the phone to mute its ringer"
                          : "The phone that reported this call is not connected")
            }
            if call.number.isEmpty == false {
                Button("Call") { model.call(call.number) }
                    .help("Call this number on the Mac")
            }
        }
        .padding(.vertical, Space.xs)
    }

    /// Whether the phone that reported this call can receive the mute request.
    private var phoneIsConnected: Bool {
        model.pairedDevices.first { $0.id == call.deviceId }?.status == .connected
    }

    /// The symbol that says how the call went.
    private var symbol: String {
        switch call.kind {
        case "ringing": "phone.ring"
        case "answered": "phone.fill"
        case "missed": "phone.down"
        default: "phone.down"
        }
    }

    /// The color of the symbol.
    private var tint: Color {
        switch call.kind {
        case "ringing": Palette.accentText
        case "answered": .secondary
        case "missed": .red
        default: .secondary
        }
    }

    /// The line under the name.
    private var label: String {
        switch call.kind {
        case "ringing": "Ringing"
        case "answered": "Answered"
        case "missed": "Missed"
        case "ended": "Ended"
        default: call.kind
        }
    }
}
