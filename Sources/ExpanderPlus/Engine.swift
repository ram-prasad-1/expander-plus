import AppKit
import ExpanderCore

final class Engine {
    private static let browserPattern =
        #"^(com\.google\.Chrome|org\.chromium\.|com\.brave\.Browser|com\.microsoft\.edgemac|com\.vivaldi\.|company\.thebrowser\.|com\.apple\.Safari|org\.mozilla\.firefox)"#

    private let injector = Injector()
    private var tap: CFMachPort?
    private var matcher = TriggerMatcher(snippets: [])
    private var config = LoadedConfig(root: URL(fileURLWithPath: "/"))
    private var frontBundleID = ""
    private var frontDisabled = false

    var paused = false
    var panelVisible: () -> Bool = { false }

    var tapInstalled: Bool { tap != nil }

    func update(_ config: LoadedConfig) {
        self.config = config
        matcher = TriggerMatcher(snippets: config.snippets)
        frontDisabled = config.settings.isDisabled(bundleID: frontBundleID)
    }

    func frontAppChanged(_ bundleID: String?) {
        frontBundleID = bundleID ?? ""
        frontDisabled = config.settings.isDisabled(bundleID: frontBundleID)
        matcher.reset()
    }

    func install() -> Bool {
        let types: [CGEventType] = [.keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let engine = Unmanaged<Engine>.fromOpaque(refcon).takeUnretainedValue()
            return engine.handle(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        return true
    }

    func insert(name: String, _ produce: @escaping () -> Rendered?) {
        injector.beginHold()
        injector.inject(
            backspaces: 0,
            timing: config.settings.timing(bundleID: frontBundleID),
            name: name,
            produce: produce
        )
    }

    func render(_ snippet: Snippet) -> Rendered {
        var env = RenderEnvironment()
        env.clipboard = {
            Thread.isMainThread
                ? NSPasteboard.general.string(forType: .string)
                : DispatchQueue.main.sync { NSPasteboard.general.string(forType: .string) }
        }
        return Renderer.render(snippet, globalVars: config.globalVars, env: env)
    }

    // Returns true when the event must be swallowed.
    private func handle(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        let tag = event.getIntegerValueField(.eventSourceUserData)
        if tag == Injector.syntheticTag { return false }
        guard type == .keyDown || type == .keyUp else {
            matcher.reset()
            return false
        }
        if injector.shouldHold(event, replayed: tag == Injector.replayTag) { return true }
        guard type == .keyDown else { return false }
        guard !paused, !frontDisabled, !panelVisible() else {
            matcher.reset()
            return false
        }
        let flags = event.flags
        if flags.contains(.maskCommand) || flags.contains(.maskControl) {
            matcher.reset()
            return false
        }
        if event.getIntegerValueField(.keyboardEventKeycode) == 51 {
            matcher.backspace()
            return false
        }
        guard let text = Engine.typedText(event) else {
            matcher.reset()
            return false
        }
        let candidates = matcher.append(text)
        guard let match = candidates.first(where: { allowed(config.snippets[$0.snippetIndex]) }) else { return false }
        matcher.reset()

        let snippet = config.snippets[match.snippetIndex]
        injector.beginHold()
        // The final trigger key is swallowed, so one fewer character needs deleting.
        injector.inject(
            backspaces: match.trigger.count - 1,
            selectionAware: regexMatches(Engine.browserPattern, frontBundleID),
            timing: config.settings.timing(bundleID: frontBundleID),
            name: "trigger '\(match.trigger)'"
        ) { [weak self] in self?.render(snippet) }
        return true
    }

    private func allowed(_ snippet: Snippet) -> Bool {
        guard let filter = snippet.appFilter else { return true }
        return regexMatches(filter, frontBundleID)
    }

    private static func typedText(_ event: CGEvent) -> String? {
        var length = 0
        var units = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
        guard length > 0 else { return nil }
        let text = String(utf16CodeUnits: units, count: length)
        let isControl = text.unicodeScalars.contains {
            $0.value < 0x20 || $0.value == 0x7F || (0xF700...0xF8FF).contains($0.value)
        }
        return isControl ? nil : text
    }
}
