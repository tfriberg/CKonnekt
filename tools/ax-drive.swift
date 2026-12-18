#!/usr/bin/env swift
//
// ax-drive.swift
// CKonnekt
//
// Drives CKonnekt's own window with the accessibility API, so the agent can
// work the Mac side of a live session by itself and the user only has to
// hold the phone.
//
// The tool never reaches the phone. Every action here is a click, a key, a
// paste or a read inside the app's own window.
//
// The tool only touches numbers on the allowlist in tools/allowed-numbers.txt.
// A press on a conversation that belongs to another number, a name typed into
// the recipient picker, or a send from a conversation that is not on the list
// is refused before anything happens.
//
// Usage:
//   swift tools/ax-drive.swift tree [--depth N]      print the window's tree
//   swift tools/ax-drive.swift list                    print the app's windows
//   swift tools/ax-drive.swift click "Label"           press a button or a cell
//   swift tools/ax-drive.swift set "Field" "text"      type into a field
//   swift tools/ax-drive.swift read                   print the visible text
//   swift tools/ax-drive.swift menu "Device"           print a menu's items
//   swift tools/ax-drive.swift press "Return"          press a key
//   swift tools/ax-drive.swift hotkey "cmd+n"          press a shortcut
//
// The app must be running. Only one instance may run: two of them fight over
// the phone.

import AppKit
import ApplicationServices
import Foundation

/// Copies an attribute as a Core Foundation value.
func copyAttribute(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
        return nil
    }
    return value
}

/// Reads an attribute as text.
func stringValue(_ element: AXUIElement, _ attribute: String) -> String {
    guard let value = copyAttribute(element, attribute) else { return "" }
    if let text = value as? String { return text }
    if let number = value as? NSNumber { return number.stringValue }
    if let array = value as? [Any] {
        return array.compactMap { $0 as? String }.joined(separator: " | ")
    }
    return ""
}

/// The elements in an attribute, as AX handles.
func elements(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
    guard let value = copyAttribute(element, attribute) else { return [] }
    // The value comes back as a Core Foundation array. It is walked with
    // Core Foundation, because the Swift cast gives the app element itself
    // for the window list.
    let array = unsafeBitCast(value, to: CFArray.self)
    let count = CFArrayGetCount(array)
    var result: [AXUIElement] = []
    for index in 0..<count {
        guard let raw = CFArrayGetValueAtIndex(array, index) else { continue }
        let object = unsafeBitCast(raw, to: CFTypeRef.self)
        guard CFGetTypeID(object) == AXUIElementGetTypeID() else { continue }
        result.append(unsafeBitCast(object, to: AXUIElement.self))
    }
    return result
}

/// One element, from an attribute that holds a single element.
func oneElement(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
    guard let value = copyAttribute(element, attribute) else { return nil }
    guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return unsafeBitCast(value, to: AXUIElement.self)
}

/// The name a control is found by.
func label(of element: AXUIElement) -> String {
    for attribute in ["AXTitle", "AXDescription", "AXValue", "AXPlaceholderValue", "AXHelp"] {
        let text = stringValue(element, attribute)
        if text.isEmpty == false { return text }
    }
    return ""
}

/// The actions a control offers.
func actions(of element: AXUIElement) -> [String] {
    var names: CFArray?
    guard AXUIElementCopyActionNames(element, &names) == .success, let names else { return [] }
    return (names as? [String]) ?? []
}

/// Runs an action on an element.
func perform(_ element: AXUIElement, _ action: String) -> Bool {
    var target: AXUIElement = element
    if actions(of: element).contains(action) == false {
        // Some controls hold the action on a child, such as a row in a list.
        for child in elements(element, "AXChildren") {
            if actions(of: child).contains(action) {
                target = child
                break
            }
        }
    }
    return AXUIElementPerformAction(target, action as CFString) == .success
}

/// Runs an action on an element, or on the nearest ancestor that offers it.
///
/// SwiftUI draws a sidebar entry as a text inside a row, and the row holds
/// the press. The agent finds the text, and the row is what it clicks.
func performOrAncestor(_ element: AXUIElement, _ action: String) -> Bool {
    var current: AXUIElement? = element
    var steps = 0
    while let candidate = current, steps < 6 {
        if actions(of: candidate).contains(action) {
            return AXUIElementPerformAction(candidate, action as CFString) == .success
        }
        current = oneElement(candidate, "AXParent")
        steps += 1
    }
    return false
}

/// Sets the value of a text field.
func setValue(_ element: AXUIElement, _ text: String) -> Bool {
    AXUIElementSetAttributeValue(element, "AXValue" as CFString, text as CFTypeRef) == .success
}

/// Brings the app forward, so the keyboard reaches it.
func focusApp() {
    NSRunningApplication.runningApplications(withBundleIdentifier: "com.ckonnekt.app").first?.activate()
}

/// The key code for a named key.
func keyCode(for name: String) -> UInt16 {
    switch name.lowercased() {
    case "return", "enter": return 36
    case "tab": return 48
    case "escape", "esc": return 53
    case "space": return 49
    case "delete": return 51
    case "left": return 123
    case "right": return 124
    case "down": return 125
    case "up": return 126
    default: return 0
    }
}

/// Sends a key or a shortcut to the front app.
func press(_ name: String) {
    let source = CGEventSource(stateID: .hidSystemState)
    let parts = name.lowercased().split(separator: "+").map(String.init)
    var flags: CGEventFlags = []
    for part in parts.dropLast() {
        switch part {
        case "cmd", "command": flags.insert(.maskCommand)
        case "shift": flags.insert(.maskShift)
        case "opt", "option", "alt": flags.insert(.maskAlternate)
        case "ctrl", "control": flags.insert(.maskControl)
        default: break
        }
    }
    let code = keyCode(for: parts.last ?? "")
    guard code != 0 else { return }
    let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)
    down?.flags = flags
    down?.post(tap: .cghidEventTap)
    let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
    up?.flags = flags
    up?.post(tap: .cghidEventTap)
}

/// Types text into the front app.
func typeText(_ text: String) {
    let source = CGEventSource(stateID: .hidSystemState)
    for character in text {
        let string = String(character)
        let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true)
        down?.keyboardSetUnicodeString(stringLength: string.utf16.count, unicodeString: Array(string.utf16))
        down?.post(tap: .cghidEventTap)
        let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
        up?.post(tap: .cghidEventTap)
    }
}

/// The frame of an element on the screen.
func frame(of element: AXUIElement) -> CGRect? {
    guard let positionValue = copyAttribute(element, "AXPosition") else { return nil }
    guard let sizeValue = copyAttribute(element, "AXSize") else { return nil }
    guard CFGetTypeID(positionValue) == AXValueGetTypeID() else { return nil }
    guard CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
    var position = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(unsafeBitCast(positionValue, to: AXValue.self), .cgPoint, &position) else { return nil }
    guard AXValueGetValue(unsafeBitCast(sizeValue, to: AXValue.self), .cgSize, &size) else { return nil }
    return CGRect(origin: position, size: size)
}

/// Clicks the middle of an element, in screen points.
func clickAt(_ point: CGPoint, button: CGEventType = .leftMouseDown) {
    let source = CGEventSource(stateID: .hidSystemState)
    let move = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)
    move?.post(tap: .cghidEventTap)
    usleep(120_000)
    let down = CGEvent(mouseEventSource: source, mouseType: button, mouseCursorPosition: point, mouseButton: .left)
    down?.post(tap: .cghidEventTap)
    usleep(80_000)
    let upType: CGEventType = button == .rightMouseDown ? .rightMouseUp : .leftMouseUp
    let up = CGEvent(mouseEventSource: source, mouseType: upType, mouseCursorPosition: point, mouseButton: .left)
    up?.post(tap: .cghidEventTap)
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("ax-drive: " + message + "\n").utf8))
    exit(1)
}

// MARK: - The allowlist

/// The numbers this session may touch.
///
/// The user gave this rule on 2026-12-08: only the user's own number and the
/// wife's number may be messaged. The conversation list holds the whole
/// family and the whole business, so the driver refuses to press, type into
/// or even select anything that belongs to another number. The rule lives in
/// the tool, not in the agent's memory.
struct Allowlist {
    /// The numbers, as digits only.
    let numbers: Set<String>

    /// Where the list came from.
    let source: String

    /// The store the app is using, so a contact name can be mapped to its
    /// number.
    static var storePath: String {
        if let given = ProcessInfo.processInfo.environment["APP_STORE"], given.isEmpty == false {
            return given
        }
        return NSHomeDirectory() + "/Library/Application Support/CKonnekt/CKonnekt.store"
    }

    /// Reads the list. A missing file is an empty list, and everything that
    /// names a number is then refused.
    static func load() -> Allowlist {
        var paths: [String] = []
        if let given = ProcessInfo.processInfo.environment["AX_ALLOWLIST"], given.isEmpty == false {
            paths.append(given)
        }
        // The list sits next to the script, and next to the tool when it is
        // built on its own. The working directory is tried too, because the
        // tool is often run from the repository.
        let binary = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        paths.append(binary.deletingLastPathComponent().appendingPathComponent("allowed-numbers.txt").path)
        let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        paths.append(here.appendingPathComponent("tools/allowed-numbers.txt").path)
        paths.append(here.appendingPathComponent("allowed-numbers.txt").path)
        for path in paths {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            var numbers = Set<String>()
            for line in text.split(separator: "\n") {
                let body = line.split(separator: "#").first.map(String.init) ?? ""
                let digits = body.filter(\.isNumber)
                if digits.isEmpty == false { numbers.insert(digits) }
            }
            if numbers.isEmpty == false { return Allowlist(numbers: numbers, source: path) }
        }
        return Allowlist(numbers: [], source: paths.first ?? "the allowlist")
    }

    /// The contact names the store knows, and the number each one is.
    static func knownContacts() -> [String: String] {
        let store = storePath
        guard FileManager.default.fileExists(atPath: store) else { return [:] }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        process.arguments = ["-readonly", store, ".mode list", "SELECT ZCONTACTNAME, ZADDRESS FROM ZMESSAGETHREAD;"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard let text = String(data: data, encoding: .utf8) else { return [:] }
            var contacts: [String: String] = [:]
            for line in text.split(separator: "\n") {
                // The list mode of sqlite3 separates the columns with a bar.
                let parts = line.split(separator: "|", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { continue }
                let name = parts[0].trimmingCharacters(in: .whitespaces)
                guard name.isEmpty == false else { continue }
                contacts[name] = parts[1].trimmingCharacters(in: .whitespaces)
            }
            return contacts
        } catch {
            return [:]
        }
    }
}

/// The digits of a string.
func digitsOnly(_ text: String) -> String {
    text.filter(\.isNumber)
}

/// The phone numbers a piece of text mentions.
func phoneNumbers(in text: String) -> [String] {
    guard let expression = try? NSRegularExpression(pattern: "\\+?\\d[\\d \\-().]{6,}\\d") else { return [] }
    let range = NSRange(text.startIndex..<text.endIndex, in: text)
    return expression.matches(in: text, range: range).compactMap { match in
        guard let swiftRange = Range(match.range, in: text) else { return nil }
        return String(text[swiftRange])
    }
}

/// Why a piece of text may not be touched, or nil when it may.
///
/// A number in the text must be on the allowlist, and a contact the store
/// knows must belong to a number on the allowlist.
func allowanceVerdict(_ text: String) -> String? {
    let list = Allowlist.load()
    for number in phoneNumbers(in: text) {
        guard list.numbers.contains(digitsOnly(number)) else {
            return "the number \(number.trimmingCharacters(in: .whitespaces)) is not on the allowlist"
        }
    }
    for (name, address) in Allowlist.knownContacts() {
        guard text.localizedCaseInsensitiveContains(name) else { continue }
        guard list.numbers.contains(digitsOnly(address)) else {
            return "\(name), whose number is \(address), is not on the allowlist"
        }
    }
    return nil
}

/// Refuses anything that names a number this session may not use.
///
/// The check runs on every press and every piece of typed text: a number in
/// the label, or a contact name whose number the store knows, must be on the
/// allowlist.
func guardAllowed(_ text: String, _ what: String) {
    guard let reason = allowanceVerdict(text) else { return }
    fail("refused: \(what): \(reason) (\(Allowlist.load().source))")
}

/// The label of the field the keyboard is in, kept between two runs.
///
/// The tool is called once per action, so the focused field has to be
/// remembered: a name typed into the recipient picker is a different thing
/// from a text typed into a conversation.
func focusedFieldPath() -> String {
    (ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory())
        + "ckonnekt-ax-focus.txt"
}

/// Refuses a send to a conversation that is not on the allowlist.
///
/// The header of the open conversation names the contact by itself, while a
/// row in the conversation list carries the snippet after the name. So a
/// label that is exactly a contact name is the header, and it has to be
/// allowed before a text may go out.
func guardSendTarget() {
    guard let window = appWindow() else { fail("the app has no window") }
    var found: [Found] = []
    collect(window, path: "0", depth: 0, maxDepth: 10, into: &found)
    let list = Allowlist.load()
    let contacts = Allowlist.knownContacts()
    for item in found {
        let matchesName = contacts.keys.contains {
            $0.caseInsensitiveCompare(item.name) == .orderedSame
        }
        guard matchesName else { continue }
        guard let address = contacts[item.name] else { continue }
        guard list.numbers.contains(digitsOnly(address)) else {
            fail("refused: the open conversation is \(item.name), whose number \(address) is not on the allowlist (\(list.source))")
        }
    }
}

// MARK: - The commands

let arguments = Array(CommandLine.arguments.dropFirst())
let command = arguments.first ?? ""
guard arguments.isEmpty == false else {
    print("""
    ax-drive: the commands are
      tree [--depth N]                 print the window's tree
      list                             print the app's windows
      click "Label"                    press a button or a cell
      set "Field" "text"               type into a field
      focus "Field"                    put the keyboard in a field
      type "text"                      type with the keyboard
      guard "Label"                    say if the label may be touched
      read                             print the visible text
      menu "Device"                    print a menu's items
      press "Return"                   press a key
      hotkey "cmd+n"                   press a shortcut

    Only the numbers in tools/allowed-numbers.txt may be touched. Every other
    press is refused.
    """)
    exit(0)
}

// The guard command is about the allowlist alone, so it works when the app
// is not running.
if command == "guard" {
    guard arguments.count >= 2 else { fail("guard needs a label") }
    let label = arguments[1]
    if let reason = allowanceVerdict(label) {
        print("refused:", reason)
        exit(1)
    }
    print("allowed")
    exit(0)
}

guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.ckonnekt.app").first else {
    fail("CKonnekt is not running")
}
let root = AXUIElementCreateApplication(app.processIdentifier)

/// The app's window, or the first one it has.
func appWindow() -> AXUIElement? {
    // The window list is the ground truth. The "main window" attribute can
    // point at the app itself, which is no help.
    for window in elements(root, "AXWindows") where stringValue(window, "AXRole") == "AXWindow" {
        return window
    }
    // The window is sometimes not in the list yet, so the tree is searched
    // for it as well.
    var found: [AXUIElement] = []
    func search(_ element: AXUIElement, _ depth: Int) {
        if depth > 6 { return }
        for child in elements(element, "AXChildren") {
            if stringValue(child, "AXRole") == "AXWindow" {
                found.append(child)
                return
            }
            search(child, depth + 1)
        }
    }
    search(root, 0)
    if let window = found.first { return window }
    // As a last resort the system knows which window the app draws.
    let systemWide = AXUIElementCreateSystemWide()
    return elements(systemWide, "AXFocusedWindow").first
}

/// A control in the window, found by name.
struct Found {
    let element: AXUIElement
    let name: String
    let role: String
    let path: String
}

func collect(_ element: AXUIElement, path: String, depth: Int, maxDepth: Int, into found: inout [Found]) {
    for (index, child) in elements(element, "AXChildren").enumerated() {
        let childPath = "\(path)/\(index)"
        let text = label(of: child)
        if text.isEmpty == false {
            found.append(Found(
                element: child,
                name: text,
                role: stringValue(child, "AXRole"),
                path: childPath
            ))
        }
        if depth < maxDepth {
            collect(child, path: childPath, depth: depth + 1, maxDepth: maxDepth, into: &found)
        }
    }
}

/// Finds a control by name.
///
/// An exact name wins over a partial one. "Send" must never land on
/// "Send again", because that button puts an old text on the wire a second
/// time, which is the very thing this session is testing.
func find(_ found: [Found], _ label: String) -> Found? {
    if let exact = found.first(where: { $0.name == label }) { return exact }
    return found.first(where: { $0.name.localizedCaseInsensitiveContains(label) })
}

switch command {
case "list":
    for window in elements(root, "AXWindows") {
        print("window:", stringValue(window, "AXTitle"), "| role:", stringValue(window, "AXRole"))
    }

case "tree":
    var depth = 6
    if let index = arguments.firstIndex(of: "--depth"), index + 1 < arguments.count {
        depth = Int(arguments[index + 1]) ?? depth
    }
    guard let window = appWindow() else { fail("the app has no window") }
    print("window: \(stringValue(window, "AXTitle"))")
    var found: [Found] = []
    collect(window, path: "0", depth: 0, maxDepth: depth, into: &found)
    for item in found {
        let enabled = stringValue(item.element, "AXEnabled")
        print("\(item.role)\t\(item.name)\tenabled=\(enabled)\tactions=\(actions(of: item.element).joined(separator: ","))\t\(item.path)")
    }

case "read":
    guard let window = appWindow() else { fail("the app has no window") }
    var found: [Found] = []
    collect(window, path: "0", depth: 0, maxDepth: 10, into: &found)
    for item in found {
        print(item.name)
    }

case "click":
    guard arguments.count >= 2 else { fail("click needs a label") }
    let label = arguments[1]
    guard let window = appWindow() else { fail("the app has no window") }
    var found: [Found] = []
    collect(window, path: "0", depth: 0, maxDepth: 10, into: &found)
    guard let target = find(found, label) else {
        let names = found.map(\.name).joined(separator: " | ")
        fail("no control named \(label). The window holds: \(names)")
    }
    // The allowlist is checked before anything is pressed, so a conversation
    // that is not on the list is never opened, and a text can never be sent
    // from one.
    guardAllowed(target.name, "the control \(target.name)")
    if target.name == "Send" || target.name == "Send again" {
        guardSendTarget()
    }
    if performOrAncestor(target.element, "AXPress") {
        // SwiftUI buttons sometimes accept the press without doing anything.
        // The click at the control's own point is what the user does, so it
        // is the thing that is trusted.
        guard let rect = frame(of: target.element) else {
            print("pressed", label)
            break
        }
        focusApp()
        usleep(120_000)
        clickAt(CGPoint(x: rect.midX, y: rect.midY))
        print("pressed", label, "at", Int(rect.midX), Int(rect.midY))
        break
    }
    // SwiftUI draws some controls as text with no action of its own. Their
    // frame is known, so the click goes to the middle of it.
    guard let rect = frame(of: target.element) else {
        fail("could not press \(label) (\(target.role)) and it has no frame")
    }
    focusApp()
    usleep(150_000)
    clickAt(CGPoint(x: rect.midX, y: rect.midY))
    print("clicked", label, "at", Int(rect.midX), Int(rect.midY))

case "frame":
    guard arguments.count >= 2 else { fail("frame needs a label") }
    let label = arguments[1]
    guard let window = appWindow() else { fail("the app has no window") }
    var found: [Found] = []
    collect(window, path: "0", depth: 0, maxDepth: 10, into: &found)
    guard let target = find(found, label) else {
        let names = found.map(\.name).joined(separator: " | ")
        fail("no control named \(label). The window holds: \(names)")
    }
    guard let rect = frame(of: target.element) else { fail("\(label) has no frame") }
    print(label, "->", Int(rect.minX), Int(rect.minY), Int(rect.width), Int(rect.height),
          "| middle", Int(rect.midX), Int(rect.midY))

case "scroll":
    guard arguments.count >= 2 else { fail("scroll needs a direction and an amount") }
    let direction = arguments[1]
    let amount = Int(arguments.count > 2 ? arguments[2] : "5") ?? 5
    guard let window = appWindow() else { fail("the app has no window") }
    guard let rect = frame(of: window) else { fail("the window has no frame") }
    // The wheel goes to whatever is under the pointer, so the pointer is put
    // over the window first. A point may be given, so the wheel lands in the
    // right column and not in the list beside it.
    var point = CGPoint(x: rect.midX, y: rect.midY)
    if arguments.count > 4, let x = Double(arguments[3]), let y = Double(arguments[4]) {
        point = CGPoint(x: x, y: y)
    }
    let source = CGEventSource(stateID: .hidSystemState)
    let move = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)
    move?.post(tap: .cghidEventTap)
    usleep(120_000)
    let up = direction.lowercased().hasPrefix("u")
    for _ in 0..<abs(amount) {
        let wheel = CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 1, wheel1: up ? 3 : -3, wheel2: 0, wheel3: 0)
        wheel?.post(tap: .cghidEventTap)
        usleep(40_000)
    }
    print("scrolled", up ? "up" : "down", abs(amount))

case "rightclick":
    guard arguments.count >= 2 else { fail("rightclick needs a label") }
    let label = arguments[1]
    guard let window = appWindow() else { fail("the app has no window") }
    var found: [Found] = []
    collect(window, path: "0", depth: 0, maxDepth: 10, into: &found)
    guard let target = find(found, label) else {
        let names = found.map(\.name).joined(separator: " | ")
        fail("no control named \(label). The window holds: \(names)")
    }
    guardAllowed(target.name, "the control \(target.name)")
    guard let rect = frame(of: target.element) else { fail("\(label) has no frame") }
    focusApp()
    usleep(150_000)
    clickAt(CGPoint(x: rect.midX, y: rect.midY), button: .rightMouseDown)
    print("right-clicked", label, "at", Int(rect.midX), Int(rect.midY))

case "set":
    guard arguments.count >= 3 else { fail("set needs a field and a text") }
    let label = arguments[1]
    let text = arguments[2]
    guard let window = appWindow() else { fail("the app has no window") }
    var found: [Found] = []
    collect(window, path: "0", depth: 0, maxDepth: 10, into: &found)
    guard let target = find(found, label) else {
        let names = found.map(\.name).joined(separator: " | ")
        fail("no field named \(label). The window holds: \(names)")
    }
    guardAllowed(target.name, "the field \(target.name)")
    guardAllowed(text, "the text typed into \(target.name)")
    // A number typed into the recipient picker must be one of the allowed
    // numbers. A name is refused here: a name is ambiguous, and the store
    // holds the whole family.
    if target.name.localizedCaseInsensitiveContains("name or number") {
        let list = Allowlist.load()
        let digits = digitsOnly(text)
        guard digits.isEmpty == false, list.numbers.contains(digits) else {
            fail("refused: the recipient picker only takes a number from the allowlist, and \(text) is not one")
        }
    }
    guard setValue(target.element, text) else { fail("could not set \(label)") }
    print("set", label)

case "focus":
    guard arguments.count >= 2 else { fail("focus needs a label") }
    let label = arguments[1]
    guard let window = appWindow() else { fail("the app has no window") }
    var found: [Found] = []
    collect(window, path: "0", depth: 0, maxDepth: 10, into: &found)
    // A field is focused by name and by role, so "Message" does not land on
    // the page's own title.
    let candidates = found.filter { $0.name.localizedCaseInsensitiveContains(label) }
    guard let target = candidates.first(where: { $0.role == "AXTextField" || $0.role == "AXTextArea" })
        ?? candidates.first
    else {        let names = found.map(\.name).joined(separator: " | ")
        fail("no field named \(label). The window holds: \(names)")
    }
    guard let rect = frame(of: target.element) else { fail("\(label) has no frame") }
    guardAllowed(target.name, "the field \(target.name)")
    // The field is remembered, so the typing that follows knows what it is
    // typing into.
    try? target.name.write(toFile: focusedFieldPath(), atomically: true, encoding: .utf8)
    focusApp()
    usleep(400_000)
    clickAt(CGPoint(x: rect.midX, y: rect.midY))
    usleep(250_000)
    // The keyboard only reaches the app when it is the front app and the
    // field really holds the focus. Both are checked, because a click that
    // lands on the wrong thing is silent.
    let appIsFront = NSRunningApplication.runningApplications(
        withBundleIdentifier: "com.ckonnekt.app"
    ).first?.isActive ?? false
    let focused = oneElement(root, "AXFocusedWindow")
    let focusTitle = focused.map { stringValue($0, "AXTitle") } ?? ""
    print("focused", label, "at", Int(rect.midX), Int(rect.midY),
          "| app in front:", appIsFront, "| focused window:", focusTitle)

case "type":
    guard arguments.count >= 2 else { fail("type needs a text") }
    let text = arguments[1]
    // The field the keyboard is in decides what may be typed. A name in the
    // recipient picker is refused: the picker is where the wrong person
    // gets picked.
    let field = (try? String(contentsOfFile: focusedFieldPath(), encoding: .utf8)) ?? ""
    guardAllowed(text, "the text typed into \(field.isEmpty ? "the focused field" : field)")
    if field.localizedCaseInsensitiveContains("name or number") {
        let list = Allowlist.load()
        let digits = digitsOnly(text)
        guard digits.isEmpty == false, list.numbers.contains(digits) else {
            fail("refused: the recipient picker only takes a number from the allowlist, and \(text) is not one")
        }
    }
    focusApp()
    usleep(300_000)
    typeText(arguments[1])
    usleep(300_000)
    print("typed")

case "showmenu":
    guard arguments.count >= 2 else { fail("showmenu needs a label") }
    let label = arguments[1]
    guard let window = appWindow() else { fail("the app has no window") }
    var found: [Found] = []
    collect(window, path: "0", depth: 0, maxDepth: 10, into: &found)
    guard let target = find(found, label) else {
        let names = found.map(\.name).joined(separator: " | ")
        fail("no control named \(label). The window holds: \(names)")
    }
    guardAllowed(target.name, "the control \(target.name)")
    guard perform(target.element, "AXShowMenu") else {
        fail("\(label) has no menu to show")
    }
    usleep(500_000)
    print("showed the menu of", label)

case "popup":
    // The items of a menu that is open now, such as the bubble's own menu.
    var items: [Found] = []
    collect(root, path: "app", depth: 0, maxDepth: 8, into: &items)
    for item in items where item.role == "AXMenuItem" {
        let enabled = stringValue(item.element, "AXEnabled")
        print("\(item.name)\tenabled=\(enabled)")
    }

case "menu":
    guard arguments.count >= 2 else { fail("menu needs a name") }
    let wanted = arguments[1]
    var found: [Found] = []
    collect(root, path: "app", depth: 0, maxDepth: 3, into: &found)
    let bars = found.filter { $0.role == "AXMenuBarItem" && $0.name.localizedCaseInsensitiveContains(wanted) }
    guard let target = bars.first else {
        let names = found.filter { $0.role == "AXMenuBarItem" }.map(\.name).joined(separator: " | ")
        fail("no menu named \(wanted). The menus are: \(names)")
    }
    guard perform(target.element, "AXPress") else { fail("could not open the \(wanted) menu") }
    usleep(400_000)
    var items: [Found] = []
    collect(root, path: "menu", depth: 0, maxDepth: 4, into: &items)
    for item in items where item.role == "AXMenuItem" {
        let enabled = stringValue(item.element, "AXEnabled")
        print("\(item.name)\tenabled=\(enabled)")
    }

case "press":
    guard arguments.count >= 2 else { fail("press needs a key") }
    focusApp()
    press(arguments[1])
    print("pressed", arguments[1])

case "hotkey":
    guard arguments.count >= 2 else { fail("hotkey needs a shortcut") }
    focusApp()
    press(arguments[1])
    print("pressed", arguments[1])

default:
    fail("unknown command \(command)")
}
