import AppKit
import AVFoundation

final class PetPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }

    // 由停靠和飞行逻辑分别限制位置，避免 AppKit 把无边框窗口弹回工作区。
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

final class PetView: NSView {
    private let sprite = CALayer()
    private var outgoing: [CALayer] = []
    private(set) var walker: AVPlayerLayer?
    private var pressPoint = NSPoint.zero
    private var origin = NSPoint.zero
    private var dragging = false
    private(set) var pressed = false
    private var pressedRegion = Pose.Region.body
    private var stoppedMoving = false
    weak var owner: PetController?

    private let halo = CALayer()
    private let orb = CALayer()
    private var resources: URL?
    private let artwork = NSCache<NSString, CGImage>()
    private var thumbnails: [String: NSImage] = [:]
    private var form = Form.mini
    private var size = CGSize.zero
    var hiddenBelowScreen: CGFloat = 0
    private var motion = true
    private(set) var pose = Pose.idle
    var pinned: Pose?
    var rotation = Rotation()
    private var timedPose: (pose: Pose, deadline: CFTimeInterval)?

    var rotationDelay: Double = 1 {
        didSet {
            if window?.isVisible == true { scheduleRotation() }
        }
    }

    private func scheduleRotation() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(rotatePose), object: nil)
        guard motion, pose == .idle, pinned == nil, walker == nil else { return }
        let wait = Double.random(in: form.rotationWait(multiplier: rotationDelay))
        perform(#selector(rotatePose), with: nil, afterDelay: wait)
    }

    var spriteFrame: CGRect {
        if let walker, walker.opacity > 0 { return walker.frame }
        return sprite.frame
    }

    // 坐下时图层会平移和缩放，取当前画面中的手臂位置。
    var cushionCenter: CGPoint {
        let current = sprite.presentation() ?? sprite
        let x = form == .mini ? 0.395 : 0.40
        let y = form == .mini ? 0.53 : 0.62
        let offset = CGPoint(x: (x - current.anchorPoint.x) * current.bounds.width,
                             y: (y - current.anchorPoint.y) * current.bounds.height)
            .applying(current.affineTransform())
        return CGPoint(x: current.position.x + offset.x, y: current.position.y + offset.y)
    }

    private func image(_ pose: Pose, for form: Form, closed: Bool = false) -> CGImage? {
        let key = form.rawValue + "-" + pose.rawValue + (closed ? "-closed" : "")
        if let cached = artwork.object(forKey: key as NSString) { return cached }
        guard let resources, let image = try? readImage(key, in: resources) else { return nil }
        artwork.setObject(image, forKey: key as NSString, cost: image.bytesPerRow * image.height)
        return image
    }

    func thumbnail(for pose: Pose) -> NSImage? {
        let key = form.rawValue + "-" + pose.rawValue
        if let cached = thumbnails[key] { return cached }
        guard let url = resources?.appendingPathComponent("Thumbnails/" + key + ".png"),
              let icon = NSImage(contentsOf: url) else { return nil }
        icon.size = NSSize(width: 24, height: 24)
        thumbnails[key] = icon
        return icon
    }

    private var masks: [String: Silhouette] = [:]
    private var stroke = Stroke()
    private var history = DragHistory()
    private var tracking: NSTrackingArea?
    private var accents: [CALayer] = []
    private var passthroughMonitor: Any?
    private var localMonitor: Any?
    static let pointerEvents: NSEvent.EventTypeMask = [
        .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
        .leftMouseUp, .rightMouseUp, .otherMouseUp
    ]

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.activeAlways, .inVisibleRect, .mouseMoved,
                                                         .mouseEnteredAndExited], owner: self)
        tracking = area
        addTrackingArea(area)
    }

    private func mask(_ pose: Pose, _ form: Form) -> Silhouette? {
        let key = form.rawValue + pose.rawValue
        if let mask = masks[key] { return mask }
        guard let artwork = image(pose, for: form), let mask = Silhouette(artwork) else { return nil }
        masks[key] = mask
        return mask
    }

    var visibleTop: CGFloat {
        sprite.position.y + sprite.bounds.height * (mask(pose, form)?.top ?? 1)
    }

    func region(at point: CGPoint) -> Pose.Region? {
        if let walker, walker.opacity > 0 {
            return walker.frame.contains(point) ? .body : nil
        }
        let current = sprite.presentation() ?? sprite
        let front = outgoing.last { ($0.presentation() ?? $0).opacity >= 0.5 }
        let visible = front?.presentation() ?? front ?? current
        // 停步时视频仍在最前方，继续沿用步行时的画面范围，避免套用下一张立绘的轮廓。
        if front is AVPlayerLayer { return visible.frame.contains(point) ? .body : nil }
        let shownPose = (front?.value(forKey: "sourcePose") as? String).flatMap(Pose.init(rawValue:)) ?? pose
        let shownForm = (front?.value(forKey: "sourceForm") as? String).flatMap(Form.init(rawValue:)) ?? form
        guard visible.bounds.width > 0, visible.bounds.height > 0 else { return nil }
        let offset = CGPoint(x: point.x - visible.position.x, y: point.y - visible.position.y)
            .applying(visible.affineTransform().inverted())
        let p = CGPoint(x: offset.x / visible.bounds.width + visible.anchorPoint.x,
                        y: offset.y / visible.bounds.height + visible.anchorPoint.y)
        guard mask(shownPose, shownForm)?.contains(p) == true else { return nil }
        return shownPose.region(x: p.x, y: p.y, form: shownForm)
    }

    // 仅在指针位于透明缺口时暂时让出窗口。离开缺口后卸载监听，不轮询鼠标。
    func resetPointer() {
        if let passthroughMonitor { NSEvent.removeMonitor(passthroughMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        passthroughMonitor = nil
        localMonitor = nil
        window?.ignoresMouseEvents = UserDefaults.standard.bool(forKey: "clickThrough")
        stroke.cancel()
    }

    @objc func updatePointer() {
        guard let window, window.isVisible, !pressed, !UserDefaults.standard.bool(forKey: "clickThrough") else { return }
        routePointer(at: window.mouseLocationOutsideOfEventStream)
    }

    func routePointer(at point: CGPoint) {
        guard let window else { return }
        guard bounds.contains(point), region(at: point) == nil else {
            if passthroughMonitor != nil || localMonitor != nil { resetPointer() }
            return
        }
        stroke.cancel()
        if localMonitor == nil {
            passthroughMonitor = NSEvent.addGlobalMonitorForEvents(matching: Self.pointerEvents) { [weak self] _ in
                MainActor.assumeIsolated { self?.updatePointer() }
            }
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: Self.pointerEvents) { [weak self] event in
                MainActor.assumeIsolated { self?.updatePointer() }
                return event
            }
        }
        window.ignoresMouseEvents = passthroughMonitor != nil
    }

    override func mouseEntered(with event: NSEvent) { updatePointer() }
    override func mouseExited(with event: NSEvent) {
        stroke.cancel()
        updatePointer()
    }
    override func mouseMoved(with event: NSEvent) {
        updatePointer()
        guard !pressed, NSEvent.pressedMouseButtons == 0, !pose.sleeping,
              owner?.canStroke == true, !UserDefaults.standard.bool(forKey: "clickThrough"),
              region(at: event.locationInWindow) == .head else {
            stroke.cancel()
            return
        }
        if stroke.add(x: event.locationInWindow.x / max(1, sprite.bounds.width * 0.46), time: event.timestamp) {
            owner?.strokeHead()
        }
    }

    // 拖动、滑翔是临时展示，不能覆盖点播截止时间。
    func carry(_ next: Pose) { present(next) }
    func cancelPress() {
        pressed = false
        dragging = false
        history = DragHistory()
        stroke.cancel()
    }

    private func lean(_ speed: CGFloat) {
        guard motion, owner?.physicsEnabled == true, pose == .lift else { return }
        let tilt = CAKeyframeAnimation(keyPath: "transform.rotation")
        let old = (sprite.presentation()?.value(forKeyPath: "transform.rotation") as? NSNumber)?.doubleValue ?? 0
        tilt.values = [old, max(-0.105, min(0.105, -speed / 11500)), 0]
        tilt.keyTimes = [0, 0.24, 1]
        tilt.duration = 0.32
        tilt.calculationMode = .cubic
        sprite.add(tilt, forKey: "lean")
    }

    @objc private func clearAccents() {
        accents.forEach { $0.removeFromSuperlayer() }
        accents.removeAll()
    }

    func sparkle(heart: Bool, trail: Bool = false) {
        guard motion, !pose.sleeping else { return }
        clearAccents()
        let color = heart ? NSColor.systemPink : NSColor(calibratedRed: 0.73, green: 0.65, blue: 1, alpha: 1)
        guard let symbol = NSImage(systemSymbolName: heart ? "heart.fill" : "sparkle", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [color])) else { return }
        let duration = 0.74
        for i in 0..<3 {
            let mark = CALayer()
            let side: CGFloat = (trail ? pose == .glideLeft : i == 1) ? 1 : -1
            let radius: CGFloat = i == 1 ? 15 : 11
            mark.bounds = CGRect(x: 0, y: 0, width: radius, height: radius)
            mark.contents = symbol
            mark.contentsGravity = .resizeAspect
            let offset = trail ? 0.4 : 0.28 + CGFloat(i) * 0.045
            mark.position = CGPoint(x: sprite.position.x + side * sprite.bounds.width * offset,
                                    y: min(bounds.height - 34, sprite.frame.maxY - sprite.bounds.height *
                                        (trail ? 0.50 : 0.19) + CGFloat(i * 6)))
            mark.opacity = 0
            layer?.addSublayer(mark)
            accents.append(mark)
            let rise = CABasicAnimation(keyPath: "position.y")
            rise.byValue = trail ? -12 : 23
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 1, 0.9, 0]
            let group = CAAnimationGroup()
            rise.duration = duration
            fade.duration = duration
            group.animations = [rise, fade]
            group.duration = duration
            group.beginTime = CACurrentMediaTime() + Double(i) * 0.07
            mark.add(group, forKey: "accent")
        }
        perform(#selector(clearAccents), with: nil, afterDelay: duration + 0.16)
    }

    func suspend() {
        cancelPress()
        resetPointer()
        rotation.previous = nil
        detachVideo()?.removeFromSuperlayer()
        clearOutgoing()
        stopPose()
        artwork.removeAllObjects()
    }

    // 点播时挂载透明视频。暂停、转向、结束都复用同一个播放器。
    func beginWalk(_ path: WalkPath) throws {
        guard let movie = resources?.appendingPathComponent("full-walk.mov"),
              FileManager.default.isReadableFile(atPath: movie.path) else { throw CocoaError(.fileNoSuchFile) }
        let player = AVPlayer(url: movie)
        player.isMuted = true
        player.actionAtItemEnd = .pause
        let video = AVPlayerLayer(player: player)
        walker = video
        size.width = path.start.width
        show(.idle)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        video.isOpaque = false
        video.backgroundColor = NSColor.clear.cgColor
        video.videoGravity = .resizeAspect
        video.anchorPoint = CGPoint(x: 0.5, y: 0)
        video.bounds = CGRect(origin: .zero, size: path.videoSize)
        video.position = CGPoint(x: size.width / 2 - path.inset, y: 0)
        video.opacity = 0
        layer?.addSublayer(video)
        CATransaction.commit()
    }

    func showVideo(_ visible: Bool, path: WalkPath, returning: Bool) {
        guard let walker, visible != (walker.opacity > 0) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if visible {
            let facing: CGFloat = (path.speed < 0) != returning ? -1 : 1
            walker.position = CGPoint(x: size.width / 2 - facing * path.inset, y: sprite.position.y)
            walker.setAffineTransform(CGAffineTransform(scaleX: facing, y: 1))
        }
        for layer in [sprite, walker] {
            let top = layer === walker
            PoseTransition.fade(layer, from: layer.presentation()?.opacity ?? layer.opacity,
                                to: top == visible ? 1 : 0, onTop: top, duration: WalkPath.fadeDuration)
        }
        CATransaction.commit()
    }

    private func detachVideo() -> AVPlayerLayer? {
        guard let walker else { return nil }
        walker.player?.pause()
        walker.opacity = walker.presentation()?.opacity ?? walker.opacity
        walker.removeAllAnimations()
        sprite.removeAnimation(forKey: "poseFade")
        sprite.opacity = 1
        self.walker = nil
        return walker
    }

    func effect(_ effect: CompanionEffect) {
        guard motion else { return }
        clearEffect()
        effect.add(to: sprite, eyes: pose.eyes(in: form), form: form)
    }

    private func clearEffect() {
        sprite.sublayers?.filter { $0.name == "companionEffect" }.forEach { $0.removeFromSuperlayer() }
    }

    private func stopPose() {
        clearEffect()
        stroke.cancel()
        clearAccents()
        NSObject.cancelPreviousPerformRequests(withTarget: self)
        halo.removeAllAnimations()
        orb.removeAllAnimations()
        orb.removeFromSuperlayer()
        sprite.removeAllAnimations()
    }

    @objc private func clearOutgoing() {
        for layer in outgoing { layer.removeFromSuperlayer() }
        outgoing.removeAll()
    }

    // 连续点播时冻结还看得见的旧画面，取消尚未出现的中间姿势。
    private func interruptFade(duration: Double) {
        outgoing.removeAll { layer in
            let visible = layer.presentation() ?? layer
            let opacity = visible.opacity
            guard opacity > 0.01 else {
                layer.removeFromSuperlayer()
                return true
            }
            layer.position = visible.position
            layer.bounds = visible.bounds
            layer.removeAllAnimations()
            PoseTransition.fade(layer, from: opacity, to: 0, onTop: true, duration: duration)
            return false
        }
    }

    func load(in directory: URL) throws {
        resources = directory
        artwork.countLimit = 8
        artwork.totalCostLimit = 24 * 1024 * 1024
        // 预检图片头，损坏时在启动阶段报错，不把整套原图留在内存里。
        for form in Form.allCases {
            for pose in Pose.allCases {
                _ = try readImage(form.rawValue + "-" + pose.rawValue, in: directory)
            }
        }
        wantsLayer = true
        sprite.anchorPoint = CGPoint(x: 0.5, y: 0)
        sprite.minificationFilter = .trilinear
        halo.contents = try readImage("halo", in: directory)
        orb.contents = halo.contents
        orb.minificationFilter = .trilinear
        halo.minificationFilter = .trilinear
        halo.opacity = 0
        layer?.addSublayer(sprite)
        layer?.addSublayer(halo)
    }

    func aspectRatio(for form: Form) -> CGFloat {
        guard let image = image(.idle, for: form) else { return 1 }
        return CGFloat(image.width) / CGFloat(image.height)
    }

    func display(_ form: Form, size: CGSize, motion: Bool, transform: Bool) {
        let resized = self.size != size
        self.form = form
        self.size = size
        self.motion = motion
        // 变身、缩放和拖动只改变展示方式，不重新计时或打断点播。
        if let timedPose, timedPose.deadline <= CACurrentMediaTime() { self.timedPose = nil }
        let next = pose.sleeping ? pose : timedPose?.pose ?? pinned ?? .idle
        present(next, changingForm: transform, resized: resized, finishingWalk: walker != nil)
        guard motion, transform else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let diameter = min(size.width, sprite.bounds.height)
        halo.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        halo.position = CGPoint(x: sprite.frame.midX, y: sprite.frame.midY)
        CATransaction.commit()
        let flash = CAKeyframeAnimation(keyPath: "opacity")
        flash.values = [0, 1, 0.95, 0]
        flash.keyTimes = [0, 0.2, 0.55, 1]
        let expand = CABasicAnimation(keyPath: "transform.scale")
        expand.fromValue = 0.34
        expand.toValue = 1
        let spin = CABasicAnimation(keyPath: "transform.rotation")
        spin.fromValue = form == .mini ? 1.2 : -1.2
        spin.toValue = 0
        let magic = CAAnimationGroup()
        for effect in [flash, expand, spin] { effect.duration = 0.72 }
        magic.animations = [flash, expand, spin]
        magic.duration = 0.72
        halo.add(magic, forKey: "magic")
    }

    // 中断时沿用屏幕上实际可见的位置、角度和透明度。
    private func capturePose() -> CALayer {
        let current = sprite.presentation() ?? sprite
        let copy = CALayer()
        copy.setValue(pose.rawValue, forKey: "sourcePose")
        copy.setValue(sprite.value(forKey: "sourceForm"), forKey: "sourceForm")
        copy.contents = current.contents ?? sprite.contents
        copy.anchorPoint = sprite.anchorPoint
        copy.bounds = current.bounds
        copy.position = CGPoint(x: size.width / 2 + current.position.x - sprite.position.x,
                                y: current.position.y)
        let fit = min(1, size.width / max(1, copy.bounds.width), size.height / max(1, copy.bounds.height))
        copy.transform = CATransform3DScale(current.transform, fit, fit, 1)
        copy.opacity = current.opacity
        copy.minificationFilter = sprite.minificationFilter
        layer?.insertSublayer(copy, above: sprite)
        return copy
    }

    func show(_ next: Pose, temporary: Bool = false) {
        timedPose = temporary && next.duration > 0 ? (next, CACurrentMediaTime() + next.duration) : nil
        present(next)
    }

    private func place(_ layer: CALayer, image: CGImage, pose: Pose) {
        let ratio = CGFloat(image.width) / CGFloat(image.height)
        let height = min(size.height, size.width / ratio)
        let altitude = pose.airborne ? 5 + (size.height - height) * 0.83 : 0
        // 底边停靠时，趴睡等矮姿势也要留出可见、可点击的部分。
        let baseline = max(pose == .lift ? 10 : altitude, hiddenBelowScreen - height / 2)
        layer.position = CGPoint(x: size.width / 2, y: baseline)
        layer.bounds = CGRect(x: 0, y: 0, width: height * ratio, height: height)
        layer.contents = image
        layer.setValue(form.rawValue, forKey: "sourceForm")
        layer.setValue(pose.rawValue, forKey: "sourcePose")
    }

    private func curledPose(between previous: Pose, and next: Pose) -> CALayer? {
        guard (next == .nap || previous == .nap), previous != .sleep, next != .sleep,
              previous != next, let image = image(.sleep, for: form) else { return nil }
        let curled = CALayer()
        curled.anchorPoint = sprite.anchorPoint
        curled.minificationFilter = sprite.minificationFilter
        place(curled, image: image, pose: .sleep)
        layer?.insertSublayer(curled, above: sprite)
        return curled
    }

    private func present(_ next: Pose, changingForm: Bool = false, resized: Bool = false,
                         finishingWalk: Bool = false) {
        guard let image = image(next, for: form) else { return }
        let previous = pose
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let video = finishingWalk ? detachVideo() : nil
        let oldCenter = sprite.position.x
        let fadingVideo = motion && (video?.opacity ?? 0) > 0.01 && window?.isVisible == true
        if !fadingVideo { video?.removeFromSuperlayer() }
        let transition = motion && sprite.contents != nil && window?.isVisible == true &&
            (changingForm || ((!resized || finishingWalk) && previous != next))
        let old = transition && !fadingVideo ? capturePose() : nil
        if !transition || resized { clearOutgoing() }
        stopPose()
        pose = next
        place(sprite, image: image, pose: next)
        perform(#selector(updatePointer), with: nil, afterDelay: transition ? 0.46 : 0)
        if let timedPose, timedPose.pose == next {
            perform(#selector(rest), with: nil, afterDelay: max(0, timedPose.deadline - CACurrentMediaTime()))
        }
        guard motion else { return }
        var delay = 0.0
        if let video, fadingVideo {
            // 中途停步时把暂停画面留到下一张立绘接住它，窗口宽度立即恢复。
            video.position.x += size.width / 2 - oldCenter
            let opacity = video.opacity
            PoseTransition.fade(video, from: opacity, to: 0, onTop: true, duration: WalkPath.fadeDuration)
            PoseTransition.fade(sprite, from: 1 - opacity, to: 1,
                                onTop: false, duration: WalkPath.fadeDuration)
            outgoing.append(video)
        } else if let old {
            let curl = old.opacity > 0.5 ? curledPose(between: previous, and: next) : nil
            let duration = PoseTransition.blend(old, sprite, via: curl, from: previous, to: next, form: form,
                                                size: size, changingForm: changingForm)
            delay = duration * 0.5
            interruptFade(duration: curl == nil ? duration : delay)
            if let curl { outgoing.append(curl) }
            outgoing.append(old)
        }
        if !outgoing.isEmpty {
            while outgoing.count > 3 { outgoing.removeFirst().removeFromSuperlayer() }
            perform(#selector(clearOutgoing), with: nil, afterDelay: PoseTransition.curlDuration + 0.02)
        }
        let breath = CABasicAnimation(keyPath: "transform.scale.y")
        breath.fromValue = 1
        breath.toValue = next.sleeping ? 1.022 : next.airborne ? 1.006 : 1.012
        breath.duration = next.sleeping || next.airborne ||
            [.read, .tea, .sit, .cuddle, .music, .kitten, .lantern].contains(next) ? 2.5 : 1.9
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        sprite.add(breath, forKey: "breath")
        switch next {
        case .idle:
            perform(#selector(blink), with: nil, afterDelay: Double.random(in: 3...7))
            scheduleRotation()
        case .wave:
            bounce(after: delay)
            animate("transform.rotation", [0, 0.032, -0.02, 0.024, 0], duration: 1.25, after: delay)
        case .heart:
            bounce(after: delay)
            animate("transform.rotation", [0, -0.018, 0.014, 0], duration: 0.9, after: delay)
        case .curious:
            animate("transform.rotation", [0, 0.028, 0.028, 0], duration: 1.6)
        case .pout:
            animate("transform.translation.x", [0, -3, 3, -2, 2, 0], duration: 0.42, after: delay)
        case .stretch:
            animate("transform.translation.y", [0, 5, 8, 8, 3, 0], duration: 2.5, after: delay)
        case .tea:
            animate("transform.rotation", [0, -0.012, -0.012, 0], duration: 2.2)
        case .sit:
            animate("transform.rotation", [0, -0.018, 0], duration: 2.4)
        case .cuddle:
            animate("transform.rotation", [0, 0.025, -0.018, 0], duration: 2.8)
        case .laptop:
            animate("transform.translation.y", [0, 1, 0, 1, 0], duration: 0.7)
        case .hover, .glideLeft, .glideRight:
            perform(#selector(blink), with: nil, afterDelay: Double.random(in: 1.0...1.5))
            let float = CABasicAnimation(keyPath: "transform.translation.y")
            float.fromValue = 0
            float.toValue = next == .hover ? (form == .mini ? 6 : 8) : 4
            float.duration = 1.55
            float.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            float.autoreverses = true
            float.repeatCount = .infinity
            sprite.add(float, forKey: "hover")
        case .spell:
            let diameter = sprite.bounds.width * 0.25
            orb.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
            orb.position = CGPoint(x: sprite.bounds.width * (form == .mini ? 0.45 : 0.44),
                                   y: sprite.bounds.height * (form == .mini ? 0.716 : 0.764))
            sprite.addSublayer(orb)
            let spin = CABasicAnimation(keyPath: "transform.rotation")
            spin.fromValue = 0
            spin.toValue = Double.pi * 2
            spin.duration = 6
            spin.repeatCount = .infinity
            orb.add(spin, forKey: "orbit")
        case .lift: break
        case .sleep, .nap, .blink, .read, .music, .kitten, .game, .bouquet, .camera, .lantern,
             .cake, .starchart, .hatch, .letter, .potion, .butterfly: break
        }
    }

    private func animate(_ path: String, _ values: [Double], duration: TimeInterval, after delay: Double = 0) {
        let movement = CAKeyframeAnimation(keyPath: path)
        movement.beginTime = sprite.convertTime(CACurrentMediaTime(), from: nil) + delay
        movement.values = values
        movement.duration = duration
        movement.calculationMode = .cubic
        sprite.add(movement, forKey: path)
    }

    @objc func rest() { show(pinned ?? .idle) }

    @objc func rotatePose() {
        guard motion, pose == .idle, pinned == nil, walker == nil, window?.isVisible == true else { return }
        if pressed || owner?.interactionActive == true {
            scheduleRotation()
            return
        }
        if owner?.tryAutomaticMovement() == true { return }
        let next = rotation.draw(hour: Calendar.current.component(.hour, from: Date()),
                                 roaming: owner?.movementMode == .roam, fraction: Double.random(in: 0..<1))
        show(next, temporary: true)
        owner?.chat(.pause)
    }

    @objc private func blink() {
        guard motion, pose == .idle || pose.airborne, let open = image(pose, for: form),
              let closed = pose.airborne ? image(pose, for: form, closed: true) : image(.blink, for: form)
        else { return }
        let blink = CAKeyframeAnimation(keyPath: "contents")
        blink.calculationMode = .discrete
        blink.values = [open, closed, open]
        blink.keyTimes = [0, 0.15, 0.78]
        blink.duration = Double.random(in: 0.16...0.24)
        sprite.add(blink, forKey: "blink")
        perform(#selector(self.blink), with: nil, afterDelay: Double.random(in: 3...7))
    }

    private func bounce(after delay: Double) {
        let hop = CAKeyframeAnimation(keyPath: "transform.translation.y")
        hop.beginTime = sprite.convertTime(CACurrentMediaTime(), from: nil) + delay
        hop.values = form == .mini ? [0, 10, 0, 3, 0] : [0, 5, 0, 1, 0]
        hop.keyTimes = [0, 0.32, 0.68, 0.84, 1]
        hop.duration = 0.4
        hop.calculationMode = .cubic
        sprite.add(hop, forKey: "hop")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window, let region = region(at: event.locationInWindow), owner?.suspended == false else { return }
        pressed = true
        stroke.cancel()
        pressedRegion = region
        let pointer = window.convertPoint(toScreen: event.locationInWindow)
        history = DragHistory()
        history.add(pointer, at: event.timestamp)
        owner?.beginTouch()
        owner?.interruptWork()
        stoppedMoving = owner?.landHere() ?? false
        pressPoint = window.convertPoint(fromScreen: pointer)
        origin = window.frame.origin
        dragging = false
        owner?.dismissMessage()
    }

    override func mouseDragged(with event: NSEvent) {
        guard pressed, let window else { return }
        let pointer = window.convertPoint(toScreen: event.locationInWindow)
        let target = CGPoint(x: pointer.x - pressPoint.x, y: pointer.y - pressPoint.y)
        history.add(pointer, at: event.timestamp)
        guard dragging || hypot(target.x - origin.x, target.y - origin.y) >= 4 else { return }
        if !dragging {
            owner?.putAwayStar()
            rotation.previous = nil
            if !pose.sleeping { carry(.lift) }
        }
        dragging = true
        lean(history.velocity(at: event.timestamp).x)
        window.setFrameOrigin(target)
    }

    override func mouseUp(with event: NSEvent) {
        guard pressed else { return }
        pressed = false
        if dragging {
            owner?.release(velocity: history.velocity(at: event.timestamp))
        } else if event.clickCount == 2 {
            owner?.switchForm()
        } else if event.clickCount == 1 && !stoppedMoving {
            owner?.pet(region: pressedRegion)
        }
        cancelPress()
        updatePointer()
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let owner, region(at: event.locationInWindow) != nil else { return }
        stroke.cancel()
        owner.dismissMessage()
        NSMenu.popUpContextMenu(owner.controls, with: event, for: self)
    }
}

@MainActor
final class PetController: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    private let panel = PetPanel()
    private let view = PetView()
    let message = PetPanel()
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let controls = NSMenu()
    private let preferences = UserDefaults.standard
    private var form = Form.mini
    private var percent = 100
    private var settings: SettingsPanel?
    private var dialogue = CompanionLines()
    private(set) var star: StarToy?
    private var toyWindow: PetPanel?
    private var pendingTap: (pose: Pose, region: Pose.Region)?
    private(set) var glide: GlidePath?
    private(set) var flight: FlightPath?
    private(set) var walk: WalkPath?
    private enum WalkStage { case approach, outbound, turn, inbound, settle }
    private var walkStage = WalkStage.approach
    private var playingWalk: Bool { walk != nil && (walkStage == .outbound || walkStage == .inbound) }
    private var moving: Bool { walk != nil || flight != nil || glide != nil || star?.playing == true }
    private var movementTimer: Timer?
    private var departure: CFTimeInterval = 0
    private var pausedAt: CFTimeInterval?
    private var automaticMovement = false
    private var posesBeforeMoving = 0
    private var walkNext = true
    var movementMode: MovementMode { MovementMode.saved(in: preferences) }
    fileprivate var interactionActive: Bool {
        suspended || view.pressed || settings?.isVisible == true || pendingTap != nil || pausedAt != nil
    }
    private var motion: Bool {
        !suspended && !preferences.bool(forKey: "still") && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    fileprivate var physicsEnabled: Bool { preferences.bool(forKey: "physicsEnabled") }

    enum Inactive { case display, session, machine }
    private var inactive: Set<Inactive> = []
    var suspended: Bool { !inactive.isEmpty }
    private var visibleBeforeSleep = false

    @objc private func workspaceChanged(_ note: Notification) {
        switch note.name {
        case NSWorkspace.screensDidSleepNotification: setSuspended(.display, true)
        case NSWorkspace.screensDidWakeNotification: setSuspended(.display, false)
        case NSWorkspace.sessionDidResignActiveNotification: setSuspended(.session, true)
        case NSWorkspace.sessionDidBecomeActiveNotification: setSuspended(.session, false)
        case NSWorkspace.willSleepNotification: setSuspended(.machine, true)
        case NSWorkspace.didWakeNotification: setSuspended(.machine, false)
        default: break
        }
    }

    func setSuspended(_ reason: Inactive, _ value: Bool) {
        let wasSuspended = suspended
        if value { inactive.insert(reason) } else { inactive.remove(reason) }
        guard wasSuspended != suspended else { return }
        if suspended {
            visibleBeforeSleep = panel.isVisible
            interruptWork()
            dismissMessage()
            panel.orderOut(nil)
            cancelMovement()
            view.suspend()
        } else {
            render(at: anchor, on: panel.screen, reveal: visibleBeforeSleep, remember: false)
        }
    }

    var canStroke: Bool {
        star == nil && !moving && !interactionActive && panel.isVisible && !view.pose.sleeping
    }

    func strokeHead() {
        guard canStroke else { return }
        beginTouch()
        interruptWork()
        view.rotation.previous = nil
        pendingTap = (view.pose, .head)
        reply()
    }

    func release(velocity: CGPoint) {
        guard motion, physicsEnabled, !moving, !view.pose.sleeping, let area = panel.screen?.visibleFrame,
              let path = GlidePath(frame: panel.frame, area: area, velocity: velocity) else {
            settle()
            return
        }
        glide = path
        view.carry(path.heading)
        view.sparkle(heart: false, trail: true)
        startClock()
    }

    func advanceGlide(to elapsed: TimeInterval) {
        guard let glide else { return }
        let sample = glide.sample(at: elapsed)
        movePanel(to: sample.origin)
        if elapsed >= glide.duration { settle() }
        else if sample.pose != view.pose { view.carry(sample.pose) }
    }

    private(set) var workServer: WorkServer?
    private(set) var workStatus: WorkStatus?
    private var workBeforeWait: WorkStatus?
    private var workNote = "仅接收已配对的本机工具发来的状态。"
    private(set) var lastLine: String?

    private func configureWork(_ enabled: Bool) {
        workServer?.stop()
        workServer = nil
        interruptWork()
        preferences.set(enabled, forKey: "workEnabled")
        workNote = "仅接收已配对的本机工具发来的状态。"
        if enabled {
            do {
                let server = try WorkServer()
                workServer = server
                workNote = "正在启动本机联动…"
                server.start { [weak self, weak server] state in
                    guard let self, let server, self.workServer === server else { return }
                    switch state {
                    case .ready:
                        self.workNote = "仅监听本机 127.0.0.1 端口 17341。"
                    case .unavailable:
                        self.workNote = "本机联动暂时不可用，等待恢复…"
                    case .failed:
                        self.configureWork(false)
                        self.workNote = "启动失败，请检查端口 17341 和配对文件。"
                    case .starting, .stopped: return
                    }
                    self.syncWork()
                } receive: { [weak self, weak server] event in
                    guard let self, let server, self.workServer === server else { return false }
                    return self.receiveWork(event)
                }
            } catch {
                preferences.set(false, forKey: "workEnabled")
                workNote = "无法启动，请检查本机配对文件的读写权限。"
            }
        }
        syncWork()
    }

    func syncWork() {
        settings?.showWork(enabled: workServer != nil, available: workServer?.ready == true, note: workNote)
    }

    @objc func setWork(_ sender: NSSwitch) {
        configureWork(sender.state == .on)
        sender.state = workServer == nil ? .off : .on
    }

    @objc func previewEffect(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let event = WorkStatus(rawValue: name) else { return }
        preview(event)
    }

    @objc func testWork() { preview(.waiting) }

    private func preview(_ event: WorkStatus) {
        interruptWork()
        if receiveWork(event, preview: true) {
            syncWork()
        } else {
            settings?.showWork(enabled: workServer != nil, available: workServer?.ready == true,
                               note: "请在白璃可见、清醒且动画开启时预览。")
        }
    }

    @discardableResult
    func receiveWork(_ incoming: WorkStatus, preview: Bool = false) -> Bool {
        guard preview || workServer?.ready == true else { return false }
        // 工具结束不一定对应授权。只在递信等待中恢复，不能重启用户已经打断的任务。
        guard incoming != .resume || workStatus == .waiting else { return false }
        if incoming == .testEnded && workStatus != .testing && workStatus != .waiting { return false }
        if incoming == .finish && workStatus?.terminal == true { return true }
        let event: WorkStatus
        switch incoming {
        case .resume: event = workBeforeWait ?? .working
        case .testEnded: event = .working
        case .finish: event = .idle
        default: event = incoming
        }
        if event == .idle {
            interruptWork()
            return true
        }
        guard star == nil, motion, panel.isVisible, !view.pressed, !moving, !view.pose.sleeping,
              pausedAt == nil, pendingTap == nil,
              preview || (settings?.isVisible != true && view.pinned == nil && (view.pose == .idle || workStatus != nil))
        else { return false }
        if let current = workStatus {
            if current == event { return true }
            let activity: [WorkStatus] = [.thinking, .working, .reading, .coding, .testing]
            guard !current.terminal, current == .waiting || event.terminal || event == .waiting ||
                    (activity.contains(current) && activity.contains(event)) else { return false }
        }
        guard let pose = event.pose else { return false }
        view.rotation.previous = nil
        dismissMessage()
        workBeforeWait = event == .waiting ? workStatus : nil
        workStatus = event
        showActivity(event, pose: pose)
        if !preview && event == .success { chat(.success) }
        if !preview && event == .error && preferences.bool(forKey: "easterEggs") { chat(.error) }
        else if let line = event.line { say(line, seconds: 2.5) }
        cancelWorkTimers()
        if !preview && [.working, .coding, .testing].contains(event) {
            perform(#selector(workBreak), with: nil, afterDelay: 65)
        }
        perform(#selector(interruptWork), with: nil, afterDelay: preview ? 3 : (event.terminal ? pose.duration : 120))
        return true
    }

    private func showActivity(_ event: WorkStatus, pose: Pose) {
        view.show(pose)
        switch event {
        case .working, .coding: view.effect(.keyboard)
        case .testing: view.effect(.tests)
        case .error: view.effect(.sweat)
        case .success: view.effect(.stars)
        default: break
        }
    }

    private func cancelWorkTimers() {
        for selector in [#selector(workBreak), #selector(resumeActivity), #selector(interruptWork)] {
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: selector, object: nil)
        }
    }

    @objc func workBreak() {
        guard let workStatus, [.working, .coding, .testing].contains(workStatus), !interactionActive else { return }
        view.show(Bool.random() ? .tea : .stretch)
        chat(.breakTime)
        perform(#selector(resumeActivity), with: nil, afterDelay: 3.5)
    }

    @objc func resumeActivity() {
        guard let workStatus, let pose = workStatus.pose else { return }
        showActivity(workStatus, pose: pose)
    }

    @objc func interruptWork() {
        guard workStatus != nil else { return }
        cancelWorkTimers()
        workBeforeWait = nil
        workStatus = nil
        dismissMessage()
        view.rest()
    }

    func applicationWillTerminate(_ notification: Notification) {
        workServer?.stop()
        cancelMovement()
        view.suspend()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            guard let directory = Bundle.main.resourceURL else { throw CocoaError(.fileNoSuchFile) }
            try view.load(in: directory)
        } catch {
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
            return
        }
        preferences.register(defaults: ["easterEggs": true, "opacity": 100, "alwaysOnTop": true, "showBubbles": true,
                                        "physicsEnabled": true, "pace": 1])
        applyWindowOptions()
        view.rotationDelay = SettingsPanel.delay(for: preferences.integer(forKey: "pace"))
        form = Form(rawValue: preferences.string(forKey: "form") ?? "") ?? .mini
        let savedSize = preferences.integer(forKey: "size")
        if SettingsPanel.sizes.contains(savedSize) { percent = savedSize }
        if let saved = preferences.string(forKey: "pinnedPose"),
           let pose = Pose(rawValue: saved), Pose.selectable.contains(pose) {
            view.pinned = pose
        }
        view.owner = self
        panel.contentView = view
        panel.acceptsMouseMovedEvents = true
        message.ignoresMouseEvents = true
        message.hasShadow = true
        status.button?.image = NSImage(systemSymbolName: "moon.stars.fill", accessibilityDescription: "白璃桌宠")
        status.button?.toolTip = "白璃桌宠 · Lunelle"
        controls.delegate = self
        status.menu = controls
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refreshMotion),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
                     NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(workspaceChanged(_:)),
                                                              name: name, object: nil)
        }
        if preferences.bool(forKey: "workEnabled") { configureWork(true) }
        if let saved = preferences.string(forKey: "anchor") {
            render(at: NSPointFromString(saved), reveal: true, remember: false)
        } else {
            resetPosition()
            say("双击变身，右键选姿势", seconds: 5)
        }
        // 仅本次启动试播，不写进偏好，也不改变自动轮换。
        if CommandLine.arguments.contains("--preview-walk") { startWalk() }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        guard !suspended else { return }
        render(at: anchor, remember: false)
    }

    private var anchor: CGPoint { CGPoint(x: panel.frame.midX, y: panel.frame.minY) }

    // 与普通动作共用轮换计时。移动后先在落点做一两个动作，再决定下一趟。
    func tryAutomaticMovement() -> Bool {
        let mode = movementMode
        guard mode != .off, motion, panel.isVisible, !moving, !interactionActive,
              view.pinned == nil, view.pose == .idle else { return false }
        if posesBeforeMoving > 0 {
            posesBeforeMoving -= 1
            return false
        }
        if mode == .roundTrip {
            guard startFlight() else { return false }
        } else {
            let canWalk = form == .full
            if canWalk && walkNext && beginWalk(roaming: true) {
                walkNext = false
            } else if startFlight(roaming: true) {
                walkNext = true
            } else if canWalk && !walkNext && beginWalk(roaming: true) {
                walkNext = false
            } else {
                return false
            }
        }
        view.rotation.previous = nil
        automaticMovement = true
        posesBeforeMoving = mode == .roam ? Int.random(in: 1...2) : 1
        return true
    }

    @discardableResult
    private func startFlight(roaming: Bool = false) -> Bool {
        putAwayStar()
        guard motion, panel.isVisible, !view.pose.sleeping, !moving,
              let screen = panel.screen,
              let path = FlightPath(frame: panel.frame, area: screen.visibleFrame, roaming: roaming) else { return false }
        dismissMessage()
        flight = path
        view.show(.hover)
        startClock()
        return true
    }

    @objc private func startWalk() {
        _ = beginWalk(roaming: false)
    }

    private func beginWalk(roaming: Bool) -> Bool {
        putAwayStar()
        guard motion, form == .full, panel.isVisible, !view.pose.sleeping, !moving,
              let area = panel.screen?.visibleFrame,
              let path = WalkPath(frame: panel.frame, area: area, roaming: roaming) else { return false }
        dismissMessage()
        do {
            try view.beginWalk(path)
        } catch {
            if !roaming { NSAlert(error: error).runModal() }
            return false
        }
        walk = path
        walkStage = .approach
        panel.setFrame(CGRect(origin: path.approachOrigin(at: 0), size: path.start.size), display: true)
        startClock()
        return true
    }

    private func startClock() {
        departure = CACurrentMediaTime()
        movementTimer = Timer.scheduledTimer(timeInterval: 1.0 / 60, target: self,
                                             selector: #selector(movementTick(_:)), userInfo: nil, repeats: true)
    }

    @objc private func movementTick(_ timer: Timer) {
        guard pausedAt == nil else { return }
        let elapsed = CACurrentMediaTime() - departure
        if star?.playing == true { advanceStar(to: elapsed) }
        else if glide != nil { advanceGlide(to: elapsed) }
        else if walk != nil { advanceWalk(to: elapsed) }
        else { advanceFlight(to: elapsed) }
    }

    private func advanceWalk(to elapsed: TimeInterval) {
        guard let walk, let layer = view.walker, let player = layer.player else { return }
        // 计时器只管窗口位置。视频卡住时不让窗口继续空走，也不能永远占用桌宠。
        if player.status == .failed || player.currentItem?.status == .failed || elapsed > walk.leg + 3 {
            finishWalk(walk)
            say("步行视频暂时无法播放", seconds: 3)
            return
        }
        switch walkStage {
        case .approach, .turn:
            let first = walkStage == .approach
            if first { movePanel(to: walk.approachOrigin(at: elapsed)) }
            guard elapsed >= (first ? walk.approach : walk.turn),
                  player.currentItem?.status == .readyToPlay, layer.isReadyForDisplay,
                  player.currentTime().seconds < 0.01 else { return }
            walkStage = first ? .outbound : .inbound
            departure = CACurrentMediaTime()
            view.showVideo(true, path: walk, returning: !first)
            player.play()
        case .outbound, .inbound:
            let returning = walkStage == .inbound
            let t = player.currentTime().seconds
            guard t.isFinite else { return }
            movePanel(to: walk.origin(at: t, returning: returning))
            if t >= walk.leg - WalkPath.fadeDuration {
                view.showVideo(false, path: walk, returning: returning)
            }
            guard t >= walk.leg - 0.001 else { return }
            player.pause()
            if walk.roaming {
                finishRoaming(at: walk.destination)
                return
            }
            walkStage = returning ? .settle : .turn
            departure = CACurrentMediaTime()
            if !returning { player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) }
        case .settle:
            movePanel(to: walk.approachOrigin(at: walk.approach - elapsed))
            if elapsed >= walk.approach { finishWalk(walk) }
        }
    }

    private func finishWalk(_ path: WalkPath) {
        cancelMovement()
        panel.setFrame(path.home, display: true)
        view.display(form, size: CGSize(width: path.home.width, height: path.home.height - 20),
                     motion: motion, transform: false)
    }

    private func finishRoaming(at frame: CGRect) {
        // 保留用户最后一次手动停靠的位置，只改变这次运行中的落点。
        render(at: CGPoint(x: frame.midX, y: frame.minY), on: panel.screen, remember: false)
    }

    func advanceFlight(to elapsed: TimeInterval) {
        guard let flight else { return }
        if elapsed >= flight.duration {
            if automaticMovement { view.rotation.previous = .hover }
            if flight.roaming {
                finishRoaming(at: CGRect(origin: flight.destination, size: panel.frame.size))
                return
            }
            cancelMovement()
            panel.setFrameOrigin(flight.home)
            view.rest()
            return
        }
        let sample = flight.sample(at: elapsed)
        if sample.pose != view.pose { view.show(sample.pose) }
        movePanel(to: sample.origin)
    }

    private func movePanel(to origin: CGPoint) {
        let point = CGPoint(x: origin.x.rounded(), y: origin.y.rounded())
        if panel.frame.origin != point {
            panel.setFrameOrigin(point)
            view.updatePointer()
        }
    }

    private func cancelMovement() {
        putAwayStar()
        movementTimer?.invalidate()
        movementTimer = nil
        pausedAt = nil
        automaticMovement = false
        glide = nil
        flight = nil
        walk = nil
    }

    @discardableResult
    func landHere() -> Bool {
        guard moving else { return false }
        if star != nil {
            putAwayStar()
            return true
        }
        render(at: anchor, on: panel.screen)
        return true
    }

    @objc private func toggleFlight() {
        if !landHere() { startFlight() }
    }

    func menuWillOpen(_ menu: NSMenu) {
        dialogue.touch()
        interruptWork()
        pausedAt = CACurrentMediaTime()
        if playingWalk { view.walker?.player?.pause() }
    }

    func menuDidClose(_ menu: NSMenu) {
        if let pausedAt, moving {
            departure += CACurrentMediaTime() - pausedAt
            if playingWalk { view.walker?.player?.play() }
        }
        pausedAt = nil
    }

    private func render(at point: CGPoint, on display: NSScreen? = nil,
                        transform: Bool = false, reveal: Bool = false, remember: Bool = true) {
        cancelMovement()
        let requestedHeight = form.height * CGFloat(percent) / 100
        let center = CGPoint(x: point.x, y: point.y + (requestedHeight.rounded() + 20) / 2)
        let screens = NSScreen.screens
        guard let screen = display ?? screens.first(where: { $0.frame.contains(center) })
                ?? screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main ?? screens.first else { return }
        dismissMessage()
        let area = screen.visibleFrame
        let ratio = view.aspectRatio(for: form)
        let height = min(requestedHeight, area.height - 20, area.width / ratio)
        let size = CGSize(width: (height * ratio / 2).rounded() * 2, height: height.rounded())
        let frame = CGRect(x: (point.x - size.width / 2).rounded(), y: point.y.rounded(),
                           width: size.width, height: size.height + 20).parked(on: screen.frame)
        panel.setFrame(frame, display: true)
        view.hiddenBelowScreen = max(0, screen.frame.minY - panel.frame.minY)
        if remember { preferences.set(NSStringFromPoint(anchor), forKey: "anchor") }
        guard !suspended, reveal || panel.isVisible else { return }
        view.display(form, size: size, motion: motion, transform: transform)
        if reveal { panel.orderFrontRegardless() }
    }

    func settle() {
        render(at: anchor, on: panel.screen)
    }

    @objc func resetPosition() {
        beginTouch()
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let area = screen.visibleFrame
        let width = form.height * CGFloat(percent) / 100 * view.aspectRatio(for: form)
        render(at: CGPoint(x: area.maxX - max(130, width / 2 + 16), y: area.minY + 24),
               on: screen, reveal: true)
    }

    @objc func switchForm() {
        interruptWork()
        form = form.other
        preferences.set(form.rawValue, forKey: "form")
        render(at: anchor, on: panel.screen, transform: true, remember: false)
        settings?.sync(percent: percent, motion: motion)
    }

    @objc private func openSettings() {
        interruptWork()
        dismissMessage()
        if automaticMovement { render(at: anchor, on: panel.screen, remember: false) }
        putAwayStar()
        let window = settings ?? SettingsPanel(owner: self)
        settings = window
        window.sync(percent: percent, motion: motion)
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        syncWork()
        window.makeKeyAndOrderFront(nil)
    }

    private func applyWindowOptions() {
        let level: NSWindow.Level = preferences.bool(forKey: "alwaysOnTop") ? .floating : .normal
        panel.level = level
        message.level = level
        view.resetPointer()
        panel.ignoresMouseEvents = preferences.bool(forKey: "clickThrough")
        panel.alphaValue = CGFloat(min(100, max(40, preferences.integer(forKey: "opacity")))) / 100
    }

    @objc func setOpacity(_ sender: NSSlider) {
        let value = Int(sender.doubleValue.rounded())
        preferences.set(value, forKey: "opacity")
        panel.alphaValue = CGFloat(value) / 100
        settings?.updateOpacityLabel(value)
    }

    @objc func setPace(_ sender: NSSegmentedControl) {
        preferences.set(sender.selectedSegment, forKey: "pace")
        view.rotationDelay = SettingsPanel.delay(for: sender.selectedSegment)
        settings?.sync(percent: percent, motion: motion)
    }

    @objc func setMovementMode(_ sender: NSSegmentedControl) {
        selectMovementMode(sender.selectedSegment)
    }

    @objc private func chooseMovementMode(_ sender: NSMenuItem) {
        selectMovementMode(sender.tag)
    }

    private func selectMovementMode(_ value: Int) {
        guard let mode = MovementMode(rawValue: value), mode != movementMode else { return }
        view.rotation.reset()
        preferences.set(mode.rawValue, forKey: "movementMode")
        posesBeforeMoving = 0
        walkNext = true
        if automaticMovement { render(at: anchor, on: panel.screen, remember: false) }
        settings?.sync(percent: percent, motion: motion)
    }

    @objc func setAlwaysOnTop(_ sender: NSSwitch) {
        preferences.set(sender.state == .on, forKey: "alwaysOnTop")
        applyWindowOptions()
    }

    @objc func setEggs(_ sender: NSSwitch) {
        preferences.set(sender.state == .on, forKey: "easterEggs")
        if sender.state == .off { dismissMessage() }
    }

    @objc func setBubbles(_ sender: NSSwitch) {
        preferences.set(sender.state == .on, forKey: "showBubbles")
        if sender.state == .off { message.orderOut(nil) }
        settings?.sync(percent: percent, motion: motion)
    }

    @objc func setClickThrough(_ sender: NSSwitch?) {
        dismissMessage()
        putAwayStar()
        preferences.set(sender?.state == .on, forKey: "clickThrough")
        applyWindowOptions()
        settings?.sync(percent: percent, motion: motion)
    }

    @objc private func restoreInteraction() {
        setClickThrough(nil)
    }

    @objc func resize(_ sender: NSSegmentedControl) {
        guard SettingsPanel.sizes.indices.contains(sender.selectedSegment) else { return }
        percent = SettingsPanel.sizes[sender.selectedSegment]
        preferences.set(percent, forKey: "size")
        refreshMotion()
    }

    @objc private func refreshMotion() {
        interruptWork()
        settings?.sync(percent: percent, motion: motion)
        render(at: anchor, on: panel.screen, remember: false)
    }

    @objc func setMotion(_ sender: NSSwitch) {
        preferences.set(sender.state != .on, forKey: "still")
        refreshMotion()
    }

    @objc func setPhysics(_ sender: NSSwitch) {
        preferences.set(sender.state == .on, forKey: "physicsEnabled")
        if !physicsEnabled { putAwayStar() }
        if !physicsEnabled && glide != nil { settle() }
    }

    @objc private func toggleVisibility() {
        interruptWork()
        dismissMessage()
        if panel.isVisible {
            panel.orderOut(nil)
            if let flight { panel.setFrameOrigin(flight.home) }
            if let walk { panel.setFrame(walk.home, display: false) }
            cancelMovement()
            view.suspend()
        } else {
            render(at: anchor, reveal: true, remember: false)
        }
    }

    func pet(region: Pose.Region) {
        guard !suspended else { return }
        view.rotation.previous = nil
        pendingTap = (view.pose, region)
        perform(#selector(reply), with: nil, afterDelay: NSEvent.doubleClickInterval)
    }

    @objc private func reply() {
        guard let tap = pendingTap else { return }
        pendingTap = nil
        guard tap.pose == view.pose, panel.isVisible else { return }
        if star?.held == true { throwStar(velocity: nil); return }
        putAwayStar()
        if view.pose.sleeping { wake(); return }
        let lines: [String]
        switch tap.region {
        case .horn:
            view.show(.curious, temporary: true)
            lines = ["角上有点痒……", "嘘，龙角能听见风声。"]
        case .head:
            view.show(.heart, temporary: true)
            lines = ["嗯……再摸一下？", "这颗心，送给你。"]
        case .tail:
            view.show(.pout, temporary: true)
            lines = ["尾巴要留着当枕头呢。", "哼，尾巴不许捏！"]
        case .body:
            switch view.pose {
            case .read: lines = ["刚读到最精彩的地方。", "要一起看下一页吗？"]
            case .tea: lines = ["小心烫，慢点喝。", "给你也泡了一杯。"]
            case .stretch: lines = ["一起伸个懒腰吧。", "肩膀也放松一下。"]
            case .sit: lines = ["我在数窗外的云。", "给你也留了个位置。"]
            case .cuddle: lines = ["这颗星星，分你抱一半。", "软乎乎的，像一小片云。"]
            case .laptop: lines = ["你忙你的，我陪你。", "今晚的月亮也在加班。"]
            case .music: lines = ["分你一边耳机。", "这段副歌，我会哼了。"]
            case .kitten: lines = ["听，它在打呼噜。", "嘘，小家伙快睡着了。"]
            case .game: lines = ["这一关，换你试试？", "等等，我先存个档。"]
            case .bouquet: lines = ["这束花，送给你。", "挑了好久，还是这朵最香。"]
            case .camera: lines = ["看这里，三、二、一！", "刚才那个笑，真好看。"]
            case .lantern: lines = ["我给你留一盏灯。", "夜深了，记得歇一歇。"]
            case .cake: lines = ["最甜的那颗草莓留给你。", "糟糕，鼻尖沾上奶油了。"]
            case .starchart: lines = ["再连两颗星，就画好啦。", "这颗星星，想取什么名字？"]
            case .hatch: lines = ["它刚才打了个小喷嚏！", "听，它在敲蛋壳。"]
            case .letter: lines = ["拆开吧，收信人就是你。", "封口的爱心是我盖的。"]
            case .potion: lines = ["咦，怎么变成薄荷色了？", "再加一滴月光就好。"]
            case .butterfly: lines = ["轻一点，它刚停下。", "看，它的翅膀是蓝色的。"]
            case .hover: lines = ["这里的风刚刚好。", "翅膀展开，给你挡挡风。"]
            case .glideLeft: lines = ["左边的云像一只猫。", "借一阵风，去那边看看。"]
            case .glideRight: lines = ["追上那缕风啦！", "那边有光，跟我来。"]
            case .spell: lines = ["闭上眼，许个愿吧。", "看，星光在我手心转。"]
            default:
                view.show(.wave, temporary: true)
                lines = form == .mini ? ["我在呢！", "小小一只，刚好陪你。"] : ["要一起看月亮吗？", "翅膀展开，给你挡挡风。"]
            }
        }
        if tap.region == .horn || tap.region == .head { view.sparkle(heart: tap.region == .head) }
        if let line = (lines.count > 1 ? lines.filter { $0 != lastLine } : lines).randomElement() {
            say(line, seconds: 2.5)
        }
    }

    @objc private func choosePose(_ sender: NSMenuItem) {
        interruptWork()
        view.rotation.previous = nil
        putAwayStar()
        landHere()
        dismissMessage()
        view.pinned = (sender.representedObject as? String).flatMap(Pose.init(rawValue:))
        preferences.set(view.pinned?.rawValue, forKey: "pinnedPose")
        view.rest()
        settings?.sync(percent: percent, motion: motion)
    }

    @objc private func playPose(_ sender: NSMenuItem) {
        interruptWork()
        view.rotation.previous = nil
        guard let key = sender.representedObject as? String, let pose = Pose(rawValue: key) else { return }
        putAwayStar()
        landHere()
        dismissMessage()
        view.show(pose, temporary: !pose.sleeping)
    }

    private func addPoses(_ poses: [Pose], to menu: NSMenu, pin: Bool = false) {
        let action = pin ? #selector(choosePose) : #selector(playPose)
        for pose in poses {
            let option = menu.addItem(withTitle: pose.title, action: action, keyEquivalent: "")
            option.image = view.thumbnail(for: pose)
            option.representedObject = pose.rawValue
            let selected = pin ? view.pinned == pose : view.pose == pose
            option.state = selected ? .on : .off
            option.target = self
        }
    }

    private func addGroups(to menu: NSMenu, pin: Bool) {
        for group in Pose.groups {
            let entry = menu.addItem(withTitle: group.title, action: nil, keyEquivalent: "")
            entry.image = NSImage(systemSymbolName: group.symbol, accessibilityDescription: nil)
            let poses = NSMenu()
            addPoses(group.poses, to: poses, pin: pin)
            entry.submenu = poses
            let selected = pin ? view.pinned : view.pose
            if let selected, group.poses.contains(selected) { entry.state = .on }
        }
    }

    private func poseMenu() -> NSMenu {
        let choices = NSMenu()
        let automatic = choices.addItem(withTitle: "自动轮换", action: #selector(choosePose), keyEquivalent: "")
        automatic.target = self
        automatic.image = NSImage(systemSymbolName: "shuffle", accessibilityDescription: nil)
        automatic.state = view.pinned == nil ? .on : .off
        addPoses([.idle], to: choices, pin: true)
        choices.addItem(.separator())
        addGroups(to: choices, pin: true)
        return choices
    }

    @objc private func wake() {
        dismissMessage()
        view.show(.stretch, temporary: true)
        say("醒啦。梦里也见到你了。", seconds: 2.5)
    }

    @objc func dismissMessage() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(reply), object: nil)
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(dismissMessage), object: nil)
        pendingTap = nil
        message.orderOut(nil)
    }

    private func say(_ text: String, seconds: TimeInterval) {
        guard preferences.bool(forKey: "showBubbles"), let area = panel.screen?.visibleFrame else { return }
        dismissMessage()
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.sizeToFit()
        lastLine = text
        let above = panel.frame.minY + view.visibleTop + 13
        let bottom = above + 34 <= area.maxY ? above : panel.frame.minY - 40
        let frame = CGRect(x: panel.frame.midX - label.frame.width / 2 - 14,
                           y: bottom, width: label.frame.width + 28, height: 34)
        message.setFrame(frame.confined(to: area), display: false)
        let bubble = NSVisualEffectView(frame: CGRect(origin: .zero, size: frame.size))
        bubble.material = .popover
        bubble.state = .active
        bubble.wantsLayer = true
        bubble.layer?.cornerRadius = 17
        bubble.layer?.masksToBounds = true
        label.setFrameOrigin(CGPoint(x: 14, y: (34 - label.frame.height) / 2))
        bubble.addSubview(label)
        message.contentView = bubble
        message.orderFrontRegardless()
        perform(#selector(dismissMessage), with: nil, afterDelay: seconds)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func item(_ title: String, _ action: Selector, symbol: String) {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        func submenu(_ title: String, symbol: String, choices: NSMenu) {
            let entry = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            entry.submenu = choices
        }
        if preferences.bool(forKey: "clickThrough") {
            item("恢复鼠标交互", #selector(restoreInteraction), symbol: "cursorarrow.click")
            menu.addItem(.separator())
        }
        item("切换形态：\(form.other.title)", #selector(switchForm), symbol: "arrow.triangle.2.circlepath")
        if panel.isVisible {
            if view.pose.sleeping {
                item("叫醒白璃", #selector(wake), symbol: "sun.max")
            } else {
                item(star == nil ? "召唤星星" : "收起星星", #selector(toggleStar), symbol: star == nil ? "star.fill" : "star.slash")
                menu.items.last?.toolTip = star == nil ? "启用动画和物理交互后，点击或拖动星星，白璃会去捡回来。" : "结束抛接游戏，回到常驻姿势。"
                submenu("常驻姿势", symbol: "pin", choices: poseMenu())
                let movement = NSMenu()
                for mode in MovementMode.allCases {
                    let choice = movement.addItem(withTitle: mode.title, action: #selector(chooseMovementMode(_:)),
                                                  keyEquivalent: "")
                    choice.tag = mode.rawValue
                    choice.target = self
                    choice.state = mode == movementMode ? .on : .off
                    choice.image = NSImage(systemSymbolName: ["pause", "arrow.left.arrow.right", "pawprint"][mode.rawValue],
                                           accessibilityDescription: nil)
                }
                submenu("自动移动", symbol: "pawprint", choices: movement)
                menu.items.last?.toolTip = motion && view.pinned == nil ? "当前选择「\(movementMode.title)」。" :
                    "启用动画并切回「常驻姿势」里的「自动轮换」后生效。"
                if form == .full && !moving {
                    item("步行漫游", #selector(startWalk), symbol: "figure.walk")
                    menu.items.last?.toolTip = motion ? "沿桌面走一圈，单击可在途中停下。" : "启用动画后可以步行。"
                }
                item(moving ? "在此停下" : "飞行漫游", #selector(toggleFlight),
                     symbol: moving ? "stop.circle" : "paperplane")
                menu.items.last?.toolTip = !motion ? "动画已暂停，飞行暂不可用。" :
                    moving ? "停下并记住当前位置。" : "飞一圈后回到原位，单击可就地停下。"
                menu.addItem(.separator())
                menu.addSection("动作点播")
                addGroups(to: menu, pin: false)
                let sleep = NSMenu()
                addPoses(Pose.sleepPoses, to: sleep)
                submenu("休息睡眠", symbol: "moon.zzz", choices: sleep)
            }
        }
        menu.addItem(.separator())
        item("桌宠设置…", #selector(openSettings), symbol: "gearshape")
        item(panel.isVisible ? "隐藏白璃" : "显示白璃", #selector(toggleVisibility), symbol: panel.isVisible ? "eye.slash" : "eye")
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "退出白璃桌宠", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        quit.target = NSApp
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleStar) {
            return star != nil || (motion && physicsEnabled && !preferences.bool(forKey: "clickThrough"))
        }
        if menuItem.action == #selector(chooseMovementMode(_:)) { return motion }
        if menuItem.action == #selector(startWalk) {
            guard form == .full, motion, !moving, let area = panel.screen?.visibleFrame else { return false }
            return WalkPath(frame: panel.frame, area: area) != nil
        }
        guard menuItem.action == #selector(toggleFlight), !moving else { return true }
        guard motion, let area = panel.screen?.visibleFrame else { return false }
        return FlightPath(frame: panel.frame, area: area) != nil
    }
}

// MARK: - 桌面星星与彩蛋
extension PetController {
    fileprivate func chat(_ moment: CompanionLines.Moment) {
        guard preferences.bool(forKey: "showBubbles"), preferences.bool(forKey: "easterEggs"),
              panel.isVisible, !suspended, !message.isVisible || moment != .pause else { return }
        let hour = Calendar.current.component(.hour, from: Date())
        if let text = dialogue.pick(moment, hour: hour, now: CACurrentMediaTime(), luck: .random(in: 0..<12)) {
            say(text, seconds: 3.2)
        }
    }

    fileprivate func beginTouch() {
        dialogue.touch()
    }

    @objc func toggleStar() {
        if star != nil { putAwayStar(); return }
        guard motion, physicsEnabled, panel.isVisible, !preferences.bool(forKey: "clickThrough"),
              !view.pose.sleeping, let area = panel.screen?.visibleFrame else { return }
        interruptWork()
        landHere()
        dismissMessage()
        dialogue.touch()
        let toy = StarToy(owner: self, width: panel.frame.width)
        let window = PetPanel()
        window.level = panel.level
        window.setFrame(toy.bounds, display: false)
        window.contentView = toy
        star = toy
        toyWindow = window
        let direction: CGFloat = panel.frame.midX < area.midX ? 1 : -1
        moveStar(to: CGPoint(x: panel.frame.midX + direction * (panel.frame.width / 2 + toy.radius + 18), y: panel.frame.midY))
        window.orderFrontRegardless()
        view.show(.curious)
        say("点一下星星，或者甩给我！", seconds: 3)
    }

    func putAwayStar() {
        guard let star else { return }
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(dozeWithStar), object: nil)
        if star.playing {
            movementTimer?.invalidate()
            movementTimer = nil
        }
        star.owner = nil
        toyWindow?.orderOut(nil)
        toyWindow = nil
        self.star = nil
        dismissMessage()
        view.rest()
    }

    func moveStar(to center: CGPoint) {
        guard let star, let area = panel.screen?.visibleFrame else { return }
        var sample = StarSample(center: center, angle: star.sample.angle)
        sample.confine(to: area, radius: star.radius)
        star.display(sample, in: area)
    }

    // 以两张抱星立绘中抱枕的中心和倾角为交接点，抛出和接住都沿用同一位置。
    private var cushion: StarSample {
        StarSample(center: panel.convertPoint(toScreen: view.cushionCenter), angle: form == .mini ? 0.31 : 0.24)
    }

    func catchStar() {
        guard star?.playing == true else { return }
        movementTimer?.invalidate()
        movementTimer = nil
        if view.pose.airborne { view.show(.curious) }
    }

    func throwStar(velocity: CGPoint?) {
        guard let star, let window = toyWindow, !star.playing, motion, physicsEnabled,
              let area = panel.screen?.visibleFrame else { return }
        dismissMessage()
        dialogue.touch()
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(dozeWithStar), object: nil)
        let fromArms = star.held
        let start = fromArms ? cushion : star.sample
        let direction: CGFloat = start.center.x < area.midX ? 1 : -1
        let speed = velocity ?? CGPoint(x: direction * .random(in: 490...820), y: .random(in: 500...710))
        let toss = StarToss(start: start, velocity: speed, area: area, radius: star.radius)
        let chase = StarChase(frame: panel.frame, toss: toss, area: area, fromArms: fromArms)
        star.phase = .thrown(toss, chase)
        window.ignoresMouseEvents = fromArms
        star.display(toss.sample(at: 0), in: area, opacity: fromArms ? 0 : 1)
        if fromArms { window.orderFrontRegardless() }
        if view.pose != .curious { view.show(.curious) }
        startClock()
    }

    func advanceStar(to time: Double) {
        guard let star, case .thrown(let toss, let chase) = star.phase,
              let window = toyWindow, let area = panel.screen?.visibleFrame else { return }
        let elapsed = time - chase.release
        if elapsed < chase.arrival {
            // 先从怀里的抱枕交接到玩具，原立绘淡出后再起飞。
            let opacity = chase.release == 0 ? 1 : min(1, max(0, (elapsed + 0.08) / 0.14))
            window.ignoresMouseEvents = elapsed < 0
            star.display(toss.sample(at: elapsed), in: area, opacity: opacity)
            guard elapsed >= chase.delay else { return }
            if view.pose != chase.heading {
                view.show(chase.heading)
                view.sparkle(heart: false, trail: true)
            }
            movePanel(to: chase.point(at: elapsed))
            return
        }

        if view.pose != .cuddle {
            movePanel(to: chase.end)
            window.ignoresMouseEvents = true
            view.hiddenBelowScreen = 0
            view.show(.cuddle)
        }
        let t = (elapsed - chase.arrival) / StarChase.pickup
        if t < 1 {
            let origin = toss.end, target = cushion
            let travel = min(1, t / 0.65)
            let f = travel * travel * (3 - 2*travel)
            let delta = (target.angle - origin.angle).remainder(dividingBy: 2 * .pi)
            let center = CGPoint(x: origin.center.x + (target.center.x - origin.center.x) * f,
                                 y: origin.center.y + (target.center.y - origin.center.y) * f + 12 * sin(.pi*f))
            var sample = StarSample(center: center, angle: origin.angle + delta * f)
            sample.confine(to: area, radius: star.radius)
            star.display(sample, in: area, opacity: min(1, (1-t) / 0.42))
            return
        }
        movementTimer?.invalidate()
        movementTimer = nil
        star.phase = .held
        window.orderOut(nil)
        view.sparkle(heart: false)
        chat(.star)
        perform(#selector(dozeWithStar), with: nil, afterDelay: 25)
    }

    @objc func dozeWithStar() {
        guard let star, case .held = star.phase else { return }
        star.phase = .dozing
        view.effect(.dreaming)
    }
}

private extension NSMenu {
    func addSection(_ title: String) {
        if #available(macOS 14.0, *) {
            addItem(.sectionHeader(title: title))
        } else {
            addItem(withTitle: title, action: nil, keyEquivalent: "").isEnabled = false
        }
    }
}
