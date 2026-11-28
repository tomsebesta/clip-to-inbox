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
    if case .saved(let url, _, _, _, _) = r { return url }
    return nil
}

func savedKind(_ r: SaveResult) -> SaveResult.Kind? {
    if case .saved(_, let kind, _, _, _) = r { return kind }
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
    if case .saved(_, _, let chars, _, _) = result { check(chars == text.count, "characters \(chars) vs \(text.count)") }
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

test("4  HTML with only an https image that can't be downloaded: .md with ![](https://...), no folder") { pb, dir in
    let html = "<p>Text <b>tučně</b>.</p><img src=\"https://example.com/a.png\" alt=\"\"><p>Konec.</p>"
    pb.declareTypes([.html, .string], owner: nil)
    pb.setData(Data(html.utf8), forType: .html)
    pb.setData(Data("Text tučně.\nKonec.".utf8), forType: .string)

    // Nothing is downloaded here: NoImageFetching. Web downloads are tested in 16 with a fake server.
    let result = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: NoImageFetching())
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

// MARK: - 16. Images from the web (fake server, no internet)

/// Answers every http(s) request instead of the network. Unknown addresses get 404.
final class FakeWeb: URLProtocol {
    enum Reply {
        case ok(Data, contentType: String?)
        case status(Int)
        case hang
        case redirect(String)
        /// `megabytes` of zeros in 256 KB chunks, without Content-Length.
        case stream(megabytes: Int)
        /// Says Content-Length is huge, sends a few bytes.
        case declaresSize(Int)
    }

    private static let lock = NSLock()
    private static var routes: [String: Reply] = [:]
    private static var log: [URLRequest] = []
    private var stopped = false

    static func reset(_ newRoutes: [String: Reply]) {
        lock.lock(); routes = newRoutes; log = []; lock.unlock()
    }
    static var requests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return log }

    override class func canInit(with request: URLRequest) -> Bool {
        let scheme = request.url?.scheme?.lowercased()
        return scheme == "http" || scheme == "https"
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        Self.lock.lock()
        Self.log.append(request)
        let reply = Self.routes[url.absoluteString] ?? .status(404)
        Self.lock.unlock()

        func respond(_ code: Int, _ headers: [String: String]) {
            let r = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
        }
        switch reply {
        case .ok(let data, let type):
            var h = ["Content-Length": "\(data.count)"]
            if let type { h["Content-Type"] = type }
            respond(200, h)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case .status(let code):
            respond(code, ["Content-Type": "text/html"])
            client?.urlProtocol(self, didLoad: Data("<h1>Not found</h1>".utf8))
            client?.urlProtocolDidFinishLoading(self)
        case .hang:
            break // never answers; the fetcher must give up
        case .redirect(let to):
            let r = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": to])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: to)!), redirectResponse: r)
        case .stream(let mb):
            respond(200, ["Content-Type": "image/png"])
            DispatchQueue.global().async {
                let chunk = Data(count: 256 * 1024)
                for _ in 0..<(mb * 4) {
                    if self.stopped { return }
                    self.client?.urlProtocol(self, didLoad: chunk)
                }
                if !self.stopped { self.client?.urlProtocolDidFinishLoading(self) }
            }
        case .declaresSize(let size):
            respond(200, ["Content-Type": "image/png", "Content-Length": "\(size)"])
            client?.urlProtocol(self, didLoad: makePNG())
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() { stopped = true }
}

func fakeFetcher(_ change: (inout WebImageFetcher.Limits) -> Void = { _ in }) -> WebImageFetcher {
    var limits = WebImageFetcher.Limits()
    limits.timeoutPerImage = 1
    limits.totalTimeout = 8
    change(&limits)
    return WebImageFetcher(limits: limits, protocolClasses: [FakeWeb.self])
}

func putHTML(_ html: String, _ pb: NSPasteboard) {
    pb.declareTypes([.html, .string], owner: nil)
    pb.setData(Data(html.utf8), forType: .html)
    pb.setData(Data("plain".utf8), forType: .string)
}

func notDownloaded(_ r: SaveResult) -> Int? {
    if case .saved(_, _, _, _, let n) = r { return n }
    return nil
}

func readMD(_ r: SaveResult) -> String {
    guard let url = savedURL(r) else { return "" }
    let file = savedKind(r) == .folder ? url.appendingPathComponent("text.md") : url
    return (try? String(contentsOf: file, encoding: .utf8)) ?? ""
}

/// Minimal valid file headers; enough for the magic-byte check.
let fakeJPEG = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01])
let fakeWEBP = Data("RIFF".utf8) + Data([0x1A, 0, 0, 0]) + Data("WEBPVP8 ".utf8) + Data(count: 18)

test("16a Web images: downloaded in place, names from the URL, format by bytes, plain GET without cookies") { pb, dir in
    let png = makePNG()
    FakeWeb.reset([
        "https://example.com/photos/Mountain%20view.png?w=800&h=600": .ok(png, contentType: "image/png"),
        "https://cdn.example.org/b/0123456789abcdef0123456789abcdef-1200x800.jpg": .ok(fakeWEBP, contentType: "image/webp"),
        "https://example.com/team.jpg": .ok(fakeJPEG, contentType: "image/jpeg"),
    ])
    putHTML("""
    <h1>Article</h1><p>One <img alt="view" src="https://example.com/photos/Mountain%20view.png?w=800&amp;h=600"></p>
    <p>Two <img src="https://cdn.example.org/b/0123456789abcdef0123456789abcdef-1200x800.jpg"></p>
    <p>Three <img alt="team" src="//example.com/team.jpg"></p>
    """, pb)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: fakeFetcher())
    guard let url = savedURL(r) else { check(false, "not saved: \(r)"); return }
    check(savedKind(r) == .folder, "kind \(r)")
    check(notDownloaded(r) == 0, "notDownloaded \(r)")
    check(contents(url) == ["img-01-Mountain-view.png", "img-02.webp", "img-03-team.jpg", "text.md"], "files \(contents(url))")
    check(try Data(contentsOf: url.appendingPathComponent("img-01-Mountain-view.png")) == png, "png bytes")
    check(decodable(try Data(contentsOf: url.appendingPathComponent("img-01-Mountain-view.png"))), "png not decodable")
    let md = readMD(r)
    check(md == "# Article\n\nOne ![view](img-01-Mountain-view.png)\n\nTwo ![](img-02.webp)\n\nThree ![team](img-03-team.jpg)\n", "md \(md.debugDescription)")
    let reqs = FakeWeb.requests
    check(reqs.count == 3, "requests \(reqs.count)")
    for q in reqs {
        check(q.httpMethod == "GET", "method \(String(describing: q.httpMethod))")
        check(q.value(forHTTPHeaderField: "Cookie") == nil, "cookie sent")
        check(q.value(forHTTPHeaderField: "Authorization") == nil, "auth sent")
        check(q.httpBody == nil, "body sent")
    }
}

test("16b 404 and server error: link stays, the rest is saved, count reported") { pb, dir in
    FakeWeb.reset(["https://example.com/ok.png": .ok(makePNG(), contentType: "image/png"),
                   "https://example.com/err.png": .status(500)])
    putHTML("<p>A <img src=\"https://example.com/ok.png\"> B <img src=\"https://example.com/missing.png\"> C <img src=\"https://example.com/err.png\"></p>", pb)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: fakeFetcher())
    guard let url = savedURL(r) else { check(false, "not saved: \(r)"); return }
    check(contents(url) == ["img-01-ok.png", "text.md"], "files \(contents(url))")
    check(notDownloaded(r) == 2, "notDownloaded \(r)")
    check(readMD(r) == "A ![](img-01-ok.png) B ![](https://example.com/missing.png) C ![](https://example.com/err.png)\n", "md \(readMD(r).debugDescription)")
}

test("16c All images fail: plain .md with the links, no folder") { pb, dir in
    FakeWeb.reset([:])
    putHTML("<p>Text</p><img src=\"https://example.com/a.png\"><img src=\"http://example.com/b.png\">", pb)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: fakeFetcher())
    check(savedKind(r) == .markdown, "kind \(r)")
    check(contents(dir) == [base + ".md"], "folder \(contents(dir))")
    check(notDownloaded(r) == 2, "notDownloaded \(r)")
    check(readMD(r) == "Text\n\n![](https://example.com/a.png)![](http://example.com/b.png)\n", "md \(readMD(r).debugDescription)")
    // http:// is asked for over https://
    check(FakeWeb.requests.compactMap { $0.url?.absoluteString }.sorted() == ["https://example.com/a.png", "https://example.com/b.png"],
          "requests \(FakeWeb.requests.map { $0.url!.absoluteString })")
}

test("16d Timeout: a server that never answers costs one timeout, text is saved") { pb, dir in
    FakeWeb.reset(["https://slow.example.com/a.png": .hang,
                   "https://example.com/ok.png": .ok(makePNG(), contentType: "image/png")])
    putHTML("<p>X <img src=\"https://slow.example.com/a.png\"> <img src=\"https://example.com/ok.png\"></p>", pb)
    let start = Date()
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: fakeFetcher { $0.timeoutPerImage = 0.5 })
    let seconds = Date().timeIntervalSince(start)
    check(seconds < 3, "took \(seconds) s")
    check(notDownloaded(r) == 1, "notDownloaded \(r)")
    check(readMD(r) == "X ![](https://slow.example.com/a.png) ![](img-01-ok.png)\n", "md \(readMD(r).debugDescription)")
}

test("16e Total timeout: whatever is not done stays a link") { pb, dir in
    var routes: [String: FakeWeb.Reply] = [:]
    var html = ""
    for i in 1...4 { routes["https://example.com/h\(i).png"] = .hang; html += "<img src=\"https://example.com/h\(i).png\">" }
    FakeWeb.reset(routes)
    putHTML("<p>T</p>" + html, pb)
    let start = Date()
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: fakeFetcher { $0.timeoutPerImage = 30; $0.totalTimeout = 0.7 })
    let seconds = Date().timeIntervalSince(start)
    check(seconds < 3, "took \(seconds) s")
    check(savedKind(r) == .markdown && notDownloaded(r) == 4, "result \(r)")
}

test("16f Not an image: HTML page, JSON, fake PNG and SVG without <svg> stay links; octet-stream PNG is saved") { pb, dir in
    FakeWeb.reset([
        "https://example.com/page.png": .ok(Data("<html>login</html>".utf8), contentType: "text/html"),
        "https://example.com/data.png": .ok(Data("{}".utf8), contentType: "application/json"),
        "https://example.com/liar.png": .ok(Data("not really a png".utf8), contentType: "image/png"),
        "https://example.com/bad.svg": .ok(Data("<html><script>x</script></html>".utf8), contentType: "image/svg+xml"),
        "https://example.com/empty.png": .ok(Data(), contentType: "image/png"),
        "https://example.com/blob": .ok(makePNG(), contentType: "application/octet-stream"),
        "https://example.com/logo.svg": .ok(Data("<?xml version=\"1.0\"?><svg xmlns=\"http://www.w3.org/2000/svg\"/>".utf8), contentType: "image/svg+xml"),
    ])
    putHTML(["page.png", "data.png", "liar.png", "bad.svg", "empty.png", "blob", "logo.svg"]
        .map { "<img src=\"https://example.com/\($0)\">" }.joined(), pb)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: fakeFetcher())
    guard let url = savedURL(r) else { check(false, "not saved: \(r)"); return }
    check(contents(url) == ["img-01-blob.png", "img-02-logo.svg", "text.md"], "files \(contents(url))")
    check(notDownloaded(r) == 5, "notDownloaded \(r)")
}

test("16g Limits: one image too big (streamed or declared), total too big, too many images") { pb, dir in
    FakeWeb.reset(["https://example.com/huge.png": .stream(megabytes: 3),
                   "https://example.com/declared.png": .declaresSize(50_000_000),
                   "https://example.com/ok.png": .ok(makePNG(), contentType: "image/png")])
    putHTML("<img src=\"https://example.com/huge.png\"><img src=\"https://example.com/declared.png\"><img src=\"https://example.com/ok.png\">", pb)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: fakeFetcher { $0.maxImageBytes = 1024 * 1024 })
    guard let url = savedURL(r) else { check(false, "not saved: \(r)"); return }
    check(contents(url) == ["img-01-ok.png", "text.md"], "files \(contents(url))")
    check(notDownloaded(r) == 2, "notDownloaded \(r)")

    // Total: three 1 MB streams against a 1.5 MB budget, at most one fits.
    let sub = dir.appendingPathComponent("total", isDirectory: true)
    try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: false)
    FakeWeb.reset(["https://example.com/1.png": .stream(megabytes: 1), "https://example.com/2.png": .stream(megabytes: 1),
                   "https://example.com/3.png": .stream(megabytes: 1)])
    pb.clearContents()
    putHTML("<p>T</p><img src=\"https://example.com/1.png\"><img src=\"https://example.com/2.png\"><img src=\"https://example.com/3.png\">", pb)
    let r2 = ClipWriter.save(from: pb, to: sub, date: fixedDate,
                             fetcher: fakeFetcher { $0.maxImageBytes = 2 * 1024 * 1024; $0.maxTotalBytes = 1536 * 1024 })
    if case .saved(_, _, _, let images, let missing) = r2 {
        check(images <= 1 && images + missing == 3, "images \(images), missing \(missing)")
    } else { check(false, "not saved: \(r2)") }

    // Count: only the first maxImages are downloaded.
    let sub2 = dir.appendingPathComponent("count", isDirectory: true)
    try FileManager.default.createDirectory(at: sub2, withIntermediateDirectories: false)
    var routes: [String: FakeWeb.Reply] = [:]
    var html = ""
    for i in 1...5 { routes["https://example.com/p\(i).png"] = .ok(makePNG(), contentType: "image/png"); html += "<img src=\"https://example.com/p\(i).png\">" }
    FakeWeb.reset(routes)
    pb.clearContents()
    putHTML(html, pb)
    let r3 = ClipWriter.save(from: pb, to: sub2, date: fixedDate, fetcher: fakeFetcher { $0.maxImages = 2 })
    guard let url3 = savedURL(r3) else { check(false, "not saved: \(r3)"); return }
    check(contents(url3) == ["img-01-p1.png", "img-02-p2.png", "text.md"], "files \(contents(url3))")
    check(notDownloaded(r3) == 3 && FakeWeb.requests.count == 2, "result \(r3), requests \(FakeWeb.requests.count)")
}

test("16h Dangerous names from the URL stay inside the folder") { pb, dir in
    let png = makePNG()
    let urls = ["https://example.com/..%2F..%2Fevil%20name%3F.png?x=../../y#frag",
                "https://example.com/a/.hidden.png",
                "https://example.com/" + String(repeating: "dlouhy-nazev-", count: 20) + ".png",
                "https://example.com/x/%E2%80%AEgnp.exe",
                "https://example.com/",
                "https://example.com/image?id=7"]
    var routes: [String: FakeWeb.Reply] = [:]
    for u in urls { routes[u] = .ok(png, contentType: "image/png") }
    FakeWeb.reset(routes)
    putHTML(urls.map { "<img src=\"\($0)\">" }.joined(), pb)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: fakeFetcher())
    guard let url = savedURL(r) else { check(false, "not saved: \(r)"); return }
    let files = contents(url)
    check(files.count == urls.count + 1, "files \(files)")
    check(contents(dir) == [base], "something written outside: \(contents(dir))")
    for f in files where f != "text.md" {
        check(f.hasPrefix("img-0") && f.hasSuffix(".png"), "name \(f)")
        check(!f.contains("/") && !f.contains("..") && !f.contains("?") && !f.contains("#"), "unsafe \(f)")
        check(f.count <= 7 + 60 + 4, "too long \(f)")
        check(!f.unicodeScalars.contains("\u{202E}"), "bidi override kept \(f)")
    }
    check(files.contains("img-01-evil-name.png"), "evil \(files)")
    check(files.contains("img-02-hidden.png"), "hidden \(files)")
    check(files.contains("img-05.png") && files.contains("img-06.png"), "plain names \(files)")
}

test("16i Never contacted: this Mac, the local network, credentials in the URL, redirect to localhost") { pb, dir in
    let blocked = ["http://localhost/a.png", "http://127.0.0.1/a.png", "http://192.168.1.1/a.png", "http://10.0.0.5/a.png",
                   "http://169.254.169.254/latest/a.png", "http://[::1]/a.png", "http://printer.local/a.png",
                   "http://2130706433/a.png", "https://user:secret@example.com/a.png"]
    var routes: [String: FakeWeb.Reply] = ["https://example.com/jump.png": .redirect("http://127.0.0.1/a.png"),
                                          "https://example.com/hop.png": .redirect("https://example.org/final.png"),
                                          "https://example.org/final.png": .ok(makePNG(), contentType: "image/png")]
    for u in blocked { routes[u] = .ok(makePNG(), contentType: "image/png") }
    FakeWeb.reset(routes)
    putHTML("<p>T</p>" + (blocked + ["https://example.com/jump.png", "https://example.com/hop.png", "ftp://example.com/a.png"])
        .map { "<img src=\"\($0)\">" }.joined(), pb)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: fakeFetcher())
    guard let url = savedURL(r) else { check(false, "not saved: \(r)"); return }
    check(contents(url) == ["img-01-hop.png", "text.md"], "files \(contents(url))")
    check(notDownloaded(r) == blocked.count + 1, "notDownloaded \(r)")
    let asked = FakeWeb.requests.compactMap { $0.url?.host }
    check(!asked.contains { WebImageFetcher.requestURL(for: URL(string: "https://\($0)/")!) == nil }, "blocked host contacted: \(asked)")
    check(!FakeWeb.requests.contains { $0.url?.user != nil }, "credentials sent")

    for host in ["localhost", "LOCALHOST.", "127.1.2.3", "0.0.0.0", "172.16.0.1", "172.31.255.1", "192.168.0.10", "100.64.0.1",
                 "fe80::1", "fd00::1", "::ffff:127.0.0.1", "nas.local", "0x7f000001", "017700000001",
                 // other inet_aton spellings: octal, hex, fewer than four parts
                 "012.0.0.1", "0300.0250.0.1", "010.1", "0x0a.0.0.1", "127.1", "2130706433", "08.8.8.8", "1.2.3"] {
        check(WebImageFetcher.isBlockedHost(host), "\(host) should be blocked")
    }
    for host in ["example.com", "8.8.8.8", "93.184.216.34", "172.32.0.1", "1e100.net", "cdn.example.org", "2001:db8::1", "0.example.com"] {
        check(!WebImageFetcher.isBlockedHost(host), "\(host) should be allowed")
    }
}

test("16j Mix: local file, web image, data: image and the same web image twice, numbered in page order") { pb, dir in
    let src = FileManager.default.temporaryDirectory.appendingPathComponent("clipit-src-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: src) }
    let local = src.appendingPathComponent("Report chart.png")
    try makePNG().write(to: local)
    FakeWeb.reset(["https://example.com/web-photo.jpg": .ok(fakeJPEG, contentType: "image/jpeg")])
    let dataURI = "data:image/png;base64,\(makePNG().base64EncodedString())"
    putHTML("<p>1 <img src=\"\(local.absoluteString)\"></p><p>2 <img src=\"https://example.com/web-photo.jpg\"></p><p>3 <img src=\"\(dataURI)\"></p><p>4 <img src=\"https://example.com/web-photo.jpg\"></p><p>5 <img src=\"https://example.com/gone.png\"></p>", pb)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: fakeFetcher())
    guard let url = savedURL(r) else { check(false, "not saved: \(r)"); return }
    check(contents(url) == ["img-01-Report-chart.png", "img-02-web-photo.jpg", "img-03.png", "text.md"], "files \(contents(url))")
    check(readMD(r) == "1 ![](img-01-Report-chart.png)\n\n2 ![](img-02-web-photo.jpg)\n\n3 ![](img-03.png)\n\n4 ![](img-02-web-photo.jpg)\n\n5 ![](https://example.com/gone.png)\n",
          "md \(readMD(r).debugDescription)")
    check(notDownloaded(r) == 1, "notDownloaded \(r)")
    check(FakeWeb.requests.filter { $0.url?.path == "/web-photo.jpg" }.count == 1, "downloaded twice")
}

test("16k 120 web images: all downloaded, img-100 naming, fast") { pb, dir in
    var routes: [String: FakeWeb.Reply] = [:]
    var html = ""
    let png = makePNG()
    for i in 1...120 {
        routes["https://example.com/img/\(i).png"] = .ok(png, contentType: "image/png")
        html += "<p>Odstavec \(i)</p><img src=\"https://example.com/img/\(i).png\">"
    }
    FakeWeb.reset(routes)
    putHTML(html, pb)
    let start = Date()
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: fakeFetcher())
    let seconds = Date().timeIntervalSince(start)
    check(seconds < 10, "took \(seconds) s")
    guard let url = savedURL(r) else { check(false, "not saved: \(r)"); return }
    let files = contents(url)
    check(files.count == 121 && notDownloaded(r) == 0, "files \(files.count), \(r)")
    check(files.contains("img-01.png") && files.contains("img-100.png") && files.contains("img-120.png"), "names")
    print("      (120 web images in \(String(format: "%.2f", seconds)) s)")
}

test("16l Missing target folder: fails before downloading anything") { pb, dir in
    FakeWeb.reset(["https://example.com/a.png": .ok(makePNG(), contentType: "image/png")])
    putHTML("<img src=\"https://example.com/a.png\">", pb)
    let r = ClipWriter.save(from: pb, to: dir.appendingPathComponent("missing"), date: fixedDate, fetcher: fakeFetcher())
    if case .failed = r {} else { check(false, "expected failure, got \(r)") }
    check(FakeWeb.requests.isEmpty, "downloaded anyway")
}

// MARK: - 19. Menu header from config.env

/// KEY="value" lines of config.env, as `source` in build.sh reads them.
func readConfig() throws -> [String: String] {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let text = try String(contentsOf: root.appendingPathComponent("config.env"), encoding: .utf8)
    var out: [String: String] = [:]
    for line in text.split(separator: "\n") where !line.hasPrefix("#") {
        let parts = line.split(separator: "=", maxSplits: 1)
        guard parts.count == 2 else { continue }
        out[String(parts[0])] = String(parts[1]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }
    return out
}

func readBuildScript() throws -> String {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return try String(contentsOf: root.appendingPathComponent("build.sh"), encoding: .utf8)
}

test("19a Menu header: name, tagline, author and URL come from config.env through build.sh") { _, _ in
    let config = try readConfig()
    let build = try readBuildScript()
    // build.sh maps config.env to these Info.plist keys; the app reads them back.
    let mapping = ["CFBundleDisplayName": "APP_NAME", "AppTagline": "APP_TAGLINE",
                   "AppAuthor": "APP_AUTHOR", "AppAuthorURL": "APP_AUTHOR_URL"]
    var info: [String: Any] = [:]
    for (key, variable) in mapping {
        check(build.contains("<key>\(key)</key><string>${\(variable)"), "build.sh doesn't write \(key) from \(variable)")
        check(config[variable]?.isEmpty == false, "config.env has no \(variable)")
        info[key] = config[variable]
    }
    let header = MenuHeader(info: info, fallbackName: "x")
    check(header.name == config["APP_NAME"], "name \(header.name)")
    check(header.tagline == config["APP_TAGLINE"], "tagline \(String(describing: header.tagline))")
    check(header.authorLine == "by " + (config["APP_AUTHOR"] ?? ""), "author \(String(describing: header.authorLine))")
    check(header.authorURL?.absoluteString == config["APP_AUTHOR_URL"], "url \(String(describing: header.authorURL))")
    check(header.authorURL?.scheme == "https", "author URL should be https")
}

test("19b Menu header: empty author hides the line, a non-web URL is ignored, name falls back") { _, _ in
    let h = MenuHeader(info: ["AppTagline": "  ", "AppAuthor": "", "AppAuthorURL": "file:///etc/passwd"], fallbackName: "Fallback")
    check(h.name == "Fallback" && h.tagline == nil && h.authorLine == nil && h.authorURL == nil, "\(h)")
    let h2 = MenuHeader(info: ["CFBundleName": "Fork", "AppAuthor": "example.org", "AppAuthorURL": "javascript:alert(1)"], fallbackName: "x")
    check(h2.name == "Fork" && h2.authorLine == "by example.org" && h2.authorURL == nil, "\(h2)")
}

// MARK: - 18. Tracking pixels

test("18a Pixels by size in HTML (attribute, style, 0 px, one side only) are never requested, dropped, not counted") { pb, dir in
    let png = makePNG()
    FakeWeb.reset(["https://example.com/photo.png": .ok(png, contentType: "image/png"),
                   "https://example.com/line.png": .ok(png, contentType: "image/png")])
    putHTML("""
    <p>Hello <img src="https://track.example.net/o.gif?id=1" width="1" height="1" alt=""></p>
    <p>A <img src="https://track.example.net/s.gif" style="width:1px !important; height: 1px;"></p>
    <p>B <img src="https://track.example.net/z.gif" width="0" height="0"></p>
    <p>C <img src="https://track.example.net/w.gif" width="2px"></p>
    <p>D <img src="https://track.example.net/q.gif" width="600" style="width:1px;height:1px"></p>
    <p>E <img alt="photo" src="https://example.com/photo.png" width="50%"></p>
    <p>F <img src="https://example.com/line.png" width="1" height="600"></p>
    """, pb)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: fakeFetcher())
    guard let url = savedURL(r) else { check(false, "not saved: \(r)"); return }
    check(contents(url) == ["img-01-photo.png", "img-02-line.png", "text.md"], "files \(contents(url))")
    check(notDownloaded(r) == 0, "notDownloaded \(r)")
    check(!FakeWeb.requests.contains { $0.url?.host == "track.example.net" }, "pixel requested: \(FakeWeb.requests.map { $0.url!.absoluteString })")
    check(readMD(r) == "Hello\n\nA\n\nB\n\nC\n\nD\n\nE ![photo](img-01-photo.png)\n\nF ![](img-02-line.png)\n", "md \(readMD(r).debugDescription)")
}

test("18b Pixels found after download (real size 1×1 and 2×2) are dropped, 3×3 is kept") { pb, dir in
    FakeWeb.reset(["https://example.com/one.png": .ok(makePNG(width: 1, height: 1), contentType: "image/png"),
                   "https://example.com/two.png": .ok(makePNG(width: 2, height: 2), contentType: "image/png"),
                   "https://example.com/three.png": .ok(makePNG(width: 3, height: 3), contentType: "image/png")])
    putHTML("<p>X <img src=\"https://example.com/one.png\"> <img src=\"https://example.com/two.png\"> <img src=\"https://example.com/three.png\"></p>", pb)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: fakeFetcher())
    guard let url = savedURL(r) else { check(false, "not saved: \(r)"); return }
    check(contents(url) == ["img-01-three.png", "text.md"], "files \(contents(url))")
    check(notDownloaded(r) == 0, "notDownloaded \(r)")
    check(readMD(r) == "X ![](img-01-three.png)\n", "md \(readMD(r).debugDescription)")
}

test("18c E-mail with text and only a tracking pixel: text saved, no request") { pb, dir in
    FakeWeb.reset([:])
    pb.declareTypes([.html, .string], owner: nil)
    pb.setData(Data("<p>Dobrý den,</p><p>posílám podklady.</p><img src=\"https://track.example.net/open?u=42\" width=\"1\" height=\"1\">".utf8), forType: .html)
    pb.setData(Data("Dobrý den,\nposílám podklady.".utf8), forType: .string)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: fakeFetcher())
    check(savedKind(r) == .text, "kind \(r)")
    check(FakeWeb.requests.isEmpty, "requests \(FakeWeb.requests.count)")
    check(contents(dir) == [base + ".md"], "folder \(contents(dir))")
}

// MARK: - 17. Download switch

/// Throwaway defaults domain, removed after the test.
func withTestDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
    let suite = "clipit-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    try body(defaults)
}

test("17a Download switch: on by default, stored under downloadImages, false and \"NO\" both read as off") { _, _ in
    withTestDefaults { d in
        let prefs = ClipPreferences(defaults: d)
        check(prefs.downloadImages, "default should be on")
        prefs.downloadImages = false
        check(d.object(forKey: "downloadImages") as? Bool == false, "not stored under downloadImages")
        check(!ClipPreferences(defaults: d).downloadImages, "off not read back")
        d.set("NO", forKey: "downloadImages") // what a hand-typed `defaults write ... downloadImages NO` gives
        check(!ClipPreferences(defaults: d).downloadImages, "string NO not read as off")
        d.set(true, forKey: "downloadImages")
        check(ClipPreferences(defaults: d).downloadImages, "on not read back")
    }
}

test("17b Download switch off: no request at all, images stay links") { pb, dir in
    try withTestDefaults { d in
        let prefs = ClipPreferences(defaults: d)
        prefs.downloadImages = false
        FakeWeb.reset(["https://example.com/a.png": .ok(makePNG(), contentType: "image/png")])
        putHTML("<p>Mail</p><img src=\"https://example.com/a.png\">", pb)
        let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: prefs.imageFetcher(web: fakeFetcher()))
        check(FakeWeb.requests.isEmpty, "requests sent: \(FakeWeb.requests.count)")
        check(savedKind(r) == .markdown, "kind \(r)")
        check(readMD(r) == "Mail\n\n![](https://example.com/a.png)\n", "md \(readMD(r).debugDescription)")

        // Switched back on, the same clipboard downloads.
        prefs.downloadImages = true
        let sub = dir.appendingPathComponent("on", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: false)
        let r2 = ClipWriter.save(from: pb, to: sub, date: fixedDate, fetcher: prefs.imageFetcher(web: fakeFetcher()))
        check(FakeWeb.requests.count == 1 && savedKind(r2) == .folder, "on: \(r2), requests \(FakeWeb.requests.count)")
    }
}

// MARK: - 20. Source header (frontmatter)

/// A synthetic Safari archive: main page and the given subresources (url, MIME type, bytes).
func makeArchive(main: String?, html: String = "<p>x</p>", subresources: [(String, String, Data)] = []) -> Data {
    var mainResource: [String: Any] = ["WebResourceData": Data(html.utf8), "WebResourceMIMEType": "text/html",
                                       "WebResourceTextEncodingName": "UTF-8", "WebResourceFrameName": ""]
    if let main { mainResource["WebResourceURL"] = main }
    let subs: [[String: Any]] = subresources.map {
        ["WebResourceURL": $0.0, "WebResourceMIMEType": $0.1, "WebResourceData": $0.2]
    }
    var plist: [String: Any] = ["WebMainResource": mainResource]
    if !subs.isEmpty { plist["WebSubresources"] = subs }
    return try! PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
}

/// Chrome's copy: HTML, plain text and the page address.
func putChrome(_ html: String, plain: String = "plain", source: String?, _ pb: NSPasteboard) {
    var types: [NSPasteboard.PasteboardType] = [.html, .string]
    let sourceType = NSPasteboard.PasteboardType("org.chromium.source-url")
    if source != nil { types.append(sourceType) }
    pb.declareTypes(types, owner: nil)
    pb.setData(Data(html.utf8), forType: .html)
    pb.setData(Data(plain.utf8), forType: .string)
    if let source { pb.setString(source, forType: sourceType) }
}

/// Safari's copy: web archive, HTML and plain text.
func putSafari(_ html: String, plain: String = "plain", archive: Data, _ pb: NSPasteboard) {
    let archiveType = NSPasteboard.PasteboardType("com.apple.webarchive")
    pb.declareTypes([archiveType, .html, .string], owner: nil)
    pb.setData(archive, forType: archiveType)
    pb.setData(Data(html.utf8), forType: .html)
    pb.setData(Data(plain.utf8), forType: .string)
}

let stamp = SourceHeader.timestamp(fixedDate)

test("20a Source header switch: off by default, stored under sourceHeader; off = no header") { pb, _ in
    withTestDefaults { d in
        let prefs = ClipPreferences(defaults: d)
        check(!prefs.sourceHeader, "default should be off")
        putChrome("<p>a</p>", source: "https://example.com/a", pb)
        check(prefs.header(for: pb) == nil, "off must give no header")
        prefs.sourceHeader = true
        check(d.object(forKey: "sourceHeader") as? Bool == true, "not stored under sourceHeader")
        check(ClipPreferences(defaults: d).header(for: pb) == SourceHeader(source: "https://example.com/a"), "on: \(String(describing: prefs.header(for: pb)))")
        d.set("NO", forKey: "sourceHeader")
        check(!ClipPreferences(defaults: d).sourceHeader, "string NO not read as off")
    }
}

test("20b Header off: text, Markdown and folder are byte for byte what they were without the switch") { pb, dir in
    let plain = "# Nadpis\r\nŽluťoučký kůň 😀\n"
    putChrome("<p>a</p>", plain: plain, source: "https://example.com/a", pb)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: NoImageFetching(), header: nil)
    check((try? Data(contentsOf: savedURL(r)!)) == Data(plain.utf8), "text changed")

    let sub = dir.appendingPathComponent("md", isDirectory: true)
    try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: false)
    putChrome("<p>Mail</p><img src=\"https://example.com/a.png\">", source: "https://example.com/a", pb)
    let r2 = ClipWriter.save(from: pb, to: sub, date: fixedDate, fetcher: NoImageFetching())
    check(readMD(r2) == "Mail\n\n![](https://example.com/a.png)\n", "markdown \(readMD(r2).debugDescription)")

    let sub2 = dir.appendingPathComponent("folder", isDirectory: true)
    try FileManager.default.createDirectory(at: sub2, withIntermediateDirectories: false)
    let png = makePNG()
    putChrome("<p>A</p><img src=\"data:image/png;base64,\(png.base64EncodedString())\">", source: "https://example.com/a", pb)
    let r3 = ClipWriter.save(from: pb, to: sub2, date: fixedDate, fetcher: NoImageFetching())
    check(savedKind(r3) == .folder && readMD(r3) == "A\n\n![](img-01.png)\n", "folder \(r3) \(readMD(r3).debugDescription)")
}

test("20c Header on, Chrome: source from org.chromium.source-url, then saved, then the text unchanged") { pb, dir in
    let plain = "Text ze stránky\n"
    putChrome("<p>a</p>", plain: plain, source: "https://example.com/clanek?id=1", pb)
    let header = SourceHeader(pasteboard: pb)
    check(header.source == "https://example.com/clanek?id=1", "source \(String(describing: header.source))")
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: NoImageFetching(), header: header)
    let expected = "---\nsource: \"https://example.com/clanek?id=1\"\nsaved: \"\(stamp)\"\n---\n\n" + plain
    check(readMD(r) == expected, "md \(readMD(r).debugDescription)")
    if case .saved(_, _, let chars, _, _) = r { check(chars == plain.count, "characters count the clipboard, got \(chars)") }

    // The same header on a folder (text.md) and on converted Markdown.
    let png = makePNG()
    putChrome("<p>A</p><img src=\"data:image/png;base64,\(png.base64EncodedString())\">", source: "https://example.com/b", pb)
    let sub = dir.appendingPathComponent("f", isDirectory: true)
    try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: false)
    let r2 = ClipWriter.save(from: pb, to: sub, date: fixedDate, fetcher: NoImageFetching(), header: SourceHeader(pasteboard: pb))
    check(readMD(r2) == "---\nsource: \"https://example.com/b\"\nsaved: \"\(stamp)\"\n---\n\nA\n\n![](img-01.png)\n", "folder \(readMD(r2).debugDescription)")
    putChrome("<p>Mail</p><img src=\"https://example.com/a.png\">", source: "https://example.com/c", pb)
    let sub2 = dir.appendingPathComponent("m", isDirectory: true)
    try FileManager.default.createDirectory(at: sub2, withIntermediateDirectories: false)
    let r3 = ClipWriter.save(from: pb, to: sub2, date: fixedDate, fetcher: NoImageFetching(), header: SourceHeader(pasteboard: pb))
    check(readMD(r3) == "---\nsource: \"https://example.com/c\"\nsaved: \"\(stamp)\"\n---\n\nMail\n\n![](https://example.com/a.png)\n", "md \(readMD(r3).debugDescription)")
}

test("20d Header on, Safari: source from the archive's WebMainResource") { pb, dir in
    putSafari("<p>a</p>", archive: makeArchive(main: "https://example.org/wiki/Stránka"), pb)
    let header = SourceHeader(pasteboard: pb)
    check(header.source == "https://example.org/wiki/Stránka", "source \(String(describing: header.source))")
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: NoImageFetching(), header: header)
    check(readMD(r).hasPrefix("---\nsource: \"https://example.org/wiki/Stránka\"\nsaved: "), "md \(readMD(r).debugDescription)")
}

test("20e Header on, no address (Word, chat app, mail archive): only saved") { pb, dir in
    pb.declareTypes([.string], owner: nil)
    pb.setString("Jen text\n", forType: .string)
    check(SourceHeader(pasteboard: pb).source == nil, "plain text has no source")
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, header: SourceHeader(pasteboard: pb))
    check(readMD(r) == "---\nsaved: \"\(stamp)\"\n---\n\nJen text\n", "md \(readMD(r).debugDescription)")
    // Internal addresses are not a source; neither is an empty Chrome value.
    putSafari("<p>a</p>", archive: makeArchive(main: "applewebdata://1234-ABCD"), pb)
    check(SourceHeader(pasteboard: pb).source == nil, "applewebdata: taken as source")
    putSafari("<p>a</p>", archive: makeArchive(main: nil), pb)
    check(SourceHeader(pasteboard: pb).source == nil, "archive without URL")
    putChrome("<p>a</p>", source: "  ", pb)
    check(SourceHeader(pasteboard: pb).source == nil, "blank Chrome source")
    putChrome("<p>a</p>", source: "about:blank", pb)
    check(SourceHeader(pasteboard: pb).source == nil, "about:blank taken as source")
}

test("20f Header values are escaped for YAML: quotes, backslash, colon, line breaks can't break out") { _, _ in
    let h = SourceHeader(source: "https://x.cz/a?q=\"b\"&c=d\\e: f\n---\nevil: 1\u{2028}")
    let block = h.frontmatter(saved: fixedDate, timeZone: TimeZone(identifier: "Europe/Prague")!)
    check(block == "---\nsource: \"https://x.cz/a?q=\\\"b\\\"&c=d\\\\e: f\\n---\\nevil: 1\\L\"\nsaved: \"2027-01-15T09:00:00+01:00\"\n---\n\n",
          "block \(block.debugDescription)")
    check(block.components(separatedBy: "\n").filter { $0 == "---" }.count == 2, "a value opened or closed the block")
    // Summer time: offset +02:00.
    let summer = Date(timeIntervalSince1970: 1_782_000_000)
    check(SourceHeader.timestamp(summer, timeZone: TimeZone(identifier: "Europe/Prague")!) == "2026-06-21T02:00:00+02:00",
          "summer \(SourceHeader.timestamp(summer, timeZone: TimeZone(identifier: "Europe/Prague")!))")
    check(SourceHeader.timestamp(fixedDate, timeZone: TimeZone(identifier: "UTC")!) == "2027-01-15T08:00:00+00:00", "UTC")
}

test("20g Header on, image only: the .png gets no header") { pb, dir in
    let png = makePNG()
    pb.declareTypes([.png], owner: nil)
    pb.setData(png, forType: .png)
    let r = ClipWriter.save(from: pb, to: dir, date: fixedDate, header: SourceHeader(source: "https://example.com"))
    check(savedKind(r) == .image && (try? Data(contentsOf: savedURL(r)!)) == png, "png changed: \(r)")
}

// MARK: - 21. Images from Safari's web archive

/// Save with the switches as in the app: downloading on unless `downloads` is false.
func saveSafari(_ pb: NSPasteboard, _ dir: URL, downloads: Bool = true,
                web: @autoclosure () -> ImageFetching = fakeFetcher()) -> SaveResult {
    var result = SaveResult.failed("not run")
    withTestDefaults { d in
        let prefs = ClipPreferences(defaults: d)
        prefs.downloadImages = downloads
        result = ClipWriter.save(from: pb, to: dir, date: fixedDate, fetcher: prefs.imageFetcher(for: pb, web: web()))
    }
    return result
}

test("21a Safari archive has the image: written from the archive, no request, name from the URL") { pb, dir in
    let png = makePNG()
    FakeWeb.reset([:])
    let html = "<p>Článek</p><img src=\"https://example.com/media/graf-trzeb.png\" alt=\"Graf\"><p>Konec</p>"
    putSafari(html, archive: makeArchive(main: "https://example.com/clanek",
                                         subresources: [("https://example.com/media/graf-trzeb.png", "image/png", png)]), pb)
    let r = saveSafari(pb, dir)
    check(FakeWeb.requests.isEmpty, "requests sent: \(FakeWeb.requests.map { $0.url!.absoluteString })")
    check(savedKind(r) == .folder && notDownloaded(r) == 0, "result \(r)")
    check(readMD(r) == "Článek\n\n![Graf](img-01-graf-trzeb.png)\n\nKonec\n", "md \(readMD(r).debugDescription)")
    if let url = savedURL(r) {
        check(contents(url) == ["img-01-graf-trzeb.png", "text.md"], "files \(contents(url))")
        check((try? Data(contentsOf: url.appendingPathComponent("img-01-graf-trzeb.png"))) == png, "bytes differ")
    }
}

test("21b Safari archive without the image: downloaded as before; only that one is requested") { pb, dir in
    let png = makePNG()
    let other = makePNG(width: 5, height: 5)
    FakeWeb.reset(["https://example.com/b.png": .ok(other, contentType: "image/png")])
    putSafari("<img src=\"https://example.com/a.png\"><img src=\"https://example.com/b.png\"><img src=\"https://example.com/c.png\">",
              archive: makeArchive(main: "https://example.com/", subresources: [
                ("https://example.com/a.png", "image/png", png),
                ("https://example.com/unrelated.css", "text/css", Data("p{}".utf8)),
              ]), pb)
    let r = saveSafari(pb, dir)
    let asked = FakeWeb.requests.map { $0.url!.absoluteString }.sorted()
    check(asked == ["https://example.com/b.png", "https://example.com/c.png"], "requests \(asked)")
    check(readMD(r) == "![](img-01-a.png)![](img-02-b.png)![](https://example.com/c.png)\n", "md \(readMD(r).debugDescription)")
    check(notDownloaded(r) == 1, "not downloaded \(String(describing: notDownloaded(r)))")
}

test("21c Archive lookup: percent escapes, &amp; in the query, //host and http vs https, port, fragment") { pb, dir in
    let png = makePNG()
    FakeWeb.reset([:])
    let html = """
    <img src="https://example.com/obr%C3%A1zek%20jedna.png"><img src="//cdn.example.com/i.png?w=10&amp;h=5">\
    <img src="https://EXAMPLE.com:443/x.png#top"><img src="http://example.com/y.png">
    """
    putSafari(html, archive: makeArchive(main: "https://example.com/", subresources: [
        ("https://example.com/obrázek jedna.png".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.union(.urlHostAllowed).union(CharacterSet(charactersIn: ":/")))!, "image/png", png),
        ("http://cdn.example.com/i.png?w=10&h=5", "image/png", makePNG(width: 6, height: 6)),
        ("https://example.com/x.png", "image/png", makePNG(width: 7, height: 7)),
        ("https://example.com/y.png", "image/png", makePNG(width: 8, height: 8)),
    ]), pb)
    let r = saveSafari(pb, dir)
    check(FakeWeb.requests.isEmpty, "requests \(FakeWeb.requests.map { $0.url!.absoluteString })")
    check(readMD(r) == "![](img-01-obrázek-jedna.png)![](img-02-i.png)![](img-03-x.png)![](img-04-y.png)\n", "md \(readMD(r).debugDescription)")
}

test("21d Download Web Images off: nothing from the archive either, no request, links stay") { pb, dir in
    FakeWeb.reset(["https://example.com/a.png": .ok(makePNG(), contentType: "image/png")])
    putSafari("<p>Mail</p><img src=\"https://example.com/a.png\">",
              archive: makeArchive(main: "https://example.com/", subresources: [("https://example.com/a.png", "image/png", makePNG())]), pb)
    let r = saveSafari(pb, dir, downloads: false)
    check(FakeWeb.requests.isEmpty, "requests sent")
    check(savedKind(r) == .markdown && readMD(r) == "Mail\n\n![](https://example.com/a.png)\n", "result \(r) \(readMD(r).debugDescription)")
}

test("21e Archive bytes are checked: not an image goes to the download, pixels are dropped, SVG needs <svg") { pb, dir in
    FakeWeb.reset([:])
    let svg = Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"></svg>".utf8)
    putSafari("<p>T</p><img src=\"https://example.com/page.png\"><img src=\"https://example.com/p.gif\"><img src=\"https://example.com/i.svg\"><img src=\"https://example.com/fake.svg\">",
              archive: makeArchive(main: "https://example.com/", subresources: [
                ("https://example.com/page.png", "text/html", Data("<html>login</html>".utf8)),
                ("https://example.com/p.gif", "image/png", makePNG(width: 1, height: 1)),
                ("https://example.com/i.svg", "image/svg+xml", svg),
                ("https://example.com/fake.svg", "image/svg+xml", Data("hello".utf8)),
              ]), pb)
    let r = saveSafari(pb, dir)
    let asked = FakeWeb.requests.map { $0.url!.absoluteString }.sorted()
    check(asked == ["https://example.com/fake.svg", "https://example.com/page.png"], "requests \(asked)")
    check(readMD(r) == "T\n\n![](https://example.com/page.png)![](img-01-i.svg)![](https://example.com/fake.svg)\n", "md \(readMD(r).debugDescription)")
    check(notDownloaded(r) == 2, "not downloaded \(String(describing: notDownloaded(r)))")
}

test("21f Limits count archive and web together: images per save, bytes per image") { pb, dir in
    FakeWeb.reset(["https://example.com/d.png": .ok(makePNG(), contentType: "image/png")])
    let subs = ["a", "b", "c"].map { ("https://example.com/\($0).png", "image/png", makePNG()) }
    putSafari("<img src=\"https://example.com/a.png\"><img src=\"https://example.com/b.png\"><img src=\"https://example.com/c.png\"><img src=\"https://example.com/d.png\">",
              archive: makeArchive(main: "https://example.com/", subresources: subs), pb)
    let r = saveSafari(pb, dir, web: fakeFetcher { $0.maxImages = 2 })
    check(FakeWeb.requests.isEmpty, "requests \(FakeWeb.requests.count)")
    check(readMD(r) == "![](img-01-a.png)![](img-02-b.png)![](https://example.com/c.png)![](https://example.com/d.png)\n", "md \(readMD(r).debugDescription)")

    let sub = dir.appendingPathComponent("big", isDirectory: true)
    try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: false)
    FakeWeb.reset([:])
    let big = makePNG(width: 200, height: 200)
    putSafari("<img src=\"https://example.com/big.png\">",
              archive: makeArchive(main: "https://example.com/", subresources: [("https://example.com/big.png", "image/png", big)]), pb)
    let r2 = saveSafari(pb, sub, web: fakeFetcher { $0.maxImageBytes = big.count - 1 })
    check(readMD(r2) == "![](https://example.com/big.png)\n", "too big saved: \(readMD(r2).debugDescription)")
}

test("21g Archive image on a local address (127.0.0.1): taken from the archive, never contacted") { pb, dir in
    FakeWeb.reset([:])
    putSafari("<img src=\"http://127.0.0.1:8080/local.png\">",
              archive: makeArchive(main: "http://127.0.0.1:8080/", subresources: [("http://127.0.0.1:8080/local.png", "image/png", makePNG())]), pb)
    let r = saveSafari(pb, dir)
    check(FakeWeb.requests.isEmpty, "requests sent")
    check(readMD(r) == "![](img-01-local.png)\n", "md \(readMD(r).debugDescription)")
}

test("21h srcset: Safari archived the 2x picture, not src; //host and /path are read against the page; largest wins") { pb, dir in
    FakeWeb.reset([:])
    let small = makePNG(width: 10, height: 10)
    let big = makePNG(width: 40, height: 40)
    let html = """
    <img src="https://cdn.example.com/a-1x.png?u=1&amp;v=2" srcset="//cdn.example.com/a-2x.png?u=1&amp;v=2 2x">\
    <img src="https://example.com/b-1x.png" srcset="/img/b-2x.png 2x, /img/b-3x.png 3x">\
    <img src="https://example.com/c.png" srcset="https://example.com/c-2x.png 2x">
    """
    putSafari(html, archive: makeArchive(main: "https://example.com/clanek/1", subresources: [
        ("https://cdn.example.com/a-2x.png?u=1&v=2", "image/png", big),
        ("https://example.com/img/b-2x.png", "image/png", small),
        ("https://example.com/img/b-3x.png", "image/png", big),
    ]), pb)
    FakeWeb.reset(["https://example.com/c.png": .ok(small, contentType: "image/png")])
    let r = saveSafari(pb, dir)
    let asked = FakeWeb.requests.map { $0.url!.absoluteString }
    check(asked == ["https://example.com/c.png"], "only the image missing from the archive is downloaded, by src: \(asked)")
    check(readMD(r) == "![](img-01-a-1x.png)![](img-02-b-1x.png)![](img-03-c.png)\n", "md \(readMD(r).debugDescription)")
    if let url = savedURL(r) {
        check((try? Data(contentsOf: url.appendingPathComponent("img-01-a-1x.png"))) == big, "a: not the archived 2x")
        check((try? Data(contentsOf: url.appendingPathComponent("img-02-b-1x.png"))) == big, "b: not the largest")
    }
}

test("21i srcset parsing: descriptors, commas inside URLs, no spaces after commas") { _, _ in
    let html = #"<img src="https://x.cz/a.png" srcset="a.png 1x,b.png 2x , https://x.cz/c,d.png 300w, e.png">"#
    var got: [String] = []
    _ = HTMLToMarkdown.convert(html, tags: { tag in got = tag.srcset; return nil })
    check(got == ["a.png", "b.png", "https://x.cz/c,d.png", "e.png"], "srcset \(got)")
}

test("12 The general clipboard was not touched") { _, _ in
    check(NSPasteboard.general.changeCount == generalChangeCount, "general pasteboard changed")
}

print("")
print("\(passed) passed, \(failed) failed")
for f in failures { print("  - " + f) }
exit(failed == 0 ? 0 : 1)
