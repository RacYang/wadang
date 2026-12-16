import CoreGraphics
import Foundation

/// What the little one will do in the next seconds, played out ahead on a copy of its stage, for the
/// system to show: the app draws nothing meanwhile. Each thing that moves is cut into the runs in which it
/// does, each at no more frames a second than it takes; between them nothing is drawn.
nonisolated struct Reel: Sendable {
    static let framesPerSecond = 30.0
    /// So far ahead, and a little more that is only seen when the next one is late.
    static let length = 6.0, spare = 0.15

    let frames: [Stage.Frame]
    /// How often its breath is drawn, at each frame.
    let breathRates: [Float]
    /// In how many seconds the next one starts; nil when it will stand still by then until something happens.
    let next: Double?
    /// How it is then.
    let end: Stage

    /// Only how it is.
    init(standing stage: Stage) { (frames, breathRates, next, end) = ([stage.frame], [stage.breathRate], nil, stage) }

    init(of stage: Stage) {
        var stage = stage, end = stage, frames = [stage.frame], rates = [stage.breathRate], count = Int(Self.length * Self.framesPerSecond), isResting = false
        let most = count + Int(Self.spare * Self.framesPerSecond), starts = frames[0]
        while frames.count <= most {
            if stage.isAtRest {
                isResting = true
                break
            }
            stage.run(1 / Self.framesPerSecond)
            let frame = stage.frame
            // Where it comes back into the menu bar, or has nothing left to say there, its places change hands.
            if count >= frames.count, (frame.spot == .bar) != (starts.spot == .bar) || !starts.marks.isEmpty && frame.marks.isEmpty { count = frames.count }
            frames.append(frame)
            if frames.count == count + 1 { end = stage }
            rates.append(stage.breathRate)
            if frames.count > count + Int(Self.spare * Self.framesPerSecond) { break }
        }
        (self.frames, breathRates, self.end) = (frames, rates, isResting ? stage : end)
        next = isResting ? nil : Double(count) / Self.framesPerSecond
    }

    /// Whether there is something beside it in the menu bar, as it will be until the next one.
    var isSaying: Bool { frames[0].spot == .bar && frames.prefix(next.map { Int($0 * Self.framesPerSecond) } ?? frames.count).contains { !$0.marks.isEmpty } }

    /// A stretch in which a value changes: its frames, and how often it is drawn.
    struct Run: Equatable, Sendable {
        var range: ClosedRange<Int>
        var rate: Float
    }

    /// The runs of a value. One that comes only from its breath, with `breathless` standing still, is
    /// drawn at the pace of that.
    func runs(least: CGFloat, of value: (Stage.Frame) -> CGFloat, breathless: ((Stage.Frame) -> CGFloat)? = nil) -> [Run] {
        let own = breathless.map(frames.map)
        return Self.runs(least: least, in: frames.map(value), breathless: own, breathRates: breathRates)
    }
    /// Changes below `least` wait until they add up.
    static func runs(least: CGFloat, in values: [CGFloat], breathless: [CGFloat]? = nil, breathRates: [Float] = []) -> [Run] {
        var runs: [Run] = [], shown = values[0], own = breathless?[0] ?? 0
        for i in values.indices.dropFirst() where abs(values[i] - shown) > least {
            var rate = Float(framesPerSecond)
            if let breathless {
                if abs(breathless[i] - own) <= least { rate = min(rate, breathRates[i]) }
                own = breathless[i]
            }
            shown = values[i]
            if let last = runs.last, last.range.upperBound >= i - patience, last.rate == rate {
                runs[runs.count - 1].range = last.range.lowerBound...i
                continue
            }
            // It has been on its way for a few frames before it was seen.
            let first = max(runs.last?.range.upperBound ?? 0, i - patience)
            var start = i - 1
            while start > first, abs(values[start] - values[start - 1]) > least / 8 { start -= 1 }
            runs.append(Run(range: start...i, rate: rate))
        }
        return runs
    }
    /// Two changes no further apart than this, in frames, are one run: 0.13 s.
    private static let patience = 4
}
