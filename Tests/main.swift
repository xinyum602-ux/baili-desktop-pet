import AppKit
import AVFoundation
import Network

// 由 test.sh 在独立的 macOS 应用副本中运行。
let domain = "local.baili.desktop-pet.tests"
precondition(Bundle.main.bundleIdentifier == domain)
let app = NSApplication.shared
let defaults = UserDefaults.standard
defaults.removePersistentDomain(forName: domain)
defer { defaults.removePersistentDomain(forName: domain) }
defaults.set("mini", forKey: "form")
defaults.set("sit", forKey: "pinnedPose")
defaults.set("{200, 200}", forKey: "anchor")
defaults.set(true, forKey: "still")
defaults.set(false, forKey: "showBubbles")
defaults.set(77, forKey: "opacity")
defaults.set(true, forKey: "clickThrough")
precondition(MovementMode.saved(in: defaults) == .roam)
defaults.set(true, forKey: "autoFlight")
precondition(MovementMode.saved(in: defaults) == .roundTrip)
defaults.set(false, forKey: "autoFlight")
precondition(MovementMode.saved(in: defaults) == .off)

let resources = Bundle.main.resourceURL!
// 校验解包后真正交付给用户的模板，同时约束处理器层级、命令和占位符。
@MainActor func checkExample(_ name: String, group: String, commands: [String: String]) throws {
    let data = try Data(contentsOf: resources.appendingPathComponent("Tools/\(name).example.json"))
    let text = String(decoding: data, as: UTF8.self)
    for path in ["GPTworkspcaes", "/Users/", "$HOME/Documents/"] { precondition(!text.contains(path)) }
    let json = try JSONSerialization.jsonObject(with: data) as! [String: [String: [[String: Any]]]]
    let events = json[group]!
    precondition(Set(events.keys) == Set(commands.keys))
    for (event, command) in commands {
        let entries = events[event]!
        precondition(entries.count == 1)
        let tool = event == "PreToolUse" || event == "PostToolUse"
        if tool { precondition(entries[0]["matcher"] as? String == ".*") }
        let handlers = name == "codex" || tool ? (entries[0]["hooks"] as! [[String: Any]]) : entries
        precondition(handlers.count == 1 && handlers[0]["hooks"] == nil)
        precondition(handlers[0]["type"] as? String == "command" && handlers[0]["timeout"] as? Int == 2)
        precondition(handlers[0]["command"] as? String == "/bin/bash \"/ABSOLUTE/PATH/TO/notify.sh\" " + command)
    }
}
try checkExample("antigravity", group: "baili", commands: [
    "PreInvocation": "working --antigravity", "Stop": "finish --antigravity",
    "PreToolUse": "pre --antigravity", "PostToolUse": "post --antigravity"
])
try checkExample("codex", group: "hooks", commands: [
    "UserPromptSubmit": "thinking", "PermissionRequest": "waiting", "Stop": "finish",
    "PreToolUse": "pre", "PostToolUse": "post"
])
print("打包后的 Codex、Antigravity 事件结构和脚本路径通过")
let rotation = Set(Pose.allCases).subtracting([.idle, .blink, .lift, .sleep, .nap])
precondition(Set(Pose.automatic) == rotation && Pose.automatic.count == rotation.count)
let encounters: [Pose] = [.cake, .starchart, .hatch, .letter, .potion, .butterfly]
precondition(Pose.groups.first { $0.title == "星月奇遇" }?.poses == encounters)
precondition(Pose.automatic.allSatisfy { $0.duration > 0 && !$0.sleeping })
for form in Form.allCases {
    for pose in Pose.allCases {
        let name = form.rawValue + "-" + pose.rawValue
        let image = try readImage(name, in: resources)
        precondition(image.width > 0 && image.height > 0 && image.alphaInfo != .none, name)
        if pose.airborne {
            let closed = try readImage(name + "-closed", in: resources)
            precondition(closed.width == image.width && closed.height == image.height &&
                         closed.alphaInfo != .none, name)
        }
        if pose.sleeping || Pose.selectable.contains(pose) {
            let icon = try readImage(name, in: resources.appendingPathComponent("Thumbnails"))
            precondition(icon.width == 48 && icon.height == 48, name)
        }
    }
}
print("两套立绘和菜单缩略图读取通过")

let movie = resources.appendingPathComponent("full-walk.mov")
precondition(FileManager.default.isReadableFile(atPath: movie.path))
precondition(!FileManager.default.fileExists(atPath: resources.appendingPathComponent("Walk").path))

// 包含负坐标副屏、屏幕顶角及只够水平移动的窄窗口。
let area = CGRect(x: -1440, y: -300, width: 1440, height: 880)
let narrow = CGRect(x: 0, y: 0, width: 420, height: 880)
precondition(WalkPath(frame: CGRect(x: 102, y: 0, width: 216, height: 415), area: narrow) == nil)
for percent in SettingsPanel.sizes {
    let scale = CGFloat(percent) / 100
    for x in [area.minX, area.midX, area.maxX - 216 * scale] {
        let home = CGRect(x: x, y: area.minY - 210, width: 216 * scale, height: 395 * scale + 20)
        let path = WalkPath(frame: home, area: area)!
        let origin = path.approachOrigin(at: 0)
        precondition(origin.y == home.minY && origin.x + path.start.width / 2 == home.midX)
        precondition(path.approachOrigin(at: path.approach) == path.start.origin)
        precondition(path.origin(at: 0, returning: false) == path.origin(at: path.leg, returning: true))
        precondition(path.origin(at: path.leg, returning: false) == path.origin(at: 0, returning: true))
        precondition(path.leg <= WalkPath.movieDuration)
        let ramp = WalkPath.fadeDuration
        var last = path.start.origin
        for tick in 0...600 {
            let t = path.leg * Double(tick) / 600
            let out = path.origin(at: t, returning: false)
            let back = path.origin(at: t, returning: true)
            let travel = (out.x - last.x) / path.speed
            precondition(travel >= -1e-6 && travel <= path.leg / 600 + 1e-6)
            if tick == 1 || tick == 600 { precondition(travel < path.leg / 6000) }
            if t >= ramp && t <= path.leg - ramp {
                precondition(abs(out.x - path.start.minX - (t - ramp / 2) * path.speed) < 0.001)
            }
            precondition(abs(path.origin(at: path.leg - t, returning: true).x - out.x) < 0.001)
            last = out
            for point in [out, back] {
                precondition(area.insetBy(dx: -0.01, dy: 0).contains(CGRect(origin: point, size: path.start.size)))
            }
        }
    }
}
print("单文件 MOV、连续位移、四档缩放、往返和屏幕边界通过")
precondition(FlightPath(frame: area, area: area) == nil)
for size in [CGSize(width: 124, height: 230), CGSize(width: 324, height: 613),
             CGSize(width: 200, height: 880)] {
    for x in [area.minX, area.midX, area.maxX - size.width] {
        for y in [area.minY, area.maxY - size.height] {
            let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
            let path = FlightPath(frame: frame, area: area, reach: 0.88, pause: 1.6)!
            precondition(path.sample(at: 0).origin == frame.origin)
            precondition(path.sample(at: path.duration).origin == frame.origin)
            var last = frame.origin
            var stages = [Pose]()
            for i in 0...1000 {
                let step = path.sample(at: path.duration * Double(i) / 1000)
                precondition(area.contains(CGRect(origin: step.origin, size: size)))
                precondition(hypot(last.x - step.origin.x, last.y - step.origin.y) < 5)
                last = step.origin
                if stages.last != step.pose { stages.append(step.pose) }
            }
            let left = x == area.minX ? Pose.glideRight : .glideLeft
            let back = left == .glideLeft ? Pose.glideRight : .glideLeft
            precondition(stages == [.hover, left, .hover, back, .hover])
        }
    }
}
for form in Form.allCases {
    precondition(Pose.glideLeft.region(x: 0.84, y: 0.36, form: form) == .tail)
    precondition(Pose.glideRight.region(x: 0.16, y: 0.36, form: form) == .tail)
    precondition(Pose.hover.region(x: 0.15, y: 0.22, form: form) == .tail)
    precondition(Pose.glideLeft.region(x: 0.91, y: 0.93, form: form) == .body)
    precondition(Pose.glideRight.region(x: 0.62, y: 0.85, form: form) == .head)
}
print("飞行轨迹边界、连续性、方向及点击区域通过")

let tolerance = area.insetBy(dx: -0.01, dy: -0.01)
for percent in SettingsPanel.sizes {
    let scale = CGFloat(percent) / 100
    let size = CGSize(width: 216 * scale, height: (395 * scale).rounded() + 20)
    for x in [area.minX - size.width / 2, area.midX, area.maxX - size.width] {
        for y in [area.minY - 110, area.midY - size.height / 2, area.maxY - size.height] {
            let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
            for _ in 0..<20 {
                let flight = FlightPath(frame: frame, area: area, roaming: true)!
                precondition(flight.sample(at: 0).origin == frame.origin)
                precondition(flight.sample(at: flight.duration).origin == flight.destination)
                precondition(flight.destination != frame.origin)
                let heading = flight.destination.x < frame.minX ? Pose.glideLeft : .glideRight
                precondition(flight.sample(at: flight.rise + flight.leg / 2).pose == heading)
                let walk = WalkPath(frame: frame, area: area, roaming: true)!
                precondition(walk.duration == walk.approach + walk.leg && walk.leg <= WalkPath.movieDuration)
                precondition(tolerance.contains(walk.destination) && walk.destination != frame)
                let end = walk.origin(at: walk.leg, returning: false)
                precondition(abs(walk.destination.midX - end.x - walk.start.width / 2) <= 0.5)
                for i in 0...60 {
                    let progress = Double(i) / 60
                    let t = flight.rise + (flight.duration - flight.rise) * progress
                    precondition(tolerance.contains(CGRect(origin: flight.sample(at: t).origin, size: size)))
                    let point = walk.origin(at: walk.leg * progress, returning: false)
                    precondition(tolerance.contains(CGRect(origin: point, size: walk.start.size)))
                }
            }
        }
    }
}
print("自由步行和飞行在四档大小、负坐标和边角停靠下的路线及落点通过")

// 桌面停靠可以越过可用区边界，升空后航线仍在可用区内。
let desktop = CGRect(x: -1470, y: -200, width: 1470, height: 956)
let workArea = CGRect(x: -1470, y: -111, width: 1470, height: 834)
for x in [desktop.minX - 800, desktop.minX + 12, desktop.midX, desktop.maxX + 40] {
    for y in [desktop.minY - 500, desktop.minY - 27, desktop.minY, desktop.maxY + 500] {
        let parked = CGRect(x: x, y: y, width: 124, height: 230).parked(on: desktop)
        let visible = parked.intersection(desktop)
        precondition(visible.width >= 62 && visible.height >= 115)
        let path = FlightPath(frame: parked, area: workArea)!
        precondition(path.sample(at: 0).origin == parked.origin)
        precondition(path.sample(at: path.duration).origin == parked.origin)
        for step in 0...100 {
            let t = path.duration * Double(step) / 100
            let current = CGRect(origin: path.sample(at: t).origin, size: parked.size)
            precondition(desktop.intersects(current))
            if t >= path.rise && t <= path.duration - path.rise { precondition(workArea.contains(current)) }
        }
    }
}
let miniWait = [25.0...50.0, 12.5...25.0, 6.25...12.5]
let fullWait = [40.0...75.0, 20.0...37.5, 10.0...18.75]
for index in 0...2 {
    let multiplier = SettingsPanel.delay(for: index)
    precondition(Form.mini.rotationWait(multiplier: multiplier) == miniWait[index])
    precondition(Form.full.rotationWait(multiplier: multiplier) == fullWait[index])
}
precondition(SettingsPanel.waitLabel(for: 2).contains("6.25～12.5"))
precondition(SettingsPanel.waitLabel(for: 2).contains("10～18.75"))
print("跨边缘起降和两种形态的三档轮换时间通过")

// 纯输入测试使用固定的时钟和抽样值，不依赖桌面当前时间。
var petting = Stroke()
for i in 0..<8 { precondition(!petting.add(x: Double(i) / 12, time: Double(i) / 20)) }
precondition(petting.add(x: 0.10, time: 0.5))
for i in 0..<6 { precondition(!petting.add(x: i.isMultiple(of: 2) ? 0.1 : 0.65, time: 1 + Double(i) / 20)) }
precondition(!petting.add(x: 0.1, time: 3))
precondition(!petting.add(x: 0.7, time: 3.2))
petting.cancel()
precondition(!petting.add(x: 0.1, time: 3.4))
for i in 0..<8 { precondition(!petting.add(x: i.isMultiple(of: 2) ? 0 : 0.03, time: 4 + Double(i) / 20)) }
precondition(!petting.add(x: 0.8, time: 6))
precondition(!petting.add(x: 0.1, time: 6.2))
precondition(petting.add(x: 0.7, time: 6.4))

func swipe(_ delta: CGFloat, step: Double = 0.02, pause: Double = 0) -> CGPoint {
    var drag = DragHistory()
    for i in 0...4 { drag.add(CGPoint(x: CGFloat(i) * delta, y: 10), at: step * Double(i)) }
    return drag.velocity(at: step * 4 + pause)
}
precondition(swipe(20).x > 900 && swipe(-20).x < -900 && swipe(3).x < 200)
precondition(swipe(20, pause: 0.08) == .zero && swipe(20, step: 0.002) == .zero)
let measured = CGRect(x: -820, y: 0, width: 124, height: 230)
precondition(GlidePath(frame: measured, area: area, velocity: swipe(3)) == nil)
precondition(GlidePath(frame: measured, area: measured, velocity: swipe(20)) == nil)
for x in [area.minX, area.maxX - measured.width] {
    for y in [area.minY, area.maxY - measured.height] {
        let home = CGRect(origin: CGPoint(x: x, y: y), size: measured.size)
        let dx: CGFloat = x == area.minX ? 1450 : -1450
        let dy: CGFloat = y == area.minY ? 610 : -610
        precondition(GlidePath(frame: home, area: area, velocity: CGPoint(x: -dx, y: -dy)) == nil)
        let path = GlidePath(frame: home, area: area, velocity: CGPoint(x: dx, y: dy))!
        var last = home.origin
        for i in 0...300 {
            let current = path.sample(at: path.duration * Double(i) / 300)
            precondition(tolerance.contains(CGRect(origin: current.origin, size: home.size)))
            precondition(hypot(last.x - current.origin.x, last.y - current.origin.y) < 8)
            last = current.origin
        }
        precondition(last == path.destination && path.sample(at: path.duration).pose == .hover)
    }
}
print("轻抚往返、单向和微抖拒绝、冷却、快甩急停、负坐标四角滑翔通过")

for h in 0..<24 {
    let expected: Pose = switch h {
    case 6..<9: .tea
    case 9..<12: .laptop
    case 12..<17: .music
    case 17..<20: .camera
    case 20..<23: .starchart
    default: .lantern
    }
    precondition(DayPlan.preferred(at: h).contains(expected))
}
var morning = Rotation(), night = Rotation(), arrived = Rotation()
arrived.previous = .hover
precondition(morning.draw(hour: 7, roaming: false, fraction: 0.05) == .cuddle)
precondition(night.draw(hour: 23, roaming: false, fraction: 0.05) == .sit)
precondition(arrived.draw(hour: 7, roaming: false, fraction: 0.05) == .sit)
precondition(DayPlan.next(after: .tea) == .read && DayPlan.next(after: .laptop) == .stretch &&
             DayPlan.next(after: .cake) == .tea && DayPlan.next(after: .starchart) == .spell &&
             DayPlan.next(after: .lantern) == .read)
for _ in Form.allCases {
    var bag = Rotation()
    var previous: Pose?
    for roaming in [false, true, false] {
        bag.reset()
        let all = Set(Pose.automatic.filter { !roaming || !$0.airborne })
        precondition(all.count == (roaming ? 23 : 26))
        for round in 0..<2 {
            var seen = Set<Pose>()
            for i in 0..<all.count {
                let next = bag.draw(hour: (i + 23) % 24, roaming: roaming,
                                    fraction: round == 0 ? 0 : 0.9999)
                precondition(next != previous && seen.insert(next).inserted)
                previous = next
            }
            precondition(seen == all)
        }
    }
}
print("六个时段、上下文权重、跨午夜、完整 26/23 项轮换与跨轮去重通过")

func request(_ body: String, key: String = "test", path: String = "/notify", type: String = "application/json") -> Data {
    Data("POST \(path) HTTP/1.1\r\nAuthorization: Bearer \(key)\r\nContent-Type: \(type)\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)".utf8)
}
for type in ["application/json; charset=utf-8", "application/json ; charset=utf-8", "Application/JSON\t; charset=UTF-8"] {
    precondition(WorkRequest.parse(request(#"{"status":"working"}"#, type: type), token: "test") == .event(.working))
}
for type in ["text/plain", ";application/json", "application/jsonp"] {
    precondition(WorkRequest.parse(request(#"{"status":"working"}"#, type: type), token: "test") == .reject(400))
}
for event in WorkStatus.allCases {
    let message = request("{\"status\":\"\(event.rawValue)\"}")
    precondition(WorkRequest.parse(message, token: "test") == .event(event))
    precondition(WorkRequest.parse(message.dropLast(), token: "test") == .incomplete)
}
precondition(WorkRequest.parse(request("{}", key: "bad"), token: "test") == .reject(401))
precondition(WorkRequest.parse(request("{}", path: "/state"), token: "test") == .reject(404))
precondition(WorkRequest.parse(request(String(repeating: "a", count: 129)), token: "test") == .reject(413))
for invalid in [#"{"status":"other"}"#, #"{"status":"working","note":"x"}"#, #"{"status":"error","status":"success"}"#] {
    precondition(WorkRequest.parse(request(invalid), token: "test") == .reject(400))
}
print("联动白名单、鉴权、分包、超限与非法字段拒绝通过")

// 抛接和分时对话。
for box in [CGRect(x: 0, y: 30, width: 1440, height: 830),
            CGRect(x: -1470, y: -360, width: 1470, height: 970)] {
    for radius in [25.0, 32, 46, 64] {
        let start = StarSample(center: CGPoint(x: box.midX, y: box.midY))
        for speed in [CGPoint(x: 1200, y: 880), CGPoint(x: -3000, y: -2100), CGPoint.zero] {
            let toss = StarToss(start: start, velocity: speed, area: box, radius: radius)
            precondition(toss.duration > 0 && toss.duration < 5)
            precondition(toss.sample(at: -1).center == start.center && toss.sample(at: 6).center == toss.end.center)
            precondition(toss.end.squeeze == 0 && abs(toss.end.angle.remainder(dividingBy: 2 * .pi/5)) < 0.0001)
            precondition(abs(toss.end.center.y - toss.end.reach(.pi, radius: radius) - box.minY) < 0.001)
            var compressed = false, bounced = false
            for tick in 0...Int(toss.duration * 180) {
                let sample = toss.sample(at: Double(tick)/180)
                let p = sample.center
                let gap = p.y - sample.reach(.pi, radius: radius) - box.minY
                precondition(gap >= -0.001 && p.y + sample.reach(0, radius: radius) <= box.maxY + 0.001)
                precondition(p.x - sample.reach(.pi/2, radius: radius) >= box.minX - 0.001)
                precondition(p.x + sample.reach(-.pi/2, radius: radius) <= box.maxX + 0.001)
                if gap < 0.01 && sample.squeeze > 0.08 { compressed = true }
                if compressed && gap > 4 { bounced = true }
                precondition(abs(sample.squeeze) <= 0.201)
                if speed == .zero { precondition(sample.angle == 0 && p.x == start.center.x) }
            }
            precondition(compressed && bounced)
            let chase = StarChase(frame: CGRect(x: box.midX, y: box.midY, width: 132, height: 230),
                                  toss: toss, area: box)
            precondition(chase.point(at: 0) == chase.start && chase.delay < toss.duration)
            precondition(chase.arrival >= toss.duration && abs(chase.point(at: chase.arrival).y - box.minY) < 0.01)
        }
        let soft = StarToss(start: StarSample(center: CGPoint(x: box.midX, y: box.minY+radius)),
                            velocity: .zero, area: box, radius: radius)
        precondition(soft.duration < 0.6)
        let right = StarToss(start: start, velocity: CGPoint(x: 550, y: 140), area: box, radius: radius)
        let left = StarToss(start: start, velocity: CGPoint(x: -550, y: 140), area: box, radius: radius)
        precondition(left.sample(at: 0.2).angle > 0 && right.sample(at: 0.2).angle < 0)
        precondition(right.sample(at: 0.003).center.x > start.center.x)
    }
}
var flick = DragHistory()
flick.add(.zero, at: 1)
flick.add(CGPoint(x: -25, y: 7), at: 1.025)
precondition(flick.velocity(at: 1.03) == .zero && flick.velocity(at: 1.03, allowShortFlick: true).x < -990)
precondition(flick.velocity(at: 1.2, allowShortFlick: true) == .zero)
var lines = CompanionLines()
var times = Set<String>()
lines.touch(at: 0)
for (i, hour) in [6, 9, 12, 14, 18, 23].enumerated() {
    let now = Double(i) * 200
    times.insert(lines.pick(.pause, hour: hour, now: now, luck: 4)!)
    precondition(lines.pick(.pause, hour: hour, now: now+2, luck: 0) == nil)
}
precondition(times.count == 6 && lines.pick(.pause, hour: 23, now: 1300, luck: 7) != nil)
precondition(lines.pick(.pause, hour: 23, now: 1500, luck: 7) == nil)
precondition(lines.pick(.star, hour: 23, now: 1520, luck: 1) != nil)
precondition(lines.pick(.star, hour: 23, now: 1523, luck: 1) == nil)
precondition(lines.pick(.star, hour: 23, now: 1526, luck: 1)?.contains("三") == true)
print("星星四档半径、旋转、受压、回弹、落稳、边界与追逐，六时段冷却、三连抛接通过")

let controller = PetController()
controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
let panel = app.windows.first { $0.contentView is PetView }!
precondition(panel.ignoresMouseEvents && abs(panel.alphaValue - 0.77) < 0.01)
precondition(defaults.string(forKey: "anchor") == "{200, 200}" && panel.frame.midX == 200 && panel.frame.minY == 200)
controller.setClickThrough(nil)
panel.alphaValue = 0
let view = panel.contentView as! PetView
let menu = controller.controls
precondition(view.pose == .sit && view.pinned == .sit)
precondition(controller.workServer == nil && !defaults.bool(forKey: "workEnabled"))

@MainActor func choose(_ item: NSMenuItem) {
    precondition(item.image != nil && item.action != nil, item.title)
    let handled = app.sendAction(item.action!, to: item.target, from: item)
    precondition(handled, item.title)
}

@MainActor func checkFrame() {
    let frame = view.spriteFrame
    precondition(!frame.isEmpty && view.bounds.insetBy(dx: -0.01, dy: -0.01).contains(frame))
}

controller.menuNeedsUpdate(menu)
precondition(!controller.validateMenuItem(menu.item(withTitle: "飞行漫游")!))
precondition(!defaults.bool(forKey: "autoFlight"))
let initialPins = menu.item(withTitle: "常驻姿势")!.submenu!
precondition(initialPins.item(withTitle: "日常陪伴")!.state == .on)
precondition(initialPins.item(withTitle: "日常陪伴")!.submenu!.item(withTitle: Pose.sit.title)!.state == .on)
let through = NSSwitch()
through.state = .on
controller.setClickThrough(through)
precondition(panel.ignoresMouseEvents)
controller.menuNeedsUpdate(menu)
choose(menu.item(withTitle: "恢复鼠标交互")!)
precondition(!panel.ignoresMouseEvents)
panel.alphaValue = 0
precondition(SettingsPanel.delay(for: -1) == 1)
precondition(SettingsPanel.delay(for: 0) > SettingsPanel.delay(for: 2))
let settings = SettingsPanel(owner: controller)
settings.sync(percent: 100, motion: true)
precondition(settings.eggSwitch.state == .on && !settings.eggSwitch.isEnabled)
let physics = settings.physicsSwitch
precondition(physics.isEnabled && physics.state == .on)
@MainActor func setPhysics(_ enabled: Bool) {
    physics.state = enabled ? .on : .off
    precondition(physics.sendAction(physics.action, to: physics.target))
    precondition(defaults.bool(forKey: "physicsEnabled") == enabled)
}
let content = settings.contentView!
content.layoutSubtreeIfNeeded()
@MainActor func checkLayout(_ element: NSView) {
    let rect = element.convert(element.bounds, to: content)
    precondition(content.bounds.insetBy(dx: -1, dy: -1).contains(rect))
    if let field = element as? NSTextField {
        precondition(field.frame.width + 1 >= field.intrinsicContentSize.width, field.stringValue)
    }
    for child in element.subviews { checkLayout(child) }
}
checkLayout(content)
for note in ["正在启动本机联动…", "启动失败，请检查端口 17341 和配对文件。", "仅监听本机 127.0.0.1 端口 17341。",
             "已递信，关闭设置后可接收任务状态。", "本机联动暂时不可用，等待恢复…",
             "请在白璃可见、清醒且动画开启时预览。",
             "请在白璃清醒、未固定且空闲时测试。", "无法启动，请检查本机配对文件的读写权限。"] {
    settings.showWork(enabled: true, available: true, note: note)
    content.layoutSubtreeIfNeeded()
    checkLayout(content)
}
defaults.removeObject(forKey: "pinnedPose")
for pace in 0...2 {
    defaults.set(pace, forKey: "pace")
    defaults.set(pace, forKey: "movementMode")
    settings.sync(percent: 100, motion: true)
    content.layoutSubtreeIfNeeded()
    checkLayout(content)
}
defaults.removeObject(forKey: "movementMode")
defaults.set("sit", forKey: "pinnedPose")
defaults.set(1, forKey: "pace")
print("常驻标记、鼠标穿透恢复和设置布局通过")

let screen = panel.screen!.frame
let homeFrame = panel.frame
let corner = CGPoint(x: screen.minX + 74 - panel.frame.width / 2,
                     y: screen.minY + 88 - panel.frame.height / 2)
for position in [corner, CGPoint(x: screen.minX, y: screen.minY),
                 CGPoint(x: screen.maxX - panel.frame.width, y: screen.maxY - panel.frame.height)] {
    panel.setFrameOrigin(position)
    controller.settle()
    precondition(panel.frame.origin == position, "停靠后位置变化 \(panel.frame) / \(position)")
    precondition(NSPointFromString(defaults.string(forKey: "anchor")!) ==
                 CGPoint(x: panel.frame.midX, y: panel.frame.minY))
}
panel.setFrameOrigin(CGPoint(x: screen.minX - panel.frame.width / 2,
                             y: screen.minY - panel.frame.height / 2))
controller.settle()
view.show(.nap)
let sleeping = view.spriteFrame.offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
precondition(sleeping.intersection(screen).height >= sleeping.height / 2 - 1)
panel.setFrameOrigin(homeFrame.origin)
view.rest()
controller.settle()
print("实机底边、菜单栏边缘、左下角及趴睡可见范围通过")

for form in Form.allCases {
    for group in Pose.groups {
        controller.menuNeedsUpdate(menu)
        let play = menu.item(withTitle: group.title)!.submenu!
        let pins = menu.item(withTitle: "常驻姿势")!.submenu!
        let fixed = pins.item(withTitle: group.title)!.submenu!
        precondition(play.items.map(\.title) == group.poses.map(\.title))
        precondition(fixed.items.map(\.title) == play.items.map(\.title))
        for (index, pose) in group.poses.enumerated() {
            choose(fixed.items[index])
            precondition(view.pose == pose && view.pinned == pose)
            precondition(defaults.string(forKey: "pinnedPose") == pose.rawValue)
            checkFrame()
            choose(pins.item(withTitle: "自动轮换")!)
            choose(play.items[index])
            controller.switchForm()
            precondition(view.pose == pose && view.pinned == nil)
            checkFrame()
            controller.switchForm()
            precondition(view.pose == pose)
            view.rest()
            precondition(view.pose == .idle)
        }
    }
    precondition(defaults.string(forKey: "form") == form.rawValue)
    for sleep in Pose.sleepPoses {
        controller.menuNeedsUpdate(menu)
        choose(menu.item(withTitle: "休息睡眠")!.submenu!.item(withTitle: sleep.title)!)
        controller.switchForm()
        controller.menuNeedsUpdate(menu)
        precondition(view.pose == sleep && menu.item(withTitle: "常驻姿势") == nil)
        choose(menu.item(withTitle: "叫醒白璃")!)
        precondition(view.pose == .stretch)
        view.rest()
        controller.switchForm()
    }
    controller.switchForm()
}
print("常驻、点播、变身、睡眠及唤醒通过")

let zoom = NSSegmentedControl(labels: SettingsPanel.sizes.map(String.init), trackingMode: .selectOne,
                              target: nil, action: nil)
view.show(.music, temporary: true)
for index in SettingsPanel.sizes.indices {
    zoom.selectedSegment = index
    controller.resize(zoom)
    precondition(view.pose == .music)
    checkFrame()
}
@MainActor func hitPoint(_ target: Pose.Region? = nil) -> CGPoint {
    let frame = view.spriteFrame
    for y in [0.52, 0.80, 0.93, 0.34, 0.65, 0.75, 0.70, 0.40, 0.25, 0.87, 0.9] {
        for x in [0.50, 0.38, 0.65, 0.26, 0.73, 0.18, 0.85, 0.10, 0.93] {
            let point = CGPoint(x: frame.minX + frame.width * x, y: frame.minY + frame.height * y)
            if let region = view.region(at: point), target == nil || target == region { return point }
        }
    }
    fatalError("未命中 \(view.pose) / \(String(describing: target))")
}
@MainActor func event(_ type: NSEvent.EventType, at point: CGPoint, clicks: Int = 1,
                      time: TimeInterval = ProcessInfo.processInfo.systemUptime) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: time,
                       windowNumber: panel.windowNumber, context: nil, eventNumber: 0,
                       clickCount: clicks, pressure: 1)!
}
var downPoint = CGPoint.zero
@MainActor func mouse(_ type: NSEvent.EventType, dx: CGFloat = 0) -> NSEvent {
    if type == .leftMouseDown { downPoint = hitPoint() }
    return event(type, at: CGPoint(x: downPoint.x + dx, y: downPoint.y))
}
view.mouseDown(with: mouse(.leftMouseDown))
view.mouseDragged(with: mouse(.leftMouseDragged, dx: 15))
precondition(view.pose == .lift)
view.mouseUp(with: mouse(.leftMouseUp))
precondition(view.pose == .music)
controller.menuNeedsUpdate(menu)
choose(menu.item(withTitle: "隐藏白璃")!)
controller.switchForm()
controller.settle()
precondition(!panel.isVisible)
controller.menuNeedsUpdate(menu)
choose(menu.item(withTitle: "显示白璃")!)
precondition(panel.isVisible && view.pose == .music)
view.pinned = .tea
view.show(.wave, temporary: true)
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.85))
controller.switchForm()
precondition(view.pose == .wave)
RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.15))
precondition(view.pose == .tea)
precondition(Pose.camera.region(x: 0.36, y: 0.75, form: .mini) == .body)
precondition(Pose.lantern.region(x: 0.9, y: 0.80, form: .full) == .body)
for pose in [Pose.glideLeft, .glideRight] {
    let eyes = pose.eyes(in: .mini)
    precondition(pose.region(x: eyes.x, y: eyes.y, form: .mini) == .head)
    let hook: CGFloat = pose == .glideLeft ? 0.80 : 0.20
    let hand: CGFloat = pose == .glideLeft ? 0.73 : 0.27
    precondition(pose.region(x: hook, y: 0.29, form: .mini) == .tail)
    precondition(pose.region(x: hook, y: 0.42, form: .mini) == .tail)
    precondition(pose.region(x: hand, y: 0.56, form: .mini) == .body)
    precondition(pose.region(x: hand, y: 0.48, form: .mini) == .body)
}
precondition(Pose.glideLeft.region(x: 0.72, y: 0.54, form: .mini) == .body)
precondition(Pose.glideRight.region(x: 0.69, y: 0.82, form: .mini) == .head)
precondition(Pose.glideRight.region(x: 0.09, y: 0.46, form: .mini) == .body)
precondition(Pose.glideRight.region(x: 0.29, y: 0.49, form: .mini) == .body)
precondition(Pose.glideRight.region(x: 0.92, y: 0.74, form: .mini) == .body)
precondition(Pose.lift.region(x: 0.48, y: 0.87, form: .full) == .head)
precondition(Pose.lift.region(x: 0.88, y: 0.36, form: .full) == .tail)
precondition(Pose.spell.region(x: 0.44, y: 0.76, form: .full) == .body)
precondition(Pose.music.region(x: 0.18, y: 0.35, form: .mini) == .tail)
for form in Form.allCases {
    let mini = form == .mini
    precondition(Pose.cake.region(x: 0.76, y: mini ? 0.54 : 0.64, form: form) == .body)
    precondition(Pose.starchart.region(x: 0.33, y: mini ? 0.59 : 0.68, form: form) == .body)
    precondition(Pose.hatch.region(x: 0.72, y: mini ? 0.55 : 0.63, form: form) == .body)
    precondition(Pose.letter.region(x: 0.48, y: mini ? 0.595 : 0.645, form: form) == .body)
    precondition(Pose.potion.region(x: mini ? 0.29 : 0.30, y: mini ? 0.79 : 0.82, form: form) == .body)
    precondition(Pose.butterfly.region(x: mini ? 0.84 : 0.82, y: mini ? 0.84 : 0.86, form: form) == .body)
    for pose in encounters {
        let standing = [Pose.letter, .potion, .butterfly].contains(pose)
        precondition(pose.region(x: standing ? 0.85 : 0.13, y: 0.30, form: form) == .tail)
        if standing {
            precondition(pose.region(x: 0.17, y: 0.30, form: form) == .body)
            precondition(abs(pose.eyes(in: form).y - Pose.idle.eyes(in: form).y) < 0.02)
        }
        precondition(pose.region(x: 0.51, y: 0.78, form: form) == .head)
    }
}
print("缩放、拖动、隐藏、计时恢复及道具点击通过")

view.pinned = nil
view.rest()
for form in Form.allCases {
    view.display(form, size: view.bounds.size, motion: true, transform: false)
    var last: Pose?
    for _ in 0..<2 {
        var round = Set<Pose>()
        for _ in Pose.automatic {
            view.rotatePose()
            precondition(view.pose != last)
            round.insert(view.pose)
            last = view.pose
            view.rest()
        }
        precondition(round == Set(Pose.automatic))
    }
}
print("两形态各两轮自动轮换通过")

let enable = NSSwitch()
enable.state = .on
controller.setMotion(enable)
if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
    @MainActor func action(_ title: String) {
        controller.menuNeedsUpdate(menu)
        let item = menu.item(withTitle: title)!
        precondition(controller.validateMenuItem(item))
        choose(item)
    }

    zoom.selectedSegment = 1
    controller.resize(zoom)
    @MainActor func waitForMotion(_ seconds: Double) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }
    // 从实际立绘取点，用原来的鼠标事件入口验证触摸、抛接和姿势截止时间。
    @MainActor func placeCenter() {
        let area = panel.screen!.visibleFrame
        panel.setFrameOrigin(CGPoint(x: area.midX - panel.frame.width / 2, y: area.midY - panel.frame.height / 2))
        controller.settle()
    }
    placeCenter()
    for form in Form.allCases {
        precondition(defaults.string(forKey: "form") == form.rawValue)
        for index in [0, 3] {
            zoom.selectedSegment = index
            controller.resize(zoom)
            view.rest()
            waitForMotion(0.50)
            let frame = view.spriteFrame
            let hole = CGPoint(x: frame.minX + frame.width * (form == .mini ? 0.085 : 0.12),
                               y: frame.minY + frame.height * (form == .mini ? 0.425 : 0.505))
            precondition(view.region(at: hole) == nil, "翼下空隙不应命中 \(form)")
            view.mouseDown(with: event(.leftMouseDown, at: hole))
            view.mouseDragged(with: event(.leftMouseDragged, at: hitPoint()))
            view.mouseUp(with: event(.leftMouseUp, at: hitPoint()))
            precondition(!view.pressed && view.pose == .idle)
            for region in [Pose.Region.horn, .tail, .head, .body] {
                precondition(view.region(at: hitPoint(region)) == region)
            }
            view.show(.camera)
            waitForMotion(0.55)
            let camera = view.spriteFrame
            let lens = CGPoint(x: camera.minX + camera.width * 0.36,
                               y: camera.minY + camera.height * (form == .mini ? 0.75 : 0.84))
            precondition(view.region(at: lens) == .body)
            view.rest()
        }
        controller.switchForm()
    }
    zoom.selectedSegment = 1
    controller.resize(zoom)
    placeCenter()
    waitForMotion(0.6)
    let head = view.spriteFrame
    let now = ProcessInfo.processInfo.systemUptime
    for (i, x) in [0.39, 0.57, 0.39].enumerated() {
        let p = CGPoint(x: head.minX + head.width * x, y: head.minY + head.height * 0.80)
        precondition(view.region(at: p) == .head)
        view.mouseMoved(with: event(.mouseMoved, at: p, time: now + Double(i) * 0.14))
        precondition(view.pose == (i == 2 ? .heart : .idle))
    }
    precondition(!defaults.bool(forKey: "showBubbles"))
    precondition(view.layer!.sublayers!.filter { $0.animation(forKey: "accent") != nil }.count == 3)
    waitForMotion(1)
    precondition(view.layer!.sublayers!.count == 2)
    view.rest()
    waitForMotion(0.5)
    let point = hitPoint(.head)
    for clicks in 1...2 {
        view.mouseDown(with: event(.leftMouseDown, at: point, clicks: clicks))
        view.mouseUp(with: event(.leftMouseUp, at: point, clicks: clicks))
    }
    waitForMotion(NSEvent.doubleClickInterval + 0.1)
    precondition(view.pose == .idle && defaults.string(forKey: "form") == "full")
    print("两种形态 75% / 150% 的实体、翼下空隙、角尾道具、轻抚、爱心回收和双击通过")

    // 静态展示时把气泡对齐到轮廓上沿，顶端没有空间则放在脚下。
    let bubbles = NSSwitch()
    bubbles.state = .on
    controller.setBubbles(bubbles)
    for index in SettingsPanel.sizes.indices {
        zoom.selectedSegment = index
        controller.resize(zoom)
        let area = panel.screen!.visibleFrame
        for corner in [CGPoint(x: area.minX, y: area.minY),
                       CGPoint(x: area.maxX - panel.frame.width, y: area.maxY - panel.frame.height)] {
            panel.setFrameOrigin(corner)
            controller.settle()
            view.rest()
            let last = controller.lastLine
            controller.strokeHead()
            let bubble = controller.message.frame
            precondition(controller.message.isVisible && area.insetBy(dx: -1, dy: -1).contains(bubble))
            precondition(bubble.minY >= panel.frame.minY + view.visibleTop || bubble.maxY <= panel.frame.minY)
            precondition(controller.lastLine != last)
            controller.dismissMessage()
        }
    }
    bubbles.state = .off
    controller.setBubbles(bubbles)
    view.rest()
    zoom.selectedSegment = 1
    controller.resize(zoom)
    placeCenter()
    waitForMotion(0.65)
    view.routePointer(at: CGPoint(x: 1, y: 1))
    precondition(panel.ignoresMouseEvents)
    view.routePointer(at: hitPoint())
    precondition(!panel.ignoresMouseEvents)
    precondition(PetView.pointerEvents.isSuperset(of: [.mouseMoved, .leftMouseDragged, .rightMouseDragged,
                                                       .otherMouseDragged, .leftMouseUp, .rightMouseUp, .otherMouseUp]))
    view.routePointer(at: CGPoint(x: 1, y: 1))
    controller.setSuspended(.display, true)
    precondition(!panel.ignoresMouseEvents && !panel.isVisible)
    controller.setSuspended(.display, false)
    precondition(panel.isVisible)
    print("四档边角气泡、同类台词去重和空白处窗口让出与恢复通过")

    @MainActor func fling(_ dx: CGFloat, expectLean: Bool? = nil) {
        let start = ProcessInfo.processInfo.systemUptime
        let origin = panel.frame.origin
        let base = hitPoint()
        view.mouseDown(with: event(.leftMouseDown, at: base, time: start))
        for i in 1...4 {
            let p = CGPoint(x: origin.x + base.x + CGFloat(i) * dx, y: origin.y + base.y)
            view.mouseDragged(with: event(.leftMouseDragged, at: panel.convertPoint(fromScreen: p),
                                           time: start + Double(i) * 0.02))
        }
        if let expectLean {
            let leaning = view.layer!.sublayers!.contains { $0.animation(forKey: "lean") != nil }
            precondition(view.pose == .lift && leaning == expectLean)
        }
        view.mouseUp(with: event(.leftMouseUp, at: base, time: start + 0.081))
    }
    setPhysics(false)
    settings.sync(percent: 100, motion: false)
    precondition(!physics.isEnabled && physics.state == .off)
    settings.sync(percent: 100, motion: true)
    precondition(physics.isEnabled && physics.state == .off)
    for _ in Form.allCases {
        placeCenter()
        view.show(.music, temporary: true)
        waitForMotion(0.5)
        let released = panel.frame.offsetBy(dx: 80, dy: 0)
        fling(20, expectLean: false)
        waitForMotion(0.4)
        precondition(controller.glide == nil && panel.frame == released && view.pose == .music)
        precondition(view.layer!.sublayers!.allSatisfy { $0.animation(forKey: "accent") == nil })
        controller.switchForm()
    }
    view.rest()
    action("飞行漫游")
    controller.advanceFlight(to: controller.flight!.duration)
    placeCenter()
    setPhysics(true)
    waitForMotion(0.5)
    fling(20, expectLean: true)
    precondition(controller.glide != nil)
    waitForMotion(0.15)
    let stopPoint = panel.frame
    setPhysics(false)
    waitForMotion(0.3)
    precondition(controller.glide == nil && panel.frame == stopPoint && view.pose == .idle)
    setPhysics(true)
    print("物理交互默认开启、偏好保留、双形态松手即停、手动飞行和滑翔中关闭通过")
    placeCenter()
    view.show(.music, temporary: true)
    waitForMotion(0.6)
    fling(19)
    precondition(controller.glide?.heading == .glideRight)
    let launch = panel.frame.origin
    controller.menuWillOpen(menu)
    waitForMotion(0.28)
    precondition(panel.frame.origin == launch)
    controller.menuDidClose(menu)
    waitForMotion(0.18)
    precondition(panel.frame.origin.x > launch.x)
    let outside = CGPoint(x: 0, y: 0)
    precondition(view.region(at: outside) == nil)
    view.mouseDown(with: event(.leftMouseDown, at: outside))
    view.mouseUp(with: event(.leftMouseUp, at: outside))
    precondition(controller.glide != nil)
    fling(-19)
    precondition(controller.glide?.heading == .glideLeft)
    let expected = controller.glide!.destination
    waitForMotion(1.2)
    precondition(view.pose == .music && controller.glide == nil && panel.frame.origin == expected)
    precondition(NSPointFromString(defaults.string(forKey: "anchor")!) ==
                 CGPoint(x: panel.frame.midX, y: panel.frame.minY))
    placeCenter()
    fling(20)
    waitForMotion(0.23)
    let caught = panel.frame
    view.mouseDown(with: mouse(.leftMouseDown))
    view.mouseUp(with: mouse(.leftMouseUp))
    waitForMotion(1.0)
    precondition(view.pose == .music && controller.glide == nil && panel.frame == caught)
    for interruption in ["换形", "缩放", "关闭动画", "隐藏", "切屏"] {
        placeCenter()
        view.show(.music, temporary: true)
        waitForMotion(0.5)
        fling(20)
        precondition(controller.glide != nil)
        switch interruption {
        case "换形":
            controller.switchForm()
            controller.switchForm()
        case "缩放":
            zoom.selectedSegment = 0
            controller.resize(zoom)
            zoom.selectedSegment = 1
            controller.resize(zoom)
        case "关闭动画":
            enable.state = .off
            controller.setMotion(enable)
            precondition(view.layer!.sublayers!.count == 2)
            enable.state = .on
            controller.setMotion(enable)
        case "隐藏":
            action("隐藏白璃")
            precondition(!panel.isVisible && view.layer!.sublayers!.count == 2)
            action("显示白璃")
        default:
            controller.applicationDidChangeScreenParameters(Notification(name: NSApplication.didChangeScreenParametersNotification))
        }
        let stopped = panel.frame
        waitForMotion(0.15)
        precondition(controller.glide == nil && view.pose == .music && panel.frame == stopped, interruption)
    }
    print("滑翔中换形、缩放、关闭动画、隐藏和屏幕变化均终止旧路线")
    view.pinned = .tea
    view.show(.wave, temporary: true)
    waitForMotion(1.2)
    placeCenter()
    fling(-20)
    waitForMotion(1.2)
    precondition(controller.glide == nil && view.pose == .tea)
    view.pinned = nil
    view.rest()
    controller.switchForm()
    placeCenter()
    print("听歌甩出、菜单暂停、透明点不截停、空中反甩、接住、截止前后恢复和手动锚点通过")

    @MainActor func verifyTransition(_ next: Pose, viaCurl: Bool = false) {
        view.show(next)
        CATransaction.flush()
        let layers = view.layer!.sublayers!
        let sprite = layers[0]
        let motion = sprite.animation(forKey: "follow")!
        let curl = layers.first { $0.animation(forKey: "curl") != nil }
        precondition((curl != nil) == viaCurl)
        if next == .wave {
            precondition(sprite.animation(forKey: "settle") == nil)
            precondition(sprite.animation(forKey: "hop")!.beginTime > motion.beginTime)
        }
        let duration = viaCurl ? PoseTransition.curlDuration : motion.duration
        let start = CACurrentMediaTime()
        var minimum: Float = 1
        while CACurrentMediaTime() - start < duration {
            waitForMotion(0.012)
            var transparent: Float = 1
            for layer in layers {
                let current = layer.presentation() ?? layer
                transparent *= 1 - current.opacity
                if current.opacity > 0.1 && layer !== curl {
                    precondition(current.position.y >= -0.01, "过渡超出下沿 \(next)")
                }
            }
            minimum = min(minimum, 1 - transparent)
        }
        precondition(minimum > 0.84, "过渡透明度过低 \(next) \(minimum)")
        precondition(view.pose == next)
    }
    for _ in Form.allCases {
        waitForMotion(0.5)
        verifyTransition(.wave)
        verifyTransition(.sit)
        verifyTransition(.nap, viaCurl: true)
        verifyTransition(.stretch, viaCurl: true)
        verifyTransition(.idle)
        view.show(.tea)
        waitForMotion(0.09)
        view.show(.curious)
        waitForMotion(0.08)
        view.show(.heart)
        precondition(view.layer!.sublayers!.count <= 5 && view.pose == .heart)
        waitForMotion(0.75)
        precondition(view.layer!.sublayers!.count == 2)
        view.show(.nap)
        waitForMotion(0.1)
        view.show(.stretch)
        enable.state = .off
        controller.setMotion(enable)
        precondition(view.layer!.sublayers!.count == 2 && view.layer!.sublayers![0].animationKeys() == nil)
        enable.state = .on
        controller.setMotion(enable)
        controller.switchForm()
    }
    print("双形态表情、站坐、抱尾过渡、快速点播、无动画和旧图层回收通过")
    controller.menuNeedsUpdate(menu)
    precondition(menu.item(withTitle: "步行漫游") == nil)
    controller.switchForm()
    panel.setFrameOrigin(CGPoint(x: screen.maxX - panel.frame.width - 12, y: screen.minY - 200))
    controller.settle()
    let parked = panel.frame
    let savedAnchor = defaults.string(forKey: "anchor")
    view.pinned = .tea
    view.rest()
    action("步行漫游")
    let walk = controller.walk!
    let until = CACurrentMediaTime() + walk.duration + 3
    var seen = [Bool: Double]()
    var positions = Set<CGFloat>()
    var paused = false
    while controller.walk != nil && CACurrentMediaTime() < until {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.009))
        if let video = view.walker, video.opacity > 0, let player = video.player {
            checkFrame()
            precondition(video.isReadyForDisplay && !video.isOpaque && player.isMuted)
            precondition((player.currentItem?.asset as? AVURLAsset)?.url == movie)
            let timestamp = player.currentTime().seconds
            let mirrored = video.affineTransform().a < 0
            seen[mirrored] = max(seen[mirrored] ?? 0, timestamp)
            positions.insert(panel.frame.minX)
            precondition(panel.screen!.visibleFrame.contains(panel.frame))
            if !paused && timestamp > 0.5 {
                controller.menuWillOpen(menu)
                let stopped = player.currentTime().seconds
                let point = panel.frame.origin
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
                precondition(player.rate == 0 && abs(player.currentTime().seconds - stopped) < 0.03)
                precondition(panel.frame.origin == point)
                controller.menuDidClose(menu)
                paused = true
            }
        }
    }
    print("双向播放进度", seen, "单程时长", walk.leg, "不同窗口位置", positions.count)
    precondition(seen.count == 2 && seen.values.allSatisfy { $0 > walk.leg - 0.35 })
    precondition(paused && positions.count > Int(walk.leg * 24))
    precondition(controller.walk == nil && view.walker == nil)
    precondition(panel.frame == parked && view.pose == .tea && defaults.string(forKey: "anchor") == savedAnchor)
    @MainActor func startVideo() {
        action("步行漫游")
        let deadline = CACurrentMediaTime() + 3
        while (view.walker?.player?.currentTime().seconds ?? 0) < 0.25 && CACurrentMediaTime() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        precondition(view.walker?.opacity == 1)
    }
    startVideo()
    let stop = panel.frame.midX
    let lastVideo = view.walker!
    action("在此停下")
    precondition(controller.walk == nil && panel.frame.midX == stop && panel.frame.width == parked.width)
    precondition(lastVideo.player?.rate == 0 && lastVideo.animation(forKey: "poseFade") != nil)
    CATransaction.flush()
    let fading = lastVideo.presentation() ?? lastVideo
    precondition(fading.opacity >= 0.5)
    let frame = fading.frame
    precondition(view.region(at: CGPoint(x: frame.midX, y: frame.midY)) == .body)
    precondition(view.region(at: CGPoint(x: frame.minX + 2, y: frame.maxY - 2)) == .body)
    precondition(view.region(at: CGPoint(x: frame.minX - 2, y: frame.midY)) == nil)
    print("停步淡出视频的中心、边角和画面外命中通过")
    waitForMotion(0.75)
    precondition(lastVideo.superlayer == nil)
    startVideo()
    view.mouseDown(with: mouse(.leftMouseDown))
    view.mouseUp(with: mouse(.leftMouseUp))
    precondition(controller.walk == nil && view.pose == .tea && view.walker == nil)
    let beforeHide = panel.frame
    startVideo()
    action("隐藏白璃")
    precondition(controller.walk == nil && !panel.isVisible && panel.frame == beforeHide)
    action("显示白璃")
    startVideo()
    controller.switchForm()
    precondition(controller.walk == nil && view.pose == .tea && view.walker == nil)
    view.pinned = nil
    view.rest()
    print("全身版实时步行、返程、途中停止、隐藏、换形和常驻姿势恢复通过")
    panel.setFrameOrigin(corner)
    controller.settle()
    action("飞行漫游")
    let edgeTrip = controller.flight!
    controller.advanceFlight(to: edgeTrip.duration / 2)
    precondition(panel.screen!.visibleFrame.contains(panel.frame))
    controller.advanceFlight(to: edgeTrip.duration)
    precondition(panel.frame.origin == corner)
    panel.setFrameOrigin(homeFrame.origin)
    controller.settle()
    for _ in Form.allCases {
        view.pinned = .tea
        view.rest()
        let home = panel.frame.origin
        let saved = defaults.string(forKey: "anchor")
        action("飞行漫游")
        let trip = controller.flight!
        precondition(view.pose == .hover)
        controller.advanceFlight(to: trip.rise + trip.leg * 0.5)
        let outbound = view.pose
        precondition(panel.frame.origin != home && outbound == trip.sample(at: trip.rise + 0.2).pose)
        checkFrame()
        controller.advanceFlight(to: trip.duration * 0.5)
        precondition(view.pose == .hover)
        controller.advanceFlight(to: trip.duration - trip.rise - trip.leg * 0.5)
        precondition(view.pose != outbound && view.pose != .hover)
        checkFrame()
        precondition(defaults.string(forKey: "anchor") == saved)
        controller.advanceFlight(to: trip.duration)
        precondition(controller.flight == nil && panel.frame.origin == home && view.pose == .tea)
        controller.switchForm()
    }
    action("飞行漫游")
    controller.advanceFlight(to: 2)
    let landed = panel.frame.origin
    view.mouseDown(with: mouse(.leftMouseDown))
    view.mouseUp(with: mouse(.leftMouseUp))
    precondition(controller.flight == nil && panel.frame.origin == landed && view.pose == .tea)
    precondition(NSPointFromString(defaults.string(forKey: "anchor")!) == CGPoint(x: panel.frame.midX, y: panel.frame.minY))
    action("飞行漫游")
    view.mouseDown(with: mouse(.leftMouseDown))
    view.mouseDragged(with: mouse(.leftMouseDragged, dx: 15))
    precondition(controller.flight == nil && view.pose == .lift)
    view.mouseUp(with: mouse(.leftMouseUp, dx: 15))
    precondition(view.pose == .tea)
    action("飞行漫游")
    action("在此停下")
    precondition(controller.flight == nil && view.pose == .tea)
    action("飞行漫游")
    controller.switchForm()
    precondition(controller.flight == nil && view.pose == .tea)
    action("飞行漫游")
    let origin = panel.frame.origin
    controller.advanceFlight(to: 2)
    action("隐藏白璃")
    precondition(controller.flight == nil && !panel.isVisible && panel.frame.origin == origin)
    action("显示白璃")
    precondition(view.pose == .tea)
    action("飞行漫游")
    controller.menuNeedsUpdate(menu)
    choose(menu.item(withTitle: "休息睡眠")!.submenu!.item(withTitle: Pose.sleep.title)!)
    controller.menuNeedsUpdate(menu)
    precondition(view.pose.sleeping && controller.flight == nil && menu.item(withTitle: "飞行漫游") == nil)
    action("叫醒白璃")
    view.rest()
    let movementControl = NSSegmentedControl(labels: MovementMode.allCases.map(\.title),
                                             trackingMode: .selectOne, target: nil, action: nil)
    movementControl.selectedSegment = MovementMode.roundTrip.rawValue
    controller.setMovementMode(movementControl)
    precondition(controller.movementMode == .roundTrip && !controller.tryAutomaticMovement())
    view.pinned = nil
    view.rest()
    view.mouseDown(with: mouse(.leftMouseDown))
    view.rotatePose()
    precondition(controller.flight == nil && view.pose == .idle)
    view.mouseUp(with: mouse(.leftMouseUp))
    controller.dismissMessage()
    view.rotatePose()
    precondition(controller.flight != nil)
    controller.advanceFlight(to: controller.flight!.duration)
    view.rotatePose()
    precondition(controller.flight == nil && Pose.automatic.contains(view.pose))
    view.rest()
    view.rotatePose()
    precondition(controller.flight != nil)
    movementControl.selectedSegment = MovementMode.off.rawValue
    controller.setMovementMode(movementControl)
    precondition(controller.flight == nil && controller.movementMode == .off)

    @MainActor func selectMode(_ mode: MovementMode) {
        controller.menuNeedsUpdate(menu)
        choose(menu.item(withTitle: "自动移动")!.submenu!.item(withTitle: mode.title)!)
        controller.menuNeedsUpdate(menu)
        precondition(controller.movementMode == mode)
        precondition(menu.item(withTitle: "自动移动")!.submenu!.item(withTitle: mode.title)!.state == .on)
    }
    controller.switchForm()
    precondition(defaults.string(forKey: "form") == Form.mini.rawValue)
    selectMode(.roam)
    controller.menuWillOpen(menu)
    view.rotatePose()
    precondition(controller.flight == nil && view.pose == .idle)
    controller.menuDidClose(menu)
    let saved = defaults.string(forKey: "anchor")
    view.rotationDelay = 0.01
    let takeoffDeadline = CACurrentMediaTime() + 2
    while controller.flight == nil && CACurrentMediaTime() < takeoffDeadline { waitForMotion(0.02) }
    view.rotationDelay = 1
    guard let trip = controller.flight else { fatalError("Q 版未在定时轮换时自动起飞") }
    precondition(trip.roaming && controller.walk == nil)
    controller.advanceFlight(to: trip.duration)
    precondition(panel.frame.origin == trip.destination && view.pose == .idle)
    precondition(defaults.string(forKey: "anchor") == saved)
    view.rotatePose()
    precondition(Pose.automatic.contains(view.pose) && !view.pose.airborne)
    view.rest()
    selectMode(.off)
    controller.switchForm()
    precondition(defaults.string(forKey: "anchor") == saved)
    panel.setFrame(parked, display: true)
    controller.settle()
    selectMode(.roam)
    view.rotatePose()
    guard let stroll = controller.walk else { fatalError("全身版未自动步行") }
    precondition(stroll.roaming && controller.flight == nil)
    let walkDeadline = CACurrentMediaTime() + stroll.duration + 3
    while controller.walk != nil && CACurrentMediaTime() < walkDeadline { waitForMotion(0.02) }
    precondition(panel.frame == stroll.destination && view.walker == nil && view.pose == .idle)
    precondition(defaults.string(forKey: "anchor") == savedAnchor)
    var poses = 0
    for _ in 0..<3 {
        view.rotatePose()
        if controller.flight != nil { break }
        precondition(Pose.automatic.contains(view.pose) && !view.pose.airborne)
        poses += 1
        view.rest()
    }
    precondition((1...2).contains(poses) && controller.flight?.roaming == true)
    selectMode(.off)
    precondition(controller.flight == nil && view.pose == .idle)
    selectMode(.roam)
    view.rotatePose()
    precondition(controller.walk != nil)
    action("在此停下")
    precondition(controller.walk == nil && view.walker == nil && view.pose == .idle)
    selectMode(.off)
    print("自由活动定时出发、换地方休息、交替步行和飞行、保留停靠点与中断通过")

    enable.state = .off
    action("飞行漫游")
    controller.setMotion(enable)
    precondition(controller.flight == nil && view.pose == .idle)
    print("双形态往返、停靠、拖动、换形、休眠、隐藏、自动漫游和动画关闭通过")

    enable.state = .on
    controller.setMotion(enable)
    let start = panel.frame.origin
    action("飞行漫游")
    let duration = controller.flight!.duration
    var moved = false, blinked = false
    let deadline = CACurrentMediaTime() + duration + 0.5
    while controller.flight != nil && CACurrentMediaTime() < deadline {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        if abs(panel.frame.minX - start.x) > 30 { moved = true }
        if view.layer?.sublayers?.contains(where: { $0.animation(forKey: "blink") != nil }) == true { blinked = true }
    }
    precondition(moved && blinked && controller.flight == nil && panel.frame.origin == start && view.pose == .idle)
    print("实时飞行计时、空中眨眼及返航通过")
    // 从菜单进入真实游戏，第一轮实际计时，第二轮直接驱动落点。
    placeCenter()
    view.rest()
    let savedGameAnchor = defaults.string(forKey: "anchor")
    settings.sync(percent: 100, motion: true)
    for (title, pose) in [("专注编程", Pose.laptop), ("运行测试", .laptop), ("等待确认", .letter),
                          ("报错冒汗", .curious), ("成功撒星", .heart)] {
        let sample = settings.preview.item(withTitle: title)!
        precondition(app.sendAction(sample.action!, to: sample.target, from: sample))
        precondition(view.pose == pose && controller.workServer == nil && !defaults.bool(forKey: "workEnabled"))
        if pose != .letter {
            let layers = view.layer!.sublayers!.flatMap { $0.sublayers ?? [] }
            precondition(layers.contains { $0.name == "companionEffect" })
        }
    }
    controller.interruptWork()
    precondition(view.pose == .idle)
    print("五项离线效果预览与特效图层通过，没有启动联动服务")
    for round in 0...1 {
        action("召唤星星")
        let toy = controller.star!
        let starWindow = toy.window!
        starWindow.alphaValue = 0
        precondition(starWindow.isVisible && view.pose == .curious)
        let mid = CGPoint(x: toy.bounds.midX, y: toy.bounds.midY)
        @MainActor func starEvent(_ type: NSEvent.EventType, _ time: Double, dx: Double = 0, dy: Double = 0) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: CGPoint(x: mid.x+dx, y: mid.y+dy),
                              modifierFlags: [], timestamp: time, windowNumber: starWindow.windowNumber,
                              context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        toy.mouseDown(with: starEvent(.leftMouseDown, 10))
        if round == 1 {
            let sign: Double = toy.sample.center.x < panel.screen!.visibleFrame.midX ? 1 : -1
            let oldX = toy.sample.center.x
            toy.mouseDragged(with: starEvent(.leftMouseDragged, 10.04, dx: sign*31, dy: 16))
            precondition(abs(toy.sample.center.x - oldX - sign*31) < 0.01)
        }
        toy.mouseUp(with: starEvent(.leftMouseUp, 10.055))
        precondition(toy.playing && !starWindow.ignoresMouseEvents)
        if round == 0 {
            waitForMotion(0.09)
            controller.menuWillOpen(menu)
            let paused = toy.sample
            waitForMotion(0.11)
            precondition(toy.sample.center == paused.center && toy.sample.angle == paused.angle)
            controller.menuDidClose(menu)
            let deadline = CACurrentMediaTime() + 7
            while !toy.held && CACurrentMediaTime() < deadline { waitForMotion(0.02) }
        } else {
            guard case .thrown(let toss, let chase) = toy.phase else { fatalError("投掷未启动") }
            precondition(abs(toss.sample(at: 0.05).center.x - toss.sample(at: 0).center.x) > 25)
            controller.advanceStar(to: chase.delay + 0.01)
            precondition(view.pose.airborne)
            toy.mouseDown(with: starEvent(.leftMouseDown, 12))
            let caught = toy.sample.center
            waitForMotion(0.08)
            precondition(!toy.playing && toy.sample.center == caught && view.pose == .curious)
            let sign: Double = caught.x < panel.screen!.visibleFrame.midX ? 1 : -1
            toy.mouseDragged(with: starEvent(.leftMouseDragged, 12.04, dx: sign*24))
            toy.mouseUp(with: starEvent(.leftMouseUp, 12.05))
            guard case .thrown(let second, let route) = toy.phase else { fatalError("接住后未再抛出") }
            precondition((second.sample(at: 0.05).center.x - second.sample(at: 0).center.x)*sign > 20)
            controller.advanceStar(to: route.arrival + 0.16)
            precondition(view.pose == .cuddle && starWindow.isVisible && starWindow.ignoresMouseEvents)
            precondition(toy.sample.center.y > second.end.center.y)
            controller.advanceStar(to: route.arrival + StarChase.pickup + 0.01)
        }
        precondition(toy.held && view.pose == .cuddle && savedGameAnchor == defaults.string(forKey: "anchor"))
        waitForMotion(0.36)
        precondition(!starWindow.isVisible)
        controller.dozeWithStar()
        if case .dozing = toy.phase {} else { preconditionFailure("未抱星打盹") }
        controller.pet(region: .body)
        waitForMotion(NSEvent.doubleClickInterval + 0.08)
        precondition(toy.playing && starWindow.isVisible)
        guard case .thrown(let returning, let next) = toy.phase else { fatalError("未回抛") }
        precondition(next.release > 0 && returning.sample(at: 0).center.y > panel.frame.minY)
        controller.advanceStar(to: next.release + 0.09)
        precondition(!starWindow.ignoresMouseEvents && toy.sample.center.y > returning.sample(at: 0).center.y)
        action("收起星星")
        precondition(controller.star == nil && !starWindow.isVisible && view.pose == .idle)
        controller.switchForm()
    }
    placeCenter()
    action("召唤星星")
    controller.throwStar(velocity: .zero)
    setPhysics(false)
    precondition(controller.star == nil && view.pose == .idle)
    controller.menuNeedsUpdate(menu)
    precondition(!controller.validateMenuItem(menu.item(withTitle: "召唤星星")!))
    setPhysics(true)
    print("双形态星星点击、短甩、菜单暂停、追逐、空中抓取、打盹、回抛、收起与锚点保护通过")
    let serverToggle = NSSwitch()
    @MainActor func setServer(_ enabled: Bool) {
        serverToggle.state = enabled ? .on : .off
        controller.setWork(serverToggle)
        let until = CACurrentMediaTime() + 2
        while enabled && controller.workServer?.ready != true && CACurrentMediaTime() < until { waitForMotion(0.02) }
        precondition((controller.workServer?.ready == true) == enabled)
    }
    @MainActor final class Response { var code: Int? }
    @MainActor func send(_ status: String, key: String? = nil) -> Int {
        let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(domain + "/pairing-token")
        let token = key ?? ((try? String(contentsOf: file, encoding: .utf8)) ?? "")
        let response = Response()
        var req = URLRequest(url: URL(string: "http://127.0.0.1:17342/notify")!, timeoutInterval: 1.5)
        req.httpMethod = "POST"
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data("{\"status\":\"\(status)\"}".utf8)
        URLSession.shared.dataTask(with: req) { _, answer, _ in
            let code = (answer as? HTTPURLResponse)?.statusCode ?? -1
            DispatchQueue.main.async { response.code = code }
        }.resume()
        let until = CACurrentMediaTime() + 2
        while response.code == nil && CACurrentMediaTime() < until { waitForMotion(0.02) }
        guard let code = response.code else { fatalError("联动响应超时") }
        return code
    }
    precondition(send("working", key: "none") == -1)
    let pairing = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(domain + "/pairing-token")
    let directory = pairing.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    precondition(!FileManager.default.fileExists(atPath: pairing.path))
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
    let occupied = try WorkServer()
    occupied.start { _ in } receive: { _ in false }
    waitForMotion(0.45)
    precondition(occupied.ready)
    let previousToken = try Data(contentsOf: pairing)
    let mode = try FileManager.default.attributesOfItem(atPath: directory.path)[.posixPermissions] as? NSNumber
    precondition(mode?.intValue == 0o700)
    serverToggle.state = .on
    controller.setWork(serverToggle)
    waitForMotion(0.55)
    precondition(controller.workServer == nil && !defaults.bool(forKey: "workEnabled") && panel.isVisible)
    precondition((try? Data(contentsOf: pairing)) == previousToken)
    view.show(.tea)
    precondition(view.pose == .tea)
    view.rest()
    occupied.stop()
    waitForMotion(0.2)
    print("端口占用时停用联动，离线操作不受影响")
    setServer(true)
    let script = resources.appendingPathComponent("Tools/notify.sh")
    // 测试副本使用独立凭据与端口，不与用户的桌宠通信。
    let adapter = try String(contentsOf: script, encoding: .utf8)
        .replacingOccurrences(of: "local.baili.desktop-pet/", with: domain + "/")
        .replacingOccurrences(of: ":17341/", with: ":17342/")
    @MainActor func push(_ value: String, antigravity: Bool = false, expected: String = "", input: String? = nil) throws {
        let client = Process()
        client.executableURL = URL(fileURLWithPath: "/bin/bash")
        client.arguments = ["-c", adapter, script.path, value] + (antigravity ? ["--antigravity"] : [])
        let output = Pipe()
        client.standardOutput = output
        let pipe = Pipe()
        client.standardInput = pipe
        try client.run()
        if let input { try pipe.fileHandleForWriting.write(contentsOf: Data(input.utf8)) }
        try pipe.fileHandleForWriting.close()
        let timeout = CACurrentMediaTime() + 2
        while client.isRunning && CACurrentMediaTime() < timeout { waitForMotion(0.02) }
        precondition(!client.isRunning && client.terminationStatus == 0)
        let reply = output.fileHandleForReading.readDataToEndOfFile()
        precondition(String(decoding: reply, as: UTF8.self) == expected)
    }
    try push("pre", input: #"{"tool_name":"apply_patch","tool_input":{"command":"sample code"}}"#)
    precondition(controller.workStatus == .coding && view.pose == .laptop)
    try push("pre", antigravity: true, expected: "{}\n", input: #"{"toolCall":{"name":"read_file"}}"#)
    precondition(controller.workStatus == .reading && view.pose == .read)
    try push("pre", input: #"{"tool_name":"Bash","tool_input":{"command":"swift test"}}"#)
    precondition(controller.workStatus == .testing)
    try push("post", input: #"{"tool_name":"Bash","tool_input":{"command":"swift test"},"tool_response":{"exit_code":1}}"#)
    precondition(controller.workStatus == .error && view.pose == .curious)
    try push("idle")
    try push("pre", antigravity: true, expected: "{}\n", input: #"{"toolCall":{"name":"run_command","args":{"CommandLine":"npm test"}}}"#)
    precondition(controller.workStatus == .testing)
    try push("post", antigravity: true, expected: "{}\n", input: #"{"toolCall":{"name":"run_command","args":{"command":"npm test"}},"result":"tests passed"}"#)
    precondition(controller.workStatus == .working)
    try push("post", input: #"{"tool_name":"Bash","tool_input":{"command":"pytest -q"},"tool_response":{"exit_code":0}}"#)
    precondition(controller.workStatus == .success && view.pose == .heart)
    try push("finish", expected: "{}\n")
    precondition(controller.workStatus == .success)
    try push("idle")
    try push("post", input: #"{"tool_name":"Bash","tool_input":{"command":"swift test && cat output"},"tool_response":{"exit_code":0}}"#)
    precondition(controller.workStatus == nil)
    print("打包解析器、脚本与测试端口串联通过，未知结果或复合命令不触发成功")
    try push("working")
    precondition(controller.workStatus == .working && view.pose == .laptop)
    try push("waiting")
    precondition(controller.workStatus == .waiting && view.pose == .letter)
    try push("resume")
    precondition(controller.workStatus == .working && view.pose == .laptop)
    try push("idle")
    precondition(controller.workStatus == nil && view.pose == .idle)
    try push("working", antigravity: true, expected: "{}\n")
    precondition(view.pose == .laptop)
    try push("idle", antigravity: true, expected: "{\"decision\":\"stop\"}\n")
    precondition(view.pose == .idle)
    controller.testWork()
    precondition(view.pose == .letter)
    controller.interruptWork()
    print("本机推送脚本、递信预览与恢复通过")

    let attributes = try FileManager.default.attributesOfItem(atPath: pairing.path)
    precondition((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    let firstToken = try String(contentsOf: pairing, encoding: .utf8)
    let server = controller.workServer!
    for _ in 0..<2 {
        server.listenerChanged(.waiting(.posix(.ENETDOWN)))
        precondition(server.state == .unavailable && controller.workServer === server)
        precondition(defaults.bool(forKey: "workEnabled") && !controller.receiveWork(.working))
    }
    server.listenerChanged(.ready)
    precondition(server.ready && defaults.bool(forKey: "workEnabled"))
    precondition((try? String(contentsOf: pairing, encoding: .utf8)) == firstToken)
    print("已有目录权限收紧、端口冲突保护、模拟监听中断及恢复通过")
    let workAnchor = defaults.string(forKey: "anchor")
    precondition(send("thinking") == 200 && view.pose == .sit)
    precondition(send("coding") == 200 && view.pose == .laptop)
    precondition(send("waiting") == 200 && send("resume") == 200 && controller.workStatus == .coding)
    precondition(send("testing") == 200 && controller.workStatus == .testing)
    controller.workBreak()
    precondition(view.pose == .tea || view.pose == .stretch)
    controller.resumeActivity()
    precondition(view.pose == .laptop)
    precondition(send("testEnded") == 200 && controller.workStatus == .working)
    precondition(send("error") == 200 && view.pose == .curious)
    precondition(send("finish") == 200 && view.pose == .curious)
    precondition(send("idle") == 200 && view.pose == .idle)
    precondition(send("success") == 200 && view.pose == .heart)
    precondition(send("finish") == 200 && view.pose == .heart)
    precondition(send("idle") == 200 && controller.workStatus == nil)
    print("写代码、等待恢复、测试状态、长任务休息与结束保护通过")
    precondition(send("working", key: "wrong") == 401 && send("bogus") == 400)
    precondition(send(String(repeating: "a", count: 155)) == 413 && view.pose == .idle)
    precondition(send("resume") == 202 && view.pose == .idle)
    for status in [WorkStatus.working, .thinking, .reading, .drawing] {
        precondition(send("working") == 200 && view.pose == .laptop)
        precondition(send("waiting") == 200 && view.pose == .letter)
        precondition(send(status.rawValue) == 200 && view.pose == status.pose && controller.workStatus == status)
        precondition(send("idle") == 200 && view.pose == .idle)
    }
    precondition(send("waiting") == 200 && view.pose == .letter)
    controller.interruptWork()
    precondition(send("resume") == 202 && controller.workStatus == nil && view.pose == .idle)
    print("HTTP 等待后恢复四种工作姿势、用户打断后不重启通过")
    precondition(send("working") == 200 && view.pose == .laptop)
    waitForMotion(0.8)
    precondition(send("working") == 200 && view.layer!.sublayers!.count == 2)
    precondition(send("drawing") == 202 && view.pose == .laptop)
    precondition(send("waiting") == 200 && view.pose == .letter)
    precondition(send("success") == 200 && view.pose == .heart)
    precondition(send("working") == 202 && send("waiting") == 202 && view.pose == .heart)
    waitForMotion(2.8)
    precondition(view.pose == .idle && controller.workStatus == nil)
    precondition(send("reading") == 200 && view.pose == .read)
    precondition(send("error") == 200 && view.pose == .curious)
    precondition(send("resume") == 202 && view.pose == .curious)
    precondition(send("idle") == 200 && view.pose == .idle)
    precondition(send("drawing") == 200 && view.pose == .starchart)
    controller.menuWillOpen(menu)
    precondition(controller.workStatus == nil && send("thinking") == 202)
    controller.menuDidClose(menu)
    precondition(send("thinking") == 200 && view.pose == .sit)
    view.mouseDown(with: mouse(.leftMouseDown))
    view.mouseDragged(with: mouse(.leftMouseDragged, dx: 21))
    precondition(send("waiting") == 202 && view.pose == .lift)
    view.mouseUp(with: mouse(.leftMouseUp))
    view.show(.music, temporary: true)
    precondition(send("idle") == 200 && view.pose == .music && send("working") == 202)
    view.pinned = .tea
    view.rest()
    precondition(send("working") == 202 && view.pose == .tea)
    view.pinned = nil
    view.rest()
    action("步行漫游")
    precondition(send("working") == 202 && controller.walk != nil)
    action("在此停下")
    view.show(.nap)
    precondition(send("working") == 202 && view.pose == .nap)
    fling(20)
    precondition(view.pose == .nap && controller.glide == nil)
    controller.setSuspended(.session, true)
    controller.setSuspended(.display, true)
    controller.setSuspended(.display, true)
    controller.setSuspended(.session, false)
    precondition(!panel.isVisible && controller.suspended && send("success") == 202)
    controller.setSuspended(.display, false)
    controller.setSuspended(.display, false)
    precondition(panel.isVisible && view.pose == .nap && !controller.suspended)
    waitForMotion(0.5)
    view.mouseDown(with: mouse(.leftMouseDown))
    view.mouseUp(with: mouse(.leftMouseUp))
    waitForMotion(NSEvent.doubleClickInterval + 0.1)
    precondition(view.pose == .stretch)
    view.rest()
    action("隐藏白璃")
    controller.setSuspended(.display, true)
    controller.setSuspended(.display, false)
    precondition(!panel.isVisible && send("working") == 202)
    action("显示白璃")
    placeCenter()
    action("步行漫游")
    waitForMotion(1.25)
    controller.setSuspended(.machine, true)
    precondition(controller.walk == nil && view.walker == nil && !panel.isVisible)
    controller.setSuspended(.machine, false)
    precondition(view.pose == .idle && panel.isVisible)
    enable.state = .off
    controller.setMotion(enable)
    precondition(send("working") == 202)
    fling(20)
    precondition(controller.glide == nil && view.pose == .idle)
    enable.state = .on
    controller.setMotion(enable)
    let anchorBefore = defaults.string(forKey: "anchor")
    precondition(send("working") == 200 && view.pose == .laptop)
    setServer(false)
    waitForMotion(0.15)
    precondition(send("waiting", key: "none") == -1 && view.pose == .idle && controller.workStatus == nil)
    precondition(defaults.string(forKey: "anchor") == anchorBefore && workAnchor != nil)
    precondition(!FileManager.default.fileExists(atPath: pairing.path))
    setServer(true)
    precondition(send("working", key: firstToken) == 401 && view.pose == .idle)
    controller.workServer?.listenerChanged(.failed(.posix(.EIO)))
    precondition(controller.workServer == nil && !defaults.bool(forKey: "workEnabled"))
    precondition(!FileManager.default.fileExists(atPath: pairing.path))
    server.listenerChanged(.ready)
    precondition(!server.ready && !FileManager.default.fileExists(atPath: pairing.path))
    setServer(false)
    precondition(!FileManager.default.fileExists(atPath: pairing.path))
    print("本机 HTTP 全状态、错误请求、用户打断、暂停与恢复、醒来和关闭监听通过")

} else {
    controller.menuNeedsUpdate(menu)
    precondition(!controller.validateMenuItem(menu.item(withTitle: "飞行漫游")!))
    print("系统减弱动态效果已开启，验证禁止飞行，跳过动态飞行测试")
}
view.suspend()
panel.orderOut(nil)
