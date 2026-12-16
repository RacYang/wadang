import CoreGraphics

/// Shapes cut from paper: plain paths in points, y down, and the small unevenness of a hand with
/// scissors.
nonisolated enum PaperPath {
    /// The shapes that come from a drawing, written as SVG path data with absolute M, L, Q, C, Z.
    static func svg(_ data: String) -> CGPath {
        let path = CGMutablePath()
        var numbers: [CGFloat] = [], command: Character = "M"
        func run() {
            func point(_ i: Int) -> CGPoint { CGPoint(x: numbers[i], y: numbers[i + 1]) }
            switch command {
            case "M" where numbers.count >= 2: path.move(to: point(0))
            case "L" where numbers.count >= 2: path.addLine(to: point(0))
            case "Q" where numbers.count >= 4: path.addQuadCurve(to: point(2), control: point(0))
            case "C" where numbers.count >= 6: path.addCurve(to: point(4), control1: point(0), control2: point(2))
            case "Z": path.closeSubpath()
            default: break
            }
            numbers = []
        }
        for token in data.split(separator: " ") {
            var rest = token
            if let first = rest.first, first.isLetter {
                run()
                command = first
                rest = rest.dropFirst()
            }
            if let value = Double(rest) { numbers.append(value) }
        }
        run()
        return path
    }

    static func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil)
    }

    static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, r: CGFloat = 0) -> CGPath {
        let rect = CGRect(x: x, y: y, width: w, height: h), r = min(r, w / 2, h / 2)
        return r > 0 ? CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil) : CGPath(rect: rect, transform: nil)
    }

    static func polygon(_ points: (CGFloat, CGFloat)...) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }

    static func union(_ paths: [CGPath]) -> CGPath { paths.dropFirst().reduce(paths[0]) { $0.union($1) } }

    static func stroke(_ path: CGPath, _ width: CGFloat) -> CGPath {
        path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
    }

    /// Put as a hole into a sheet that is filled by winding: it runs the other way round.
    static func addHole(_ hole: CGPath, to sheet: CGMutablePath) {
        sheet.addPath(signedArea(hole) * signedArea(sheet) > 0 ? reversed(hole) : hole)
    }

    private static func signedArea(_ path: CGPath) -> CGFloat {
        var area: CGFloat = 0, start = CGPoint.zero, last = CGPoint.zero, isDone = false
        path.applyWithBlock { element in
            guard !isDone else { return }
            let e = element.pointee
            func to(_ p: CGPoint) { area += last.x * p.y - p.x * last.y; last = p }
            switch e.type {
            case .moveToPoint: (start, last) = (e.points[0], e.points[0])
            case .addLineToPoint: to(e.points[0])
            case .addQuadCurveToPoint: to(e.points[0]); to(e.points[1])
            case .addCurveToPoint: to(e.points[0]); to(e.points[1]); to(e.points[2])
            case .closeSubpath: to(start); isDone = true
            @unknown default: break
            }
        }
        return area
    }

    private static func reversed(_ path: CGPath) -> CGPath {
        var points: [CGPoint] = [], kinds: [Int] = []
        path.applyWithBlock { element in
            let e = element.pointee
            switch e.type {
            case .moveToPoint: points.append(e.points[0])
            case .addLineToPoint: points.append(e.points[0]); kinds.append(1)
            case .addQuadCurveToPoint: points += [e.points[0], e.points[1]]; kinds.append(2)
            case .addCurveToPoint: points += [e.points[0], e.points[1], e.points[2]]; kinds.append(3)
            case .closeSubpath: break
            @unknown default: break
            }
        }
        let out = CGMutablePath()
        guard var i = points.indices.last else { return out }
        out.move(to: points[i])
        for kind in kinds.reversed() {
            switch kind {
            case 1: out.addLine(to: points[i - 1])
            case 2: out.addQuadCurve(to: points[i - 2], control: points[i - 1])
            default: out.addCurve(to: points[i - 3], control1: points[i - 1], control2: points[i - 2])
            }
            i -= kind
        }
        out.closeSubpath()
        return out
    }

    /// The edge a hand cuts: every point moved by a small smooth field, slow waves and no corners.
    /// `seed` picks the field. The number of pieces a curve is cut into depends only on how far it
    /// goes sideways, so two sheets that differ in height have the same points and one can turn
    /// into the other.
    static func hand(_ path: CGPath, _ amount: CGFloat = 0.22, seed: Int) -> CGPath {
        let x = Field(seed: 2 * seed), y = Field(seed: 2 * seed + 1)
        func moved(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + amount * x.at(p), y: p.y + amount * y.at(p)) }
        let out = CGMutablePath()
        var start = CGPoint.zero, last = CGPoint.zero
        func curve(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) {
            let across = max(abs(d.x - a.x), abs(b.x - a.x), abs(c.x - a.x)), pieces = max(3, Int((across / 7).rounded(.up)))
            func at(_ t: CGFloat) -> CGPoint {
                let u = 1 - t, (i, j, k, l) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
                return CGPoint(x: i * a.x + j * b.x + k * c.x + l * d.x, y: i * a.y + j * b.y + k * c.y + l * d.y)
            }
            func slope(_ t: CGFloat) -> CGVector {
                let u = 1 - t, (i, j, k) = (3 * u * u, 6 * u * t, 3 * t * t)
                return CGVector(dx: i * (b.x - a.x) + j * (c.x - b.x) + k * (d.x - c.x), dy: i * (b.y - a.y) + j * (c.y - b.y) + k * (d.y - c.y))
            }
            for n in 0..<pieces {
                let t0 = CGFloat(n) / CGFloat(pieces), t1 = CGFloat(n + 1) / CGFloat(pieces), third = (t1 - t0) / 3
                let p = at(t0), q = at(t1), v = slope(t0), w = slope(t1)
                out.addCurve(to: moved(q), control1: moved(CGPoint(x: p.x + v.dx * third, y: p.y + v.dy * third)),
                             control2: moved(CGPoint(x: q.x - w.dx * third, y: q.y - w.dy * third)))
            }
            last = d
        }
        func line(to end: CGPoint) {
            let a = last
            func part(_ t: CGFloat) -> CGPoint { CGPoint(x: a.x + t * (end.x - a.x), y: a.y + t * (end.y - a.y)) }
            curve(a, part(1 / 3), part(2 / 3), end)
        }
        path.applyWithBlock { element in
            let e = element.pointee
            switch e.type {
            case .moveToPoint:
                (start, last) = (e.points[0], e.points[0])
                out.move(to: moved(start))
            case .addLineToPoint: line(to: e.points[0])
            case .addQuadCurveToPoint:
                let (a, c, b) = (last, e.points[0], e.points[1])
                curve(a, CGPoint(x: a.x + 2 / 3 * (c.x - a.x), y: a.y + 2 / 3 * (c.y - a.y)),
                      CGPoint(x: b.x + 2 / 3 * (c.x - b.x), y: b.y + 2 / 3 * (c.y - b.y)), b)
            case .addCurveToPoint: curve(last, e.points[0], e.points[1], e.points[2])
            case .closeSubpath:
                if abs(last.x - start.x) + abs(last.y - start.y) > 1e-3 { line(to: start) }
                out.closeSubpath()
                last = start
            @unknown default: break
            }
        }
        return out
    }

    /// A sum of waves of several lengths and directions, about -2 to 2.
    private struct Field {
        private let waves: [(x: CGFloat, y: CGFloat, phase: CGFloat, weight: CGFloat)]

        init(seed: Int) {
            var random = Scatter(seed: seed)
            waves = [(46.0, 0.9), (27, 0.75), (15, 0.55), (9, 0.3)].flatMap { length, weight in
                (0..<2).map { _ in
                    let angle = random.next() * 2 * .pi, step = 2 * .pi / length
                    return (step * cos(angle), step * sin(angle), random.next() * 2 * .pi, weight)
                }
            }
        }

        func at(_ p: CGPoint) -> CGFloat { waves.reduce(0) { $0 + $1.weight * sin($1.x * p.x + $1.y * p.y + $1.phase) } }
    }

    /// The same numbers for the same seed, every time (SplitMix64).
    private struct Scatter {
        private var state: UInt64

        init(seed: Int) { state = UInt64(bitPattern: Int64(seed)) &* 0x9E37_79B9_7F4A_7C15 }

        mutating func next() -> CGFloat {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return CGFloat((z ^ (z >> 31)) >> 11) / CGFloat(1 << 53)
        }
    }
}

nonisolated extension CGPath {
    func moved(_ x: CGFloat, _ y: CGFloat, scale: CGFloat = 1, degrees: CGFloat = 0) -> CGPath {
        var t = CGAffineTransform(translationX: x, y: y).rotated(by: degrees * .pi / 180).scaledBy(x: scale, y: scale)
        return copy(using: &t) ?? self
    }
}
