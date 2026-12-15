import AppKit
import SwiftUI

/// The Mac's load: the hand, which can move fast, points at the CPU in use, and the ticks, which
/// change slowly, are lit to the memory pressure. The CPU is the figure in the middle, the pressure
/// the small one by the last lit tick. An accent arc over the last 10%; the CPU's figure, or the
/// memory's ticks and figure, in the accent when there is too little left. "CPU" at the bottom opens
/// who is using it (`UseRing`) on the same scale. On a side: whichever of the two is tighter.
nonisolated struct LoadGauge: Sendable {
    static let ticks = 51

    /// Nil while there is no reading.
    let status: LoadStatus?

    private static func degrees(_ percent: Int) -> Double { Print.start + Print.sweep * Double(min(max(percent, 0), 100)) / 100 }
    private static func name(_ part: LoadStatus.Part) -> String { part == .cpu ? "CPU" : "内存" }

    private func color(_ part: LoadStatus.Part, _ palette: Palette) -> NSColor {
        status?.needsAttention(part) == true ? palette.accent : palette.ink
    }

    func drawCenter(_ ctx: GraphicsContext, palette: Palette) {
        let r = Seat.center.radius
        let lit = status?.memory.map { Int((Double($0) / 2).rounded()) } ?? -1, memoryColor = color(.memory, palette)
        Print.ticks(ctx, (0..<Self.ticks).map { i in
            let degrees = Print.start + Print.sweep * Double(i) / Double(Self.ticks - 1), long = i % 5 == 0
            return i <= lit
                ? Print.Tick(degrees: degrees, from: long ? 0.855 : 0.885, width: long ? 1.6 : 1.1, color: memoryColor)
                : Print.Tick(degrees: degrees, from: long ? 0.895 : 0.925, width: long ? 0.8 : 0.6, color: palette.gray)
        }, radius: r)
        Print.arc(ctx, from: Self.degrees(LoadStatus.highCPU), to: Self.degrees(100), radius: 0.975 * r, width: 2.2, color: palette.accent)

        let hand = Self.degrees(status?.cpu ?? 0)
        if let status {
            // At 100% the hand comes down by the figure's right: it moves over.
            Print.reading("\(status.cpu)", "%", color: color(.cpu, palette), gray: palette.gray).draw(ctx, centerX: status.cpu >= 100 ? -6 : 0, baseline: 44.3)
            if let memory = status.memory {
                let figure = Print.smallReading("\(memory)", "%", color: memoryColor, gray: palette.gray)
                let name = Print.label(Self.name(.memory), size: 8.5, color: palette.gray)
                let at = Print.spotClearOfHand(Self.degrees(memory), hand: hand, size: CGSize(width: max(figure.width, name.width), height: 22))
                figure.draw(ctx, centerX: at.x, baseline: at.y - 0.3)
                name.draw(ctx, centerX: at.x, baseline: at.y + 9.8)
            }
        } else {
            Print.reading("–", nil, color: palette.gray, gray: palette.gray).draw(ctx, centerX: 0, baseline: 44.3)
        }
        drawName(ctx, status == nil ? nil : .forward, palette)
        Print.hand(ctx, hand, radius: r, palette: palette)
    }

    /// Who is using the CPU, in percent of the whole Mac.
    func drawUse(_ ctx: GraphicsContext, _ use: AppUse, palette: Palette) {
        UseScale(use.ring).draw(ctx, use, palette: palette)
        drawName(ctx, .back, palette)
    }

    // MARK: the name at the bottom, which opens and closes the apps

    /// The name moves over for the chevron, so the two together are in the middle.
    private static func nameLabel(_ chevron: Print.Chevron?, _ palette: Palette) -> Print.RingLabel {
        Print.RingLabel(name(.cpu), size: 8.5, color: palette.gray, faceRadius: Seat.center.radius,
                        shift: chevron == .forward ? 3 : chevron == .back ? -3 : 0)
    }

    private func drawName(_ ctx: GraphicsContext, _ chevron: Print.Chevron?, _ palette: Palette) {
        let label = Self.nameLabel(chevron, palette)
        label.draw(ctx)
        if let chevron {
            Print.ringChevron(ctx, chevron, at: chevron == .forward ? label.right(5.5) : label.left(5.5), radius: Seat.center.radius, color: palette.gray)
        }
    }

    static func nameFrame(_ chevron: Print.Chevron) -> CGRect {
        nameLabel(chevron, .light).frame(left: chevron == .back ? 7 : 0, right: chevron == .forward ? 7 : 0)
    }

    // MARK: on a side

    func side(_ palette: Palette) -> SideDial {
        guard let status else { return SideDial(level: nil, color: palette.gray, reading: .none, foot: .name("负载")) }
        let part = status.tighter, percent = status.percent(part)
        return SideDial(level: Double(percent) / 100, color: color(part, palette), reading: .figure("\(percent)", unit: "%"), foot: .name(Self.name(part)))
    }
}
