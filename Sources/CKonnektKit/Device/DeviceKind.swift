import Foundation

/// The kind of device a peer is.
///
/// A KDE Connect peer says what it is in its identity packet: a phone, a
/// tablet, a computer, or a television. The app uses that to offer the
/// actions the device can actually carry out. A computer has no ringer, so
/// there is nothing to ring, and the icon beside the name is enough to say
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
    /// A peer that does not say what it is is unknown. Nothing proves that
    /// it cannot ring, so the actions it may have are kept.
    public init(rawType: String) {
        self = DeviceKind(rawValue: rawType.lowercased()) ?? .unknown
    }

    /// True when the device has a ringer that can be rung.
    ///
    /// A phone and a tablet do. A computer and a television do not.
    public var canRing: Bool {
        switch self {
        case .phone, .tablet, .unknown: true
        case .tv, .laptop, .desktop: false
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
}
