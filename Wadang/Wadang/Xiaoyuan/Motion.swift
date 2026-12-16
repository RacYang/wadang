import Foundation

/// A number on its way through a few values, one after another.
nonisolated struct Motion: Equatable, Sendable {
    enum Curve: Sendable {
        case even, inOut, out, `in`
        /// A short hop: a spring of 0.30 s that goes a little too far, there in about 0.2 s and still
        /// after 0.3.
        case hop
        /// At night: slower, and not too far.
        case slow

        func at(_ t: Double) -> Double {
            switch self {
            case .even: return t
            case .inOut: return t < 0.5 ? 2 * t * t : 1 - pow(2 - 2 * t, 2) / 2
            case .out: return 1 - pow(1 - t, 3)
            case .in: return t * t
            case .hop:
                guard t < 1 else { return 1 }
                let s = t * Motion.hopTime, w = 2 * Double.pi / 0.3, z = 0.8, d = w * 0.6
                return 1 - exp(-z * w * s) * (cos(d * s) + z * w / d * sin(d * s))
            case .slow:
                guard t < 1 else { return 1 }
                let s = t * Motion.slowTime, w = 2 * Double.pi / 0.45
                return 1 - exp(-w * s) * (1 + w * s)
            }
        }
    }

    struct Key: Equatable, Sendable {
        let duration: Double
        let value: Double
        let curve: Curve

        init(_ duration: Double, _ value: Double, _ curve: Curve = .inOut) { (self.duration, self.value, self.curve) = (duration, value, curve) }
    }

    /// How long the two hops are followed until they count as still.
    static let hopTime = 0.5, slowTime = 0.75

    private(set) var value: Double
    private var keys: [Key] = []
    private var from = 0.0
    /// Seconds into the first of `keys`.
    private var elapsed = 0.0

    init(_ value: Double) { self.value = value }

    var isMoving: Bool { !keys.isEmpty }
    /// Where it will end up.
    var goal: Double { keys.last?.value ?? value }

    /// Goes from where it is now; what it was doing is dropped. `still` is there at once.
    mutating func go(_ keys: [Key], still: Bool = false) {
        guard !keys.isEmpty, !still else { return set(keys.last?.value ?? value) }
        (self.keys, from, elapsed) = (keys, value, 0)
    }

    mutating func set(_ value: Double) { (self.value, keys) = (value, []) }

    mutating func step(_ time: Double) {
        guard isMoving else { return }
        elapsed += time
        while let key = keys.first {
            if elapsed >= key.duration {
                elapsed -= key.duration
                (value, from) = (key.value, key.value)
                keys.removeFirst()
            } else {
                value = from + (key.value - from) * key.curve.at(elapsed / key.duration)
                return
            }
        }
    }
}
