import AppKit
import ClipCore
import ServiceManagement
import UserNotifications

/// Name, tagline and repository come from Info.plist, which build.sh writes from config.env.
enum AppInfo {
    static func value(_ key: String) -> String? {
        let v = Bundle.main.object(forInfoDictionaryKey: key) as? String
        return (v?.isEmpty == false) ? v : nil
    }
    static var name: String { value("CFBundleDisplayName") ?? value("CFBundleName") ?? ProcessInfo.processInfo.processName }
    static var tagline: String? { value("AppTagline") }
    static var header: MenuHeader {
        MenuHeader(info: Bundle.main.infoDictionary ?? [:], fallbackName: ProcessInfo.processInfo.processName)
    }
    static var repoURL: URL? { value("AppRepositoryURL").flatMap(URL.init(string:)) }
    static var version: String { value("CFBundleShortVersionString") ?? "dev" }
    static var isBundled: Bool { Bundle.main.bundleIdentifier != nil }
}

/// Target folder, stored in UserDefaults under "folder".
/// Can be set from the command line: defaults write <bundle id> folder <path>
enum Settings {
    static let folderKey = "folder"

    static var folder: URL {
        get {
            if let path = UserDefaults.standard.string(forKey: folderKey), !path.isEmpty {
                return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
            }
            return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
        }
        set { UserDefaults.standard.set(newValue.path, forKey: folderKey) }
    }
}

enum LoginItem {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    static var statusText: String {
        switch status {
        case .enabled: return "enabled"
        case .requiresApproval: return "waiting for approval in System Settings > General > Login Items"
        case .notRegistered: return "disabled"
        case .notFound: return "disabled (not registered yet)"
        @unknown default: return "unknown"
        }
    }

    static func enable() throws { try SMAppService.mainApp.register() }
    static func disable() throws { try SMAppService.mainApp.unregister() }
}

enum Notifier {
    private static var asked = false

    /// Notifications are a bonus. The icon is the main signal.
    static func post(title: String, body: String) {
        guard AppInfo.isBundled else { return }
        let center = UNUserNotificationCenter.current()
        let send = {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
        if asked {
            send()
        } else {
            asked = true
            center.requestAuthorization(options: [.alert]) { granted, _ in if granted { send() } }
        }
    }
}

/// `downloads`: whether web images were meant to be downloaded. When the user switched it
/// off, the links are what they asked for, so they are not reported as "not downloaded".
func describe(_ result: SaveResult, downloads: Bool = true) -> (ok: Bool, title: String, body: String) {
    let numbers = NumberFormatter()
    numbers.numberStyle = .decimal
    func count(_ n: Int) -> String { numbers.string(from: NSNumber(value: n)) ?? "\(n)" }
    switch result {
    case .saved(let url, let kind, let characters, let images, let notDownloaded):
        let name = url.lastPathComponent + (kind == .folder ? "/" : "")
        var parts: [String] = []
        if kind != .image { parts.append("\(count(characters)) characters") }
        if images > 0 { parts.append(images == 1 ? "1 image" : "\(count(images)) images") }
        if notDownloaded > 0 && downloads {
            parts.append(notDownloaded == 1 ? "1 image not downloaded, kept as a link"
                                            : "\(count(notDownloaded)) images not downloaded, kept as links")
        }
        return (true, "Saved \(name)", parts.joined(separator: ", "))
    case .nothing(.empty):
        return (false, "Nothing to save", "The clipboard is empty.")
    case .nothing(.files):
        return (false, "Nothing saved", "Copied files aren't supported yet. Copy text or an image.")
    case .failed(let message):
        return (false, "Not saved", message)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem!
    private var resetIcon: DispatchWorkItem?
    /// A save is running (web images can take up to a minute). Clicks wait for it.
    private var busy = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Icon.idle
        item.button?.toolTip = "\(AppInfo.name): click to save the clipboard, right-click for menu"
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            save()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector?, key: String = "") -> NSMenuItem {
            let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
            mi.target = self
            menu.addItem(mi)
            return mi
        }
        // Header from config.env: icon + name, tagline, "by <author>" (opens the author's site).
        let header = AppInfo.header
        let title = NSMenuItem()
        title.view = HeaderView.make(name: header.name)
        title.isEnabled = false
        menu.addItem(title)
        if let tagline = header.tagline {
            let t = add(tagline, nil)
            t.isEnabled = false
            t.attributedTitle = NSAttributedString(string: tagline, attributes: [
                .foregroundColor: NSColor.secondaryLabelColor,
                .font: NSFontManager.shared.convert(NSFont.menuFont(ofSize: 0), toHaveTrait: .italicFontMask),
            ])
        }
        if let line = header.authorLine {
            let a = add(line, header.authorURL == nil ? nil : #selector(openAuthor))
            a.isEnabled = header.authorURL != nil
            a.toolTip = header.authorURL?.absoluteString
        }
        menu.addItem(.separator())
        _ = add("Save Clipboard", #selector(save))
        _ = add("Open Folder", #selector(openFolder))
        _ = add("Change Folder…", #selector(changeFolder))
        let current = add("Saving to: \(Settings.folder.lastPathComponent)", nil)
        current.isEnabled = false
        current.toolTip = Settings.folder.path
        menu.addItem(.separator())
        let downloads = add("Download Web Images", #selector(toggleDownloads))
        downloads.state = ClipPreferences().downloadImages ? .on : .off
        downloads.toolTip = "Off: images that are only online stay links, the app makes no network request."
        let sourceHeader = add("Add Source Header", #selector(toggleSourceHeader))
        sourceHeader.state = ClipPreferences().sourceHeader ? .on : .off
        sourceHeader.toolTip = "On: each Markdown file starts with the page address (when the clipboard has one) and the time of saving."
        let login = add("Launch at Login", #selector(toggleLogin))
        switch LoginItem.status {
        case .enabled: login.state = .on
        case .requiresApproval: login.state = .mixed
        default: login.state = .off
        }
        _ = add("About \(AppInfo.name)", #selector(about))
        menu.addItem(.separator())
        _ = add("Quit", #selector(quit), key: "q")

        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc private func save() {
        guard !busy else { NSSound.beep(); return }
        // The clipboard is read now, on the main thread; downloading and writing happen
        // in the background so the menu bar never freezes.
        let payload = ClipReader.read(.general)
        let folder = Settings.folder
        let date = Date()
        let prefs = ClipPreferences()
        let downloads = prefs.downloadImages
        let fetcher = prefs.imageFetcher(for: .general)
        let header = prefs.header(for: .general)
        busy = true
        if case .webPage = payload, downloads {
            resetIcon?.cancel()
            item.button?.image = Icon.busy
            item.button?.toolTip = "\(AppInfo.name): downloading images…"
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = ClipWriter.save(payload, to: folder, date: date, fetcher: fetcher, header: header)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                let info = describe(result, downloads: downloads)
                self.flash(info.ok ? Icon.success : Icon.failure)
                self.item.button?.toolTip = info.title + (info.body.isEmpty ? "" : " (\(info.body))")
                Notifier.post(title: info.title, body: info.body)
            }
        }
    }

    private func flash(_ image: NSImage) {
        resetIcon?.cancel()
        item.button?.image = image
        let work = DispatchWorkItem { [weak self] in self?.item.button?.image = Icon.idle }
        resetIcon = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    @objc private func openAuthor() {
        if let url = AppInfo.header.authorURL { NSWorkspace.shared.open(url) }
    }

    @objc private func toggleDownloads() {
        let prefs = ClipPreferences()
        prefs.downloadImages.toggle()
    }

    @objc private func toggleSourceHeader() {
        let prefs = ClipPreferences()
        prefs.sourceHeader.toggle()
    }

    @objc private func openFolder() {
        NSWorkspace.shared.open(Settings.folder)
    }

    @objc private func changeFolder() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = Settings.folder
        panel.prompt = "Use This Folder"
        panel.message = "Where should \(AppInfo.name) save the clipboard?"
        if panel.runModal() == .OK, let url = panel.url {
            Settings.folder = url
        }
    }

    @objc private func toggleLogin() {
        do {
            switch LoginItem.status {
            case .enabled:
                try LoginItem.disable()
            case .requiresApproval:
                askToApprove()
            default:
                try LoginItem.enable()
                if LoginItem.status == .requiresApproval { askToApprove() }
            }
        } catch {
            alert("Couldn't change Launch at Login", error.localizedDescription)
        }
    }

    private func askToApprove() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Allow \(AppInfo.name) in Login Items"
        a.informativeText = "macOS needs your OK. Open System Settings > General > Login Items and switch \(AppInfo.name) on."
        a.addButton(withTitle: "Open System Settings")
        a.addButton(withTitle: "Cancel")
        if a.runModal() == .alertFirstButtonReturn {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    @objc private func about() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "\(AppInfo.name) \(AppInfo.version)"
        var text = AppInfo.tagline.map { $0 + "\n\n" } ?? ""
        text += "Click the icon to save the clipboard as a Markdown file. Right-click for this menu."
        a.informativeText = text
        if let repo = AppInfo.repoURL {
            a.addButton(withTitle: "Open on GitHub")
            a.addButton(withTitle: "OK")
            if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(repo) }
        } else {
            a.runModal()
        }
    }

    private func alert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

// MARK: - Command line (used by AGENTS.md; normal use needs no Terminal)

let arguments = Array(CommandLine.arguments.dropFirst())

func printHelp(to handle: FileHandle) {
    let text = """
    \(AppInfo.name): saves the clipboard as a Markdown file.
    Run without arguments to start the menu bar app.
      --save            save the clipboard once and exit
      --folder          print the target folder
      --enable-login    launch at login
      --disable-login   don't launch at login
      --login-status    print the launch-at-login state
      --version
    Set the folder: defaults write \(Bundle.main.bundleIdentifier ?? "<bundle id>") folder <path>
    Keep web images as links: defaults write \(Bundle.main.bundleIdentifier ?? "<bundle id>") \(ClipPreferences.downloadImagesKey) -bool false
    Start files with source and time: defaults write \(Bundle.main.bundleIdentifier ?? "<bundle id>") \(ClipPreferences.sourceHeaderKey) -bool true

    """
    handle.write(Data(text.utf8))
}

func runCommandLine(_ args: [String]) -> Int32? {
    guard let first = args.first else { return nil }
    switch first {
    case "--enable-login":
        do {
            try LoginItem.enable()
            print("Launch at login: \(LoginItem.statusText)")
            if LoginItem.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            return 0
        } catch {
            print("Couldn't enable launch at login: \(error.localizedDescription)")
            return 1
        }
    case "--disable-login":
        do {
            try LoginItem.disable()
            print("Launch at login: \(LoginItem.statusText)")
            return 0
        } catch {
            print("Couldn't disable launch at login: \(error.localizedDescription)")
            return 1
        }
    case "--login-status":
        print("Launch at login: \(LoginItem.statusText)")
        return 0
    case "--folder":
        print(Settings.folder.path)
        return 0
    case "--save":
        let prefs = ClipPreferences()
        let info = describe(ClipWriter.save(from: .general, to: Settings.folder, fetcher: prefs.imageFetcher(for: .general),
                                                    header: prefs.header(for: .general)),
                            downloads: prefs.downloadImages)
        print(info.title + (info.body.isEmpty ? "" : " (\(info.body))") + " in \(Settings.folder.path)")
        return info.ok ? 0 : 1
    case "--version":
        print("\(AppInfo.name) \(AppInfo.version)")
        return 0
    case "--help", "-h":
        printHelp(to: FileHandle.standardOutput)
        return 0
    default:
        // Finder and launchd may pass arguments such as -psn_...; ignore those.
        if first.hasPrefix("-psn") { return nil }
        if first.hasPrefix("--") {
            FileHandle.standardError.write(Data("Unknown option: \(first)\n".utf8))
            printHelp(to: FileHandle.standardError)
            return 2
        }
        return nil
    }
}

if let code = runCommandLine(arguments) {
    exit(code)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
