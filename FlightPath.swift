import Foundation

extension CGRect {
    func confined(to area: CGRect) -> CGRect {
        CGRect(x: min(max(minX, area.minX), area.maxX - width),
               y: min(max(minY, area.minY), area.maxY - height), width: width, height: height)
    }

    // 可把角色拖至整块屏幕的边缘，保留至少半宽和半高，便于再次拖回。
    func parked(on screen: CGRect) -> CGRect {
        confined(to: screen.insetBy(dx: -width / 2, dy: -height / 2))
    }
}

/// 点播时原路折返，自由活动时从当前屏幕内选一个新落脚点。
struct FlightPath {
    let home: CGPoint
    let destination: CGPoint
    let roaming: Bool
    let leg: TimeInterval
    let pause: TimeInterval
    let rise: TimeInterval = 0.9
    private let launch: CGPoint
    private let arrival: CGPoint
    private let arc: CGFloat

    var duration: TimeInterval { 2 * rise + (roaming ? leg : 2 * leg) + pause }

    init?(frame: CGRect, area: CGRect, roaming: Bool = false, reach: CGFloat = .random(in: 0.52...0.88),
          pause: TimeInterval = .random(in: 1.55...2.5)) {
        guard frame.width <= area.width, frame.height <= area.height else { return nil }
        let base = frame.confined(to: area)
        let left = base.minX - area.minX
        let right = area.maxX - base.maxX
        let room = max(left, right) - 12
        guard room >= 64 else { return nil }
        home = frame.origin
        self.roaming = roaming
        let above = area.maxY - base.maxY
        let lift = min(above * 0.62, frame.height * 0.22)
        launch = CGPoint(x: base.minX, y: base.minY + lift)
        if roaming {
            // 两侧都够宽就随机选方向，落点可高可低，不会永远沿同一条线往返。
            let goLeft = min(left, right) >= 160 ? Bool.random() : left > right
            let available = (goLeft ? left : right) - 12
            let distance = CGFloat.random(in: min(140, available)...available)
            let x = base.minX + (goLeft ? -distance : distance)
            let y = CGFloat.random(in: area.minY...(area.maxY - frame.height))
            let target = CGRect(origin: CGPoint(x: x.rounded(), y: y.rounded()), size: frame.size).confined(to: area)
            destination = target.origin
            let descent = min((area.maxY - target.maxY) * 0.62, frame.height * 0.22)
            arrival = CGPoint(x: target.minX, y: target.minY + descent)
            leg = min(8, max(2.1, hypot(distance, arrival.y - launch.y) / 145))
            self.pause = .random(in: 0.28...0.70)
        } else {
            destination = home
            let distance = (left > right ? -1 : 1) * min(room, max(64, min(680, room * reach)))
            arrival = CGPoint(x: launch.x + distance, y: launch.y)
            leg = max(2.5, abs(distance) / 128)
            self.pause = pause
        }
        // 靠近屏幕上沿时，先平飞再沿浅弧线下探。
        let amplitude = min(58, abs(arrival.x - launch.x) * 0.12)
        let clearance = area.maxY - frame.height - max(launch.y, arrival.y)
        arc = clearance >= 14 ? min(clearance, amplitude) :
            -min(min(launch.y, arrival.y) - area.minY, amplitude)
    }

    func sample(at elapsed: TimeInterval) -> (origin: CGPoint, pose: Pose) {
        func ease(_ t: Double) -> Double { (1 - cos(.pi * t)) / 2 }
        let time = min(max(0, elapsed), duration)
        let edge = min(time, duration - time)
        if edge < rise {
            let landing = time > duration / 2
            let ground = landing ? destination : home
            let air = landing && roaming ? arrival : launch
            let t = ease(edge / rise)
            return (CGPoint(x: ground.x + (air.x - ground.x) * t,
                            y: ground.y + (air.y - ground.y) * t), .hover)
        }
        let segmentTime = roaming ? time : edge
        if segmentTime >= rise + leg {
            return (arrival, .hover)
        }
        let outbound = roaming || time < duration / 2
        let progress = ease((segmentTime - rise) / leg)
        let x = launch.x + (arrival.x - launch.x) * progress
        let y = launch.y + (arrival.y - launch.y) * progress + arc * sin(.pi * progress) * (outbound ? 1 : 0.45)
        let headingRight = (arrival.x > launch.x) == outbound
        return (CGPoint(x: x, y: y), headingRight ? .glideRight : .glideLeft)
    }
}

/// 从松手位置出发，速度越快滑行越远。靠近屏幕边缘时缩短航程。
struct GlidePath {
    let start: CGPoint
    let destination: CGPoint
    let travel: Double
    let heading: Pose
    private let lift: CGFloat
    var duration: Double { travel + 0.24 }

    init?(frame: CGRect, area: CGRect, velocity: CGPoint) {
        let speed = hypot(velocity.x, velocity.y)
        guard speed.isFinite, speed >= 700, area.width >= frame.width, area.height >= frame.height else { return nil }
        let distance = min(520, speed * 0.30)
        let target = frame.offsetBy(dx: velocity.x / speed * distance,
                                    dy: velocity.y / speed * distance).confined(to: area)
        start = frame.origin
        destination = CGPoint(x: target.minX.rounded(), y: target.minY.rounded())
        let dx = destination.x - start.x, dy = destination.y - start.y
        guard (dx * velocity.x + dy * velocity.y) / speed >= 42 else { return nil }
        travel = min(0.82, max(0.30, hypot(dx, dy) * 2 / speed))
        lift = min(40, abs(dx) * 0.12, max(0, area.maxY - frame.height - max(start.y, destination.y)))
        heading = dx < 0 ? .glideLeft : .glideRight
    }

    func sample(at time: Double) -> (origin: CGPoint, pose: Pose) {
        if time >= travel { return (destination, .hover) }
        let t = max(0, time / travel)
        let k = t * (2 - t)
        let p = CGPoint(x: start.x + (destination.x - start.x) * k,
                        y: start.y + (destination.y - start.y) * k + lift * sin(.pi * k))
        return (p, heading)
    }
}
