import SwiftUI

/// The clock card, drawn from a snapshot so every state can be rendered without a live clock.
///
/// Above: the city (click to pick another zone), the date, and the time large. Below, one graphic:
/// the shown place's whole local day as one continuous wave, the sun's real height from midnight at
/// the left to midnight at the right, at one scale above and below a horizon line, so a winter day
/// is a low arc over a deep night. The wave is drawn in the light of each moment and lit up to now;
/// the sun sits on it at now, and the only atmosphere is the glow where the sun meets the horizon.
/// While it is up the real moon is at now as well. When the clock is not following the system, a
/// hollow ring at here's own hour and sun height is here.
///
/// Each time the card opens, and after another city is picked, the day replays once: only time moves.
/// `reveal` runs from 0 to 1 and the time, the sun and the lit wave run from the shown city's
/// midnight to now. Then `settle` runs from 0 to 1 and what is not the sun's day (the moon, here
/// and its label) fades in where it is now. Then the card is still.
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
    static let sunlight = Color(red: 1.0, green: 0.92, blue: 0.80)
    /// Moonlight: a cool silver, always quieter than the sun.
    static let moonlight = Color(red: 0.84, green: 0.88, blue: 0.96)

    private let width = Card.size.width, height = Card.size.height
    /// About how wide 「本地 00:00」 is.
    private static let localLabelWidth: CGFloat = 56
    /// The band the whole day's wave fills, crest to trough.
    private static let waveTop: CGFloat = 128, waveBottom: CGFloat = 244

    var body: some View {
        let shown = zone.resolved(system: system)
        let place = ZoneLocations.location(of: shown, in: locations)
        let wave = Wave(day: Sun.day(of: now, in: shown), path: place.map { Sun.path(over: Sun.day(of: now, in: shown), at: $0) } ?? [],
                        left: 22, right: width - 22, top: Self.waveTop, bottom: Self.waveBottom)
        let progress = min(1, max(0, reveal)), settled = min(1, max(0, settle))
        // The shown city replays its today from midnight; nothing else moves with it.
        let moment = Self.replayed(now, day: wave.day, progress)
        let sunAltitude = place.map { Sun.altitude(at: moment, at: $0) }
        let sun = sunAltitude.map { CGPoint(x: wave.x(moment), y: wave.y($0)) }
        let here = isComparing ? ZoneLocations.location(of: system, in: locations) : nil
        let localDay = Sun.day(of: now, in: system)
        let localPoint = here.map { here in
            CGPoint(x: wave.left + CGFloat(now.timeIntervalSince(localDay.start) / localDay.duration) * (wave.right - wave.left),
                    y: wave.clamped(Sun.altitude(at: now, at: here)))
        }
        let labelOnLeft = localLabelOnLeft(localPoint, sun: place.map { CGPoint(x: wave.x(now), y: wave.y(Sun.altitude(at: now, at: $0))) })
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                if let sunAltitude, let sun { drawGlow(&ctx, sun: sun, altitude: sunAltitude, horizon: wave.horizon) }
                drawHorizon(&ctx, wave: wave)
                drawWave(&ctx, wave, lit: moment)
                if let place, settled > 0 {
                    drawMoon(&ctx, x: wave.x(moment), Moon.look(at: moment, at: place), south: place.latitude < 0, wave: wave, opacity: settled)
                }
                if let localPoint, settled > 0 { drawLocal(&ctx, localPoint, opacity: settled) }
                if let sunAltitude, let sun { drawSun(&ctx, sun, altitude: sunAltitude) }
                drawHours(&ctx, wave: wave)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center) {
                    cityButton(shown)
                    Spacer()
                    Text(ClockText.date(now, in: shown))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.38))
                }
                .frame(height: 22)
                Text(ClockText.time(moment, in: shown))
                    .font(.system(size: 40, weight: .medium))
                    .monospacedDigit()
                    .tracking(-0.5)
                    .foregroundStyle(.white)
            }
            .padding(.leading, 14)
            .padding(.trailing, 22)
            .frame(width: width, alignment: .leading)
            .offset(y: 17)
            if let localPoint {
                Text("本地 \(ClockText.time(now, in: system))")
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize()
                    // A dark edge keeps it readable where it crosses the wave.
                    .shadow(color: Card.background, radius: 1.5)
                    .shadow(color: Card.background, radius: 1.5)
                    .frame(width: 100, alignment: labelOnLeft ? .trailing : .leading)
                    .position(x: labelOnLeft ? localPoint.x - 9 - 50 : localPoint.x + 9 + 50, y: localPoint.y)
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
                    .foregroundStyle(.white.opacity(0.3))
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
    private func localLabelOnLeft(_ point: CGPoint?, sun: CGPoint?) -> Bool {
        guard let point else { return false }
        let w = Self.localLabelWidth
        let roomLeft = point.x > 9 + w + 8, roomRight = point.x < width - 9 - w - 8
        guard roomLeft else { return false }
        guard roomRight else { return true }
        guard let sun else { return false }
        return sun.x > point.x && sun.x < point.x + 9 + w + 8 && abs(sun.y - point.y) < 12
    }

    // MARK: Geometry

    /// The shown place's local day laid across the card, midnight to midnight, and the sun's height
    /// over it by the sine of its altitude, one scale above and below the horizon, stretched so the
    /// day's highest and lowest points touch the top and bottom of the band.
    private struct Wave {
        let day: DateInterval
        let path: [(date: Date, altitude: Double)]
        let left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat
        let horizon: CGFloat, scale: CGFloat

        init(day: DateInterval, path: [(date: Date, altitude: Double)], left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat) {
            (self.day, self.path, self.left, self.right, self.top, self.bottom) = (day, path, left, right, top, bottom)
            let sines = path.map { sin($0.altitude * .pi / 180) }
            // With no sun to go by, the horizon sits in the middle of the band.
            let highest = sines.max() ?? 0.5, lowest = sines.min() ?? -0.5
            scale = (bottom - top) / CGFloat(max(0.2, highest - lowest))
            horizon = top + CGFloat(highest) * scale
        }

        func x(_ date: Date) -> CGFloat {
            left + CGFloat(date.timeIntervalSince(day.start) / day.duration) * (right - left)
        }

        func y(_ altitude: Double) -> CGFloat { horizon - CGFloat(sin(altitude * .pi / 180)) * scale }

        /// For what is not the shown sun (the moon, here's sun), which may go higher or lower.
        func clamped(_ altitude: Double) -> CGFloat { min(max(y(altitude), top - 6), bottom + 6) }
    }

    /// The light of a moment by the sun's altitude: warm white high up, amber near the horizon,
    /// rose in twilight, blue at night.
    static func light(_ altitude: Double) -> Color {
        typealias RGB = (Double, Double, Double)
        func mix(_ a: RGB, _ b: RGB, _ t: Double) -> Color {
            let t = min(1, max(0, t))
            return Color(red: a.0 + (b.0 - a.0) * t, green: a.1 + (b.1 - a.1) * t, blue: a.2 + (b.2 - a.2) * t)
        }
        let high: RGB = (1.0, 0.92, 0.80), low: RGB = (1.0, 0.60, 0.34)
        let rose: RGB = (0.93, 0.42, 0.45), night: RGB = (0.46, 0.55, 0.85)
        if altitude >= 0 { return mix(low, high, altitude / 16) }
        if altitude >= -6 { return mix(rose, low, (altitude + 6) / 6) }
        return mix(night, rose, (altitude + 18) / 12)
    }

    // MARK: Drawing

    /// Light where the sun meets the horizon: a long low bloom in the colour of the moment,
    /// strongest at sunrise and sunset, gentle at noon, gone in the deep night.
    private func drawGlow(_ ctx: inout GraphicsContext, sun: CGPoint, altitude: Double, horizon: CGFloat) {
        guard altitude > -14 else { return }
        let color = Self.light(altitude)
        let near = max(0, 1 - abs(altitude) / 18)
        let strength = (0.25 + 0.75 * near) * min(1, (altitude + 14) / 6)
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 22))
            layer.fill(Path(ellipseIn: CGRect(x: sun.x - 110, y: horizon - 16, width: 220, height: 32)),
                       with: .color(color.opacity(0.55 * strength)))
        }
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 8))
            layer.fill(Path(ellipseIn: CGRect(x: sun.x - 60, y: horizon - 3, width: 120, height: 6)),
                       with: .color(color.opacity(0.7 * strength)))
        }
    }

    /// A hairline horizon, fading out at both ends.
    private func drawHorizon(_ ctx: inout GraphicsContext, wave: Wave) {
        var line = Path()
        line.move(to: CGPoint(x: wave.left, y: wave.horizon))
        line.addLine(to: CGPoint(x: wave.right, y: wave.horizon))
        ctx.stroke(line, with: .linearGradient(Gradient(stops: [
            .init(color: .white.opacity(0), location: 0), .init(color: .white.opacity(0.2), location: 0.12),
            .init(color: .white.opacity(0.2), location: 0.88), .init(color: .white.opacity(0), location: 1),
        ]), startPoint: CGPoint(x: wave.left, y: 0), endPoint: CGPoint(x: wave.right, y: 0)), lineWidth: 0.5)
    }

    /// The whole day as one line of one weight, shaded along its length in each moment's light:
    /// bright and glowing up to `lit`, quiet after it.
    private func drawWave(_ ctx: inout GraphicsContext, _ wave: Wave, lit: Date) {
        let path = wave.path
        guard let first = path.first, let last = path.last, path.count > 1 else { return }
        func line(_ points: ArraySlice<(date: Date, altitude: Double)>, to end: Date?) -> Path {
            var p = Path()
            for (i, s) in points.enumerated() {
                let point = CGPoint(x: wave.x(s.date), y: wave.y(s.altitude))
                i == 0 ? p.move(to: point) : p.addLine(to: point)
            }
            if let end, let sun = points.last, let after = path.first(where: { $0.date > sun.date }) {
                // End exactly at `lit`, between two samples, so the lit line meets the sun.
                let f = end.timeIntervalSince(sun.date) / after.date.timeIntervalSince(sun.date)
                p.addLine(to: CGPoint(x: wave.x(end), y: wave.y(sun.altitude + (after.altitude - sun.altitude) * f)))
            }
            return p
        }
        let x0 = wave.x(first.date), x1 = wave.x(last.date)
        func shading(_ up: Double, _ down: Double) -> GraphicsContext.Shading {
            .linearGradient(Gradient(stops: path.map { s in
                .init(color: Self.light(s.altitude).opacity(s.altitude >= 0 ? up : down), location: (wave.x(s.date) - x0) / (x1 - x0))
            }), startPoint: CGPoint(x: x0, y: 0), endPoint: CGPoint(x: x1, y: 0))
        }
        let style = StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
        let split = path.firstIndex { $0.date > lit } ?? path.endIndex
        if split < path.endIndex { ctx.stroke(line(path[max(0, split - 1)...], to: nil), with: shading(0.32, 0.2), style: style) }
        guard split > 0 else { return }
        let lived = line(path[..<split], to: split < path.endIndex ? lit : nil), shade = shading(1, 0.55)
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 3))
            layer.stroke(lived, with: shade, lineWidth: 2.5)
        }
        ctx.stroke(lived, with: shade, style: style)
    }

    /// 00, 06, 12, 18 and 24 along the foot of the card.
    private func drawHours(_ ctx: inout GraphicsContext, wave: Wave) {
        for hour in stride(from: 0, through: 24, by: 6) {
            let x = wave.x(wave.day.start.addingTimeInterval(Double(hour) / 24 * wave.day.duration))
            ctx.draw(Text(String(format: "%02d", hour)).font(.system(size: 9, weight: .medium)).monospacedDigit()
                        .foregroundStyle(.white.opacity(0.28)),
                     at: CGPoint(x: x, y: height - 22))
        }
    }

    /// The moon at now while it is up, in its real phase: the lit part in moonlight with a soft glow
    /// as bright as it is full, the rest faint. Waxing is lit on the right in the northern
    /// hemisphere, on the left in the south.
    private func drawMoon(_ ctx: inout GraphicsContext, x: CGFloat, _ look: Moon.Look, south: Bool, wave: Wave, opacity: Double) {
        guard look.altitude >= Moon.horizon else { return }
        // Rises and sets softly over its first two degrees rather than popping in.
        let rise = min(1, (look.altitude - Moon.horizon) / 2) * opacity
        let c = CGPoint(x: x, y: wave.clamped(look.altitude)), r: CGFloat = 4.5
        let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 6))
            layer.fill(disc, with: .color(Self.moonlight.opacity(0.4 * look.illumination * rise)))
        }
        ctx.fill(disc, with: .color(Self.moonlight.opacity(0.16 * rise)))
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

    /// Here: a hollow ring at its own hour, at the height of its own sun.
    private func drawLocal(_ ctx: inout GraphicsContext, _ p: CGPoint, opacity: Double) {
        let ring = CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)
        ctx.fill(Path(ellipseIn: ring.insetBy(dx: -2, dy: -2)), with: .color(Card.background.opacity(opacity)))
        ctx.stroke(Path(ellipseIn: ring), with: .color(.white.opacity(0.55 * opacity)), lineWidth: 1)
    }

    /// There: the sun in its own light with a soft corona and a white core; below the horizon a
    /// ring in the colour of the night.
    private func drawSun(_ ctx: inout GraphicsContext, _ c: CGPoint, altitude: Double) {
        let color = Self.light(altitude)
        if altitude >= Sun.horizon {
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 30, y: c.y - 30, width: 60, height: 60)),
                     with: .radialGradient(Gradient(colors: [color.opacity(0.35), color.opacity(0.06), .clear]),
                                           center: c, startRadius: 0, endRadius: 30))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10)), with: .color(color))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 2.6, y: c.y - 2.6, width: 5.2, height: 5.2)), with: .color(.white))
        } else {
            let ring = CGRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)
            ctx.fill(Path(ellipseIn: ring.insetBy(dx: -2, dy: -2)), with: .color(Card.background))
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
