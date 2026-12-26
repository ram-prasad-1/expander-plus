import Foundation

public struct TriggerMatch: Equatable {
    public let trigger: String
    public let snippetIndex: Int
}

public struct TriggerMatcher {
    private var buffer: [Character] = []
    private var byLastChar: [Character: [(chars: [Character], index: Int)]] = [:]
    private let capacity: Int

    public init(snippets: [Snippet]) {
        var longest = 1
        for (index, snippet) in snippets.enumerated() {
            for trigger in snippet.triggers {
                let chars = Array(trigger)
                guard let last = chars.last else { continue }
                byLastChar[last, default: []].append((chars, index))
                longest = max(longest, chars.count)
            }
        }
        for key in byLastChar.keys {
            byLastChar[key]?.sort { $0.chars.count > $1.chars.count }
        }
        capacity = longest
    }

    public mutating func reset() {
        buffer.removeAll(keepingCapacity: true)
    }

    public mutating func backspace() {
        if !buffer.isEmpty { buffer.removeLast() }
    }

    // Candidates are returned longest first; the caller picks the first one allowed in the current app.
    public mutating func append(_ text: String) -> [TriggerMatch] {
        buffer.append(contentsOf: text)
        if buffer.count > capacity { buffer.removeFirst(buffer.count - capacity) }
        guard let last = buffer.last, let candidates = byLastChar[last] else { return [] }
        return candidates.compactMap { candidate in
            guard candidate.chars.count <= buffer.count,
                  buffer[(buffer.count - candidate.chars.count)...].elementsEqual(candidate.chars)
            else { return nil }
            return TriggerMatch(trigger: String(candidate.chars), snippetIndex: candidate.index)
        }
    }
}
