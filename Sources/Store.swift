import Foundation
import AppKit

struct PowerPoint: Identifiable { var id: Date { time }; var time: Date; var watts: Double }
struct PowerEvent: Identifiable { var id = UUID(); var time: Date; var title: String; var value: String; var health: Health }

struct SavedCable: Codable, Identifiable {
    var id: String
    var name: String
    var maker: String
    var rating: String
    var firstSeen: Date
    var lastSeen: Date
    var uses = 0
    var drops = 0
    var peakW = 0
    var speeds: [Double] = []   // best speed of each use, Gb/s (last 20)
}

/// What the screens observe. Power samples live in memory; saved cables in one JSON file.
@MainActor final class Store: ObservableObject {
    @Published var reports: [PortReport] = []
    @Published var series: [Int: [PowerPoint]] = [:]
    @Published var events: [Int: [PowerEvent]] = [:]
    @Published var cables: [SavedCable] = []

    private let file: URL?
    let logFile: URL?
    private struct Port { var place = "", uuid = "", active = false; var key: String?; var before: String?; var gone: Date?; var flaps: [Date] = [] }
    private var ports: [Int: Port] = [:]
    private var started = false                     // what is plugged in at launch is not a new connection
    private var quietUntil = Date.distantPast       // after sleep, ports come back on their own

    init(persist: Bool = true) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("BadNoodle")
        file = persist ? dir?.appendingPathComponent("cables.json") : nil
        logFile = persist ? dir?.appendingPathComponent("connections.log") : nil
        if let file, let d = try? Data(contentsOf: file), let c = try? JSONDecoder().decode([SavedCable].self, from: d) { cables = c }
    }
    func woke() { quietUntil = Date().addingTimeInterval(10) }

    /// Returns the reports with each port's recent quick reconnects filled in.
    @discardableResult func update(_ new: [PortReport], now: Date = Date()) -> [PortReport] {
        var out = new
        for (i, r) in new.enumerated() {
            sample(r, now)
            track(r, now)
            out[i].flaps = ports[r.id]?.flaps.filter { now.timeIntervalSince($0) < 600 }.count ?? 0
        }
        // A port that vanished altogether (HDMI can) counts as unplugged.
        for (n, p) in ports where p.active && !new.contains(where: { $0.id == n }) { unplug(n, now) }
        started = true
        reports = out
        return out
    }

    private func sample(_ r: PortReport, _ now: Date) {
        let old = reports.first { $0.id == r.id }
        if r.active, old?.active == false, let w = r.contractW { log(r.id, PowerEvent(time: now, title: "Charger connected", value: "\(w) W", health: .good)) }
        guard let flow = r.powerIn ?? r.powerOut, flow.live else { if !r.active { series[r.id] = nil }; return }
        var s = series[r.id] ?? []
        // A dip: below 75 % of the recent average, logged once.
        let recent = s.suffix(10)
        if recent.count == 10 {
            let avg = recent.map(\.watts).reduce(0, +) / 10
            if avg > 5, flow.watts < avg * 0.75, (s.last?.watts ?? 0) >= avg * 0.75 {
                log(r.id, PowerEvent(time: now, title: "Power dipped", value: "−\(Int((avg - flow.watts).rounded())) W", health: .warn))
            }
        }
        s.append(PowerPoint(time: now, watts: flow.watts))
        s.removeAll { now.timeIntervalSince($0.time) > 120 }
        series[r.id] = s
    }
    private func log(_ port: Int, _ e: PowerEvent) { events[port] = Array(([e] + (events[port] ?? [])).prefix(20)) }

    private func unplug(_ n: Int, _ now: Date) {
        ports[n]?.active = false; ports[n]?.gone = now
        write(now, ports[n]?.place ?? "", "Disconnected")
    }
    /// Every connection is logged and every cable with a chip is remembered.
    private func track(_ r: PortReport, _ now: Date) {
        var p = ports[r.id] ?? Port()
        p.place = r.place
        if r.active, !p.active || p.uuid != r.uuid {
            // Back within 5 s, or swapped between two reads: a quick reconnect.
            let quick = started && now > quietUntil && (p.active || p.gone.map { now.timeIntervalSince($0) < 5 } == true)
            let last = p.key ?? p.before
            if quick {
                p.flaps = p.flaps.filter { now.timeIntervalSince($0) < 600 } + [now]
                if let i = cables.firstIndex(where: { $0.id == last }) { cables[i].drops += 1; save() }
                log(r.id, PowerEvent(time: now, title: "Quick reconnect", value: "", health: .warn))
            }
            if started { write(now, r.place, quick ? "Quick reconnect" : "Connected", cables.first { quick && $0.id == last }?.name ?? "") }
            p.active = true; p.uuid = r.uuid; p.key = nil; p.before = quick ? last : nil
        } else if !r.active, p.active {
            ports[r.id] = p; unplug(r.id, now); return
        }
        // The chip is read a few seconds after plugging in.
        if r.active, let id = r.cable, p.key != id.key {
            p.key = id.key
            if let i = cables.firstIndex(where: { $0.id == id.key }) {
                if p.before != id.key { cables[i].uses += 1; cables[i].speeds = Array((cables[i].speeds + [0]).suffix(20)); save() }
            } else { add(id, now: now) }
            write(now, r.place, "Cable", "\(cables.first { $0.id == id.key }?.name ?? id.maker), \(id.rating)")
        }
        ports[r.id] = p
        let key = r.active ? p.key : nil
        guard let key, let i = cables.firstIndex(where: { $0.id == key }) else { return }
        var c = cables[i]
        if let id = r.cable, id.proved { c.rating = id.rating }
        c.peakW = max(c.peakW, r.contractW ?? 0)
        if let g = r.gbps {
            if c.speeds.isEmpty { c.speeds = [g] } else { c.speeds[c.speeds.count - 1] = max(c.speeds.last!, g) }
        }
        let changed = c.peakW != cables[i].peakW || c.rating != cables[i].rating || c.speeds != cables[i].speeds
        if changed || now.timeIntervalSince(c.lastSeen) > 60 { c.lastSeen = now; cables[i] = c; save() }
    }

    func isSaved(_ c: CableID) -> Bool { cables.contains { $0.id == c.key } }
    private func add(_ c: CableID, now: Date) {
        cables.insert(SavedCable(id: c.key, name: "\(c.maker) cable", maker: c.maker, rating: c.rating, firstSeen: now, lastSeen: now, uses: 1), at: 0)
        save()
    }
    /// One tab-separated line per event; at 1 MB the file is set aside and a new one started.
    private func write(_ now: Date, _ place: String, _ event: String, _ detail: String = "") {
        guard let logFile else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: logFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let size = (try? fm.attributesOfItem(atPath: logFile.path))?[.size] as? Int, size > 1_000_000 {
            let old = logFile.deletingLastPathComponent().appendingPathComponent("connections.old.log")
            try? fm.removeItem(at: old); try? fm.moveItem(at: logFile, to: old)
        }
        if !fm.fileExists(atPath: logFile.path) { fm.createFile(atPath: logFile.path, contents: nil) }
        guard let h = try? FileHandle(forWritingTo: logFile) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd()
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        try? h.write(contentsOf: Data("\(f.string(from: now))\t\(place)\t\(event)\t\(detail)\n".utf8))
    }
    func rename(_ id: String, _ name: String) { if let i = cables.firstIndex(where: { $0.id == id }) { cables[i].name = name; save() } }
    func delete(_ id: String) { cables.removeAll { $0.id == id }; save() }
    func report(_ c: SavedCable) -> String {
        let f = ISO8601DateFormatter()
        return """
        \(c.name) (\(c.maker))
        Chip rating: \(c.rating)
        First seen: \(f.string(from: c.firstSeen))
        Last seen: \(f.string(from: c.lastSeen))
        Uses: \(c.uses)  Dropouts: \(c.drops)  Peak power: \(c.peakW) W
        Best speed per use (Gb/s): \(c.speeds.map { String($0) }.joined(separator: ", "))
        """
    }
    private func save() {
        guard let file else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(cables).write(to: file, options: .atomic)
    }
}
