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
    private var using: [Int: String] = [:]          // port -> cable key currently plugged
    private var unplugged: [Int: (String, Date)] = [:]

    init(persist: Bool = true) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("BadNoodle")
        file = persist ? dir?.appendingPathComponent("cables.json") : nil
        if let file, let d = try? Data(contentsOf: file), let c = try? JSONDecoder().decode([SavedCable].self, from: d) { cables = c }
    }

    func update(_ new: [PortReport], now: Date = Date()) {
        for r in new {
            sample(r, now)
            track(r, now)
        }
        reports = new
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

    /// Only cables the user saved are followed.
    private func track(_ r: PortReport, _ now: Date) {
        let key = r.active ? r.cable?.key : nil
        if using[r.id] != key {
            if let gone = using[r.id] { unplugged[r.id] = (gone, now) }
            using[r.id] = key
            if let key, let i = cables.firstIndex(where: { $0.id == key }) {
                // Back on the same port within 5 s counts as a dropout, not a new use.
                if let u = unplugged[r.id], u.0 == key, now.timeIntervalSince(u.1) < 5 { cables[i].drops += 1 }
                else { cables[i].uses += 1; cables[i].speeds = Array((cables[i].speeds + [0]).suffix(20)) }
                save()
            }
        }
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
    func add(_ c: CableID, port: Int) {
        guard !isSaved(c) else { return }
        cables.insert(SavedCable(id: c.key, name: "\(c.maker) cable", maker: c.maker, rating: c.rating, firstSeen: Date(), lastSeen: Date(), uses: 1), at: 0)
        using[port] = c.key
        save()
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
