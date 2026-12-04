import SwiftUI
import Charts
import AppKit

enum Screen: String, CaseIterable, Identifiable {
    case device = "Devices", cable = "Cables", link = "Data", power = "Power", sd = "SD card", display = "Display", settings = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .link: return "point.3.connected.trianglepath.dotted"
        case .power: return "bolt.fill"
        case .device: return "externaldrive.connected.to.line.below"
        case .sd: return "sdcard"
        case .display: return "display"
        case .cable: return "cable.connector"
        case .settings: return "gearshape"
        }
    }
}

@MainActor final class Route: ObservableObject {
    @Published var screen = Screen.link
    @Published var port: Int?
    @Published var saved: String?        // an unplugged cable picked on the Cables page
    /// Told how tall the screen would like to be, so the window can follow.
    var fit: (CGFloat) -> Void = { _ in }
}

private struct Tall: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) { value.merge(nextValue()) { $1 } }
}
private extension View {
    func tall(_ key: String) -> some View { background(GeometryReader { g in Color.clear.preference(key: Tall.self, value: [key: g.size.height]) }) }
}

struct DetailView: View {
    @ObservedObject var store: Store
    @ObservedObject var route: Route
    /// The SD slot has its own page, so the other pages' port lists leave it out.
    var active: [PortReport] { store.reports.filter { $0.active && !$0.sd } }
    var current: PortReport? { active.first { $0.id == route.port } ?? active.first }

    /// "Left front (CalDigit TS4)": the dock if there is one, otherwise the first device or screen.
    private func named(_ r: PortReport) -> String {
        guard let name = r.tree.first?.name ?? r.devices.first?.0 ?? r.display?.name ?? r.chargerName else { return r.place }
        return "\(r.place) (\(name))"
    }
    /// Saved cables that are not plugged in right now.
    var history: [SavedCable] { store.cables.filter { c in !active.contains { $0.cable?.key == c.id } } }
    /// The unplugged cable on show: the one picked, or the latest when nothing is plugged in.
    var shownSaved: SavedCable? { history.first { $0.id == route.saved } ?? (active.isEmpty ? history.first : nil) }
    private func title(_ r: PortReport) -> String {
        guard let c = r.cable else { return r.place + " · no chip" }
        return r.place + " · " + (store.cables.first { $0.id == c.key }?.name ?? c.maker)
    }
    /// Plugged-in cables by port first, then every cable seen before.
    @ViewBuilder private var cablePicker: some View {
        if !active.isEmpty || !history.isEmpty {
            Picker("Cable", selection: Binding(
                get: { shownSaved.map { "c:" + $0.id } ?? "p:\(current?.id ?? 0)" },
                set: { v in
                    if v.hasPrefix("p:") { route.port = Int(v.dropFirst(2)); route.saved = nil } else { route.saved = String(v.dropFirst(2)) }
                })) {
                ForEach(active) { Text(title($0)).tag("p:\($0.id)") }
                if !history.isEmpty {
                    Divider()
                    Section("Not plugged in") {
                        ForEach(history) { Text("\($0.name) · \($0.lastSeen.formatted(.dateTime.day().month()))").tag("c:" + $0.id) }
                    }
                }
            }.labelsHidden().frame(maxWidth: 250, alignment: .trailing)
        }
    }

    static let side: CGFloat = 170, page: CGFloat = 380
    static var width: CGFloat { side + page }
    /// Short enough pages still leave room for the whole sidebar.
    static let shortest: CGFloat = 340

    /// Two named groups at the top, settings at the bottom.
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            heading(L("USB-C und Thunderbolt", "USB-C and Thunderbolt"))
            ForEach([Screen.device, .cable, .link, .power]) { entry($0) }
            heading(L("Karte und Bildschirm", "Card and screen")).padding(.top, 12)
            ForEach([Screen.sd, .display]) { entry($0) }
            Spacer(minLength: 12)
            entry(.settings)
        }
        .padding(.horizontal, 8).padding(.top, 40).padding(.bottom, 10)
        .frame(width: Self.side).frame(maxHeight: .infinity)
        .background(SidebarGlass())
    }
    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.bottom, 2)
    }
    private func entry(_ s: Screen) -> some View {
        let on = route.screen == s
        return Button { route.screen = s } label: {
            HStack(spacing: 8) {
                Image(systemName: s.icon).frame(width: 18)
                Text(s.rawValue)
                Spacer(minLength: 0)
            }
            .font(.system(size: 13, weight: on ? .semibold : .regular))
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(on ? 0.13 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    var body: some View {
        HStack(spacing: 0) {
        sidebar
        VStack(spacing: 10) {
            VStack(spacing: 10) {
            HStack {
                Text(route.screen.rawValue).font(.system(size: 17, weight: .bold))
                Spacer()
                if route.screen == .cable { cablePicker }
                else if ![.sd, .settings].contains(route.screen) && !active.isEmpty {
                    Picker("Port", selection: Binding(get: { current?.id ?? 0 }, set: { route.port = $0 })) {
                        ForEach(active) { Text(route.screen == .device ? named($0) : $0.place).tag($0.id) }
                    }.labelsHidden().frame(maxWidth: 250, alignment: .trailing)
                }
            }
            }.padding(.horizontal, 14).tall("head")
            ScrollView {
                VStack(spacing: 8) {
                    if route.screen == .cable { CablesPage(store: store, port: shownSaved == nil ? current : nil, saved: shownSaved) }
                    else if route.screen == .settings { SettingsScreen() }
                    else if route.screen == .sd { SDScreen(store: store) }
                    else if let r = current {
                        switch route.screen {
                        case .link: LinkScreen(r: r, store: store) { route.screen = $0 }
                        case .power: PowerScreen(r: r, store: store)
                        case .display: DisplayScreen(r: r)
                        case .device: DeviceScreen(r: r)
                        default: EmptyView()
                        }
                    } else { Empty(icon: "powerplug", text: "Nothing plugged in") }
                }.padding(.horizontal, 14).padding(.bottom, 8).tall("body")
            }
        }
        // Side padding sits inside, so the scroll bar runs along the window's edge. The top clears the title bar.
        .padding(.top, 34).padding(.bottom, 14).frame(width: Self.page).frame(maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .windowBackgroundColor))
        }
        .ignoresSafeArea()
        // 34 above, 14 below, 10 between the header and the content.
        .onPreferenceChange(Tall.self) { h in if let a = h["head"], let b = h["body"] { route.fit(a + b + 58) } }
    }
}

/// The system's see-through sidebar material.
struct SidebarGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .sidebar; v.blendingMode = .behindWindow; v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

struct Empty: View {
    let icon: String, text: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 30))
            Text(text).font(.system(size: 13))
        }.foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 70)
    }
}

struct LinkScreen: View {
    let r: PortReport
    @ObservedObject var store: Store
    var open: (Screen) -> Void = { _ in }
    var body: some View {
        if r.flaps > 1 { WarningChip(text: "Reconnected \(r.flaps)× in 10 min. Try another cable.").frame(maxWidth: .infinity, alignment: .leading) }
        VerdictBanner(v: r.dataVerdict ?? r.powerVerdict ?? Verdict(health: r.health, title: r.headline, sub: r.subtitle))
        if !r.dataChain.isEmpty { SectionLabel("Data", icon: "arrow.left.arrow.right", color: .blue); Chain(links: r.dataChain, tap: { open($0.label == "Cable" ? .cable : $0.icon == "display" ? .display : .device) }, leads: { !["Mac", "Now"].contains($0.label) }) }
        if let now = r.copyNow, let best = r.copyBest, now > 0 {
            SectionLabel("Time to copy 100 GB (estimate)")
            Bar(label: "Now", value: now, max: now, text: duration(now), color: .orange)
            Bar(label: "Better cable", value: best, max: now, text: duration(best), color: .green)
        }
        if let t = store.traffic[r.id], let last = t.last { Throughput(points: t, last: last, allow: r.allowMBs, top: store.top[r.id] ?? 0) }
        if !r.powerChain.isEmpty {
            SectionLabel("Power", icon: "bolt.fill", color: .green)
            if r.dataVerdict != nil, let v = r.powerVerdict, v.health == .warn { VerdictBanner(v: v) }
            Chain(links: r.powerChain) { open($0.label == "Cable" ? .cable : .power) }
        }
    }
}

/// A labelled bar on a full-width track, so a short one still reads as a share of the whole.
struct Bar: View {
    let label: String, value: Double, max: Double, text: String, color: Color
    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(.system(size: 11)).frame(width: 76, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.1))
                    Capsule().fill(color).frame(width: value > 0 ? Swift.max(6, g.size.width * min(1, value / Swift.max(max, 0.000001))) : 0)
                }
            }.frame(height: 8)
            Text(text).font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1).frame(width: 70, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(label) \(text)")
    }
}

func speed(_ mbs: Double) -> String {
    // Idle drives still move a few kilobytes: say so instead of rounding to nothing.
    if mbs > 0 && mbs < 1 { return "\(max(1, Int((mbs * 1000).rounded()))) KB/s" }
    return mbs >= 1000 ? String(format: "%.1f GB/s", mbs / 1000) : mbs >= 10 || mbs == 0 ? "\(Int(mbs.rounded())) MB/s" : String(format: "%.1f MB/s", mbs)
}

/// What is moving right now (bars) and over the last two minutes (graph).
struct Throughput: View {
    let points: [TrafficPoint], last: TrafficPoint, allow: Double?, top: Double
    var body: some View {
        let peak = Swift.max(top, points.map { Swift.max($0.read, $0.write) }.max() ?? 0)
        // The bars are measured against what the link allows; without that, against the fastest seen.
        let full = Swift.max(allow ?? 0, peak, 1)
        SectionLabel("Data moving now")
        Bar(label: "Read", value: last.read, max: full, text: speed(last.read), color: .blue)
        Bar(label: "Write", value: last.write, max: full, text: speed(last.write), color: .purple)
        Text((allow.map { "Full bar = about \(speed($0)), the most this link allows" } ?? "Full bar = the fastest seen"))
            .font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        if points.count > 1 {
            Chart {
                // The highest speed clocked since plugging in stays marked after it scrolls off.
                if peak > 0 {
                    RuleMark(y: .value("MB/s", peak)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(.primary.opacity(0.6))
                        .annotation(position: .top, alignment: .leading, spacing: 2) { Text("Highest \(speed(peak))").font(.system(size: 10, weight: .semibold)) }
                }
                ForEach(points) { p in
                    LineMark(x: .value("Time", p.time), y: .value("MB/s", p.read)).foregroundStyle(by: .value("Direction", "Read"))
                    LineMark(x: .value("Time", p.time), y: .value("MB/s", p.write)).foregroundStyle(by: .value("Direction", "Write"))
                }
            }
            .chartForegroundStyleScale(["Read": Color.blue, "Write": Color.purple])
            .chartYAxisLabel("MB/s")
            // At least 1 MB/s tall, so background chatter doesn't look like a busy link.
            .chartYScale(domain: 0...Swift.max(1, peak * 1.2))
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisGridLine(); AxisValueLabel(format: .dateTime.minute().second()) } }
            .frame(height: 140).accessibilityLabel("Read and write speed over the last two minutes, highest \(speed(peak))")
        }
    }
}

struct DeviceScreen: View {
    let r: PortReport
    var body: some View {
        let tree = r.tree.isEmpty ? r.hubTree : r.tree
        if !tree.isEmpty {
            SectionLabel("Connected")
            // As on the card: each level sits further in than the hub or dock it hangs off.
            ForEach(Array(tree.enumerated()), id: \.offset) { _, t in
                Row(icon: t.icon, title: t.name, sub: t.info, value: t.value, health: t.warn ? .warn : .idle)
                    .padding(.leading, CGFloat(min(t.depth, 3)) * 18)
            }
        } else if !r.devices.isEmpty {
            SectionLabel("Connected")
            ForEach(Array(r.devices.enumerated()), id: \.offset) { i, d in
                Row(icon: "externaldrive", title: d.0, sub: [d.1, i < r.deviceInfo.count ? r.deviceInfo[i] : ""].filter { !$0.isEmpty }.joined(separator: " · "))
            }
        }
        if tree.isEmpty && r.devices.isEmpty { Empty(icon: "externaldrive", text: "No devices on this port") }
    }
}

struct SDScreen: View {
    @ObservedObject var store: Store
    var body: some View {
        if let r = store.reports.first(where: { $0.sd }) {
            if r.active, let c = r.sdCard {
                VerdictBanner(v: Verdict(health: r.health, title: c.volumes.isEmpty ? c.name : c.volumes.joined(separator: ", "), sub: c.volumes.isEmpty ? "No readable volume" : c.name))
                HStack(spacing: 6) {
                    Tile(icon: "gauge", label: "Slot speed", value: c.mbs.map { speed($0) } ?? "—")
                    Tile(icon: "sdcard", label: "Mode", value: c.mode.isEmpty ? "—" : c.mode)
                    Tile(icon: "clock", label: "100 GB from", value: c.mbs.map { duration(100_000 / ($0 * 0.9)) } ?? "—")
                }
                ForEach(c.volumes, id: \.self) { v in
                    if let s = space(v) {
                        SectionLabel(v)
                        Bar(label: "Used", value: Double(s.total - s.free), max: Double(s.total), text: size(s.total - s.free), color: .accentColor)
                        Text("\(size(s.free)) free of \(size(s.total))").font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Text("The speed is the slot's setting for this card; the card itself may be slower.").font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            } else { Empty(icon: "sdcard", text: "No card in the slot") }
        } else { Empty(icon: "sdcard", text: "This Mac reports no SD slot") }
    }
    private func space(_ volume: String) -> (total: Int, free: Int)? {
        let v = try? URL(fileURLWithPath: "/Volumes/" + volume).resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey])
        guard let t = v?.volumeTotalCapacity, t > 0, let f = v?.volumeAvailableCapacity else { return nil }
        return (t, f)
    }
    private func size(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
}

struct PowerScreen: View {
    let r: PortReport
    @ObservedObject var store: Store
    var body: some View {
        let flow = r.powerIn ?? r.powerOut
        if let flow {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: r.powerIn != nil ? "arrow.down" : "arrow.up").font(.system(size: 18, weight: .bold))
                Text(Fmt.watts(flow.watts)).font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                Spacer()
                Label(flow.live ? "Live" : "Agreed limit", systemImage: flow.live ? "circle.fill" : "circle.dashed")
                    .font(.system(size: 11)).foregroundStyle(flow.live ? Color.green : .secondary)
            }
            let points = store.series[r.id] ?? []
            if points.count > 1 {
                let all = points.map(\.watts)
                SectionLabel("Power, last 2 minutes")
                Chart(points) { p in
                    AreaMark(x: .value("Time", p.time), y: .value("Watts", p.watts)).foregroundStyle(Color.accentColor.opacity(0.15))
                    LineMark(x: .value("Time", p.time), y: .value("Watts", p.watts))
                }
                .chartYAxisLabel("Watts")
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisGridLine(); AxisValueLabel(format: .dateTime.minute().second()) } }
                .frame(height: 140).accessibilityLabel("Power over the last two minutes")
                HStack(spacing: 6) {
                    Tile(icon: "arrow.down.to.line", label: "Low", value: Fmt.watts(all.min() ?? 0))
                    Tile(icon: "equal", label: "Average", value: Fmt.watts(all.reduce(0, +) / Double(all.count)))
                    Tile(icon: "arrow.up.to.line", label: "Peak", value: Fmt.watts(all.max() ?? 0))
                }
            } else if !flow.live {
                Text("No live meter on this port").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                Tile(icon: "bolt", label: "Volts", value: flow.volts.map { String(format: "%.1f V", $0) } ?? "—")
                Tile(icon: "waveform.path.ecg", label: "Amps", value: flow.amps.map { String(format: "%.2f A", $0) } ?? "—")
                Tile(icon: "powerplug", label: "Contract", value: r.contractW.map { "\($0) W" } ?? "—")
            }
        } else { Empty(icon: "bolt.slash", text: "No power reading here") }
        if !r.offers.isEmpty {
            SectionLabel("Charger offers")
            HStack(spacing: 4) {
                ForEach(r.offers) { o in
                    VStack { Text(String(format: "%g V", o.volts)).bold(); Text("\(o.watts) W") }
                        .font(.system(size: 11)).frame(maxWidth: .infinity).padding(.vertical, 5)
                        .modifier(Boxed(color: o.active ? .accentColor : .primary.opacity(0.12), width: o.active ? 2 : 1))
                        .accessibilityLabel("\(o.volts) volts, \(o.watts) watts\(o.active ? ", in use" : "")")
                }
            }
        }
        if r.magsafe { SectionLabel("MagSafe pins (reference drawing)"); MagSafeDiagram() }
        if let e = store.events[r.id], !e.isEmpty {
            SectionLabel("Events")
            ForEach(e.prefix(5)) { Row(icon: $0.health == .warn ? "exclamationmark.triangle" : "powerplug", title: $0.title, sub: $0.time.formatted(date: .omitted, time: .standard), value: $0.value, health: $0.health) }
        }
    }
}

/// A drawing, not a measurement: macOS reports no per-pin MagSafe state.
struct MagSafeDiagram: View {
    private let pins: [(String, Color)] = [("GND", .gray), ("Power", .red), ("Sense", .teal), ("Power", .red), ("GND", .gray)]
    var body: some View {
        HStack(spacing: 14) {
            ForEach(Array(pins.enumerated()), id: \.offset) { _, p in
                VStack(spacing: 4) { Capsule().fill(p.1).frame(width: 16, height: 26); Text(p.0).font(.system(size: 10)) }.frame(width: 36)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .overlay(Capsule().strokeBorder(.primary.opacity(0.18)))
    }
}

struct DisplayScreen: View {
    let r: PortReport
    var body: some View {
        if let d = r.display {
            VerdictBanner(v: d.verdict)
            HStack(spacing: 6) {
                Tile(icon: "display", label: "Resolution", value: d.resolution)
                Tile(icon: "clock", label: "Refresh", value: d.refresh)
                Tile(icon: "paintpalette", label: "Color", value: d.color)
            }
            if let need = d.needGbps, let have = d.haveGbps, have > 0 {
                SectionLabel("Link bandwidth")
                Bar(label: "Needed", value: need, max: Swift.max(need, have), text: "\(Int(need.rounded())) Gb/s", color: need > have ? .orange : .accentColor)
                Bar(label: "Available", value: have, max: Swift.max(need, have), text: "\(Int(have.rounded())) Gb/s", color: .green)
            }
            Chain(links: d.chain)
            SectionLabel("Modes")
            ForEach(Array(d.modes.enumerated()), id: \.offset) { _, m in
                Row(icon: m.1 ? "checkmark.circle" : "circle", title: m.0, value: m.1 ? "Active" : "", health: m.1 ? .good : .idle)
            }
        } else { Empty(icon: "display", text: "No display on this port") }
    }
}

struct CableScreen: View {
    let r: PortReport
    @State private var technical = false
    var body: some View {
        if let f = r.facts {
            HStack(spacing: 6) {
                Tile(icon: "cable.connector", label: "Type", value: f.type)
                Tile(icon: "gauge", label: "Data", value: f.data)
                Tile(icon: "bolt", label: "Current", value: f.current)
                Tile(icon: "battery.100.bolt", label: "Up to \(f.volts) V", value: "\(f.watts) W")
            }
            if f.certified != nil || f.brands != nil || f.chipMaker != nil {
                SectionLabel("Who made it")
                if let c = f.certified { Row(icon: "checkmark.seal", title: "USB-IF certified", sub: c, health: .good) }
                if let b = f.brands { Row(icon: "tag", title: "Seen sold as", sub: b) }
                if let m = f.chipMaker { Row(icon: "cpu", title: "Chip maker", sub: m) }
            }
            if !f.warnings.isEmpty {
                SectionLabel("Be cautious")
                ForEach(Array(f.warnings.enumerated()), id: \.offset) { WarningChip(text: $0.element.title).help($0.element.detail).frame(maxWidth: .infinity, alignment: .leading) }
                Text("Not proof of a fake cable.").font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if let n = r.chipNote {
            SectionLabel("No chip reading")
            Row(icon: n.icon, title: n.text)
        }
        if let c = r.chargerName {
            SectionLabel("Charger")
            Row(icon: "powerplug", title: c, sub: r.contractW.map { "Agreed \($0) W" } ?? "")
        }
        if r.magsafe { MagSafeDiagram(); SectionLabel("Reference drawing, not a measurement") }
        else if !r.pinsTop.isEmpty { PinMap(top: r.pinsTop, bottom: r.pinsBottom) }
        HStack(spacing: 6) {
            Tile(icon: "arrow.left.arrow.right", label: "Plug side", value: r.flipped.map { $0 ? "Flipped" : "Normal" } ?? "—")
            Tile(icon: "memorychip", label: "E-marker", value: r.emarker ? "Yes" : r.magsafe ? "—" : "None")
            Tile(icon: "drop", label: "Liquid", value: r.liquid.map { $0 ? "Wet!" : "Dry" } ?? "—", health: r.liquid.map { $0 ? .bad : .good } ?? .idle)
        }
        if !r.healthRows.isEmpty || r.resistance != nil {
            SectionLabel("Port health")
            ForEach(r.healthRows) { Row(icon: $0.health.symbol, title: $0.title, value: $0.value, health: $0.health) }
            if let m = r.resistance { Row(icon: "waveform.path.ecg", title: "Path resistance", sub: "Estimate while charging", value: "\(m) mΩ") }
        }
        if !r.technical.isEmpty {
            DisclosureGroup("Technical", isExpanded: $technical) {
                VStack(spacing: 3) {
                    ForEach(Array(r.technical.enumerated()), id: \.offset) { _, t in
                        HStack { Text(t.0).foregroundStyle(.secondary); Spacer(); Text(t.1).textSelection(.enabled) }
                    }
                }.font(.system(size: 11, design: .monospaced)).padding(.top, 4)
            }.font(.system(size: 12))
        }
    }
}

extension PinKind {
    var color: Color {
        switch self {
        case .power: return .red
        case .ground: return .gray
        case .usb2: return .yellow
        case .usb3: return .blue
        case .display: return .purple
        case .thunderbolt: return .green
        case .config: return .teal
        case .aux: return .orange
        case .idle: return .primary.opacity(0.12)
        }
    }
}

struct PinMap: View {
    let top: [PinInfo], bottom: [PinInfo]
    var body: some View {
        VStack(spacing: 8) {
            VStack(spacing: 3) { row(top); row(bottom) }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.primary.opacity(0.18)))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), alignment: .leading)], alignment: .leading, spacing: 3) {
                ForEach(PinKind.allCases.filter { k in (top + bottom).contains { $0.kind == k } }, id: \.self) { k in
                    HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(k.color).frame(width: 8, height: 8); Text(k.rawValue) }
                }
            }.font(.system(size: 10))
        }
    }
    func row(_ pins: [PinInfo]) -> some View {
        HStack(spacing: 2) {
            ForEach(pins) { p in
                VStack(spacing: 1) { RoundedRectangle(cornerRadius: 3).fill(p.kind.color).frame(height: 20); Text(p.id).font(.system(size: 7)).foregroundStyle(.secondary) }
                    .help("\(p.id): \(p.kind.rawValue)").accessibilityLabel("Pin \(p.id), \(p.kind.rawValue)")
            }
        }
    }
}

/// One cable at a time: its record, and the live check while it is plugged in.
struct CablesPage: View {
    @ObservedObject var store: Store
    let port: PortReport?, saved: SavedCable?
    var body: some View {
        if let c = saved {
            CableCard(c: c, store: store).id(c.id)
        } else if let r = port {
            if let c = store.cables.first(where: { $0.id == r.cable?.key }) { CableCard(c: c, store: store).id(c.id) }
            CableScreen(r: r)
        } else { Empty(icon: "cable.connector", text: "No cables seen yet") }
        if saved != nil || port?.cable != nil {
            Text("Identical models share one record").font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

struct CableCard: View {
    let c: SavedCable
    @ObservedObject var store: Store
    @State private var name = ""
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "cable.connector")
                TextField("Name", text: $name).textFieldStyle(.plain).font(.system(size: 13, weight: .semibold))
                    .onSubmit { store.rename(c.id, name) }
                Menu {
                    Button("Copy report") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(store.report(c), forType: .string) }
                    Button("Forget cable", role: .destructive) { store.delete(c.id) }
                } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
            }
            records
            HStack(spacing: 6) {
                Tile(icon: "clock", label: "Last used", value: c.lastSeen.formatted(.dateTime.day().month()))
                Tile(icon: "repeat", label: "Uses", value: "\(c.uses)")
                Tile(icon: "bolt.slash", label: "Drops", value: "\(c.drops)", health: c.drops > 0 ? .warn : .idle)
            }
            if c.drops > 1 { WarningChip(text: "Has dropped out \(c.drops) times") }
            Text("Rated \(c.rating) · data speed is measured with drives and network adapters").font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(10).modifier(Boxed())
        .onAppear { name = c.name }
    }

    /// Best figures actually seen (data moved, not the negotiated link): since plugged in, over 30 days, ever.
    private var records: some View {
        let columns = [store.sessions[c.id].flatMap { s in store.reports.contains { $0.active && $0.cable?.key == c.id } ? s : nil } ?? Peaks(), c.month(), c.lifetime]
        return Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 3) {
            GridRow {
                Text("Best").gridColumnAlignment(.leading)
                ForEach(["Session", "30 days", "Lifetime"], id: \.self) { Text($0).frame(maxWidth: .infinity, alignment: .trailing) }
            }.foregroundStyle(.secondary)
            line("Data speed", columns.map { $0.copy > 0 ? speed($0.copy) : "—" })
            line("Power", columns.map { $0.watts > 0 ? "\($0.watts) W" : "—" })
        }.font(.system(size: 11)).monospacedDigit()
    }
    private func line(_ title: String, _ values: [String]) -> some View {
        GridRow {
            Text(title)
            ForEach(Array(values.enumerated()), id: \.offset) { Text($0.element).fontWeight(.semibold) }
        }
    }
}

struct PanelView: View {
    @ObservedObject var store: Store
    var open: (Screen, Int?) -> Void
    var body: some View {
        VStack(spacing: 6) {
            HStack { Text("🍜 BadNoodle").font(.system(size: 14, weight: .semibold)); Spacer() }
            ForEach(store.reports) { r in
                Button { open(r.sd ? .sd : r.display != nil ? .display : r.powerIn != nil ? .power : .link, r.id) } label: {
                    Row(icon: r.active ? r.icon : "circle.dashed", title: r.place, sub: r.active ? r.subtitle : "",
                        value: r.active ? r.headline : "Empty", health: r.health)
                }.buttonStyle(Tap(radius: 10)).disabled(!r.active)
            }
            if store.reports.isEmpty { Empty(icon: "questionmark.circle", text: "No USB-C ports found").padding(.bottom, 40) }
            HStack(spacing: 6) {
                button("Power", "bolt.fill") { open(.power, nil) }
                button("Cables", "cable.connector") { open(.cable, nil) }
                button("Settings", "gearshape") { open(.settings, nil) }
            }.padding(.top, 4)
        }
        .padding(12).frame(width: 330)
    }
    func button(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: icon).frame(maxWidth: .infinity) }
    }
}
