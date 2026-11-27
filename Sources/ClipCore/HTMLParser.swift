import Foundation

/// A small, forgiving HTML tree. Good enough for clipboard HTML
/// (browsers, Notes, Word, Google Docs), not a full HTML5 parser.
final class HTMLNode {
    enum Kind { case element, text }

    let kind: Kind
    let name: String              // lowercased tag name, "" for text
    var attributes: [String: String]
    var text: String              // decoded text for text nodes
    var children: [HTMLNode] = []
    weak var parent: HTMLNode?

    init(element name: String, attributes: [String: String] = [:]) {
        self.kind = .element
        self.name = name
        self.attributes = attributes
        self.text = ""
    }

    init(text: String) {
        self.kind = .text
        self.name = ""
        self.attributes = [:]
        self.text = text
    }

    func append(_ child: HTMLNode) {
        child.parent = self
        children.append(child)
    }

    subscript(attribute: String) -> String? { attributes[attribute] }
}

enum HTMLParser {
    static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link",
        "meta", "param", "source", "track", "wbr",
    ]

    /// Elements whose content is not HTML and is skipped entirely.
    static let skippedContent: Set<String> = ["script", "style", "title", "template", "noscript"]

    /// Opening one of these closes an open <p>.
    static let closesParagraph: Set<String> = [
        "address", "article", "aside", "blockquote", "details", "div", "dl", "fieldset",
        "figcaption", "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6",
        "header", "hgroup", "hr", "main", "nav", "ol", "p", "pre", "section", "table", "ul",
    ]

    static func parse(_ html: String) -> HTMLNode {
        let bytes = Array(html.utf8)
        let root = HTMLNode(element: "#root")
        var stack: [HTMLNode] = [root]
        let n = bytes.count
        var i = 0

        func current() -> HTMLNode { stack[stack.count - 1] }

        /// Pops up to and including the nearest element named in `names`,
        /// unless one of `boundaries` is met first.
        func close(_ names: Set<String>, stoppingAt boundaries: Set<String>) {
            var k = stack.count - 1
            while k > 0 {
                let name = stack[k].name
                if names.contains(name) {
                    stack.removeSubrange(k...)
                    return
                }
                if boundaries.contains(name) { return }
                k -= 1
            }
        }

        func startTag(_ name: String, _ attrs: [String: String], selfClosing: Bool) {
            switch name {
            case "li":
                close(["li"], stoppingAt: ["ul", "ol", "menu", "table"])
            case "dt", "dd":
                close(["dt", "dd"], stoppingAt: ["dl", "table"])
            case "tr":
                close(["tr"], stoppingAt: ["table", "thead", "tbody", "tfoot"])
            case "td", "th":
                close(["td", "th"], stoppingAt: ["tr", "table"])
            case "thead", "tbody", "tfoot":
                close(["thead", "tbody", "tfoot"], stoppingAt: ["table"])
            default:
                break
            }
            if closesParagraph.contains(name) {
                close(["p"], stoppingAt: ["div", "li", "td", "th", "blockquote", "table", "body", "ul", "ol", "section", "article"])
            }
            let el = HTMLNode(element: name, attributes: attrs)
            current().append(el)
            if !voidElements.contains(name) && !selfClosing {
                stack.append(el)
            }
        }

        func endTag(_ name: String) {
            if name == "br" { // "</br>" is treated as <br> by browsers
                current().append(HTMLNode(element: "br"))
                return
            }
            var k = stack.count - 1
            while k > 0 {
                if stack[k].name == name {
                    stack.removeSubrange(k...)
                    return
                }
                k -= 1
            }
        }

        func isNameByte(_ b: UInt8) -> Bool {
            (b >= 0x61 && b <= 0x7A) || (b >= 0x41 && b <= 0x5A) || (b >= 0x30 && b <= 0x39) || b == 0x2D || b == 0x5F || b == 0x3A
        }
        func isSpace(_ b: UInt8) -> Bool { b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0C }
        func isLetter(_ b: UInt8) -> Bool { (b >= 0x61 && b <= 0x7A) || (b >= 0x41 && b <= 0x5A) }
        func string(_ from: Int, _ to: Int) -> String { String(decoding: bytes[from..<to], as: UTF8.self) }

        func find(_ needle: [UInt8], from start: Int, caseInsensitive: Bool = false) -> Int? {
            guard needle.count > 0, start <= n - needle.count else { return nil }
            var j = start
            while j <= n - needle.count {
                var ok = true
                for (m, c) in needle.enumerated() {
                    var b = bytes[j + m]
                    if caseInsensitive, b >= 0x41, b <= 0x5A { b += 32 }
                    if b != c { ok = false; break }
                }
                if ok { return j }
                j += 1
            }
            return nil
        }

        while i < n {
            let b = bytes[i]
            if b != 0x3C { // '<'
                var j = i
                while j < n && bytes[j] != 0x3C { j += 1 }
                current().append(HTMLNode(text: HTMLEntities.decode(string(i, j))))
                i = j
                continue
            }
            // b == '<'
            if i + 3 < n && bytes[i + 1] == 0x21 && bytes[i + 2] == 0x2D && bytes[i + 3] == 0x2D { // <!--
                if let end = find(Array("-->".utf8), from: i + 4) { i = end + 3 } else { i = n }
                continue
            }
            if i + 1 < n && (bytes[i + 1] == 0x21 || bytes[i + 1] == 0x3F) { // <! or <?
                var j = i + 2
                while j < n && bytes[j] != 0x3E { j += 1 }
                i = j + 1
                continue
            }
            if i + 1 < n && bytes[i + 1] == 0x2F { // </
                var j = i + 2
                let nameStart = j
                while j < n && isNameByte(bytes[j]) { j += 1 }
                let name = string(nameStart, j).lowercased()
                while j < n && bytes[j] != 0x3E { j += 1 }
                i = j + 1
                if !name.isEmpty { endTag(name) }
                continue
            }
            if i + 1 < n && isLetter(bytes[i + 1]) {
                var j = i + 1
                let nameStart = j
                while j < n && isNameByte(bytes[j]) { j += 1 }
                let name = string(nameStart, j).lowercased()
                var attrs: [String: String] = [:]
                var selfClosing = false
                // attributes
                while j < n {
                    while j < n && isSpace(bytes[j]) { j += 1 }
                    if j >= n { break }
                    if bytes[j] == 0x3E { j += 1; break }            // >
                    if bytes[j] == 0x2F {                             // /
                        j += 1
                        if j < n && bytes[j] == 0x3E { selfClosing = true; j += 1; break }
                        continue
                    }
                    let aStart = j
                    while j < n && !isSpace(bytes[j]) && bytes[j] != 0x3D && bytes[j] != 0x3E && !(bytes[j] == 0x2F && j + 1 < n && bytes[j + 1] == 0x3E) { j += 1 }
                    let aName = string(aStart, j).lowercased()
                    if j == aStart { j += 1; continue }
                    while j < n && isSpace(bytes[j]) { j += 1 }
                    var value = ""
                    if j < n && bytes[j] == 0x3D { // =
                        j += 1
                        while j < n && isSpace(bytes[j]) { j += 1 }
                        if j < n && (bytes[j] == 0x22 || bytes[j] == 0x27) {
                            let q = bytes[j]
                            j += 1
                            let vStart = j
                            while j < n && bytes[j] != q { j += 1 }
                            value = string(vStart, j)
                            j += 1
                        } else {
                            let vStart = j
                            while j < n && !isSpace(bytes[j]) && bytes[j] != 0x3E { j += 1 }
                            value = string(vStart, j)
                        }
                    }
                    if attrs[aName] == nil { attrs[aName] = HTMLEntities.decode(value) }
                }
                i = j
                if skippedContent.contains(name) && !selfClosing {
                    let closing = Array("</\(name)".utf8)
                    if let end = find(closing, from: i, caseInsensitive: true) {
                        var k = end
                        while k < n && bytes[k] != 0x3E { k += 1 }
                        i = k + 1
                    } else {
                        i = n
                    }
                    continue
                }
                startTag(name, attrs, selfClosing: selfClosing)
                continue
            }
            // A lone "<" that does not start a tag is text.
            current().append(HTMLNode(text: "<"))
            i += 1
        }
        return root
    }
}

enum HTMLEntities {
    static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
        "copy": "©", "reg": "®", "trade": "™", "hellip": "…", "mdash": "—", "ndash": "–",
        "lsquo": "‘", "rsquo": "’", "sbquo": "‚", "ldquo": "“", "rdquo": "”", "bdquo": "„",
        "laquo": "«", "raquo": "»", "lsaquo": "‹", "rsaquo": "›", "times": "×", "divide": "÷",
        "euro": "€", "pound": "£", "yen": "¥", "cent": "¢", "middot": "·", "bull": "•",
        "deg": "°", "plusmn": "±", "minus": "−", "shy": "\u{00AD}", "thinsp": "\u{2009}",
        "ensp": "\u{2002}", "emsp": "\u{2003}", "zwj": "\u{200D}", "zwnj": "\u{200C}",
        "para": "¶", "sect": "§", "larr": "←", "rarr": "→", "uarr": "↑", "darr": "↓",
        "harr": "↔", "rArr": "⇒", "check": "✓", "frac12": "½", "frac14": "¼", "frac34": "¾",
        "sup2": "²", "sup3": "³", "micro": "µ", "iexcl": "¡", "iquest": "¿",
    ]

    static func decode(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        out.reserveCapacity(s.utf8.count)
        var idx = s.startIndex
        while idx < s.endIndex {
            let c = s[idx]
            if c == "&", let semi = s[idx...].prefix(34).firstIndex(of: ";") {
                let body = String(s[s.index(after: idx)..<semi])
                if let rep = replacement(body) {
                    out += rep
                    idx = s.index(after: semi)
                    continue
                }
            }
            out.append(c)
            idx = s.index(after: idx)
        }
        return out
    }

    private static func replacement(_ body: String) -> String? {
        if body.hasPrefix("#") {
            let num = body.dropFirst()
            let value: UInt32?
            if num.hasPrefix("x") || num.hasPrefix("X") {
                value = UInt32(num.dropFirst(), radix: 16)
            } else {
                value = UInt32(num, radix: 10)
            }
            guard let v = value, let scalar = Unicode.Scalar(v) else { return nil }
            return String(Character(scalar))
        }
        return named[body]
    }
}
