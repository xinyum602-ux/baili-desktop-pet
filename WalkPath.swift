import Foundation

/// 以 MOV 的播放时间计算窗口位置。视频解码和画面呈现完全由 AVPlayer 负责。
struct WalkPath {
    static let movieDuration = 97.0 / 24.0
    static let fadeDuration = 0.24
    let home: CGRect
    let start: CGRect
    let roaming: Bool
    let scale: CGFloat
    let speed: CGFloat
    let leg: TimeInterval
    let approach = 0.72
    let turn = 0.65
    var duration: TimeInterval { roaming ? approach + leg : 2 * (approach + leg) + turn }
    var destination: CGRect {
        guard roaming else { return home }
        let end = origin(at: leg, returning: false)
        return CGRect(x: (end.x + (start.width - home.width) / 2).rounded(), y: end.y,
                      width: home.width, height: home.height)
    }

    // 透明 MOV 的画布为 608×920，身体中线在 x=376，尾巴在身后。
    var inset: CGFloat { 72 * scale }
    var videoSize: CGSize { CGSize(width: 608 * scale, height: 920 * scale) }

    init?(frame: CGRect, area: CGRect, roaming: Bool = false) {
        home = frame
        self.roaming = roaming
        scale = (frame.height - 20) / 920
        let width = ceil((608 + 2 * 72) * scale / 2) * 2
        guard scale > 0, width <= area.width, frame.height <= area.height else { return nil }
        let centered = CGRect(x: frame.midX - width / 2, y: frame.minY, width: width, height: frame.height)
        start = centered.confined(to: area)
        let left = start.minX - area.minX
        let right = area.maxX - start.maxX
        // 用支撑脚着地时的鞋尖位移拟合，约为每秒 270 个素材像素。
        let goRight = roaming && min(left, right) >= 540 * scale ? Bool.random() : right >= left
        speed = (goRight ? 270 : -270) * scale
        let available = min(Self.movieDuration, (goRight ? right : left) / abs(speed))
        // 自由散步只走一段。按脚步节拍选落脚时刻，不改变视频速度。
        let stops = [1.58, 2.33, 3.10, Self.movieDuration].filter { $0 <= available }
        leg = roaming ? (stops.randomElement() ?? available) : available
        guard leg >= 1 else { return nil }
    }

    func approachOrigin(at seconds: TimeInterval) -> CGPoint {
        let mix = (1 - cos(.pi * min(1, max(0, seconds / approach)))) / 2
        let x = home.midX - start.width / 2
        return CGPoint(x: x + (start.minX - x) * mix,
                       y: home.minY + (start.minY - home.minY) * mix)
    }

    func origin(at movieTime: TimeInterval, returning: Bool) -> CGPoint {
        // 淡入和淡出阶段平滑加减速，中段保持素材实测的支撑脚速度。
        let t = min(leg, max(0, returning ? leg - movieTime : movieTime))
        let ramp = Self.fadeDuration
        let edge = min(t, leg - t)
        let travel: Double
        if edge < ramp {
            let eased = (edge - ramp / .pi * sin(.pi * edge / ramp)) / 2
            travel = t < ramp ? eased : leg - ramp - eased
        } else {
            travel = t - ramp / 2
        }
        return CGPoint(x: start.minX + travel * speed, y: start.minY)
    }
}
