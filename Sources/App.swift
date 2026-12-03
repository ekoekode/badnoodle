import SwiftUI
import AppKit
import IOKit
import ServiceManagement

struct Card: View {
    let r: PortReport; let settled: Bool; let left: Bool
    var interactive = false
    var details: () -> Void = {}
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
            if settled || r.health != .idle {
                Text(line ?? r.subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                if liveIn != nil, let w = r.contractW {
                    Label("\(w) W charger", systemImage: "arrow.down").font(.system(size: 11, weight: .semibold)).labelStyle(.titleAndIcon)
                } else { PowerLine(r: r) }
            }
            if let n = r.chipNote, n.reading {
                Label(n.text, systemImage: n.icon).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if r.facts?.warnings.isEmpty == false { WarningChip(text: L("Auffälliger Kabelchip", "Odd cable chip")) }
            if interactive {
                VStack(alignment: .leading, spacing: 8) {
                    if links.count > 1 { Chain(links: links) }
                    if r.hdmi, let d = r.display {
                        HStack {
                            Label(d.resolution, systemImage: "arrow.up.left.and.arrow.down.right")
                            Spacer(minLength: 4); Label(d.refresh, systemImage: "arrow.clockwise")
                            Spacer(minLength: 4); Label(d.color, systemImage: "paintpalette")
                        }.font(.system(size: 11)).monospacedDigit()
                    }
                    // Thunderbolt: an indented tree of the dock and what hangs off it.
                    if !r.tree.isEmpty {
                        VStack(spacing: 3) {
                            ForEach(Array(r.tree.prefix(7).enumerated()), id: \.offset) { _, t in
                                HStack(spacing: 6) {
                                    Image(systemName: t.icon).frame(width: 14)
                                    Text(t.name).lineLimit(1)
                                    Spacer(minLength: 8)
                                    Text(t.value).monospacedDigit()
                                }
                                .fontWeight(t.depth == 0 ? .semibold : .regular)
                                .foregroundStyle(t.warn ? Color.orange : .primary)
                                .padding(.leading, CGFloat(min(t.depth, 3)) * 14)
                            }
                            if r.tree.count > 7 { Text(L("und \(r.tree.count - 7) weitere", "and \(r.tree.count - 7) more")).foregroundStyle(.secondary) }
                        }.font(.system(size: 11))
                    } else if r.devices.count > 1 {
                        // Several devices behind a hub: each one with its own speed.
                        VStack(spacing: 1) {
                            ForEach(Array(r.devices.prefix(6).enumerated()), id: \.offset) { _, d in
                                HStack { Text(d.0).lineLimit(1); Spacer(minLength: 8); Text(d.1).monospacedDigit() }
                            }
                            if r.devices.count > 6 { Text(L("und \(r.devices.count - 6) weitere", "and \(r.devices.count - 6) more")) }
                        }.font(.system(size: 11)).foregroundStyle(.secondary)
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
                        Button(action: details) { Label("Details", systemImage: "chevron.right") }
                    }.controlSize(.small)
                }
                .frame(width: 260).padding(.top, 5)
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 10)
        .modifier(Glass())
        .fixedSize()
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Overlay.desktop ? .topTrailing : left ? .leading : .trailing)
    }
}
/// Small glass indicator on the edge: shows where you can hover. Clicks pass through.
struct Hint: View {
    var hdmi = false, left = true, magsafe = false
    var body: some View {
        if hdmi {
            // The plug outline upright, its cut corners pointing away from the edge.
            let shape = HDMIShape().rotation(.degrees(left ? -90 : 90))
            shape.size(width: 40, height: 9).offset(x: -15.5, y: 15.5)
                .fill(.regularMaterial)
                .overlay(shape.size(width: 40, height: 9).offset(x: -15.5, y: 15.5).stroke(.primary.opacity(0.55), lineWidth: 1))
                .frame(width: 9, height: 40)
                .shadow(color: .black.opacity(0.25), radius: 1.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if magsafe { pins }
        else { capsule }
    }
    /// Fatter than the USB-C capsule, with the connector's five contacts as dots.
    var pins: some View {
        Capsule().fill(.regularMaterial)
            .overlay(VStack(spacing: 3) { ForEach(0..<5, id: \.self) { _ in Circle().fill(.primary.opacity(0.75)).frame(width: 4.5, height: 4.5) } })
            .overlay(Capsule().strokeBorder(.primary.opacity(0.45), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 1.5)
            .frame(width: 11, height: 46)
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
    private var timers: [Int: Timer] = [:]
    private var hints: [Int: NSPanel] = [:]
    static var hintsOn: Bool {
        get { UserDefaults.standard.object(forKey: "edgeHints") as? Bool ?? true }   // Default: on
        set { UserDefaults.standard.set(newValue, forKey: "edgeHints") }
    }
    /// Hint for each occupied port when its card is not open.
    func syncHints(_ ports: [PortReport]) {
        var want: Set<Int> = []
        for p in ports where !Self.desktop && Self.hintsOn && p.active && panels[p.id] == nil {
            guard Self.frame(p) != nil, let s = Self.screen() else { continue }
            want.insert(p.id)
            let r = NSRect(x: Self.left(p) ? s.frame.minX : s.frame.maxX - 14, y: Self.center(p) - 26, width: 14, height: 52)
            let w = hints[p.id] ?? {
                let w = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
                w.level = .statusBar; w.ignoresMouseEvents = true; w.hidesOnDeactivate = false
                w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
                w.contentView = NSHostingView(rootView: Hint(hdmi: p.hdmi, left: Self.left(p), magsafe: p.magsafe))
                hints[p.id] = w; return w
            }()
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
    var details: (Int) -> Void = { _ in }
    static func left(_ p: PortReport) -> Bool { !desktop && !p.location.hasPrefix("right") && p.location != "sd" }
    static func frame(_ p: PortReport) -> NSRect? {
        guard let s = screen() else { return nil }
        let l = p.location
        // The ports are at the back of the case, so at the bottom of the screen near the hinge.
        // If the location is unknown, stack by number to avoid overlap.
        // The SD slot is at the front right, so lower than the right USB-C port.
        // HDMI sits behind the right USB-C port.
        let dy: CGFloat = l == "right-hdmi" ? 190 : l == "sd" ? 20 : l == "magsafe" ? 230 : l.hasSuffix("back") ? 150 : l.hasSuffix("front") ? 70 : l == "left" || l == "right" ? 110 : 70 + 80 * CGFloat(p.id - 1)
        // The window is taller than the card so a device list fits; keep its centre where it was.
        return NSRect(origin: NSPoint(x: left(p) ? s.frame.minX : s.frame.maxX - size.width, y: s.frame.minY + dy + 50 - size.height / 2), size: size)
    }
    /// Where the card is centred vertically.
    static func center(_ p: PortReport) -> CGFloat { frame(p).map(\.midY) ?? 0 }
    /// Narrow strip along the edge that reveals the display.
    static func edge(_ p: PortReport) -> NSRect? {
        guard !desktop, let f = frame(p) else { return nil }
        // Same height on screen as before the card window grew.
        return NSRect(x: left(p) ? f.minX - 1 : f.maxX - 5, y: center(p) - 35, width: 6, height: 70)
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
    func visible(_ n: Int) -> Bool { panels[n] != nil }
    var any: Bool { !panels.isEmpty }
    func hideSoon(_ n: Int, _ t: Double) {
        timers[n]?.invalidate()
        timers[n] = Timer.scheduledTimer(withTimeInterval: t, repeats: false) { _ in MainActor.assumeIsolated { self.hide(n) } }
    }
    func show(_ p: PortReport, settled: Bool, seconds: Double = 4, interactive: Bool = false) {
        guard let target = Self.frame(p) else { return }
        let left = Self.left(p), size = Self.size
        var end = target.origin
        let host = CardHost(rootView: card(for: p, settled: settled, left: left, interactive: interactive))
        // A tall card at a low port is moved up so its bottom stays on screen.
        if let s = Self.screen() { end.y += max(0, s.frame.minY - (target.midY - host.fittingSize.height / 2)) }
        let fresh = panels[p.id] == nil
        let w = panels[p.id] ?? {
            let w = NSPanel(contentRect: NSRect(origin: end, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
            w.level = .statusBar; w.ignoresMouseEvents = true; w.hidesOnDeactivate = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panels[p.id] = w; return w
        }()
        // Clickable only while hovered (eject); otherwise clicks pass through.
        w.ignoresMouseEvents = !interactive
        w.contentView = host
        shownAs[p.id] = (settled, interactive)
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
        timers[p.id]?.invalidate()
        let n = p.id
        timers[n] = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in
            MainActor.assumeIsolated { self.hide(n) }
        }
    }
    private var shownAs: [Int: (Bool, Bool)] = [:]
    private func card(for p: PortReport, settled: Bool, left: Bool, interactive: Bool) -> Card {
        Card(r: p, settled: settled, left: left, interactive: interactive, details: { [weak self] in self?.details(p.id) })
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
        let host = NSHostingController(rootView: PanelView(store: store, open: { [weak self] s, p in self?.openDetail(s, p) }, menu: { [weak self] in self?.showMenu() }))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        overlay.details = { [weak self] n in self?.openDetail(self?.ports.first { $0.id == n }?.hdmi == true ? .display : .link, n) }
        icon()
        listen()
        // Tracks only the mouse position; does not intercept events.
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouse(NSEvent.mouseLocation) }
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
    @objc func setInterval(_ item: NSMenuItem) { Delegate.interval = item.tag; schedule() }

    /// 1 s while visible or settling, the chosen interval while a known or saved cable is plugged in, otherwise only events.
    func schedule() {
        next?.invalidate(); next = nil
        let followed = ports.contains { p in p.active && (p.cableKnown || p.cable.map(store.isSaved) == true) }
        let wait: Double
        if sampleData || onScreen || !connectedAt.isEmpty { wait = 1 }
        else if followed && Delegate.interval > 0 { wait = Double(Delegate.interval) }
        else { engine.stop(); return }
        let t = Timer(timeInterval: wait, repeats: false) { _ in MainActor.assumeIsolated { self.read() } }
        t.tolerance = wait * 0.2; RunLoop.main.add(t, forMode: .common)
        next = t
    }

    func apply(_ now: [PortReport]) {
        store.update(now)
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
            let key = "\(v.headline)|\(v.subtitle)|\(v.health)|\(v.contractW ?? 0)|\(settled || v.health != .idle)|\(v.chipNote?.reading == true)|\(v.facts?.warnings.count ?? 0)"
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
        route.screen = screen; if let port { route.port = port }
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: DetailView(store: store, route: route)))
            w.title = "BadNoodle"; w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.setContentSize(NSSize(width: 380, height: 600)); w.isReleasedWhenClosed = false; w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        read()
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
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.soon() } }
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
        // Custom icon: USB-C port. Slow = small dot, not a warning triangle.
        let img = NSImage(size: NSSize(width: 24, height: 16), flipped: false) { _ in
            NSColor.black.set()
            let port = NSBezierPath(roundedRect: NSRect(x: 1, y: 4, width: 17, height: 8), xRadius: 4, yRadius: 4)
            port.lineWidth = 1.5; port.stroke()
            NSBezierPath(roundedRect: NSRect(x: 5, y: 7.1, width: 9, height: 1.8), xRadius: 0.9, yRadius: 0.9).fill()
            if slow { NSBezierPath(ovalIn: NSRect(x: 19, y: 10.5, width: 4.5, height: 4.5)).fill() }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = slow ? L("BadNoodle: langsame Verbindung", "BadNoodle: slow connection") : "BadNoodle"
        item.button?.image = img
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
                if !held.contains(n) { held.insert(n); overlay.show(p, settled: true, seconds: 600, interactive: true) } else { overlay.hideSoon(n, 600) }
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
                self.held.insert(n)
                self.overlay.show(p, settled: true, seconds: 600, interactive: true)
                self.read()
                self.mouse(NSEvent.mouseLocation)
            }
        })
    }
    @objc func showAll() { for p in ports where p.active { overlay.show(p, settled: true, seconds: 8) }; read() }
    @objc func edgeHints() { Overlay.hintsOn.toggle(); overlay.syncHints(ports) }
    @objc func login() {
        do { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() } }
        catch { NSAlert(error: error).runModal() }
    }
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
    @objc func toggleUpdates() { Update.enabled.toggle(); Update.schedule() }
    @objc func checkNow() { Update.check(manual: true) }
    @objc func about() {
        let a = NSAlert(); a.messageText = "BadNoodle \(Delegate.version)"
        a.informativeText = "Based on CablePeek (© 2026 diegobruegger-prog) and the WhatCable engine (© 2026 Darryl Morley), both MIT licensed. Not affiliated with either, or with Apple."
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
        let l = m.addItem(withTitle: L("Beim Anmelden starten", "Launch at login"), action: #selector(login), keyEquivalent: ""); l.target = self
        l.state = SMAppService.mainApp.status == .enabled ? .on : .off
        if !Overlay.desktop {
        let h = m.addItem(withTitle: L("Markierung am Rand zeigen", "Show edge markers"), action: #selector(edgeHints), keyEquivalent: ""); h.target = self
        h.state = Overlay.hintsOn ? .on : .off
        }
        let every = m.addItem(withTitle: L("Kabelwerte aktualisieren (geschlossen)", "Refresh cable stats when closed"), action: nil, keyEquivalent: "")
        let choices = NSMenu()
        for s in Delegate.intervals {
            let c = choices.addItem(withTitle: s == 0 ? L("Nur bei Änderungen", "Only on changes") : L("Alle \(s) Sekunden", "Every \(s) seconds"), action: #selector(setInterval(_:)), keyEquivalent: "")
            c.target = self; c.tag = s; c.state = s == Delegate.interval ? .on : .off
        }
        every.submenu = choices
        let u = m.addItem(withTitle: L("Täglich nach Updates suchen", "Check for updates daily"), action: #selector(toggleUpdates), keyEquivalent: ""); u.target = self
        u.state = Update.enabled ? .on : .off
        m.addItem(withTitle: L("Jetzt nach Updates suchen …", "Check for updates now…"), action: #selector(checkNow), keyEquivalent: "").target = self
        m.addItem(withTitle: L("Diagnose kopieren", "Copy diagnostics"), action: #selector(copyDiagnostics), keyEquivalent: "").target = self
        m.addItem(withTitle: "About and credits", action: #selector(about), keyEquivalent: "").target = self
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
