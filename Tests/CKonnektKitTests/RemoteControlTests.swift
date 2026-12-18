import Foundation
import Testing

@testable import CKonnektKit

@Suite("Remote control protocol")
struct RemoteControlProtocolTests {
    @Test("The advertised capabilities expose the three phone controls")
    func capabilities() {
        #expect(NetworkPacket.incomingCapabilities.contains(NetworkPacket.PacketType.presenter.rawValue))
        #expect(NetworkPacket.incomingCapabilities.contains(NetworkPacket.PacketType.mousepadRequest.rawValue))
        #expect(NetworkPacket.incomingCapabilities.contains(NetworkPacket.PacketType.mprisRequest.rawValue))

        #expect(NetworkPacket.outgoingCapabilities.contains(NetworkPacket.PacketType.mousepadKeyboardState.rawValue))
        #expect(NetworkPacket.outgoingCapabilities.contains(NetworkPacket.PacketType.mpris.rawValue))

        let identity = DeviceIdentity(
            id: String(repeating: "a", count: 32),
            name: "My Mac"
        ).secureIdentityPacket()
        #expect(identity.strings("incomingCapabilities")?.contains("kdeconnect.mousepad.request") == true)
        #expect(identity.strings("incomingCapabilities")?.contains("kdeconnect.presenter") == true)
        #expect(identity.strings("incomingCapabilities")?.contains("kdeconnect.mpris.request") == true)
        #expect(identity.strings("outgoingCapabilities")?.contains("kdeconnect.mousepad.keyboardstate") == true)
        #expect(identity.strings("outgoingCapabilities")?.contains("kdeconnect.mpris") == true)
    }

    @Test("A remote pointer movement keeps its fractional delta")
    func remoteMovement() throws {
        let packet = NetworkPacket(type: .mousepadRequest, body: [
            "dx": .number(12.5),
            "dy": .number(-3.25),
        ])

        let request = try #require(RemoteInputRequest.parse(packet))
        #expect(request.deltaX == 12.5)
        #expect(request.deltaY == -3.25)
        #expect(request.absoluteX == nil)
        #expect(request.absoluteY == nil)
        #expect(request.key == nil)
        #expect(request.specialKey == nil)
        #expect(request.modifiers == KeyboardModifiers())
    }

    @Test("An absolute pointer position is used when no movement is present")
    func absolutePointerDestination() throws {
        let request = try #require(RemoteInputRequest.parse(NetworkPacket(
            type: .mousepadRequest,
            body: ["x": .number(400), "y": .number(250)]
        )))
        let destination = request.pointerDestination(from: RemotePointerPosition(x: 10, y: 20))
        #expect(destination == RemotePointerPosition(x: 400, y: 250))
    }

    @Test("Relative pointer movement wins over an absolute position")
    func relativePointerDestination() throws {
        let request = try #require(RemoteInputRequest.parse(NetworkPacket(
            type: .mousepadRequest,
            body: [
                "dx": .number(12.5),
                "dy": .number(-3.25),
                "x": .number(400),
                "y": .number(250),
            ]
        )))
        let destination = request.pointerDestination(from: RemotePointerPosition(x: 10, y: 20))
        #expect(destination == RemotePointerPosition(x: 22, y: 17))
    }

    @Test("Remote pointer actions and absolute coordinates are read")
    func remotePointerActions() throws {
        let packet = NetworkPacket(type: .mousepadRequest, body: [
            "x": .number(400),
            "y": .number(250),
            "singleclick": .bool(true),
            "scroll": .bool(true),
            "dx": .number(2),
            "dy": .number(3),
        ])

        let request = try #require(RemoteInputRequest.parse(packet))
        #expect(request.absoluteX == 400)
        #expect(request.absoluteY == 250)
        #expect(request.singleClick)
        #expect(request.scroll)
        #expect(request.deltaX == 2)
        #expect(request.deltaY == 3)
    }

    @Test("Remote text and modifier flags are read")
    func remoteKeyboard() throws {
        let packet = NetworkPacket(type: .mousepadRequest, body: [
            "key": .string("+"),
            "ctrl": .bool(true),
            "shift": .bool(true),
            "super": .bool(true),
        ])

        let request = try #require(RemoteInputRequest.parse(packet))
        #expect(request.key == "+")
        #expect(request.modifiers.control)
        #expect(request.modifiers.shift)
        #expect(request.modifiers.command)
        #expect(request.modifiers.option == false)
    }

    @Test("Remote keyboard delivery keeps text and shortcuts distinct")
    func keyboardDelivery() {
        let plain = RemoteInputRequest(key: "hello")
        #expect(plain.keyboardDelivery == .text("hello"))

        let shortcut = RemoteInputRequest(
            key: "c",
            modifiers: KeyboardModifiers(control: true)
        )
        #expect(shortcut.keyboardDelivery == .shortcut(
            "c",
            modifiers: KeyboardModifiers(control: true)
        ))

        let special = RemoteInputRequest(
            key: "ignored",
            specialKey: RemoteInputSpecialKey.enter.rawValue,
            modifiers: KeyboardModifiers(command: true)
        )
        #expect(special.keyboardDelivery == .specialKey(
            .enter,
            modifiers: KeyboardModifiers(command: true)
        ))

        let presenterFullscreen = RemoteInputRequest(
            specialKey: RemoteInputSpecialKey.f5.rawValue
        )
        #expect(presenterFullscreen.keyboardDelivery == .presentationFullscreen)
    }

    @Test("Modifier order and special modifier keys are stable")
    func modifierKeys() {
        let modifiers = KeyboardModifiers(
            control: true,
            option: true,
            shift: true,
            command: true
        )
        #expect(modifiers.active == [.control, .option, .shift, .command])
        #expect(KeyboardModifiers().isEmpty)
        #expect(RemoteInputSpecialKey.command.keyboardModifier == .command)
        #expect(RemoteInputSpecialKey.control.keyboardModifier == .control)
        #expect(RemoteInputSpecialKey.enter.keyboardModifier == nil)
    }

    @Test("KDE special key numbers map to macOS keys")
    func specialKeys() throws {
        #expect(RemoteInputSpecialKey(rawValue: 3)?.macVirtualKeyCode == 36)
        #expect(RemoteInputSpecialKey(rawValue: 8)?.macVirtualKeyCode == 116)
        #expect(RemoteInputSpecialKey(rawValue: 9)?.macVirtualKeyCode == 121)
        #expect(RemoteInputSpecialKey(rawValue: 14)?.macVirtualKeyCode == 53)
        #expect(RemoteInputSpecialKey(rawValue: 25)?.macVirtualKeyCode == 96)
        #expect(RemoteInputSpecialKey(rawValue: 32)?.macVirtualKeyCode == 111)
        #expect(RemoteInputSpecialKey(rawValue: 15)?.macVirtualKeyCode == nil)
        #expect(RemoteInputSpecialKey(rawValue: 16)?.macVirtualKeyCode == nil)

        let request = try #require(RemoteInputRequest.parse(NetworkPacket(
            type: .mousepadRequest,
            body: ["specialKey": .number(15), "key": .string("x")]
        )))
        #expect(request.validSpecialKey == .printScreen)
        #expect(request.isKeyboardRequest)
    }

    @Test("Presenter movement and stop are read")
    func presenter() throws {
        let movement = try #require(PresenterRequest.parse(NetworkPacket(
            type: .presenter,
            body: ["dx": .number(0.01), "dy": .number(-0.02)]
        )))
        #expect(movement.deltaX == 0.01)
        #expect(movement.deltaY == -0.02)
        #expect(movement.stop == false)

        let stop = try #require(PresenterRequest.parse(NetworkPacket(
            type: .presenter,
            body: ["stop": .bool(true)]
        )))
        #expect(stop.stop)
    }

    @Test("A multimedia request keeps its player and action")
    func multimediaRequest() throws {
        let packet = NetworkPacket(type: .mprisRequest, body: [
            "player": .string(RemoteControlPackets.currentPlayerName),
            "action": .string("PlayPause"),
            "requestNowPlaying": .bool(true),
            "requestVolume": .bool(true),
        ])

        let request = try #require(MultimediaControlRequest.parse(packet))
        #expect(request.player == RemoteControlPackets.currentPlayerName)
        #expect(request.action == .playPause)
        #expect(request.requestNowPlaying)
        #expect(request.requestVolume)
        #expect(request.requestPlayerList == false)
    }

    @Test("An unknown media player gets the list and nothing else")
    func unknownMediaPlayerPlan() {
        let request = MultimediaControlRequest(
            player: "Another Player",
            requestNowPlaying: true,
            requestVolume: true
        )
        let plan = RemoteControlPackets.mediaControlPlan(for: request)
        #expect(plan.steps.count == 1)
        guard let first = plan.steps.first,
              case .playerList(let packet) = first
        else {
            Issue.record("The first step was not the player list")
            return
        }
        #expect(packet.strings("playerList") == [RemoteControlPackets.currentPlayerName])
    }

    @Test("A current media player gets its requested status")
    func currentMediaPlayerPlan() {
        let request = MultimediaControlRequest(
            player: RemoteControlPackets.currentPlayerName,
            requestNowPlaying: true,
            requestVolume: true
        )
        let plan = RemoteControlPackets.mediaControlPlan(for: request)
        #expect(plan.steps.count == 1)
        guard let first = plan.steps.first,
              case .status(let packet) = first
        else {
            Issue.record("The first step was not the player status")
            return
        }
        #expect(packet.string("player") == RemoteControlPackets.currentPlayerName)
        #expect(packet.int("volume") == -1)
        #expect(packet.bool("canPlay") == true)
    }

    @Test("A media player list request always gets the list")
    func mediaPlayerListPlan() {
        let request = MultimediaControlRequest(requestPlayerList: true)
        let plan = RemoteControlPackets.mediaControlPlan(for: request)
        #expect(plan.steps.count == 1)
        guard let first = plan.steps.first,
              case .playerList(let packet) = first
        else {
            Issue.record("The first step was not the player list")
            return
        }
        #expect(packet.strings("playerList") == [RemoteControlPackets.currentPlayerName])
    }

    @Test("The media answer keeps the KDE Connect response order")
    func mediaResponseOrder() {
        let request = MultimediaControlRequest(
            player: RemoteControlPackets.currentPlayerName,
            action: .next,
            requestPlayerList: true,
            requestNowPlaying: true
        )
        let plan = RemoteControlPackets.mediaControlPlan(for: request)
        guard plan.steps.count == 3 else {
            Issue.record("The media answer did not have three steps")
            return
        }

        guard case .playerList(let list) = plan.steps[0] else {
            Issue.record("The player list was not first")
            return
        }
        #expect(list.strings("playerList") == [RemoteControlPackets.currentPlayerName])

        guard case .action(let action) = plan.steps[1] else {
            Issue.record("The action was not second")
            return
        }
        #expect(action == .next)

        guard case .status(let status) = plan.steps[2] else {
            Issue.record("The status was not last")
            return
        }
        #expect(status.string("player") == RemoteControlPackets.currentPlayerName)
    }

    @Test("The keyboard state packet says whether keys are available")
    func keyboardStatePacket() {
        let available = RemoteControlPackets.keyboardState(isAvailable: true)
        #expect(available.type == NetworkPacket.PacketType.mousepadKeyboardState.rawValue)
        #expect(available.bool("state") == true)

        let unavailable = RemoteControlPackets.keyboardState(isAvailable: false)
        #expect(unavailable.bool("state") == false)
    }

    @Test("The media player list names the current player")
    func playerListPacket() {
        let packet = RemoteControlPackets.mediaPlayerList()
        #expect(packet.type == NetworkPacket.PacketType.mpris.rawValue)
        #expect(packet.strings("playerList") == [RemoteControlPackets.currentPlayerName])
        #expect(packet.string("fallbackPlayer") == RemoteControlPackets.currentPlayerName)
        #expect(packet.bool("supportAlbumArtPayload") == false)
    }

    @Test("The media player status has the capabilities the phone needs")
    func playerStatusPacket() {
        let packet = RemoteControlPackets.mediaPlayerStatus(volume: -1)
        #expect(packet.type == NetworkPacket.PacketType.mpris.rawValue)
        #expect(packet.string("player") == RemoteControlPackets.currentPlayerName)
        #expect(packet.int("pos") == 0)
        #expect(packet.bool("isPlaying") == false)
        #expect(packet.bool("canPlay") == true)
        #expect(packet.bool("canPause") == false)
        #expect(packet.bool("canGoNext") == true)
        #expect(packet.bool("canGoPrevious") == true)
        #expect(packet.bool("canSeek") == false)
        #expect(packet.int("volume") == -1)
    }
}
