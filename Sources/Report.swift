import Foundation

/// Everything the screens draw. Built from hardware (Engine) or from sample data (Sample),
/// so every screen can be checked on a Mac without USB-C ports.
enum Health: String, Codable { case good, warn, bad, idle }

struct ChainLink: Identifiable {
    var id: String { label }
    var icon: String
    var label: String
    var value: String
    var weak = false
    var unknown = false     // cannot be read; drawn dashed
    var caps: CableCaps?    // cable box only: charge and data marks
}

struct CableCaps { var charge: Bool; var data: Bool }

/// What the cable's chip says about itself. Only filled when the chip was read.
struct CableFacts {
    var type: String        // Passive or Active
    var data: String
    var current: String
    var watts: Int
    var volts: Int
    var certified: String?
    var brands: String?
    var chipMaker: String?
    var warnings: [(title: String, detail: String)] = []
}

/// Why there are no cable details, in a few words.
struct ChipNote { var icon: String; var text: String; var reading = false }

/// One line of the Thunderbolt tree on the large card.
struct TreeRow {
    var depth: Int
    var icon: String
    var name: String
    var value = ""
    var loc: UInt32?            // USB position, to look up more about the device
    var info = ""
    var warn = false
}

struct Verdict {
    var health: Health
    var title: String
    var sub: String
}

struct PowerFlow {
    var watts: Double
    var live: Bool          // measured now; otherwise the agreed limit
    var volts: Double?
    var amps: Double?
}

struct PDOffer: Identifiable {
    var id: String { "\(volts)-\(watts)" }
    var volts: Double
    var watts: Int
    var active: Bool
}

struct DisplayReport {
    var name: String
    var verdict: Verdict
    var resolution: String
    var refresh: String
    var color: String
    var needGbps: Double?
    var haveGbps: Double?
    var chain: [ChainLink]
    var modes: [(String, Bool)]     // label, active
    var top = ""                    // the screen's best mode, for diagnostics
}

enum PinKind: String, CaseIterable {
    case power = "Power", ground = "Ground", usb2 = "USB 2", usb3 = "USB 3", display = "Display", thunderbolt = "Thunderbolt", config = "Config", aux = "Aux", idle = "Idle"
}

struct PinInfo: Identifiable { var id: String; var kind: PinKind }

struct HealthRow: Identifiable {
    var id: String { title }
    var title: String
    var value: String
    var health: Health
}

struct CableID: Equatable {
    var key: String         // vendor, product and capability word from the cable's chip
    var maker: String
    var rating: String
    var curated = false     // listed in the engine's cable database
    var proved = false      // rating raised by what a live link carried
}

struct PortReport: Identifiable {
    var id: Int             // port number (MagSafe = 100+n, SD = 200+n)
    var place: String
    var magsafe = false
    var active = false
    var location = ""           // e.g. left-back, right, magsafe, sd; empty = unknown
    var uuid = ""               // changes with every new connection
    var flaps = 0               // quick reconnects in the last 10 minutes
    var trafficKeys: [String] = []  // where byte counts for this port come from
    var allowMBs: Double?       // about the most the link can copy
    var demoRate: (read: Double, write: Double)?    // sample data only
    var sd = false
    var sdCard: SDCard?
    var volts: Double?
    var slowCharger = false
    var cableKnown = false
    var hdmi = false
    var facts: CableFacts?
    var chipNote: ChipNote?
    var chargerName: String?
    var thunderbolt = false
    var tree: [TreeRow] = []
    var hubTree: [TreeRow] = []  // USB devices behind hubs, when there is no Thunderbolt tree
    var copyName = ""           // drive the copy time belongs to, when it is not obvious
    var headline = "Empty"
    var subtitle = ""
    var health = Health.idle
    var icon = "cable.connector"
    var powerIn: PowerFlow?     // into the Mac
    var powerOut: PowerFlow?    // out to a device
    var contractW: Int?
    var offers: [PDOffer] = []
    var volumes: [String] = []
    var devices: [(String, String)] = []
    var deviceInfo: [String] = []   // a few more words per device, same order
    var dataVerdict: Verdict?
    var dataChain: [ChainLink] = []
    var copyNow: Double?        // seconds for 100 GB
    var copyBest: Double?
    var powerVerdict: Verdict?
    var powerChain: [ChainLink] = []
    var display: DisplayReport?
    var pinsTop: [PinInfo] = []
    var pinsBottom: [PinInfo] = []
    var flipped: Bool?
    var emarker = false
    var liquid: Bool?
    var healthRows: [HealthRow] = []
    var resistance: Int?
    var cable: CableID?
    var gbps: Double?
    var technical: [(String, String)] = []

    /// Shown while power negotiation is still running.
    func detecting() -> PortReport {
        var r = self
        r.contractW = nil; r.powerIn = nil; r.powerChain = []; r.health = .idle; r.icon = "cable.connector"
        r.headline = L("Erkenne …", "Detecting …"); r.subtitle = ""
        return r
    }
}

enum Fmt {
    static func watts(_ w: Double) -> String { w < 10 ? String(format: "%.1f W", w) : "\(Int(w.rounded())) W" }
    static func gbps(_ g: Double) -> String { g < 1 ? "\(Int((g * 1000).rounded())) Mb/s" : "\(g == g.rounded() ? String(Int(g)) : String(format: "%.1f", g)) Gb/s" }
    static func short(_ g: Double) -> String { g < 1 ? "\(Int((g * 1000).rounded()))M" : "\(Int(g.rounded()))G" }
}
