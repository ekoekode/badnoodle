import SwiftUI
import AppKit
import ServiceManagement

struct SettingsScreen: View {
    @State private var icon = MenuIcon.current
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var markers = Overlay.hintsOn
    @State private var every = Delegate.interval
    @State private var daily = Update.enabled
    private var app: Delegate? { NSApp?.delegate as? Delegate }

    var body: some View {
        SectionLabel(L("Symbol in der Menüleiste", "Menu bar icon"))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
            ForEach(MenuIcon.allCases) { i in
                Button { icon = i; MenuIcon.current = i; app?.icon() } label: {
                    VStack(spacing: 4) {
                        Image(nsImage: i.image()).renderingMode(.template).frame(height: 20)
                        Text(i.name).font(.system(size: 11))
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 8).contentShape(Rectangle())
                    .modifier(Boxed(color: icon == i ? .accentColor : .primary.opacity(0.12), width: icon == i ? 2 : 1))
                }
                .buttonStyle(.plain).accessibilityAddTraits(icon == i ? .isSelected : [])
            }
        }
        SectionLabel(L("Start", "Startup"))
        line(L("Beim Anmelden starten", "Launch at login"), Binding(get: { login }, set: { setLogin($0) }))
        if !Overlay.desktop {
            line(L("Markierung am Rand zeigen", "Show edge markers"),
                 Binding(get: { markers }, set: { markers = $0; Overlay.hintsOn = $0; if let a = app { a.overlay.syncHints(a.ports) } }))
        }
        SectionLabel(L("Aktualisierung", "Refresh"))
        Picker(L("Kabelwerte, wenn geschlossen", "Cable stats when closed"),
               selection: Binding(get: { every }, set: { every = $0; Delegate.interval = $0; app?.schedule() })) {
            ForEach(Delegate.intervals, id: \.self) { s in
                Text(s == 0 ? L("Nur bei Änderungen", "Only on changes") : L("Alle \(s) Sekunden", "Every \(s) seconds")).tag(s)
            }
        }
        .font(.system(size: 13)).padding(10).modifier(Boxed())
        SectionLabel("Updates")
        line(L("Täglich nach Updates suchen", "Check for updates daily"),
             Binding(get: { daily }, set: { daily = $0; Update.enabled = $0; Update.schedule() }))
        row("BadNoodle \(Delegate.version)", L("Jetzt suchen", "Check Now")) { Update.check(manual: true) }
        SectionLabel(L("Info", "About"))
        row(L("Verbindungsprotokoll", "Connection log"), L("Öffnen", "Open")) {
            if let f = app?.store.logFile, FileManager.default.fileExists(atPath: f.path) { NSWorkspace.shared.open(f) }
            else { NSSound.beep() }
        }
        row(L("Diagnose für Fehlerberichte", "Diagnostics for bug reports"), L("Kopieren", "Copy")) { app?.copyDiagnostics() }
        row(L("Mitwirkende und Lizenzen", "Credits and licenses"), L("Anzeigen", "Show")) { app?.about() }
        row("BadNoodle", L("Beenden", "Quit")) { NSApp.terminate(nil) }
    }

    private func line(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch).controlSize(.small).font(.system(size: 13)).padding(10).modifier(Boxed())
    }
    private func row(_ title: String, _ button: String, _ action: @escaping () -> Void) -> some View {
        HStack { Text(title); Spacer(); Button(button, action: action) }.font(.system(size: 13)).padding(10).modifier(Boxed())
    }
    private func setLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { NSAlert(error: error).runModal() }
        login = SMAppService.mainApp.status == .enabled
    }
}
