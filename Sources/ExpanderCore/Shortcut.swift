import Foundation

public struct Shortcut: Equatable {
    public var command = false
    public var option = false
    public var control = false
    public var shift = false
    public var key: String

    public init?(_ text: String) {
        let parts = text.uppercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let last = parts.last, !last.isEmpty else { return nil }
        key = last
        for part in parts.dropLast() {
            switch part {
            case "CMD", "COMMAND", "META": command = true
            case "ALT", "OPTION", "OPT": option = true
            case "CTRL", "CONTROL": control = true
            case "SHIFT": shift = true
            default: return nil
            }
        }
        guard command || option || control else { return nil }
    }

    public var display: String {
        (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "")
            + (key == "SPACE" ? "Space" : key)
    }
}
