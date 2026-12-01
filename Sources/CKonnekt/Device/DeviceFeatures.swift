import CKonnektKit
import Foundation
import SwiftUI

/// What CKonnekt can do with a phone, and what the phone says it can.
///
/// This is the answer to KDE Connect's plugin page. KDE Connect can switch
/// a plugin on the phone; CKonnekt cannot, so it says what the phone has
/// said that it has, and what to do when it does not.
///
/// The phone says in its identity packet which packets it takes and which
/// it sends. Every feature names the packets it needs, so the answer comes
/// from what the phone said and not from what the app hopes.
///
/// The answer is what the phone's app has, not what the phone may do right
/// now. A plugin that is switched off, or a permission that is missing, is
/// still on the list, so the sheet says that too and does not promise more
/// than the phone's own answer.
enum DeviceFeature: String, CaseIterable, Identifiable {
    case calls
    case clipboard
    case notifications
    case textMessages
    case contacts
    case files
    case phoneFiles
    case remoteInput
    case mediaKeys
    case locate
    case ping

    var id: String { rawValue }

    /// The name of the feature.
    var title: String {
        switch self {
        case .calls: "Calls"
        case .clipboard: "Clipboard"
        case .notifications: "Notifications"
        case .textMessages: "Text messages"
        case .contacts: "Contacts"
        case .files: "Files"
        case .phoneFiles: "Phone files"
        case .remoteInput: "Remote input"
        case .mediaKeys: "Media keys"
        case .locate: "Locate the phone"
        case .ping: "Ping"
        }
    }

    /// The symbol that shows the feature.
    var symbol: String {
        switch self {
        case .calls: "phone.down"
        case .clipboard: "doc.on.clipboard"
        case .notifications: "bell"
        case .textMessages: "message"
        case .contacts: "person.crop.circle"
        case .files: "folder"
        case .phoneFiles: "internaldrive"
        case .remoteInput: "cursorarrow.rays"
        case .mediaKeys: "speaker.wave.2"
        case .locate: "bell.badge"
        case .ping: "antenna.radiowaves.left.and.right"
        }
    }

    /// What the feature does, in one line.
    var detail: String {
        switch self {
        case .calls:
            "The phone reports the calls that come in, and can mute its ringer."
        case .clipboard:
            "What you copy on the phone arrives here, and what you copy here can be sent to it."
        case .notifications:
            "The phone's alerts are recorded here and shown in Notification Center."
        case .textMessages:
            "The phone's texts can be read here, and a new text can be written from here."
        case .contacts:
            "The phone's contacts and their photos arrive here."
        case .files:
            "Files can be sent to the phone and received from it."
        case .phoneFiles:
            "The folders on the phone can be browsed here."
        case .remoteInput:
            "The phone can drive the pointer and the keyboard of this Mac."
        case .mediaKeys:
            "The phone's media keys can play and pause what this Mac is playing."
        case .locate:
            "The phone can be made to ring, so it can be found in the room."
        case .ping:
            "The phone's ping shows up here, and the Mac can ping the phone from the menus."
        }
    }

    /// The plugin that has the feature on the phone.
    ///
    /// The name is the one the phone itself uses, so the person can look for
    /// it in the phone's own settings.
    var plugin: String {
        switch self {
        case .calls: "Telephony"
        case .clipboard: "Clipboard"
        case .notifications: "Receive Notifications"
        case .textMessages: "SMS"
        case .contacts: "Contacts"
        case .files: "Share"
        case .phoneFiles: "SFTP"
        case .remoteInput: "Remote Input"
        case .mediaKeys: "Media Control"
        case .locate: "Find my Phone"
        case .ping: "Ping"
        }
    }

    /// What to do when the phone does not have the feature.
    ///
    /// The phone's app does not carry the plugin at all, so there is nothing
    /// to switch on there. A newer KDE Connect carries it.
    func advice(for device: LiveDevice) -> String {
        let kind = DeviceKind(rawType: device.type).title.lowercased()
        // The name of the app is held together, so a line never breaks in
        // the middle of it.
        return "The \(kind) does not have the \(plugin) plugin. Update KDE\u{00A0}Connect on the \(kind)."
    }

    /// The packets the phone has to have for this feature.
    var needs: [Capability] {
        switch self {
        case .calls: [.sends(.telephony)]
        case .clipboard: [.sends(.clipboard), .takes(.clipboard)]
        case .notifications: [.sends(.notification)]
        case .textMessages: [.sends(.smsMessages), .takes(.smsRequest)]
        case .contacts: [.takes(.contactsRequestAllUIDsTimestamps)]
        case .files: [.takes(.shareRequest), .sends(.shareRequest)]
        case .phoneFiles: [.takes(.sftpRequest)]
        case .remoteInput: [.sends(.mousepadRequest)]
        case .mediaKeys: [.sends(.mprisRequest)]
        case .locate: [.takes(.findMyPhone)]
        case .ping: [.sends(.ping), .takes(.ping)]
        }
    }

    /// What the phone says about this feature.
    ///
    /// A phone that has not said yet has not said that it cannot either, so
    /// the answer then is "waiting" and not "not advertised".
    func state(for device: LiveDevice) -> FeatureState {
        guard device.hasAdvertisedCapabilities else { return .waiting }
        let advertised = needs.allSatisfy { $0.isAdvertised(by: device) }
        return advertised ? .advertised : .notAdvertised
    }
}

/// One packet the phone has to have for a feature.
enum Capability {
    /// The phone sends this kind of packet to the Mac.
    case sends(NetworkPacket.PacketType)
    /// The phone takes this kind of packet from the Mac.
    case takes(NetworkPacket.PacketType)

    /// True when the phone says it has this packet.
    func isAdvertised(by device: LiveDevice) -> Bool {
        switch self {
        case .sends(let type): device.outgoingCapabilities.contains(type.rawValue)
        case .takes(let type): device.incomingCapabilities.contains(type.rawValue)
        }
    }
}

/// What the phone says about a feature.
enum FeatureState {
    /// The phone says its app has the feature.
    case advertised
    /// The phone does not say its app has the feature.
    case notAdvertised
    /// The phone has not said yet.
    case waiting

    /// The word that says the state.
    var title: String {
        switch self {
        case .advertised: "Advertised"
        case .notAdvertised: "Not advertised"
        case .waiting: "Waiting"
        }
    }

    /// The symbol that goes with the state.
    var symbol: String {
        switch self {
        case .advertised: "checkmark.circle.fill"
        case .notAdvertised: "exclamationmark.triangle.fill"
        case .waiting: "minus.circle"
        }
    }

    /// The color of the symbol.
    ///
    /// The word beside it is written in the full ink, so the color is a mark
    /// and not the only thing that carries the meaning.
    var color: Color {
        switch self {
        case .advertised: Palette.accent
        case .notAdvertised: .orange
        case .waiting: .secondary
        }
    }
}
