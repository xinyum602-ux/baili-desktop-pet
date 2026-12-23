import AppKit

/// 位图行从上到下，传入坐标则从立绘的左下角起算。
struct Silhouette {
    private static let width = 128
    private let pixels: [UInt8]
    let top: CGFloat

    init?(_ image: CGImage) {
        let n = Self.width
        var bytes = [UInt8](repeating: 0, count: 4 * n * n)
        let drawn = bytes.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: n, height: n,
                                      bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        let alpha = stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
        guard drawn, let first = alpha.firstIndex(where: { $0 >= 40 }) else { return nil }
        top = 1 - CGFloat(first / n) / CGFloat(n)
        pixels = alpha
    }

    func contains(_ p: CGPoint) -> Bool {
        guard (0...1).contains(p.x), (0...1).contains(p.y) else { return false }
        let n = Self.width
        let x = min(n - 1, Int(p.x * CGFloat(n)))
        let y = min(n - 1, Int((1 - p.y) * CGFloat(n)))
        // 只查询指针周围一格，保留细发丝和角尖。
        for row in max(0, y - 1)...min(n - 1, y + 1) {
            for col in max(0, x - 1)...min(n - 1, x + 1) where pixels[row * n + col] >= 40 {
                return true
            }
        }
        return false
    }
}

struct Stroke {
    private var samples: [(x: CGFloat, time: Double)] = []
    private var ready = 0.0
    mutating func cancel() { samples.removeAll(keepingCapacity: true) }

    // x 用头部宽度归一化。要求两段有明显方向的移动，不累加微抖。
    mutating func add(x: CGFloat, time: Double) -> Bool {
        guard time >= ready else { return false }
        samples.removeAll { time - $0.time > 0.8 }
        if let last = samples.last, abs(last.x - x) < 0.022 { return false }
        samples.append((x, time))
        guard let first = samples.first, samples.count >= 3 else { return false }
        for turn in samples {
            let a = turn.x - first.x, b = x - turn.x
            if a * b < 0 && min(abs(a), abs(b)) >= 0.18 && abs(a) + abs(b) >= 0.6 {
                ready = time + 2
                cancel()
                return true
            }
        }
        return false
    }
}

struct DragHistory {
    private var samples: [(point: CGPoint, time: Double)] = []
    mutating func add(_ point: CGPoint, at time: Double) {
        if let last = samples.last, last.time >= time || last.point == point { return }
        samples.removeAll { time - $0.time > 0.09 }
        samples.append((point, time))
    }

    func velocity(at time: Double, allowShortFlick: Bool = false) -> CGPoint {
        guard let first = samples.first, let last = samples.last, samples.count >= (allowShortFlick ? 2 : 3),
              time >= last.time, time - last.time <= 0.075,
              last.time - first.time >= (allowShortFlick ? 0.009 : 0.018) else { return .zero }
        let dt = last.time - first.time
        let decay = min(1, (0.075 - (time - last.time)) / 0.045)
        return CGPoint(x: (last.point.x - first.point.x) / dt * decay,
                       y: (last.point.y - first.point.y) / dt * decay)
    }
}

enum DayPlan {
    static func preferred(at hour: Int) -> [Pose] {
        switch hour {
        case 6..<9: [.stretch, .tea]
        case 9..<12: [.laptop, .read]
        case 12..<17: [.cake, .kitten, .music]
        case 17..<20: [.bouquet, .camera, .butterfly]
        case 20..<23: [.starchart, .potion]
        default: [.lantern, .cuddle, .sit]
        }
    }

    static func next(after previous: Pose?) -> Pose? {
        switch previous {
        case .tea, .lantern: .read
        case .laptop: .stretch
        case .cake: .tea
        case .hover: .sit
        case .starchart: .spell
        default: nil
        }
    }
}

struct Rotation {
    private var remaining = [Pose]()
    private var last: Pose?
    var previous: Pose?

    mutating func reset() {
        remaining.removeAll()
        previous = nil
    }

    mutating func draw(hour: Int, roaming: Bool, fraction: Double) -> Pose {
        let refill = remaining.isEmpty
        if refill { remaining = Pose.automatic.filter { !roaming || !$0.airborne } }
        let preferred = DayPlan.preferred(at: hour)
        let next = DayPlan.next(after: previous)
        let weights = remaining.map { pose in
            if refill && pose == last { return 0 }
            return 1 + (preferred.contains(pose) ? 2 : 0) + (pose == next ? 1 : 0)
        }
        let total = weights.reduce(0, +)
        var ticket = max(0, min(total - 1, Int(fraction * Double(total))))
        for i in weights.indices {
            ticket -= weights[i]
            if ticket < 0 {
                let pose = remaining.remove(at: i)
                last = pose
                previous = pose
                return pose
            }
        }
        preconditionFailure("动作轮换缺少候选")
    }
}
