import SwiftUI
import Charts
import AppKit

enum Screen: String, CaseIterable, Identifiable {
    case link = "Link", power = "Power", display = "Display", cable = "Cable check", cables = "My cables", settings = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .link: return "point.3.connected.trianglepath.dotted"
        case .power: return "chart.line.uptrend.xyaxis"
        case .display: return "display"
        case .cable: return "stethoscope"
        case .cables: return "cable.connector"
        case .settings: return "gearshape"
        }
    }
}

@MainActor final class Route: ObservableObject {
    @Published var screen = Screen.link
    @Published var port: Int?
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
    var active: [PortReport] { store.reports.filter(\.active) }
    var current: PortReport? { active.first { $0.id == route.port } ?? active.first }

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 10) {
            Picker("Screen", selection: $route.screen) {
                ForEach(Screen.allCases) { Image(systemName: $0.icon).help($0.rawValue).accessibilityLabel($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            HStack {
                Text(route.screen.rawValue).font(.system(size: 17, weight: .bold))
                Spacer()
                if route.screen != .cables && route.screen != .settings && !active.isEmpty {
                    Picker("Port", selection: Binding(get: { current?.id ?? 0 }, set: { route.port = $0 })) {
                        ForEach(active) { Text($0.place).tag($0.id) }
                    }.labelsHidden().fixedSize()
                }
            }
            }.tall("head")
            ScrollView {
                VStack(spacing: 8) {
                    if route.screen == .cables { CablesScreen(store: store) }
                    else if route.screen == .settings { SettingsScreen() }
                    else if let r = current {
                        switch route.screen {
                        case .link: LinkScreen(r: r, store: store)
                        case .power: PowerScreen(r: r, store: store)
                        case .display: DisplayScreen(r: r)
                        default: CableScreen(r: r)
                        }
                    } else { Empty(icon: "powerplug", text: "Nothing plugged in") }
                }.padding(.bottom, 8).tall("body")
            }
        }
        .padding(14).frame(width: 380).frame(maxHeight: .infinity, alignment: .top)
        // 14 padding above and below, 10 between the header and the content.
        .onPreferenceChange(Tall.self) { h in if let a = h["head"], let b = h["body"] { route.fit(a + b + 38) } }
    }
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
    var body: some View {
        VerdictBanner(v: r.dataVerdict ?? r.powerVerdict ?? Verdict(health: r.health, title: r.headline, sub: r.subtitle))
        if !r.dataChain.isEmpty { SectionLabel("Data"); Chain(links: r.dataChain) }
        if let now = r.copyNow, let best = r.copyBest, now > 0 {
            SectionLabel("Time to copy 100 GB (estimate)")
            bar("Now", now, now, .orange)
            bar("Better cable", best, now, .green)
        }
        if !r.powerChain.isEmpty {
            SectionLabel("Power")
            if r.dataVerdict != nil, let v = r.powerVerdict, v.health == .warn { VerdictBanner(v: v) }
            Chain(links: r.powerChain)
        }
        if !r.devices.isEmpty {
            SectionLabel("Devices")
            ForEach(Array(r.devices.enumerated()), id: \.offset) { i, d in
                Row(icon: "externaldrive", title: d.0, sub: [d.1, i < r.deviceInfo.count ? r.deviceInfo[i] : ""].filter { !$0.isEmpty }.joined(separator: " · "))
            }
        }
        if let c = r.cable {
            SectionLabel("Cable chip")
            Row(icon: "cable.connector", title: c.maker, sub: c.rating)
            if !store.isSaved(c) { Button("Save this cable") { store.add(c, port: r.id) }.frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
    func bar(_ label: String, _ s: Double, _ max: Double, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.system(size: 11)).frame(width: 76, alignment: .leading)
            GeometryReader { g in Capsule().fill(color).frame(width: Swift.max(6, g.size.width * s / max)) }.frame(height: 8)
            Text(duration(s)).font(.system(size: 11, weight: .semibold)).monospacedDigit().frame(width: 52, alignment: .trailing)
        }
    }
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
                Chart(points) { p in
                    AreaMark(x: .value("Time", p.time), y: .value("Watts", p.watts)).foregroundStyle(Color.accentColor.opacity(0.15))
                    LineMark(x: .value("Time", p.time), y: .value("Watts", p.watts))
                }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
                .frame(height: 140).accessibilityLabel("Power over the last two minutes")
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
                ProgressView(value: min(need, have), total: have).tint(need > have ? .orange : .accentColor)
                Text("\(Int(need.rounded())) of \(Int(have.rounded())) Gb/s needed").font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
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

struct CablesScreen: View {
    @ObservedObject var store: Store
    var body: some View {
        ForEach(store.reports.filter { $0.active && $0.cable.map { !store.isSaved($0) } ?? false }) { r in
            HStack {
                Row(icon: "plus.circle", title: "Cable on \(r.place)", sub: r.cable!.rating)
                Button("Save") { store.add(r.cable!, port: r.id) }
            }
        }
        if store.cables.isEmpty { Empty(icon: "cable.connector", text: "No saved cables yet") }
        ForEach(store.cables) { CableCard(c: $0, store: store) }
        if !store.cables.isEmpty { Text("Identical models share one record").font(.system(size: 11)).foregroundStyle(.secondary) }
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
            if c.speeds.contains(where: { $0 > 0 }) {
                Chart(Array(c.speeds.enumerated()), id: \.offset) { BarMark(x: .value("Use", String($0.offset + 1)), y: .value("Gb/s", $0.element)) }
                    .chartXAxis(.hidden).frame(height: 44).accessibilityLabel("Best speed per use")
            }
            HStack(spacing: 6) {
                Tile(icon: "clock", label: "Last used", value: c.lastSeen.formatted(.dateTime.day().month()))
                Tile(icon: "repeat", label: "Uses", value: "\(c.uses)")
                Tile(icon: "bolt.slash", label: "Drops", value: "\(c.drops)", health: c.drops > 0 ? .warn : .idle)
                Tile(icon: "bolt", label: "Peak", value: c.peakW > 0 ? "\(c.peakW) W" : "—")
            }
            Text(c.rating).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(10).modifier(Boxed())
        .onAppear { name = c.name }
    }
}

struct PanelView: View {
    @ObservedObject var store: Store
    var open: (Screen, Int?) -> Void
    var body: some View {
        VStack(spacing: 6) {
            HStack { Text("🍜 BadNoodle").font(.system(size: 14, weight: .semibold)); Spacer() }
            ForEach(store.reports) { r in
                Button { open(r.display != nil ? .display : r.powerIn != nil ? .power : .link, r.id) } label: {
                    Row(icon: r.active ? r.icon : "circle.dashed", title: r.place, sub: r.active ? r.subtitle : "",
                        value: r.active ? r.headline : "Empty", health: r.health)
                }.buttonStyle(Tap(radius: 10)).disabled(!r.active)
            }
            if store.reports.isEmpty { Empty(icon: "questionmark.circle", text: "No USB-C ports found").padding(.bottom, 40) }
            HStack(spacing: 6) {
                button("Power", "chart.line.uptrend.xyaxis") { open(.power, nil) }
                button("Cables", "cable.connector") { open(.cables, nil) }
                button("Settings", "gearshape") { open(.settings, nil) }
            }.padding(.top, 4)
        }
        .padding(12).frame(width: 330)
    }
    func button(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: icon).frame(maxWidth: .infinity) }
    }
}
