import AppKit

/// 借用已有的动作轮换节点，不为气泡添加常驻计时器。
struct CompanionLines {
    enum Moment { case pause, star, success, error, breakTime }
    private var lastAt = -Double.infinity
    private var lastTouch = CACurrentMediaTime()
    private var lastText: String?
    private var greeted: Int?
    private var throwsInRound = 0
    private var lastThrow = -Double.infinity
    private var lastError = -Double.infinity
    private var missed = false

    mutating func touch(at time: Double = CACurrentMediaTime()) {
        lastTouch = time
        missed = false
    }

    mutating func pick(_ moment: Moment, hour: Int, now: Double, luck: Int) -> String? {
        let options: [String]
        switch moment {
        case .pause:
            guard now - lastAt >= 180 else { return nil }
            let period: Int
            let greetings: [String]
            switch hour {
            case 6..<9:
                period = 0; greetings = ["早呀，第一缕阳光归你。", "早安，我把翅膀也伸开啦。"]
            case 9..<12:
                period = 1; greetings = ["今天先从哪件小事开始？", "我在这儿陪你，慢慢来。"]
            case 12..<14:
                period = 2; greetings = ["午饭想好吃什么了吗？", "给眼睛也放个午休吧。"]
            case 14..<18:
                period = 3; greetings = ["下午茶时间，分你一口。", "伸个懒腰，肩膀放松一点。"]
            case 18..<23:
                period = 4; greetings = ["我把今晚的第一颗星留给你。", "月亮上班了，我也来陪你。"]
            default:
                period = 5; greetings = ["夜很深啦，眼睛也要休息。", "困了吗？我的尾巴借你当枕头。"]
            }
            if greeted != period {
                greeted = period
                options = greetings
            } else if !missed && now - lastTouch >= 1200 {
                missed = true
                options = ["我数了好久的星星，轮到你啦。", "还记得桌角有只小龙吗？"]
            } else if luck == 0 {
                options = ["嘘，刚才有一颗流星溜过去了。", "今天的幸运数字，是我的两只角。"]
            } else { return nil }
        case .star:
            throwsInRound = now - lastThrow <= 45 ? throwsInRound + 1 : 1
            lastThrow = now
            if throwsInRound == 3 {
                options = ["第三次了，这颗星星该归我啦！", "三连击！再来一局？"]
            } else {
                guard now - lastAt > 8 else { return nil }
                options = ["接住啦！点我再抛一次。", "轮到我啦，点我把星星抛回去。"]
            }
        case .success: options = ["过啦！送你一场星星雨。", "完成了，击个掌！"]
        case .error:
            let again = now - lastError < 180
            lastError = now
            options = again ? ["别急，我们一点点排查。", "再试一次，我陪着你。"] :
                              ["这一步卡住了，一起看看？", "先看看哪里出错了吧。"]
        case .breakTime:
            guard now - lastAt >= 45 else { return nil }
            options = ["还在忙呀，一起喝口水。", "我去伸个懒腰，马上回来。"]
        }
        lastAt = now
        let choice = options.filter { $0 != lastText }.randomElement() ?? options[0]
        lastText = choice
        return choice
    }
}

/// 所有工作与休息标记都在立绘图层内播放，换姿势时整体卸载。
@MainActor
enum CompanionEffect {
    case keyboard, tests, sweat, stars, dreaming

    func add(to sprite: CALayer, eyes: CGPoint, form: Form) {
        let size = sprite.bounds.size
        let group = CALayer()
        group.name = "companionEffect"
        group.frame = sprite.bounds
        sprite.addSublayer(group)
        let side = min(24, max(12, size.width * 0.11))
        func mark(_ name: String, _ color: NSColor, _ x: CGFloat, _ y: CGFloat, _ scale: CGFloat) -> CALayer {
            let layer = CALayer()
            layer.bounds = CGRect(x: 0, y: 0, width: side * scale, height: side * scale)
            layer.position = CGPoint(x: x * size.width, y: y * size.height)
            layer.contents = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(paletteColors: [color]))
            layer.contentsGravity = .resizeAspect
            layer.shadowColor = NSColor.black.cgColor
            layer.shadowRadius = 1.4
            layer.shadowOpacity = 0.21
            layer.shadowOffset = CGSize(width: 0, height: -0.8)
            group.addSublayer(layer)
            return layer
        }
        switch self {
        case .keyboard, .tests:
            let testing = self == .tests
            for i in 0..<4 {
                let key = CALayer()
                key.cornerRadius = 1.3
                key.backgroundColor = (testing ? NSColor(srgbRed: 0.37, green: 0.99, blue: 0.93, alpha: 1) :
                    NSColor(srgbRed: 0.91, green: 0.78, blue: 1, alpha: 1)).cgColor
                key.shadowColor = (testing ? NSColor.systemTeal : NSColor.systemIndigo).cgColor
                key.shadowRadius = 2
                key.shadowOpacity = 0.7
                key.shadowOffset = .zero
                key.bounds.size = CGSize(width: side * 0.31, height: side * 0.115)
                key.position = CGPoint(x: (0.262 + CGFloat(i) * 0.049) * size.width, y: size.height * (form == .mini ? 0.389 : 0.444))
                key.opacity = 0.18
                let pulse = CAKeyframeAnimation(keyPath: "opacity")
                pulse.values = [0.16, 1, 0.35, 0.16, 0.16]
                pulse.duration = testing ? 1.4 : 0.82
                pulse.beginTime = CACurrentMediaTime() + (testing ? 0.25 : 0.13) * Double(i)
                pulse.repeatCount = .infinity
                key.add(pulse, forKey: "typing")
                group.addSublayer(key)
            }
            let badge = mark(testing ? "gearshape.fill" : "chevron.left.forwardslash.chevron.right",
                             testing ? .systemTeal : .systemIndigo, 0.18, 0.65, 1.2)
            let motion = CABasicAnimation(keyPath: testing ? "transform.rotation" : "position.y")
            motion.byValue = testing ? 2 * Double.pi : 3
            motion.duration = testing ? 3.4 : 0.68
            motion.autoreverses = !testing
            motion.repeatCount = .infinity
            badge.add(motion, forKey: "activity")
        case .sweat:
            let badge = mark("exclamationmark", .white, max(0.095, eyes.x-0.32), eyes.y+0.05, 1.08)
            badge.backgroundColor = NSColor(srgbRed: 0.94, green: 0.27, blue: 0.34, alpha: 1).cgColor
            badge.cornerRadius = badge.bounds.width/2
            badge.borderWidth = 1
            badge.borderColor = NSColor.white.cgColor
            for i in 0..<2 {
                let drop = mark("drop.fill", NSColor(srgbRed: 0.31, green: 0.75, blue: 0.97, alpha: 1),
                                min(0.90, eyes.x+0.23+CGFloat(i)*0.06),
                                eyes.y+0.03, i == 0 ? 0.8 : 0.55)
                float(drop, by: -side, delay: 0.2 + Double(i) * 0.33, repeatCount: 2)
            }
        case .stars:
            for i in 0..<12 {
                let t = Double(i) * .pi / 6
                let star = mark(i.isMultiple(of: 2) ? "star.fill" : "sparkle", i % 3 == 0 ? .systemPurple : .systemYellow,
                                0.50 + cos(t) * 0.39, 0.62 + sin(t) * 0.29, 0.66 + CGFloat(i % 3) * 0.22)
                float(star, by: side * 1.6, delay: Double(i % 6) * 0.12, repeatCount: 1)
            }
        case .dreaming:
            for i in 0..<2 {
                let zzz = mark("zzz", .systemIndigo, 0.78+Double(i)*0.08, min(0.88,eyes.y+0.05), 0.9)
                float(zzz, by: side * 1.4, delay: 1.2 * Double(i), repeatCount: .infinity, duration: 2.5)
            }
        }
    }

    private func float(_ layer: CALayer, by distance: Double, delay: Double,
                       repeatCount: Float, duration: Double = 1.12) {
        layer.opacity = 0
        let rise = CABasicAnimation(keyPath: "position.y")
        rise.byValue = distance
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 0]
        let group = CAAnimationGroup()
        rise.duration = duration
        fade.duration = duration
        group.animations = [rise, fade]
        group.duration = duration
        group.beginTime = CACurrentMediaTime() + delay
        group.repeatCount = repeatCount
        layer.add(group, forKey: "float")
    }
}

