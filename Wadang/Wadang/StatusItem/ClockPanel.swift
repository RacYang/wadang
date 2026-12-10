import AppKit
import SwiftUI

/// The clock card, drawn from a snapshot so every state can be rendered without a live clock.
///
/// A 24-hour dial in the shared printing (`DialPrint`): midnight at both ends of the track, noon at
/// the top, a tick every half hour. Each tick is as long as the sun is high in the shown city at
/// that moment, in that moment's light, so the track itself is the day; ticks up to now are lit.
/// One 24-hour hand points at now, the sun on its tip. The time sits at six o'clock with the city
/// under it (click to pick another zone); the real moon, in its phase, sits in the ring's opening.
/// When the clock is not following the system, a hollow ring on the track is here, at its own hour.
///
/// Each time the card opens, and after another city is picked, the day replays once: only time moves.
/// `reveal` runs from 0 to 1 and the time, the hand and the lit ticks run from the shown city's
/// midnight to now. Then `settle` runs from 0 to 1 and the moon and here fade in. Then the card is
/// still.
struct ClockDialContent: View, Animatable {
    let now: Date
    let zone: ClockZone
    var system: TimeZone = .autoupdatingCurrent
    var locations: [String: GeoPoint] = ZoneLocations.system
    /// How much of the day so far has replayed: 0 is midnight, 1 is now.
    var reveal = 1.0
    /// How far the moon and here have faded in after the replay: 0 is hidden, 1 is shown.
    var settle = 1.0
    var onPickCity: () -> Void = {}

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(reveal, settle) }
        set { (reveal, settle) = (newValue.first, newValue.second) }
    }

    /// Sunlight, the card's one colour: the sun high in the sky.
    static let sunlight = Color(red: 1.0, green: 0.92, blue: 0.80)
    /// Moonlight: a cool silver, used only for the moon.
    static let moonlight = Color(red: 0.84, green: 0.88, blue: 0.96)

    var body: some View {
        let shown = zone.resolved(system: system)
        let place = ZoneLocations.location(of: shown, in: locations)
        let day = Sun.day(of: now, in: shown)
        let progress = min(1, max(0, reveal)), settled = min(1, max(0, settle))
        // The shown city replays its today from midnight; nothing else moves with it.
        let moment = day.start.addingTimeInterval(now.timeIntervalSince(day.start) * progress)
        let city = ClockText.city(shown, at: now)
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                drawTicks(&ctx, day: day, place: place, lit: moment)
                drawNumerals(&ctx, day: day, zone: shown)
                if let place, settled > 0 {
                    drawMoon(&ctx, Moon.look(at: now, at: place), south: place.latitude < 0, opacity: settled)
                }
                if isComparing, settled > 0 { drawHere(&ctx, day: day, zone: shown, hand: moment, opacity: settled) }
                drawHand(&ctx, day: day, place: place, at: moment)
                DialPrint.figure(&ctx, ClockText.time(moment, in: shown), unit: nil, centerX: DialPrint.center.x,
                                 capTop: DialPrint.figureTop)
                DialPrint.caption(&ctx, city, symbol: isFollowing ? "location.fill" : nil, chevron: .down)
            }
            .accessibilityHidden(true)
            let frame = Self.cityFrame(city, following: isFollowing)
            Button(action: onPickCity) { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .frame(width: frame.width + 16, height: frame.height + 10)
                .position(x: frame.midX, y: frame.midY)
                .accessibilityLabel("\(ClockText.time(now, in: shown))，时区：\(city)\(isFollowing ? "，跟随系统" : "")")
        }
        .frame(width: Card.size.width, height: Card.size.height)
        .background(Card.background)
        .environment(\.colorScheme, .dark)
    }

    private var isFollowing: Bool { zone == .system }

    /// Local time is marked only when it differs from what the clock shows.
    private var isComparing: Bool {
        guard case .fixed(let fixed) = zone else { return false }
        return ClockText.minutesAhead(fixed, of: system, at: now) != 0
    }

    /// Where the city line sits, for its click area.
    static func cityFrame(_ city: String, following: Bool) -> CGRect {
        let width = DialPrint.advance(city, DialPrint.lineFont), lead: CGFloat = following ? 12 : 0, trail: CGFloat = 11
        let font = DialPrint.lineFont
        return CGRect(x: DialPrint.center.x - (lead + width + trail) / 2, y: DialPrint.lineBaseline - font.ascender,
                      width: lead + width + trail, height: font.ascender - font.descender)
    }

    /// Where a moment falls on the track: its share of the local day, so the day the clocks change
    /// is laid out at its real length.
    private static func angle(_ date: Date, in day: DateInterval) -> Double {
        DialPrint.angle(min(1, max(0, date.timeIntervalSince(day.start) / day.duration)))
    }

    /// The light of a moment by the sun's altitude: warm white high up, amber near the horizon,
    /// rose in twilight, blue at night.
    static func light(_ altitude: Double) -> NSColor {
        typealias RGB = (Double, Double, Double)
        func mix(_ a: RGB, _ b: RGB, _ t: Double) -> NSColor {
            let t = min(1, max(0, t))
            return NSColor(srgbRed: a.0 + (b.0 - a.0) * t, green: a.1 + (b.1 - a.1) * t, blue: a.2 + (b.2 - a.2) * t, alpha: 1)
        }
        let high: RGB = (1.0, 0.92, 0.80), low: RGB = (1.0, 0.60, 0.34)
        let rose: RGB = (0.93, 0.42, 0.45), night: RGB = (0.46, 0.55, 0.85)
        if altitude >= 0 { return mix(low, high, altitude / 16) }
        if altitude >= -6 { return mix(rose, low, (altitude + 6) / 6) }
        return mix(night, rose, (altitude + 18) / 12)
    }

    // MARK: drawing

    /// A tick every half hour from midnight, a major every two hours. By day a tick grows in from
    /// the outer hairline as far as the sun is high, the day's highest reaching 15pt inside the
    /// track; by night it keeps to the outer 6pt. Ticks up to `lit` are lit (night ones at 60%);
    /// the rest at 40% (night 26%). A zone with no city has no sun: plain ticks, white.
    private func drawTicks(_ ctx: inout GraphicsContext, day: DateInterval, place: GeoPoint?, lit: Date) {
        DialPrint.hairlines(&ctx)
        let step: TimeInterval = 1800
        let dates = stride(from: 0, through: day.duration + 1, by: step).map { day.start.addingTimeInterval($0) }
        let altitudes = place.map { place in dates.map { Sun.altitude(at: $0, at: place) } }
        let highest = max(1, altitudes?.max() ?? 1)
        var marks: [DialPrint.Mark] = []
        for (i, date) in dates.enumerated() {
            let a = Self.angle(date, in: day), major = i % 4 == 0, isLit = date <= lit
            guard let altitude = altitudes?[i] else {
                marks.append(isLit ? DialPrint.mark(a, major: major, color: .white, glow: 0.85) : DialPrint.unlit(a, major: major))
                continue
            }
            let up = altitude >= 0
            let from = up ? DialPrint.inner - 15 * CGFloat(altitude / highest) : DialPrint.outer - 6
            let opacity = isLit ? (up ? 1 : 0.6) : (up ? 0.4 : 0.26)
            marks.append(DialPrint.Mark(angle: a, from: from,
                                        width: major ? 1.8 : 1.1,
                                        color: Self.light(altitude).withAlphaComponent(opacity), glow: isLit ? 0.85 : 0))
        }
        DialPrint.draw(&ctx, marks)
    }

    /// 6, 12 and 18, thin, inside the track at their own hours.
    private func drawNumerals(_ ctx: inout GraphicsContext, day: DateInterval, zone: TimeZone) {
        for numeral in Self.numerals(day: day, zone: zone) {
            DialPrint.text(&ctx, numeral.text, Self.numeralFont, .white.withAlphaComponent(0.42), x: numeral.frame.minX,
                           baseline: numeral.frame.maxY)
        }
    }

    private static let numeralFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .light)

    /// Each numeral and its cap-height box.
    private static func numerals(day: DateInterval, zone: TimeZone) -> [(text: String, frame: CGRect)] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let font = numeralFont
        return [6, 12, 18].compactMap { hour in
            guard let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day.start) else { return nil }
            let p = DialPrint.point(angle(date, in: day), DialPrint.inner - 30), s = "\(hour)", w = DialPrint.advance(s, font)
            return (s, CGRect(x: p.x - w / 2, y: p.y - font.capHeight / 2, width: w, height: font.capHeight))
        }
    }

    /// The 24-hour hand: a slim shaft out to the track, the sun on its tip, in its own light; below
    /// the horizon a ring in the colour of the night. With no sun to go by, a small white dot.
    private func drawHand(_ ctx: inout GraphicsContext, day: DateInterval, place: GeoPoint?, at moment: Date) {
        let a = Self.angle(moment, in: day), c = DialPrint.point(a, DialPrint.middle)
        let altitude = place.map { Sun.altitude(at: moment, at: $0) }
        let up = altitude.map { $0 >= Sun.horizon } ?? true
        DialPrint.hand(&ctx, angle: a, tip: DialPrint.middle - (up ? 5 : 4.5), blade: nil, shaft: 1.4)
        DialPrint.pivot(&ctx)
        guard let altitude else {
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 2.6, y: c.y - 2.6, width: 5.2, height: 5.2)), with: .color(.white))
            return
        }
        let color = Color(nsColor: Self.light(altitude))
        if up {
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 30, y: c.y - 30, width: 60, height: 60)),
                     with: .radialGradient(Gradient(colors: [color.opacity(0.35), color.opacity(0.06), .clear]),
                                           center: c, startRadius: 0, endRadius: 30))
            ctx.drawLayer { layer in
                layer.addFilter(.shadow(color: color.opacity(0.9), radius: 3))
                layer.fill(Path(ellipseIn: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10)), with: .color(color))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 2.6, y: c.y - 2.6, width: 5.2, height: 5.2)), with: .color(.white))
        } else {
            let ring = CGRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)
            ctx.fill(Path(ellipseIn: ring.insetBy(dx: -2, dy: -2)), with: .color(Card.background))
            ctx.stroke(Path(ellipseIn: ring), with: .color(color.opacity(0.9)), lineWidth: 1.2)
        }
    }

    /// The moon in the ring's opening, like a watch's moon-phase window: the real moon of the shown
    /// city, the lit part in moonlight with a soft glow as bright as it is full, the rest faint.
    /// Waxing is lit on the right in the northern hemisphere, on the left in the south. Below the
    /// horizon it is at 40%, easing over its first two degrees.
    private func drawMoon(_ ctx: inout GraphicsContext, _ look: Moon.Look, south: Bool, opacity: Double) {
        let up = min(1, max(0, (look.altitude - Moon.horizon) / 2))
        var c2 = ctx
        c2.opacity = opacity * (0.4 + 0.6 * up)
        let c = CGPoint(x: DialPrint.center.x, y: DialPrint.openingY), r: CGFloat = 4.5
        let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        c2.drawLayer { layer in
            layer.addFilter(.blur(radius: 6))
            layer.fill(disc, with: .color(Self.moonlight.opacity(0.4 * look.illumination)))
        }
        c2.fill(disc, with: .color(Self.moonlight.opacity(0.16)))
        let side: CGFloat = look.waxing != south ? 1 : -1
        let terminator = r * CGFloat(1 - 2 * look.illumination)
        var lit = Path()
        let steps = 24
        for i in 0...steps {
            let t = Double(i) / Double(steps) * .pi
            let point = CGPoint(x: c.x + side * r * CGFloat(sin(t)), y: c.y - r * CGFloat(cos(t)))
            i == 0 ? lit.move(to: point) : lit.addLine(to: point)
        }
        for i in 0...steps {
            let t = Double(i) / Double(steps) * .pi
            lit.addLine(to: CGPoint(x: c.x + side * terminator * CGFloat(sin(t)), y: c.y + r * CGFloat(cos(t))))
        }
        lit.closeSubpath()
        c2.fill(lit, with: .color(Self.moonlight.opacity(0.92)))
    }

    /// Here: a hollow ring on the outer hairline at here's own hour, "本地 01:16" inside it, clear of
    /// the numerals, the hand and the time: if straight inward is taken, it slides a little along the
    /// track; near midnight, where all of that is the time, it goes up beside the track.
    private func drawHere(_ ctx: inout GraphicsContext, day: DateInterval, zone: TimeZone, hand: Date, opacity: Double) {
        var c = ctx
        c.opacity = opacity
        let localDay = Sun.day(of: now, in: system)
        let a = Self.angle(now, in: localDay), p = DialPrint.point(a, DialPrint.outer)
        let ring = CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)
        c.fill(Path(ellipseIn: ring.insetBy(dx: -2, dy: -2)), with: .color(Card.background))
        c.stroke(Path(ellipseIn: ring), with: .color(.white.opacity(0.55)), lineWidth: 1)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium), s = "本地 \(ClockText.time(now, in: system))"
        let w = DialPrint.advance(s, font), h = font.capHeight
        func box(_ q: CGPoint) -> CGRect { CGRect(x: q.x - w / 2, y: q.y - h / 2, width: w, height: h) }
        // Inside the track, clear of the longest ticks.
        func inside(_ angle: Double, deeper: CGFloat = 0) -> CGPoint {
            let reach = abs(CGFloat(cos(angle))) * w / 2 + abs(CGFloat(sin(angle))) * h / 2
            return DialPrint.point(angle, DialPrint.inner - 22 - reach - deeper)
        }
        let figures = CGRect(x: 88, y: DialPrint.figureTop - 10, width: 124, height: DialPrint.lineBaseline + 8 - DialPrint.figureTop + 10)
        let taken = Self.numerals(day: day, zone: zone).map { $0.frame.insetBy(dx: -4, dy: -4) } + [figures]
        let handAngle = Self.angle(hand, in: day)
        let handEnds = (DialPrint.point(handAngle + .pi, 13), DialPrint.point(handAngle, DialPrint.middle))
        func isClear(_ q: CGPoint) -> Bool {
            let r = box(q).insetBy(dx: -3, dy: -3)
            if taken.contains(where: { $0.intersects(r) }) { return false }
            return !(0...40).contains { i in
                let t = CGFloat(i) / 40
                return r.contains(CGPoint(x: handEnds.0.x + (handEnds.1.x - handEnds.0.x) * t,
                                          y: handEnds.0.y + (handEnds.1.y - handEnds.0.y) * t))
            }
        }
        let slides: [Double] = [0, 0.12, -0.12, 0.24, -0.24, 0.36, -0.36, 0.5, -0.5, 0.64, -0.64]
        let spots = slides.flatMap { slide in [0, 12].map { inside(a + slide, deeper: $0) } }
        var q: CGPoint
        if let found = spots.first(where: isClear) {
            q = found
        } else {
            q = inside(a)
            if box(q).intersects(figures) {
                q.y = figures.minY - h / 2 - 2
                q.x = q.x < DialPrint.center.x ? max(q.x, p.x + 10 + w / 2) : min(q.x, p.x - 10 - w / 2)
            }
        }
        DialPrint.haloed(&c) { layer in
            DialPrint.text(&layer, s, font, .white.withAlphaComponent(0.5), x: q.x - w / 2, baseline: q.y + h / 2)
        }
    }
}

/// The zone list on the same card: a search field, "跟随系统" first, then every zone west to east
/// with its time. The current choice carries the card's sun.
struct ClockPickerContent<Field: View>: View {
    let now: Date
    let zone: ClockZone
    var system: TimeZone = .autoupdatingCurrent
    let results: [ClockZoneCatalog.Entry]
    let showsFollowSystem: Bool
    /// The search field; the live panel passes a text field, renders pass static text.
    let field: Field
    var scrolls = true
    var onBack: () -> Void = {}
    var onPick: (ClockZone) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(width: 26, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回")
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.38))
                    field
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(.white.opacity(0.07), in: Capsule())
            }
            .padding(.horizontal, 12)
            .padding(.top, 14)
            .padding(.bottom, 8)
            rows
        }
        .frame(width: Card.size.width, height: Card.size.height, alignment: .top)
        .background(Card.background)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var rows: some View {
        if scrolls {
            // Lazy: only the rows on screen are built. All 400-odd at once made opening the list slow.
            ZoneScroll(selectedID: selectedID) {
                LazyVStack(spacing: 0) { rowContent }
                    .scrollTargetLayout()
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
            }
        } else {
            VStack(spacing: 0) { rowContent }
                .padding(.horizontal, 8)
                .frame(maxHeight: .infinity, alignment: .top)
                .clipped()
        }
    }

    /// The chosen zone's row, when it is in the list, so the list opens on it.
    private var selectedID: String? {
        guard case .fixed(let fixed) = zone, results.contains(where: { $0.id == fixed.identifier }) else { return nil }
        return fixed.identifier
    }

    @ViewBuilder
    private var rowContent: some View {
        if showsFollowSystem {
            ZoneRow(selected: zone == .system, leading: "location.fill", title: "跟随系统",
                    detail: ClockText.city(system, at: now), time: ClockText.time(now, in: system)) {
                onPick(.system)
            }
        }
        ForEach(results) { entry in
            ZoneRow(selected: zone == .fixed(entry.zone), leading: nil, title: entry.city,
                    detail: entry.offset, time: ClockText.time(now, in: entry.zone)) {
                onPick(.fixed(entry.zone))
            }
        }
    }
}

/// A scroll view that opens centred on `selectedID`. The position is set before the first layout
/// (a `scrollTo` from `onAppear` runs before the lazy rows exist and can miss).
private struct ZoneScroll<Content: View>: View {
    @State private var position: String?
    let content: Content

    init(selectedID: String?, @ViewBuilder content: () -> Content) {
        _position = State(initialValue: selectedID)
        self.content = content()
    }

    var body: some View {
        ScrollView { content }
            .scrollIndicators(.never)
            .scrollPosition(id: $position, anchor: .center)
    }
}

private struct ZoneRow: View {
    let selected: Bool
    let leading: String?
    let title: String
    let detail: String
    let time: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    if selected {
                        Circle().fill(ClockDialContent.sunlight).frame(width: 7, height: 7)
                            .shadow(color: ClockDialContent.sunlight, radius: 4)
                    } else if let leading {
                        Image(systemName: leading).font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.4))
                    }
                }
                .frame(width: 14)
                Text(title).font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(selected ? 0.95 : 0.78))
                Text(detail).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.32))
                Spacer(minLength: 8)
                Text(time).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(.white.opacity(selected ? 0.9 : 0.5))
            }
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background(.white.opacity(hovering ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)，\(detail)，\(time)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hovering = $0 }
    }
}
