import Foundation

/// Converts clipboard HTML to Markdown: headings, paragraphs, bold, italic,
/// strikethrough, links, lists (nested), tables, code, blockquotes and images.
/// Anything else is reduced to its text.
public final class HTMLToMarkdown {
    /// Called for every <img>. Returns the Markdown target for the image
    /// (file name or URL), or nil to drop the image and keep only its alt text.
    public typealias ImageResolver = (_ src: String, _ alt: String) -> String?

    /// An <img> with the size the page gives it (attribute or inline style, in px).
    public struct ImageTag {
        public let src: String
        public let alt: String
        public let width: Double?
        public let height: Double?
        /// Addresses from `srcset`, as written (they may be relative or start with //).
        /// Safari archives the one it showed, often the 2x one, not `src`.
        public let srcset: [String]
    }

    private let resolveImage: (ImageTag) -> String?
    private var boldDepth = 0
    private var italicDepth = 0
    private var strikeDepth = 0

    public init(images: @escaping ImageResolver) {
        self.resolveImage = { images($0.src, $0.alt) }
    }

    public init(tags: @escaping (ImageTag) -> String?) {
        self.resolveImage = tags
    }

    public static func convert(_ html: String, images: @escaping ImageResolver = { src, _ in src }) -> String {
        HTMLToMarkdown(images: images).convert(html)
    }

    public static func convert(_ html: String, tags: @escaping (ImageTag) -> String?) -> String {
        HTMLToMarkdown(tags: tags).convert(html)
    }

    /// The URLs of a srcset attribute ("a.png 1x, b.png 2x"), in order, without descriptors.
    /// A URL runs to the next whitespace (it may contain commas); a trailing comma ends it.
    static func srcsetURLs(_ attribute: String?) -> [String] {
        guard let attribute else { return [] }
        var out: [String] = []
        var rest = Substring(attribute)
        while true {
            rest = rest.drop(while: { $0.isWhitespace || $0 == "," })
            if rest.isEmpty { break }
            var url = rest.prefix(while: { !$0.isWhitespace })
            rest = rest.dropFirst(url.count)
            var endsCandidate = false
            while url.hasSuffix(",") { url = url.dropLast(); endsCandidate = true }
            if !url.isEmpty { out.append(String(url)) }
            if !endsCandidate {
                // Skip the descriptors ("2x", "300w") up to the comma that ends the candidate.
                var depth = 0
                while let c = rest.first {
                    rest = rest.dropFirst()
                    if c == "(" { depth += 1 } else if c == ")" { depth = max(0, depth - 1) }
                    else if c == "," && depth == 0 { break }
                }
            }
        }
        return out
    }

    /// Size in px from `style` (wins, as in CSS) or the width/height attribute.
    /// Nil when not given or not in px ("50%", "auto").
    static func declaredSize(_ node: HTMLNode, _ name: String) -> Double? {
        if let style = node["style"] {
            for decl in style.split(separator: ";") {
                let pair = decl.split(separator: ":", maxSplits: 1)
                guard pair.count == 2, pair[0].trimmingCharacters(in: .whitespaces).lowercased() == name else { continue }
                if let v = pixels(String(pair[1])) { return v }
            }
        }
        return node[name].flatMap(pixels)
    }

    /// "1", "1px", " 0.5 px !important" -> number; anything else nil.
    static func pixels(_ raw: String) -> Double? {
        var s = raw.lowercased().replacingOccurrences(of: "!important", with: "").trimmingCharacters(in: .whitespaces)
        if s.hasSuffix("px") { s = String(s.dropLast(2)).trimmingCharacters(in: .whitespaces) }
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), let v = Double(s) else { return nil }
        return v
    }

    public func convert(_ html: String) -> String {
        let root = HTMLParser.parse(html)
        let md = join(blocks(root.children), tight: false)
        return md.isEmpty ? "" : md + "\n"
    }

    // MARK: - Element classes

    private static let blockElements: Set<String> = [
        "address", "article", "aside", "blockquote", "body", "caption", "center", "dd", "details",
        "dialog", "div", "dl", "dt", "fieldset", "figcaption", "figure", "footer", "form",
        "h1", "h2", "h3", "h4", "h5", "h6", "header", "hgroup", "hr", "html", "li", "main",
        "menu", "nav", "ol", "p", "pre", "section", "summary", "table", "tbody", "td", "tfoot",
        "th", "thead", "tr", "ul",
    ]

    private static let ignored: Set<String> = [
        "head", "script", "style", "title", "meta", "link", "template", "noscript", "iframe",
        "object", "embed", "select", "option", "svg", "canvas", "audio", "video", "button",
        "colgroup", "col",
    ]

    private struct Block {
        var text: String
        var isList: Bool
    }

    // MARK: - Blocks

    private func blocks(_ nodes: [HTMLNode]) -> [Block] {
        var out: [Block] = []
        var inline = ""
        func flush() {
            let p = normalizeInline(inline)
            if !p.isEmpty { out.append(Block(text: p, isList: false)) }
            inline = ""
        }
        for node in nodes {
            if node.kind == .element {
                if Self.ignored.contains(node.name) { continue }
                if Self.blockElements.contains(node.name) {
                    flush()
                    out += block(node)
                    continue
                }
            }
            inline += self.inline(node)
        }
        flush()
        return out
    }

    private func join(_ blocks: [Block], tight: Bool) -> String {
        var s = ""
        for (k, b) in blocks.enumerated() {
            if k > 0 { s += (tight && b.isList) ? "\n" : "\n\n" }
            s += b.text
        }
        return s
    }

    private func block(_ el: HTMLNode) -> [Block] {
        switch el.name {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            let level = Int(String(el.name.last!)) ?? 1
            let text = normalizeInline(inlineChildren(el)).replacingOccurrences(of: "\n", with: " ")
            if text.isEmpty { return [] }
            return [Block(text: String(repeating: "#", count: level) + " " + text, isList: false)]
        case "pre":
            return codeBlock(el)
        case "hr":
            return [Block(text: "---", isList: false)]
        case "blockquote":
            let inner = join(blocks(el.children), tight: false)
            if inner.isEmpty { return [] }
            let quoted = inner.split(separator: "\n", omittingEmptySubsequences: false)
                .map { $0.isEmpty ? ">" : "> " + $0 }
                .joined(separator: "\n")
            return [Block(text: quoted, isList: false)]
        case "ul", "menu":
            return list(el, ordered: false)
        case "ol":
            return list(el, ordered: true)
        case "li":
            // <li> outside of a list
            let content = join(blocks(el.children), tight: true)
            return content.isEmpty ? [] : [Block(text: indentItem(content, marker: "- "), isList: true)]
        case "table":
            return table(el)
        default:
            return blocks(el.children)
        }
    }

    private func codeBlock(_ el: HTMLNode) -> [Block] {
        var code = rawText(el)
        if code.hasPrefix("\r\n") { code.removeFirst(2) } else if code.hasPrefix("\n") { code.removeFirst() }
        while code.hasSuffix("\n") || code.hasSuffix("\r") { code.removeLast() }
        var language = languageClass(el)
        if language == nil, let codeChild = el.children.first(where: { $0.name == "code" }) {
            language = languageClass(codeChild)
        }
        let fence = String(repeating: "`", count: max(3, longestRun(of: "`", in: code) + 1))
        return [Block(text: fence + (language ?? "") + "\n" + code + "\n" + fence, isList: false)]
    }

    private func languageClass(_ el: HTMLNode) -> String? {
        guard let cls = el["class"] else { return nil }
        for token in cls.split(separator: " ") {
            for prefix in ["language-", "lang-"] where token.hasPrefix(prefix) {
                let lang = String(token.dropFirst(prefix.count))
                if !lang.isEmpty { return lang }
            }
        }
        return nil
    }

    private func list(_ el: HTMLNode, ordered: Bool) -> [Block] {
        var items: [String] = []
        var number = Int(el["start"] ?? "") ?? 1
        for child in el.children {
            if child.kind == .element && child.name == "li" {
                let marker = ordered ? "\(number). " : "- "
                number += 1
                let content = join(blocks(child.children), tight: true)
                items.append(content.isEmpty ? String(marker.dropLast()) : indentItem(content, marker: marker))
            } else if child.kind == .element && (child.name == "ul" || child.name == "ol") {
                // A list directly inside a list (invalid HTML, but common): nest it under the previous item.
                let nested = list(child, ordered: child.name == "ol").map(\.text).joined(separator: "\n")
                if nested.isEmpty { continue }
                let width = items.isEmpty ? 0 : (ordered ? "\(number - 1). ".count : 2)
                let indented = indent(nested, by: width)
                if items.isEmpty { items.append(indented) } else { items[items.count - 1] += "\n" + indented }
            } else {
                let stray = join(blocks([child]), tight: true)
                if !stray.isEmpty { items.append(stray) }
            }
        }
        if items.isEmpty { return [] }
        return [Block(text: items.joined(separator: "\n"), isList: true)]
    }

    private func indentItem(_ content: String, marker: String) -> String {
        let lines = content.split(separator: "\n", omittingEmptySubsequences: false)
        let pad = String(repeating: " ", count: marker.count)
        var out = marker + lines[0]
        for line in lines.dropFirst() {
            out += "\n" + (line.isEmpty ? "" : pad + line)
        }
        return out
    }

    private func indent(_ text: String, by width: Int) -> String {
        let pad = String(repeating: " ", count: width)
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.isEmpty ? "" : pad + $0 }
            .joined(separator: "\n")
    }

    private func table(_ el: HTMLNode) -> [Block] {
        var rows: [[String]] = []
        var caption: [Block] = []
        func collect(_ node: HTMLNode) {
            for child in node.children where child.kind == .element {
                switch child.name {
                case "tr":
                    let cells = child.children.filter { $0.kind == .element && ($0.name == "td" || $0.name == "th") }
                    rows.append(cells.map(cellText))
                case "thead", "tbody", "tfoot":
                    collect(child)
                case "caption":
                    caption = blocks(child.children)
                default:
                    break
                }
            }
        }
        collect(el)
        rows = rows.filter { !$0.isEmpty }
        guard !rows.isEmpty else { return caption }
        let columns = rows.map(\.count).max() ?? 1
        func line(_ cells: [String]) -> String {
            let padded = cells + Array(repeating: "", count: columns - cells.count)
            return "| " + padded.joined(separator: " | ") + " |"
        }
        var lines = [line(rows[0]), "|" + Array(repeating: " --- |", count: columns).joined()]
        for row in rows.dropFirst() { lines.append(line(row)) }
        return caption + [Block(text: lines.joined(separator: "\n"), isList: false)]
    }

    private func cellText(_ cell: HTMLNode) -> String {
        join(blocks(cell.children), tight: false)
            .replacingOccurrences(of: "\n\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "|", with: "\\|")
    }

    // MARK: - Inline

    private func inlineChildren(_ el: HTMLNode) -> String {
        var s = ""
        for child in el.children { s += inline(child) }
        return s
    }

    private func inline(_ node: HTMLNode) -> String {
        if node.kind == .text { return collapseWhitespace(node.text) }
        let style = (node["style"] ?? "").lowercased().replacingOccurrences(of: " ", with: "")
        switch node.name {
        case _ where Self.ignored.contains(node.name):
            return ""
        case "br":
            return "\n"
        case "img":
            return image(node)
        case "strong", "b":
            if style.contains("font-weight:normal") || style.contains("font-weight:400") { return styled(node, style: style) }
            return bold { inlineChildren(node) }
        case "em", "i", "cite", "var", "dfn":
            return italic { inlineChildren(node) }
        case "s", "del", "strike":
            return strike { inlineChildren(node) }
        case "code", "kbd", "samp", "tt":
            let code = collapseWhitespace(rawText(node))
            if code.trimmingCharacters(in: .whitespaces).isEmpty { return code }
            let ticks = String(repeating: "`", count: longestRun(of: "`", in: code) + 1)
            let pad = (code.hasPrefix("`") || code.hasSuffix("`")) ? " " : ""
            return ticks + pad + code + pad + ticks
        case "a":
            let text = inlineChildren(node)
            guard let href = node["href"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !href.isEmpty, !href.hasPrefix("#"), !href.lowercased().hasPrefix("javascript:")
            else { return text }
            let target = href.replacingOccurrences(of: " ", with: "%20")
                .replacingOccurrences(of: "(", with: "%28")
                .replacingOccurrences(of: ")", with: "%29")
            let label = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if label.isEmpty { return text }
            let (lead, _, trail) = splitSpaces(text)
            return lead + "[" + label + "](" + target + ")" + trail
        case "input":
            if node["type"]?.lowercased() == "checkbox" { return node["checked"] != nil ? "[x] " : "[ ] " }
            return ""
        default:
            return styled(node, style: style)
        }
    }

    /// <span style="font-weight:700"> and friends (Google Docs, Word).
    private func styled(_ node: HTMLNode, style: String) -> String {
        let isBold = style.contains("font-weight:bold") || style.contains("font-weight:700")
            || style.contains("font-weight:800") || style.contains("font-weight:900")
        let isItalic = style.contains("font-style:italic")
        let isStrike = style.contains("text-decoration:line-through")
        var render: () -> String = { self.inlineChildren(node) }
        if isStrike { let r = render; render = { self.strike(r) } }
        if isItalic { let r = render; render = { self.italic(r) } }
        if isBold { let r = render; render = { self.bold(r) } }
        return render()
    }

    private func bold(_ body: () -> String) -> String {
        boldDepth += 1
        let inner = body()
        boldDepth -= 1
        return boldDepth > 0 ? inner : wrap(inner, "**")
    }

    private func italic(_ body: () -> String) -> String {
        italicDepth += 1
        let inner = body()
        italicDepth -= 1
        return italicDepth > 0 ? inner : wrap(inner, "*")
    }

    private func strike(_ body: () -> String) -> String {
        strikeDepth += 1
        let inner = body()
        strikeDepth -= 1
        return strikeDepth > 0 ? inner : wrap(inner, "~~")
    }

    private func wrap(_ text: String, _ marker: String) -> String {
        let (lead, core, trail) = splitSpaces(text)
        if core.isEmpty { return text }
        return lead + marker + core + marker + trail
    }

    private func splitSpaces(_ text: String) -> (String, String, String) {
        let isSpace: (Character) -> Bool = { $0 == " " || $0 == "\n" }
        let lead = String(text.prefix(while: isSpace))
        let rest = text.dropFirst(lead.count)
        let trail = String(rest.reversed().prefix(while: isSpace).reversed())
        let core = String(rest.dropLast(trail.count))
        return (lead, core, trail)
    }

    private func image(_ node: HTMLNode) -> String {
        let alt = collapseWhitespace(node["alt"] ?? "").trimmingCharacters(in: .whitespaces)
        guard let src = node["src"]?.trimmingCharacters(in: .whitespacesAndNewlines), !src.isEmpty,
              let target = resolveImage(ImageTag(src: src, alt: alt,
                                                 width: Self.declaredSize(node, "width"),
                                                 height: Self.declaredSize(node, "height"),
                                                 srcset: Self.srcsetURLs(node["srcset"])))
        else { return alt }
        let safeAlt = alt.replacingOccurrences(of: "]", with: "\\]").replacingOccurrences(of: "[", with: "\\[")
        let safeTarget = target.replacingOccurrences(of: " ", with: "%20")
            .replacingOccurrences(of: "(", with: "%28")
            .replacingOccurrences(of: ")", with: "%29")
        return "![" + safeAlt + "](" + safeTarget + ")"
    }

    // MARK: - Text helpers

    /// Text of an element as-is (for <pre> and <code>); <br> becomes a newline.
    private func rawText(_ el: HTMLNode) -> String {
        var s = ""
        for child in el.children {
            if child.kind == .text { s += child.text }
            else if child.name == "br" { s += "\n" }
            else if !Self.ignored.contains(child.name) { s += rawText(child) }
        }
        return s
    }

    /// HTML whitespace rules: runs of spaces, tabs and newlines become one space.
    /// Non-breaking spaces are kept.
    private func collapseWhitespace(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.utf8.count)
        var lastWasSpace = false
        for c in s.unicodeScalars {
            if c == " " || c == "\t" || c == "\n" || c == "\r" || c == "\u{0C}" {
                if !lastWasSpace { out.unicodeScalars.append(" ") }
                lastWasSpace = true
            } else {
                out.unicodeScalars.append(c)
                lastWasSpace = false
            }
        }
        return out
    }

    /// Cleans up a paragraph: trims each line, collapses double spaces,
    /// allows at most one empty line in a row.
    private func normalizeInline(_ s: String) -> String {
        var lines: [String] = []
        for raw in s.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = String(raw)
            while line.contains("  ") { line = line.replacingOccurrences(of: "  ", with: " ") }
            line = line.trimmingCharacters(in: CharacterSet(charactersIn: " "))
            if line.isEmpty && (lines.last?.isEmpty ?? true) { continue }
            lines.append(line)
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    private func longestRun(of ch: Character, in s: String) -> Int {
        var best = 0, cur = 0
        for c in s {
            if c == ch { cur += 1; best = max(best, cur) } else { cur = 0 }
        }
        return best
    }
}
