import AppKit

/// 借用已有的动作轮换节点，不为气泡添加常驻计时器。
struct CompanionLines {
    enum Moment { case pause }
    private var lastAt = -Double.infinity
    private var lastTouch = CACurrentMediaTime()
    private var lastText: String?
    private var greeted: Int?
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
        }
        lastAt = now
        let choice = options.filter { $0 != lastText }.randomElement() ?? options[0]
        lastText = choice
        return choice
    }
}
