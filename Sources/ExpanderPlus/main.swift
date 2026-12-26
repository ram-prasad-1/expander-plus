import AppKit
import ExpanderCore
import ServiceManagement

let arguments = CommandLine.arguments

if let flag = arguments.firstIndex(of: "--check-config") {
    let root = arguments.count > flag + 1
        ? URL(fileURLWithPath: (arguments[flag + 1] as NSString).expandingTildeInPath)
        : ConfigLoader.defaultRoot()
    let config = ConfigLoader.load(root: root)
    print("Config folder: \(root.path)")
    print("Snippets: \(config.snippets.count) (\(config.triggerCount) triggers)")
    print("Prompts: \(config.prompts.count)")
    for folder in config.promptFolders { print("Prompt folder: \(folder.path)") }
    print("Search shortcut: \(config.settings.searchShortcut)")
    for issue in config.issues { print("Issue: \(issue)") }
    exit(0)
}

if let flag = arguments.firstIndex(of: "--set-config"), arguments.count > flag + 1 {
    ConfigLoader.setRoot(URL(fileURLWithPath: (arguments[flag + 1] as NSString).expandingTildeInPath))
    print("Config folder: \(ConfigLoader.defaultRoot().path)")
    exit(0)
}

if let flag = arguments.firstIndex(of: "--login-item"), arguments.count > flag + 1 {
    do {
        switch arguments[flag + 1] {
        case "on": try SMAppService.mainApp.register()
        case "off": try SMAppService.mainApp.unregister()
        default: break
        }
    } catch {
        print("Login item change failed: \(error.localizedDescription)")
        exit(1)
    }
    let status = SMAppService.mainApp.status
    print("Login item: \(status == .enabled ? "enabled" : "not enabled (status \(status.rawValue))")")
    exit(0)
}

let app = NSApplication.shared

func fullText(of item: SearchItem, in config: LoadedConfig) -> String {
    switch item.kind {
    case .snippet(let index):
        return config.snippets.indices.contains(index) ? config.snippets[index].replace : ""
    case .prompt(let index):
        guard config.prompts.indices.contains(index) else { return "" }
        return (try? String(contentsOf: config.prompts[index].url, encoding: .utf8)) ?? ""
    }
}

if let flag = arguments.firstIndex(of: "--snapshot-search"), arguments.count > flag + 3 {
    let controller = SearchPanelController()
    let config = ConfigLoader.load(root: ConfigLoader.defaultRoot())
    controller.fullText = { fullText(of: $0, in: config) }
    controller.setPreviewTheme(config.settings.previewTheme)
    controller.update(index: SearchIndex(config: config))
    controller.snapshot(
        query: arguments[flag + 1],
        dark: arguments[flag + 2] == "dark",
        pane: arguments.contains("--pane"),
        reopen: arguments.contains("--reopen"),
        to: URL(fileURLWithPath: arguments[flag + 3])
    )
    exit(0)
}

if let bundleID = Bundle.main.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).count > 1 {
    exit(0)
}

let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
