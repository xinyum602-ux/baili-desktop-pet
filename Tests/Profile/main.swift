import AppKit
import AVFoundation

let app = NSApplication.shared
let domain = "local.baili.desktop-pet.profile"
precondition(Bundle.main.bundleIdentifier == domain)
let prefs = UserDefaults.standard
prefs.removePersistentDomain(forName: domain)
defer { prefs.removePersistentDomain(forName: domain) }
prefs.set("full", forKey: "form")
prefs.set(100, forKey: "size")
prefs.set(false, forKey: "autoFlight")
prefs.set(true, forKey: "clickThrough")
prefs.set(false, forKey: "showBubbles")
let controller = PetController()
controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
let window = app.windows.first { $0.contentView is PetView }!
let view = window.contentView as! PetView
let menu = controller.controls
window.alphaValue = 0.01
@MainActor func wait(_ seconds: Double) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
}
@MainActor func action(_ title: String) {
    controller.menuNeedsUpdate(menu)
    let item = menu.item(withTitle: title)!
    precondition(app.sendAction(item.action!, to: item.target, from: item))
}
func rss() -> Double {
    var info = proc_taskinfo()
    let bytes = Int32(MemoryLayout.size(ofValue: info))
    let n = proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &info, bytes)
    precondition(n == bytes && info.pti_resident_size > 0)
    return Double(info.pti_resident_size) / 1048576
}
@MainActor func sample(_ name: String, _ run: () -> Void) {
    let start = CACurrentMediaTime()
    let cpu = clock()
    autoreleasepool(invoking: run)
    let elapsed = CACurrentMediaTime() - start
    let usage = Double(clock() - cpu) * 100 / Double(CLOCKS_PER_SEC) / elapsed
    let timer = Mirror(reflecting: controller).descendant("movementTimer") as? Timer
    let layers = view.layer!.sublayers!
    print(name, String(format: "%.2fs CPU %.2f%%", elapsed, usage), "RSS MiB", Int(rss()),
          "timer", timer?.isValid == true ? 1 : 0, "player", view.walker?.player == nil ? 0 : 1,
          "extra", layers.count - 2, "windows", app.windows.filter(\.isVisible).count)
}
wait(1)
sample("idle") { wait(5) }
action("步行漫游")
sample("walking") { wait(3.5) }
action("在此停下")
wait(1)
sample("interaction") {
    for i in 0..<36 {
        view.show([Pose.music, .tea, .heart, .sit, .wave, .curious][i % 6], temporary: true)
        wait(0.12)
    }
}
action("隐藏白璃")
sample("hidden") { wait(4) }
action("显示白璃")
view.rest()
#if !BASELINE
controller.setSuspended(.display, true)
controller.setSuspended(.display, false)
#endif
sample("resumed") { wait(5) }
#if !BASELINE
let deadline = CACurrentMediaTime() + (Double(CommandLine.arguments.dropFirst().first ?? "") ?? 0)
var cycle = 0
while CACurrentMediaTime() < deadline {
    precondition(rss() < 400, "驻留内存异常，停止压力测试")
    cycle += 1
    sample("cycle \(cycle)") {
        for pose in [Pose.read, .heart, .laptop, .music, .curious] {
            view.show(pose, temporary: true)
            wait(0.45)
        }
        controller.switchForm()
        wait(0.6)
        window.setFrameOrigin(CGPoint(x: window.screen!.visibleFrame.midX, y: window.screen!.visibleFrame.midY - 140))
        controller.release(velocity: CGPoint(x: -1100, y: 100))
        wait(1.4)
        controller.switchForm()
        wait(0.6)
        view.rest()
        action(cycle.isMultiple(of: 2) ? "步行漫游" : "飞行漫游")
        wait(2.5)
        action("隐藏白璃")
        controller.setSuspended(.display, true)
        wait(0.5)
        controller.setSuspended(.display, false)
        precondition(!window.isVisible)
        action("显示白璃")
        view.rest()
        wait(1.2)
        precondition(view.walker == nil && controller.walk == nil && controller.flight == nil &&
                     controller.glide == nil && view.layer!.sublayers!.count == 2)
    }
}
#endif
view.suspend()
window.orderOut(nil)
