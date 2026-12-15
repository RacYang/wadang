import AppKit
import SwiftUI

/// Where the power or the CPU goes, laid out on the big circle's scale: a run of ticks per app and one
/// for the rest, 10° between runs, each with its figure and name by it.
nonisolated struct UseScale {
    /// `UseRing` deals out this many ticks, one of them left empty between runs.
    static let ticks = 65
    static let gap = 10.0
    static let restName = "其他"

    struct Arc: Equatable { let from: Double, to: Double, count: Int }

    let runs: [UseRing.Run]
    let arcs: [Arc]

    init(_ use: UseRing) {
        runs = use.runs
        let steps = use.runs.reduce(0) { $0 + $1.count - 1 }
        let step = steps > 0 ? (Print.sweep - Double(use.runs.count - 1) * Self.gap) / Double(steps) : 0
        var at = Print.start
        arcs = use.runs.map { run in
            let arc = Arc(from: at, to: at + Double(run.count - 1) * step, count: run.count)
            at = arc.to + Self.gap
            return arc
        }
    }

    func ticks(_ color: NSColor) -> [Print.Tick] {
        arcs.flatMap { arc in
            (0..<arc.count).map { i in
                Print.Tick(degrees: arc.count > 1 ? arc.from + (arc.to - arc.from) * Double(i) / Double(arc.count - 1) : arc.from,
                           from: 0.855, width: 1.4, color: color)
            }
        }
    }

    func draw(_ ctx: GraphicsContext, _ use: AppUse, palette: Palette) {
        Print.ticks(ctx, ticks(palette.ink), radius: Seat.center.radius)
        let labels = runs.map { run in
            (figure: Print.figure(use.figure(run.amount), size: 17, color: palette.ink),
             name: Print.label(use.name(run), size: 8.5, color: palette.gray, within: 42))
        }
        let spots = Print.labelSpots(arcs.map { ($0.from + $0.to) / 2 }, radius: 49, widths: labels.map { max($0.figure.width, $0.name.width) })
        for (spot, label) in zip(spots, labels) {
            label.figure.draw(ctx, centerX: spot.x, baseline: spot.y + 1.2)
            label.name.draw(ctx, centerX: spot.x, baseline: spot.y + 12.1)
        }
    }
}

/// What the top apps and the rest use of the Mac's power or CPU, with the apps' names.
nonisolated struct AppUse: Sendable {
    enum Measure: Sendable { case watts, percent }

    let measure: Measure
    let ring: UseRing
    let names: [AppGroup: String]

    func name(_ run: UseRing.Run) -> String { run.group.map { names[$0] ?? "" } ?? UseScale.restName }

    /// Watts are whole from 10 up and have a decimal below; percents are whole, with a decimal only
    /// under one, so that a small app is not "0".
    func figure(_ amount: Double) -> String {
        let isWhole = measure == .percent ? amount >= 0.95 || amount < 0.05 : amount >= 9.95
        return isWhole ? "\(Int(amount.rounded()))" : String(format: "%.1f", amount)
    }

    var spoken: String {
        let unit = measure == .watts ? " 瓦" : "%"
        return (measure == .watts ? "用电 " : "CPU ") + figure(ring.load) + unit + "："
            + ring.runs.map { "\(name($0)) \(figure($0.amount))\(unit)" }.joined(separator: "，")
    }

    /// The apps' CPU time, in cores, as percents of the Mac's `cores`. Each is rounded to what is shown
    /// of it, so that the figures add up to the Mac's own. On a Mac with many cores an app at work is
    /// often under one percent; what would show as nothing is in the rest.
    static func cpuRing(percent: Int, apps: [(group: AppGroup, amount: Double)], cores: Int) -> UseRing {
        UseRing(load: Double(percent), apps: apps.map { app in
            let share = app.amount / Double(max(1, cores)) * 100
            return (app.group, share >= 0.95 ? share.rounded() : (share * 10).rounded() / 10)
        }, ticks: UseScale.ticks)
    }
}
