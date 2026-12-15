import AppKit
import SwiftUI

/// The clock as a 24-hour single-hand watch: midnight at both ends of the scale, noon at the top, a
/// tick every half hour. In the middle the night is a band (on a dark face, the day), with the real
/// moon above the time and the city under it; on a side only the scale, the hand's tip, the time
/// and the city's name are left. With a city other than the system's, a gray triangle is local time.
nonisolated struct ClockGauge: Sendable {
    let now: Date
    let zone: ClockZone
    let system: TimeZone
    let place: GeoPoint?
    let shown: TimeZone
    let day: Daylight

    init(now: Date, zone: ClockZone, system: TimeZone = .autoupdatingCurrent, locations: [String: GeoPoint] = ZoneLocations.system) {
        (self.now, self.zone, self.system) = (now, zone, system)
        shown = zone.resolved(system: system)
        place = ZoneLocations.location(of: shown, in: locations)
        day = Daylight(now: now, zone: shown, place: place)
    }

    var time: String { ClockText.time(now, in: shown) }
    var city: String { ClockText.city(shown, at: now) }
    var isFollowing: Bool { zone == .system }
    /// Local time's hour, only where it differs from what the clock shows.
    var localHour: Double? {
        guard case .fixed(let fixed) = zone, ClockText.minutesAhead(fixed, of: system, at: now) != 0 else { return nil }
        return Daylight.hour(now, in: system)
    }

    /// The stretches drawn as a solid band: the night in ink on a light face, the day in light ink
    /// on a dark one, so the band always looks like what it stands for.
    private func band(_ palette: Palette) -> [ClosedRange<Double>] { (palette.isDark ? day.days : day.nights) ?? [] }

    private static func degrees(_ hour: Double, _ seat: Seat) -> Double { seat.start + Print.sweep * hour / 24 }

    private func drawScale(_ ctx: GraphicsContext, seat: Seat, palette: Palette) {
        let r = seat.radius, band = band(palette)
        for stretch in band {
            Print.arc(ctx, from: Self.degrees(stretch.lowerBound, seat), to: Self.degrees(stretch.upperBound, seat),
                      radius: 0.905 * r, width: 0.1 * r, color: palette.ink)
        }
        let long: CGFloat = seat == .center ? 1.5 : 1.3
        Print.ticks(ctx, (0...48).compactMap { i in
            let hour = Double(i) / 2, degrees = Self.degrees(hour, seat)
            // At midnight the band's own end is the tick.
            if i % 48 == 0, band.contains(where: { $0.contains(hour) }) { return nil }
            let color = band.contains { $0.contains(hour) } ? palette.face : palette.ink
            if i % 6 == 0 { return Print.Tick(degrees: degrees, from: 0.855, width: long, color: color) }
            if i % 2 == 0 { return Print.Tick(degrees: degrees, from: 0.88, width: 0.9, color: color) }
            return Print.Tick(degrees: degrees, from: 0.905, width: 0.6, color: color)
        }, radius: r)
    }

    func drawCenter(_ ctx: GraphicsContext, palette: Palette) {
        let r = Seat.center.radius
        drawScale(ctx, seat: .center, palette: palette)
        if let localHour { Print.marker(ctx, Self.degrees(localHour, .center), radius: r, color: palette.gray) }
        if let place { drawMoon(ctx, Moon.look(at: now, at: place), south: place.latitude < 0, palette: palette) }
        Print.figure(time, size: 28, color: palette.ink).draw(ctx, centerX: 0, baseline: 50.2)
        let line = cityLine(palette)
        if isFollowing { drawArrow(ctx, at: CGPoint(x: line.x - 6, y: 65.4), color: palette.ink) }
        line.run.draw(ctx, x: line.x, baseline: 68.9)
        Print.chevron(ctx, .down, at: CGPoint(x: line.x + line.run.width + 5.2, y: 65.8), size: 3, width: 1.1, color: palette.ink)
        Print.hand(ctx, Self.degrees(day.hour, .center), radius: r, palette: palette)
    }

    func drawSide(_ ctx: GraphicsContext, seat: Seat, palette: Palette) {
        drawScale(ctx, seat: seat, palette: palette)
        Print.figure(time, size: 20, color: palette.ink).draw(ctx, centerX: seat.textX, baseline: 0.2)
        Print.label(city, size: 9, color: palette.gray, within: 70).draw(ctx, centerX: seat.textX, baseline: 17)
        Print.tip(ctx, Self.degrees(day.hour, seat), radius: seat.radius,
                  overBand: band(palette).contains { $0.contains(day.hour) }, palette: palette)
    }

    /// The city's line in the middle: the location arrow when following the system, the name, a chevron.
    private func cityLine(_ palette: Palette) -> (run: Print.Run, x: CGFloat, lead: CGFloat) {
        let run = Print.label(city, size: 9.5, color: palette.ink, within: 72)
        let lead: CGFloat = isFollowing ? 10 : 0
        return (run, -(lead + run.width + 9) / 2 + lead, lead)
    }

    /// Where a click picks another city.
    func cityFrame() -> CGRect {
        let line = cityLine(.light)
        return CGRect(x: line.x - line.lead, y: 59, width: line.lead + line.run.width + 9, height: 13)
    }

    /// The location arrow, 7pt.
    private func drawArrow(_ ctx: GraphicsContext, at c: CGPoint, color: NSColor) {
        let x = c.x - 3.5, y = c.y - 3.5
        var p = Path()
        p.move(to: CGPoint(x: x + 7, y: y))
        p.addLine(to: CGPoint(x: x, y: y + 2.9))
        p.addLine(to: CGPoint(x: x + 3.3, y: y + 3.7))
        p.addLine(to: CGPoint(x: x + 4.1, y: y + 7))
        p.closeSubpath()
        ctx.fill(p, with: .color(Color(nsColor: color)))
    }

    /// The real moon over the shown city: the lit part light, the rest dark, whatever the face.
    /// Waxing is lit on the right in the northern hemisphere, on the left in the south.
    private func drawMoon(_ ctx: GraphicsContext, _ look: Moon.Look, south: Bool, palette: Palette) {
        let r: CGFloat = 7.5, c = CGPoint(x: 0, y: -27)
        let (light, dark) = palette.isDark ? (palette.ink, palette.face) : (palette.face, palette.ink)
        let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        ctx.fill(disc, with: .color(Color(nsColor: dark)))
        let side: CGFloat = look.waxing != south ? 1 : -1
        let terminator = r * CGFloat(1 - 2 * look.illumination)
        var lit = Path()
        let steps = 32
        for i in 0...steps {
            let t = Double(i) / Double(steps) * .pi
            let p = CGPoint(x: c.x + side * r * CGFloat(sin(t)), y: c.y - r * CGFloat(cos(t)))
            i == 0 ? lit.move(to: p) : lit.addLine(to: p)
        }
        for i in 0...steps {
            let t = Double(i) / Double(steps) * .pi
            lit.addLine(to: CGPoint(x: c.x + side * terminator * CGFloat(sin(t)), y: c.y + r * CGFloat(cos(t))))
        }
        lit.closeSubpath()
        ctx.fill(lit, with: .color(Color(nsColor: light)))
        ctx.stroke(disc, with: .color(Color(nsColor: palette.ink)), lineWidth: 1)
    }
}
