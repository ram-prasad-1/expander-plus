import XCTest
@testable import ExpanderCore

final class MatcherTests: XCTestCase {
    private func matcher(_ triggers: [String]) -> TriggerMatcher {
        TriggerMatcher(snippets: triggers.map { Snippet(triggers: [$0], replace: $0.uppercased()) })
    }

    private func type(_ text: String, into matcher: inout TriggerMatcher) -> [TriggerMatch] {
        var last: [TriggerMatch] = []
        for character in text { last = matcher.append(String(character)) }
        return last
    }

    func testFiresWhenTriggerCompletes() {
        var m = matcher(["cll", ";obd"])
        XCTAssertTrue(m.append("c").isEmpty)
        XCTAssertTrue(m.append("l").isEmpty)
        XCTAssertEqual(m.append("l").first?.trigger, "cll")
    }

    func testMatchesAsSuffixOfLongerText() {
        var m = matcher(["cll"])
        XCTAssertEqual(type("xyzcll", into: &m).first?.snippetIndex, 0)
    }

    func testLongestTriggerComesFirst() {
        var m = matcher(["ab", "cab"])
        XCTAssertEqual(type("cab", into: &m).map(\.trigger), ["cab", "ab"])
    }

    func testBackspaceRemovesLastCharacter() {
        var m = matcher(["cll"])
        _ = type("clx", into: &m)
        m.backspace()
        XCTAssertEqual(m.append("l").first?.trigger, "cll")
    }

    func testResetClearsBuffer() {
        var m = matcher(["cll"])
        _ = type("cl", into: &m)
        m.reset()
        XCTAssertTrue(m.append("l").isEmpty)
    }

    func testBufferKeepsEnoughForLongestTrigger() {
        var m = matcher(["abcdefgh"])
        XCTAssertEqual(type(String(repeating: "z", count: 50) + "abcdefgh", into: &m).count, 1)
    }
}

final class RendererTests: XCTestCase {
    func testCaretMarkerIsRemovedAndCounted() {
        let rendered = Renderer.render(Snippet(replace: "console.log($|$)"))
        XCTAssertEqual(rendered, Rendered(text: "console.log()", caretBack: 1))
    }

    func testNoCaretMarker() {
        XCTAssertEqual(Renderer.render(Snippet(replace: "plain")), Rendered(text: "plain", caretBack: 0))
    }

    func testCaretCountsNewlinesAfterMarker() {
        let rendered = Renderer.render(Snippet(replace: "try {\n  $|$\n} catch {}\n"))
        XCTAssertEqual(rendered.text, "try {\n  \n} catch {}\n")
        XCTAssertEqual(rendered.caretBack, "\n} catch {}\n".count)
    }

    func testDateVariable() {
        var env = RenderEnvironment()
        env.now = { Date(timeIntervalSince1970: 1_798_227_975) }
        let snippet = Snippet(
            replace: "on {{d}}",
            vars: [Variable(name: "d", type: "date", params: ["format": "%Y"])]
        )
        XCTAssertEqual(Renderer.render(snippet, env: env).text, "on 2026")
    }

    func testShellVariableIsTrimmedAndCanUseEarlierVars() {
        var env = RenderEnvironment()
        var seen = ""
        env.shell = { seen = $0; return "out\n" }
        let snippet = Snippet(
            replace: "[{{b}}]",
            vars: [
                Variable(name: "a", type: "echo", params: ["echo": "hi"]),
                Variable(name: "b", type: "shell", params: ["cmd": "echo {{a}}"]),
            ]
        )
        XCTAssertEqual(Renderer.render(snippet, env: env).text, "[out]")
        XCTAssertEqual(seen, "echo hi")
    }

    func testRealShellRuns() {
        let snippet = Snippet(replace: "{{o}}", vars: [Variable(name: "o", type: "shell", params: ["cmd": "printf 'a b'"])])
        XCTAssertEqual(Renderer.render(snippet).text, "a b")
    }

    func testUnknownPlaceholderIsLeftAlone() {
        XCTAssertEqual(Renderer.render(Snippet(replace: "{{nope}} and {x}")).text, "{{nope}} and {x}")
    }

    func testGlobalVars() {
        let snippet = Snippet(replace: "{{g}}!")
        let globals = [Variable(name: "g", type: "echo", params: ["echo": "hey"])]
        XCTAssertEqual(Renderer.render(snippet, globalVars: globals).text, "hey!")
    }
}

final class ConfigLoaderTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("expander-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("match/apps"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("prompts"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func write(_ path: String, _ text: String) throws {
        try text.write(to: root.appendingPathComponent(path), atomically: true, encoding: .utf8)
    }

    func testLoadsMatchesPromptsAndSettings() throws {
        try write("match/base.yml", """
        matches:
          - trigger: "cll"
            replace: "console.log($|$)"
          - triggers: ["a1", "a2"]
            replace: 1111
          - label: "Prompt: Disk"
            search_terms: ["disk"]
            replace: "{{p}}"
            vars:
              - name: p
                type: shell
                params:
                  cmd: "echo hi"
          - trigger: "tryc"
            replace: |
              try {
                $|$
              }
          - regex: "x(\\\\d)"
            replace: "nope"
          - trigger: "img"
            image_path: "/tmp/a.png"
        """)
        try write("match/apps/obsidian.yml", """
        filter_class: "md.obsidian"
        matches:
          - trigger: ";com"
            replace: ""
        """)
        try write("match/_private.yml", "matches:\n  - trigger: zz\n    replace: hidden\n")
        try write("prompts/disk-cleanup.md", "Clean the disk\n")
        try write("expander-plus.yml", """
        search_shortcut: ALT+SPACE
        preview_theme: dark
        post_paste_ms: 120
        apps:
          - match: 'com\\.microsoft\\.VSCode'
            backspace_settle_ms: 90
          - match: 'com\\.example\\.off'
            disabled: true
        """)

        let config = ConfigLoader.load(root: root)
        XCTAssertEqual(config.snippets.count, 5)
        XCTAssertEqual(config.triggerCount, 5)
        XCTAssertEqual(config.snippets[0].replace, "")
        XCTAssertEqual(config.snippets[0].appFilter, "md.obsidian")
        XCTAssertEqual(config.snippets[1].replace, "console.log($|$)")
        XCTAssertNil(config.snippets[1].appFilter)
        XCTAssertEqual(config.snippets[2].replace, "1111")
        XCTAssertEqual(config.snippets[2].triggers, ["a1", "a2"])
        XCTAssertEqual(config.snippets[3].label, "Prompt: Disk")
        XCTAssertEqual(config.snippets[3].vars.first?.type, "shell")
        XCTAssertEqual(config.snippets[4].replace, "try {\n  $|$\n}\n")
        XCTAssertEqual(config.prompts.map(\.name), ["disk-cleanup"])
        XCTAssertEqual(config.issues.count, 2)

        XCTAssertEqual(config.settings.searchShortcut, "ALT+SPACE")
        XCTAssertEqual(config.settings.previewTheme, .dark)
        XCTAssertEqual(config.settings.timing.postPasteMs, 120)
        XCTAssertEqual(config.settings.timing(bundleID: "com.microsoft.VSCode").backspaceSettleMs, 90)
        XCTAssertEqual(config.settings.timing(bundleID: "com.apple.TextEdit").backspaceSettleMs, 40)
        XCTAssertTrue(config.settings.isDisabled(bundleID: "com.example.off"))
        XCTAssertFalse(config.settings.isDisabled(bundleID: "com.apple.TextEdit"))
    }

    func testBrokenYamlIsReportedNotFatal() throws {
        try write("match/bad.yml", "matches:\n  - trigger: \"x\n")
        try write("match/good.yml", "matches:\n  - trigger: ok\n    replace: fine\n")
        let config = ConfigLoader.load(root: root)
        XCTAssertEqual(config.snippets.map(\.replace), ["fine"])
        XCTAssertEqual(config.issues.count, 1)
    }

    func testMissingFolderIsReported() {
        let config = ConfigLoader.load(root: root.appendingPathComponent("nowhere"))
        XCTAssertTrue(config.snippets.isEmpty && config.prompts.isEmpty)
        XCTAssertEqual(config.issues.count, 1)
    }

    func testPromptFoldersNestedOverlappingAndMissing() throws {
        let fm = FileManager.default
        let outside = fm.temporaryDirectory.appendingPathComponent("expander-prompts-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: outside) }
        try fm.createDirectory(at: outside.appendingPathComponent("reviews/db"), withIntermediateDirectories: true)
        try fm.createDirectory(at: outside.appendingPathComponent(".hidden"), withIntermediateDirectories: true)
        try "a".write(to: outside.appendingPathComponent("top.md"), atomically: true, encoding: .utf8)
        try "b".write(to: outside.appendingPathComponent("reviews/db/migration.md"), atomically: true, encoding: .utf8)
        try "c".write(to: outside.appendingPathComponent(".hidden/secret.md"), atomically: true, encoding: .utf8)
        try "d".write(to: outside.appendingPathComponent("reviews/_draft.md"), atomically: true, encoding: .utf8)
        try "e".write(to: outside.appendingPathComponent("reviews/notes.json"), atomically: true, encoding: .utf8)
        try fm.createDirectory(at: root.appendingPathComponent("extra"), withIntermediateDirectories: true)
        try write("extra/local.md", "f")
        try write("prompts/ignored.md", "g")
        try write("expander-plus.yml", """
        prompt_folders:
          - extra
          - \(outside.path)
          - \(outside.path)/reviews
          - /nowhere/at/all
        """)

        let config = ConfigLoader.load(root: root)
        XCTAssertEqual(config.prompts.map(\.name), ["local", "migration", "top"])
        XCTAssertEqual(config.prompts.map(\.group), ["", "reviews/db", ""])
        XCTAssertEqual(config.promptFolders.count, 3)
        XCTAssertEqual(config.issues, ["Prompt folder not found: /nowhere/at/all"])

        let index = SearchIndex(config: config)
        XCTAssertEqual(index.search("reviews").map(\.title), ["migration"])
        XCTAssertEqual(index.search("migration").first?.badge, "reviews/db")
        XCTAssertEqual(index.search("top").first?.badge, "prompt")
    }

    func testPromptFoldersDefaultToPromptsFolder() throws {
        try FileManager.default.createDirectory(at: root.appendingPathComponent("prompts/nested"), withIntermediateDirectories: true)
        try write("prompts/nested/deep.md", "x")
        let config = ConfigLoader.load(root: root)
        XCTAssertEqual(config.prompts.map(\.group), ["nested"])
        XCTAssertTrue(config.issues.isEmpty)
    }

    func testThemeDefaultsToLightAndRejectsUnknownValues() throws {
        XCTAssertEqual(ConfigLoader.load(root: root).settings.previewTheme, .light)
        try write("expander-plus.yml", "preview_theme: neon\n")
        let config = ConfigLoader.load(root: root)
        XCTAssertEqual(config.settings.previewTheme, .light)
        XCTAssertEqual(config.issues.count, 1)
    }

    func testEmptyFolderGivesEmptyConfig() {
        let config = ConfigLoader.load(root: root)
        XCTAssertTrue(config.snippets.isEmpty && config.prompts.isEmpty && config.issues.isEmpty)
    }

    func testConfigFolderResolutionOrder() throws {
        let suite = "expander-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertTrue(ConfigLoader.defaultRoot(environment: [:], defaults: defaults).path.hasSuffix("/.config/expander-plus"))
        ConfigLoader.setRoot(URL(fileURLWithPath: "/tmp/chosen/../chosen"), defaults: defaults)
        XCTAssertEqual(ConfigLoader.defaultRoot(environment: [:], defaults: defaults).path, "/tmp/chosen")
        let fromEnv = ConfigLoader.defaultRoot(environment: ["EXPANDER_PLUS_CONFIG": "/tmp/env"], defaults: defaults)
        XCTAssertEqual(fromEnv.path, "/tmp/env")
    }
}

final class SearchTests: XCTestCase {
    private func index() -> SearchIndex {
        var config = LoadedConfig(root: URL(fileURLWithPath: "/"))
        config.snippets = [
            Snippet(triggers: ["afn"], replace: "const fn$|$ = async () => {};"),
            Snippet(triggers: ["rstate"], replace: "const [value$|$, setValue] = useState();"),
            Snippet(triggers: ["const"], replace: "something else"),
            Snippet(replace: "{{p}}", label: "Prompt: Disk cleanup", searchTerms: ["storage"]),
        ]
        config.prompts = [Prompt(name: "code-review", url: URL(fileURLWithPath: "/tmp/code-review.md"))]
        return SearchIndex(config: config)
    }

    func testEmptyQueryListsEverything() {
        XCTAssertEqual(index().search("  ").count, 5)
    }

    func testTriggerMatchRanksAboveBodyMatch() {
        let results = index().search("const")
        XCTAssertEqual(results.map(\.badge), ["const", "afn", "rstate"])
    }

    func testSearchTermsAndLabels() {
        XCTAssertEqual(index().search("storage").first?.title, "Prompt: Disk cleanup")
        XCTAssertEqual(index().search("disk clean").count, 1)
    }

    func testPromptFilesAreSearchableByName() {
        let results = index().search("review")
        XCTAssertEqual(results.first?.kind, .prompt(0))
        XCTAssertEqual(results.first?.title, "code review")
    }

    func testPromptPreviewAndContentSearch() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("expander-\(UUID().uuidString).md")
        try "# Review\n\nCheck the   migration\nfor locking issues.\n".write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        var config = LoadedConfig(root: URL(fileURLWithPath: "/"))
        config.prompts = [Prompt(name: "db-review", url: url)]
        let index = SearchIndex(config: config)
        XCTAssertEqual(index.items.first?.preview, "Check the migration for locking issues.")
        XCTAssertEqual(index.search("locking").first?.kind, .prompt(0))
    }

    func testPlainPreviewStripsMarkdownStructure() {
        let markdown = """
        ---
        title: Disk cleanup
        tags: [mac]
        ---

        # Disk cleanup prompt

        ---

        My Mac's **data volume** is filling up.

        ## Steps
        > Start with caches
        ```sh
        du -sh ~/Library
        ```
        - keep-this-item
        ***
        """
        XCTAssertEqual(
            SearchIndex.plainPreview(markdown),
            "My Mac's data volume is filling up.\nSteps\nStart with caches\ndu -sh ~/Library\n- keep-this-item"
        )
    }

    func testPlainPreviewKeepsOrdinaryFirstLine() {
        XCTAssertEqual(SearchIndex.plainPreview("Just text\n---\nmore"), "Just text\nmore")
    }

    func testItemIdentityIsStableAcrossReorderingAndChangesOnRename() {
        var config = LoadedConfig(root: URL(fileURLWithPath: "/"))
        config.snippets = [
            Snippet(triggers: ["afn"], replace: "one", source: "match/js.yml"),
            Snippet(replace: "two", label: "Labelled", source: "match/js.yml"),
        ]
        config.prompts = [Prompt(name: "review", url: URL(fileURLWithPath: "/p/review.md"))]
        let before = SearchIndex(config: config).items.map(\.id)
        XCTAssertEqual(before, ["prompt:/p/review.md", "snippet:match/js.yml:afn", "snippet:match/js.yml:Labelled"])

        config.snippets.reverse()
        config.snippets[1].replace = "edited"
        XCTAssertEqual(Set(SearchIndex(config: config).items.map(\.id)), Set(before))

        config.prompts = [Prompt(name: "renamed", url: URL(fileURLWithPath: "/p/renamed.md"))]
        XCTAssertFalse(SearchIndex(config: config).items.map(\.id).contains("prompt:/p/review.md"))
    }

    func testAllTokensMustMatch() {
        XCTAssertTrue(index().search("const zebra").isEmpty)
    }

    func testFlattenCollapsesWhitespace() {
        XCTAssertEqual(SearchIndex.flatten("a\n   b\t c"), "a b c")
    }
}

final class ShortcutTests: XCTestCase {
    func testParsesModifiersAndKey() {
        let shortcut = Shortcut("alt+shift+space")
        XCTAssertEqual(shortcut?.key, "SPACE")
        XCTAssertEqual(shortcut?.option, true)
        XCTAssertEqual(shortcut?.shift, true)
        XCTAssertEqual(shortcut?.display, "⌥⇧Space")
    }

    func testRejectsBareKeysAndUnknownModifiers() {
        XCTAssertNil(Shortcut("SPACE"))
        XCTAssertNil(Shortcut("HYPER+K"))
        XCTAssertNil(Shortcut("SHIFT+K"))
    }
}
