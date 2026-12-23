import AppKit

struct StarSample {
    var center: CGPoint
    var angle = 0.0
    // 正值为上下挤压，负值为左右挤压。变形发生在屏幕的碰撞法线方向。
    var squeeze = 0.0
    var scaleX: Double { squeeze > 0 ? 1 + squeeze * 0.65 : 1 + squeeze }
    var scaleY: Double { squeeze > 0 ? 1 - squeeze : 1 - squeeze * 0.65 }

    func reach(_ direction: Double, radius: Double) -> Double {
        let scale = direction == 0 || direction == .pi ? scaleY : scaleX
        return StarModel.support(direction - angle).x * radius * scale
    }

    mutating func confine(to area: CGRect, radius: Double) {
        center.x = min(area.maxX - reach(-.pi/2, radius: radius),
                       max(area.minX + reach(.pi/2, radius: radius), center.x))
        center.y = min(area.maxY - reach(0, radius: radius),
                       max(area.minY + reach(.pi, radius: radius), center.y))
    }
}

struct StarToss {
    private static let hz = 180.0
    let radius: Double
    private var samples: [StarSample]
    var end: StarSample { samples.last! }
    var duration: Double { Double(samples.count - 1) / Self.hz }

    // 固定物理步长预演到静止。白璃可提前向落点飞去，掉帧不会改变轨迹。
    init(start: StarSample, velocity: CGPoint, area: CGRect, radius: Double) {
        self.radius = radius
        var state = start
        state.confine(to: area, radius: radius)
        samples = [state]
        let dt = 1 / Self.hz
        var vx = max(-2150, min(2150, velocity.x))
        var vy = max(-1750, min(1250, velocity.y))
        var spin = min(13, max(-13, -0.36 * vx / radius))
        var spring = 0.0
        var settled = false
        var contactTime = 0.0
        let gravity = 1830.0
        for _ in 0..<1080 {
            // 阻尼弹簧吸收法向冲量。弹起后继续回形，低速接触不重复触发。
            spring -= (1050 * state.squeeze + 33 * spring) * dt
            state.squeeze = min(0.20, max(-0.20, state.squeeze + spring * dt))
            vx *= 1 - 0.16 * dt
            if settled {
                let offset = state.angle.remainder(dividingBy: 2 * .pi / 5)
                spin -= (180 * offset + 20 * spin) * dt
                vx = copysign(max(0, abs(vx) - 1070 * dt), vx)
            } else if contactTime > 0 {
                spin *= 0.97
            } else {
                vy -= gravity * dt
                spin *= 1 - 0.65 * dt
            }
            state.angle += spin * dt
            state.center.x += vx * dt
            state.center.y += vy * dt

            let left = area.minX + state.reach(.pi/2, radius: radius)
            let right = area.maxX - state.reach(-.pi/2, radius: radius)
            let top = area.maxY - state.reach(0, radius: radius)
            if (state.center.x <= left && vx < 0) || (state.center.x >= right && vx > 0) {
                let side: Double = vx < 0 ? -1 : 1
                spring = -min(10.5, abs(vx) * 0.009)
                vx *= -0.52
                spin = 0.52 * spin - side * vy * 0.14 / radius
                vy *= 0.88
            }
            if state.center.y >= top && vy > 0 {
                spring = min(9.5, vy * 0.009)
                vy *= -0.40
                spin = spin * 0.65 + vx * 0.1 / radius
            }
            let foot = StarModel.support(.pi - state.angle)
            let floor = area.minY + foot.x * radius * state.scaleY
            if settled || contactTime > 0 {
                contactTime = max(0, contactTime - dt)
                state.center.y = floor
            } else if state.center.y <= floor && vy < 0 {
                let impact = -vy
                // 足尖偏心着地时会摇摆。两足同时落地时，力矩相互抵消。
                let tilt = state.angle.remainder(dividingBy: 2 * .pi / 5)
                let arm = foot.y * min(1, abs(tilt) * 12)
                let slip = vx + spin * radius * foot.x
                let grip = min(0.32 * impact, max(-0.32 * impact, slip * 0.26))
                vx = (vx - grip) * 0.82
                spin = 0.50 * spin + (0.28 * impact * arm - 0.60 * grip) / radius
                if impact > 65 { spring = min(10.8, impact * 0.010) }
                // 绒面小落差只压扁回形。抛得越高，第一次回弹越明显。
                let rebound = impact * min(0.49, 0.22 + impact * 0.00023)
                settled = rebound < 112
                // 最大压缩约在撞击后 37 ms，离地前让抱枕先在接触面上压紧。
                if !settled { contactTime = min(0.039, impact / 20000) }
                vy = settled ? 0 : rebound
            }
            spin = min(16, max(-16, spin))
            state.confine(to: area, radius: radius)
            if settled && abs(vx) < 1 && abs(spin) < 0.055 && abs(spring) < 0.04 &&
                abs(state.squeeze) < 0.002 && abs(state.angle.remainder(dividingBy: 2 * .pi / 5)) < 0.006 {
                state.angle -= state.angle.remainder(dividingBy: 2 * .pi / 5)
                state.squeeze = 0
                state.center.y = area.minY + state.reach(.pi, radius: radius)
                state.confine(to: area, radius: radius)
                samples.append(state)
                break
            }
            samples.append(state)
        }
    }

    func sample(at time: Double) -> StarSample {
        guard time < duration else { return end }
        let index = max(0, time) * Self.hz
        let i = min(Int(index), samples.count - 2)
        let t = index - Double(i)
        let a = samples[i], b = samples[i+1]
        return StarSample(center: CGPoint(x: a.center.x + (b.center.x - a.center.x) * t,
                                         y: a.center.y + (b.center.y - a.center.y) * t),
                          angle: a.angle + (b.angle - a.angle) * t,
                          squeeze: a.squeeze + (b.squeeze - a.squeeze) * t)
    }
}

/// 追逐和抛物线共用一条时间轴。最后几次回弹时起飞，到达时抱枕已经落稳。
struct StarChase {
    let start: CGPoint
    let end: CGPoint
    let release: Double
    let delay: Double
    let duration: Double
    let heading: Pose
    private let lift: CGFloat
    var arrival: Double { delay + duration }
    static let pickup = 0.34

    init(frame: CGRect, toss: StarToss, area: CGRect, fromArms: Bool = false) {
        release = fromArms ? 0.18 : 0
        start = frame.origin
        end = CGRect(x: toss.end.center.x - frame.width * 0.40, y: area.minY,
                     width: frame.width, height: frame.height).confined(to: area).origin
        let distance = hypot(end.x - start.x, end.y - start.y)
        duration = min(1.85, max(0.50, distance / 810 + 0.30))
        delay = max(0.18, toss.duration - duration * 0.88)
        lift = min(95, 15 + distance * 0.13, max(0, area.maxY - frame.maxY))
        heading = abs(end.x - start.x) < 40 ? .hover : (end.x < start.x ? .glideLeft : .glideRight)
    }

    func point(at time: Double) -> CGPoint {
        let t = min(1, max(0, (time - delay) / duration))
        let f = t * t * (3 - 2 * t)
        return CGPoint(x: start.x + (end.x - start.x) * f,
                       y: start.y + (end.y - start.y) * f + lift * sin(.pi * f))
    }
}

@MainActor
final class StarToy: NSView {
    enum Phase { case ready, dragging, thrown(StarToss, StarChase), held, dozing }
    var phase = Phase.ready
    var held: Bool {
        switch phase { case .held, .dozing: true; default: false }
    }
    var playing: Bool {
        if case .thrown = phase { return true }
        return false
    }

    weak var owner: PetController?
    let radius: Double
    private(set) var sample = StarSample(center: .zero)
    private let art = CALayer()
    private let contactShadow = CAGradientLayer()
    private var history = DragHistory()
    private var down = CGPoint.zero
    private var offset = CGPoint.zero
    private var dragged = false

    init(owner: PetController, width: Double) {
        self.owner = owner
        radius = min(64, max(25, (width * 0.218).rounded()))
        let side = ceil(1.32 * radius) * 2
        super.init(frame: CGRect(x: 0, y: 0, width: side, height: side))
        toolTip = "点击抛出，拖住甩出，飞行中也能接住。右键收起。"
        setAccessibilityLabel("星星抱枕")
        wantsLayer = true
        contactShadow.type = .radial
        contactShadow.startPoint = CGPoint(x: 0.5, y: 0.5)
        contactShadow.endPoint = CGPoint(x: 1, y: 1)
        contactShadow.colors = [NSColor(srgbRed: 0.22, green: 0.10, blue: 0.18, alpha: 0.38).cgColor,
                         NSColor.clear.cgColor]
        layer?.addSublayer(contactShadow)
        art.bounds = CGRect(x: 0, y: 0, width: radius * 2.06, height: radius * 2.06)
        art.minificationFilter = .trilinear
        art.shadowColor = NSColor(srgbRed: 0.34, green: 0.14, blue: 0.08, alpha: 1).cgColor
        art.shadowOpacity = 0.24
        art.shadowRadius = radius * 0.07
        art.shadowOffset = CGSize(width: 0, height: -radius * 0.05)
        layer?.addSublayer(art)
    }

    required init?(coder: NSCoder) { nil }

    // 图层和窗口位置使用同一物理采样，避免 AppKit 隐式动画拖慢鼠标或在菜单暂停时继续旋转。
    func display(_ state: StarSample, in area: CGRect, opacity: Double = 1) {
        guard let window else { return }
        sample = state
        let origin = CGPoint(x: (state.center.x - bounds.midX).rounded(), y: (state.center.y - bounds.midY).rounded())
        if window.frame.origin != origin { window.setFrameOrigin(origin) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let local = CGPoint(x: state.center.x - origin.x, y: state.center.y - origin.y)
        art.position = local
        art.contents = StarModel.image(angle: state.angle)
        art.opacity = Float(opacity)
        art.setAffineTransform(CGAffineTransform(scaleX: state.scaleX, y: state.scaleY).rotated(by: state.angle))
        let clearance = state.center.y - area.minY - state.reach(.pi, radius: radius)
        let closeness = max(0, min(1, 1 - clearance / (0.30 * radius)))
        contactShadow.opacity = Float(closeness * opacity)
        contactShadow.bounds = CGRect(x: 0, y: 0, width: radius * (2.20 - closeness * 0.32), height: radius * 0.32)
        contactShadow.position = CGPoint(x: local.x, y: area.minY - origin.y + radius * 0.035)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func rightMouseDown(with event: NSEvent) { owner?.putAwayStar() }
    override func mouseDown(with event: NSEvent) {
        guard let window, !held, !window.ignoresMouseEvents else { return }
        if playing { owner?.catchStar() }
        phase = .dragging
        dragged = false
        down = window.convertPoint(toScreen: event.locationInWindow)
        offset = CGPoint(x: down.x - sample.center.x, y: down.y - sample.center.y)
        history = DragHistory()
        history.add(down, at: event.timestamp)
        owner?.dismissMessage()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, case .dragging = phase else { return }
        let p = window.convertPoint(toScreen: event.locationInWindow)
        history.add(p, at: event.timestamp)
        if hypot(p.x-down.x, p.y-down.y) >= 3 { dragged = true }
        guard dragged else { return }
        owner?.moveStar(to: CGPoint(x: p.x-offset.x, y: p.y-offset.y))
    }

    override func mouseUp(with event: NSEvent) {
        guard case .dragging = phase else { return }
        owner?.throwStar(velocity: dragged ? history.velocity(at: event.timestamp, allowShortFlick: true) : nil)
    }
}
