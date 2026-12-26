import Foundation

public struct Rendered: Equatable {
    public let text: String
    public let caretBack: Int

    public init(text: String, caretBack: Int = 0) {
        self.text = text
        self.caretBack = caretBack
    }
}

public struct RenderEnvironment {
    public var now: () -> Date = { Date() }
    public var shell: (String) -> String? = { ShellRunner.run($0) }
    public var clipboard: () -> String? = { nil }

    public init() {}
}

public enum Renderer {
    public static let caretMarker = "$|$"

    public static func render(_ snippet: Snippet, globalVars: [Variable] = [], env: RenderEnvironment = .init()) -> Rendered {
        var values: [String: String] = [:]
        for variable in globalVars + snippet.vars {
            values[variable.name] = evaluate(variable, values: values, env: env)
        }
        return splitCaret(substitute(snippet.replace, values))
    }

    public static func splitCaret(_ text: String) -> Rendered {
        guard let range = text.range(of: caretMarker) else { return Rendered(text: text) }
        let after = text[range.upperBound...]
        return Rendered(text: String(text[..<range.lowerBound]) + after, caretBack: after.count)
    }

    static func substitute(_ template: String, _ values: [String: String]) -> String {
        guard template.contains("{{") else { return template }
        let regex = try! NSRegularExpression(pattern: #"\{\{\s*([A-Za-z0-9_.]+)\s*\}\}"#)
        let source = template as NSString
        var result = ""
        var cursor = 0
        for match in regex.matches(in: template, range: NSRange(location: 0, length: source.length)) {
            result += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let name = source.substring(with: match.range(at: 1))
            result += values[name] ?? source.substring(with: match.range)
            cursor = match.range.location + match.range.length
        }
        return result + source.substring(from: cursor)
    }

    static func evaluate(_ variable: Variable, values: [String: String], env: RenderEnvironment) -> String {
        let params = variable.params
        switch variable.type {
        case "date":
            let offset = (params["offset"] as? Int).map(TimeInterval.init) ?? 0
            let format = params["format"] as? String ?? "%Y-%m-%d"
            return strftime(format, env.now().addingTimeInterval(offset))
        case "shell":
            guard let cmd = params["cmd"] as? String else { return "" }
            let output = env.shell(substitute(cmd, values)) ?? ""
            let trim = params["trim"] as? Bool ?? true
            return trim ? output.trimmingCharacters(in: .whitespacesAndNewlines) : output
        case "clipboard":
            return env.clipboard() ?? ""
        case "echo":
            return substitute(params["echo"] as? String ?? "", values)
        case "random":
            return (params["choices"] as? [Any])?.randomElement().flatMap { $0 as? String } ?? ""
        default:
            return ""
        }
    }

    static func strftime(_ format: String, _ date: Date) -> String {
        var time = time_t(date.timeIntervalSince1970)
        var parts = tm()
        localtime_r(&time, &parts)
        var buffer = [CChar](repeating: 0, count: 512)
        let length = Foundation.strftime(&buffer, buffer.count, format, &parts)
        return String(decoding: buffer.prefix(length).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

public enum ShellRunner {
    public static func run(_ command: String, timeout: TimeInterval = 5) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin")
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }

        let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        killer.cancel()
        return String(data: data, encoding: .utf8)
    }
}
