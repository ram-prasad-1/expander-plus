import AppKit
import Carbon.HIToolbox
import ExpanderCore
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var root = ConfigLoader.defaultRoot()
    private var config: LoadedConfig
    private let engine = Engine()
    private let search = SearchPanelController()
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private var hotKeyShortcut = ""
    private var hotKeyError: String?
    private var watcher: FileWatcher?
    private var watchedPaths: [String] = []
    private let loadQueue = DispatchQueue(label: "expander.config", qos: .userInitiated)
    private var loadGeneration = 0
    private var timer: Timer?
    private var trusted = false
    private var secureInput = false
    private var lastStatus = ""

    override init() {
        config = LoadedConfig(root: root)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "text.cursor", accessibilityDescription: "Expander Plus")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        engine.panelVisible = { [weak self] in self?.search.isVisible ?? false }
        search.fullText = { [weak self] item in
            guard let self else { return "" }
            return fullText(of: item, in: self.config)
        }
        search.onChoose = { [weak self] choice in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { self?.insert(choice) }
        }

        reload()

        engine.frontAppChanged(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.engine.frontAppChanged(app?.bundleIdentifier)
        }

        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        trusted = AXIsProcessTrustedWithOptions(options)
        Log.write("started, config \(root.path), accessibility \(trusted ? "granted" : "not granted")")
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
    }

    private func poll() {
        trusted = AXIsProcessTrusted()
        if trusted, !engine.tapInstalled {
            let installed = engine.install()
            Log.write(installed ? "event tap installed" : "event tap could not be created")
        }
        secureInput = IsSecureEventInputEnabled()
        statusItem.button?.appearsDisabled = !expanding
        if statusText != lastStatus {
            lastStatus = statusText
            Log.write("status: \(statusText)")
        }
    }

    private var expanding: Bool {
        trusted && engine.tapInstalled && !engine.paused && !secureInput
    }

    private var statusText: String {
        if !trusted { return "Accessibility permission needed" }
        if !engine.tapInstalled { return "Keyboard listener failed: quit and reopen" }
        if secureInput { return "Secure input is on: expansion unavailable" }
        if engine.paused { return "Expansion paused" }
        return "Expansion on"
    }

    // Loading reads every prompt file, so it runs off the main thread.
    private func reload() {
        loadGeneration += 1
        let generation = loadGeneration
        let root = root
        loadQueue.async { [weak self] in
            let config = ConfigLoader.load(root: root)
            let index = SearchIndex(config: config)
            DispatchQueue.main.async {
                guard let self, generation == self.loadGeneration else { return }
                self.apply(config, index: index)
            }
        }
    }

    private func apply(_ loaded: LoadedConfig, index: SearchIndex) {
        config = loaded
        engine.update(config)
        search.setPreviewTheme(config.settings.previewTheme)
        search.update(index: index)
        registerHotKey()
        watch()
        Log.write(
            "config loaded: \(config.snippets.count) snippets, \(config.prompts.count) prompts, \(config.issues.count) issues"
        )
    }

    private func watch() {
        let paths = Array(Set([root.resolvingSymlinksInPath().path] + config.promptFolders.map(\.path))).sorted()
        guard paths != watchedPaths else { return }
        watchedPaths = paths
        watcher = FileWatcher(paths: paths) { [weak self] in self?.reload() }
    }

    private func registerHotKey() {
        let text = config.settings.searchShortcut
        guard text != hotKeyShortcut || hotKey == nil else { return }
        hotKey = nil
        hotKeyShortcut = text
        guard let shortcut = Shortcut(text) else {
            hotKeyError = "Search shortcut '\(text)' is not valid"
            return
        }
        hotKey = HotKey(shortcut) { [weak self] in self?.search.toggle() }
        hotKeyError = hotKey == nil ? "Search shortcut \(shortcut.display) could not be registered" : nil
        if let hotKeyError { Log.write(hotKeyError) }
    }

    private func insert(_ choice: Choice) {
        guard trusted else {
            NSSound.beep()
            Log.write("insert skipped: accessibility permission missing")
            return
        }
        switch choice {
        case .text(let text):
            engine.insert(name: "typed text") { Rendered(text: text) }
        case .item(let item):
            switch item.kind {
            case .snippet(let index):
                guard config.snippets.indices.contains(index) else { return }
                let snippet = config.snippets[index]
                engine.insert(name: "search '\(item.badge.isEmpty ? item.title.prefix(30) + "" : item.badge)'") { [engine] in
                    engine.render(snippet)
                }
            case .prompt(let index):
                guard config.prompts.indices.contains(index) else { return }
                let prompt = config.prompts[index]
                engine.insert(name: "prompt '\(prompt.name)'") {
                    guard let text = try? String(contentsOf: prompt.url, encoding: .utf8) else { return nil }
                    return Rendered(text: text.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        poll()
        menu.removeAllItems()
        if !trusted {
            menu.addItem(item("Open Accessibility Settings…", #selector(openAccessibilitySettings)))
            menu.addItem(.separator())
        }

        let shortcut = Shortcut(config.settings.searchShortcut)?.display ?? ""
        menu.addItem(item("Search…  \(shortcut)", #selector(showSearch)))
        menu.addItem(item(engine.paused ? "Resume Expansion" : "Pause Expansion", #selector(togglePause)))
        menu.addItem(item("Reload Config", #selector(reloadFromMenu)))
        menu.addItem(.separator())
        menu.addItem(item("Open Config Folder", #selector(openConfigFolder)))
        menu.addItem(item("Change Config Folder…", #selector(changeConfigFolder)))

        let problems = config.issues + (hotKeyError.map { [$0] } ?? [])
        if !problems.isEmpty {
            let parent = NSMenuItem(title: "Config Issues (\(problems.count))", action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            for problem in problems.prefix(25) { submenu.addItem(info(problem)) }
            parent.submenu = submenu
            menu.addItem(parent)
        }
        menu.addItem(.separator())

        let login = item("Launch at Login", #selector(toggleLaunchAtLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(item("Quit Expander Plus", #selector(quit)))
    }

    private func info(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func showSearch() {
        search.show()
    }

    @objc private func togglePause() {
        engine.paused.toggle()
        poll()
    }

    @objc private func reloadFromMenu() {
        reload()
    }

    @objc private func openConfigFolder() {
        NSWorkspace.shared.open(root.resolvingSymlinksInPath())
    }

    @objc private func changeConfigFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = root
        panel.prompt = "Use This Folder"
        panel.message = "Choose the folder that holds match/, prompts/ and expander-plus.yml"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        ConfigLoader.setRoot(url)
        root = ConfigLoader.defaultRoot()
        Log.write("config folder changed to \(root.path)")
        reload()
    }

    @objc private func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            Log.write("launch at login failed: \(error.localizedDescription)")
            NSSound.beep()
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
