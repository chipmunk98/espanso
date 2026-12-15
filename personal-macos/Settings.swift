// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

struct UserRule: Codable {
    var trigger: String
    var replacement: String
    var case_sensitive: Bool
}

struct Preferences: Codable {
    var automatic = false
    var basic = true
    var grammar = false
    var language = "auto"
    var appIds: [String] = []
    var rules: [UserRule] = []
    var delay = 1.2
    var appModes: [String: [String]]? = nil

    func effective(for id: String) -> Preferences {
        guard let modes = appModes?[id] else { return self }
        var result = self
        result.automatic = automatic && modes.contains("auto")
        result.basic = basic && modes.contains("basic")
        result.grammar = grammar && modes.contains("grammar")
        if !modes.contains("rules") { result.rules = [] }
        return result
    }

    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Espanso Personal", isDirectory: true)
    }
    static var file: URL { directory.appendingPathComponent("config.json") }

    static func load() -> Preferences {
        guard let data = try? Data(contentsOf: file), data.count <= 262_144,
              let p = try? JSONDecoder().decode(Preferences.self, from: data),
              p.rules.count <= 200, p.appIds.count <= 50,
              p.delay >= 0.8, p.delay <= 5 else { return Preferences() }
        return p
    }
    func save() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: Self.directory, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.directory.path)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: Self.file, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.file.path)
    }
}

enum SettingsEditor {
    // The companion already uses com.chipmunk98.espanso.personal as its bundle ID.
    // Standard defaults write to that domain, which the Espanso worker reads via CFPreferences.
    static let layout = UserDefaults.standard

    private static func label(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: 12, weight: .medium)
        return l
    }
    private static func field(_ text: String, placeholder: String) -> NSTextField {
        let f = NSTextField(string: text)
        f.placeholderString = placeholder
        return f
    }
    private static func checkbox(_ title: String, _ on: Bool) -> NSButton {
        let b = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        b.state = on ? .on : .off
        return b
    }

    static func edit(_ current: Preferences) -> Preferences? {
        let auto = checkbox("Correct automatically after a pause (experimental)", current.automatic)
        let basic = checkbox("Capitalisation and English contractions", current.basic)
        let grammar = checkbox("Contextual commas and initial casing via local LanguageTool (port 8081)", current.grammar)
        let apps = field(current.appIds.joined(separator: ", "), placeholder: "com.microsoft.edgemac, com.microsoft.teams2")
        let profiles = field((current.appModes ?? [:]).sorted { $0.key < $1.key }
            .map { $0.key + "=" + $0.value.joined(separator: ",") }.joined(separator: "; "),
            placeholder: "com.microsoft.edgemac=basic,rules,auto")
        let language = NSPopUpButton()
        language.addItems(withTitles: ["auto", "en-AU", "ru"])
        language.selectItem(withTitle: current.language)
        let delay = NSPopUpButton()
        delay.addItems(withTitles: ["0.8", "1.2", "2.0", "3.0", "5.0"])
        delay.selectItem(withTitle: String(format: "%.1f", current.delay))
        let rules = NSTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 120))
        rules.isRichText = false
        rules.isAutomaticSpellingCorrectionEnabled = false
        rules.isAutomaticQuoteSubstitutionEnabled = false
        rules.string = current.rules.map { ($0.case_sensitive ? "!" : "") + $0.trigger + " => " + $0.replacement }.joined(separator: "\n")
        let scroll = NSScrollView()
        scroll.documentView = rules
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.heightAnchor.constraint(equalToConstant: 125).isActive = true
        let manual = checkbox("Shift + Command switches two configured input sources (restart Espanso)", layout.bool(forKey: "layoutEnabled"))
        let en = field(layout.string(forKey: "layoutEnglish") ?? "com.apple.keylayout.ABC", placeholder: "English source ID")
        let ru = field(layout.string(forKey: "layoutRussian") ?? "com.apple.keylayout.Russian", placeholder: "Russian source ID")
        let stack = NSStackView(views: [
            auto, basic, grammar,
            label("Allowed application bundle IDs, separated by commas"), apps,
            label("Optional profiles: app.id=basic,rules,grammar,auto; separate apps with ;"), profiles,
            label("Grammar language (auto skips mixed text)"), language,
            label("Idle delay in seconds"), delay,
            label("Rules: one trigger => Exact Replacement per line; !trigger is case-sensitive"), scroll,
            manual, en, ru
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.frame = NSRect(x: 0, y: 0, width: 520, height: 530)
        for view in [apps, profiles, en, ru] { view.widthAnchor.constraint(equalToConstant: 500).isActive = true }
        scroll.widthAnchor.constraint(equalToConstant: 500).isActive = true
        let alert = NSAlert()
        alert.messageText = "Espanso Personal settings"
        alert.informativeText = "Text stays on your Mac. Only allow apps you trust. No automatic layout switching."
        alert.accessoryView = stack
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }

        var result = current
        result.automatic = auto.state == .on
        result.basic = basic.state == .on
        result.grammar = grammar.state == .on
        result.language = language.titleOfSelectedItem ?? "auto"
        result.delay = Double(delay.titleOfSelectedItem ?? "") ?? 1.2
        result.appIds = apps.stringValue.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard result.appIds.count <= 50 else { error("At most 50 application IDs."); return nil }
        var modes: [String: [String]] = [:]
        let permitted = Set(["basic", "rules", "grammar", "auto"])
        for entry in profiles.stringValue.split(separator: ";") {
            let pair = entry.components(separatedBy: "=")
            guard pair.count == 2 else { error("Invalid app profile."); return nil }
            let id = pair[0].trimmingCharacters(in: .whitespaces)
            let values = pair[1].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard result.appIds.contains(id), modes[id] == nil,
                  values.allSatisfy({ permitted.contains($0) }) else {
                error("A profile must name a unique allowed app and known features."); return nil
            }
            modes[id] = values
        }
        result.appModes = modes
        result.rules = []
        for line in rules.string.split(whereSeparator: \.isNewline) {
            let parts = line.components(separatedBy: "=>")
            guard parts.count == 2 else { error("Each rule must contain one => separator."); return nil }
            var trigger = parts[0].trimmingCharacters(in: .whitespaces)
            let replacement = parts[1].trimmingCharacters(in: .whitespaces)
            let sensitive = trigger.hasPrefix("!")
            if sensitive { trigger.removeFirst() }
            let valid: (String) -> Bool = { value in
                !value.isEmpty && value.utf8.count <= 160 &&
                value.allSatisfy { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" || $0 == "'" || $0 == "’" }
            }
            guard valid(trigger), valid(replacement), !trigger.hasPrefix(" "), !trigger.hasSuffix(" ") else {
                error("Rules must contain plain words or phrases, at most 160 UTF-8 bytes."); return nil
            }
            result.rules.append(UserRule(trigger: trigger, replacement: replacement, case_sensitive: sensitive))
        }
        guard result.rules.count <= 200 else { error("At most 200 rules."); return nil }
        let enID = en.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let ruID = ru.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard manual.state != .on || (!enID.isEmpty && !ruID.isEmpty && enID != ruID) else {
            error("Enter two distinct enabled input source IDs."); return nil
        }
        do { try result.save() } catch { self.error("Could not save local settings."); return nil }
        layout.set(manual.state == .on, forKey: "layoutEnabled")
        layout.set(enID, forKey: "layoutEnglish")
        layout.set(ruID, forKey: "layoutRussian")
        return result
    }
    static func error(_ message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
    }
}
