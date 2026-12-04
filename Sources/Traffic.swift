import Foundation
import IOKit

/// Bytes moved so far. Keys: "usb:<locationID>" or "pci:<apciecN>".
struct Counter { var read: UInt64 = 0, written: UInt64 = 0; var wraps = false }
struct TrafficPoint: Identifiable { var id: Date { time }; var time: Date; var read: Double; var write: Double }   // MB/s

/// Drives and network adapters are the devices macOS keeps byte counts for.
enum Traffic {
    static func read() -> [String: Counter] {
        var out: [String: Counter] = [:]
        let net = interfaces()
        SystemExtras.each("IOUSBHostDevice") { e in
            guard let l = (SystemExtras.prop(e, "locationID") as? NSNumber)?.uint32Value else { return }
            // Only what is under this device; deeper USB devices count on their own.
            func walk(_ e: io_registry_entry_t) {
                var it: io_iterator_t = 0
                guard IORegistryEntryGetChildIterator(e, kIOServicePlane, &it) == KERN_SUCCESS else { return }
                defer { IOObjectRelease(it) }
                while case let c = IOIteratorNext(it), c != 0 {
                    if IOObjectConformsTo(c, "IOUSBHostDevice") == 0 {
                        if let d = disk(c) { add(&out, "usb:\(l)", d) }
                        if IOObjectConformsTo(c, "IONetworkInterface") != 0, let b = SystemExtras.prop(c, "BSD Name") as? String, let n = net[b] { add(&out, "usb:\(l)", n) }
                        walk(c)
                    }
                    IOObjectRelease(c)
                }
            }
            walk(e)
        }
        SystemExtras.each("IOBlockStorageDriver") { e in
            if let root = SystemExtras.pcieRoot(e), let d = disk(e) { add(&out, "pci:" + root, d) }
        }
        return out
    }
    private static func add(_ out: inout [String: Counter], _ key: String, _ c: Counter) {
        var t = out[key] ?? Counter()
        t.read += c.read; t.written += c.written; t.wraps = t.wraps || c.wraps
        out[key] = t
    }
    private static func disk(_ e: io_registry_entry_t) -> Counter? {
        guard IOObjectConformsTo(e, "IOBlockStorageDriver") != 0, let s = SystemExtras.prop(e, "Statistics") as? [String: Any] else { return nil }
        return Counter(read: (s["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0, written: (s["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0)
    }
    /// Received counts as read, sent as written. These counters are 32 bits wide and wrap.
    private static func interfaces() -> [String: Counter] {
        var out: [String: Counter] = [:]
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return out }
        defer { freeifaddrs(list) }
        var p = list
        while let i = p?.pointee {
            if i.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let d = i.ifa_data?.assumingMemoryBound(to: if_data.self).pointee {
                out[String(cString: i.ifa_name)] = Counter(read: UInt64(d.ifi_ibytes), written: UInt64(d.ifi_obytes), wraps: true)
            }
            p = i.ifa_next
        }
        return out
    }
    /// MB/s between two readings; a counter that went backwards (device replaced) counts as nothing.
    static func rate(_ old: UInt64, _ new: UInt64, wraps: Bool, seconds: Double) -> Double {
        let d: UInt64 = new >= old ? new - old : wraps && old <= UInt64(UInt32.max) ? new + UInt64(UInt32.max) - old : 0
        return Double(d) / seconds / 1e6
    }
}
