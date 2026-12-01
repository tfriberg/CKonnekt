import Foundation

/// The kind of device a peer is.
///
/// A KDE Connect peer says what it is in its identity packet: a phone, a
/// tablet, a computer, or a television. The app uses that to offer the
/// actions the device can actually carry out. A computer has no ringer, so
/// there is nothing to locate, and the icon beside the name is enough to say
/// which kind it is.
public enum DeviceKind: String, Sendable, CaseIterable, Equatable {
    case phone
    case tablet
    case tv
    case laptop
    case desktop
    case unknown

    /// Reads the kind from the `deviceType` a peer sends.
    ///
    /// A peer that does not say what it is is unknown. The kind is learned
    /// from the peer's announcement on the network, and from the identity it
    /// sends when the link comes up.
    public init(rawType: String) {
        self = DeviceKind(rawValue: rawType.lowercased()) ?? .unknown
    }

    /// True when the device has a ringer that can be rung.
    ///
    /// A phone and a tablet do. A computer and a television do not. A peer
    /// that has not said what it is is not assumed to have a ringer either:
    /// locating is a phone capability, and the kind is known as soon as the
    /// peer speaks, which is when the locate could work at all.
    public var canBeLocated: Bool {
        switch self {
        case .phone, .tablet: true
        case .tv, .laptop, .desktop, .unknown: false
        }
    }

    /// The symbol that shows the kind.
    public var symbol: String {
        switch self {
        case .phone: "iphone.gen3"
        case .tablet: "ipad"
        case .tv: "tv"
        case .laptop: "laptopcomputer"
        case .desktop: "desktopcomputer"
        case .unknown: "questionmark.circle"
        }
    }

    /// The word for the kind, as a person would say it.
    public var title: String {
        switch self {
        case .phone: "Phone"
        case .tablet: "Tablet"
        case .tv: "TV"
        case .laptop, .desktop: "Computer"
        case .unknown: "Device"
        }
    }

    /// The action a device card offers for a device in this state.
    ///
    /// A device that is offline gets a way back: the Mac does not keep
    /// trying a device it cannot reach, so the card offers to try it again.
    /// A device that is there gets the Locate action, when it has a ringer.
    public func action(for status: ConnectionManager.Device.Status) -> DeviceAction? {
        if status == .offline { return .reconnect }
        guard canBeLocated else { return nil }
        return .locate
    }
}

/// The action a device card offers.
public enum DeviceAction: String, Sendable, CaseIterable, Equatable {
    /// Locate the device, so it can be found in the room.
    case locate
    /// Try the device again, because it is offline.
    case reconnect
}
