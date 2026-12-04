import Foundation

/// Made-up ports for `--demo-data`: lets every screen be checked without hardware.
enum Sample {
    static func reports(tick: Int = 0) -> [PortReport] {
        let wobble = sin(Double(tick) / 3) * 3 - (tick % 40 > 30 && tick % 40 < 35 ? 18 : 0)
        var a = PortReport(id: 1, place: "Left back", active: true, location: "left-back", headline: "480 Mb/s", subtitle: "Swap the cable", health: .warn, icon: "exclamationmark.triangle")
        a.powerOut = PowerFlow(watts: 2.5, live: true, volts: 5.1, amps: 0.49)
        a.volumes = ["Backup"]; a.devices = [("Backup", "480 Mb/s")]; a.deviceInfo = ["Sample Portable Drive With A Long Product Name · High Speed · USB 2.1 · 500 mA"]; a.gbps = 0.48
        a.dataVerdict = Verdict(health: .warn, title: "Swap the cable", sub: "10 Gb/s possible, cable 480M")
        a.dataChain = [ChainLink(icon: "laptopcomputer", label: "Mac", value: "40G"), ChainLink(icon: "cable.connector", label: "Cable", value: "480M", weak: true, caps: CableCaps(charge: true, data: true)),
                       ChainLink(icon: "externaldrive", label: "Device", value: "10G"), ChainLink(icon: "waveform.path.ecg", label: "Now", value: "480M")]
        a.demoRate = (read: 32 + wobble, write: max(0, 12 + wobble * 2)); a.allowMBs = 40
        a.copyNow = 2500; a.copyBest = 100; a.emarker = true; a.flipped = true; a.liquid = false
        a.cable = CableID(key: "sample-white", maker: "Sample Co", rating: "480 Mb/s · 60 W")
        a.facts = CableFacts(type: "Passive", data: "480 Mb/s", current: "3 A", watts: 60, volts: 20, brands: "Sample Co", chipMaker: "Sample Silicon",
                             warnings: [("Odd chip data", "Made-up example.")])
        a.pinsTop = pins("A", ["g", "d", "d", "p", "c", "u", "u", "a", "p", "s", "s", "g"], reversed: false)
        a.pinsBottom = pins("B", ["g", "d", "d", "p", "a", "u", "u", "c", "p", "s", "s", "g"], reversed: true)
        a.healthRows = [HealthRow(title: "Hard resets", value: "0", health: .good), HealthRow(title: "Failed ID reads", value: "40", health: .warn)]
        a.technical = [("Port", "Port-USB-C@1"), ("Transports", "USB2")]

        var b = PortReport(id: 101, place: "MagSafe", magsafe: true, active: true, location: "magsafe", headline: "94 W", subtitle: "PD charger", health: .good, icon: "bolt.fill")
        b.powerIn = PowerFlow(watts: 61 + wobble, live: true, volts: 20.1, amps: (61 + wobble) / 20.1); b.contractW = 94
        b.offers = [(5.0, 15), (9, 27), (15, 45), (20, 94)].map { PDOffer(volts: $0.0, watts: $0.1, active: $0.0 == 20) }
        b.powerVerdict = Verdict(health: .good, title: "Charging well", sub: "94 W agreed")
        b.powerChain = [ChainLink(icon: "powerplug", label: "Charger", value: "94 W"), ChainLink(icon: "cable.connector", label: "Cable", value: "Apple", caps: CableCaps(charge: true, data: false)),
                        ChainLink(icon: "laptopcomputer", label: "Into Mac", value: Fmt.watts(61 + wobble))]
        b.resistance = 148; b.liquid = false; b.chargerName = "Sample 94W adapter"

        var c = PortReport(id: 3, place: "Right", active: true, location: "right", headline: "40 Gb/s", subtitle: "Thunderbolt · Studio Display", health: .good, icon: "bolt.fill")
        c.gbps = 40; c.emarker = true; c.flipped = false
        c.cable = CableID(key: "sample-desk", maker: "Sample Co", rating: "40 Gb/s · 100 W")
        c.display = DisplayReport(name: "Studio Display", verdict: Verdict(health: .good, title: "Full quality", sub: "Using compression"),
                                  resolution: "5120×2880", refresh: "60 Hz", color: "10-bit", needGbps: 23, haveGbps: 32,
                                  chain: [ChainLink(icon: "laptopcomputer", label: "Mac", value: "4 lanes"), ChainLink(icon: "display", label: "Screen", value: "2880p")],
                                  modes: [("5120×2880 · 60 Hz", true), ("3840×2160 · 60 Hz", false)])
        c.pinsTop = a.pinsTop; c.pinsBottom = a.pinsBottom
        var d = PortReport(id: 4, place: "Left front", active: true, location: "left-front", headline: "40 Gb/s", subtitle: "Slow drive · Backup", health: .warn, icon: "exclamationmark.triangle")
        d.gbps = 40; d.thunderbolt = true; d.volumes = ["Footage", "Backup"]; d.copyName = "Backup"; d.copyNow = 2500
        d.powerIn = PowerFlow(watts: 96, live: false)
        d.dataChain = [ChainLink(icon: "laptopcomputer", label: "Mac", value: "40G"), ChainLink(icon: "cable.connector", label: "Cable", value: "40G", caps: CableCaps(charge: true, data: true)),
                       ChainLink(icon: "server.rack", label: "Dock", value: "40G")]
        d.subtitle = "Thunderbolt · Sample Technology Thunderbolt4/USB4 Dock Pro"
        d.tree = MainActor.assumeIsolated { Engine.thunderboltTree([("CalDigit TS4", 0)], speed: 40, usb: [
            (0x0110_0000, "Footage", 1e10, true, false), (0x0120_0000, "Backup", 4.8e8, true, false), (0x0130_0000, "Hub", 4.8e8, false, true),
            (0x0131_0000, "Keyboard", 1.2e7, false, false), (0x0132_0000, "Mouse", 1.2e7, false, false)], display: c.display) }
        var h = PortReport(id: 301, place: "HDMI", active: true, location: "right-hdmi", icon: "hdmi")
        h.hdmi = true
        let screen = DisplayReport(name: "LG HDR 4K", verdict: Verdict(health: .good, title: "Full quality", sub: "LG HDR 4K"),
                                   resolution: "3840×2160", refresh: "60 Hz", color: "10-bit", chain: [], modes: [("3840×2160 · 60 Hz", true)])
        h = MainActor.assumeIsolated { Engine.hdmiCard(h, screen, name: screen.name, size: (3840, 2160), hz: 60) }
        let card = SDCard(number: 1, active: true, uuid: "sample", mbs: 104, mode: "SDR104", name: "SD Sample Card", volumes: ["PHOTOS"])
        let sd = MainActor.assumeIsolated { Engine.sdReport(card) }
        return [b, a, c, d, h, sd]
    }
    private static func pins(_ row: String, _ k: [String], reversed: Bool) -> [PinInfo] {
        let map: [String: PinKind] = ["g": .ground, "p": .power, "d": .display, "c": .config, "u": .usb2, "a": .aux, "s": .usb3]
        return k.enumerated().map { PinInfo(id: row + "\(reversed ? 12 - $0.offset : $0.offset + 1)", kind: map[$0.element]!) }
    }
}
