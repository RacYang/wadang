import AppKit
import SwiftUI

/// The battery as a charge gauge: ticks lit to the charge, the ones the next half hour will change
/// drawn thin, an accent arc over the last 10%, the charge as a figure with the time left under it.
/// In the scale's opening is the circuit: on external power a plug pushed onto the 0% end with the
/// supply's wire, and from the 100% end the wire of what the Mac uses, each as thick as its watts
/// and ending at their figure. On a side: a `SideDial` of the charge, with a plug or a battery at the bottom.
///
/// Clicking the watts used shows where they go (`UseRing`) on the same scale.
nonisolated struct BatteryGauge: Sendable {
    enum Face: Equatable, Sendable { case charge, use }

    static let ticks = 51

    let status: BatteryStatus

    /// The accent on the plug and the supply: the charger cannot keep up.
    private func supplyColor(_ palette: Palette) -> NSColor { status.isUndersupplied ? palette.accent : palette.ink }
    private func chargeColor(_ palette: Palette) -> NSColor { status.isLow ? palette.accent : palette.ink }

    // MARK: the scale

    private func chargeTicks(_ palette: Palette) -> [Print.Tick] {
        ChargeTicks.looks(status, count: Self.ticks).enumerated().map { i, look in
            let degrees = Print.start + Print.sweep * Double(i) / Double(Self.ticks - 1), long = i % 5 == 0
            return switch look {
            case .lit: Print.Tick(degrees: degrees, from: long ? 0.855 : 0.885, width: long ? 1.6 : 1.1, color: palette.ink)
            case .changing: Print.Tick(degrees: degrees, from: long ? 0.855 : 0.885, width: long ? 0.7 : 0.6, color: palette.ink)
            case .unlit: Print.Tick(degrees: degrees, from: long ? 0.895 : 0.925, width: long ? 0.8 : 0.6, color: palette.gray)
            }
        }
    }

    private func drawWarning(_ ctx: GraphicsContext, _ palette: Palette) {
        Print.arc(ctx, from: Print.start, to: Print.start + Print.sweep / 10, radius: 0.975 * Seat.center.radius,
                  width: 2.2, color: palette.accent)
    }

    private var degrees: Double { Print.start + Print.sweep * status.level }

    // MARK: in the middle

    func drawCharge(_ ctx: GraphicsContext, palette: Palette) {
        Print.ticks(ctx, chargeTicks(palette), radius: Seat.center.radius)
        drawWarning(ctx, palette)
        let time = BatteryText.time(status)
        // At 100% the hand comes down by the figure's right: it moves over.
        Print.reading("\(status.percent)", "%", color: chargeColor(palette), gray: palette.gray)
            .draw(ctx, centerX: status.percent >= 100 ? -6 : 0, baseline: time == nil ? 47.2 : 43.8)
        if let time { Print.label(time, size: 9, color: palette.gray).draw(ctx, centerX: 0, baseline: 58) }
        drawCircuit(ctx, .charge, palette)
        Print.hand(ctx, degrees, radius: Seat.center.radius, palette: palette)
    }

    func drawUse(_ ctx: GraphicsContext, _ use: AppUse, palette: Palette) {
        UseScale(use.ring).draw(ctx, use, palette: palette)
        drawCircuit(ctx, .use, palette)
    }

    // MARK: the circuit

    static let wireRadius: CGFloat = 78
    /// The plug's middle on the wire, where the supply's wire leaves it, and where the use's begins.
    static let plugDegrees = 224.3, supplyEnd = 221.9, useStart = 132.6
    static let wattsBaseline: CGFloat = 80

    /// 1pt at nothing to 5pt at 100 W and up.
    static func wireWidth(_ watts: Double) -> CGFloat { 1 + 4 * CGFloat(pow(min(max(watts, 0), 100) / 100, 0.6)) }

    /// Where the watts and the wires' free ends are.
    struct Circuit {
        struct Watts {
            let number: Print.Run
            let unit: Print.Run
            /// The number's left end and the unit's right end.
            let left: CGFloat
            static let gap: CGFloat = 1.4
            var right: CGFloat { left + number.width + Self.gap + unit.width }
        }

        let supply: Watts?
        let use: Watts?
        /// Where the supply's wire begins and the use's ends, in degrees.
        let supplyStart: Double?
        let useEnd: Double?
        /// The middle of the chevron beside the watts used.
        let chevron: CGFloat?

        init(_ status: BatteryStatus, _ face: Face, _ palette: Palette, supplyColor: NSColor) {
            func runs(_ watts: Double, _ color: NSColor) -> (Print.Run, Print.Run, CGFloat) {
                let number = Print.Run("\(Int(watts.rounded()))", .systemFont(ofSize: 10.5, weight: .medium), kern: -0.105, color: color)
                let unit = Print.Run("W", .systemFont(ofSize: 7), color: palette.gray)
                return (number, unit, number.width + Watts.gap + unit.width)
            }
            func wire(_ x: CGFloat) -> Double { Double(asin(min(1, abs(x) / wireRadius))) * 180 / .pi }
            let chevronRoom: CGFloat = 5
            if face == .charge, status.connected, let watts = status.adapterWatts {
                let (number, unit, width) = runs(watts, supplyColor)
                supply = Watts(number: number, unit: unit, left: -6 - width)
                supplyStart = 180 + wire(-6 - width - 4)
            } else {
                (supply, supplyStart) = (nil, nil)
            }
            if let watts = status.loadWatts {
                let (number, unit, width) = runs(watts, palette.ink), total = width + chevronRoom
                let left: CGFloat = supply != nil ? 6 : face == .charge ? -total / 2 : -total / 2 + chevronRoom
                let watts = Watts(number: number, unit: unit, left: left)
                use = watts
                chevron = face == .charge ? watts.right + 3.9 : left - 3.9
                let end = watts.right + (face == .charge ? chevronRoom : 0)
                useEnd = 180 - wire(max(end + 4, 0))
            } else {
                (use, useEnd, chevron) = (nil, nil, nil)
            }
        }
    }

    func circuit(_ face: Face, _ palette: Palette) -> Circuit {
        Circuit(status, face, palette, supplyColor: supplyColor(palette))
    }

    private func drawCircuit(_ ctx: GraphicsContext, _ face: Face, _ palette: Palette) {
        let circuit = circuit(face, palette), color = supplyColor(palette), base = Self.wattsBaseline
        for watts in [circuit.supply, circuit.use].compactMap({ $0 }) {
            watts.number.draw(ctx, x: watts.left, baseline: base)
            watts.unit.draw(ctx, x: watts.left + watts.number.width + Circuit.Watts.gap, baseline: base)
        }
        if let chevron = circuit.chevron {
            Print.chevron(ctx, face == .charge ? .forward : .back, at: CGPoint(x: chevron, y: 77), size: 2.3, width: 1, color: palette.gray)
        }
        if face == .charge, status.connected {
            if let start = circuit.supplyStart {
                Print.arc(ctx, from: start, to: Self.supplyEnd, radius: Self.wireRadius, width: Self.wireWidth(status.adapterWatts ?? 0), color: color)
            }
            drawPlug(ctx, color)
        }
        if let end = circuit.useEnd {
            Print.arc(ctx, from: Self.useStart, to: end, radius: Self.wireRadius, width: Self.wireWidth(status.loadWatts ?? 0), color: palette.ink)
        }
    }

    /// The plug on the wire, its pins into the 0% end.
    private func drawPlug(_ ctx: GraphicsContext, _ color: NSColor) {
        var c = ctx
        let at = Print.point(Self.plugDegrees, Self.wireRadius)
        c.translateBy(x: at.x, y: at.y)
        c.rotate(by: .degrees(Self.plugDegrees))
        var plug = Path(roundedRect: CGRect(x: -3.2, y: -3.8, width: 6.4, height: 7.6), cornerRadius: 1.8)
        for y in [-2.05, 2.05] { plug.addRect(CGRect(x: 3.2, y: y - 0.7, width: 4.3, height: 1.4)) }
        c.fill(plug, with: .color(Color(nsColor: color)))
    }

    /// Where a click turns to where the power goes and back.
    func useFrame(_ face: Face) -> CGRect? {
        let circuit = circuit(face, .light)
        guard let use = circuit.use, let chevron = circuit.chevron else { return nil }
        let left = min(use.left, chevron - 1.2), right = max(use.right, chevron + 1.2)
        return CGRect(x: left, y: 71, width: right - left, height: 11)
    }

    // MARK: on a side

    func side(_ palette: Palette) -> SideDial {
        SideDial(level: status.level, color: chargeColor(palette), reading: .figure("\(status.percent)", unit: "%"),
                 foot: status.connected ? .plug(accent: status.isUndersupplied) : .battery)
    }

    // MARK: the current

    /// The current at one moment, laid over the gauge: as a pulse passes, the supply's wire, the
    /// scale's ticks and the use's wire each swell and settle again. One route end to end, from the
    /// supply's watts round the scale to the watts used; on battery it starts at the scale.
    func drawCurrent(_ ctx: GraphicsContext, _ face: Face, use: UseRing?, launches: [Double], at time: Double, palette: Palette) {
        let circuit = circuit(face, palette), rhythm = PanelRhythm(status: status)
        let along = Double.pi / 180 * Double(Self.wireRadius)
        let supply = rhythm.fromAdapter ? circuit.supplyStart.map { (Self.supplyEnd - $0) * along } ?? 0 : 0
        let plug = rhythm.fromAdapter ? (230 - Self.supplyEnd) * along : 0
        let ring = Print.sweep * along
        let useWire = circuit.useEnd.map { ($0 - Self.useStart) * along } ?? 0
        let length = supply + plug + ring + useWire
        func glow(_ distance: Double) -> Double {
            launches.reduce(0) { max($0, PanelRhythm.glow(at: distance / length, age: time - $1)) }
        }
        /// A wire in short pieces, each swollen by the light on it.
        func swell(from: Double, to: Double, width: CGFloat, color: NSColor, start: Double) {
            let pieces = max(1, Int(abs(to - from) / 1.5)), step = (to - from) / Double(pieces)
            for i in 0..<pieces {
                let a = from + step * Double(i), b = a + step
                let g = glow(start + abs(a + step / 2 - from) * along)
                guard g > 0.03 else { continue }
                // Overlap a little, so the pieces leave no seams.
                Print.arc(ctx, from: min(a, b) - 0.1, to: max(a, b) + 0.1, radius: Self.wireRadius, width: width + 2.2 * CGFloat(g), color: color)
            }
        }
        if supply > 0, let start = circuit.supplyStart {
            swell(from: start, to: Self.supplyEnd, width: Self.wireWidth(status.adapterWatts ?? 0), color: supplyColor(palette), start: 0)
        }
        let ticks = face == .use ? use.map { UseScale($0).ticks(palette.ink) } ?? [] : chargeTicks(palette)
        Print.ticks(ctx, ticks.compactMap { tick in
            let g = glow(supply + plug + (tick.degrees - Print.start) * along)
            guard g > 0.03 else { return nil }
            var lit = tick
            lit.from = tick.from + (0.835 - tick.from) * CGFloat(g)
            lit.width = tick.width + (2.2 - tick.width) * CGFloat(g)
            lit.color = palette.ink.withAlphaComponent(CGFloat(g))
            return lit
        }, radius: Seat.center.radius)
        if useWire > 0, let end = circuit.useEnd {
            swell(from: Self.useStart, to: end, width: Self.wireWidth(status.loadWatts ?? 0), color: palette.ink, start: supply + plug + ring)
        }
    }
}
