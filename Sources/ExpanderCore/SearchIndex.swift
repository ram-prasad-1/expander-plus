import Foundation

public struct SearchItem: Equatable {
    public enum Kind: Equatable {
        case snippet(Int)
        case prompt(Int)
    }

    public let kind: Kind
    public let id: String
    public let title: String
    public let badge: String
    public let preview: String
    let keys: [String]
    let body: String
}

public struct SearchIndex {
    public let items: [SearchItem]

    public init(config: LoadedConfig) {
        var items: [SearchItem] = []
        for (index, prompt) in config.prompts.enumerated() {
            let title = prompt.name.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
            let content = (try? String(contentsOf: prompt.url, encoding: .utf8)) ?? ""
            items.append(
                SearchItem(
                    kind: .prompt(index),
                    id: "prompt:" + prompt.url.path,
                    title: title,
                    badge: prompt.group.isEmpty ? "prompt" : prompt.group,
                    preview: SearchIndex.flatten(SearchIndex.plainPreview(content), limit: 400),
                    keys: [title.lowercased(), "prompt"] + prompt.group.lowercased().split(separator: "/").map(String.init),
                    body: SearchIndex.flatten(content, limit: 20000).lowercased()
                )
            )
        }
        for (index, snippet) in config.snippets.enumerated() {
            let preview = SearchIndex.flatten(snippet.replace)
            let title = snippet.label ?? preview
            guard !title.isEmpty else { continue }
            let keys = snippet.triggers + [snippet.label ?? ""] + snippet.searchTerms
            items.append(
                SearchItem(
                    kind: .snippet(index),
                    id: "snippet:\(snippet.source):" + (snippet.triggers.first ?? snippet.label ?? String(preview.prefix(60))),
                    title: title,
                    badge: snippet.triggers.first ?? "",
                    preview: "",
                    keys: keys.filter { !$0.isEmpty }.map { $0.lowercased() },
                    body: preview.lowercased()
                )
            )
        }
        self.items = items
    }

    // Drops frontmatter, a leading heading, rules and fences, and strips block markers.
    public static func withoutFrontmatter(_ markdown: String) -> String {
        var lines = markdown.components(separatedBy: "\n")
        let trimmed = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let first = trimmed.firstIndex(where: { !$0.isEmpty }), trimmed[first] == "---",
              let end = trimmed[(first + 1)...].firstIndex(where: { $0 == "---" || $0 == "..." })
        else { return markdown }
        lines.removeSubrange(...end)
        return lines.joined(separator: "\n")
    }

    public static func plainPreview(_ markdown: String) -> String {
        var lines = withoutFrontmatter(markdown).components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        if let first = lines.firstIndex(where: { !$0.isEmpty }), lines[first].hasPrefix("#") {
            lines.removeSubrange(...first)
        }
        var kept: [String] = []
        for line in lines {
            let isRule = line.count >= 3 && Set(line.filter { $0 != " " }).isSubset(of: ["-"])
                || line.count >= 3 && Set(line.filter { $0 != " " }).isSubset(of: ["*"])
                || line.count >= 3 && Set(line.filter { $0 != " " }).isSubset(of: ["_"])
                || line.count >= 3 && Set(line).isSubset(of: ["="])
                || line.hasPrefix("|") && Set(line).isSubset(of: ["|", "-", ":", " "])
            if line.isEmpty || isRule || line.hasPrefix("```") || line.hasPrefix("~~~") { continue }
            var text = Substring(line)
            while let first = text.first, first == "#" || first == ">" { text = text.dropFirst() }
            kept.append(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "**", with: ""))
        }
        return kept.joined(separator: "\n")
    }

    public static func flatten(_ text: String, limit: Int = 220) -> String {
        let collapsed = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return collapsed.count > limit ? String(collapsed.prefix(limit)) : collapsed
    }

    public func search(_ query: String) -> [SearchItem] {
        let tokens = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !tokens.isEmpty else { return items }
        var scored: [(score: Int, order: Int, item: SearchItem)] = []
        for (order, item) in items.enumerated() {
            var total = 0
            var matchedAll = true
            for token in tokens {
                let score = SearchIndex.score(token, item)
                if score == 0 { matchedAll = false; break }
                total += score
            }
            if matchedAll { scored.append((total, order, item)) }
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.order < $1.order }
        return scored.map(\.item)
    }

    static func score(_ token: String, _ item: SearchItem) -> Int {
        var best = 0
        for key in item.keys {
            if key == token { best = max(best, 100) }
            else if key.hasPrefix(token) { best = max(best, 80) }
            else if key.contains(token) { best = max(best, 60) }
        }
        if best < 50, item.body.hasPrefix(token) { best = max(best, 50) }
        if best < 40, item.body.contains(token) { best = max(best, 40) }
        if best == 0, token.count >= 3, item.keys.contains(where: { isSubsequence(token, of: $0) }) { best = 20 }
        return best
    }

    static func isSubsequence(_ needle: String, of haystack: String) -> Bool {
        var remaining = needle[...]
        for character in haystack {
            if character == remaining.first { remaining = remaining.dropFirst() }
            if remaining.isEmpty { return true }
        }
        return remaining.isEmpty
    }
}
