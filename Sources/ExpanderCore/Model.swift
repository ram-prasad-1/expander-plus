import Foundation

public struct Variable {
    public let name: String
    public let type: String
    public let params: [String: Any]

    public init(name: String, type: String, params: [String: Any] = [:]) {
        self.name = name
        self.type = type
        self.params = params
    }
}

public struct Snippet {
    public var triggers: [String]
    public var replace: String
    public var label: String?
    public var searchTerms: [String]
    public var vars: [Variable]
    public var appFilter: String?
    public var source: String

    public init(
        triggers: [String] = [],
        replace: String,
        label: String? = nil,
        searchTerms: [String] = [],
        vars: [Variable] = [],
        appFilter: String? = nil,
        source: String = ""
    ) {
        self.triggers = triggers
        self.replace = replace
        self.label = label
        self.searchTerms = searchTerms
        self.vars = vars
        self.appFilter = appFilter
        self.source = source
    }
}

public struct Prompt {
    public let name: String
    public let url: URL
    public let group: String

    public init(name: String, url: URL, group: String = "") {
        self.name = name
        self.url = url
        self.group = group
    }
}

public struct Timing: Equatable {
    public var keyDelayMs: Int = 10
    public var backspaceSettleMs: Int = 40
    public var perBackspaceMs: Int = 5
    public var postPasteMs: Int = 80
    public var restoreClipboardMs: Int = 300

    public init() {}
}

public struct AppRule {
    public let pattern: String
    public let disabled: Bool
    public let overrides: [String: Int]
}

public enum ThemeMode: String {
    case light, dark, system
}

public struct Settings {
    public var searchShortcut = "ALT+SHIFT+SPACE"
    public var previewTheme = ThemeMode.light
    public var promptFolders: [String]?
    public var timing = Timing()
    public var appRules: [AppRule] = []

    public init() {}

    public func isDisabled(bundleID: String) -> Bool {
        appRules.contains { $0.disabled && regexMatches($0.pattern, bundleID) }
    }

    public func timing(bundleID: String) -> Timing {
        var result = timing
        for rule in appRules where regexMatches(rule.pattern, bundleID) {
            Settings.apply(rule.overrides, to: &result)
        }
        return result
    }

    static func apply(_ values: [String: Int], to timing: inout Timing) {
        if let v = values["key_delay_ms"] { timing.keyDelayMs = v }
        if let v = values["backspace_settle_ms"] { timing.backspaceSettleMs = v }
        if let v = values["per_backspace_ms"] { timing.perBackspaceMs = v }
        if let v = values["post_paste_ms"] { timing.postPasteMs = v }
        if let v = values["restore_clipboard_ms"] { timing.restoreClipboardMs = v }
    }
}

public func regexMatches(_ pattern: String, _ text: String) -> Bool {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
    let range = NSRange(text.startIndex..., in: text)
    return regex.firstMatch(in: text, range: range) != nil
}

public struct LoadedConfig {
    public var root: URL
    public var settings = Settings()
    public var snippets: [Snippet] = []
    public var globalVars: [Variable] = []
    public var prompts: [Prompt] = []
    public var promptFolders: [URL] = []
    public var issues: [String] = []

    public init(root: URL) {
        self.root = root
    }

    public var triggerCount: Int {
        snippets.reduce(0) { $0 + $1.triggers.count }
    }
}
