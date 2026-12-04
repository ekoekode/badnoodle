import SwiftUI

extension Health {
    var color: Color { self == .good ? .green : self == .warn ? .orange : self == .bad ? .red : .secondary }
    var symbol: String { self == .good ? "checkmark.circle" : self == .warn ? "exclamationmark.triangle" : self == .bad ? "xmark.octagon" : "circle.dashed" }
}

/// The HDMI plug outline: wide, with the two lower corners cut. Drawn in code, no image.
struct HDMIShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let cx = r.width * 0.2, cy = r.height * 0.4
        p.addLines([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY - cy),
                    CGPoint(x: r.maxX - cx, y: r.maxY), CGPoint(x: r.minX + cx, y: r.maxY), CGPoint(x: r.minX, y: r.maxY - cy)])
        p.closeSubpath()
        return p
    }
}
struct HDMIMark: View {
    var width: CGFloat = 20
    var body: some View {
        ZStack {
            HDMIShape().stroke(style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            Capsule().frame(width: width * 0.55, height: 1.5).offset(y: -width * 0.04)
        }
        .frame(width: width, height: width / 2)
        .accessibilityLabel("HDMI")
    }
}

/// Even outline on all sides, used for every grouped block.
struct Boxed: ViewModifier {
    var color: Color = .primary.opacity(0.12)
    var width: CGFloat = 1
    func body(content: Content) -> some View { content.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(color, lineWidth: width)) }
}

/// The chain boxes (and the menu panel's port rows) light up under the pointer and dip when pressed.
struct Tap: ButtonStyle {
    var radius: CGFloat = 8
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, radius: radius) }
    private struct Face: View {
        let configuration: ButtonStyle.Configuration
        let radius: CGFloat
        @State private var over = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let down = configuration.isPressed
            configuration.label
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: radius).fill(Color.accentColor.opacity(!enabled ? 0 : down ? 0.32 : over ? 0.16 : 0)))
                .scaleEffect(down ? 0.95 : 1)
                .animation(.easeOut(duration: 0.12), value: down)
                .animation(.easeOut(duration: 0.12), value: over)
                .onHover { over = $0 }
        }
    }
}
extension View {
    @ViewBuilder func tappable(radius: CGFloat = 8, _ action: (() -> Void)?) -> some View {
        if let action { Button(action: action) { self }.buttonStyle(Tap(radius: radius)) } else { self }
    }
}

struct Chain: View {
    let links: [ChainLink]
    var tap: ((ChainLink) -> Void)?
    var leads: (ChainLink) -> Bool = { _ in true }  // boxes with nowhere to go stay still
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(links.enumerated()), id: \.element.id) { i, l in
                if i > 0 { Rectangle().fill(.primary.opacity(0.2)).frame(width: 8, height: 2) }
                VStack(spacing: 2) {
                    Image(systemName: l.icon).font(.system(size: 12)).frame(height: 15)
                    HStack(spacing: 2) {
                        if let c = l.caps {
                            Image(systemName: "bolt.fill").foregroundStyle(c.charge ? Color.green : .primary).opacity(c.charge ? 1 : 0.22)
                            Image(systemName: "arrow.left.arrow.right").foregroundStyle(c.data ? Color.blue : .primary).opacity(c.data ? 1 : 0.22)
                        }
                        if !l.value.isEmpty { Text(l.value).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6) }
                    }
                    .font(.system(size: l.caps == nil ? 12 : 11, weight: .semibold)).frame(height: 15)
                    Text(l.label).font(.system(size: 10)).foregroundStyle(l.weak ? Color.red : .secondary).lineLimit(1)
                }
                .foregroundStyle(l.weak ? Color.red : .primary)
                .frame(maxWidth: .infinity).padding(.vertical, 6)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(l.weak ? Color.red : .primary.opacity(l.unknown ? 0.35 : 0.14),
                                                                      style: StrokeStyle(lineWidth: l.weak ? 2 : 1, dash: l.unknown ? [3, 3] : [])))
                .tappable(radius: 10, leads(l) ? tap.map { t in { t(l) } } : nil)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(l.label) \(l.value)\(l.caps.map { ($0.charge ? ", charges" : "") + ($0.data ? ", carries data" : "") } ?? "")\(l.weak ? ", the limit" : "")")
            }
        }
    }
}

struct WarningChip: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle").font(.system(size: 11, weight: .semibold)).foregroundStyle(.orange)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 8).fill(.orange.opacity(0.15)))
    }
}

struct VerdictBanner: View {
    let v: Verdict
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: v.health.symbol).font(.system(size: 22)).foregroundStyle(v.health.color)
            VStack(alignment: .leading, spacing: 1) {
                Text(v.title).font(.system(size: 15, weight: .semibold))
                if !v.sub.isEmpty { Text(v.sub).font(.system(size: 12)).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .padding(10).modifier(Boxed(color: v.health.color.opacity(0.7)))
    }
}

struct Tile: View {
    let icon: String, label: String, value: String
    var health = Health.idle
    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.system(size: 12)).frame(height: 15)
            Text(value).font(.system(size: 12, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(health == .idle ? Color.primary : health.color)
            Text(label).font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9).fill(.primary.opacity(0.06)))
        .accessibilityElement(children: .combine)
    }
}

struct Row: View {
    let icon: String, title: String
    var sub = ""
    var value = ""
    var health = Health.idle
    var body: some View {
        HStack(spacing: 9) {
            Group { if icon == "hdmi" { HDMIMark(width: 18) } else { Image(systemName: icon).font(.system(size: 13)) } }
                .frame(width: 18).foregroundStyle(health.color)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                if !sub.isEmpty { Text(sub).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(health == .idle ? Color.primary : health.color)
        }
        .padding(.horizontal, 10).padding(.vertical, 8).contentShape(Rectangle()).modifier(Boxed())
    }
}

struct SectionLabel: View {
    let text: String
    var icon: String?, color = Color.secondary
    init(_ text: String, icon: String? = nil, color: Color = .secondary) { self.text = text; self.icon = icon; self.color = color }
    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).foregroundStyle(color) }
            Text(text).foregroundStyle(.secondary)
        }
        .font(.system(size: 11, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
    }
}

/// ↓ power into the Mac, ↑ power out to a device. Both when a dock does both.
struct PowerLine: View {
    let r: PortReport
    var body: some View {
        HStack(spacing: 8) {
            if let p = r.powerIn { part("arrow.down", (p.live ? "" : "up to ") + Fmt.watts(p.watts) + " in") }
            if let p = r.powerOut { part("arrow.up", (p.live ? "" : "up to ") + Fmt.watts(p.watts) + " to device") }
        }
        .font(.system(size: 11, weight: .semibold)).monospacedDigit()
    }
    func part(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 3) { Image(systemName: icon).font(.system(size: 9, weight: .bold)); Text(text) }
    }
}
