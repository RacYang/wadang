import CoreGraphics

/// The shapes of the four windows: the hole in the card, the eave's teeth, and the sheets that rise
/// in it. Each block has its own: flames, waves, a level, petals.
nonisolated struct WindowShapes {
    let place: PanelLayout.Place

    private var x: CGFloat { place.box.minX }
    private var y: CGFloat { place.box.minY }
    private var w: CGFloat { place.box.width }
    private var h: CGFloat { place.box.height }
    /// Below the window, out of sight.
    private var foot: CGFloat { place.box.maxY + 8 }
    private var seed: Int { 100 * place.block.rawValue + Int(x) }

    // MARK: the window

    /// The hole: notched corners for the load, round ends for the network, a battery's outline, four
    /// petals.
    var hole: CGPath {
        let path: CGPath
        switch place.block {
        case .load:
            path = [(x, y), (x + w, y), (x, y + h), (x + w, y + h)].reduce(PaperPath.rect(x, y, w, h, r: 5)) { $0.subtracting(PaperPath.circle($1.0, $1.1, 15)) }
        case .network: path = PaperPath.rect(x, y, w, h, r: min(30, h * 0.3))
        case .battery: path = PaperPath.rect(x, y, w, h, r: 12).union(PaperPath.rect(x + w * 0.31, y - 5, w * 0.38, 12, r: 3))
        case .quota:
            let g: CGFloat = 5.2, cx = x + w / 2, cy = y + h / 2
            let corners = [(x, y), (cx - 3, y), (x, cy - 3), (cx - 3, cy - 3)].map { PaperPath.rect($0.0, $0.1, w / 2 + 3, h / 2 + 3, r: 24) }
            path = PaperPath.union(corners + [PaperPath.rect(x + g, y + g, w - 2 * g, h - 2 * g, r: 12)])
        }
        return PaperPath.hand(path, 0.16, seed: 60 + seed)
    }

    /// What is drawn for this window stays in here, its corners rounded, so that it never shows in
    /// the next one or past the card's own corner.
    static let clipRadius: CGFloat = 8
    var clip: CGRect {
        let top: CGFloat = place.block == .battery ? 6.5 : 3.5
        return CGRect(x: x - 3.5, y: y - top, width: w + 7, height: h + top + 3.5)
    }

    var clipPath: CGPath { PaperPath.rect(clip.minX, clip.minY, clip.width, clip.height, r: Self.clipRadius) }

    /// The eave; `isTorn` when there is no network.
    func eave(isTorn: Bool) -> CGPath {
        let (size, _) = place.teeth, bottom = place.eave
        let usual: (count: CGFloat, width: CGFloat) = switch place.block {
        case .load: (5, 204)
        case .network: (6, 192)
        case .battery: (3, 98)
        case .quota: (4, 86)
        }
        var count = Int((usual.count * w / usual.width).rounded())
        if place.block == .load, count.isMultiple(of: 2) { count += 1 }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x - 12, y: y - 14))
        path.addLine(to: CGPoint(x: x + w + 12, y: y - 14))
        path.addLine(to: CGPoint(x: x + w + 12, y: bottom))
        path.addLine(to: CGPoint(x: x + w + (place.block == .battery ? 6 : 0), y: bottom))
        let s = w / CGFloat(count)
        for i in 0..<count { tooth(i, right: x + w - s * CGFloat(i), step: s, bottom, size, isTorn: isTorn, path) }
        path.addLine(to: CGPoint(x: x - 12, y: bottom))
        path.closeSubpath()
        return PaperPath.hand(path, 0.12, seed: seed + 5)
    }

    private func tooth(_ i: Int, right r: CGFloat, step s: CGFloat, _ y: CGFloat, _ a: CGFloat, isTorn: Bool, _ path: CGMutablePath) {
        let m = r - s / 2, l = r - s
        func line(_ x: CGFloat, _ y: CGFloat) { path.addLine(to: CGPoint(x: x, y: y)) }
        func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ e: CGFloat, _ f: CGFloat) {
            path.addCurve(to: CGPoint(x: e, y: f), control1: CGPoint(x: a, y: b), control2: CGPoint(x: c, y: d))
        }
        if isTorn {
            line(r - s * 0.34, y + a * (i.isMultiple(of: 2) ? 1.5 : 2.2))
            line(r - s * 0.52, y + a * 0.1)
            line(r - s * 0.8, y + a * (i.isMultiple(of: 3) ? 1.9 : 0.9))
            line(l, y)
            return
        }
        switch place.block {
        case .quota:
            curve(r, y + a * 0.9, m + s * 0.16, y + a * 0.75, m, y + a * 1.5)
            curve(m - s * 0.16, y + a * 0.75, l, y + a * 0.9, l, y)
        case .network: curve(r, y + a * 1.35, l, y + a * 1.35, l, y)
        case .load where !i.isMultiple(of: 2): curve(r, y + a * 1.3, l, y + a * 1.3, l, y)
        case .load:
            curve(r - s * 0.06, y + a * 0.7, m + s * 0.22, y + a * 0.62, m, y + a * 1.75)
            curve(m - s * 0.22, y + a * 0.62, l + s * 0.06, y + a * 0.7, l, y)
        case .battery:
            line(r - s * 0.26, y)
            line(r - s * 0.26, y + a)
            line(r - s * 0.74, y + a)
            line(r - s * 0.74, y)
            line(l, y)
        }
    }

    // MARK: what rises in it

    /// The two sheets of the window, always both and always of as many points, so that each can move
    /// from any reading to any other. The highest point of the first is the reading; one that is nil
    /// or nothing lies below the window.
    struct Sheets {
        let front: CGPath
        let back: CGPath
        /// Which of the two lies on top.
        var backIsOnTop = false
    }

    /// `second` is the upload for the network and what will be left in half an hour for the battery.
    func sheets(_ level: Double?, second: Double? = nil) -> Sheets {
        switch place.block {
        case .load:
            let up = rise(level), a = min(44, up * 0.8), count = 4
            return Sheets(front: flames(top: top(level), a, count, Flames.front, isCut: true),
                          back: flames(top: top(level) + min(5, up * 0.12), a, count + 1, Flames.back, isCut: false))
        case .network:
            // The lower one lies in front, so neither ever hides the other.
            return Sheets(front: waves(level, count: 4, shift: 0, isCut: true, seed: seed), back: waves(second, count: 5, shift: 0.4, isCut: false, seed: seed + 2),
                          backIsOnTop: (second ?? 0) <= (level ?? 0))
        case .battery:
            // Behind is the charge now, in front what will be left of it.
            let left = second ?? level
            return Sheets(front: surface(left, seed: seed + 1), back: surface(second == nil ? nil : level, seed: seed))
        case .quota:
            let up = rise(level), a = min(place.role == .small ? 8 : 12, up * 0.5), y = top(level) + a * 1.0125
            return Sheets(front: petals(y, a, shift: 0, isCut: place.box.maxY - place.eave > 60, seed: seed + 1),
                          back: petals(y + min(2.5, up * 0.12), a, shift: 0.5, isCut: false, seed: seed))
        }
    }

    private func top(_ level: Double?) -> CGFloat {
        guard let level, level > 0 else { return place.box.maxY + 5 }
        return place.height(of: level)
    }

    /// How far above the bottom that is.
    private func rise(_ level: Double?) -> CGFloat { max(0, place.box.maxY - top(level)) }

    /// How the tongues of a row differ from each other.
    private struct Flames {
        let phase: Double
        let uneven: [Double]
        let seed: Int

        static let back = Flames(phase: 2.4, uneven: [-0.025, -0.016, 0.018, 0.005, -0.024], seed: 0)
        static let front = Flames(phase: 0.2, uneven: [-0.010, 0.029, -0.011, 0.017], seed: 1)
    }

    /// A row of tongues of fire, leaning one way and the other; the highest tip is at `top`, the
    /// others up to a third lower. `a` is how high they stand.
    private func flames(top: CGFloat, _ a: CGFloat, _ count: Int, _ kind: Flames, isCut: Bool) -> CGPath {
        let raw = (0..<count).map { 1 + 0.17 * sin(Double($0) * 2.2 + kind.phase) + kind.uneven[$0] }, highest = raw.max()!
        let widths = (0..<count).map { 1 + 0.16 * cos(Double($0) * 1.7 + kind.phase) }, unit = (w + 12) / widths.reduce(0, +)
        let y = top + a
        let path = CGMutablePath()
        var cuts: [CGPath] = []
        var at = x - 6
        path.move(to: CGPoint(x: at, y: y))
        for i in 0..<count {
            let s = unit * widths[i], t = a * raw[i] / highest, leansLeft = !(i + (kind.phase > 1 ? 1 : 0)).isMultiple(of: 2)
            func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ e: CGFloat, _ f: CGFloat) {
                path.addCurve(to: CGPoint(x: e, y: f), control1: CGPoint(x: a, y: b), control2: CGPoint(x: c, y: d))
            }
            if leansLeft {
                let tip = at + s * 0.30
                curve(at - s * 0.03, y - t * 0.40, tip - s * 0.30, y - t * 0.72, tip, y - t)
                curve(tip - s * 0.02, y - t * 0.50, at + s * 0.98, y - t * 0.34, at + s, y)
            } else {
                let tip = at + s * 0.66
                curve(at + s * 0.02, y - t * 0.34, tip + s * 0.02, y - t * 0.50, tip, y - t)
                curve(tip + s * 0.30, y - t * 0.72, at + s * 1.03, y - t * 0.40, at + s, y)
            }
            let cut = a > 14 ? t * 0.52 : 0, k: CGFloat = leansLeft ? -1 : 1
            cuts.append(tongue(at + s * 0.5, y + t * 0.44, cut, k))
            at += s
        }
        close(path)
        return PaperPath.hand(isCut ? holed(path, cuts) : path, 0.2, seed: seed + kind.seed)
    }

    private func tongue(_ x: CGFloat, _ y: CGFloat, _ h: CGFloat, _ k: CGFloat) -> CGPath {
        leaf(x, y, [(-k * 0.34, 0.30), (k * 0.10, 0.52), (k * 0.10, 1), (k * 0.46, 0.55), (k * 0.40, 0.12)], h)
    }

    /// Up one side from the bottom point to the tip and down the other.
    private func leaf(_ x: CGFloat, _ y: CGFloat, _ p: [(CGFloat, CGFloat)], _ h: CGFloat) -> CGPath {
        let path = CGMutablePath(), foot = CGPoint(x: x, y: y), at = p.map { CGPoint(x: x + $0.0 * h, y: y - $0.1 * h) }
        path.move(to: foot)
        path.addCurve(to: at[2], control1: at[0], control2: at[1])
        path.addCurve(to: foot, control1: at[3], control2: at[4])
        path.closeSubpath()
        return path
    }

    /// A row of waves breaking to the right, their crests at the reading.
    private func waves(_ level: Double?, count: Int, shift: CGFloat, isCut: Bool, seed: Int) -> CGPath {
        let a = min(13, rise(level) * 0.5), s = (w + 12) / CGFloat(count), y = top(level) + a * 1.15
        let path = CGMutablePath()
        var cuts: [CGPath] = []
        var at = x - 6 - s * shift
        path.move(to: CGPoint(x: at, y: y))
        while at < x + w + 6 {
            let X = at
            func curve(_ a1: CGFloat, _ b1: CGFloat, _ a2: CGFloat, _ b2: CGFloat, _ a3: CGFloat, _ b3: CGFloat, _ path: CGMutablePath) {
                path.addCurve(to: CGPoint(x: X + s * a3, y: y + a * b3), control1: CGPoint(x: X + s * a1, y: y + a * b1), control2: CGPoint(x: X + s * a2, y: y + a * b2))
            }
            curve(0.22, 0, 0.30, -1.15, 0.62, -1.15, path)
            curve(0.86, -1.15, 0.93, -0.62, 0.80, -0.38, path)
            curve(0.80, -0.66, 0.62, -0.62, 0.62, -0.30, path)
            curve(0.62, 0.06, 0.84, 0, 1, 0, path)
            let cut = CGMutablePath(), k: CGFloat = a > 6 ? 1 : 0
            // With no room for it the curl is cut as a point.
            func place(_ u: CGFloat, _ v: CGFloat) -> (CGFloat, CGFloat) { (0.3 + (u - 0.3) * k, 0.4 + (v - 0.4) * k) }
            let p = [(0.10, 0.95), (0.26, 0.85), (0.34, -0.02), (0.52, -0.18), (0.40, 0.14), (0.36, 1.0), (0.10, 0.95)].map { place($0.0, $0.1) }
            cut.move(to: CGPoint(x: X + s * p[0].0, y: y + a * p[0].1))
            curve(p[1].0, p[1].1, p[2].0, p[2].1, p[3].0, p[3].1, cut)
            curve(p[4].0, p[4].1, p[5].0, p[5].1, p[6].0, p[6].1, cut)
            cut.closeSubpath()
            cuts.append(cut)
            at += s
        }
        path.addLine(to: CGPoint(x: at, y: max(foot, y + a)))
        path.addLine(to: CGPoint(x: x - 8 - s, y: max(foot, y + a)))
        path.closeSubpath()
        return PaperPath.hand(isCut ? holed(path, cuts) : path, 0.15, seed: seed)
    }

    /// The charge: a level, a little higher in the middle.
    private func surface(_ level: Double?, seed: Int) -> CGPath {
        let y = top(level), path = CGMutablePath()
        path.move(to: CGPoint(x: x - 12, y: y + 2))
        path.addQuadCurve(to: CGPoint(x: x + w + 12, y: y + 2), control: CGPoint(x: x + w / 2, y: y - 2))
        path.addLine(to: CGPoint(x: x + w + 12, y: max(foot, y + 3)))
        path.addLine(to: CGPoint(x: x - 12, y: max(foot, y + 3)))
        path.closeSubpath()
        return PaperPath.hand(path, 0.15, seed: seed)
    }

    /// A row of petals with their tops about `a` above `y`.
    private func petals(_ y: CGFloat, _ a: CGFloat, shift: CGFloat, isCut: Bool, seed: Int) -> CGPath {
        let count = max(3, Int((w / 29).rounded())), s = (w + 16) / CGFloat(count), left = x - 8 - s * shift
        let path = CGMutablePath()
        var cuts: [CGPath] = []
        path.move(to: CGPoint(x: left, y: y))
        for i in 0...count {
            let l = left + s * CGFloat(i), r = l + s
            path.addCurve(to: CGPoint(x: r, y: y), control1: CGPoint(x: l - s * 0.04, y: y - a * 1.35), control2: CGPoint(x: r + s * 0.04, y: y - a * 1.35))
            cuts.append(leaf((l + r) / 2, y + a * 0.9, [(-0.34, 0.4), (-0.16, 0.8), (0, 1), (0.16, 0.8), (0.34, 0.4)], a > 6 ? a * 1.2 : 0))
        }
        path.addLine(to: CGPoint(x: x + w + 40, y: max(foot, y + 1)))
        path.addLine(to: CGPoint(x: x - 40, y: max(foot, y + 1)))
        path.closeSubpath()
        return PaperPath.hand(isCut ? holed(path, cuts) : path, 0.12, seed: seed)
    }

    private func close(_ path: CGMutablePath) {
        path.addLine(to: CGPoint(x: x + w + 6, y: foot))
        path.addLine(to: CGPoint(x: x - 6, y: foot))
        path.closeSubpath()
    }

    private func holed(_ path: CGPath, _ cuts: [CGPath]) -> CGPath {
        let sheet = CGMutablePath()
        sheet.addPath(path)
        cuts.forEach { PaperPath.addHole($0, to: sheet) }
        return sheet
    }

    // MARK: small pieces in the window

    /// A bolt: on the charger.
    var bolt: CGPath {
        let room = place.box.maxY - place.eave
        return Signs.bolt.moved(x + w / 2, place.eave + room / 2 + 4, scale: min(30, room * 0.86) / 36)
    }

    /// A mark at the right edge: what would be left had use kept pace with time.
    func pace(_ level: Double) -> CGPath {
        let y = place.height(of: level)
        return PaperPath.polygon((x + w + 3, y - 7), (x + w - 12, y), (x + w + 3, y + 7))
    }
}
