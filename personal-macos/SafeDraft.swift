// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices
import Carbon

struct Draft {
    let pid: pid_t
    let appID: String
    let element: AXUIElement
    let text: String
    let range: CFRange

    func sameField(as other: Draft) -> Bool {
        pid == other.pid && appID == other.appID && CFEqual(element, other.element)
    }
    func sameState(as other: Draft) -> Bool {
        sameField(as: other) && text == other.text &&
            range.location == other.range.location && range.length == other.range.length
    }
    var caretAtEnd: Bool { range.length == 0 && range.location == text.utf16.count }
}

enum SafeDraft {
    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }
    private static func settable(_ element: AXUIElement, _ name: String) -> Bool {
        var can = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, name as CFString, &can) == .success && can.boolValue
    }
    private static func range(_ element: AXUIElement) -> CFRange? {
        guard let value = attribute(element, kAXSelectedTextRangeAttribute),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let ax = unsafeBitCast(value, to: AXValue.self)
        var result = CFRange(location: 0, length: 0)
        guard AXValueGetType(ax) == .cfRange, AXValueGetValue(ax, .cfRange, &result),
              result.location >= 0, result.length >= 0 else { return nil }
        return result
    }
    private static func setRange(_ element: AXUIElement, _ desired: CFRange) -> Bool {
        var copy = desired
        guard let value = AXValueCreate(.cfRange, &copy) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }
    private static func excluded(_ id: String) -> Bool {
        let id = id.lowercased()
        return ["com.apple.terminal", "com.googlecode.iterm2", "com.microsoft.vscode",
                "com.microsoft.vscodeinsiders", "com.apple.dt.xcode", "com.chipmunk98.espanso.personal",
                "com.todesktop.230313mzl4w4u92", "dev.warp.warp-stable"].contains(id)
            || id.hasPrefix("com.jetbrains.")
    }

    static func capture(allowed: [String]) -> Draft? {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication,
              let id = app.bundleIdentifier, allowed.contains(id), !excluded(id) else { return nil }
        let pid = app.processIdentifier
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.15)
        guard let focused = attribute(application, kAXFocusedUIElementAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = unsafeBitCast(focused, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(element, 0.15)
        // Only text areas in this initial release. Single-line fields, password
        // fields, address bars, unknown roles and uneditable targets fail closed.
        guard attribute(element, kAXRoleAttribute) as? String == kAXTextAreaRole,
              attribute(element, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
              attribute(element, "AXProtectedContent") as? Bool != true,
              attribute(element, kAXEnabledAttribute) as? Bool != false,
              settable(element, kAXSelectedTextRangeAttribute),
              settable(element, kAXSelectedTextAttribute),
              !IsSecureEventInputEnabled(),
              let text = attribute(element, kAXValueAttribute) as? String,
              text.utf16.count <= 4096, text.utf8.count <= 16_384,
              let range = range(element),
              range.location <= text.utf16.count,
              range.length <= text.utf16.count - range.location,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              !IsSecureEventInputEnabled() else { return nil }
        return Draft(pid: pid, appID: id, element: element, text: text, range: range)
    }

    // One contiguous minimal change, with boundaries on Swift Characters.
    // AX does not provide an atomic compare-and-swap: verification reduces
    // but cannot eliminate races in a different process.
    static func replace(_ before: Draft, with desired: String, allowed: [String]) -> Draft? {
        guard before.caretAtEnd, before.text != desired,
              desired.utf16.count <= 4096, desired.utf8.count <= 16_384,
              let live = capture(allowed: allowed), before.sameState(as: live) else { return nil }
        let old = Array(before.text), new = Array(desired)
        var prefix = 0, suffix = 0
        while prefix < min(old.count, new.count), old[prefix] == new[prefix] { prefix += 1 }
        while suffix < min(old.count, new.count) - prefix,
              old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }
        let location = String(old.prefix(prefix)).utf16.count
        let removed = String(old[prefix..<(old.count - suffix)])
        let inserted = String(new[prefix..<(new.count - suffix)])
        // Keep a small mutation surface. No whole-field rewrite of long drafts.
        guard removed.utf16.count <= 512, inserted.utf16.count <= 512,
              !removed.contains("\n"), !inserted.contains("\n") else { return nil }
        let selected = CFRange(location: location, length: removed.utf16.count)
        guard setRange(live.element, selected) else { return nil }
        guard let checked = capture(allowed: allowed), before.sameField(as: checked),
              checked.text == before.text,
              checked.range.location == selected.location, checked.range.length == selected.length,
              (removed.isEmpty || attribute(checked.element, kAXSelectedTextAttribute) as? String == removed),
              !IsSecureEventInputEnabled() else {
            // Restore only if we can still prove the field/text/selection is ours.
            if let current = capture(allowed: allowed), before.sameField(as: current),
               current.text == before.text, current.range.location == selected.location,
               current.range.length == selected.length { _ = setRange(current.element, before.range) }
            return nil
        }
        guard AXUIElementSetAttributeValue(checked.element, kAXSelectedTextAttribute as CFString,
                                           inserted as CFString) == .success else {
            if let current = capture(allowed: allowed), before.sameField(as: current),
               current.text == before.text, current.range.location == selected.location,
               current.range.length == selected.length { _ = setRange(current.element, before.range) }
            return nil
        }
        guard let changed = capture(allowed: allowed), before.sameField(as: changed),
              changed.text == desired else { return nil } // never retry a blind mutation
        let end = CFRange(location: desired.utf16.count, length: 0)
        guard setRange(changed.element, end),
              let verified = capture(allowed: allowed), changed.sameField(as: verified),
              verified.text == desired, verified.caretAtEnd else { return nil }
        return verified
    }
}
