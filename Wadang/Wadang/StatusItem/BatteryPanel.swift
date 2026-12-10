import AppKit
import SwiftUI

/// The dropdown panel bound to live data.
struct BatteryPanel: View {
    let monitor: BatteryMonitor
    let appPower: AppPowerMonitor
    let visibility: CardVisibility
    let mode: BatteryCardMode

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let use = monitor.status?.loadWatts.map { UseRing(load: $0, apps: appPower.apps, ticks: BatteryDial.marks) }
        BatteryPanelContent(status: monitor.status, animates: visibility.isShown, use: use,
                            useShown: mode.showsUse ? 1 : 0) {
            mode.showsUse.toggle()
        }
        .animation(reduceMotion ? nil : .timingCurve(0.37, 0, 0.63, 1, duration: 0.8), value: mode.showsUse)
    }
}

/// Which face the battery card shows: the charge, or where the power goes. Back to the charge
/// whenever the card closes.
@MainActor @Observable
final class BatteryCardMode {
    var showsUse = false
}

/// The battery card drawn from a status snapshot, so every state can be rendered without live data.
///
/// A power-reserve dial in the shared printing (`DialPrint`): the track is the charge, lit up to it,
/// the hand points at it, the figure sits at six o'clock with the time under it. The next half hour
/// shows on the track: green ticks ahead of the charge while charging, the last ticks of the charge
/// at half while draining. In the ring's opening a MagSafe plug sits on the 0% end with a short tail
/// for the supply, and a short tail leaves the full end for the use, each with its watts beside it.
///
/// Tapping the use watts turns the same track into where the power goes (`UseRing`): the ticks
/// change over one by one from the 0% end, the hand goes, the middle changes from the charge to the
/// Mac's use, and the labels come in last, each inside its own run of ticks.
struct BatteryPanelContent: View, Animatable {
    let status: BatteryStatus?
    /// Off while the card is hidden, and for still renders.
    var animates = false
    /// For still renders: the moment of the pulse to draw, in seconds.
    var moment: Double? = nil
    /// Where the power goes, when the Mac's use is known.
    var use: UseRing? = nil
    /// How far the ring has turned from the charge (0) to the use (1).
    var useShown = 0.0
    /// Tapping the use watts turns the ring; nil for still renders.
    var onToggleUse: (() -> Void)? = nil

    nonisolated var animatableData: Double {
        get { useShown }
        set { useShown = newValue }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let status {
                let shown = use == nil ? 0 : useShown
                BatteryDial(status: status, animates: animates, moment: moment, use: use, useShown: shown)
                    .accessibilityElement()
                    .accessibilityLabel(use != nil && shown > 0.5 ? UseLabels.spoken(use!) : BatteryText.accessibility(status))
                if use != nil, let onToggleUse, let frame = BatteryDial.useWattsFrame(status) {
                    Button(action: onToggleUse) { Color.clear.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .frame(width: frame.width + 16, height: frame.height + 14)
                        .position(x: frame.midX, y: frame.midY)
                        .accessibilityLabel(shown > 0.5 ? "返回电量" : "各应用用电")
                }
            } else {
                Text("读不到电池数据")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(width: Card.size.width, height: Card.size.height)
            }
        }
        .frame(width: Card.size.width, height: Card.size.height)
        .background(Card.background)
        .environment(\.colorScheme, .dark)
    }
}

/// The state colours, matching the system's battery colours.
enum BatteryTone {
    static let green = NSColor(srgbRed: 48 / 255, green: 209 / 255, blue: 88 / 255, alpha: 1)
    static let red = NSColor(srgbRed: 1, green: 69 / 255, blue: 58 / 255, alpha: 1)
    static let yellow = NSColor(srgbRed: 1, green: 214 / 255, blue: 10 / 255, alpha: 1)

    /// What the lit ticks and the hand are drawn in: white, unless the state warns.
    static func lit(_ label: BatteryStatus.Label?) -> NSColor {
        switch label {
        case .lowBattery: red
        case .insufficientPower: DialPrint.amber
        case .lowPowerMode: yellow
        default: .white
        }
    }
}

/// The dial, the plug and the two tails, the figures, and the pulse of current.
struct BatteryDial: View {
    let status: BatteryStatus
    let animates: Bool
    let moment: Double?
    var use: UseRing?
    var useShown = 0.0

    /// 50 steps of 2%, a major every 10%: 51 ticks from 0% to 100%.
    static let steps = 50
    static let marks = steps + 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// When each pulse set off, kept across frames so a change in watts only spaces out the
    /// pulses still to come and never restarts one on its way.
    @State private var schedule = Schedule()

    private final class Schedule {
        var pulses = PulseSchedule()
    }

    /// Runs only while the card is on screen; with Reduce Motion on, it holds still.
    var body: some View {
        let still = reduceMotion || !animates
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { timeline in
            let rhythm = PanelRhythm(status: status)
            let current: Current? = {
                guard rhythm.interval != nil else { return nil }
                if still {
                    // A still render shows the pulse `moment` seconds into its run.
                    return moment.map { Current(status: status, rhythm: rhythm, launches: [0], time: $0) }
                }
                let time = timeline.date.timeIntervalSinceReferenceDate
                schedule.pulses.advance(to: time, interval: rhythm.interval)
                return Current(status: status, rhythm: rhythm, launches: schedule.pulses.launches, time: time)
            }()
            Canvas { ctx, _ in
                drawTails(&ctx, current: current)
                DialPrint.hairlines(&ctx)
                drawTicks(&ctx, current: current)
                let handShown = 1 - min(1, useShown * 2)
                let tone = BatteryTone.lit(status.label)
                DialPrint.hand(&ctx, angle: DialPrint.angle(status.level), color: tone, opacity: handShown)
                DialPrint.pivot(&ctx, opacity: handShown)
                drawFigures(&ctx)
                drawWatts(&ctx)
                if let use, useShown > 0.55 {
                    UseLabels.draw(&ctx, use, opacity: min(1, (useShown - 0.55) / 0.45))
                }
            }
        }
    }

    // MARK: geometry

    /// The plug on the track's 0% end: `out` points away from the track along it, `side` across.
    struct Plug {
        static let gap: CGFloat = 2, depth: CGFloat = 10.5, width: CGFloat = 15, relief: CGFloat = 5
        let port: CGPoint, out: CGPoint, side: CGPoint

        init() {
            let a = DialPrint.start, c = CGFloat(cos(a)), s = CGFloat(sin(a))
            port = DialPrint.point(a, DialPrint.middle)
            out = CGPoint(x: s, y: -c)
            side = CGPoint(x: c, y: s)
        }

        var toWorld: CGAffineTransform { CGAffineTransform(a: out.x, b: out.y, c: side.x, d: side.y, tx: port.x, ty: port.y) }
        /// Where the plug meets the track.
        var face: CGPoint { CGPoint(x: port.x + out.x * Self.gap, y: port.y + out.y * Self.gap) }
        /// Where the cable leaves the plug's strain relief.
        var cableStart: CGPoint {
            let reach = Self.gap + Self.depth + Self.relief
            return CGPoint(x: port.x + out.x * reach, y: port.y + out.y * reach)
        }
    }

    static let plug = Plug()

    /// A tail: from where it leaves, along `dir`, bending down to a free end about 32pt on.
    struct Tail {
        let points: [CGPoint]
        let length: CGFloat

        init(from a: CGPoint, dir: CGPoint, to b: CGPoint) {
            let c1 = CGPoint(x: a.x + dir.x * 14, y: a.y + dir.y * 14), c2 = CGPoint(x: b.x, y: b.y - 16)
            points = (0...32).map { k in
                let t = CGFloat(k) / 32, u = 1 - t
                return CGPoint(x: u * u * u * a.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * b.x,
                               y: u * u * u * a.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * b.y)
            }
            length = zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        }

        var path: Path {
            var p = Path()
            p.addLines(points)
            return p
        }
    }

    /// The supply's tail from the plug, and the use's, its mirror, from the track's full end.
    static let supplyTail: Tail = {
        let s = plug.cableStart
        return Tail(from: s, dir: plug.out, to: CGPoint(x: s.x + 13, y: s.y + 32))
    }()
    static let useTail: Tail = {
        let face = plug.face, s = plug.cableStart
        return Tail(from: CGPoint(x: 2 * DialPrint.center.x - face.x, y: face.y), dir: CGPoint(x: -plug.out.x, y: plug.out.y),
                    to: CGPoint(x: 2 * DialPrint.center.x - (s.x + 13), y: s.y + 32))
    }()

    /// Tails from 1.6pt at no watts to 3.4pt at 80W and up.
    static func tailWidth(_ watts: Double) -> CGFloat { 1.6 + 1.8 * CGFloat(min(max(watts, 0), 80) / 80) }

    static let wattsFont = NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
    static let wattsBaseline: CGFloat = 270

    /// The use watts, left-aligned beside the use tail's free end, then the turn chevron.
    static func useWattsFrame(_ status: BatteryStatus) -> CGRect? {
        guard let load = status.loadWatts else { return nil }
        let x = useTail.points.last!.x + 8
        let width = DialPrint.advance("\(Int(load.rounded()))W", wattsFont) + 12
        return CGRect(x: x, y: wattsBaseline - wattsFont.capHeight, width: width, height: wattsFont.capHeight)
    }

    // MARK: the current

    /// The current at one moment. One route laid end to end: up the supply tail into the plug,
    /// round the track from its 0% end to its full end, then down the use tail. On battery the
    /// route starts at the track. Places on it are distances from its start.
    struct Current {
        private let ages: [Double]
        private let length: CGFloat
        private let ringStart: CGFloat
        static let ringLength = DialPrint.middle * CGFloat(DialPrint.end - DialPrint.start)
        static let plugLength = Plug.gap + Plug.depth + Plug.relief

        init(status: BatteryStatus, rhythm: PanelRhythm, launches: [Double], time: Double) {
            ringStart = rhythm.fromAdapter ? BatteryDial.supplyTail.length + Self.plugLength : 0
            length = ringStart + Self.ringLength + BatteryDial.useTail.length
            ages = launches.map { time - $0 }
        }

        private func glow(_ distance: CGFloat) -> Double {
            let fraction = Double(distance / length)
            return ages.reduce(0) { max($0, PanelRhythm.glow(at: fraction, age: $1)) }
        }

        /// On the supply tail, `distance` from the plug out to its free end.
        func supply(_ distance: CGFloat) -> Double { ringStart > 0 ? glow(BatteryDial.supplyTail.length - distance) : 0 }
        /// On the plug.
        var plug: Double { ringStart > 0 ? glow(BatteryDial.supplyTail.length + Self.plugLength / 2) : 0 }
        /// On the track, `distance` round it from the 0% end.
        func ring(_ distance: CGFloat) -> Double { glow(ringStart + distance) }
        /// On the use tail, `distance` from the track.
        func useTail(_ distance: CGFloat) -> Double { glow(ringStart + Self.ringLength + distance) }
    }

    // MARK: drawing

    /// The tails fade from 42% white to nothing; the supply tail and the plug only on external power.
    private func drawTails(_ ctx: inout GraphicsContext, current: Current?) {
        if let load = status.loadWatts {
            drawTail(&ctx, Self.useTail, width: Self.tailWidth(load)) { current?.useTail($0) ?? 0 }
        }
        guard status.connected else { return }
        drawTail(&ctx, Self.supplyTail, width: Self.tailWidth(status.adapterWatts ?? 0)) { current?.supply($0) ?? 0 }
        drawPlug(&ctx, glow: current?.plug ?? 0)
    }

    private func drawTail(_ ctx: inout GraphicsContext, _ tail: Tail, width: CGFloat, glow: (CGFloat) -> Double) {
        let a = tail.points.first!, b = tail.points.last!
        ctx.stroke(tail.path, with: .linearGradient(Gradient(colors: [.white.opacity(0.42), .white.opacity(0)]), startPoint: a, endPoint: b),
                   style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        // The pulse lights it as it passes, fading with the tail towards its free end.
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: .white.opacity(0.9), radius: 3))
            var walked: CGFloat = 0
            for (p, q) in zip(tail.points, tail.points.dropFirst()) {
                let step = hypot(q.x - p.x, q.y - p.y)
                let fade = pow(Double(max(0, 1 - (walked + step / 2) / tail.length)), 0.8)
                let g = glow(walked + step / 2) * fade
                walked += step
                guard g > 0.02 else { continue }
                var piece = Path()
                piece.move(to: p)
                piece.addLine(to: q)
                layer.stroke(piece, with: .color(.white.opacity(g)), style: StrokeStyle(lineWidth: width + 0.6, lineCap: .butt))
            }
        }
    }

    /// A MagSafe 3 plug snapped onto the 0% end of the track, as it sits on the side of a MacBook.
    /// Its light keeps its real meaning: amber until the battery is full, green once it is.
    private func drawPlug(_ ctx: inout GraphicsContext, glow: Double) {
        let t = Self.plug.toWorld, gap = Plug.gap, depth = Plug.depth
        let body = Path(roundedRect: CGRect(x: gap, y: -Plug.width / 2, width: depth, height: Plug.width),
                        cornerRadius: 3.6, style: .continuous).applying(t)
        var relief = Path()
        let tail = gap + depth
        relief.move(to: CGPoint(x: tail - 0.5, y: -3))
        relief.addQuadCurve(to: CGPoint(x: tail + Plug.relief, y: -1.3), control: CGPoint(x: tail + 2.5, y: -2.6))
        relief.addLine(to: CGPoint(x: tail + Plug.relief, y: 1.3))
        relief.addQuadCurve(to: CGPoint(x: tail - 0.5, y: 3), control: CGPoint(x: tail + 2.5, y: 2.6))
        relief.closeSubpath()
        relief = relief.applying(t)
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: .white.opacity(0.75), radius: 2.5 + 4 * glow))
            layer.fill(relief, with: .color(.white))
            layer.fill(body, with: .color(.white))
        }
        let light = CGPoint(x: gap + 3.4, y: 0).applying(t)
        let color = Color(nsColor: status.label == .charged ? BatteryTone.green : DialPrint.amber)
        ctx.fill(Path(ellipseIn: CGRect(x: light.x - 2.3, y: light.y - 2.3, width: 4.6, height: 4.6)), with: .color(.black.opacity(0.55)))
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: color, radius: 2.6))
            layer.fill(Path(ellipseIn: CGRect(x: light.x - 1.5, y: light.y - 1.5, width: 3, height: 3)), with: .color(color))
        }
    }

    /// One tick's look on the charge face: nil when unlit.
    private func chargeStyle(_ i: Int) -> (color: NSColor, glow: Double)? {
        let n = Self.steps
        let tone = BatteryTone.lit(status.label)
        let lit = Int((status.level * Double(n) + 1e-9).rounded(.down)) + 1
        let change = max(status.forecast == 0 ? 0 : 1, Int((abs(status.forecast) * Double(n)).rounded()))
        if status.forecast > 0 {
            let ahead = min(change, Self.marks - lit)
            if i < lit { return (tone, 0.85) }
            if i < lit + ahead { return (BatteryTone.green.withAlphaComponent(0.95), 0.85) }
            return nil
        }
        guard i < lit else { return nil }
        // Draining: the last ticks of the charge, about to go, at half.
        let going = status.forecast < 0 ? min(change, lit) : 0
        return i >= lit - going ? (tone.withAlphaComponent(0.5), 0.4) : (tone, 0.85)
    }

    private func drawTicks(_ ctx: inout GraphicsContext, current: Current?) {
        let n = Self.steps
        // The use face: which run each tick belongs to, and whether that run is the screen and system.
        var runOf: [Int: Bool] = [:]
        if let use {
            for run in use.runs { for i in run.start..<(run.start + run.count) { runOf[i] = run.group == nil } }
        }
        var marks: [DialPrint.Mark] = []
        var flares: [DialPrint.Mark] = []
        for i in 0...n {
            let a = DialPrint.angle(Double(i) / Double(n)), major = i % 5 == 0
            // Turning to the use face, the ticks change over one after another from the 0% end.
            let turned = min(1, max(0, useShown * 1.6 - Double(i) / Double(n) * 0.6))
            let charge = chargeStyle(i)
            let useStyle: (color: NSColor, glow: Double)? = switch runOf[i] {
            case false?: (.white, 0.85)
            case true?: (.white.withAlphaComponent(0.28), 0)
            case nil: nil
            }
            func faded(_ style: (color: NSColor, glow: Double)?, _ k: Double) -> DialPrint.Mark {
                guard let style else {
                    var m = DialPrint.unlit(a, major: major)
                    m.color = m.color.withAlphaComponent(m.color.alphaComponent * k)
                    return m
                }
                return DialPrint.mark(a, major: major, color: style.color.withAlphaComponent(style.color.alphaComponent * k),
                                      glow: style.glow)
            }
            if turned < 1 { marks.append(faded(charge, 1 - turned)) }
            if turned > 0 { marks.append(faded(useStyle, turned)) }
            // As the pulse sweeps the track every tick it passes flares, the unlit ones too, so the
            // whole track lights up once and fades.
            let glow = current?.ring(DialPrint.middle * CGFloat(a - DialPrint.start)) ?? 0
            if glow > 0.02 {
                let shown = turned < 0.5 ? charge : useStyle
                let color = (shown.map { $0.color.alphaComponent > 0.9 } ?? false) ? shown!.color : NSColor.white
                flares.append(DialPrint.mark(a, major: major, color: color.withAlphaComponent((shown == nil ? 0.6 : 1) * glow), glow: 1))
            }
        }
        DialPrint.draw(&ctx, marks)
        if !flares.isEmpty { DialPrint.draw(&ctx, flares, blur: 4) }
    }

    /// The charge at six o'clock with the time under it; turning, the Mac's use with "用电".
    private func drawFigures(_ ctx: inout GraphicsContext) {
        let chargeShown = use == nil ? 1 : max(0, 1 - 2 * useShown)
        if chargeShown > 0 {
            var c = ctx
            c.opacity = chargeShown
            DialPrint.figure(&c, "\(status.percent)", unit: "%", centerX: DialPrint.center.x, capTop: DialPrint.figureTop)
            if let time = BatteryText.time(status) { DialPrint.caption(&c, time) }
        }
        if let use, useShown > 0.5 {
            var c = ctx
            c.opacity = 2 * useShown - 1
            DialPrint.figure(&c, "\(Int(use.load.rounded()))", unit: "W", centerX: DialPrint.center.x, capTop: DialPrint.figureTop)
            DialPrint.caption(&c, "用电")
        }
    }

    /// Each tail's watts beside its free end, outside it; the use watts carry the turn chevron.
    private func drawWatts(_ ctx: inout GraphicsContext) {
        let font = Self.wattsFont, base = Self.wattsBaseline
        func watts(_ value: Double, x: CGFloat, right: Bool) -> CGFloat {
            let n = "\(Int(value.rounded()))", wn = DialPrint.advance(n, font), wu = DialPrint.advance("W", font)
            let x0 = right ? x - wn - wu : x
            DialPrint.text(&ctx, n, font, .white.withAlphaComponent(0.85), x: x0, baseline: base)
            DialPrint.text(&ctx, "W", font, .white.withAlphaComponent(0.45), x: x0 + wn, baseline: base)
            return x0 + wn + wu
        }
        if status.connected, let supply = status.adapterWatts {
            _ = watts(supply, x: Self.supplyTail.points.last!.x - 8, right: true)
        }
        if let load = status.loadWatts {
            let after = watts(load, x: Self.useTail.points.last!.x + 8, right: false)
            if use != nil {
                DialPrint.chevron(&ctx, useShown > 0.5 ? .back : .forward, at: CGPoint(x: after + 6, y: base - font.capHeight / 2),
                                  color: .white.withAlphaComponent(0.3))
            }
        }
    }
}

/// Where the power goes, labelled inside the track: each app's icon and watts, the screen and
/// system with their watts and name, so the ring says what it is even with no app in it.
@MainActor
enum UseLabels {
    static let restName = "屏幕与系统"
    static let radius: CGFloat = 80

    static func draw(_ ctx: inout GraphicsContext, _ use: UseRing, opacity: Double) {
        var c = ctx
        c.opacity = opacity
        let figure = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
        let name = NSFont.systemFont(ofSize: 9.5, weight: .medium)
        for (run, angle) in zip(use.runs, angles(use)) {
            let n = watts(run.watts), wn = DialPrint.advance(n, figure), wu = DialPrint.advance("W", figure)
            let dim = run.group == nil
            // At `radius`, or further in where a wide label would reach the track.
            let size = dim ? CGSize(width: max(wn + wu, DialPrint.advance(restName, name)), height: 26) : CGSize(width: 22, height: 34)
            let reach = abs(CGFloat(cos(angle))) * size.width / 2 + abs(CGFloat(sin(angle))) * size.height / 2
            let p = DialPrint.point(angle, min(radius, DialPrint.inner - DialPrint.majorReach - 3 - reach))
            func wattsLine(baseline: CGFloat) {
                let x0 = p.x - (wn + wu) / 2
                DialPrint.text(&c, n, figure, .white.withAlphaComponent(dim ? 0.42 : 0.85), x: x0, baseline: baseline)
                DialPrint.text(&c, "W", figure, .white.withAlphaComponent(dim ? 0.2 : 0.4), x: x0 + wn, baseline: baseline)
            }
            if let group = run.group {
                c.draw(Image(nsImage: AppLabel.icon(group)), in: CGRect(x: p.x - 10, y: p.y - 14, width: 20, height: 20))
                wattsLine(baseline: p.y + 16)
            } else {
                wattsLine(baseline: p.y)
                DialPrint.text(&c, restName, name, .white.withAlphaComponent(0.3),
                               x: p.x - DialPrint.advance(restName, name) / 2, baseline: p.y + 13)
            }
        }
    }

    /// Whole watts from 10 up, one decimal below.
    static func watts(_ w: Double) -> String {
        w >= 9.95 ? "\(Int(w.rounded()))" : String(format: "%.1f", w)
    }

    /// Each label at the middle of its run, pushed along the track where runs are too short for the
    /// labels to stand apart, clear of the plug at the 0% end and of the track's full end.
    static func angles(_ use: UseRing) -> [Double] {
        let span = DialPrint.end - DialPrint.start, ticks = Double(use.runs.last.map { $0.start + $0.count } ?? 1)
        let gap = 0.56  // about 45pt apart at the labels' radius
        let first = DialPrint.start + 0.4, last = DialPrint.end - 0.3
        var angles = use.runs.map { run in
            DialPrint.start + span * (Double(run.start) + Double(run.count) / 2 - 0.5) / max(1, ticks - 1)
        }
        if let a = angles.first, a < first { angles[0] = first }
        for i in angles.indices.dropFirst() where angles[i] - angles[i - 1] < gap {
            angles[i] = angles[i - 1] + gap
        }
        if let a = angles.last, a > last {
            let shift = a - last
            angles = angles.map { $0 - shift }
        }
        return angles
    }

    static func spoken(_ use: UseRing) -> String {
        let parts = use.runs.map { run in
            "\(run.group.map(AppLabel.name) ?? restName) \(watts(run.watts)) 瓦"
        }
        return "用电 \(watts(use.load)) 瓦：" + parts.joined(separator: "，")
    }
}
