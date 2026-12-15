// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices
import Carbon
import UniformTypeIdentifiers

private struct CorrectionRequest: Encodable {
    let text: String
    let rules: [UserRule]
    let basic: Bool
    let final_word_complete: Bool
}
private struct CorrectionResponse: Decodable { let text: String }

private enum BasicHelper {
    static func correct(_ draft: String, settings: Preferences, manual: Bool) -> String {
        guard let helper = Bundle.main.resourceURL?.appendingPathComponent("personal-correct"),
              FileManager.default.isExecutableFile(atPath: helper.path),
              let input = try? JSONEncoder().encode(CorrectionRequest(
                text: draft, rules: settings.rules, basic: settings.basic, final_word_complete: manual)),
              input.count <= 262_144 else { return draft }
        let process = Process()
        let stdin = Pipe(), stdout = Pipe()
        process.executableURL = helper
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            try stdin.fileHandleForWriting.write(contentsOf: input)
            try stdin.fileHandleForWriting.close()
        } catch {
            if process.isRunning { process.terminate() }
            try? stdin.fileHandleForWriting.close()
            return draft
        }
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, output.count <= 65_536,
              let result = try? JSONDecoder().decode(CorrectionResponse.self, from: output),
              result.text.utf16.count <= 4096 else { return draft }
        return result.text
    }
}

final class PersonalApp: NSObject, NSApplicationDelegate {
    private var preferences = Preferences.load()
    private let grammar = LocalGrammar()
    private let queue = DispatchQueue(label: "personal.correction", qos: .utility)
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var timer: Timer?
    private var monitor: Any?
    private var activation: NSObjectProtocol?
    private var observation: Draft?
    private var changedAt = Date.distantFuture
    private var revision: UInt64 = 0
    private var submitted: UInt64?
    private var busy = false
    private var paused = false
    private var editing = false
    private var undoRecord: (before: Draft, after: Draft, expires: Date)?
    private var pauseMenu: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.title = "Aa"
        let menu = NSMenu()
        func action(_ title: String, _ selector: Selector) -> NSMenuItem {
            let m = NSMenuItem(title: title, action: selector, keyEquivalent: "")
            m.target = self
            menu.addItem(m)
            return m
        }
        _ = action("Settings…", #selector(settings))
        pauseMenu = action("Pause corrections", #selector(togglePause))
        _ = action("Correct draft now (Ctrl+Option+Shift+K)", #selector(correctNow))
        _ = action("Undo last correction (Ctrl+Option+Shift+U)", #selector(undo))
        menu.addItem(.separator())
        _ = action("Import rules…", #selector(importRules))
        _ = action("Export rules…", #selector(exportRules))
        _ = action("Request Accessibility permission…", #selector(accessibility))
        menu.addItem(.separator())
        _ = action("Quit Personal Corrector", #selector(quit))
        item.menu = menu
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.tick() }
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.invalidate() }
        // Listen only for the two explicit commands; never read typed characters.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let relevant: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
            guard !event.isARepeat,
                  event.modifierFlags.intersection(relevant) == [.control, .option, .shift],
                  !IsSecureEventInputEnabled() else { return }
            if event.keyCode == UInt16(kVK_ANSI_K) { self?.correctNow() }
            else if event.keyCode == UInt16(kVK_ANSI_U) { self?.undo() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        invalidate()
    }

    private func invalidate() {
        revision &+= 1
        observation = nil
        submitted = nil
        changedAt = .distantFuture
        undoRecord = nil
    }

    private func observe(_ next: Draft) {
        if let previous = observation, previous.sameState(as: next) { return }
        revision &+= 1
        submitted = nil
        if let previous = observation, previous.sameField(as: next), previous.text != next.text {
            changedAt = Date()
        } else {
            // Do not automatically edit pre-existing drafts when entering a field.
            changedAt = .distantFuture
        }
        if let record = undoRecord, !record.after.sameState(as: next) { undoRecord = nil }
        observation = next
    }

    private func tick() {
        if let record = undoRecord, record.expires < Date() { undoRecord = nil }
        guard !paused, !editing, !IsSecureEventInputEnabled() else {
            if observation != nil || undoRecord != nil || busy { invalidate() }
            return
        }
        guard preferences.automatic else { return }
        let autoApps = preferences.appIds.filter { preferences.effective(for: $0).automatic }
        guard let current = SafeDraft.capture(allowed: autoApps) else {
            if observation != nil || undoRecord != nil { invalidate() }
            return
        }
        observe(current)
        guard !busy, submitted != revision, current.caretAtEnd,
              Date().timeIntervalSince(changedAt) >= preferences.delay,
              let last = current.text.last, last.isWhitespace || ".!?,".contains(last) else { return }
        start(current, manual: false)
    }

    private func start(_ draft: Draft, manual: Bool) {
        guard !busy, !paused, !editing, draft.caretAtEnd, !draft.text.isEmpty,
              !IsSecureEventInputEnabled() else { return }
        let config = preferences.effective(for: draft.appID)
        guard manual || config.automatic else { return }
        guard config.basic || config.grammar || !config.rules.isEmpty else { return }
        let generation = revision
        submitted = generation
        busy = true
        queue.async { [weak self] in
            guard let self else { return }
            let basic = BasicHelper.correct(draft.text, settings: config, manual: manual)
            let finish: (String) -> Void = { [weak self] result in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.busy = false
                    guard !self.paused, !self.editing, self.revision == generation,
                          !IsSecureEventInputEnabled(),
                          let live = SafeDraft.capture(allowed: self.preferences.appIds),
                          draft.sameState(as: live), result != draft.text else { return }
                    guard let after = SafeDraft.replace(live, with: result, allowed: self.preferences.appIds) else {
                        self.invalidate()
                        return
                    }
                    self.revision &+= 1
                    self.observation = after
                    self.submitted = self.revision
                    self.changedAt = .distantFuture
                    self.undoRecord = (draft, after, Date().addingTimeInterval(30))
                }
            }
            if config.grammar {
                let protected = Set(config.rules.flatMap { rule in
                    (rule.trigger + " " + rule.replacement).split(whereSeparator: \.isWhitespace)
                        .map { $0.lowercased() }
                })
                self.grammar.check(basic, preference: config.language, protectedWords: protected, done: finish)
            } else {
                finish(basic)
            }
        }
    }

    @objc private func correctNow() {
        guard !paused, !editing, let current = SafeDraft.capture(allowed: preferences.appIds) else { return }
        observe(current)
        start(current, manual: true)
    }

    @objc private func undo() {
        guard !busy, !paused, !editing, let record = undoRecord,
              record.expires >= Date(),
              let current = SafeDraft.capture(allowed: preferences.appIds),
              record.after.sameState(as: current) else { undoRecord = nil; return }
        undoRecord = nil
        if let restored = SafeDraft.replace(current, with: record.before.text, allowed: preferences.appIds) {
            revision &+= 1
            observation = restored
            submitted = revision
            changedAt = .distantFuture
        } else { invalidate() }
    }

    @objc private func togglePause() {
        paused.toggle()
        pauseMenu?.title = paused ? "Resume corrections" : "Pause corrections"
        item.button?.title = paused ? "Aa ×" : "Aa"
        invalidate()
    }

    @objc private func settings() {
        editing = true
        invalidate()
        defer { editing = false }
        if let updated = SettingsEditor.edit(preferences) { preferences = updated }
    }

    @objc private func accessibility() {
        if !AXIsProcessTrusted() {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
            _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        }
    }

    @objc private func importRules() {
        editing = true
        invalidate()
        defer { editing = false }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), data.count <= 262_144,
              let rules = try? JSONDecoder().decode([UserRule].self, from: data), rules.count <= 200,
              rules.allSatisfy({ !$0.trigger.isEmpty && !$0.replacement.isEmpty &&
                $0.trigger.utf8.count <= 160 && $0.replacement.utf8.count <= 160 &&
                !$0.trigger.contains(where: { $0.isNewline }) &&
                !$0.replacement.contains(where: { $0.isNewline }) }) else {
            SettingsEditor.error("Invalid rules JSON."); return
        }
        var updated = preferences
        updated.rules = rules
        do { try updated.save(); preferences = updated }
        catch { SettingsEditor.error("Could not save rules.") }
    }

    @objc private func exportRules() {
        editing = true
        invalidate()
        defer { editing = false }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "personal-rules.json"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(preferences.rules).write(to: url, options: .atomic)
        } catch { SettingsEditor.error("Could not export rules.") }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = PersonalApp()
app.delegate = delegate
app.run()
