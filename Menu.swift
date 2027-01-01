import AppKit
import AVFoundation

@main @MainActor final class MenuController: NSObject, NSApplicationDelegate {
    private let synth = AVSpeechSynthesizer()
    private var item: NSStatusItem!
    private let state = NSMenuItem()
    private let toggle = NSMenuItem()
    private let repeatItem = NSMenuItem()
    private var task: Task<Void, Never>?
    private let languageMenu = NSMenu()
    private let voiceMenu = NSMenu()
    private let installedMenu = NSMenu()
    private let installedButton = NSMenuItem()
    private let selectedLabel = NSTextField(labelWithString: "")
    private func selectionKey(_ locale: Language) -> String {
        "voice.\(locale.rawValue).\(timbre.rawValue)"
    }
    private func selectedVoice(_ text: String) -> AVSpeechSynthesisVoice? {
        let pref = UserDefaults.standard.string(forKey: selectionKey(language.resolved(for: text)))
        return language.voice(for: text, timbre: timbre, preferred: pref)
    }
    private let languageButton = NSMenuItem()
    private let voiceButton = NSMenuItem()
    private let panelState = NSTextField(labelWithString: "")
    private let panelToggle = NSButton()
    private var panel: NSWindow?
    private var language = Language(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .english
    private var timbre = Timbre(rawValue: UserDefaults.standard.string(forKey: "timbre") ?? "") ?? .female
    private var listening = "Listening"
    private var last = ""
    private var token = 0

    static func main() {
        let app = NSApplication.shared
        let controller = MenuController()
        app.delegate = controller
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(controller) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.autoenablesItems = false
        state.isEnabled = false
        menu.addItem(state)
        menu.addItem(.separator())
        toggle.action = #selector(switchMode)
        toggle.target = self
        menu.addItem(toggle)
        repeatItem.title = "Replay last"
        repeatItem.target = self
        repeatItem.action = #selector(replay)
        menu.addItem(repeatItem)
        add("Stop speaking", #selector(silence), to: menu)
        menu.addItem(.separator())
        languageButton.submenu = languageMenu
        voiceButton.submenu = voiceMenu
        menu.addItem(languageButton)
        menu.addItem(voiceButton)
        installedButton.submenu = installedMenu
        menu.addItem(installedButton)
        for choice in Language.allCases {
            let row = languageMenu.addItem(withTitle: choice.label, action: #selector(selectLanguage(_:)), keyEquivalent: "")
            row.representedObject = choice.rawValue
            row.target = self
        }
        for choice in Timbre.allCases {
            let row = voiceMenu.addItem(withTitle: choice.label, action: #selector(selectVoice(_:)), keyEquivalent: "")
            row.representedObject = choice.rawValue
            row.target = self
        }
        updateChoices()
        add("Preview", #selector(preview), to: menu)
        menu.addItem(.separator())
        add("Show controls", #selector(controls), to: menu)
        add("Quit EchoDive", #selector(quit), to: menu)
        item.menu = menu
        show("EchoDive · Paused")
        if !CommandLine.arguments.contains("--check-menu") { controls() }
        if CommandLine.arguments.contains("--check-menu") {
            guard menu.items.count == 13, languageMenu.items.count == 8, voiceMenu.items.count == 2, !repeatItem.isEnabled,
                  item.button?.image != nil, task == nil else { exit(1) }
            log("Menu ready. Capture off.")
            NSApp.terminate(nil)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { controls() }
        return true
    }

    private func add(_ title: String, _ action: Selector, to menu: NSMenu) {
        menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
    }

    private func show(_ message: String) {
        state.title = message
        panelState.stringValue = message
        panelToggle.title = task == nil ? "Start reading" : "Pause reading"
        item.button?.toolTip = message
        repeatItem.isEnabled = !last.isEmpty
        toggle.title = task == nil ? "Start reading" : "Pause reading"
        item.button?.image = Mark.statusIcon(active: task != nil)
    }

    private func updateChoices() {
        languageButton.title = "Language · " + language.label
        voiceButton.title = "Voice · " + timbre.label
        let locale = language.resolved(for: language.sample)
        let name = selectedVoice(language.sample)?.name ?? "Unavailable"
        selectedLabel.stringValue = "\(language.label)  ·  \(timbre.label)  ·  \(name)"
        installedButton.title = "Speaker · " + name
        installedMenu.removeAllItems()
        let saved = UserDefaults.standard.string(forKey: selectionKey(locale))
        let voices = language.options(for: language.sample, timbre: timbre)
        let valid = voices.first { $0.identifier == saved }?.identifier
        let choices = [("Best available", "")] + voices.map { ($0.name, $0.identifier) }
        for (label, id) in choices {
            let row = installedMenu.addItem(withTitle: label, action: #selector(selectSpeaker(_:)), keyEquivalent: "")
            row.target = self
            row.representedObject = id
            row.state = (valid ?? "") == id ? .on : .off
        }
        for row in languageMenu.items {
            row.state = (row.representedObject as? String) == language.rawValue ? .on : .off
        }
        for row in voiceMenu.items {
            row.state = (row.representedObject as? String) == timbre.rawValue ? .on : .off
        }
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard let code = sender.representedObject as? String, let choice = Language(rawValue: code) else { return }
        let resume = task != nil
        if resume { stop() }
        language = choice
        UserDefaults.standard.set(code, forKey: "language")
        updateChoices()
        if resume { switchMode() }
    }

    @objc private func selectVoice(_ sender: NSMenuItem) {
        guard let code = sender.representedObject as? String, let choice = Timbre(rawValue: code) else { return }
        timbre = choice
        UserDefaults.standard.set(code, forKey: "timbre")
        updateChoices()
    }

    @objc private func selectSpeaker(_ sender: NSMenuItem) {
        guard let identifier = sender.representedObject as? String else { return }
        let key = selectionKey(language.resolved(for: language.sample))
        UserDefaults.standard.set(identifier.isEmpty ? nil : identifier, forKey: key)
        updateChoices()
    }

    @objc private func showSpeaker(_ button: NSButton) {
        updateChoices()
        installedMenu.popUp(positioning: nil, at: .zero, in: button)
    }

    @objc private func controls() {
        if panel == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 245),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "EchoDive"
            window.isReleasedWhenClosed = false
            let stack = NSStackView()
            stack.orientation = .vertical
            stack.spacing = 15
            stack.alignment = .centerX
            panelState.font = .systemFont(ofSize: 15, weight: .medium)
            let icon = NSImageView(image: NSApp.applicationIconImage)
            icon.imageScaling = .scaleProportionallyUpOrDown
            icon.widthAnchor.constraint(equalToConstant: 40).isActive = true
            icon.heightAnchor.constraint(equalToConstant: 40).isActive = true
            stack.addArrangedSubview(NSStackView(views: [icon, panelState]))
            selectedLabel.textColor = .secondaryLabelColor
            stack.addArrangedSubview(selectedLabel)
            func button(_ title: String, _ action: Selector) -> NSButton {
                NSButton(title: title, target: self, action: action)
            }
            let settings = NSStackView(views: [button("Language", #selector(showLanguage(_:))),
                                               button("Voice", #selector(showVoice(_:))),
                                               button("Speaker", #selector(showSpeaker(_:))),
                                               button("Preview", #selector(preview))])
            stack.addArrangedSubview(settings)
            panelToggle.bezelStyle = .rounded
            panelToggle.target = self
            panelToggle.action = #selector(switchMode)
            stack.addArrangedSubview(NSStackView(views: [panelToggle, button("Replay last", #selector(replay)),
                                                       button("Stop speaking", #selector(silence))]))
            let note = NSTextField(labelWithString: "English mode also reads Chinese replies in Mandarin.")
            note.textColor = .secondaryLabelColor
            note.font = .systemFont(ofSize: 12)
            stack.addArrangedSubview(note)
            let view = window.contentView!
            stack.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(stack)
            NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                                         stack.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
            window.center()
            panel = window
        }
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func showLanguage(_ button: NSButton) {
        languageMenu.popUp(positioning: nil, at: .zero, in: button)
    }

    @objc private func showVoice(_ button: NSButton) {
        voiceMenu.popUp(positioning: nil, at: .zero, in: button)
    }

    private func speak(_ text: String) {
        guard let selected = selectedVoice(text) else {
            show("Voice unavailable. Choose a different voice.")
            return
        }
        let line = AVSpeechUtterance(string: text)
        line.voice = selected
        synth.speak(line)
    }

    @objc private func switchMode() {
        if task != nil { stop(); return }
        if !CGPreflightScreenCaptureAccess() && !CGRequestScreenCaptureAccess() {
            show("Allow screen recording and reopen EchoDive")
            return
        }
        token += 1
        let run = token
        task = Task { @MainActor in
            do {
                try await observeSkydive(duration: .infinity, debug: false, language: language, status: { [weak self] detail in
                    guard let self, self.token == run else { return }
                    if detail.hasPrefix("Listening") { self.listening = detail; self.show(detail) }
                    if detail == "Reconnecting" { self.show("Reconnecting…") }
                    if detail == "Waiting for Skydive" { self.show("Waiting for Skydive…") }
                    if detail.contains(" overlay ") { self.show("Connected to Skydive") }
                }, onReply: { [weak self] message in
                    guard let self, self.token == run else { return false }
                    self.last = message
                    self.show(self.listening + " · Reply received")
                    self.speak(message)
                    return true
                })
            } catch {
                guard token == run else { return }
                stop()
                show("连接失败，请重新Start reading")
            }
        }
        show("Waiting for Skydive…")
    }

    private func stop() {
        token += 1
        task?.cancel()
        task = nil
        last = ""
        silence()
        show("EchoDive · Paused")
    }

    @objc private func silence() { synth.stopSpeaking(at: .immediate) }
    @objc private func replay() { if !last.isEmpty { silence(); speak(last) } }
    @objc private func preview() { silence(); speak(language.sample) }
    @objc private func quit() { stop(); NSApp.terminate(nil) }
}
