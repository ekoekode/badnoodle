import SwiftUI
import AppKit

/// `--snapshots <folder>`: renders every screen with sample data to PNG, for layout checks.
@MainActor enum Snapshots {
    static func write(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let store = Store(persist: false)
        let start = Date().addingTimeInterval(-90)
        for t in 0..<90 { store.update(Sample.reports(tick: t), now: start.addingTimeInterval(Double(t))) }
        store.add(Sample.reports()[1].cable!, port: 1)
        let route = Route()
        for (name, screen, port) in [("link", Screen.link, 1), ("power", .power, 101), ("display", .display, 3), ("cable", .cable, 1), ("cables", .cables, 1), ("settings", .settings, 1)] {
            route.screen = screen; route.port = port
            save(DetailView(store: store, route: route).frame(height: 700), "\(dir)/\(name).png")
        }
        save(PanelView(store: store, open: { _, _ in }), "\(dir)/panel.png")
        for (i, r) in Sample.reports().enumerated() where !r.tree.isEmpty {
            save(Card(r: r, settled: true, left: true, interactive: true, startOpen: true).frame(width: 340, height: 460), "\(dir)/card\(i)-open.png")
        }
        for (i, r) in Sample.reports().enumerated() {
            for hover in [false, true] {
                save(Card(r: r, settled: true, left: true, interactive: hover).frame(width: 340, height: 280), "\(dir)/card\(i)-\(hover ? "large" : "small").png")
            }
        }
    }
    /// Renders through a real (offscreen) window so AppKit controls and charts draw.
    private static func save<V: View>(_ view: V, _ path: String) {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.contentView = host
        w.setFrameOrigin(NSPoint(x: -10000, y: -10000)); w.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        host.layoutSubtreeIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
        w.orderOut(nil)
    }
}
