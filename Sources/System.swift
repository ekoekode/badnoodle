import Foundation
import IOKit
import WhatCableCore

let german = Locale.preferredLanguages.first?.hasPrefix("de") ?? false
func L(_ de: String, _ en: String) -> String { german ? de : en }

/// What the WhatCable engine does not read: port position, drive names and the SD slot.
struct SDCard { var number: Int; var active: Bool; var uuid: String; var mbs: Double?; var mode: String; var name: String; var volumes: [String] }
struct SystemExtras {
    var locations: [String: String] = [:]       // "Port-USB-C@1" -> "left-back"
    var volumes: [UInt32: [String]] = [:]       // USB locationID -> mounted drive names
    var sd: [SDCard] = []
    var pcie: [String: [String]] = [:]          // "apciec1" -> drives on that Thunderbolt PCIe link

    static func read() -> SystemExtras {
        var x = SystemExtras()
        let m = mounts()
        each("IOPort") { e in
            guard let d = prop(e, "Description") as? String else { return }
            if d.hasPrefix("Port-SD") { x.sd.append(sd(e, m)) }
            else if d.hasPrefix("Port-USB-C@") { x.locations[d] = location(e) }
        }
        if !m.isEmpty {
            each("IOMedia") { e in
                guard let b = prop(e, "BSD Name") as? String, let v = m[b], let root = pcieRoot(e),
                      x.pcie[root]?.contains(v) != true else { return }
                x.pcie[root, default: []].append(v)
            }
            each("IOUSBHostDevice") { e in
                guard let l = (prop(e, "locationID") as? NSNumber)?.uint32Value else { return }
                let v = volumes(e, m)
                if !v.isEmpty { x.volumes[l] = v }
            }
        }
        return x
    }

    static func prop(_ e: io_registry_entry_t, _ k: String) -> Any? {
        IORegistryEntryCreateCFProperty(e, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
    static func each(_ cls: String, _ f: (io_registry_entry_t) -> Void) {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(cls), &it) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(it) }
        while case let e = IOIteratorNext(it), e != 0 { f(e); IOObjectRelease(e) }
    }
    /// The Thunderbolt PCIe bridge ("apciecN") a disk hangs under, if any.
    private static func pcieRoot(_ e: io_registry_entry_t) -> String? {
        var node = e
        IOObjectRetain(node)
        for _ in 0..<40 {
            var name = [CChar](repeating: 0, count: 128)
            IORegistryEntryGetName(node, &name)
            let n = String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if n.hasPrefix("apciec"), n.dropFirst(6).allSatisfy(\.isNumber) { IOObjectRelease(node); return n }
            var up: io_registry_entry_t = 0
            let ok = IORegistryEntryGetParentEntry(node, kIOServicePlane, &up) == KERN_SUCCESS
            IOObjectRelease(node)
            guard ok else { return nil }
            node = up
        }
        IOObjectRelease(node)
        return nil
    }
    private static func mounts() -> [String: String] {
        var p: UnsafeMutablePointer<statfs>?
        let n = getmntinfo(&p, MNT_NOWAIT)
        var r: [String: String] = [:]
        for i in 0..<Int(n) {
            var s = p![i]
            let from = withUnsafeBytes(of: &s.f_mntfromname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            let on = withUnsafeBytes(of: &s.f_mntonname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            if on.hasPrefix("/Volumes/") { r[(from as NSString).lastPathComponent] = (on as NSString).lastPathComponent }
        }
        return r
    }
    /// Only drives under this device; deeper USB devices (behind hubs) count on their own.
    private static func volumes(_ e: io_registry_entry_t, _ m: [String: String]) -> [String] {
        var out: [String] = []
        func walk(_ e: io_registry_entry_t) {
            var it: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(e, kIOServicePlane, &it) == KERN_SUCCESS else { return }
            defer { IOObjectRelease(it) }
            while case let c = IOIteratorNext(it), c != 0 {
                if IOObjectConformsTo(c, "IOUSBHostDevice") == 0 {
                    if IOObjectConformsTo(c, "IOMedia") != 0, let b = prop(c, "BSD Name") as? String, let v = m[b], !out.contains(v) { out.append(v) }
                    walk(c)
                }
                IOObjectRelease(c)
            }
        }
        walk(e); return out
    }
    /// Apple stores the enclosure position in the port's parent node.
    private static func location(_ e: io_registry_entry_t) -> String {
        let o = IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
        guard let d = IORegistryEntrySearchCFProperty(e, kIOServicePlane, "port-location" as CFString, kCFAllocatorDefault, o) as? Data else { return "" }
        return String(decoding: d.prefix { $0 != 0 }, as: UTF8.self).lowercased()
    }
    /// Built-in SD slot. Old card values remain when no card is present, so read only while connected.
    private static func sd(_ e: io_registry_entry_t, _ m: [String: String]) -> SDCard {
        var c = SDCard(number: (prop(e, "PortNumber") as? NSNumber)?.intValue ?? 1, active: false,
                       uuid: prop(e, "ConnectionUUID") as? String ?? "", mbs: nil, mode: "", name: L("SD-Karte", "SD card"), volumes: [])
        c.active = (prop(e, "ConnectionActive") as? Bool ?? false) && (prop(e, "Card Present") as? Bool ?? false)
        guard c.active, let mhz = (prop(e, "Calculated Clock Frequency (MHz)") as? NSNumber)?.doubleValue, mhz > 0 else { return c }
        let width = (prop(e, "Bus Width") as? NSNumber)?.doubleValue ?? 4
        c.mode = (prop(e, "Speed Mode") as? String ?? "").replacingOccurrences(of: "UHS: ", with: "")
        // MB/s = clock × data lines / 8; DDR transfers data twice per clock.
        c.mbs = mhz * width / 8 * (c.mode.contains("DDR") ? 2 : 1)
        if let n = (prop(e, "Card Characteristics") as? [String: Any])?["Product Name"] as? String { c.name = "SD \(n)" }
        c.volumes = volumes(e, m)
        return c
    }
}

/// Link speed, copy time and device-path helpers.
enum Link {
    static func bps(_ d: USBDevice) -> Double? {
        if let s = d.rawProperties["UsbLinkSpeed"].flatMap(Double.init), s > 0 { return s }
        guard let r = d.speedRaw, r <= 5 else { return nil }
        return [1.5e6, 1.2e7, 4.8e8, 5e9, 1e10, 2e10][Int(r)]
    }
    /// locationID = bus byte, then one nibble per hub port. a is above d if its path is a prefix of d's.
    static func above(_ a: UInt32, _ d: UInt32) -> Bool {
        guard a >> 24 == d >> 24 else { return false }
        var depth = 0
        while depth < 6, (a >> (20 - 4 * UInt32(depth))) & 0xF != 0 { depth += 1 }
        guard depth > 0 else { return false }
        let mask: UInt32 = 0xFF00_0000 | (0x00FF_FFFF & ~(0x00FF_FFFF >> (4 * UInt32(depth))))
        return a & mask == d & mask && (d >> (20 - 4 * UInt32(depth))) & 0xF != 0
    }
    /// Approximate maximum MB/s after protocol overhead.
    static func realMBs(_ bps: Double) -> Double {
        switch bps { case 2e10...: return 2000; case 1e10...: return 1000; case 5e9...: return 430
        case 4e8...: return 40; default: return bps / 8e6 * 0.7 }
    }
}
func duration(_ s: Double) -> String {
    s < 90 ? "\(Int(s)) s" : s < 5400 ? "\(Int((s / 60).rounded())) min" : String(format: "%.1f h", s / 3600)
}
