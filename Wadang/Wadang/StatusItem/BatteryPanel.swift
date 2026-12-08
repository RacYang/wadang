import SwiftUI

/// The dropdown panel bound to live data.
struct BatteryPanel: View {
    let monitor: BatteryMonitor
    let appPower: AppPowerMonitor
    let visibility: CardVisibility
    let mode: BatteryCardMode

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let use = monitor.status?.loadWatts.map { UseRing(load: $0, apps: appPower.apps) }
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

/// One dial drawn from a status snapshot, so every state can be rendered without live data.
///
/// The picture carries the state; text is kept to the charge, the time and the two power figures.
/// The ring of 60 ticks is the charge; the next half hour is drawn in the state colour (ahead of
/// the charge while charging, eating its end while draining). The cord running from the ring out of
/// the bottom edge glows on external power and is an empty 16% line on battery. What the adapter
/// supplies sits by the cable; what the Mac uses sits across the card, since it does not come
/// through the cable.
///
/// Tapping the use figure turns the same ring into where the power goes (`UseRing`): the ticks
/// change over one by one from the 0% end, the middle changes from the charge to the Mac's use,
/// and the labels come in last, each inside its own run of ticks.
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
    /// Tapping the use figure turns the ring; nil for still renders.
    var onToggleUse: (() -> Void)? = nil

    nonisolated var animatableData: Double {
        get { useShown }
        set { useShown = newValue }
    }

    private let center = CGPoint(x: 150, y: 140)

    var body: some View {
        ZStack {
            if let status {
                Dial(status: status, center: center, animates: animates, moment: moment,
                     use: use, useShown: use == nil ? 0 : useShown)
                charge(status)
                    .opacity(use == nil ? 1 : max(0, 1 - 2 * useShown))
                if let use, useShown > 0 {
                    UseFace(use: use, center: center, shown: useShown)
                }
                footer(status)
            } else {
                Text("读不到电池数据")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(width: Card.size.width, height: Card.size.height)
        .background(Card.background)
        .environment(\.colorScheme, .dark)
    }

    /// The percentage centred on its digits alone, with the sign hung off the cap line; the time
    /// below it when there is one.
    @ViewBuilder
    private func charge(_ status: BatteryStatus) -> some View {
        let time = BatteryText.time(status)
        // SF Pro's cap height is 0.7046 em; lifting the sign's baseline by the difference lines up the cap tops.
        let capRise = 0.7046 * (Self.digitSize - Self.signSize)
        Text("\(status.percent)")
            // Proportional digits: tabular ones leave a hole beside a "1" that pushes the sign away.
            .font(.system(size: Self.digitSize, weight: .semibold))
            .tracking(-1.5)
            .foregroundStyle(.white)
            .overlay(alignment: Alignment(horizontal: .trailing, vertical: .firstTextBaseline)) {
                Text("%")
                    .font(.system(size: Self.signSize, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize()
                    .alignmentGuide(.trailing) { $0[.leading] - 2 }
                    .alignmentGuide(.firstTextBaseline) { $0[.firstTextBaseline] + capRise }
            }
            .position(x: center.x, y: center.y - (time == nil ? 0 : 8))
        if let time {
            Text(time)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.5))
                .position(x: center.x, y: center.y + 38)
        }
    }

    private static let digitSize: CGFloat = 72
    private static let signSize: CGFloat = 20

    /// What the adapter supplies sits by the cable it comes down; what the Mac uses does not go
    /// through the cable, so it sits across the card, mirrored about the centre, under the ring's
    /// full end. On battery the supply figure stays in place, dimmed with the cable, so the layout
    /// does not change when the plug comes out.
    @ViewBuilder
    private func footer(_ status: BatteryStatus) -> some View {
        let gap: CGFloat = 16, y = center.y + 128
        let inner = Dial.cordX(center: center) - gap
        let supply = status.connected ? status.adapterWatts : 0
        if let supply {
            FootFigure(watts: supply, caption: "供电", alignment: .trailing, dimmed: !status.connected)
                .frame(width: inner, alignment: .trailing)
                .position(x: inner / 2, y: y)
        }
        if let load = status.loadWatts {
            let turns = use != nil && onToggleUse != nil
            let figure = FootFigure(watts: load, caption: "用电", alignment: .leading, dimmed: false,
                                    turn: turns ? (useShown > 0.5 ? .back : .forward) : nil)
            Group {
                if turns, let onToggleUse {
                    Button(action: onToggleUse) { figure.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(useShown > 0.5 ? "返回电量" : "各应用用电")
                } else {
                    figure
                }
            }
            .frame(width: inner, alignment: .leading)
            .position(x: Card.size.width - inner / 2, y: y)
        }
    }
}

/// A power figure over its caption, the unit faded so the number leads. A figure that turns the
/// ring carries a small chevron after its caption, as the clock's city does.
private struct FootFigure: View {
    enum Turn { case forward, back }

    let watts: Double
    let caption: String
    let alignment: HorizontalAlignment
    let dimmed: Bool
    var turn: Turn? = nil

    var body: some View {
        VStack(alignment: alignment, spacing: 1) {
            Text("\(Text("\(Int(watts.rounded()))"))\(Text("W").foregroundStyle(.white.opacity(dimmed ? 0.14 : 0.45)))")
                .font(.system(size: 15, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(dimmed ? 0.24 : 0.85))
            HStack(spacing: 3) {
                Text(caption)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(dimmed ? 0.16 : 0.38))
                if let turn {
                    Image(systemName: turn == .forward ? "chevron.right" : "chevron.left")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(.white.opacity(0.3))
                }
            }
        }
        .fixedSize()
    }
}

/// The middle and the labels when the ring shows where the power goes: the Mac's use as large as
/// the charge was, each app's icon and watts just inside its run of ticks, and the screen and
/// system named with their watts, so the ring says what it is even with no app in it. They come in
/// after the ticks have changed over.
private struct UseFace: View {
    let use: UseRing
    let center: CGPoint
    let shown: Double

    var body: some View {
        let middle = max(0, 2 * shown - 1)
        let labels = min(1, max(0, (shown - 0.55) / 0.45))
        ZStack {
            VStack(spacing: 4) {
                // Whole watts, as under the use line.
                Text("\(Int(use.load.rounded()))")
                    .font(.system(size: 64, weight: .semibold))
                    .tracking(-1.5)
                    .foregroundStyle(.white)
                    .overlay(alignment: Alignment(horizontal: .trailing, vertical: .firstTextBaseline)) {
                        Text("W")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.5))
                            .fixedSize()
                            .alignmentGuide(.trailing) { $0[.leading] - 2 }
                            .alignmentGuide(.firstTextBaseline) { $0[.firstTextBaseline] + 0.7046 * 44 }
                    }
                Text("用电")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .position(x: center.x, y: center.y + 4)
            .opacity(middle)
            ForEach(Array(Self.labelAngles(use).enumerated()), id: \.offset) { i, angle in
                    let radius: CGFloat = 80
                    label(use.runs[i])
                        .position(x: center.x + radius * CGFloat(cos(angle)), y: center.y + radius * CGFloat(sin(angle)) + 5)
            }
            .opacity(labels)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(use))
    }

    @ViewBuilder
    private func label(_ run: UseRing.Run) -> some View {
        if let group = run.group {
            VStack(spacing: 3) {
                Image(nsImage: AppLabel.icon(group)).resizable().frame(width: 20, height: 20)
                figure(run.watts, dim: false)
            }
        } else {
            VStack(spacing: 2) {
                figure(run.watts, dim: true)
                Text(Self.restName).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.3))
            }
        }
    }

    private func figure(_ watts: Double, dim: Bool) -> some View {
        Text("\(Text(Self.watts(watts)))\(Text("W").foregroundStyle(.white.opacity(dim ? 0.2 : 0.4)))")
            .font(.system(size: 9.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(dim ? 0.42 : 0.85))
            .fixedSize()
    }

    static let restName = "屏幕与系统"

    /// Whole watts from 10 up, one decimal below.
    static func watts(_ w: Double) -> String {
        w >= 9.95 ? "\(Int(w.rounded()))" : String(format: "%.1f", w)
    }

    /// Each label at the middle of its run, pushed along the ring where runs are too short for the
    /// labels to stand apart. Labels keep clear of the plug at the 0% end and of the middle's hung
    /// W on the right, where a label would touch it.
    static func labelAngles(_ use: UseRing) -> [Double] {
        let span = Dial.end - Dial.start
        let gap = 0.56  // about 45pt apart at the labels' radius
        let clearOfPlug = Dial.start + 0.4
        let besideW = (2 * Double.pi - 0.8)...(2 * Double.pi + 0.4)
        var angles = use.runs.map { run in
            Dial.start + span * (Double(run.start) + Double(run.count) / 2) / Double(Dial.ticks)
        }
        if let first = angles.first, first < clearOfPlug { angles[0] = clearOfPlug }
        for i in angles.indices.dropFirst() where angles[i] - angles[i - 1] < gap {
            angles[i] = angles[i - 1] + gap
        }
        // Out of the W's way: up above it, unless it is the last label and nearer below.
        for i in angles.indices where besideW.contains(angles[i]) {
            let below = i == angles.count - 1 && besideW.upperBound - angles[i] < angles[i] - besideW.lowerBound
            angles[i] = below ? besideW.upperBound : besideW.lowerBound
        }
        for i in angles.indices.dropLast().reversed() where angles[i + 1] - angles[i] < gap {
            angles[i] = angles[i + 1] - gap
        }
        if let last = angles.last, last > Dial.end - 0.2 {
            let shift = last - (Dial.end - 0.2)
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

/// State colour, matching the system's battery colours.
struct PanelTone {
    let color: Color

    init(_ label: BatteryStatus.Label?) {
        switch label {
        case .charging, .slowCharging: color = Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
        case .insufficientPower: color = Color(red: 1, green: 159 / 255, blue: 10 / 255)
        case .lowBattery: color = Color(red: 1, green: 69 / 255, blue: 58 / 255)
        case .lowPowerMode: color = Color(red: 1, green: 214 / 255, blue: 10 / 255)
        case .charged, .chargingPaused, nil: color = .white.opacity(0.6)
        }
    }
}

/// The tick ring and the cord, lit on external power.
private struct Dial: View {
    let status: BatteryStatus
    let center: CGPoint
    let animates: Bool
    let moment: Double?
    var use: UseRing? = nil
    var useShown = 0.0

    static let ticks = 60
    static let start = Double.pi * 0.75
    static let end = Double.pi * 2.25

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// When each pulse set off, kept across frames so a change in watts only spaces out the
    /// pulses still to come and never restarts one on its way.
    @State private var schedule = Schedule()

    /// Runs only while the card is on screen; with Reduce Motion on, it holds still.
    var body: some View {
        let still = reduceMotion || !animates
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { timeline in
            let rhythm = PanelRhythm(status: status)
            let current: Current? = {
                guard rhythm.interval != nil else { return nil }
                if still {
                    // A still render shows the pulse `moment` seconds into its run.
                    return moment.map { Current(rhythm: rhythm, center: center, launches: [0], time: $0) }
                }
                let time = timeline.date.timeIntervalSinceReferenceDate
                schedule.pulses.advance(to: time, interval: rhythm.interval)
                return Current(rhythm: rhythm, center: center, launches: schedule.pulses.launches, time: time)
            }()
            Canvas { ctx, size in
                drawCord(&ctx, height: size.height, current: current)
                drawUseLine(&ctx, height: size.height, current: current)
                drawTicks(&ctx, current: current)
            }
        }
    }

    /// Holds the schedule by reference, so advancing it while drawing does not redraw the view.
    private final class Schedule {
        var pulses = PulseSchedule()
    }

    /// The current at one moment. One route laid end to end: up the cable into the plug, round the
    /// ring from its 0% end to its full end, then down the use line. On battery the route starts
    /// at the ring. Places on it are distances from its start.
    struct Current {
        private let ages: [Double]
        private let length: CGFloat
        /// Where the ring starts on the route: past the cable, or at once on battery.
        private let ringStart: CGFloat
        /// The cable's length up to the plug's face, in points.
        let cableLength: CGFloat

        init(rhythm: PanelRhythm, center: CGPoint, launches: [Double], time: Double) {
            // Every line reaches below the card, whose height is fixed; the use line mirrors the cable.
            let line = Dial.length(of: Dial.cableRoute(center: center, height: Card.size.height))
            cableLength = line
            ringStart = rhythm.fromAdapter ? line : 0
            length = ringStart + Self.ringLength + line
            ages = launches.map { time - $0 }
        }

        private static let ringLength = Dial.ringRadius * CGFloat(Dial.end - Dial.start)

        private func glow(_ distance: CGFloat) -> Double {
            let fraction = Double(distance / length)
            return ages.reduce(0) { max($0, PanelRhythm.glow(at: fraction, age: $1)) }
        }

        /// On the cable, `distance` up from its bottom end.
        func cable(_ distance: CGFloat) -> Double { ringStart > 0 ? glow(distance) : 0 }

        /// On the ring, `distance` round it from the 0% end.
        func ring(_ distance: CGFloat) -> Double { glow(ringStart + distance) }

        /// On the use line, `distance` down from the ring's full end.
        func useLine(_ distance: CGFloat) -> Double { glow(ringStart + Self.ringLength + distance) }
    }

    /// A MagSafe 3 plug snapped onto the 0% end of the ring, the way it sits on the left side of a
    /// MacBook: the plug points straight out of the port, the cable leaves its tail in the same
    /// direction and then hangs down out of the card. The plug's light keeps its real meaning, amber
    /// until the battery is full and green once it is. On battery the plug has come off: it sits a
    /// little away from the ring, drawn in the empty-tick colour, with no light.
    private func drawCord(_ ctx: inout GraphicsContext, height: CGFloat, current: Current?) {
        let g = Self.plugGeometry(center: center, connected: status.connected)
        let toWorld = CGAffineTransform(a: g.out.x, b: g.out.y, c: g.side.x, d: g.side.y, tx: g.port.x, ty: g.port.y)

        let body = Path(roundedRect: CGRect(x: g.gap, y: -Self.plugWidth / 2, width: Self.plugDepth, height: Self.plugWidth),
                        cornerRadius: 3.6, style: .continuous).applying(toWorld)
        var relief = Path()
        let tail = g.gap + Self.plugDepth
        relief.move(to: CGPoint(x: tail - 0.5, y: -3))
        relief.addQuadCurve(to: CGPoint(x: tail + Self.reliefLength, y: -1.3), control: CGPoint(x: tail + 2.5, y: -2.6))
        relief.addLine(to: CGPoint(x: tail + Self.reliefLength, y: 1.3))
        relief.addQuadCurve(to: CGPoint(x: tail - 0.5, y: 3), control: CGPoint(x: tail + 2.5, y: 2.6))
        relief.closeSubpath()
        relief = relief.applying(toWorld)

        var cable = Path()
        cable.move(to: g.cableStart)
        cable.addCurve(to: CGPoint(x: Self.cordX(center: center), y: g.cableStart.y + 44),
                       control1: CGPoint(x: g.cableStart.x + g.out.x * 20, y: g.cableStart.y + g.out.y * 20),
                       control2: CGPoint(x: Self.cordX(center: center), y: g.cableStart.y + 22))
        cable.addLine(to: CGPoint(x: Self.cordX(center: center), y: height + 4))

        guard status.connected else {
            let dim = GraphicsContext.Shading.color(.white.opacity(0.16))
            ctx.stroke(cable, with: dim, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            ctx.fill(relief, with: dim)
            ctx.stroke(body, with: dim, style: StrokeStyle(lineWidth: 1.6))
            return
        }
        // The cable itself stays quiet so the pulse along it reads.
        ctx.stroke(cable, with: .color(.white.opacity(0.32)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
        var plugGlow = 0.0
        if let current {
            // The pulse runs up the cable, so a point's place counts back from the plug.
            drawPulse(&ctx, along: Self.cableRoute(center: center, height: height), width: 2.6, color: .white) {
                current.cable(current.cableLength - $0)
            }
            plugGlow = current.cable(current.cableLength - Self.plugDepth / 2)
        }
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: .white.opacity(0.75), radius: 2.5 + 4 * plugGlow))
            layer.fill(relief, with: .color(.white))
            layer.fill(body, with: .color(.white))
        }
        // The light sits on the plug's top face, near the port.
        let light = CGPoint(x: g.gap + 3.4, y: 0).applying(toWorld)
        let full = status.label == .charged
        let color = full ? Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255) : Color(red: 1, green: 159 / 255, blue: 10 / 255)
        ctx.fill(Path(ellipseIn: CGRect(x: light.x - 2.3, y: light.y - 2.3, width: 4.6, height: 4.6)), with: .color(.black.opacity(0.55)))
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: color, radius: 2.6))
            layer.fill(Path(ellipseIn: CGRect(x: light.x - 1.5, y: light.y - 1.5, width: 3, height: 3)), with: .color(color))
        }
    }

    /// What the Mac uses leaves by a second line, the mirror of the cable, from the ring's full end:
    /// it never goes through the cable. The line is as smooth as the cable and thicker the more the
    /// Mac uses; the pulse leaves the ring down it.
    private func drawUseLine(_ ctx: inout GraphicsContext, height: CGFloat, current: Current?) {
        guard let load = status.loadWatts else { return }
        let route = Self.cableRoute(center: center, height: height).map { CGPoint(x: 2 * center.x - $0.x, y: $0.y) }
        var line = Path()
        line.addLines(route)
        let share = min(load, Self.fullScale) / Self.fullScale
        let width = 1.6 + 1.8 * share
        ctx.stroke(line, with: .color(.white.opacity(0.22 + 0.15 * share)),
                   style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        if let current {
            drawPulse(&ctx, along: route, width: width, color: .white) { current.useLine($0) }
        }
    }

    /// A pulse lighting a line: each short piece glows as brightly as `glow` says at its distance
    /// along `points`.
    private func drawPulse(_ ctx: inout GraphicsContext, along points: [CGPoint], width: CGFloat, color: Color,
                           glow: (CGFloat) -> Double) {
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: color.opacity(0.9), radius: 3))
            var walked: CGFloat = 0
            for (a, b) in zip(points, points.dropFirst()) {
                let step = hypot(b.x - a.x, b.y - a.y)
                let g = glow(walked + step / 2)
                walked += step
                guard g > 0.02 else { continue }
                var piece = Path()
                piece.move(to: a)
                piece.addLine(to: b)
                // Butt ends, so neighbouring pieces meet without doubling up into beads.
                layer.stroke(piece, with: .color(color.opacity(g)), style: StrokeStyle(lineWidth: width + 0.6, lineCap: .butt))
            }
        }
    }

    /// The use line is at its thickest and brightest from this use up.
    static let fullScale = 80.0

    /// The cable's route from the plug's face at the ring's 0% end out to below the card, as
    /// points: out of the port, curving down, then straight down. Mirrored about the centre it is
    /// the use line from the ring's full end.
    static func cableRoute(center: CGPoint, height: CGFloat) -> [CGPoint] {
        let g = plugGeometry(center: center, connected: true)
        let start = CGPoint(x: g.port.x + g.out.x * g.gap, y: g.port.y + g.out.y * g.gap)
        let p0 = g.cableStart
        let c1 = CGPoint(x: g.cableStart.x + g.out.x * 20, y: g.cableStart.y + g.out.y * 20)
        let x = cordX(center: center)
        let c2 = CGPoint(x: x, y: g.cableStart.y + 22), p3 = CGPoint(x: x, y: g.cableStart.y + 44)
        var points: [CGPoint] = []
        for k in 0..<8 {
            let t = CGFloat(k) / 8
            points.append(CGPoint(x: start.x + (p0.x - start.x) * t, y: start.y + (p0.y - start.y) * t))
        }
        for k in 0...48 {
            let t = CGFloat(k) / 48, u = 1 - t
            points.append(CGPoint(x: u * u * u * p0.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * p3.x,
                                  y: u * u * u * p0.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * p3.y))
        }
        var y = p3.y + 2
        while y < height + 4 { points.append(CGPoint(x: x, y: y)); y += 2 }
        return points
    }

    static func length(of points: [CGPoint]) -> CGFloat {
        zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

    /// Seen from above a MagSafe 3 plug is wider than it is deep; across the ring it spans the same
    /// band as a lit tick, so it reads as the ring's end cap.
    static let plugWidth: CGFloat = 15
    static let plugDepth: CGFloat = 10.5
    static let reliefLength: CGFloat = 5
    /// The middle of the tick band, where the plug sits and the pulses run.
    static let ringRadius: CGFloat = 106

    /// Where the cable leaves the bottom edge; the supply figure sits beside it.
    static func cordX(center: CGPoint) -> CGFloat {
        plugGeometry(center: center, connected: true).cableStart.x + 20
    }

    /// The port is the ring's 0% end; `out` points away from the ring along it, `side` across it.
    private static func plugGeometry(center: CGPoint, connected: Bool) -> (port: CGPoint, out: CGPoint, side: CGPoint, gap: CGFloat, cableStart: CGPoint) {
        let r = ringRadius
        let c = CGFloat(cos(start)), s = CGFloat(sin(start))
        let port = CGPoint(x: center.x + r * c, y: center.y + r * s)
        let out = CGPoint(x: s, y: -c)
        let side = CGPoint(x: c, y: s)
        let gap: CGFloat = connected ? 2 : 8
        let reach = gap + plugDepth + reliefLength
        return (port, out, side, gap, CGPoint(x: port.x + out.x * reach, y: port.y + out.y * reach))
    }

    private func drawTicks(_ ctx: inout GraphicsContext, current: Current?) {
        let n = Self.ticks
        let tone = PanelTone(status.label)
        let lit = Int((Double(status.percent) / 100 * Double(n)).rounded())
        let forecastTicks = Int((abs(status.forecast) * Double(n)).rounded())
        let f = min(status.forecast < 0 ? lit : n - lit, max(status.forecast == 0 ? 0 : 1, forecastTicks))

        // The use face: which run each tick belongs to, and whether that run is the screen and system.
        var runOf: [Int: Bool] = [:]
        if let use {
            for run in use.runs { for i in run.start..<(run.start + run.count) { runOf[i] = run.group == nil } }
        }

        var white: [(Path, Double)] = [], accent: [(Path, Double)] = [], dim: [(Path, Double)] = []
        var empty: [(Path, Double)] = []
        // As the pulse sweeps the ring every tick it passes flares, the empty ones too, so the
        // whole ring lights up once and fades.
        var flares: [(Path, Double, Bool)] = []
        for i in 0..<n {
            let a = Self.start + (Self.end - Self.start) * (Double(i) + 0.5) / Double(n)
            let style: (accent: Bool, opacity: Double)?
            if status.forecast > 0 {
                style = i < lit ? (false, 1) : i < lit + f ? (true, 1 - Double(i - lit) / Double(f + 2)) : nil
            } else if status.forecast == 0 {
                style = i < lit ? (false, 1) : nil
            } else if status.label == .lowPowerMode {
                style = i < lit - f ? (true, 1) : i < lit ? (true, 0.4) : nil
            } else {
                style = i < lit - f ? (false, 1) : i < lit ? (true, 1) : nil
            }
            // Turning to the use face, the ticks change over one after another from the 0% end.
            let turned = min(1, max(0, useShown * 1.6 - Double(i) / Double(n) * 0.6))
            let glow = current?.ring(Self.ringRadius * CGFloat(a - Self.start)) ?? 0
            let tick = line(a, 98, 114), small = line(a, 104, 108)
            if turned < 1 {
                if let style {
                    if style.accent { accent.append((tick, style.opacity * (1 - turned))) } else { white.append((tick, 1 - turned)) }
                } else {
                    empty.append((small, 1 - turned))
                }
            }
            if turned > 0 {
                switch runOf[i] {
                case false?: white.append((tick, turned))
                case true?: dim.append((tick, turned))
                case nil: empty.append((small, turned))
                }
            }
            let isLit = turned < 0.5 ? style != nil : runOf[i] != nil
            if glow > 0.02 {
                if isLit {
                    flares.append((tick, glow, turned < 0.5 && style?.accent == true))
                } else {
                    flares.append((line(a, 104 - 4 * glow, 108 + 4 * glow), 0.55 * glow, false))
                }
            }
        }

        for (tick, opacity) in empty {
            ctx.stroke(tick, with: .color(.white.opacity(0.16 * opacity)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        // The screen and system: lit, but quieter than the apps and without their glow.
        for (tick, opacity) in dim {
            ctx.stroke(tick, with: .color(.white.opacity(0.28 * opacity)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: .white.opacity(0.7), radius: 2.2))
            for (tick, opacity) in white {
                layer.stroke(tick, with: .color(.white.opacity(opacity)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: tone.color.opacity(0.8), radius: 3))
            for (tick, opacity) in accent {
                layer.stroke(tick, with: .color(tone.color.opacity(opacity)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
        guard !flares.isEmpty else { return }
        ctx.drawLayer { layer in
            layer.addFilter(.shadow(color: .white.opacity(0.95), radius: 6))
            for (tick, glow, isAccent) in flares {
                layer.stroke(tick, with: .color((isAccent ? tone.color : .white).opacity(glow)),
                             style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
    }

    private func line(_ angle: Double, _ r0: CGFloat, _ r1: CGFloat) -> Path {
        let c = CGFloat(cos(angle)), s = CGFloat(sin(angle))
        var p = Path()
        p.move(to: CGPoint(x: center.x + r0 * c, y: center.y + r0 * s))
        p.addLine(to: CGPoint(x: center.x + r1 * c, y: center.y + r1 * s))
        return p
    }
}
