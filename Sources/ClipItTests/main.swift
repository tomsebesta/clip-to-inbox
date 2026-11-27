// Test runner: ./test.sh
// Every test uses its own named pasteboard (never the general clipboard)
// and its own temporary folder. Both are removed afterwards.
import AppKit
import ClipCore

var passed = 0
var failed = 0
var failures: [String] = []
var currentTest = ""

func check(_ condition: Bool, _ message: @autoclosure () -> String, line: Int = #line) {
    if condition { return }
    failures.append("\(currentTest) (line \(line)): \(message())")
}

func test(_ name: String, _ body: (NSPasteboard, URL) throws -> Void) {
    currentTest = name
    let before = failures.count
    let pb = NSPasteboard(name: NSPasteboard.Name("clipit-test-\(UUID().uuidString)"))
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clipit-test-\(UUID().uuidString)", isDirectory: true)
    defer {
        pb.releaseGlobally()
        try? FileManager.default.removeItem(at: dir)
    }
    do {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        pb.clearContents()
        try body(pb, dir)
    } catch {
        failures.append("\(name): threw \(error)")
    }
    if failures.count == before {
        passed += 1
        print("PASS  \(name)")
    } else {
        failed += 1
        print("FAIL  \(name)")
    }
}

func contents(_ dir: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
}

// Proof that the user's clipboard stays untouched: its change count must not move.
let generalChangeCount = NSPasteboard.general.changeCount

let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)
let base = ClipWriter.baseName(for: fixedDate)

func makePNG(width: Int = 4, height: Int = 3) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    for x in 0..<width { for y in 0..<height {
        rep.setColor(NSColor(deviceRed: CGFloat(x) / CGFloat(width), green: 0.5, blue: CGFloat(y) / CGFloat(height), alpha: 1), atX: x, y: y)
    } }
    return rep.representation(using: .png, properties: [:])!
}

func decodable(_ d: Data) -> Bool {
    guard let rep = NSBitmapImageRep(data: d) else { return false }
    return rep.pixelsWide > 0 && rep.pixelsHigh > 0
}

func savedURL(_ r: SaveResult) -> URL? {
    if case .saved(let url, _, _, _) = r { return url }
    return nil
}

func savedKind(_ r: SaveResult) -> SaveResult.Kind? {
    if case .saved(_, let kind, _, _) = r { return kind }
    return nil
}

// MARK: - 1. Big text, byte for byte

test("1  300k+ characters with diacritics, emoji, table, code, CRLF and LF: byte match") { pb, dir in
    let chunk = """
    # Příliš žluťoučký kůň úpěl ďábelské ódy\r\n\
    Ťuk, ťuk: ěščřžýáíéúůďňó ĚŠČŘŽÝÁÍÉÚŮĎŇÓ, äöüß, ñ, ø, ł, ő, «», „“, ‚‘, …, –, —\n\
    Emoji: 😀 👍🏽 👨‍👩‍👧‍👦 🇨🇿 ❤️ 🧑🏻‍💻 1️⃣\r\n\
    \n\
    | Sloupec | Čísla | Poznámka |\n\
    |---|---:|---|\n\
    | řádek | 2 990 Kč | tvrdá\u{00A0}mezera |\r\n\
    \n\
    ```swift\n\
    let s = "tab\there"  // komentář\n\
    \tif x { print("ž") }\r\n\
    ```\n\
    Trailing spaces   \n\
    \u{200D}\u{FEFF}zero-width and BOM-like\r\n\r\n
    """
    var text = ""
    while text.count < 310_000 { text += chunk }
    let data = Data(text.utf8)
    check(text.count >= 300_000, "only \(text.count) characters")
    check(data.contains(0x0D) && data.contains(0x0A), "needs CR and LF")
    pb.setData(data, forType: .string)

    let result = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    guard let url = savedURL(result) else { check(false, "not saved: \(result)"); return }
    check(url.lastPathComponent == base + ".md", "name \(url.lastPathComponent)")
    check(savedKind(result) == .text, "kind \(String(describing: savedKind(result)))")
    let back = try Data(contentsOf: url)
    check(back == data, "bytes differ: \(back.count) vs \(data.count)")
    if case .saved(_, _, let chars, _) = result { check(chars == text.count, "characters \(chars) vs \(text.count)") }
}

// MARK: - 2. Markdown as plain text + HTML without images

test("2  Markdown plain text (ChatGPT Copy) + HTML without images: plain saved byte for byte") { pb, dir in
    let plain = """
    ## Shrnutí

    **Tučně**, *kurzíva* a `kód`.

    1. První
    2. Druhý
       - vnořený

    | A | B |
    |---|---|
    | 1 | 2 |

    ```python
    print("ahoj")
    ```

    """
    let html = "<h2>Shrnutí</h2><p><strong>Tučně</strong>, <em>kurzíva</em> a <code>kód</code>.</p><ol><li>První</li><li>Druhý<ul><li>vnořený</li></ul></li></ol><table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2</td></tr></table><pre><code class=\"language-python\">print(\"ahoj\")</code></pre>"
    pb.declareTypes([.html, .string], owner: nil)
    pb.setData(Data(html.utf8), forType: .html)
    pb.setData(Data(plain.utf8), forType: .string)

    let result = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    guard let url = savedURL(result) else { check(false, "not saved: \(result)"); return }
    check(url.lastPathComponent == base + ".md", "name \(url.lastPathComponent)")
    check(try Data(contentsOf: url) == Data(plain.utf8), "not byte identical")
    check(contents(dir) == [base + ".md"], "folder: \(contents(dir))")
}

// MARK: - 3. HTML with a data: image

test("3  HTML with data: PNG in the middle: folder, text.md, img-01.png in place, decodable") { pb, dir in
    let png = makePNG()
    let html = "<p>Před obrázkem.</p><p><img alt=\"graf\" src=\"data:image/png;base64,\(png.base64EncodedString())\"></p><p>Za obrázkem.</p>"
    pb.declareTypes([.html, .string], owner: nil)
    pb.setData(Data(html.utf8), forType: .html)
    pb.setData(Data("Před obrázkem.\n\nZa obrázkem.".utf8), forType: .string)

    let result = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    guard let url = savedURL(result) else { check(false, "not saved: \(result)"); return }
    check(savedKind(result) == .folder, "kind")
    check(url.lastPathComponent == base, "folder name \(url.lastPathComponent)")
    check(contents(url) == ["img-01.png", "text.md"], "folder content \(contents(url))")
    let md = try String(contentsOf: url.appendingPathComponent("text.md"), encoding: .utf8)
    check(md == "Před obrázkem.\n\n![graf](img-01.png)\n\nZa obrázkem.\n", "markdown: \(md.debugDescription)")
    let img = try Data(contentsOf: url.appendingPathComponent("img-01.png"))
    check(img == png, "image bytes differ")
    check(decodable(img), "image not decodable")
}

// MARK: - 4. HTML with only a remote image

test("4  HTML with only an https image: .md with ![](https://...), no folder") { pb, dir in
    let html = "<p>Text <b>tučně</b>.</p><img src=\"https://example.com/a.png\" alt=\"\"><p>Konec.</p>"
    pb.declareTypes([.html, .string], owner: nil)
    pb.setData(Data(html.utf8), forType: .html)
    pb.setData(Data("Text tučně.\nKonec.".utf8), forType: .string)

    let result = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    guard let url = savedURL(result) else { check(false, "not saved: \(result)"); return }
    check(savedKind(result) == .markdown, "kind")
    check(contents(dir) == [base + ".md"], "folder: \(contents(dir))")
    let md = try String(contentsOf: url, encoding: .utf8)
    check(md == "Text **tučně**.\n\n![](https://example.com/a.png)\n\nKonec.\n", "markdown: \(md.debugDescription)")
}

// MARK: - 5. RTFD with an attachment

test("5  RTFD with NSTextAttachment: folder + image in place") { pb, dir in
    let png = makePNG(width: 6, height: 5)
    let wrapper = FileWrapper(regularFileWithContents: png)
    wrapper.preferredFilename = "obrazek.png"
    let attachment = NSTextAttachment(fileWrapper: wrapper)
    let s = NSMutableAttributedString(string: "Poznámka před ")
    s.append(NSAttributedString(attachment: attachment))
    s.append(NSAttributedString(string: " a za obrázkem 😀\n"))
    guard let rtfd = s.rtfd(from: NSRange(location: 0, length: s.length), documentAttributes: [:]) else {
        check(false, "could not create RTFD"); return
    }
    let rtfdType = NSPasteboard.PasteboardType("com.apple.flat-rtfd")
    pb.declareTypes([rtfdType, .string], owner: nil)
    pb.setData(rtfd, forType: rtfdType)
    pb.setData(Data("Poznámka před  a za obrázkem 😀\n".utf8), forType: .string)

    let result = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    guard let url = savedURL(result) else { check(false, "not saved: \(result)"); return }
    check(savedKind(result) == .folder, "kind \(String(describing: savedKind(result)))")
    check(contents(url) == ["img-01-obrazek.png", "text.md"], "folder content \(contents(url))")
    let md = try String(contentsOf: url.appendingPathComponent("text.md"), encoding: .utf8)
    check(md == "Poznámka před ![](img-01-obrazek.png) a za obrázkem 😀\n", "markdown: \(md.debugDescription)")
    check(decodable(try Data(contentsOf: url.appendingPathComponent("img-01-obrazek.png"))), "image not decodable")
}

// MARK: - 6. Text + PNG preview (Word)

test("6  Text + PNG preview at the same time (Word): .md, not .png") { pb, dir in
    pb.declareTypes([.string, .png, .rtf], owner: nil)
    pb.setData(Data("Odstavec z Wordu.\r\n".utf8), forType: .string)
    pb.setData(makePNG(), forType: .png)
    pb.setData(Data("{\\rtf1\\ansi Odstavec z Wordu.}".utf8), forType: .rtf)

    let result = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    check(savedKind(result) == .text, "kind \(result)")
    check(contents(dir) == [base + ".md"], "folder: \(contents(dir))")
    if let url = savedURL(result) { check(try Data(contentsOf: url) == Data("Odstavec z Wordu.\r\n".utf8), "bytes") }
}

// MARK: - 7. Image only

test("7a Only PNG: .png") { pb, dir in
    let png = makePNG()
    pb.declareTypes([.png], owner: nil)
    pb.setData(png, forType: .png)
    let result = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    check(savedKind(result) == .image, "kind \(result)")
    check(contents(dir) == [base + ".png"], "folder: \(contents(dir))")
    if let url = savedURL(result) { check(try Data(contentsOf: url) == png, "bytes") }
}

test("7b Only TIFF (screenshot to clipboard): .png") { pb, dir in
    let tiff = NSBitmapImageRep(data: makePNG())!.tiffRepresentation!
    pb.declareTypes([.tiff], owner: nil)
    pb.setData(tiff, forType: .tiff)
    let result = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    check(savedKind(result) == .image, "kind \(result)")
    check(contents(dir) == [base + ".png"], "folder: \(contents(dir))")
    if let url = savedURL(result) {
        let d = try Data(contentsOf: url)
        check(d.starts(with: [0x89, 0x50, 0x4E, 0x47]), "not a PNG")
        check(decodable(d), "not decodable")
    }
}

// MARK: - 8. Files

test("8  Files copied in Finder: message, nothing written") { pb, dir in
    let file = dir.deletingLastPathComponent().appendingPathComponent("clipit-test-file-\(UUID().uuidString).txt")
    try Data("x".utf8).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    pb.clearContents()
    pb.writeObjects([file as NSURL])
    pb.addTypes([.string], owner: nil)
    pb.setString(file.lastPathComponent, forType: .string)
    let result = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    check(result == .nothing(.files(count: 1)), "result \(result)")
    check(contents(dir).isEmpty, "folder: \(contents(dir))")
}

// MARK: - 9. Empty

test("9  Empty clipboard: nothing") { pb, dir in
    pb.clearContents()
    let result = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    check(result == .nothing(.empty), "result \(result)")
    check(contents(dir).isEmpty, "folder: \(contents(dir))")
}

test("9b Empty string: nothing") { pb, dir in
    pb.declareTypes([.string], owner: nil)
    pb.setData(Data(), forType: .string)
    let result = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    check(result == .nothing(.empty), "result \(result)")
    check(contents(dir).isEmpty, "folder: \(contents(dir))")
}

// MARK: - 10. Name collisions

test("10 Name collision (.md, .png and folder exist): -2, then -3, nothing overwritten") { pb, dir in
    let fm = FileManager.default
    try Data("old md".utf8).write(to: dir.appendingPathComponent(base + ".md"))
    try Data("old png".utf8).write(to: dir.appendingPathComponent(base + ".png"))
    try fm.createDirectory(at: dir.appendingPathComponent(base), withIntermediateDirectories: false)
    pb.declareTypes([.string], owner: nil)
    pb.setData(Data("nový".utf8), forType: .string)

    let r1 = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    check(savedURL(r1)?.lastPathComponent == base + "-2.md", "first \(r1)")
    let r2 = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    check(savedURL(r2)?.lastPathComponent == base + "-3.md", "second \(r2)")
    check(try Data(contentsOf: dir.appendingPathComponent(base + ".md")) == Data("old md".utf8), "old .md changed")
    check(try Data(contentsOf: dir.appendingPathComponent(base + ".png")) == Data("old png".utf8), "old .png changed")
}

test("10b Only a folder with the name exists: -2") { pb, dir in
    try FileManager.default.createDirectory(at: dir.appendingPathComponent(base), withIntermediateDirectories: false)
    pb.declareTypes([.png], owner: nil)
    pb.setData(makePNG(), forType: .png)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    check(savedURL(r)?.lastPathComponent == base + "-2.png", "result \(r)")
}

test("10c Only a .png with the name exists: text goes to -2.md") { pb, dir in
    try Data("x".utf8).write(to: dir.appendingPathComponent(base + ".png"))
    pb.declareTypes([.string], owner: nil)
    pb.setData(Data("a".utf8), forType: .string)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    check(savedURL(r)?.lastPathComponent == base + "-2.md", "result \(r)")
}

// MARK: - 11. HTML to Markdown

func md(_ html: String) -> String { HTMLToMarkdown.convert(html) }

func expectMD(_ html: String, _ expected: String, line: Int = #line) {
    let got = md(html)
    check(got == expected, "\nHTML:     \(html)\nexpected: \(expected.debugDescription)\ngot:      \(got.debugDescription)", line: line)
}

test("11 HTML to Markdown") { _, _ in
    // headings, paragraphs
    expectMD("<h1>Nadpis</h1><p>Odstavec jedna.</p><p>Odstavec  dvě\n   pokračuje.</p><h3>Menší</h3>",
             "# Nadpis\n\nOdstavec jedna.\n\nOdstavec dvě pokračuje.\n\n### Menší\n")
    // bold, italic, both, strikethrough
    expectMD("<p>A <strong>tučně</strong>, <b>taky</b>, <em>kurzíva</em>, <i>i</i>, <b><i>obojí</i></b>, <del>pryč</del>.</p>",
             "A **tučně**, **taky**, *kurzíva*, *i*, ***obojí***, ~~pryč~~.\n")
    // spaces inside markers move outside
    expectMD("<p>slovo<b> tučně </b>slovo</p>", "slovo **tučně** slovo\n")
    // links
    expectMD("<p>Viz <a href=\"https://example.com/a b\">odkaz</a> a <a href=\"#kotva\">kotvu</a>.</p>",
             "Viz [odkaz](https://example.com/a%20b) a kotvu.\n")
    // unordered, ordered, nested lists
    expectMD("<ul><li>Jedna</li><li>Dva<ul><li>Dva a</li><li>Dva b<ol><li>hluboko</li></ol></li></ul></li><li>Tři</li></ul>",
             "- Jedna\n- Dva\n  - Dva a\n  - Dva b\n    1. hluboko\n- Tři\n")
    expectMD("<ol start=\"3\"><li><p>Tři</p></li><li>Čtyři</li></ol>", "3. Tři\n4. Čtyři\n")
    // implicit </li>
    expectMD("<ul><li>a<li>b</ul>", "- a\n- b\n")
    // table with thead/tbody and pipe in a cell
    expectMD("<table><thead><tr><th>Jméno</th><th>Cena</th></tr></thead><tbody><tr><td>Káva</td><td>59&nbsp;Kč</td></tr><tr><td>a|b</td><td><b>0</b></td></tr></tbody></table>",
             "| Jméno | Cena |\n| --- | --- |\n| Káva | 59\u{00A0}Kč |\n| a\\|b | **0** |\n")
    // inline code and code block with language, whitespace kept
    expectMD("<p>Spusť <code>npm run build</code>.</p><pre><code class=\"language-js\">if (a) {\n    b();\n}\n</code></pre>",
             "Spusť `npm run build`.\n\n```js\nif (a) {\n    b();\n}\n```\n")
    // code containing backticks gets a longer fence
    expectMD("<pre>```\nx\n```</pre>", "````\n```\nx\n```\n````\n")
    // entities, line breaks, blockquote, hr
    expectMD("<p>&lt;tag&gt; &amp; &#x1F600; &#269;</p><p>řádek<br>druhý</p><blockquote><p>citace</p></blockquote><hr>",
             "<tag> & 😀 č\n\nřádek\ndruhý\n\n> citace\n\n---\n")
    // clipboard wrapper from browsers, head/style/script dropped
    expectMD("<html><head><meta charset=\"utf-8\"><style>p{color:red}</style></head><body><!--StartFragment--><p>Ahoj</p><script>alert(1)</script><!--EndFragment--></body></html>",
             "Ahoj\n")
    // Google Docs: outer <b style="font-weight:normal">, bold via span style
    expectMD("<b style=\"font-weight:normal;\" id=\"docs-internal-guid-1\"><p><span style=\"font-weight:700\">Tučný</span> a <span style=\"font-style:italic\">kurzíva</span></p></b>",
             "**Tučný** a *kurzíva*\n")
    // div text, mixed inline + block
    expectMD("<div>Volný text<div>Blok</div>konec</div>", "Volný text\n\nBlok\n\nkonec\n")
    // image resolver: a nil target keeps only the alt text
    let resolved = HTMLToMarkdown.convert("<p><img src=\"https://x.cz/a.png\" alt=\"A\"> <img src=\"cid:123\" alt=\"B\"></p>") { src, _ in
        src.hasPrefix("https://") ? src : nil
    }
    check(resolved == "![A](https://x.cz/a.png) B\n", "resolver: \(resolved.debugDescription)")
    // default resolver keeps the src
    expectMD("<p><img src=\"https://x.cz/a.png\" alt=\"A\"> <img src=\"cid:123\" alt=\"B\"></p>",
             "![A](https://x.cz/a.png) ![B](cid:123)\n")
}

// MARK: - Summary

test("11b Big HTML (300k+ characters, image in the middle) converts quickly and keeps the text") { pb, dir in
    var body = ""
    var expectedWords = 0
    while body.utf8.count < 600_000 {
        body += "<p>Příliš <b>žluťoučký</b> kůň úpěl <a href=\"https://example.com\">ďábelské</a> ódy 😀 &amp; čaj.</p>\n"
        expectedWords += 1
    }
    let html = body + "<img src=\"data:image/png;base64,\(makePNG().base64EncodedString())\">" + body
    pb.declareTypes([.html, .string], owner: nil)
    pb.setData(Data(html.utf8), forType: .html)
    pb.setData(Data("plain".utf8), forType: .string)
    let start = Date()
    let result = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    let seconds = Date().timeIntervalSince(start)
    check(seconds < 10, "took \(seconds) s")
    guard let url = savedURL(result) else { check(false, "not saved: \(result)"); return }
    let md = try String(contentsOf: url.appendingPathComponent("text.md"), encoding: .utf8)
    check(md.components(separatedBy: "Příliš **žluťoučký** kůň úpěl [ďábelské](https://example.com) ódy 😀 & čaj.").count - 1 == expectedWords * 2, "paragraph count")
    check(md.contains("\n\n![](img-01.png)\n\n"), "image not in place")
    print("      (\(html.utf8.count / 1024) KB of HTML in \(String(format: "%.2f", seconds)) s)")
}

// MARK: - Folders and many images

test("13 Target folder with a space and diacritics: saved") { pb, dir in
    let target = dir.appendingPathComponent("Složka s mezerou ěšč", isDirectory: true)
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
    pb.declareTypes([.string], owner: nil)
    pb.setData(Data("ahoj".utf8), forType: .string)
    let r = ClipWriter.save(from: pb, to: target, date: fixedDate)
    check(savedURL(r)?.lastPathComponent == base + ".md", "result \(r)")
    check(contents(target) == [base + ".md"], "folder: \(contents(target))")
}

test("13b Missing target folder: readable error, nothing created") { pb, dir in
    let target = dir.appendingPathComponent("neexistuje", isDirectory: true)
    pb.declareTypes([.string], owner: nil)
    pb.setData(Data("ahoj".utf8), forType: .string)
    let r = ClipWriter.save(from: pb, to: target, date: fixedDate)
    if case .failed(let message) = r {
        check(message.contains("Folder not found"), "message \(message)")
    } else {
        check(false, "expected failure, got \(r)")
    }
    check(contents(dir).isEmpty, "left behind: \(contents(dir))")
}

test("13c Read-only target folder: error, no leftovers (text and web with images)") { pb, dir in
    let fm = FileManager.default
    let target = dir.appendingPathComponent("jen-pro-cteni", isDirectory: true)
    try fm.createDirectory(at: target, withIntermediateDirectories: false)
    try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: target.path)
    defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: target.path) }

    pb.declareTypes([.string], owner: nil)
    pb.setData(Data("ahoj".utf8), forType: .string)
    let r1 = ClipWriter.save(from: pb, to: target, date: fixedDate)
    if case .failed = r1 {} else { check(false, "text: expected failure, got \(r1)") }

    pb.clearContents()
    let html = "<p>Text</p><img src=\"data:image/png;base64,\(makePNG().base64EncodedString())\">"
    pb.declareTypes([.html, .string], owner: nil)
    pb.setData(Data(html.utf8), forType: .html)
    pb.setData(Data("Text".utf8), forType: .string)
    let r2 = ClipWriter.save(from: pb, to: target, date: fixedDate)
    if case .failed = r2 {} else { check(false, "web: expected failure, got \(r2)") }

    check(contents(target).isEmpty, "left behind: \(contents(target))")
}

test("14 HTML with 120 data: images: img-100 naming, all in place, fast") { pb, dir in
    let png = makePNG()
    var html = ""
    for i in 1...120 { html += "<p>Odstavec \(i)</p><img src=\"data:image/png;base64,\(png.base64EncodedString())\">" }
    pb.declareTypes([.html, .string], owner: nil)
    pb.setData(Data(html.utf8), forType: .html)
    pb.setData(Data("plain".utf8), forType: .string)
    let start = Date()
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate)
    let seconds = Date().timeIntervalSince(start)
    check(seconds < 10, "took \(seconds) s")
    guard let url = savedURL(r) else { check(false, "not saved: \(r)"); return }
    let files = contents(url)
    check(files.count == 121, "files \(files.count)")
    check(files.contains("img-100.png") && files.contains("img-120.png") && files.contains("img-01.png"), "names")
    let md = try String(contentsOf: url.appendingPathComponent("text.md"), encoding: .utf8)
    check(md.contains("![](img-100.png)") && md.contains("![](img-120.png)"), "links")
    print("      (120 images in \(String(format: "%.2f", seconds)) s)")
}

// MARK: - 15. Image names keep the original name

func rtfdImageFolder(filename: String, data: Data, pb: NSPasteboard, dir: URL) throws -> [String] {
    let wrapper = FileWrapper(regularFileWithContents: data)
    wrapper.preferredFilename = filename
    let s = NSMutableAttributedString(string: "Před ")
    s.append(NSAttributedString(attachment: NSTextAttachment(fileWrapper: wrapper)))
    s.append(NSAttributedString(string: " za\n"))
    guard let rtfd = s.rtfd(from: NSRange(location: 0, length: s.length), documentAttributes: [:]) else { return [] }
    let rtfdType = NSPasteboard.PasteboardType("com.apple.flat-rtfd")
    pb.declareTypes([rtfdType, .string], owner: nil)
    pb.setData(rtfd, forType: rtfdType)
    pb.setData(Data("Před  za\n".utf8), forType: .string)
    guard let url = savedURL(ClipWriter.save(from: pb, to: dir, date: fixedDate)) else { return [] }
    return contents(url)
}

func htmlFileImageFolder(filename: String, pb: NSPasteboard, dir: URL) throws -> [String] {
    let src = FileManager.default.temporaryDirectory.appendingPathComponent("clipit-src-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: src) }
    let file = src.appendingPathComponent(filename)
    try makePNG().write(to: file)
    let html = "<p>Před</p><img src=\"\(file.absoluteString)\"><p>Za</p>"
    pb.declareTypes([.html, .string], owner: nil)
    pb.setData(Data(html.utf8), forType: .html)
    pb.setData(Data("Před\nZa".utf8), forType: .string)
    guard let url = savedURL(ClipWriter.save(from: pb, to: dir, date: fixedDate)) else { return [] }
    return contents(url)
}

test("15a RTFD preferredFilename 'Graf tržeb Q3.png' -> img-01-Graf-tržeb-Q3.png") { pb, dir in
    let f = try rtfdImageFolder(filename: "Graf tržeb Q3.png", data: makePNG(), pb: pb, dir: dir)
    check(f == ["img-01-Graf-tržeb-Q3.png", "text.md"], "\(f)")
}

test("15b RTFD 'Pasted Graphic 2.tiff' (TIFF data) -> img-01.png") { pb, dir in
    let tiff = NSBitmapImageRep(data: makePNG())!.representation(using: .tiff, properties: [:])!
    let f = try rtfdImageFolder(filename: "Pasted Graphic 2.tiff", data: tiff, pb: pb, dir: dir)
    check(f == ["img-01.png", "text.md"], "\(f)")
}

test("15c HTML file:// clip_image001.png -> img-01.png") { pb, dir in
    let f = try htmlFileImageFolder(filename: "clip_image001.png", pb: pb, dir: dir)
    check(f == ["img-01.png", "text.md"], "\(f)")
}

test("15d HTML file:// 'logo firmy.jpg' (PNG bytes) -> img-01-logo-firmy.png, ext by real format") { pb, dir in
    let f = try htmlFileImageFolder(filename: "logo firmy.jpg", pb: pb, dir: dir)
    check(f == ["img-01-logo-firmy.png", "text.md"], "\(f)")
}

test("15e HTML file:// nonsense names (UUID, digits, Image3) -> img-01.png") { pb, dir in
    for name in ["3F2504E0-4F89-11D3-9A0C-0305E82C3301.png", "20260101123456.png", "Image3.png", "image.png"] {
        let sub = dir.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let f = try htmlFileImageFolder(filename: name, pb: pb, dir: sub)
        check(f == ["img-01.png", "text.md"], "\(name): \(f)")
    }
}

test("15f Forbidden characters removed, 60 char limit, Screenshot name kept") { pb, dir in
    check(Images.fileName(index: 2, ext: "png", original: "a/b:c\\d?e*f\"g<h>i|j.png") == "img-02-abcdefghij.png", "forbidden")
    let long = String(repeating: "ž", count: 80) + ".png"
    check(Images.fileName(index: 1, ext: "png", original: long) == "img-01-" + String(repeating: "ž", count: 60) + ".png", "long")
    check(Images.fileName(index: 1, ext: "png", original: "Snímek obrazovky 2026-01-31 v 14.25.01.png") == "img-01-Snímek-obrazovky-2026-01-31-v-14.25.01.png", "screenshot \(Images.fileName(index: 1, ext: "png", original: "Snímek obrazovky 2026-01-31 v 14.25.01.png"))")
}

test("12 The general clipboard was not touched") { _, _ in
    check(NSPasteboard.general.changeCount == generalChangeCount, "general pasteboard changed")
}

print("")
print("\(passed) passed, \(failed) failed")
for f in failures { print("  - " + f) }
exit(failed == 0 ? 0 : 1)
