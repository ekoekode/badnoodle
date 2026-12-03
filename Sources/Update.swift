import AppKit
import CryptoKit

/// Update check against this project's GitHub releases. Off until the user turns it on.
/// It reads the release list and, only after the user clicks Install, downloads that release, checks it, swaps the app and relaunches.
/// It never opens a web page.
@MainActor enum Update {
    static let api = URL(string: "https://api.github.com/repos/ekoekode/badnoodle/releases?per_page=10")!
    struct Asset: Decodable { var name: String; var browser_download_url: String; var digest: String? }
    struct Release: Decodable { var tag_name: String; var draft: Bool; var assets: [Asset] }
    static let downloads = "https://github.com/ekoekode/badnoodle/releases/download/"
    private static var installing = false

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "checkForUpdates") }   // Default: off
        set { UserDefaults.standard.set(newValue, forKey: "checkForUpdates") }
    }
    private static var timer: Timer?

    /// Asked once, on the first launch. "Not Now" is the default button.
    static func askOnce() {
        guard !UserDefaults.standard.bool(forKey: "askedAboutUpdates") else { return }
        UserDefaults.standard.set(true, forKey: "askedAboutUpdates")
        let a = NSAlert(); a.messageText = L("Nach Updates suchen?", "Check for updates?")
        a.informativeText = L("BadNoodle kann einmal am Tag bei GitHub nach einer neuen Version fragen. Es wird nichts über deinen Mac gesendet, und es fragt immer, bevor etwas passiert.",
                              "BadNoodle can ask GitHub once a day whether there is a new version. Nothing about your Mac is sent, and it always asks before doing anything.")
        a.addButton(withTitle: L("Nicht jetzt", "Not Now"))
        a.addButton(withTitle: L("Suchen", "Check Daily"))
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertSecondButtonReturn { enabled = true; schedule() }
    }

    /// Looks once an hour whether a day has passed. No timer at all while the setting is off.
    static func schedule() {
        timer?.invalidate(); timer = nil
        guard enabled else { return }
        let due = {
            let last = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast
            if Date().timeIntervalSince(last) > 86_400 { check(manual: false) }
        }
        let t = Timer(timeInterval: 3600, repeats: true) { _ in MainActor.assumeIsolated { due() } }
        t.tolerance = 600; RunLoop.main.add(t, forMode: .common)
        timer = t
        due()
    }

    /// "v0.2-beta" -> "0.2"
    static func number(_ tag: String) -> String { String(tag.drop { !$0.isNumber }.prefix { $0.isNumber || $0 == "." }) }

    static func newest(_ list: [Release], than current: String) -> Release? {
        list.filter { !$0.draft && number($0.tag_name).compare(current, options: .numeric) == .orderedDescending }
            .max { number($0.tag_name).compare(number($1.tag_name), options: .numeric) == .orderedAscending }
    }

    static func check(manual: Bool) {
        UserDefaults.standard.set(Date(), forKey: "lastUpdateCheck")
        Task {
            let session = URLSession(configuration: .ephemeral); defer { session.finishTasksAndInvalidate() }
            guard let (data, response) = try? await session.data(from: api), (response as? HTTPURLResponse)?.statusCode == 200,
                  let list = try? JSONDecoder().decode([Release].self, from: data) else {
                if manual { tell(L("Update-Suche fehlgeschlagen", "Couldn't check for updates"), L("Prüfe die Verbindung und versuche es erneut.", "Check your connection and try again.")) }
                return
            }
            guard let r = newest(list, than: Delegate.version) else {
                if manual { tell(L("Du bist aktuell", "You're up to date"), "BadNoodle \(Delegate.version)") }
                return
            }
            if !manual, UserDefaults.standard.string(forKey: "skippedUpdate") == r.tag_name { return }
            offer(r)
        }
    }

    private static func offer(_ r: Release) {
        let a = NSAlert(); a.messageText = L("BadNoodle \(number(r.tag_name)) ist verfügbar", "BadNoodle \(number(r.tag_name)) is available")
        a.informativeText = L("Du hast \(Delegate.version). Die App lädt das Update, installiert es und startet neu.",
                              "You have \(Delegate.version). The app downloads the update, installs it and restarts.")
        a.addButton(withTitle: L("Installieren", "Install Update"))
        a.addButton(withTitle: L("Später", "Later"))
        a.addButton(withTitle: L("Diese Version überspringen", "Skip This Version"))
        NSApp.activate(ignoringOtherApps: true)
        switch a.runModal() {
        case .alertFirstButtonReturn: install(r)
        case .alertThirdButtonReturn: UserDefaults.standard.set(r.tag_name, forKey: "skippedUpdate")
        default: break
        }
    }

    struct Failure: Error { var text: String }

    private static func install(_ r: Release) {
        guard !installing else { return }
        installing = true
        Task {
            defer { installing = false }
            do {
                guard let asset = r.assets.first(where: { $0.name.hasPrefix("BadNoodle") && $0.name.hasSuffix(".zip") }),
                      asset.browser_download_url.hasPrefix(downloads), let url = URL(string: asset.browser_download_url), let digest = asset.digest
                else { throw Failure(text: L("Diese Version hat keine prüfbare Datei.", "This version has no file that can be checked.")) }
                let session = URLSession(configuration: .ephemeral); defer { session.finishTasksAndInvalidate() }
                let (file, response) = try await session.download(from: url)
                defer { try? FileManager.default.removeItem(at: file) }
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure(text: L("Download fehlgeschlagen.", "The download failed.")) }
                // Never restart in the middle of an ejection.
                while Eject.busy > 0 { try await Task.sleep(nanoseconds: 500_000_000) }
                let app = Bundle.main.bundleURL
                try swap(zip: file, digest: digest, version: number(r.tag_name), app: app, identifier: Bundle.main.bundleIdentifier ?? "")
                relaunch(app)
            } catch {
                retry(r, (error as? Failure)?.text ?? error.localizedDescription)
            }
        }
    }

    /// Checks the downloaded zip and puts it in the app's place. The old app stays untouched unless every check passes.
    static func swap(zip: URL, digest: String, version: String, app: URL, identifier: String) throws {
        let fm = FileManager.default
        let sum = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
        guard digest == "sha256:" + sum else { throw Failure(text: L("Die Datei ist beschädigt.", "The file is damaged.")) }
        // A copy that macOS runs from a read-only place cannot replace itself.
        guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/"), fm.isWritableFile(atPath: app.deletingLastPathComponent().path)
        else { throw Failure(text: L("Lege BadNoodle in den Ordner Programme und öffne es von dort.", "Move BadNoodle to the Applications folder and open it from there.")) }
        let temp = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? fm.removeItem(at: temp) }
        let bad = Failure(text: L("Die Datei ist nicht die erwartete App.", "The file is not the expected app."))
        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, temp.path]) else { throw bad }
        let new = temp.appendingPathComponent("BadNoodle.app")
        let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == identifier, info?["CFBundleShortVersionString"] as? String == version,
              run("/usr/bin/codesign", ["--verify", "--deep", "--strict", new.path]) else { throw bad }
        _ = try fm.replaceItemAt(app, withItemAt: new)
    }

    private static func run(_ tool: String, _ args: [String]) -> Bool {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// Opens the new copy once this one has quit.
    private static func relaunch(_ app: URL) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"", app.path, "\(ProcessInfo.processInfo.processIdentifier)"]
        try? p.run()
        NSApp.terminate(nil)
    }

    private static func retry(_ r: Release, _ why: String) {
        let a = NSAlert(); a.messageText = L("Update nicht installiert", "Update not installed"); a.informativeText = why
        a.addButton(withTitle: L("Erneut versuchen", "Try Again"))
        a.addButton(withTitle: L("Abbrechen", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn { install(r) }
    }

    private static func tell(_ title: String, _ text: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = text
        NSApp.activate(ignoringOtherApps: true); a.runModal()
    }
}
