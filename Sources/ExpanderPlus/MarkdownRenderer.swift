import AppKit
import ExpanderCore

enum MarkdownRenderer {
    private static let bodySize: CGFloat = 13
    private static let codeFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private static let codeFill = Theme.dynamic(0xE8DFCB, 0x2B2B2E)

    static func plain(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: Theme.paneFont, .foregroundColor: Theme.text])
    }

    static func render(_ markdown: String) -> NSAttributedString {
        let source = SearchIndex.withoutFrontmatter(markdown)
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: true,
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        guard let parsed = try? AttributedString(markdown: source, options: options) else { return plain(source) }

        let output = NSMutableAttributedString()
        var paragraph = NSMutableAttributedString()
        var block = Block(nil)
        var intent: PresentationIntent?
        var started = false
        var lastItem: Int?
        var lastRow: Int?
        var codeBox: NSTextBlock?
        var quoteBox: NSTextBlock?

        func close() {
            guard started else { return }
            if block.code, paragraph.string.hasSuffix("\n") {
                paragraph.deleteCharacters(in: NSRange(location: paragraph.length - 1, length: 1))
            }
            paragraph.append(NSAttributedString(string: "\n", attributes: [.font: font(for: block, inline: [])]))
            if !block.code { codeBox = nil }
            if !block.quote { quoteBox = nil }
            if block.code, codeBox == nil { codeBox = box(fill: codeFill, border: 1, padding: 9) }
            if block.quote, quoteBox == nil { quoteBox = bar() }
            let style = paragraphStyle(for: block, box: block.code ? codeBox : (block.quote ? quoteBox : nil))
            paragraph.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: paragraph.length))
            output.append(paragraph)
            paragraph = NSMutableAttributedString()
        }

        for run in parsed.runs {
            if !started || run.presentationIntent != intent {
                let next = Block(run.presentationIntent)
                let sameRow = started && next.table && next.rowID == lastRow
                if !sameRow { close() }
                intent = run.presentationIntent
                block = next
                started = true
                lastRow = next.table ? next.rowID : nil
                if block.listDepth > 0, block.itemID != lastItem {
                    block.startsItem = true
                    let marker = block.ordered ? "\(block.ordinal).\t" : "•\t"
                    paragraph.append(NSAttributedString(string: marker, attributes: attributes(for: block, inline: [], link: false)))
                }
                lastItem = block.itemID
            }
            var text = String(parsed[run.range].characters)
            if block.table { text += "    " }
            if block.rule { text = "" }
            let inline = run.inlinePresentationIntent ?? []
            let piece = NSAttributedString(
                string: text, attributes: attributes(for: block, inline: inline, link: run.link != nil)
            )
            if inline.contains(.code), !block.code, !block.table {
                // Narrow no-break spaces give the tinted background some side padding.
                let pad = NSAttributedString(
                    string: "\u{202F}",
                    attributes: [.font: NSFont.systemFont(ofSize: 11), .backgroundColor: codeFill, .kern: 3]
                )
                paragraph.append(pad)
                paragraph.append(piece)
                paragraph.append(pad)
            } else {
                paragraph.append(piece)
            }
        }
        close()
        if output.string.hasSuffix("\n") {
            output.deleteCharacters(in: NSRange(location: output.length - 1, length: 1))
        }
        return output
    }

    private struct Block {
        var header = 0
        var code = false
        var quote = false
        var rule = false
        var table = false
        var listDepth = 0
        var ordered = false
        var ordinal = 0
        var itemID: Int?
        var rowID: Int?
        var startsItem = false

        init(_ intent: PresentationIntent?) {
            var sawList = false
            for component in intent?.components ?? [] {
                switch component.kind {
                case .header(let level): header = level
                case .codeBlock: code = true
                case .blockQuote: quote = true
                case .thematicBreak: rule = true
                case .table: table = true
                case .tableHeaderRow, .tableRow: rowID = component.identity
                case .listItem(let number):
                    if itemID == nil {
                        itemID = component.identity
                        ordinal = number
                    }
                case .orderedList, .unorderedList:
                    listDepth += 1
                    if !sawList {
                        sawList = true
                        if case .orderedList = component.kind { ordered = true }
                    }
                default: break
                }
            }
        }
    }

    final class LayoutManager: NSLayoutManager {
        override func fillBackgroundRectArray(
            _ rectArray: UnsafePointer<NSRect>, count rectCount: Int, forCharacterRange charRange: NSRange, color: NSColor
        ) {
            // Block borders are filled through here too; only text-height rects get rounded.
            guard rectCount > 0, rectArray[0].height > 8 else {
                super.fillBackgroundRectArray(rectArray, count: rectCount, forCharacterRange: charRange, color: color)
                return
            }
            color.setFill()
            for index in 0..<rectCount {
                NSBezierPath(roundedRect: rectArray[index].insetBy(dx: 0, dy: 0.5), xRadius: 4, yRadius: 4).fill()
            }
        }
    }

    private static func font(for block: Block, inline: InlinePresentationIntent) -> NSFont {
        if block.code || block.table || inline.contains(.code) { return codeFont }
        let size: CGFloat = [0: bodySize, 1: 19, 2: 16, 3: 14][block.header] ?? bodySize
        let bold = block.header > 0 || inline.contains(.stronglyEmphasized)
        let base = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        guard inline.contains(.emphasized) else { return base }
        return NSFont(descriptor: base.fontDescriptor.withSymbolicTraits(.italic), size: size) ?? base
    }

    private static func attributes(for block: Block, inline: InlinePresentationIntent, link: Bool) -> [NSAttributedString.Key: Any] {
        var result: [NSAttributedString.Key: Any] = [
            .font: font(for: block, inline: inline),
            .foregroundColor: link ? Theme.accent : (block.quote ? Theme.dim : Theme.text),
        ]
        if inline.contains(.code), !block.code { result[.backgroundColor] = codeFill }
        if inline.contains(.strikethrough) { result[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return result
    }

    private static func paragraphStyle(for block: Block, box: NSTextBlock?) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = block.code || block.table ? 0 : 7
        if block.header > 0 { style.paragraphSpacingBefore = 5 }
        if block.listDepth > 0 {
            let first = CGFloat(block.listDepth - 1) * 18 + 4
            style.headIndent = first + 16
            style.firstLineHeadIndent = block.startsItem ? first : first + 16
            style.tabStops = [NSTextTab(textAlignment: .left, location: first + 16)]
            style.paragraphSpacing = 3
        }
        if block.rule {
            let line = NSTextBlock()
            line.setContentWidth(100, type: .percentageValueType)
            line.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY)
            line.setBorderColor(Theme.border)
            line.setWidth(6, type: .absoluteValueType, for: .margin, edge: .maxY)
            style.textBlocks = [line]
            style.maximumLineHeight = 2
        }
        if let box { style.textBlocks = [box] }
        return style
    }

    private final class RoundedBlock: NSTextBlock {
        var fill = NSColor.clear

        override func drawBackground(
            withFrame frameRect: NSRect, in controlView: NSView?, characterRange charRange: NSRange,
            layoutManager: NSLayoutManager
        ) {
            var rect = frameRect
            rect.size.height -= width(for: .margin, edge: .maxY)
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
            fill.setFill()
            path.fill()
            Theme.border.setStroke()
            path.stroke()
        }
    }

    private static func box(fill: NSColor, border: CGFloat, padding: CGFloat) -> NSTextBlock {
        let block = RoundedBlock()
        block.fill = fill
        block.setContentWidth(100, type: .percentageValueType)
        block.setWidth(padding, type: .absoluteValueType, for: .padding)
        block.setWidth(9, type: .absoluteValueType, for: .margin, edge: .maxY)
        return block
    }

    private static func bar() -> NSTextBlock {
        let block = NSTextBlock()
        block.setContentWidth(100, type: .percentageValueType)
        block.setBorderColor(Theme.border)
        block.setWidth(3, type: .absoluteValueType, for: .border, edge: .minX)
        block.setWidth(10, type: .absoluteValueType, for: .padding, edge: .minX)
        block.setWidth(6, type: .absoluteValueType, for: .margin, edge: .maxY)
        return block
    }
}
