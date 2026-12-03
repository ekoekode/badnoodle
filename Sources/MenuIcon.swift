import AppKit

/// The menu bar icon choices. Drawn as template images, so macOS tints them to the menu bar.
/// Third-party shapes are credited in ICONS-LICENSE.txt.
enum MenuIcon: String, CaseIterable, Identifiable {
    case noodles, emoji, chopsticks, plug, tabler, ramen
    var id: String { rawValue }
    var name: String {
        switch self {
        case .noodles: return "Noodles"
        case .emoji: return "Emoji"
        case .chopsticks: return "Chopsticks"
        case .plug: return "Plug"
        case .tabler: return "Bowl"
        case .ramen: return "Ramen"
        }
    }
    static var current: MenuIcon {
        get { UserDefaults.standard.string(forKey: "menuIcon").flatMap { MenuIcon(rawValue: $0) } ?? .noodles }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "menuIcon") }
    }

    /// Width in points at 18 high, SVG view box and shapes.
    private var shape: (width: CGFloat, box: String, body: String) {
        let line = "fill='none' stroke='black' stroke-linecap='round' stroke-linejoin='round'"
        switch self {
        case .noodles: return (18, "0 0 24 24", "<path d='M22 3L10 4.41V6H22V7H10V12H22C22 13.81 21.43 15.46 20.32 16.95S17.77 19.53 16 20.25V22H8V20.25C6.24 19.53 4.79 18.43 3.68 16.95S2 13.81 2 12H5V4L22 2V3M6 4.88V6H7V4.78L6 4.88M6 7V12H7V7H6M9 12V7H8V12H9M9 6V4.55L8 4.64V6H9Z'/>")
        case .emoji: return (24, "0 0 24 18", "<path d='M2 9H20C20 12.4 17.8 14.8 15 15.7V17H7V15.7C4.2 14.8 2 12.4 2 9Z'/><g \(line) stroke-width='1.1'><path d='M3.2 8C3.6 5.6 5.5 4.4 7.5 4.6'/><path d='M5.4 8C5.6 6.6 6.6 6 7.6 6.2S9 7.2 9 8'/><path d='M8.6 4.8C10 5 10.8 6.2 10.8 8'/><circle cx='15.2' cy='6.2' r='2'/><path d='M14.7 6.2a.6.6 0 1 0 .9-.4'/><path d='M8 3.6L22.5 .8M9.5 6L23 2.8'/></g>")
        case .chopsticks: return (22, "0 0 22 18", "<path d='M2 9.5H18C18 13 15.6 15.2 13 15.9H7C4.4 15.2 2 13 2 9.5Z' stroke='black' stroke-width='1.2'/><g \(line) stroke-width='1.3'><path d='M5.5 4.6L18.5 1.2M5.5 6.6L19 4.4'/><path d='M7.5 5.8c-1 1.2.9 1.6 0 3M10.5 5.3c-1 1.4.9 2.2 0 3.6M13.5 4.8c-1 1.5.9 2.6 0 4.1'/></g>")
        case .plug: return (24, "0 0 24 18", "<path d='M2 10H20C20 13.3 17.6 15.6 15 16.4H7C4.4 15.6 2 13.3 2 10Z'/><path d='M6 10C4.5 5 10.5 4 11 6.8S15.5 10 15.8 7.2' \(line) stroke-width='1.5'/><path d='M14.6 4V1M17 4V1' \(line) stroke-width='1.2'/><rect x='13.2' y='3.8' width='5.2' height='3.8' rx='1.1'/>")
        case .tabler: return (18, "0 0 24 24", "<path \(line) stroke-width='2' d='M4 11h16a1 1 0 0 1 1 1v.5c0 1.5-2.517 5.573-4 6.5v1a1 1 0 0 1-1 1H8a1 1 0 0 1-1-1v-1c-1.687-1.054-4-5-4-6.5V12a1 1 0 0 1 1-1M19 7L5 8M19 2L5 5'/>")
        case .ramen: return (18, "0 -960 960 960", "<path d='M376-140h207v-56l36-15q74-31 121.5-80.5T808-400H152q20 59 68 109t120 80l36 15v56Zm-60 60v-78q-105-42-167-122T80-460h80v-340l720-80v50l-470 52v87h470v50H410v181h470q-6 100-69.5 180T643-158v78H316Zm-6-611h50v-82l-50 6v76Zm-100 0h50v-71l-50 6v65Zm100 231h50v-181h-50v181Zm-100 0h50v-181h-50v181Zm270 60Z'/>")
        }
    }

    /// `slow` adds the small dot for a slow drive.
    func image(slow: Bool = false) -> NSImage {
        let (width, box, body) = shape
        let svg = "<svg xmlns='http://www.w3.org/2000/svg' width='\(Int(width))' height='18' viewBox='\(box)'>\(body)</svg>"
        let art = NSImage(data: Data(svg.utf8))
        let img = NSImage(size: NSSize(width: slow ? width + 5 : width, height: 18), flipped: false) { r in
            art?.draw(in: NSRect(x: 0, y: 0, width: width, height: 18))
            if slow { NSColor.black.set(); NSBezierPath(ovalIn: NSRect(x: r.width - 4, y: 10.5, width: 4, height: 4)).fill() }
            return true
        }
        img.isTemplate = true
        return img
    }
}
