import SwiftUI

/// The clock card, drawn from a snapshot so every state can be rendered without a live clock.
///
/// One graphic: the chosen place's real sun path across its whole local day (and, while it is
/// up, its real moon on the now line), midnight at the left
/// edge and midnight at the right, over a horizon that is also the ruler of that day's hours. Now is
/// a line that walks across the day with the time on top and the sun on it; the path is coloured by
/// the light of each moment and lit where the day has been. When the clock is not following the
/// system, a hollow sun at here's own hour and sun height is here. Above: the city (click to pick another zone) and
/// the date.
///
/// Each time the card opens, and after another city is picked, the day replays once: only time moves.
/// `reveal` runs from 0 to 1 and the now line, the time and the sun run from the shown city's
/// midnight to now, lighting the lived path behind them. Then `settle` runs from 0 to 1 and what is
/// not the sun's day (the moon, here and its label) fades in where it is now. Then the card is still.
struct ClockSunContent: View, Animatable {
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
    static let sunlight = Color(red: 1.0, green: 0.90, blue: 0.74)
    /// Moonlight: a cool silver, always quieter than the sun.
    static let moonlight = Color(red: 0.84, green: 0.88, blue: 0.96)

    private let width = Card.size.width, height = Card.size.height
    /// About how wide 「本地 00:00」 is with its padding.
    private static let localLabelWidth: CGFloat = 62
    private let horizon: CGFloat = 222, nowTop: CGFloat = 100
    /// Where the day's highest and lowest points land, so the day fills the card in any season.
    private let skyTop: CGFloat = 112, groundBottom: CGFloat = 276

    var body: some View {
        let shown = zone.resolved(system: system)
        let axis = Axis(day: Sun.day(of: now, in: shown), left: 18, right: width - 18)
        let progress = min(1, max(0, reveal)), settled = min(1, max(0, settle))
        // The shown city replays its today from midnight; nothing else moves with it.
        let moment = Self.replayed(now, day: axis.day, progress)
        let nowX = axis.x(moment)
        let place = ZoneLocations.location(of: shown, in: locations)
        let here = isComparing ? ZoneLocations.location(of: system, in: locations) : nil
        let sunAltitude = place.map { Sun.altitude(at: moment, at: $0) }
        let localDay = Sun.day(of: now, in: system)
        let sunPath = place.map { Sun.path(over: axis.day, at: $0) } ?? []
        // The sun's day alone sets the heights, so the picture holds still all day.
        let altitudes = sunPath.map(\.altitude)
        let heights = Heights(horizon: horizon, top: skyTop, bottom: groundBottom,
                              highest: altitudes.max() ?? 90, lowest: altitudes.min() ?? -90)
        let localPoint = here.map { here -> CGPoint in
            let hour = now.timeIntervalSince(localDay.start) / localDay.duration
            return CGPoint(x: axis.left + CGFloat(hour) * (axis.right - axis.left),
                           y: heights.y(Sun.altitude(at: now, at: here)))
        }
        let labelOnLeft = localLabelOnLeft(axis: axis, localDay: localDay, place: place, here: here, heights: heights)
        // Where here's ring and label sit, so the hour numbers under them can give way.
        let localMark = localPoint.map { p in
            CGRect(x: labelOnLeft ? p.x - 11 - Self.localLabelWidth : p.x + 11, y: p.y - 8, width: Self.localLabelWidth, height: 16)
                .union(CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
        }
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                drawNowLine(&ctx, x: nowX)
                drawRuler(&ctx, axis: axis, zone: shown, nowX: nowX, mark: localMark, markOpacity: settled)
                drawPath(&ctx, sunPath, axis: axis, heights: heights, lit: moment)
                if let place, settled > 0 {
                    drawMoon(&ctx, x: nowX, Moon.look(at: moment, at: place), south: place.latitude < 0, heights: heights, opacity: settled)
                }
                if let sunAltitude { drawSun(&ctx, x: nowX, altitude: sunAltitude, heights: heights) }
                if let localPoint, settled > 0 { drawLocal(&ctx, x: localPoint.x, y: localPoint.y, opacity: settled) }
            }
            .accessibilityHidden(true)
            HStack(alignment: .center) {
                cityButton(shown)
                Spacer()
                Text(ClockText.date(now, in: shown))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.38))
            }
            .padding(.leading, 14)
            .padding(.trailing, 22)
            .frame(width: width, height: 22)
            .offset(y: 17)
            Text(ClockText.time(moment, in: shown))
                .font(.system(size: 30, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .position(x: min(max(nowX, 56), width - 56), y: nowTop - 20)
            if let localPoint {
                Text("本地 \(ClockText.time(now, in: system))")
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.55))
                    .fixedSize()
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Card.background, in: Capsule())
                    .frame(width: 100, alignment: labelOnLeft ? .trailing : .leading)
                    .position(x: labelOnLeft ? localPoint.x - 11 - 50 : localPoint.x + 11 + 50, y: localPoint.y)
                    .opacity(settled)
            }
        }
        .frame(width: width, height: height)
        .background(Card.background)
        .environment(\.colorScheme, .dark)
    }

    private var isFollowing: Bool { zone == .system }

    /// Local time is marked only when it differs from what the clock shows.
    private var isComparing: Bool {
        guard case .fixed(let fixed) = zone else { return false }
        return ClockText.minutesAhead(fixed, of: system, at: now) != 0
    }

    private func cityButton(_ shown: TimeZone) -> some View {
        Button(action: onPickCity) {
            HStack(spacing: 4) {
                if isFollowing {
                    Image(systemName: "location.fill").font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.4))
                }
                Text(ClockText.city(shown, at: now))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62))
                Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.32))
            }
            .padding(.horizontal, 8)
            .frame(height: 22)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("时区：\(ClockText.city(shown, at: now))\(isFollowing ? "，跟随系统" : "")")
    }

    /// The moment `progress` of the way from the start of `day` to `now`.
    private static func replayed(_ now: Date, day: DateInterval, _ progress: Double) -> Date {
        day.start.addingTimeInterval(now.timeIntervalSince(day.start) * progress)
    }

    /// Which side of its mark the local label takes, decided once from where things end up so it
    /// never flips mid-replay: the right, unless the card's edge or the sun is in the way there.
    private func localLabelOnLeft(axis: Axis, localDay: DateInterval, place: GeoPoint?, here: GeoPoint?, heights: Heights) -> Bool {
        guard let here else { return false }
        let x = axis.left + CGFloat(now.timeIntervalSince(localDay.start) / localDay.duration) * (axis.right - axis.left)
        let localY = heights.y(Sun.altitude(at: now, at: here))
        let w = Self.localLabelWidth
        let roomLeft = x > 11 + w + 8, roomRight = x < width - 11 - w - 8
        guard roomLeft else { return false }
        guard roomRight else { return true }
        if let place {
            let sunX = axis.x(now), sunY = heights.y(Sun.altitude(at: now, at: place))
            let blocksRight = sunX > x && sunX < x + 11 + w + 8 && abs(sunY - localY) < 12
            return blocksRight
        }
        return false
    }

    // MARK: Geometry

    /// The shown place's local day laid across the card, midnight to midnight.
    private struct Axis {
        let day: DateInterval
        let left: CGFloat, right: CGFloat

        func x(_ date: Date) -> CGFloat {
            left + CGFloat(date.timeIntervalSince(day.start) / day.duration) * (right - left)
        }
    }

    /// Height by the sine of the altitude, stretched so the shown sun's noon reaches `top` and its
    /// midnight reaches `bottom`: a winter sun fills the card as a summer one does. The stretch
    /// never passes that of 15°, so a sun that barely rises stays low. The moon or here's sun, when
    /// higher or lower than the shown sun ever goes, stays at the edge of that room.
    private struct Heights {
        let horizon: CGFloat, top: CGFloat, bottom: CGFloat, above: CGFloat, below: CGFloat

        init(horizon: CGFloat, top: CGFloat, bottom: CGFloat, highest: Double, lowest: Double) {
            let floor = sin(15 * Double.pi / 180)
            (self.horizon, self.top, self.bottom) = (horizon, top, bottom)
            above = (horizon - top) / CGFloat(max(sin(highest * .pi / 180), floor))
            below = (bottom - horizon) / CGFloat(max(-sin(lowest * .pi / 180), floor))
        }

        func y(_ altitude: Double) -> CGFloat {
            let s = sin(altitude * .pi / 180)
            return min(max(horizon - CGFloat(s) * (s >= 0 ? above : below), top), bottom)
        }
    }

    /// The light of a moment by the sun's altitude: white-gold high up, amber near the horizon,
    /// rose in twilight, cool blue at night.
    static func light(_ altitude: Double) -> Color {
        typealias RGB = (Double, Double, Double)
        func mix(_ a: RGB, _ b: RGB, _ t: Double) -> Color {
            let t = min(1, max(0, t))
            return Color(red: a.0 + (b.0 - a.0) * t, green: a.1 + (b.1 - a.1) * t, blue: a.2 + (b.2 - a.2) * t)
        }
        let high: RGB = (1.0, 0.90, 0.74), low: RGB = (1.0, 0.64, 0.40)
        let rose: RGB = (0.80, 0.52, 0.62), night: RGB = (0.52, 0.60, 0.82)
        if altitude >= 0 { return mix(low, high, altitude / 12) }
        if altitude >= -6 { return mix(rose, low, (altitude + 6) / 6) }
        return mix(night, rose, (altitude + 18) / 12)
    }

    // MARK: Drawing

    /// A hairline from under the time to the foot of the card.
    private func drawNowLine(_ ctx: inout GraphicsContext, x: CGFloat) {
        var line = Path()
        line.move(to: CGPoint(x: x, y: nowTop))
        line.addLine(to: CGPoint(x: x, y: height - 18))
        ctx.stroke(line, with: .linearGradient(Gradient(colors: [.white.opacity(0.4), .white.opacity(0.12), .white.opacity(0)]),
                                               startPoint: CGPoint(x: 0, y: nowTop), endPoint: CGPoint(x: 0, y: height - 18)),
                   lineWidth: 1)
    }

    /// The horizon, with the day's hours hanging under it: a tick each hour, a longer one and its
    /// number every six, 00 at the left end and 24 at the right.
    private func drawRuler(_ ctx: inout GraphicsContext, axis: Axis, zone: TimeZone, nowX: CGFloat,
                           mark: CGRect?, markOpacity: Double) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        // How much of a part of the ruler shows beside here's ring and label: none under them, as
        // they fade in, coming back over a few points beside them.
        func showing(_ part: CGRect) -> Double {
            guard let mark, part.minY < mark.maxY + 2, part.maxY > mark.minY - 2 else { return 1 }
            let apart = max(mark.minX - part.maxX, part.minX - mark.maxX)
            return 1 - (1 - min(1, max(0, (apart - 2) / 6))) * markOpacity
        }
        var hour = axis.day.start
        while hour <= axis.day.end {
            let px = axis.x(hour), isEnd = hour == axis.day.end
            let hh = isEnd ? 24 : calendar.component(.hour, from: hour), major = hh % 6 == 0
            let length: CGFloat = major ? 7 : 3.5
            var tick = Path()
            tick.move(to: CGPoint(x: px, y: horizon))
            tick.addLine(to: CGPoint(x: px, y: horizon + length))
            let shown = showing(CGRect(x: px - 0.5, y: horizon, width: 1, height: length))
            if shown > 0 { ctx.stroke(tick, with: .color(.white.opacity((major ? 0.45 : 0.22) * shown)), lineWidth: 1) }
            // The number gives way to the line as it passes, fading rather than blinking, and to
            // here's ring and label where they sit on it, as they fade in.
            let clear = min(min(1, max(0, (abs(px - nowX) - 8) / 10)),
                            showing(CGRect(x: px - 7, y: horizon + 11, width: 14, height: 10)))
            if major, clear > 0 {
                ctx.draw(Text(String(format: "%02d", hh)).font(.system(size: 9, weight: .medium)).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.3 * clear)),
                         at: CGPoint(x: px, y: horizon + 16))
            }
            hour = hour.addingTimeInterval(3600)
        }
        // The horizon breaks under here's ring and label, a hair wider than they are.
        let gap = mark.flatMap { m in horizon > m.minY - 2 && horizon < m.maxY + 2 ? m.insetBy(dx: -4, dy: 0) : nil }
        let pieces = gap.map { [(axis.left, max(axis.left, $0.minX), 1.0), ($0.minX, $0.maxX, 1 - markOpacity),
                                (min(axis.right, $0.maxX), axis.right, 1.0)] } ?? [(axis.left, axis.right, 1.0)]
        for (from, to, shown) in pieces where to > from && shown > 0 {
            var line = Path()
            line.move(to: CGPoint(x: max(from, axis.left), y: horizon))
            line.addLine(to: CGPoint(x: min(to, axis.right), y: horizon))
            ctx.stroke(line, with: .color(.white.opacity(0.2 * shown)), lineWidth: 0.5)
        }
    }

    /// The sun's path: glowing up to `lit`, faint after it, dotted once it has set.
    private func drawPath(_ ctx: inout GraphicsContext, _ path: [(date: Date, altitude: Double)], axis: Axis, heights: Heights, lit: Date) {
        var lived: [(Path, Color)] = [], wash = Path()
        for (index, (a, b)) in zip(path, path.dropFirst()).enumerated() {
            let p = CGPoint(x: axis.x(a.date), y: heights.y(a.altitude)), q = CGPoint(x: axis.x(b.date), y: heights.y(b.altitude))
            let color = Self.light((a.altitude + b.altitude) / 2)
            var segment = Path()
            segment.move(to: p)
            segment.addLine(to: q)
            // Up from sunrise to sunset, the same test as the sun's disc.
            if a.altitude >= Sun.horizon || b.altitude >= Sun.horizon {
                if b.date <= lit {
                    lived.append((segment, color))
                    wash.move(to: CGPoint(x: p.x, y: horizon))
                    wash.addLine(to: p)
                    wash.addLine(to: q)
                    wash.addLine(to: CGPoint(x: q.x, y: horizon))
                    wash.closeSubpath()
                } else {
                    ctx.stroke(segment, with: .color(color.opacity(0.38)), lineWidth: 1.2)
                }
            } else if index.isMultiple(of: 2) {
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 0.7, y: p.y - 0.7, width: 1.4, height: 1.4)),
                         with: .color(color.opacity(b.date <= lit ? 0.55 : 0.3)))
            }
        }
        ctx.fill(wash, with: .linearGradient(Gradient(colors: [Self.sunlight.opacity(0.13), Self.sunlight.opacity(0)]),
                                             startPoint: CGPoint(x: 0, y: horizon - 70), endPoint: CGPoint(x: 0, y: horizon)))
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 3))
            for (segment, color) in lived { layer.stroke(segment, with: .color(color), lineWidth: 1.8) }
        }
        for (segment, color) in lived { ctx.stroke(segment, with: .color(color), lineWidth: 1.8) }
    }

    /// The moon on the now line while it is up, in its real phase: the lit part in moonlight, the
    /// rest faint. Waxing is lit on the right in the northern hemisphere, on the left in the south.
    private func drawMoon(_ ctx: inout GraphicsContext, x: CGFloat, _ look: Moon.Look, south: Bool, heights: Heights, opacity: Double) {
        guard look.altitude >= Moon.horizon else { return }
        // Rises and sets softly over its first two degrees rather than popping in.
        let rise = min(1, (look.altitude - Moon.horizon) / 2) * opacity
        let c = CGPoint(x: x, y: heights.y(look.altitude)), r: CGFloat = 4.5
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                 with: .color(Self.moonlight.opacity(0.16 * rise)))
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
        ctx.fill(lit, with: .color(Self.moonlight.opacity(0.92 * rise)))
    }

    /// Here: a hollow sun at its own hour, at the height of its own sun.
    private func drawLocal(_ ctx: inout GraphicsContext, x: CGFloat, y: CGFloat, opacity: Double) {
        let ring = CGRect(x: x - 3.5, y: y - 3.5, width: 7, height: 7)
        ctx.fill(Path(ellipseIn: ring), with: .color(Card.background.opacity(opacity)))
        ctx.stroke(Path(ellipseIn: ring), with: .color(.white.opacity(0.6 * opacity)), lineWidth: 1)
    }

    /// There: the sun glowing in its own light; below the horizon a ring in the colour of the sky.
    private func drawSun(_ ctx: inout GraphicsContext, x: CGFloat, altitude: Double, heights: Heights) {
        let c = CGPoint(x: x, y: heights.y(altitude)), color = Self.light(altitude)
        if altitude >= Sun.horizon {
            let disc = Path(ellipseIn: CGRect(x: c.x - 5.5, y: c.y - 5.5, width: 11, height: 11))
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 9))
                layer.fill(disc, with: .color(color))
            }
            ctx.fill(disc, with: .color(color))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 2.4, y: c.y - 2.4, width: 4.8, height: 4.8)), with: .color(.white))
        } else {
            let ring = CGRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)
            ctx.fill(Path(ellipseIn: ring), with: .color(Card.background))
            ctx.stroke(Path(ellipseIn: ring), with: .color(color.opacity(0.9)), lineWidth: 1.2)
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
                        Circle().fill(ClockSunContent.sunlight).frame(width: 7, height: 7)
                            .shadow(color: ClockSunContent.sunlight, radius: 4)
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
