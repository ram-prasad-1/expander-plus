import Foundation
import Yams

public enum ConfigLoader {
    public static let settingsFileName = "expander-plus.yml"
    public static let maxPrompts = 5000

    public static let folderDefaultsKey = "configFolder"

    public static func defaultRoot(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        defaults: UserDefaults = .standard
    ) -> URL {
        let chosen = [environment["EXPANDER_PLUS_CONFIG"], defaults.string(forKey: folderDefaultsKey)]
            .compactMap { $0 }
            .first { !$0.isEmpty }
        if let chosen {
            return URL(fileURLWithPath: (chosen as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/expander-plus")
    }

    public static func setRoot(_ url: URL, defaults: UserDefaults = .standard) {
        defaults.set(url.standardizedFileURL.path, forKey: folderDefaultsKey)
    }

    public static func load(root: URL) -> LoadedConfig {
        var config = LoadedConfig(root: root)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            config.issues.append("Config folder not found: \(root.path)")
            return config
        }
        loadSettings(root.appendingPathComponent(settingsFileName), into: &config)
        for file in files(under: root.appendingPathComponent("match"), extensions: ["yml", "yaml"]) {
            loadMatchFile(file, root: root, into: &config)
        }
        loadPrompts(into: &config)
        return config
    }

    static func loadPrompts(into config: inout LoadedConfig) {
        let explicit = config.settings.promptFolders
        var seen = Set<String>()
        for entry in explicit ?? ["prompts"] {
            let expanded = (entry as NSString).expandingTildeInPath
            let folder = (expanded.hasPrefix("/")
                ? URL(fileURLWithPath: expanded)
                : config.root.appendingPathComponent(expanded)).resolvingSymlinksInPath()
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                if explicit != nil { config.issues.append("Prompt folder not found: \(entry)") }
                continue
            }
            config.promptFolders.append(folder)
            let base = folder.path.hasSuffix("/") ? folder.path : folder.path + "/"
            for file in files(under: folder, extensions: ["md", "txt"]) {
                let resolved = file.resolvingSymlinksInPath()
                guard seen.insert(resolved.path).inserted else { continue }
                guard config.prompts.count < maxPrompts else {
                    config.issues.append("More than \(maxPrompts) prompt files: the rest are ignored")
                    return
                }
                let parent = resolved.deletingLastPathComponent().path + "/"
                let group = parent.hasPrefix(base) ? String(parent.dropFirst(base.count).dropLast()) : ""
                config.prompts.append(
                    Prompt(name: file.deletingPathExtension().lastPathComponent, url: file, group: group)
                )
            }
        }
    }

    static func files(under dir: URL, extensions: Set<String>) -> [URL] {
        let resolved = dir.resolvingSymlinksInPath()
        guard let walker = FileManager.default.enumerator(
            at: resolved,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var result: [URL] = []
        for case let url as URL in walker {
            guard extensions.contains(url.pathExtension.lowercased()) else { continue }
            guard !url.lastPathComponent.hasPrefix("_") else { continue }
            result.append(url)
        }
        return result.sorted { $0.path < $1.path }
    }

    static func parse(_ url: URL) throws -> [String: Any]? {
        let text = try String(contentsOf: url, encoding: .utf8)
        return try Yams.load(yaml: text) as? [String: Any]
    }

    static func loadSettings(_ url: URL, into config: inout LoadedConfig) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            guard let doc = try parse(url) else { return }
            if let shortcut = string(doc["search_shortcut"]) { config.settings.searchShortcut = shortcut }
            if let folders = doc["prompt_folders"] as? [Any] {
                config.settings.promptFolders = folders.compactMap(string)
            } else if let folder = string(doc["prompt_folders"]) {
                config.settings.promptFolders = [folder]
            }
            if let name = string(doc["preview_theme"]) {
                if let theme = ThemeMode(rawValue: name.lowercased()) {
                    config.settings.previewTheme = theme
                } else {
                    config.issues.append("\(url.lastPathComponent): preview_theme '\(name)' is not light, dark or system")
                }
            }
            Settings.apply(ints(doc), to: &config.settings.timing)
            for entry in (doc["apps"] as? [[String: Any]]) ?? [] {
                guard let pattern = string(entry["match"]) else {
                    config.issues.append("\(url.lastPathComponent): an apps entry has no 'match'")
                    continue
                }
                config.settings.appRules.append(
                    AppRule(pattern: pattern, disabled: entry["disabled"] as? Bool ?? false, overrides: ints(entry))
                )
            }
        } catch {
            config.issues.append("\(url.lastPathComponent): \(brief(error))")
        }
    }

    static func loadMatchFile(_ url: URL, root: URL, into config: inout LoadedConfig) {
        let name = relativeName(url, root: root)
        do {
            guard let doc = try parse(url) else { return }
            let filter = string(doc["filter_class"])
            for raw in (doc["global_vars"] as? [[String: Any]]) ?? [] {
                if let v = variable(raw) { config.globalVars.append(v) }
            }
            for (index, raw) in ((doc["matches"] as? [[String: Any]]) ?? []).enumerated() {
                var triggers: [String] = []
                if let t = string(raw["trigger"]) { triggers.append(t) }
                if let list = raw["triggers"] as? [Any] { triggers += list.compactMap(string) }
                triggers = triggers.filter { !$0.isEmpty }

                guard let replace = string(raw["replace"]) else {
                    let what = triggers.first ?? string(raw["label"]) ?? "#\(index + 1)"
                    config.issues.append("\(name): match '\(what)' skipped (no plain 'replace')")
                    continue
                }
                if raw["regex"] != nil {
                    config.issues.append("\(name): regex match #\(index + 1) skipped (not supported)")
                    continue
                }
                if raw["word"] as? Bool == true, let t = triggers.first {
                    config.issues.append("\(name): 'word' is ignored for '\(t)'")
                }
                let vars = ((raw["vars"] as? [[String: Any]]) ?? []).compactMap(variable)
                config.snippets.append(
                    Snippet(
                        triggers: triggers,
                        replace: replace,
                        label: string(raw["label"]),
                        searchTerms: (raw["search_terms"] as? [Any])?.compactMap(string) ?? [],
                        vars: vars,
                        appFilter: filter,
                        source: name
                    )
                )
            }
        } catch {
            config.issues.append("\(name): \(brief(error))")
        }
    }

    static func variable(_ raw: [String: Any]) -> Variable? {
        guard let name = string(raw["name"]), let type = string(raw["type"]) else { return nil }
        return Variable(name: name, type: type, params: raw["params"] as? [String: Any] ?? [:])
    }

    static func string(_ value: Any?) -> String? {
        switch value {
        case let s as String: return s
        case let b as Bool: return b ? "true" : "false"
        case let i as Int: return String(i)
        case let d as Double: return String(d)
        default: return nil
        }
    }

    static func ints(_ dict: [String: Any]) -> [String: Int] {
        dict.compactMapValues { $0 as? Int }
    }

    static func relativeName(_ url: URL, root: URL) -> String {
        let base = root.resolvingSymlinksInPath().path + "/"
        let path = url.path
        return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : url.lastPathComponent
    }

    static func brief(_ error: Error) -> String {
        let text = String(describing: error).split(separator: "\n").first.map(String.init) ?? "parse error"
        return text.count > 160 ? String(text.prefix(160)) + "…" : text
    }
}
