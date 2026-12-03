import Foundation
import WhatCableCore
import WhatCableDarwinBackend

/// The one reader. Ports, devices, verdicts and power come from the WhatCable engine;
/// SystemExtras adds port position, drive names and the SD slot.
@MainActor final class Engine {
    private let provider = DarwinSnapshotProvider()
    private let power = PowerService()
    private let diagnostics = PortDiagnosticsWatcher()
    private let liquid = LiquidDetectionWatcher()
    private var running = false
    private(set) var snapshot: CableSnapshot?

    func start() {
        guard !running else { return }
        running = true
        power.start(); diagnostics.start(); liquid.start()
    }
    /// Sampling stops when nothing is on screen.
    func stop() {
        guard running else { return }
        running = false
        power.stop(); diagnostics.stop(); liquid.stop()
    }
    func refresh() async {
        // A failed read keeps the previous picture.
        guard let s = try? await provider.liveSurfaceSnapshot() else { return }
        snapshot = s
        power.updatePorts(s.ports)
    }

    func reports() -> [PortReport] {
        guard let s = snapshot else { return [] }
        return Engine.build(s, SystemExtras.read(), power: power.latestSnapshot,
                            health: diagnostics.latestSnapshot?.healthCounters ?? [:], liquid: liquid.statuses)
    }

    static let magsafeBase = 100, sdBase = 200, hdmiBase = 300

    /// Pure: everything it knows is passed in, so `--selftest` can feed it made-up hardware.
    static func build(_ s: CableSnapshot, _ extras: SystemExtras, power: PowerMonitorSnapshot? = nil,
                      health: [String: PortHealthCounters] = [:], liquid: [LiquidDetectionWatcher.LiquidDetectionUpdate] = []) -> [PortReport] {
        var out = s.ports.map { report($0, s, extras, power, health, liquid) }
        out += extras.sd.map(sdReport)
        // The built-in HDMI socket has no port controller; it only shows up as a display connection.
        var seen = Set<Int>()
        for dp in s.displayPorts.sorted(by: { $0.link.active && !$1.link.active })
        where dp.parentPortTypeDescription?.uppercased() == "HDMI" && !dp.link.tunneled && seen.insert(dp.parentPortNumber).inserted {
            out.append(hdmiReport(dp))
        }
        // MagSafe first: it is at the far back on the left, before the USB-C ports.
        return out.sorted { ($0.magsafe ? 0 : 1, $0.id) < ($1.magsafe ? 0 : 1, $1.id) }
    }

    static func place(_ location: String, _ number: Int) -> String {
        if location.isEmpty { return "Port \(number)" }
        let t = ["left": "links", "right": "rechts", "back": "hinten", "front": "vorne", "middle": "Mitte"]
        let s = location.split(separator: "-").map { german ? (t[String($0)] ?? String($0)) : String($0) }.joined(separator: " ")
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    static func sdReport(_ c: SDCard) -> PortReport {
        var r = PortReport(id: sdBase + c.number, place: L("SD-Karte", "SD card"))
        r.location = "sd"; r.sd = true; r.uuid = c.uuid; r.active = c.active; r.icon = "sdcard.fill"
        guard c.active else { return r }
        r.volumes = c.volumes
        guard let mbs = c.mbs else { r.headline = L("Erkenne …", "Detecting …"); return r }
        r.headline = "\(Int(mbs.rounded())) MB/s"
        r.health = .good
        let who = c.volumes.isEmpty ? c.name : c.volumes.joined(separator: ", ")
        // Bus limit minus about 10% for protocol overhead; the card itself may be slower.
        r.subtitle = L("\(who) · 100 GB ab \(duration(100_000 / (mbs * 0.9)))", "\(who) · 100 GB in \(duration(100_000 / (mbs * 0.9)))")
        r.devices = [(who, "\(r.headline) \(c.mode)")]
        return r
    }

    static func hdmiReport(_ dp: IOPortTransportStateDisplayPort) -> PortReport {
        var r = PortReport(id: hdmiBase + dp.parentPortNumber, place: "HDMI")
        r.location = "right-hdmi"; r.hdmi = true; r.icon = "hdmi"; r.active = dp.link.active
        guard r.active else { return r }
        r.uuid = dp.monitor?.productName ?? ""
        let d = DisplayDiagnostic(dp: dp, cable: nil)
        let name = d?.facts.monitorName ?? dp.monitor?.productName ?? L("Bildschirm", "Display")
        let mode = d?.facts.currentMode
        return hdmiCard(r, d.map(display), name: name, size: mode.map { ($0.width, $0.height) }, hz: mode.map { Int($0.refreshHz.rounded()) })
    }

    /// An HDMI cable has no chip to read, so the card only judges the screen mode.
    static func hdmiCard(_ base: PortReport, _ display: DisplayReport?, name: String, size: (Int, Int)?, hz: Int?) -> PortReport {
        var r = base
        var screen = "?"
        if let (w, h) = size {
            screen = "\(h)p"
            let label = w >= 5120 ? "5K" : w >= 3840 && h >= 2160 ? "4K" : screen
            r.headline = hz.map { "\(label) · \($0) Hz" } ?? label
        } else { r.headline = L("Bildschirm", "Display") }
        let warn = display?.verdict.health == .warn
        r.health = warn ? .warn : .good
        r.subtitle = warn ? L("Kabel und Einstellungen prüfen", "Check cable and settings") : "HDMI · \(name)"
        r.dataChain = [ChainLink(icon: "laptopcomputer", label: "Mac", value: "HDMI"),
                       ChainLink(icon: "cable.connector", label: L("Nicht lesbar", "Can't read"), value: "?", unknown: true),
                       ChainLink(icon: "display", label: "Screen", value: screen)]
        if var d = display {
            d.chain = r.dataChain; d.needGbps = nil; d.haveGbps = nil
            r.display = d
        }
        return r
    }

    /// Dock, then what hangs off it. USB devices cannot be tied to a particular box in a daisy chain,
    /// so they are listed under the first one.
    static func thunderboltTree(_ docks: [(name: String, depth: Int)], speed: Double?,
                                usb: [(loc: UInt32, name: String, bps: Double, drive: Bool, hub: Bool)], display: DisplayReport?) -> [TreeRow] {
        guard let first = docks.first else { return [] }
        var rows = [TreeRow(depth: 0, icon: "server.rack", name: first.name, value: speed.map(Fmt.gbps) ?? "")]
        let leaves = usb.filter { !$0.hub }
        func below(_ hub: UInt32) -> [UInt32] { leaves.filter { Link.above(hub, $0.loc) }.map(\.loc) }
        // Docks are full of internal hubs: show one only where it groups several devices, and only the innermost.
        let hubs = usb.filter { h in
            let mine = below(h.loc)
            return h.hub && mine.count > 1 && !usb.contains { $0.hub && $0.loc != h.loc && Link.above(h.loc, $0.loc) && below($0.loc) == mine }
        }
        for d in (leaves + hubs).sorted(by: { $0.loc < $1.loc }) {
            let depth = 1 + hubs.filter { $0.loc != d.loc && Link.above($0.loc, d.loc) }.count
            if d.hub { rows.append(TreeRow(depth: depth, icon: "cable.connector.horizontal", name: L("USB-Hub", "USB hub"))); continue }
            let slow = d.drive && d.bps < 1e9
            rows.append(TreeRow(depth: depth, icon: slow ? "exclamationmark.triangle" : d.drive ? "externaldrive" : "cable.connector",
                                name: slow ? d.name + L(" · langsam", " · slow") : d.name, value: Fmt.gbps(d.bps / 1e9), warn: slow))
        }
        rows += docks.dropFirst().map { TreeRow(depth: $0.depth, icon: "server.rack", name: $0.name) }
        if let m = display {
            rows.append(TreeRow(depth: 1, icon: "display", name: m.name, value: m.refresh == "—" ? m.resolution : "\(m.resolution) · \(m.refresh)"))
        }
        return rows
    }

    private static func report(_ port: AppleHPMInterface, _ s: CableSnapshot, _ extras: SystemExtras, _ mon: PowerMonitorSnapshot?,
                               _ health: [String: PortHealthCounters], _ liquid: [LiquidDetectionWatcher.LiquidDetectionUpdate]) -> PortReport {
        let mag = port.portTypeDescription?.hasPrefix("MagSafe") ?? false
        let n = port.portNumber ?? 0
        let location = mag ? "magsafe" : extras.locations[port.serviceName] ?? ""
        var r = PortReport(id: mag ? magsafeBase + n : n, place: mag ? "MagSafe" : place(location, n))
        r.magsafe = mag; r.location = location
        r.active = port.connectionActive == true
        r.uuid = port.rawProperties["ConnectionUUID"] ?? "\(port.plugEventCount ?? 0)"
        guard r.active else { return r }
        let sources = s.powerSources.filter { $0.canonicallyMatches(port: port) }
        let identities = s.identities.filter { $0.canonicallyMatches(port: port) }
        let key = port.portKey ?? ""

        // USB devices: behind a hub, a device is never faster than the links between it and the Mac.
        let usb = port.matchingDevices(from: s.usbDevices)
        // Including what hangs off a Thunderbolt dock, which the port's own match leaves out.
        let all = TunnelledDeviceGrouping.attributedDevices(for: port, in: s.usbDevices, thunderboltSwitches: s.thunderboltSwitches)
        let devices: [(d: USBDevice, bps: Double, volumes: [String])] = all.compactMap { d in
            guard var speed = Link.bps(d) else { return nil }
            for a in all where a.locationID != d.locationID && Link.above(a.locationID, d.locationID) { speed = min(speed, Link.bps(a) ?? speed) }
            return (d, speed, extras.volumes[d.locationID] ?? [])
        }
        let listed = devices.filter { !$0.d.isHub }.sorted { $0.d.locationID < $1.d.locationID }
        r.volumes = devices.flatMap(\.volumes)
        r.devices = listed.map { ($0.volumes.isEmpty ? $0.d.displayName : $0.volumes.joined(separator: ", "), Fmt.gbps($0.bps / 1e9)) }
        // The slowest drive matters most; without drives, the fastest device.
        let drives = devices.filter { !$0.volumes.isEmpty }
        let main = drives.min { $0.bps < $1.bps } ?? devices.max { $0.bps < $1.bps }

        // Cable chip
        let chip = identities.first { $0.endpoint == .sopPrime }
        if let chip, let v = chip.cableVDO {
            r.emarker = true
            let maker = CableDB.vendorName(vid: chip.vendorID) ?? "Unknown maker"
            let word = chip.vdos.count > 3 ? chip.vdos[3] : 0
            r.cable = CableID(key: "\(chip.vendorID)-\(chip.productID)-\(word)", maker: maker, rating: "\(Fmt.gbps(v.speed.maxGbps)) · \(v.maxWatts) W",
                              curated: !CableDB.curatedCables(vid: chip.vendorID, pid: chip.productID, cableVDO: word).isEmpty)
            r.technical += [("Cable vendor ID", String(format: "0x%04X", chip.vendorID)),
                            ("Cable product ID", String(format: "0x%04X", chip.productID))]
        }

        // Data link
        let cio = s.cioCapabilities.first { $0.canonicallyMatches(port: port) }
        if let d = DataLinkDiagnostic(port: port, identities: identities, devices: usb,
                                      usb3Transports: s.usb3Transports, cio: cio, thunderboltSwitches: s.thunderboltSwitches) {
            let f = d.facts
            var weak = ""
            let v: Verdict
            switch d.bottleneck {
            case .fine: v = Verdict(health: .good, title: L("Volle Geschwindigkeit", "Full speed"), sub: Fmt.gbps(f.activeGbps))
            case .cableLimit(let c, let capable):
                weak = "Cable"; v = Verdict(health: .warn, title: L("Kabel tauschen", "Swap the cable"), sub: L("\(Fmt.gbps(capable)) möglich, Kabel \(Fmt.short(c))", "\(Fmt.gbps(capable)) possible, cable \(Fmt.short(c))"))
            case .hostLimit(let h, _): weak = "Mac"; v = Verdict(health: .good, title: L("Limit des Mac-Ports", "Mac port limit"), sub: Fmt.gbps(h))
            case .deviceLimit(let g): weak = "Device"; v = Verdict(health: .good, title: L("Limit des Geräts", "Device limit"), sub: L("Nicht das Kabel · ", "Not the cable · ") + Fmt.gbps(g))
            case .degraded(let a, let e): v = Verdict(health: .warn, title: L("Neu einstecken", "Replug the cable"), sub: L("\(Fmt.short(a)) statt \(Fmt.short(e))", "\(Fmt.short(a)) of \(Fmt.short(e)) expected"))
            case .unknownCable(let a): v = Verdict(health: .idle, title: L("Kabel ohne Angabe", "Cable unrated"), sub: Fmt.gbps(a))
            case .cableContradictsActive: v = Verdict(health: .warn, title: L("Kabelchip unplausibel", "Odd cable chip"), sub: L("Angabe stimmt nicht", "Rating looks wrong"))
            case .blockedBySecurity: v = Verdict(health: .warn, title: L("Zubehör blockiert", "Accessory blocked"), sub: L("In macOS erlauben", "Allow it in macOS"))
            }
            r.dataVerdict = v
            var links: [ChainLink] = []
            if let h = f.hostGbps { links.append(ChainLink(icon: "laptopcomputer", label: "Mac", value: Fmt.short(h), weak: weak == "Mac")) }
            links.append(ChainLink(icon: "cable.connector", label: "Cable", value: f.cableGbps.map(Fmt.short) ?? "?", weak: weak == "Cable"))
            if let g = f.deviceGbps { links.append(ChainLink(icon: "externaldrive", label: "Device", value: Fmt.short(g), weak: weak == "Device")) }
            links.append(ChainLink(icon: "waveform.path.ecg", label: "Now", value: Fmt.short(f.activeGbps)))
            r.dataChain = links
            r.gbps = f.activeGbps
            if case .cableLimit(_, let capable) = d.bottleneck, !r.volumes.isEmpty {
                r.copyNow = 100_000 / Link.realMBs(f.activeGbps * 1e9)
                r.copyBest = 100_000 / Link.realMBs(capable * 1e9)
            }
        }

        // Charging
        if let c = ChargingDiagnostic(port: port, sources: sources, identities: identities, adapter: s.adapter,
                                      batteryFullyCharged: s.batteryFullyCharged, batteryIsCharging: s.batteryIsCharging,
                                      batteryChargeState: s.batteryChargeState, federatedIdentities: s.federatedIdentities) {
            var weak = ""
            let v: Verdict
            switch c.bottleneck {
            case .noCharger: v = Verdict(health: .idle, title: L("Kein Netzteil", "No charger"), sub: "")
            case .chargerLimit(let w): weak = "Charger"; v = Verdict(health: .good, title: L("Limit des Netzteils", "Charger limit"), sub: "\(w) W")
            case .cableLimit(let cw, let ch): weak = "Cable"; v = Verdict(health: .warn, title: L("Kabel begrenzt Strom", "Cable limits power"), sub: "\(cw) / \(ch) W")
            case .possibleCableLimit(_, let rated, let n): weak = "Cable"; v = Verdict(health: .warn, title: L("Kabel prüfen", "Check the cable"), sub: "\(n) / \(rated) W")
            case .macLimit(let n, _, _): weak = "Mac"; v = Verdict(health: .good, title: L("Mac lädt gedrosselt", "Mac is easing off"), sub: "\(n) W")
            case .fine(let n): v = Verdict(health: .good, title: L("Lädt gut", "Charging well"), sub: "\(n) W")
            case .standbyCharger(let w): v = Verdict(health: .idle, title: L("Netzteil in Reserve", "Standby charger"), sub: "\(w) W")
            }
            r.powerVerdict = v
            if let w = c.chargerW { r.powerChain.append(ChainLink(icon: "powerplug", label: "Charger", value: "\(w) W", weak: weak == "Charger")) }
            r.powerChain.append(ChainLink(icon: "cable.connector", label: "Cable", value: c.cableW.map { "\($0) W" } ?? "?", weak: weak == "Cable"))
        }

        // Power offers and contract
        if let src = sources.filter({ $0.winning != nil }).max(by: { $0.winning!.maxPowerMW < $1.winning!.maxPowerMW }), let win = src.winning {
            r.contractW = Int((Double(win.maxPowerMW) / 1000).rounded())
            r.volts = Double(win.voltageMV) / 1000
            r.slowCharger = src.name != "USB-PD"
            r.offers = src.options.sorted { $0.voltageMV < $1.voltageMV }.map {
                PDOffer(volts: Double($0.voltageMV) / 1000, watts: Int((Double($0.maxPowerMW) / 1000).rounded()), active: $0 == win)
            }
        }

        // Live power. Port samples measure power going OUT of the Mac.
        if let sample = mon?.portSamples.first(where: { $0.portKey == key }), sample.watts > 0, r.contractW == nil {
            let live = !sample.isContractedFallback
            r.powerOut = PowerFlow(watts: Double(sample.watts) / 1000, live: live,
                                   volts: live && sample.adapterVoltage > 0 ? Double(sample.adapterVoltage) / 1000 : nil,
                                   amps: live && sample.current > 0 ? Double(sample.current) / 1000 : nil)
        }
        if let w = r.contractW {
            // System input is one figure for the whole Mac, so it is only credited to a sole charger.
            let sole = Set(s.powerSources.filter { $0.winning != nil }.compactMap(\.portKey)).count == 1
            if sole, let m = mon, m.externalConnected, m.systemSample.systemPowerIn > 0 {
                let live = Double(m.systemSample.systemPowerIn) / 1000
                r.powerIn = PowerFlow(watts: live, live: true, volts: Double(m.systemSample.systemVoltageIn) / 1000,
                                      amps: Double(m.systemSample.systemCurrentIn) / 1000)
                r.powerChain.append(ChainLink(icon: "laptopcomputer", label: "Into Mac", value: Fmt.watts(live)))
            } else {
                r.powerIn = PowerFlow(watts: Double(w), live: false, volts: r.volts, amps: nil)
            }
        }
        if mon?.resistancePortKey == key, let e = mon?.resistanceEstimate { r.resistance = Int(e.milliohms.rounded()) }

        // Pins
        if let map = USBCPinMap.from(pinConfiguration: port.pinConfiguration, plugOrientation: port.plugOrientation) {
            r.pinsTop = map.topRow.map { PinInfo(id: $0.id, kind: Engine.kind($0.signal)) }
            r.pinsBottom = map.bottomRow.map { PinInfo(id: $0.id, kind: Engine.kind($0.signal)) }
        }
        if let o = port.plugOrientation, o > 0 { r.flipped = o == 2 }

        // Health
        if let l = liquid.first(where: { $0.portIndex == port.portNumber && $0.portType.hasPrefix("MagSafe") == mag }) {
            r.liquid = l.status.liquidDetected
        }
        func count(_ title: String, _ n: Int?, warnAbove: Int = 0) {
            if let n { r.healthRows.append(HealthRow(title: title, value: "\(n)", health: n > warnAbove ? .warn : .good)) }
        }
        count("Overcurrent events", port.overcurrentCount)
        if let h = health[key] {
            count("Hard resets", h.hardResetCount)
            count("Short circuits", h.shortDetectCount)
            count("Failed ID reads", h.vdoFailCount)
            r.technical += [("Attaches / detaches", "\(h.attachCount) / \(h.detachCount)"),
                            ("FET status", String(format: "0x%02X", h.fetStatus)), ("PD state", String(format: "0x%02X", h.pdState))]
        }

        // Display
        if let dp = s.displayPorts.first(where: { $0.canonicallyMatches(port: port) }),
           let d = DisplayDiagnostic(dp: dp, cable: chip, port: port) {
            r.display = display(d)
        }
        r.technical += [("Port", port.serviceName), ("Transports", port.transportsActive.joined(separator: ", "))]
        // Names come from this port's own branch of the Thunderbolt tree.
        r.thunderbolt = port.transportsActive.contains("CIO")
        var docks: [(name: String, depth: Int)] = []
        if r.thunderbolt, let socket = ThunderboltTopology.socketID(for: port),
           let root = ThunderboltTopology.hostRoot(forSocketID: socket, in: s.thunderboltSwitches) {
            docks = ThunderboltTopology.flatten(ThunderboltTopology.tree(from: root, in: s.thunderboltSwitches))
                .map { (ThunderboltLabels.deviceName(for: $0.sw), $0.depth) }
        }
        summarize(&r, port: port, main: main.map { ($0.volumes.isEmpty ? $0.d.displayName : $0.volumes.joined(separator: ", "), $0.bps, !$0.volumes.isEmpty) },
                  thunderbolt: r.thunderbolt ? docks.first?.name ?? "" : nil)
        if r.thunderbolt {
            r.tree = thunderboltTree(docks, speed: r.gbps,
                                     usb: devices.map { ($0.d.locationID, $0.volumes.isEmpty ? $0.d.displayName : $0.volumes.joined(separator: ", "), $0.bps, !$0.volumes.isEmpty, $0.d.isHub) },
                                     display: r.display)
            if !docks.isEmpty, let i = r.dataChain.firstIndex(where: { $0.label == "Device" }) {
                r.dataChain[i].label = "Dock"; r.dataChain[i].icon = "server.rack"
            }
            // The copy time is the drive's own, never the dock link's.
            r.copyNow = nil; r.copyBest = nil
            if let m = main, !m.volumes.isEmpty {
                r.copyName = m.volumes.joined(separator: ", ")
                r.copyNow = 100_000 / Link.realMBs(m.bps)
            }
        }
        return r
    }

    /// Headline, line, colour and icon for the card and menu, all from the same verdicts the screens show.
    private static func summarize(_ r: inout PortReport, port: AppleHPMInterface, main: (name: String, bps: Double, drive: Bool)?, thunderbolt: String?) {
        // Behind Thunderbolt a device's speed says nothing about the port's link.
        let speed = r.gbps ?? (thunderbolt == nil ? main.map { $0.bps / 1e9 } : nil)
        r.gbps = speed
        if let g = speed { r.headline = Fmt.gbps(g) }
        else if thunderbolt != nil { r.headline = "Thunderbolt" }
        else if r.display != nil { r.headline = L("Bildschirm", "Display") }
        else if let w = r.contractW { r.headline = "\(w) W" }
        else { r.headline = L("Keine Daten", "No data") }

        var line: String
        if let t = thunderbolt, !t.isEmpty { line = "Thunderbolt · \(t)" }
        else if let m = main {
            // Copy time from the drive's own speed.
            let time = duration(100_000 / Link.realMBs(m.bps))
            line = m.drive ? L("\(m.name) · 100 GB ab \(time)", "\(m.name) · 100 GB in \(time)") : m.name
        }
        else if thunderbolt != nil { line = "Thunderbolt / USB4" }
        else if let d = r.display { line = d.name }
        else if r.contractW != nil { line = r.slowCharger ? L("Langsames Netzteil", "Slow charger") : L("PD-Netzteil", "PD charger") }
        else if let c = r.cable { line = L("Nur Kabel oder Strom · ", "Cable or power only · ") + c.rating }
        else { line = L("Kein Datengerät erkannt", "No data device detected") }

        // Any warning wins: data, then power, then display.
        let warning = [r.dataVerdict, r.powerVerdict, r.display?.verdict].compactMap { $0 }.first { $0.health == .warn }
        if let w = warning { line = w.title; r.health = .warn }
        else if r.dataVerdict == nil || thunderbolt != nil, let m = main, m.drive, m.bps < 1e9 { line = L("Langsames Laufwerk", "Slow drive") + " · " + m.name; r.health = .warn }
        else if r.contractW != nil && r.slowCharger && main == nil { r.health = .warn }
        else { r.health = speed != nil || r.contractW != nil || thunderbolt != nil || r.display != nil ? .good : .idle }
        r.subtitle = line
        r.icon = r.health == .warn ? "exclamationmark.triangle" : r.health == .good ? "bolt.fill" : "cable.connector"

        if let c = r.cable { r.cableKnown = c.curated }
    }

    static func display(_ d: DisplayDiagnostic) -> DisplayReport {
        let f = d.facts
        let name = f.monitorName ?? "Display"
        let v: Verdict
        switch d.bottleneck {
        case .fine: v = Verdict(health: .good, title: "Full quality", sub: name)
        case .compressionActive: v = Verdict(health: .good, title: "Full quality", sub: "Using compression")
        case .belowMonitorMax: v = Verdict(health: .warn, title: "Below top mode", sub: "Check cable and settings")
        case .adapterLimit: v = Verdict(health: .warn, title: "Adapter limit", sub: f.branchDevice ?? "Try a direct cable")
        case .unknownMode: v = Verdict(health: .idle, title: "Mode unknown", sub: name)
        }
        let cur = f.currentMode
        var chain = [ChainLink(icon: "laptopcomputer", label: "Mac", value: f.lanes > 0 ? "\(f.lanes) lanes" : "DP")]
        if let b = f.branchDevice, !b.isEmpty { chain.append(ChainLink(icon: "cable.connector.horizontal", label: "Adapter", value: String(b.prefix(8)), weak: d.bottleneck == .adapterLimit)) }
        chain.append(ChainLink(icon: "display", label: "Screen", value: f.preferredHeight.map { "\($0)p" } ?? "—"))
        var modes: [(String, Bool)] = []
        if let c = cur { modes.append(("\(c.width)×\(c.height) · \(Int(c.refreshHz.rounded())) Hz", true)) }
        for m in (d.edid?.modes ?? []).sorted(by: { $0.activePixelRate > $1.activePixelRate }) {
            let label = "\(m.width)×\(m.height) · \(Int(m.refreshHz.rounded())) Hz"
            if modes.count < 4 && !modes.contains(where: { $0.0 == label }) { modes.append((label, false)) }
        }
        return DisplayReport(name: name, verdict: v,
                             resolution: cur.map { "\($0.width)×\($0.height)" } ?? "—",
                             refresh: cur.map { "\(Int($0.refreshHz.rounded())) Hz" } ?? "—",
                             color: cur?.bitsPerComponent.map { "\($0)-bit" } ?? "—",
                             needGbps: f.neededGbps, haveGbps: f.deliveredGbps, chain: chain, modes: modes)
    }

    static func kind(_ s: USBCPinMap.Signal) -> PinKind {
        switch s {
        case .vbus: return .power
        case .ground: return .ground
        case .cc: return .config
        case .usb2: return .usb2
        case .usb3PairA, .usb3PairB: return .usb3
        case .dpLane: return .display
        case .dpAux: return .aux
        case .inactive, .unknown: return .idle
        }
    }
}
