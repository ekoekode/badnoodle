import AppKit

/// Update check against this project's GitHub releases. Off until the user turns it on.
/// It only reads the release list and, after asking, opens the download page; nothing is installed by the app.
@MainActor enum Update {
    static let api = URL(string: "https://api.github.com/repos/ekoekode/badnoodle/releases?per_page=10")!
    struct Release: Decodable { var tag_name: String; var draft: Bool; var html_url: String }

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
        // Only ever open this project's own release pages.
        guard r.html_url.hasPrefix("https://github.com/ekoekode/badnoodle/releases/"), let page = URL(string: r.html_url) else { return }
        let a = NSAlert(); a.messageText = L("BadNoodle \(number(r.tag_name)) ist verfügbar", "BadNoodle \(number(r.tag_name)) is available")
        a.informativeText = L("Du hast \(Delegate.version). Die Download-Seite wird im Browser geöffnet.", "You have \(Delegate.version). The download page opens in your browser.")
        a.addButton(withTitle: L("Download-Seite öffnen", "Open Download Page"))
        a.addButton(withTitle: L("Später", "Later"))
        a.addButton(withTitle: L("Diese Version überspringen", "Skip This Version"))
        NSApp.activate(ignoringOtherApps: true)
        switch a.runModal() {
        case .alertFirstButtonReturn: NSWorkspace.shared.open(page)
        case .alertThirdButtonReturn: UserDefaults.standard.set(r.tag_name, forKey: "skippedUpdate")
        default: break
        }
    }

    private static func tell(_ title: String, _ text: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = text
        NSApp.activate(ignoringOtherApps: true); a.runModal()
    }
}
