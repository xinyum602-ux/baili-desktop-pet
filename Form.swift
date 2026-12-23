import AppKit

enum MovementMode: Int, CaseIterable {
    case off, roundTrip, roam

    var title: String {
        switch self {
        case .off: "关闭"
        case .roundTrip: "飞行往返"
        case .roam: "自由活动"
        }
    }

    static func saved(in defaults: UserDefaults) -> Self {
        if let value = defaults.object(forKey: "movementMode") as? Int, let mode = Self(rawValue: value) {
            return mode
        }
        // 保留旧版用户明确选择过的自动飞行开关。
        if let automatic = defaults.object(forKey: "autoFlight") as? Bool {
            return automatic ? .roundTrip : .off
        }
        return .roam
    }
}

enum Form: String, CaseIterable {
    case mini, full

    var title: String { self == .mini ? "Q 版" : "全身" }
    var other: Form { self == .mini ? .full : .mini }
    var height: CGFloat { self == .mini ? 210 : 395 }

    func rotationWait(multiplier: Double) -> ClosedRange<TimeInterval> {
        let standard = self == .mini ? 12.5...25.0 : 20.0...37.5
        return (standard.lowerBound * multiplier)...(standard.upperBound * multiplier)
    }
}

enum Pose: String, CaseIterable {
    case idle, blink, wave, lift, sleep
    case heart, curious, pout, read, tea, stretch
    case sit, cuddle, laptop, hover, spell, nap
    case music, kitten, game, bouquet, camera, lantern
    case cake, starchart, hatch, letter, potion, butterfly
    case glideLeft, glideRight

    static let groups: [(title: String, symbol: String, poses: [Pose])] = [
        ("日常陪伴", "cup.and.saucer", [.sit, .cuddle, .laptop, .read, .tea, .stretch]),
        ("闲暇时光", "headphones", [.music, .kitten, .game, .bouquet, .camera, .lantern]),
        ("星月奇遇", "moon.stars", [.cake, .starchart, .hatch, .letter, .potion, .butterfly]),
        ("表情互动", "face.smiling", [.wave, .heart, .curious, .pout]),
        ("飞行魔法", "sparkles", [.hover, .glideLeft, .glideRight, .spell])
    ]
    static let automatic = groups.flatMap(\.poses)
    static let selectable: [Pose] = [.idle] + automatic
    static let sleepPoses: [Pose] = [.sleep, .nap]

    var sleeping: Bool { Self.sleepPoses.contains(self) }
    var airborne: Bool { self == .hover || self == .glideLeft || self == .glideRight }

    // 对照两套原画量取的双眼中点，坐标从立绘左下角起算。
    func eyes(in form: Form) -> CGPoint {
        let mini = form == .mini
        let point: (CGFloat, CGFloat) = switch self {
        case .idle, .blink: (0.48, mini ? 0.80 : 0.85)
        case .wave, .heart, .pout, .read, .tea: (0.49, mini ? 0.79 : 0.85)
        case .curious: (0.39, mini ? 0.78 : 0.84)
        case .stretch: (0.50, mini ? 0.79 : 0.84)
        case .sit: (mini ? 0.50 : 0.59, mini ? 0.70 : 0.76)
        case .cuddle, .laptop: (0.53, mini ? 0.69 : 0.75)
        case .music: (0.58, mini ? 0.71 : 0.76)
        case .kitten, .game, .starchart, .hatch: (0.53, mini ? 0.67 : 0.74)
        case .cake: (0.56, mini ? 0.70 : 0.77)
        case .bouquet, .camera: (0.52, mini ? 0.76 : 0.85)
        case .lantern: (0.46, mini ? 0.77 : 0.85)
        case .letter: (0.48, mini ? 0.81 : 0.85)
        case .potion: (0.46, mini ? 0.81 : 0.85)
        case .butterfly: (mini ? 0.52 : 0.51, mini ? 0.81 : 0.85)
        case .spell: (0.46, mini ? 0.80 : 0.85)
        case .sleep: (0.48, mini ? 0.67 : 0.74)
        case .nap: (0.30, mini ? 0.43 : 0.53)
        case .lift: (mini ? 0.49 : 0.48, mini ? 0.79 : 0.87)
        case .hover: (0.54, mini ? 0.83 : 0.84)
        case .glideLeft: (mini ? 0.395 : 0.39, mini ? 0.844 : 0.85)
        case .glideRight: (mini ? 0.625 : 0.61, mini ? 0.844 : 0.85)
        }
        return CGPoint(x: point.0, y: point.1)
    }

    enum Region { case horn, head, tail, body }

    // 坐标以立绘左下角为原点。先判断遮住脸部的道具，再判断头部。
    func region(x: CGFloat, y: CGFloat, form: Form) -> Region {
        if airborne {
            // 侧身时两边翅尖与龙角等高，尾巴始终在飞行方向的后面。
            let center = self == .hover ? 0.53 : eyes(in: form).x
            if abs(x - center) < 0.19 {
                if y > (form == .mini ? 0.90 : 0.92) { return .horn }
                if y > (form == .mini ? 0.74 : 0.80) { return .head }
            }
            if self == .hover && x < 0.34 && y < 0.37 { return .tail }
            if form == .mini && self != .hover {
                // 尾巴从飘带下方向下弯，尾尖向内卷，避开两侧的手和裙摆。
                let edge = self == .glideLeft ? 1 - x : x
                let root = (0.14...0.31).contains(edge) && (0.39...0.455).contains(y)
                let arc = (0.10...0.23).contains(edge) && (0.32...0.39).contains(y)
                let tip = (0.12...0.29).contains(edge) && (0.26...0.32).contains(y)
                return root || arc || tip ? .tail : .body
            }
            if self != .hover && (0.22...0.52).contains(y) &&
                (self == .glideLeft ? x > 0.74 : x < 0.26) { return .tail }
            return .body
        }
        switch self {
        case .camera where (0.16...0.56).contains(x) && abs(y - (form == .mini ? 0.75 : 0.84)) < 0.075,
             .lantern where x > 0.77 && (0.52...0.89).contains(y),
             .cake where (0.40...0.90).contains(x) && abs(y - (form == .mini ? 0.55 : 0.64)) < 0.085,
             .starchart where (0.25...0.48).contains(x) && abs(y - (form == .mini ? 0.56 : 0.63)) < 0.085,
             .hatch where (0.53...0.86).contains(x) && (0.44...0.68).contains(y),
             .potion where x < 0.37 && (0.70...0.96).contains(y),
             .butterfly where x > 0.75 && (0.68...0.91).contains(y),
             .spell where (0.30...0.60).contains(x) && abs(y - (form == .mini ? 0.716 : 0.764)) < 0.08:
            return .body
        default: break
        }
        let seated = [Pose.sit, .cuddle, .laptop, .music, .kitten, .game, .cake, .starchart, .hatch].contains(self)
        // 举起的手、远端的翅尖可能与脸等高。
        if abs(x - eyes(in: form).x) < (seated ? 0.29 : 0.24) {
            if y > (form == .full && !seated ? 0.90 : 0.87) { return .horn }
            if y > (seated ? 0.62 : 0.72) { return .head }
        }
        let tailOnLeft = [Pose.sit, .music, .kitten, .game, .bouquet, .camera, .lantern,
                          .cake, .starchart, .hatch].contains(self)
        if y < 0.45 && (tailOnLeft ? x < 0.24 : x > 0.76) { return .tail }
        return .body
    }

    var title: String {
        switch self {
        case .idle: "原始站姿"
        case .blink: "眨眼"
        case .wave: "挥手打招呼"
        case .lift: "展开翅膀"
        case .sleep: "抱尾入睡"
        case .heart: "眨眼比心"
        case .curious: "好奇歪头"
        case .pout: "抱臂鼓脸"
        case .read: "读星月书"
        case .tea: "捧杯喝茶"
        case .stretch: "伸个懒腰"
        case .sit: "托腮小坐"
        case .cuddle: "抱紧星星"
        case .laptop: "陪你办公"
        case .hover: "展翼悬浮"
        case .glideLeft: "向左滑翔"
        case .glideRight: "向右滑翔"
        case .spell: "星球魔法"
        case .nap: "枕边趴睡"
        case .music: "戴耳机听歌"
        case .kitten: "怀里有猫"
        case .game: "掌机时间"
        case .bouquet: "送你一束花"
        case .camera: "看镜头"
        case .lantern: "提灯守夜"
        case .cake: "草莓蛋糕"
        case .starchart: "手绘星图"
        case .hatch: "小龙破壳"
        case .letter: "给你的信"
        case .potion: "调制魔药"
        case .butterfly: "指尖停蝶"
        }
    }

    var duration: TimeInterval {
        switch self {
        case .read, .music, .game, .starchart: 18
        case .tea, .bouquet, .letter, .potion: 10
        case .cake: 12
        case .stretch: 4
        case .heart, .curious, .pout: 2.6
        case .wave: 1.8
        case .laptop: 24
        case .sit, .kitten, .lantern, .hatch: 16
        case .cuddle, .hover, .glideLeft, .glideRight, .butterfly: 9
        case .spell, .camera: 6
        case .idle, .lift, .sleep, .nap, .blink: 0
        }
    }
}

func readImage(_ name: String, in directory: URL) throws -> CGImage {
    let url = directory.appendingPathComponent(name + ".png")
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: url])
    }
    return image
}
