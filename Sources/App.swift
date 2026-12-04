import SwiftUI
import AppKit
import IOKit
import ServiceManagement

struct Card: View {
    let r: PortReport; let settled: Bool; let left: Bool
    var interactive = false
    var details: (Screen) -> Void = { _ in }
    var resized: () -> Void = {}
    var startOpen = false       // for --snapshots
    @State private var expanded = false
    @State private var state = ""   // "", busy, ok, fail
    func eject() {
        state = "busy"; Eject.busy += 1
        Eject.run(r.volumes) { Eject.busy -= 1; state = $0 ? "ok" : "fail" }
    }
    var line: String? {
        switch state {
        case "busy": return L("Wird ausgeworfen …", "Ejecting …")
        case "ok": return L("Ausgeworfen, Kabel kann raus", "Ejected, safe to unplug")
        case "fail": return L("In Gebrauch, nicht ausgeworfen", "In use, not ejected")
        default: return nil
        }
    }
    /// Charger only, with a live reading: the live figure is the headline.
    var liveIn: Double? { r.gbps == nil && r.volumes.isEmpty && r.display == nil && r.powerIn?.live == true ? r.powerIn?.watts : nil }
    var color: Color { r.health == .idle ? .secondary : r.health.color }
    /// Chain on hover: data when there is a data verdict, otherwise power.
    var links: [ChainLink] { r.dataChain.isEmpty ? r.powerChain : Array(r.dataChain.prefix(3)) }
    /// The screen the card as a whole belongs to.
    var main: Screen { r.sd ? .sd : r.display != nil ? .display : liveIn != nil ? .power : .link }
    func screen(_ l: ChainLink) -> Screen {
        if r.hdmi || l.icon == "display" { return .display }
        if l.icon == "powerplug" || l.label == "Into Mac" { return .power }
        return l.label == "Cable" ? .cable : ["Device", "Dock"].contains(l.label) ? .device : .link
    }
    /// Devices below the card's own line; hubs and the dock are not counted.
    var listed: Int { r.tree.isEmpty ? (r.devices.count > 1 ? r.devices.count : 0) : r.tree.filter { $0.depth > 0 && $0.icon != "arrow.triangle.branch" }.count }
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            // On a desktop the position says nothing, so the card names its port.
            if Overlay.desktop { Text(r.place).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary) }
            // The status icon sits in the headline row, so it takes no column of its own.
            HStack(spacing: 6) {
                Group { if r.hdmi { HDMIMark() } else { Image(systemName: r.icon).font(.system(size: 12, weight: .semibold)) } }.foregroundStyle(color)
                Text(!settled && r.health == .idle ? L("Erkenne …", "Detecting …") : liveIn.map { Fmt.watts($0) + " in" } ?? r.headline)
                    .font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
            }
            .contentShape(Rectangle()).onTapGesture { details(main) }
            if settled || r.health != .idle {
                // "Thunderbolt" and the dock's name get a line each; long names wrap.
                let text = (line ?? r.subtitle).replacingOccurrences(of: "Thunderbolt · ", with: "Thunderbolt\n")
                Text(text).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .frame(width: text.split(separator: "\n").contains { $0.count > 38 } ? 260 : nil, alignment: .leading)
                    .contentShape(Rectangle()).onTapGesture { details(main) }
                if liveIn != nil, let w = r.contractW {
                    Label("\(w) W charger", systemImage: "arrow.down").font(.system(size: 11, weight: .semibold)).labelStyle(.titleAndIcon)
                } else { PowerLine(r: r) }
            }
            if let n = r.chipNote, n.reading {
                Label(n.text, systemImage: n.icon).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if r.flaps > 1 { WarningChip(text: L("\(r.flaps)× kurz getrennt", "Reconnected \(r.flaps)× in 10 min")).onTapGesture { details(.link) } }
            if r.facts?.warnings.isEmpty == false { WarningChip(text: L("Auffälliger Kabelchip", "Odd cable chip")).onTapGesture { details(.cable) } }
            if interactive {
                VStack(alignment: .leading, spacing: 8) {
                    if links.count > 1 { Chain(links: links) { details(screen($0)) } }
                    if r.hdmi, let d = r.display {
                        HStack {
                            Label(d.resolution, systemImage: "arrow.up.left.and.arrow.down.right")
                            Spacer(minLength: 4); Label(d.refresh, systemImage: "arrow.clockwise")
                            Spacer(minLength: 4); Label(d.color, systemImage: "paintpalette")
                        }.font(.system(size: 11)).monospacedDigit()
                    }
                    // Closed until asked for: the dock tree, or the devices behind a hub.
                    if listed > 0 {
                        Button { expanded.toggle(); resized() } label: {
                            HStack(spacing: 6) {
                                Image(systemName: expanded ? "chevron.down" : "chevron.right").frame(width: 14)
                                Text(listed == 1 ? L("1 Gerät", "1 device") : L("\(listed) Geräte", "\(listed) devices"))
                                Spacer(minLength: 0)
                            }.font(.system(size: 11, weight: .semibold)).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if expanded {
                            if max(r.tree.count, r.tree.isEmpty ? r.devices.count : 0) > 8 {
                                ScrollView { rows.padding(.trailing, 12) }.frame(height: 160).scrollIndicators(.visible)
                            } else { rows }
                        }
                    }
                    // A named drive needs its own line.
                    if !r.copyName.isEmpty, let t = r.copyNow { Label(r.copyName + ": " + duration(t) + " / 100 GB", systemImage: "clock").font(.system(size: 11)).lineLimit(1) }
                    HStack(spacing: 6) {
                        if r.copyName.isEmpty, let t = r.copyNow { Label(duration(t) + " / 100 GB", systemImage: "clock").font(.system(size: 11)) }
                        Spacer(minLength: 0)
                        if !r.volumes.isEmpty {
                            if state == "busy" { ProgressView().controlSize(.small) }
                            else if state == "ok" { Image(systemName: "checkmark") }
                            else {
                                Button(action: eject) { Label(r.thunderbolt && r.volumes.count > 1 ? L("Alle auswerfen", "Eject all") : L("Auswerfen", "Eject"), systemImage: "eject.fill") }
                                    .help(L("Auswerfen: ", "Eject: ") + r.volumes.joined(separator: ", "))
                            }
                        }
                        Button { details(main) } label: { Label("Details", systemImage: "chevron.right") }
                    }.controlSize(.small)
                }
                .frame(width: 260).padding(.top, 5)
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 10)
        .modifier(Glass())
        .onAppear { if startOpen { expanded = true } }
        .fixedSize()
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Overlay.desktop ? .topTrailing : left ? .leading : .trailing)
    }
}
extension Card {
    /// The full list, never cut off. Long names wrap.
    var rows: some View {
        VStack(spacing: 4) {
            if r.tree.isEmpty {
                ForEach(Array(r.devices.enumerated()), id: \.offset) { _, d in row(nil, d.0, d.1) }
            } else {
                ForEach(Array(r.tree.enumerated()), id: \.offset) { _, t in
                    row(t.icon, t.name, t.value, screen: t.icon == "display" ? .display : .device)
                        .fontWeight(t.depth == 0 ? .semibold : .regular)
                        .foregroundStyle(t.warn ? Color.orange : .primary)
                        .padding(.leading, CGFloat(min(t.depth, 3)) * 14)
                }
            }
        }.font(.system(size: 11))
    }
    private func row(_ icon: String?, _ name: String, _ value: String, screen: Screen = .device) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let icon { Image(systemName: icon).frame(width: 14) }
            Text(name).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Text(value).monospacedDigit().fixedSize()
        }.contentShape(Rectangle()).onTapGesture { details(screen) }
    }
}

struct SDOutline: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addLines([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY),
                    CGPoint(x: r.minX + r.width * 0.5, y: r.maxY), CGPoint(x: r.minX, y: r.maxY - r.width * 0.5)])
        p.closeSubpath()
        return p
    }
}
/// Small glass indicator on the edge: shows where you can hover. Clicks pass through.
struct Hint: View {
    var hdmi = false, left = true, magsafe = false, sd = false, on = false
    private var fill: AnyShapeStyle { on ? AnyShapeStyle(Color.green) : AnyShapeStyle(.regularMaterial) }
    var body: some View {
        if hdmi {
            // The plug outline upright, its cut corners pointing away from the edge.
            let shape = HDMIShape().rotation(.degrees(left ? -90 : 90))
            shape.size(width: 40, height: 9).offset(x: -15.5, y: 15.5)
                .fill(fill)
                .overlay(shape.size(width: 40, height: 9).offset(x: -15.5, y: 15.5).stroke(.primary.opacity(0.55), lineWidth: 1))
                .frame(width: 9, height: 40)
                .shadow(color: .black.opacity(0.25), radius: 1.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if magsafe { pins }
        else if sd { card }
        else { capsule }
    }
    /// Fatter than the USB-C capsule, with the connector's five contacts as dots.
    var pins: some View {
        Capsule().fill(fill)
            .overlay(VStack(spacing: 3) { ForEach(0..<5, id: \.self) { _ in Circle().fill(.primary.opacity(0.75)).frame(width: 4.5, height: 4.5) } })
            .overlay(Capsule().strokeBorder(.primary.opacity(0.45), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 1.5)
            .frame(width: 11, height: 46)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    /// An SD card seen edge on: one corner cut, six contacts for teeth.
    var card: some View {
        SDOutline().fill(fill)
            .overlay(SDOutline().stroke(.primary.opacity(0.55), lineWidth: 1))
            .overlay(VStack(spacing: 2) { ForEach(0..<6, id: \.self) { _ in Rectangle().fill(.primary.opacity(0.8)).frame(width: 5, height: 3.5) } }
                .offset(x: left ? -1.5 : 1.5, y: -1))
            .frame(width: 11, height: 44)
            .scaleEffect(x: left ? -1 : 1, y: 1)    // the cut corner faces away from the edge
            .shadow(color: .black.opacity(0.25), radius: 1.5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    var capsule: some View {
        Group {
            if #available(macOS 26, *) { Capsule().fill(.white.opacity(0.08)).glassEffect(.regular, in: .capsule) }
            else { Capsule().fill(.ultraThinMaterial) }
        }
        // Outlined in light and dark so it stays visible on any background.
        .overlay(Capsule().strokeBorder(.white.opacity(0.45), lineWidth: 0.5).padding(0.5))
        .overlay(Capsule().strokeBorder(.black.opacity(0.22), lineWidth: 0.5))
        .overlay(Capsule().fill(Color.green.opacity(on ? 1 : 0)))
        .shadow(color: .black.opacity(0.25), radius: 1.5)
        .frame(width: 6, height: 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
/// First click takes effect immediately without bringing the app to the foreground.
final class CardHost: NSHostingView<Card> { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }
struct Glass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) { content.glassEffect(.regular, in: .rect(cornerRadius: 20)) }
        else { content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20)) }
    }
}

@MainActor final class Overlay {
    /// No battery means a desktop: its ports say nothing about screen edges, so cards stack under the menu bar.
    static let desktop: Bool = {
        if CommandLine.arguments.contains("--laptop") { return false }
        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if battery != 0 { IOObjectRelease(battery); return false }
        return true
    }()
    /// Where each open card's window belongs, top card first.
    private func stack() {
        guard Self.desktop, let s = Self.screen() else { return }
        var top = s.visibleFrame.maxY
        for (_, w) in panels.sorted(by: { $0.key < $1.key }) {
            guard let fit = (w.contentView as? NSHostingView<Card>)?.fittingSize else { continue }
            w.setFrame(NSRect(x: s.visibleFrame.maxX - fit.width, y: top - fit.height, width: fit.width, height: fit.height), display: true)
            top -= fit.height - 18      // the cards' own padding overlaps
        }
    }
    private var panels: [Int: NSPanel] = [:]
    private var hintPorts: [PortReport] = []
    private var timers: [Int: Timer] = [:]
    private var hints: [Int: NSPanel] = [:]
    static var hintsOn: Bool {
        get { UserDefaults.standard.object(forKey: "edgeHints") as? Bool ?? true }   // Default: on
        set { UserDefaults.standard.set(newValue, forKey: "edgeHints") }
    }
    /// Hint for each occupied port when its card is not open.
    func syncHints(_ ports: [PortReport]) {
        hintPorts = ports
        var want: Set<Int> = []
        for p in ports where !Self.desktop && Self.hintsOn && p.active {
            guard Self.frame(p) != nil, let s = Self.screen() else { continue }
            want.insert(p.id)
            let r = NSRect(x: Self.left(p) ? s.frame.minX : s.frame.maxX - 14, y: Self.center(p) - 26, width: 14, height: 52)
            let w = hints[p.id] ?? {
                let w = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
                w.level = .statusBar; w.ignoresMouseEvents = true; w.hidesOnDeactivate = false
                w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
                w.contentView = NSHostingView(rootView: Hint(hdmi: p.hdmi, left: Self.left(p), magsafe: p.magsafe, sd: p.sd))
                hints[p.id] = w; return w
            }()
            // The port whose card is open stays marked, highlighted.
            if let host = w.contentView as? NSHostingView<Hint>, host.rootView.on != (panels[p.id] != nil) {
                host.rootView = Hint(hdmi: p.hdmi, left: Self.left(p), magsafe: p.magsafe, sd: p.sd, on: panels[p.id] != nil)
            }
            if w.frame != r { w.setFrame(r, display: true) }
            w.orderFrontRegardless()
        }
        for (n, w) in hints where !want.contains(n) { w.orderOut(nil); hints[n] = nil }
    }
    static func screen() -> NSScreen? {
        // A desktop's cards belong on the screen with the menu bar.
        let fallback = desktop ? NSScreen.screens.first : NSScreen.main
        return NSScreen.screens.first {
            guard let id = $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(id.uint32Value) != 0
        } ?? fallback
    }
    static let size = NSSize(width: 420, height: 440)
    var details: (Int, Screen) -> Void = { _, _ in }
    static func left(_ p: PortReport) -> Bool { !desktop && !p.location.hasPrefix("right") && p.location != "sd" }
    static func frame(_ p: PortReport) -> NSRect? {
        guard let s = screen() else { return nil }
        let l = p.location
        // The ports are at the back of the case, so at the bottom of the screen near the hinge.
        // If the location is unknown, stack by number to avoid overlap.
        // The SD slot is at the front right, so lower than the right USB-C port.
        // HDMI sits behind the right USB-C port.
        // Kept low and close together: 60 pt from one port to the next.
        let dy: CGFloat = l == "right-hdmi" ? 120 : l == "sd" ? 5 : l == "magsafe" ? 140 : l.hasSuffix("back") ? 80 : l.hasSuffix("front") ? 20 : l == "left" || l == "right" ? 60 : 20 + 60 * CGFloat(p.id - 1)
        // The window is taller than the card so a device list fits; keep its centre where it was.
        return NSRect(origin: NSPoint(x: left(p) ? s.frame.minX : s.frame.maxX - size.width, y: s.frame.minY + dy + 50 - size.height / 2), size: size)
    }
    /// Where the card is centred vertically.
    static func center(_ p: PortReport) -> CGFloat { frame(p).map(\.midY) ?? 0 }
    /// Narrow strip along the edge that reveals the display.
    static func edge(_ p: PortReport) -> NSRect? {
        guard !desktop, let f = frame(p) else { return nil }
        // Same height on screen as before the card window grew.
        return NSRect(x: left(p) ? f.minX - 1 : f.maxX - 5, y: center(p) - 28, width: 6, height: 56)
    }
    /// Visible card (excluding the empty part of the window).
    func card(_ p: PortReport) -> NSRect? {
        guard let w = panels[p.id] else { return nil }
        let f = w.frame
        if Self.desktop { return f.insetBy(dx: 12, dy: 12) }
        let fit = (w.contentView as? NSHostingView<Card>)?.fittingSize ?? NSSize(width: 300, height: 108)
        let cw = min(f.width, fit.width), ch = max(80, min(f.height, fit.height))
        return NSRect(x: Self.left(p) ? f.minX - 1 : f.maxX - cw, y: f.midY - ch / 2, width: cw + 1, height: ch)
    }
    /// Laptop: each card sits level with its port, moved up as far as needed to stay on screen and clear of the card below.
    private func spots() -> [Int: NSPoint] {
        guard !Self.desktop, let s = Self.screen() else { return [:] }
        var out: [Int: NSPoint] = [:], top: [Bool: CGFloat] = [:]
        for (n, p) in shownPorts.filter({ panels[$0.key] != nil }).sorted(by: { Self.center($0.value) < Self.center($1.value) }) {
            guard let target = Self.frame(p), let host = panels[n]?.contentView as? CardHost else { continue }
            let h = host.fittingSize.height - 28, side = Self.left(p)       // without the card's own padding
            let bottom = max(target.midY - h / 2, s.frame.minY + 14, top[side] ?? 0)
            top[side] = bottom + h + 8
            out[n] = NSPoint(x: target.minX, y: bottom + h / 2 - Self.size.height / 2)
        }
        return out
    }
    private var shownPorts: [Int: PortReport] = [:]
    func visible(_ n: Int) -> Bool { panels[n] != nil }
    var any: Bool { !panels.isEmpty }
    func hideSoon(_ n: Int, _ t: Double) {
        timers[n]?.invalidate()
        timers[n] = Timer.scheduledTimer(withTimeInterval: t, repeats: false) { _ in MainActor.assumeIsolated { self.hide(n) } }
    }
    func show(_ p: PortReport, settled: Bool, seconds: Double = 4, interactive: Bool = false) {
        guard let target = Self.frame(p) else { return }
        // Opening a card closes the others.
        if interactive { for n in Array(panels.keys) where n != p.id { hide(n) } }
        let left = Self.left(p), size = Self.size
        let host = CardHost(rootView: card(for: p, settled: settled, left: left, interactive: interactive))
        let fresh = panels[p.id] == nil
        let w = panels[p.id] ?? {
            let w = NSPanel(contentRect: NSRect(origin: target.origin, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
            w.level = .statusBar; w.ignoresMouseEvents = true; w.hidesOnDeactivate = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panels[p.id] = w; return w
        }()
        // Clickable only while hovered (eject); otherwise clicks pass through.
        w.ignoresMouseEvents = !interactive
        w.contentView = host
        shownAs[p.id] = (settled, interactive)
        shownPorts[p.id] = p
        let spots = spots(), end = spots[p.id] ?? target.origin
        for (n, o) in spots where n != p.id { panels[n]?.animator().setFrame(NSRect(origin: o, size: size), display: true) }
        if fresh {
            w.setFrame(NSRect(origin: NSPoint(x: end.x + (left ? -24 : 24), y: end.y), size: size), display: true)
            w.alphaValue = 0
        }
        w.orderFrontRegardless()
        if Self.desktop { stack() }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.3; c.timingFunction = CAMediaTimingFunction(name: .easeOut)
            w.animator().alphaValue = 1
            if !Self.desktop { w.animator().setFrame(NSRect(origin: end, size: size), display: true) }
        }
        syncHints(hintPorts)
        timers[p.id]?.invalidate()
        let n = p.id
        timers[n] = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in
            MainActor.assumeIsolated { self.hide(n) }
        }
    }
    /// An opened list makes the card taller: keep it on screen.
    private func refit() {
        DispatchQueue.main.async { MainActor.assumeIsolated {
            if Self.desktop { self.stack(); return }
            for (n, o) in self.spots() { self.panels[n]?.setFrame(NSRect(origin: o, size: Self.size), display: true) }
        } }
    }
    private var shownAs: [Int: (Bool, Bool)] = [:]
    private func card(for p: PortReport, settled: Bool, left: Bool, interactive: Bool) -> Card {
        Card(r: p, settled: settled, left: left, interactive: interactive, details: { [weak self] s in self?.details(p.id, s) }, resized: { [weak self] in self?.refit() })
    }
    /// New figures for cards that are already open; timers and eject state stay.
    func rerender(_ ports: [PortReport]) {
        for p in ports where p.active {
            guard let host = panels[p.id]?.contentView as? CardHost, let a = shownAs[p.id] else { continue }
            host.rootView = card(for: p, settled: a.0, left: Self.left(p), interactive: a.1)
        }
        stack()
    }
    func hide(_ n: Int) {
        timers[n]?.invalidate()
        guard let w = panels.removeValue(forKey: n) else { return }
        stack()
        syncHints(hintPorts)
        NSAnimationContext.runAnimationGroup({ c in c.duration = 0.35; w.animator().alphaValue = 0 },
                                             completionHandler: { MainActor.assumeIsolated { w.orderOut(nil) } })
    }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    var item: NSStatusItem!
    let overlay = Overlay()
    var ports: [PortReport] = []
    var connectedAt: [Int: Date] = [:]
    var shown: [Int: String] = [:]
    var pending = false
    var notify: IONotificationPortRef?
    var iters: [io_iterator_t] = []
    var interests: [UInt64: io_object_t] = [:]
    let sampleData = CommandLine.arguments.contains("--demo-data")
    lazy var store = Store(persist: !sampleData)
    let engine = Engine()
    let route = Route()
    let popover = NSPopover()
    var window: NSWindow?
    var ticks = 0
    var reading = false
    var again = false           // an event arrived while a read was running
    var booted = false          // the first read is the baseline: nothing pops up for what was already plugged in
    var lastRead = Date.distantPast
    var next: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self; item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        popover.behavior = .transient
        let host = NSHostingController(rootView: PanelView(store: store, open: { [weak self] s, p in self?.openDetail(s, p) }))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        overlay.details = { [weak self] n, screen in self?.openDetail(screen, n) }
        icon()
        listen()
        // Tracks only the mouse position; does not intercept events.
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouse(NSEvent.mouseLocation) }
        }
        // The monitor above only hears other apps. While BadNoodle is in front (its window or panel is open), look at the pointer instead.
        for (name, front) in [(NSApplication.didBecomeActiveNotification, true), (NSApplication.didResignActiveNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.follow(front) }
            }
        }
        // Reads happen on events; this first one is the baseline.
        read()
        if !CommandLine.arguments.contains(where: { $0.hasPrefix("--demo") }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated { Update.askOnce(); Update.schedule() } }
        }
    }

    // MARK: Reading
    var onScreen: Bool { popover.isShown || window?.isVisible == true || !held.isEmpty || overlay.any }

    /// The only place hardware is read. Calls while a read is running are folded into one more read.
    func read() {
        if reading { again = true; return }
        next?.invalidate(); next = nil
        lastRead = Date()
        if sampleData { ticks += 1; apply(Sample.reports(tick: ticks)); schedule(); return }
        // Power, port-health and liquid sampling only while someone is looking or a cable is settling.
        if onScreen || !connectedAt.isEmpty { engine.start() } else { engine.stop() }
        reading = true
        Task {
            await engine.refresh()
            apply(engine.reports())
            reading = false
            if again { again = false; soon() } else { schedule() }
        }
    }

    /// Seconds between reads while nothing is open and a known or saved cable is in. 0 = only on events.
    static let intervals = [5, 10, 30, 60, 0]
    static var interval: Int {
        get { UserDefaults.standard.object(forKey: "refreshSeconds") as? Int ?? 10 }
        set { UserDefaults.standard.set(newValue, forKey: "refreshSeconds") }
    }
    /// 1 s while visible or settling, the chosen interval while a known or saved cable is plugged in, otherwise only events.
    func schedule() {
        next?.invalidate(); next = nil
        let followed = ports.contains { p in p.active && (p.cableKnown || p.cable.map(store.isSaved) == true) }
        let wait: Double
        if sampleData || onScreen || !connectedAt.isEmpty || store.busy() { wait = 1 }
        else if followed && Delegate.interval > 0 { wait = Double(Delegate.interval) }
        else { engine.stop(); return }
        let t = Timer(timeInterval: wait, repeats: false) { _ in MainActor.assumeIsolated { self.read() } }
        t.tolerance = wait * 0.2; RunLoop.main.add(t, forMode: .common)
        next = t
    }

    func apply(_ read: [PortReport]) {
        let now = store.update(read, counters: sampleData ? [:] : Traffic.read())
        // For 8 s after plugging in, the card follows along; later changes only show in cards already open.
        var visible = now
        // A port that is gone altogether (HDMI can vanish when unplugged) takes its card with it.
        for gone in ports where !now.contains(where: { $0.id == gone.id }) {
            connectedAt[gone.id] = nil; shown[gone.id] = nil; held.remove(gone.id); overlay.hide(gone.id)
        }
        for (i, p) in now.enumerated() {
            let old = ports.first { $0.id == p.id }
            if !p.active {
                if connectedAt.removeValue(forKey: p.id) != nil || old?.active == true { overlay.hide(p.id); shown[p.id] = nil; held.remove(p.id) }
                continue
            }
            if booted, old?.active != true || old?.uuid != p.uuid { connectedAt[p.id] = Date(); shown[p.id] = nil }
            guard let t = connectedAt[p.id] else { continue }
            let age = Date().timeIntervalSince(t)
            let settled = age > 3
            // Type-C is briefly selected first (5 V, 15 W); USB-PD follows after ~0.5 s. Don't show it until then;
            // pure 5 V chargers still appear after the settling period.
            if !settled, p.slowCharger, p.gbps == nil, p.display == nil { visible[i] = p.detecting() }
            // macOS reads the cable chip about 5 to 6 s after plugging in; until then say so, not "none".
            if age < 6, visible[i].chipNote != nil { visible[i].chipNote = ChipNote(icon: "hourglass", text: L("Kabelchip wird gelesen …", "Reading cable chip…"), reading: true) }
            let v = visible[i]
            let key = "\(v.headline)|\(v.subtitle)|\(v.health)|\(v.contractW ?? 0)|\(settled || v.health != .idle)|\(v.chipNote?.reading == true)|\(v.facts?.warnings.count ?? 0)|\(v.flaps)"
            if shown[p.id] != key, !held.contains(p.id) { shown[p.id] = key; overlay.show(v, settled: settled) }
            if age > 8 { connectedAt[p.id] = nil }
        }
        ports = now
        icon(); overlay.rerender(visible); overlay.syncHints(ports)
        if !booted {
            booted = true
            let args = CommandLine.arguments
            if args.contains("--demo-hover") { for p in ports where p.active { overlay.show(p, settled: true, seconds: 8, interactive: true) } }
            else if args.contains("--demo") {
                if sampleData { for (i, p) in ports.filter(\.active).enumerated() { overlay.show(p, settled: true, seconds: 60, interactive: i == 1) } }
                else { showAll() }
            }
        }
    }

    @objc func clicked() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true { showMenu(); return }
        guard let b = item.button else { return }
        if popover.isShown { popover.performClose(nil) }
        else { popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY); NSApp.activate(ignoringOtherApps: true); read() }
    }
    func showMenu() {
        popover.performClose(nil)
        let m = NSMenu(); m.delegate = self
        item.menu = m; item.button?.performClick(nil); item.menu = nil
    }
    func openDetail(_ screen: Screen, _ port: Int?) {
        popover.performClose(nil)
        route.screen = screen; if let port { route.port = port; route.saved = nil }
        if window == nil {
            let host = NSHostingController(rootView: DetailView(store: store, route: route))
            host.sizingOptions = []     // the height is set by fit(height:), not by SwiftUI
            let w = NSWindow(contentViewController: host)
            w.title = "BadNoodle"; w.styleMask = [.titled, .closable, .miniaturizable]
            w.setContentSize(NSSize(width: 380, height: 600)); w.isReleasedWhenClosed = false; w.center()
            window = w
            route.fit = { [weak self] h in DispatchQueue.main.async { MainActor.assumeIsolated { self?.fit(height: h) } } }
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        read()
    }
    static let tallest: CGFloat = 600
    /// The window follows its content up to the tallest size, then the content scrolls. The title bar stays put.
    func fit(height: CGFloat) {
        guard let w = window else { return }
        let h = min(Self.tallest, ceil(height)), old = w.frame
        guard abs(w.contentRect(forFrameRect: old).height - h) > 0.5 else { return }
        var f = w.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 380, height: h))
        f.origin = NSPoint(x: old.minX, y: old.maxY - f.height)
        w.setFrame(f, display: true, animate: false)
    }
    /// Everything that can change what a port shows asks for one read.
    func listen() {
        notify = IONotificationPortCreate(kIOMainPortDefault)
        CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(notify!).takeUnretainedValue(), .commonModes)
        let me = Unmanaged.passUnretained(self).toOpaque()
        let appeared: IOServiceMatchingCallback = { ctx, it in
            while case let e = IOIteratorNext(it), e != 0 { IOObjectRelease(e) }
            MainActor.assumeIsolated { Unmanaged<Delegate>.fromOpaque(ctx!).takeUnretainedValue().soon() }
        }
        for c in ["IOUSBHostDevice", "IOMedia", "IOPortTransportComponentCCUSBPDSOPp", "IOPortTransportState", "IOPortFeaturePowerSource"] {
            for k in [kIOFirstMatchNotification, kIOTerminatedNotification] {
                var it: io_iterator_t = 0
                guard IOServiceAddMatchingNotification(notify, k, IOServiceMatching(c), appeared, me, &it) == KERN_SUCCESS else { continue }
                while case let e = IOIteratorNext(it), e != 0 { IOObjectRelease(e) }
                iters.append(it)
            }
        }
        // Plugging in only changes properties on the port itself, which matching does not report.
        let port: IOServiceMatchingCallback = { ctx, it in
            MainActor.assumeIsolated {
                let d = Unmanaged<Delegate>.fromOpaque(ctx!).takeUnretainedValue()
                while case let e = IOIteratorNext(it), e != 0 { d.watch(e); IOObjectRelease(e) }
                d.soon()
            }
        }
        // IOPort covers current port classes; the Apple* names cover controllers that don't inherit from it.
        for c in ["IOPort", "AppleHPMInterfaceType10", "AppleHPMInterfaceType11", "AppleHPMInterfaceType12", "AppleHPMInterfaceType18",
                  "AppleTCControllerType10", "AppleTCControllerType11", "IOPortTransportStateDisplayPort"] {
            var it: io_iterator_t = 0
            guard IOServiceAddMatchingNotification(notify, kIOFirstMatchNotification, IOServiceMatching(c), port, me, &it) == KERN_SUCCESS else { continue }
            port(me, it)
            iters.append(it)
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.soon() }
        }
        let ws = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didWakeNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if n == NSWorkspace.didWakeNotification { self?.store.woke() }; self?.soon() }
            }
        }
    }
    func watch(_ service: io_service_t) {
        var id: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS, interests[id] == nil else { return }
        let changed: IOServiceInterestCallback = { ctx, _, _, _ in
            MainActor.assumeIsolated { Unmanaged<Delegate>.fromOpaque(ctx!).takeUnretainedValue().soon() }
        }
        var n: io_object_t = 0
        if IOServiceAddInterestNotification(notify, service, kIOGeneralInterest, changed, Unmanaged.passUnretained(self).toOpaque(), &n) == KERN_SUCCESS {
            interests[id] = n
        }
    }
    /// Events come in bursts: wait a moment, and never read more than twice a second because of them.
    func soon() {
        if pending { return }; pending = true
        let wait = max(0.1, 0.5 - Date().timeIntervalSince(lastRead))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { MainActor.assumeIsolated { self.pending = false; self.read() } }
    }
    func icon() {
        let slow = ports.contains { $0.active && $0.health == .warn && !$0.volumes.isEmpty }
        let img = MenuIcon.current.image(slow: slow)
        img.accessibilityDescription = slow ? L("BadNoodle: langsame Verbindung", "BadNoodle: slow connection") : "BadNoodle"
        item.button?.image = img
    }
    private var frontPoll: Timer?
    private func follow(_ front: Bool) {
        frontPoll?.invalidate(); frontPoll = nil
        guard front else { return }
        let t = Timer(timeInterval: 0.15, repeats: true) { _ in MainActor.assumeIsolated { self.mouse(NSEvent.mouseLocation) } }
        t.tolerance = 0.05; RunLoop.main.add(t, forMode: .common)
        frontPoll = t
    }
    var dwell: (port: Int, timer: Timer)?
    var held: Set<Int> = []
    var poll: Timer?
    func mouse(_ m: NSPoint) {
        var over: Int?
        // A large card can cover its neighbour: whichever is already held keeps the pointer.
        let holder = ports.first { held.contains($0.id) && overlay.card($0)?.contains(m) == true }?.id
        for p in ports where p.active {
            let n = p.id
            if overlay.visible(n), holder == nil || holder == n, overlay.card(p)?.contains(m) == true {
                if !held.contains(n) { held = [n]; overlay.show(p, settled: true, seconds: 600, interactive: true) } else { overlay.hideSoon(n, 600) }
            } else if held.remove(n) != nil, overlay.visible(n) { overlay.hideSoon(n, 0.4) }
            if !overlay.visible(n), Overlay.edge(p)?.contains(m) == true { over = n }
        }
        overlay.syncHints(ports)
        if held.isEmpty { poll?.invalidate(); poll = nil }
        else if poll == nil {
            poll = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { _ in
                MainActor.assumeIsolated { self.mouse(NSEvent.mouseLocation) }
            }
        }
        if over == dwell?.port { return }
        dwell?.timer.invalidate(); dwell = nil
        guard let n = over else { return }
        // Wait briefly so simply passing by doesn't trigger anything.
        dwell = (n, Timer.scheduledTimer(withTimeInterval: 0.2, repeats: false) { _ in
            MainActor.assumeIsolated {
                self.dwell = nil
                guard let p = self.ports.first(where: { $0.id == n && $0.active }),
                      Overlay.edge(p)?.contains(NSEvent.mouseLocation) == true else { return }
                // Show what is known at once; the read that follows fills in live figures.
                self.held = [n]
                self.overlay.show(p, settled: true, seconds: 600, interactive: true)
                self.read()
                self.mouse(NSEvent.mouseLocation)
            }
        })
    }
    @objc func showAll() { for p in ports where p.active { overlay.show(p, settled: true, seconds: 8) }; read() }
    @objc func settings() { openDetail(.settings, nil) }
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }
    /// Text for bug reports: same as --dump, plus app, macOS and Mac model. No serials, no file names beyond volume names.
    static func diagnostics(_ ports: [PortReport]) -> String {
        var size = 0; sysctlbyname("hw.model", nil, &size, nil, 0)
        var m = [CChar](repeating: 0, count: max(size, 1)); sysctlbyname("hw.model", &m, &size, nil, 0)
        let model = String(decoding: m.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let screens = NSScreen.screens.map { "\(Int($0.frame.width))x\(Int($0.frame.height))" }.joined(separator: ", ")
        var out = "BadNoodle \(Delegate.version) · macOS \(ProcessInfo.processInfo.operatingSystemVersionString) · \(model) · screens \(screens)\n"
        for p in ports {
            let at: String = Overlay.edge(p).map { "\(Int($0.midX)),\(Int($0.midY))" } ?? "-"
            let cable: String = p.cable?.rating ?? "no chip"
            let charge: String = p.contractW.map { "\($0) W contract" } ?? "no charge"
            let transports: String = p.technical.first { $0.0 == "Transports" }?.1 ?? ""
            let verdicts: String = [p.dataVerdict, p.powerVerdict, p.display?.verdict].compactMap { $0?.title }.joined(separator: " / ")
            let parts: [String] = [p.place, "#\(p.id)", at, p.active ? "active" : "empty", p.headline, "|", p.subtitle, "|", verdicts, "|", cable, "|", charge, "|", transports]
            out += parts.joined(separator: " ") + "\n"
            for d in p.devices { out += "    \(d.0) \(d.1)\n" }
            if let d = p.display { out += "    screen \(d.name) · \(d.resolution) \(d.refresh) · top \(d.top.isEmpty ? "?" : d.top)\n" }
        }
        return out
    }
    @objc func copyDiagnostics() {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(Self.diagnostics(ports), forType: .string)
        let a = NSAlert(); a.messageText = L("Diagnose kopiert", "Diagnostics copied")
        a.informativeText = L("Füge sie in deinen Fehlerbericht ein. Sie enthält die Ports, Gerätenamen und dein Mac-Modell, keine Seriennummern.", "Paste it into your bug report. It contains the ports, device names and your Mac model, no serial numbers.")
        NSApp.activate(ignoringOtherApps: true); a.runModal()
    }
    @objc func about() {
        let a = NSAlert(); a.messageText = "BadNoodle \(Delegate.version)"
        a.informativeText = "Based on CablePeek (© 2026 diegobruegger-prog) and the WhatCable engine (© 2026 Darryl Morley), both MIT licensed. Menu bar icons include shapes from Tabler Icons (MIT), Material Design Icons and Material Symbols (Apache 2.0). Not affiliated with any of these, or with Apple."
        NSApp.activate(ignoringOtherApps: true); a.runModal()
    }
    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        read()
        for p in ports {
            let i = NSMenuItem(title: "\(p.place): \(p.active ? p.headline : L("frei", "empty"))", action: nil, keyEquivalent: "")
            if p.active {
                let sub = NSMenu()
                for d in p.devices { sub.addItem(withTitle: "\(d.0): \(d.1)", action: nil, keyEquivalent: "") }
                if let w = p.contractW {
                    let most = p.offers.map(\.watts).max() ?? w
                    sub.addItem(withTitle: L("Laden", "Charging") + ": \(w) W" + (most > w ? L(", Netzteil bis \(most) W", ", charger up to \(most) W") : ""), action: nil, keyEquivalent: "")
                }
                if p.hdmi { sub.addItem(withTitle: L("HDMI-Kabel nicht lesbar", "HDMI cable can't be read"), action: nil, keyEquivalent: "") }
                else if !p.sd && !p.magsafe { sub.addItem(withTitle: p.cable.map { L("Kabelchip", "Cable chip") + ": \($0.rating)" } ?? L("Kein Kabelchip gefunden", "No cable chip found"), action: nil, keyEquivalent: "") }
                sub.addItem(withTitle: p.subtitle, action: nil, keyEquivalent: "")
                i.submenu = sub
            }
            m.addItem(i)
        }
        m.addItem(.separator())
        m.addItem(withTitle: L("Anzeigen", "Show now"), action: #selector(showAll), keyEquivalent: "").target = self
        m.addItem(withTitle: L("Einstellungen …", "Settings…"), action: #selector(settings), keyEquivalent: ",").target = self
        m.addItem(withTitle: L("Beenden", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }
}

@main struct Main {
    @MainActor static func main() {
        let dump = CommandLine.arguments.contains("--dump")
        if dump {
            Task { @MainActor in
                // The samplers need a moment before live power shows up.
                let engine = Engine(); engine.start()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                await engine.refresh()
                let ports = engine.reports()
                print(Delegate.diagnostics(ports), terminator: "")
                exit(0)
            }
            RunLoop.main.run()
        }
        if let i = CommandLine.arguments.firstIndex(of: "--snapshots"), CommandLine.arguments.count > i + 1 {
            _ = NSApplication.shared
            Snapshots.write(to: CommandLine.arguments[i + 1])
            return
        }
        let d = Delegate(); NSApplication.shared.delegate = d
        NSApplication.shared.setActivationPolicy(.accessory)
        withExtendedLifetime(d) { NSApplication.shared.run() }
    }
}
