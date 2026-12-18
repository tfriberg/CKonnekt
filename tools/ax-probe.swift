#!/usr/bin/env swift
//
// ax-probe.swift
// CKonnekt
//
// Finds the accessibility handle for the CKonnekt window, so the agent can
// work the Mac side of a live session by itself.

import AppKit
import ApplicationServices
import Foundation

func copyAttribute(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
        return nil
    }
    return value
}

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

guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.ckonnekt.app").first else {
    print("CKonnekt is not running")
    exit(1)
}
let element = AXUIElementCreateApplication(app.processIdentifier)
print("pid \(app.processIdentifier)")

// Which process owns the window the system draws?
let options = CGWindowListOption(arrayLiteral: .optionOnScreenOnly, .excludeDesktopElements)
let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
for entry in info {
    guard let owner = entry[kCGWindowOwnerName as String] as? String, owner == "CKonnekt" else { continue }
    let number = entry[kCGWindowNumber as String] as? Int ?? 0
    let name = entry[kCGWindowName as String] as? String ?? ""
    let ownerPID = entry[kCGWindowOwnerPID as String] as? Int ?? 0
    let layer = entry[kCGWindowLayer as String] as? Int ?? 0
    let bounds = entry[kCGWindowBounds as String] as? [String: Any] ?? [:]
    print("cg window \(number) '\(name)' ownerPID=\(ownerPID) layer=\(layer) bounds=\(bounds)")
}

for attribute in ["AXWindows", "AXMainWindow", "AXFocusedWindow", "AXTopLevelWindows"] {
    let found = elements(element, attribute)
    print("\(attribute): \(found.count)")
    for window in found {
        print("  role=\(stringValue(window, "AXRole")) title=\(stringValue(window, "AXTitle")) subrole=\(stringValue(window, "AXSubrole")) pid=\(stringValue(window, "AXOwnerPID")) children=\(elements(window, "AXChildren").count)")
    }
}
