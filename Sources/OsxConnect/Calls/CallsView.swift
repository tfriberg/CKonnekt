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
            Text("Only incoming calls reported while OsxConnect is running are shown. KDE Connect does not provide the phone's full call log.")
                .font(.caption)
                .foregroundStyle(.secondary)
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
            }
            Spacer(minLength: Space.md)
            Text(RelativeTime.describe(call.date))
                .font(.caption)
                .foregroundStyle(.tertiary)
            if call.number.isEmpty == false {
                Button("Call") { model.call(call.number) }
                    .help("Call this number on the Mac")
            }
        }
        .padding(.vertical, Space.xs)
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
