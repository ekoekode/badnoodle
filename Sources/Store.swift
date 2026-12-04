import Foundation
import AppKit

struct PowerPoint: Identifiable { var id: Date { time }; var time: Date; var watts: Double }
struct PowerEvent: Identifiable { var id = UUID(); var time: Date; var title: String; var value: String; var health: Health }

/// Best figures seen over some stretch of time: link in Gb/s, copy speed in MB/s, power in W.
struct Peaks: Codable {
    var link = 0.0, copy = 0.0, watts = 0
    mutating func take(_ o: Peaks) { link = max(link, o.link); copy = max(copy, o.copy); watts = max(watts, o.watts) }
}
struct Day: Codable { var date: Date; var peaks: Peaks }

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
    var best: Peaks?            // lifetime; optional so older files still load
    var days: [Day]?            // one entry per day, last 30 days

    var lifetime: Peaks {
        var p = best ?? Peaks()
        p.take(Peaks(link: speeds.max() ?? 0, watts: peakW))
        return p
    }
    func month(_ now: Date = Date()) -> Peaks {
        (days ?? []).filter { now.timeIntervalSince($0.date) < 30 * 86400 }.reduce(into: Peaks()) { $0.take($1.peaks) }
    }
}

/// What the screens observe. Power samples live in memory; saved cables in one JSON file.
@MainActor final class Store: ObservableObject {
    @Published var reports: [PortReport] = []
    @Published var series: [Int: [PowerPoint]] = [:]
    @Published var events: [Int: [PowerEvent]] = [:]
    @Published var cables: [SavedCable] = []
    @Published var traffic: [Int: [TrafficPoint]] = [:]
    @Published var top: [Int: Double] = [:]         // port -> highest MB/s since plugged in
    @Published var sessions: [String: Peaks] = [:]  // cable key -> since it was plugged in
    private var counters: (time: Date, all: [String: Counter]) = (.distantPast, [:])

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
    @discardableResult func update(_ new: [PortReport], counters read: [String: Counter] = [:], now: Date = Date()) -> [PortReport] {
        var out = new
        for (i, r) in new.enumerated() {
            sample(r, now)
            measure(r, read, now)
            track(r, now)
            out[i].flaps = ports[r.id]?.flaps.filter { now.timeIntervalSince($0) < 600 }.count ?? 0
        }
        // A port that vanished altogether (HDMI can) counts as unplugged.
        for (n, p) in ports where p.active && !new.contains(where: { $0.id == n }) { unplug(n, now) }
        started = true
        counters = (now, read)
        reports = out
        return out
    }

    private func measure(_ r: PortReport, _ new: [String: Counter], _ now: Date) {
        guard r.active else { traffic[r.id] = nil; top[r.id] = nil; return }
        let gap = now.timeIntervalSince(counters.time)
        var point: TrafficPoint?
        if let d = r.demoRate { point = TrafficPoint(time: now, read: d.read, write: d.write) }
        // Two readings close together make a speed; after a long pause the average would say little.
        else if gap > 0.3, gap < 65 {
            let keys = r.trafficKeys.filter { new[$0] != nil && counters.all[$0] != nil }
            if !keys.isEmpty {
                var p = TrafficPoint(time: now, read: 0, write: 0)
                for k in keys {
                    let a = counters.all[k]!, b = new[k]!
                    p.read += Traffic.rate(a.read, b.read, wraps: b.wraps, seconds: gap)
                    p.write += Traffic.rate(a.written, b.written, wraps: b.wraps, seconds: gap)
                }
                point = p
            }
        }
        guard let point else { return }
        top[r.id] = max(top[r.id] ?? 0, point.read, point.write)
        traffic[r.id] = ((traffic[r.id] ?? []) + [point]).filter { now.timeIntervalSince($0.time) <= 120 }
    }
    /// Data is moving: worth looking every second so the real peak is caught.
    func busy(_ now: Date = Date()) -> Bool {
        traffic.values.contains { t in t.last.map { now.timeIntervalSince($0.time) < 15 && max($0.read, $0.write) > 5 } ?? false }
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
            if p.before != id.key { sessions[id.key] = Peaks() }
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
        let seen = Peaks(link: r.gbps ?? 0, copy: traffic[r.id]?.last.map { $0.time == now ? max($0.read, $0.write) : 0 } ?? 0,
                         watts: max(r.contractW ?? 0, Int((r.powerIn?.watts ?? r.powerOut?.watts ?? 0).rounded())))
        sessions[key, default: Peaks()].take(seen)
        var life = c.lifetime; life.take(seen)
        var days = (c.days ?? []).filter { now.timeIntervalSince($0.date) < 30 * 86400 }
        if let d = days.indices.last, Calendar.current.isDate(days[d].date, inSameDayAs: now) { days[d].peaks.take(seen) }
        else { days.append(Day(date: now, peaks: seen)) }
        // Saved when a link or power record improves; copy speed alone waits for the minute tick.
        let better = life.link != c.lifetime.link || life.watts != c.lifetime.watts || life.copy > c.lifetime.copy * 1.1
        c.best = life; c.days = days
        let changed = better || c.peakW != cables[i].peakW || c.rating != cables[i].rating || c.speeds != cables[i].speeds
        if changed || now.timeIntervalSince(c.lastSeen) > 60 { c.lastSeen = now; cables[i] = c; save() }
        else { cables[i] = c }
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
        Lifetime: data \(Int(c.lifetime.copy)) MB/s, power \(c.lifetime.watts) W (best link negotiated \(c.lifetime.link) Gb/s)
        Last 30 days: data \(Int(c.month().copy)) MB/s, power \(c.month().watts) W
        Negotiated link per use (Gb/s): \(c.speeds.map { String($0) }.joined(separator: ", "))
        """
    }
    private func save() {
        guard let file else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(cables).write(to: file, options: .atomic)
    }
}
