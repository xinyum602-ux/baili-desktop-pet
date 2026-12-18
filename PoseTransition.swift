import AppKit

private extension Pose {
    func eyePosition(on layer: CALayer, form: Form) -> CGPoint {
        let focus = eyes(in: form)
        let offset = CGPoint(x: (focus.x - layer.anchorPoint.x) * layer.bounds.width,
                             y: (focus.y - layer.anchorPoint.y) * layer.bounds.height)
            .applying(layer.affineTransform())
        return CGPoint(x: layer.position.x + offset.x, y: layer.position.y + offset.y)
    }
}

@MainActor
enum PoseTransition {
    static let curlDuration = 0.68

    // 先让下层接住画面，再让上层淡出，避免两层同时半透明、背景透过脸部。
    static func fade(_ layer: CALayer, from: Float, to: Float, onTop: Bool,
                     duration: Double, short: Bool = false, delay: Double = 0) {
        let lowerStart = short ? 0.24 : 0.09
        let lowerEnd = short ? 0.55 : 0.62
        let start = onTop ? (short ? 0.36 : 0.23) : (to > from ? lowerStart : 1 - lowerEnd)
        let end = onTop ? (short ? 0.64 : 0.77) : (to > from ? lowerEnd : 1 - lowerStart)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [from, from, to, to]
        fade.keyTimes = [0, NSNumber(value: start), NSNumber(value: end), 1]
        fade.duration = duration
        if delay > 0 {
            fade.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
            fade.fillMode = .backwards
        }
        fade.timingFunctions = [.init(name: .linear), .init(name: .easeInEaseOut), .init(name: .linear)]
        layer.opacity = to
        layer.add(fade, forKey: "poseFade")
    }

    // 两张画沿同一条轨迹交接。身高差大时只收拢较高的一张，避免每次换表情都缩放。
    static func blend(_ old: CALayer, _ new: CALayer, via curl: CALayer?, from previous: Pose, to next: Pose,
                      form: Form, size: CGSize, changingForm: Bool) -> Double {
        let a = previous.eyePosition(on: old, form: changingForm ? form.other : form)
        let b = next.eyePosition(on: new, form: form)
        let gap = b.y - a.y
        let distance = abs(gap) / size.height
        let quick = previous == .lift || next == .lift || (previous.airborne && next.airborne)
        let sleeping = previous.sleeping || next.sleeping
        let duration: Double
        if curl != nil { duration = curlDuration }
        else if quick { duration = 0.19 }
        else if sleeping { duration = 0.46 }
        else if changingForm { duration = 0.40 }
        else { duration = 0.28 + min(0.16, distance * 0.65) }
        let tall = gap < 0 ? old : new
        let height = gap < 0 ? a.y - old.position.y : b.y - new.position.y
        // 先分配两张画在窗口内可移动的距离，不把站姿的鞋底压到窗口以下。
        let shift = min(size.height * 0.10, abs(gap))
        let down = min(shift, max(0, tall.position.y))
        let up = min(shift, max(0, size.height - (gap < 0 ? new : old).frame.maxY))
        let remainder = max(0, abs(gap) - (down + up) / 2)
        let reduction = quick || distance < 0.045 ? 0 : min(0.40, 2 * remainder / max(1, height))
        // 若一张画的翼尖已贴住边界，让另一张画承担更多横向对齐。
        let dx = min(size.width * 0.2, abs(b.x - a.x))
        let direction: CGFloat = b.x > a.x ? 1 : -1
        func room(_ layer: CALayer) -> CGFloat {
            let half = layer.frame.width * (layer === tall ? 1 - reduction : 1) / 2
            let right = (layer === old) == (direction > 0)
            return max(0, (right ? size.width - layer.position.x : layer.position.x) - half)
        }
        let oldRoom = room(old), newRoom = room(new)
        let oldShift = min(oldRoom, dx + max(0, dx - newRoom))
        let newShift = min(newRoom, dx + max(0, dx - oldRoom))
        let curve = CAMediaTimingFunction(name: .easeInEaseOut)
        if let curl {
            // 平躺与站立间借用抱尾睡姿。只作为过渡图层，不改变当前动作和点播计时。
            let fold = CAKeyframeAnimation(keyPath: "opacity")
            fold.values = [0, 0, 1, 1, 0, 0]
            fold.keyTimes = [0, 0.10, 0.28, 0.65, 0.83, 1]
            fold.duration = duration
            fold.timingFunctions = Array(repeating: curve, count: 5)
            curl.opacity = 0
            curl.add(fold, forKey: "curl")
            let lower = CABasicAnimation(keyPath: "position.y")
            let rise = size.height * 0.065
            lower.fromValue = curl.position.y + (gap < 0 ? rise : 0)
            lower.toValue = curl.position.y + (gap < 0 ? 0 : rise)
            lower.duration = duration
            lower.timingFunction = curve
            curl.add(lower, forKey: "follow")
        }
        for layer in [old, new] {
            let leaving = layer === old
            let position = layer.position
            let shrink = layer === tall ? reduction : 0
            let x = position.x + direction * (leaving ? oldShift : -newShift)
            let offset = CGPoint(x: x, y: position.y + (layer === tall ? -down : up))
            let leg = curl == nil ? duration : duration / 2
            let delay = curl != nil && !leaving ? leg : 0
            let movement = CABasicAnimation(keyPath: "position")
            movement.fromValue = leaving ? position : offset
            movement.toValue = leaving ? offset : position
            movement.duration = leg
            movement.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
            movement.fillMode = .backwards
            movement.timingFunction = curve
            layer.add(movement, forKey: "follow")
            if shrink > 0 {
                let full = layer.bounds.size
                let small = CGSize(width: full.width * (1 - reduction), height: full.height * (1 - reduction))
                let scale = CABasicAnimation(keyPath: "bounds.size")
                scale.fromValue = leaving ? full : small
                scale.toValue = leaving ? small : full
                scale.duration = leg
                scale.beginTime = movement.beginTime
                scale.fillMode = .backwards
                scale.timingFunction = curve
                layer.add(scale, forKey: "settle")
            }
            fade(layer, from: leaving ? layer.opacity : 0, to: leaving ? 0 : 1, onTop: leaving,
                 duration: leg, short: distance > 0.19 || changingForm, delay: delay)
        }
        return duration
    }
}
