import Foundation

/// One of the modifier keys that can travel with a remote key press.
public enum KeyboardModifier: String, Sendable, Equatable, CaseIterable {
    case control
    case option
    case shift
    case command
}

/// The modifier keys that can travel with a remote key press.
public struct KeyboardModifiers: Sendable, Equatable {
    public var control: Bool
    public var option: Bool
    public var shift: Bool
    /// The Command key. KDE calls it `super` on the wire.
    public var command: Bool

    public init(control: Bool = false, option: Bool = false, shift: Bool = false, command: Bool = false) {
        self.control = control
        self.option = option
        self.shift = shift
        self.command = command
    }

    /// The modifiers that are held, in a stable order.
    public var active: [KeyboardModifier] {
        KeyboardModifier.allCases.filter { modifier in
            switch modifier {
            case .control: control
            case .option: option
            case .shift: shift
            case .command: command
            }
        }
    }

    /// True when no modifier is held.
    public var isEmpty: Bool {
        active.isEmpty
    }
}

/// A pointer position in global macOS screen coordinates.
public struct RemotePointerPosition: Sendable, Equatable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// One remote pointer or keyboard request from the phone.
///
/// The packet can describe a relative move, an absolute position, a mouse
/// button, a scroll, or text. The phone sends one of these at a time, except
/// that a key may also carry modifier flags.
public struct RemoteInputRequest: Sendable, Equatable {
    /// The relative horizontal movement.
    public let deltaX: Double?
    /// The relative vertical movement.
    public let deltaY: Double?
    /// The absolute horizontal pointer position.
    public let absoluteX: Double?
    /// The absolute vertical pointer position.
    public let absoluteY: Double?
    public let singleClick: Bool
    public let doubleClick: Bool
    public let middleClick: Bool
    public let rightClick: Bool
    public let singleHold: Bool
    public let singleRelease: Bool
    public let scroll: Bool
    /// Text to type. A presenter button such as Command-Plus sends one
    /// character this way.
    public let key: String?
    /// KDE's numeric code for a key that has no text of its own.
    public let specialKey: Int?
    public let modifiers: KeyboardModifiers

    public init(
        deltaX: Double? = nil,
        deltaY: Double? = nil,
        absoluteX: Double? = nil,
        absoluteY: Double? = nil,
        singleClick: Bool = false,
        doubleClick: Bool = false,
        middleClick: Bool = false,
        rightClick: Bool = false,
        singleHold: Bool = false,
        singleRelease: Bool = false,
        scroll: Bool = false,
        key: String? = nil,
        specialKey: Int? = nil,
        modifiers: KeyboardModifiers = KeyboardModifiers()
    ) {
        self.deltaX = deltaX
        self.deltaY = deltaY
        self.absoluteX = absoluteX
        self.absoluteY = absoluteY
        self.singleClick = singleClick
        self.doubleClick = doubleClick
        self.middleClick = middleClick
        self.rightClick = rightClick
        self.singleHold = singleHold
        self.singleRelease = singleRelease
        self.scroll = scroll
        self.key = key
        self.specialKey = specialKey
        self.modifiers = modifiers
    }

    /// Reads a remote input request from a packet.
    public static func parse(_ packet: NetworkPacket) -> RemoteInputRequest? {
        guard packet.type == NetworkPacket.PacketType.mousepadRequest.rawValue else { return nil }
        let text = packet.string("key").flatMap { $0.isEmpty ? nil : $0 }
        return RemoteInputRequest(
            deltaX: packet.double("dx"),
            deltaY: packet.double("dy"),
            absoluteX: packet.double("x"),
            absoluteY: packet.double("y"),
            singleClick: packet.bool("singleclick") == true,
            doubleClick: packet.bool("doubleclick") == true,
            middleClick: packet.bool("middleclick") == true,
            rightClick: packet.bool("rightclick") == true,
            singleHold: packet.bool("singlehold") == true,
            singleRelease: packet.bool("singlerelease") == true,
            scroll: packet.bool("scroll") == true,
            key: text,
            specialKey: packet.int("specialKey"),
            modifiers: KeyboardModifiers(
                control: packet.bool("ctrl") == true,
                option: packet.bool("alt") == true,
                shift: packet.bool("shift") == true,
                command: packet.bool("super") == true
            )
        )
    }

    /// The special key named by the packet, when it is one of KDE's codes.
    public var validSpecialKey: RemoteInputSpecialKey? {
        guard let specialKey else { return nil }
        return RemoteInputSpecialKey(rawValue: specialKey)
    }

    /// Works out where the pointer should end up.
    ///
    /// Relative movement wins over an absolute position, as it does in KDE
    /// Connect. Deltas are truncated to whole pixels before they are added.
    /// A packet with no movement at all returns nil.
    public func pointerDestination(from current: RemotePointerPosition) -> RemotePointerPosition? {
        let deltaX = Self.wholePixels(deltaX)
        let deltaY = Self.wholePixels(deltaY)
        if deltaX != 0 || deltaY != 0 {
            return RemotePointerPosition(
                x: current.x + Double(deltaX),
                y: current.y + Double(deltaY)
            )
        }
        if absoluteX != nil || absoluteY != nil {
            return RemotePointerPosition(
                x: absoluteX ?? current.x,
                y: absoluteY ?? current.y
            )
        }
        return nil
    }

    /// Converts one movement value to whole pixels without trapping on an
    /// extreme number from the network.
    private static func wholePixels(_ value: Double?) -> Int64 {
        guard let value, value.isFinite else { return 0 }
        let whole = value < 0 ? value.rounded(.up) : value.rounded(.down)
        if whole <= Double(Int64.min) { return Int64.min }
        if whole >= Double(Int64.max) { return Int64.max }
        return Int64(whole)
    }

    /// True when this packet asks for a key press rather than pointer input.
    public var isKeyboardRequest: Bool {
        key != nil || validSpecialKey != nil
    }

    /// How the request should be delivered to macOS.
    ///
    /// Plain text can use a Unicode event, which preserves every character.
    /// A modified key must use the keyboard's native virtual key so that
    /// macOS applications recognize it as a shortcut.
    public var keyboardDelivery: RemoteKeyboardDelivery? {
        if validSpecialKey == .f5 {
            // The stock Android Presenter uses F5 for its Fullscreen action.
            // macOS presentation software uses Option-Command-P instead, so
            // the semantic action is carried to the app-side event bridge.
            return .presentationFullscreen
        }
        if let validSpecialKey {
            return .specialKey(validSpecialKey, modifiers: modifiers)
        }
        guard let key else { return nil }
        if modifiers.isEmpty {
            return .text(key)
        }
        return .shortcut(key, modifiers: modifiers)
    }
}

/// The keyboard delivery chosen for one remote input request.
public enum RemoteKeyboardDelivery: Sendable, Equatable {
    /// Ordinary text, delivered without changing the active keyboard layout.
    case text(String)
    /// Text with modifiers, delivered as a native keyboard shortcut.
    case shortcut(String, modifiers: KeyboardModifiers)
    /// One of KDE Connect's numbered special keys.
    case specialKey(RemoteInputSpecialKey, modifiers: KeyboardModifiers)
    /// The Presenter's Fullscreen action, adapted to a macOS presentation.
    case presentationFullscreen
}

/// The special keys KDE Connect can send without a character.
///
/// The numbers are part of the protocol. The macOS virtual key codes are
/// used by the local event bridge.
public enum RemoteInputSpecialKey: Int, Sendable, CaseIterable {
    case delete = 1
    case tab = 2
    case enter = 3
    case left = 4
    case up = 5
    case right = 6
    case down = 7
    case pageUp = 8
    case pageDown = 9
    case home = 10
    case end = 11
    case numericEnter = 12
    case forwardDelete = 13
    case escape = 14
    case printScreen = 15
    case scrollLock = 16
    case control = 17
    case option = 18
    case shift = 19
    case command = 20
    case f1 = 21
    case f2 = 22
    case f3 = 23
    case f4 = 24
    case f5 = 25
    case f6 = 26
    case f7 = 27
    case f8 = 28
    case f9 = 29
    case f10 = 30
    case f11 = 31
    case f12 = 32

    /// The modifier represented by this special key, when it is one.
    public var keyboardModifier: KeyboardModifier? {
        switch self {
        case .control: .control
        case .option: .option
        case .shift: .shift
        case .command: .command
        default: nil
        }
    }

    /// The matching key code on macOS, or nil when macOS has no direct
    /// equivalent for the KDE key.
    public var macVirtualKeyCode: UInt16? {
        switch self {
        case .delete: 51
        case .tab: 48
        case .enter, .numericEnter: 36
        case .left: 123
        case .up: 126
        case .right: 124
        case .down: 125
        case .pageUp: 116
        case .pageDown: 121
        case .home: 115
        case .end: 119
        case .forwardDelete: 117
        case .escape: 53
        case .printScreen, .scrollLock: nil
        case .control: 59
        case .option: 58
        case .shift: 56
        case .command: 55
        case .f1: 122
        case .f2: 120
        case .f3: 99
        case .f4: 118
        case .f5: 96
        case .f6: 97
        case .f7: 98
        case .f8: 100
        case .f9: 101
        case .f10: 109
        case .f11: 103
        case .f12: 111
        }
    }
}

/// One movement of the presentation pointer.
public struct PresenterRequest: Sendable, Equatable {
    public let deltaX: Double
    public let deltaY: Double
    /// True when the phone stopped moving the pointer.
    public let stop: Bool

    public init(deltaX: Double = 0, deltaY: Double = 0, stop: Bool = false) {
        self.deltaX = deltaX
        self.deltaY = deltaY
        self.stop = stop
    }

    /// Reads a presenter request from a packet.
    public static func parse(_ packet: NetworkPacket) -> PresenterRequest? {
        guard packet.type == NetworkPacket.PacketType.presenter.rawValue else { return nil }
        return PresenterRequest(
            deltaX: packet.double("dx") ?? 0,
            deltaY: packet.double("dy") ?? 0,
            stop: packet.bool("stop") == true
        )
    }
}

/// The multimedia commands the phone can ask the Mac to carry out.
public enum MultimediaControlAction: String, Sendable {
    case play = "Play"
    case pause = "Pause"
    case playPause = "PlayPause"
    case next = "Next"
    case previous = "Previous"
    case fastForward = "FastForward"
    case rewind = "Rewind"
    case stop = "Stop"
}

/// One request for the Mac's media player.
public struct MultimediaControlRequest: Sendable, Equatable {
    /// The player the phone wants to control.
    public let player: String?
    public let action: MultimediaControlAction?
    public let requestPlayerList: Bool
    public let requestNowPlaying: Bool
    public let requestVolume: Bool
    /// A requested playback position, in milliseconds.
    public let setPosition: Int?
    /// A requested volume, from 0 to 100.
    public let setVolume: Int?

    public init(
        player: String? = nil,
        action: MultimediaControlAction? = nil,
        requestPlayerList: Bool = false,
        requestNowPlaying: Bool = false,
        requestVolume: Bool = false,
        setPosition: Int? = nil,
        setVolume: Int? = nil
    ) {
        self.player = player
        self.action = action
        self.requestPlayerList = requestPlayerList
        self.requestNowPlaying = requestNowPlaying
        self.requestVolume = requestVolume
        self.setPosition = setPosition
        self.setVolume = setVolume
    }

    /// Reads a multimedia request from a packet.
    public static func parse(_ packet: NetworkPacket) -> MultimediaControlRequest? {
        guard packet.type == NetworkPacket.PacketType.mprisRequest.rawValue else { return nil }
        return MultimediaControlRequest(
            player: packet.string("player"),
            action: packet.string("action").flatMap(MultimediaControlAction.init(rawValue:)),
            requestPlayerList: packet.bool("requestPlayerList") == true,
            requestNowPlaying: packet.bool("requestNowPlaying") == true,
            requestVolume: packet.bool("requestVolume") == true,
            setPosition: packet.int("SetPosition"),
            setVolume: packet.int("setVolume")
        )
    }
}

/// One step in the answer to a multimedia request.
///
/// KDE Connect expects the player list first, then the transport command,
/// and finally the player status. Keeping the steps in one ordered value
/// makes that contract visible and prevents the response order from drifting.
public enum MultimediaControlStep: Sendable, Equatable {
    case playerList(NetworkPacket)
    case action(MultimediaControlAction)
    case status(NetworkPacket)
}

/// The ordered answer to one multimedia request.
public struct MultimediaControlPlan: Sendable, Equatable {
    public let steps: [MultimediaControlStep]
}

/// The packets the Mac sends for the three remote-control features.
public enum RemoteControlPackets {
    /// The name Android shows for the Mac's system media keys.
    public static let currentPlayerName = "Current Player"

    /// Tells the phone that the Mac can receive remote keyboard input.
    public static func keyboardState(isAvailable: Bool) -> NetworkPacket {
        NetworkPacket(
            type: .mousepadKeyboardState,
            body: ["state": .bool(isAvailable)]
        )
    }

    /// Works out what a multimedia request should answer.
    ///
    /// A request for an unknown player gets the player list and nothing
    /// else. This lets the phone learn the exact name and try again.
    public static func mediaControlPlan(for request: MultimediaControlRequest) -> MultimediaControlPlan {
        let validPlayer = request.player == currentPlayerName
        var steps: [MultimediaControlStep] = []

        if request.requestPlayerList || validPlayer == false {
            steps.append(.playerList(mediaPlayerList()))
        }

        // An unknown player gets the list and nothing else. This lets the
        // phone learn the exact name and try again.
        guard validPlayer else {
            return MultimediaControlPlan(steps: steps)
        }

        if let action = request.action {
            steps.append(.action(action))
        }
        if request.requestNowPlaying || request.requestVolume {
            steps.append(.status(mediaPlayerStatus(volume: request.requestVolume ? -1 : nil)))
        }
        return MultimediaControlPlan(steps: steps)
    }

    /// Lists the media player that the system media keys control.
    public static func mediaPlayerList(playerName: String = currentPlayerName) -> NetworkPacket {
        NetworkPacket(
            type: .mpris,
            body: [
                "playerList": .array([.string(playerName)]),
                "fallbackPlayer": .string(playerName),
                "supportAlbumArtPayload": .bool(false),
            ]
        )
    }

    /// Describes the current media player to the phone.
    ///
    /// The Mac controls whichever app owns the media keys. It does not read
    /// that app's metadata, so the status tells the phone what actions are
    /// available without claiming that something is playing.
    public static func mediaPlayerStatus(
        playerName: String = currentPlayerName,
        volume: Int? = nil
    ) -> NetworkPacket {
        var body: [String: JSONValue] = [
            "player": .string(playerName),
            "pos": .number(0),
            "isPlaying": .bool(false),
            "canPause": .bool(false),
            "canStop": .bool(false),
            "canPlay": .bool(true),
            "canGoNext": .bool(true),
            "canGoPrevious": .bool(true),
            "canSeek": .bool(false),
        ]
        if let volume {
            body["volume"] = .number(Double(volume))
        }
        return NetworkPacket(type: .mpris, body: body)
    }
}
