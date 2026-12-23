import AppKit

final class SettingsPanel: NSPanel {
    static let sizes = [75, 100, 125, 150]
    private static let delays = [2.0, 1.0, 0.5]

    static func delay(for index: Int) -> Double {
        delays.indices.contains(index) ? delays[index] : 1
    }

    static func waitLabel(for index: Int) -> String {
        func seconds(_ form: Form) -> String {
            let wait = form.rotationWait(multiplier: delay(for: index))
            return String(format: "%g～%g 秒", wait.lowerBound, wait.upperBound)
        }
        return "等待时间   Q 版 \(seconds(.mini))   ·   全身 \(seconds(.full))"
    }

    private let workSwitch = NSSwitch()
    private let workNote = NSTextField(labelWithString: "仅接收已配对的本机工具发来的状态。")
    let preview = NSPopUpButton(frame: .zero, pullsDown: true)

    private let zoom = NSSegmentedControl(labels: sizes.map { "\($0)%" }, trackingMode: .selectOne,
                                          target: nil, action: nil)
    private let opacity = NSSlider(value: 100, minValue: 40, maxValue: 100, target: nil, action: nil)
    private let opacityLabel = NSTextField(labelWithString: "100%")
    private let topSwitch = NSSwitch()
    private let motionSwitch = NSSwitch()
    let physicsSwitch = NSSwitch()
    private let movement = NSSegmentedControl(labels: MovementMode.allCases.map(\.title), trackingMode: .selectOne,
                                               target: nil, action: nil)
    private let movementNote = NSTextField(labelWithString: "")
    private let bubbleSwitch = NSSwitch()
    let eggSwitch = NSSwitch()
    private let clickSwitch = NSSwitch()
    private let motionNote = NSTextField(labelWithString: "")
    private let paceNote = NSTextField(labelWithString: "")
    private let pace = NSSegmentedControl(labels: ["舒缓", "标准", "活跃"], trackingMode: .selectOne,
                                          target: nil, action: nil)

    init(owner: PetController) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 444, height: 598),
                   styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = "桌宠设置"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 9
        stack.translatesAutoresizingMaskIntoConstraints = false
        guard let contentView else { return }
        contentView.addSubview(stack)

        func row(_ views: [NSView]) {
            let line = NSStackView(views: views)
            line.alignment = .centerY
            line.spacing = 10
            stack.addArrangedSubview(line)
            line.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        func divider() {
            let line = NSBox()
            line.boxType = .separator
            stack.addArrangedSubview(line)
            line.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        func heading(_ title: String, symbol: String) {
            let icon = NSImageView()
            icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            icon.contentTintColor = .secondaryLabelColor
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 13, weight: .semibold)
            row([icon, label, NSView()])
        }
        func toggle(_ control: NSSwitch, _ title: String, _ action: Selector, note: NSTextField? = nil) {
            control.setAccessibilityLabel(title)
            control.target = owner
            control.action = action
            let label = NSTextField(labelWithString: title)
            if let note {
                note.font = .systemFont(ofSize: 11)
                note.textColor = .secondaryLabelColor
                let description = NSStackView(views: [label, note])
                description.orientation = .vertical
                description.alignment = .leading
                description.spacing = 3
                row([description, NSView(), control])
            } else {
                row([label, NSView(), control])
            }
        }

        heading("外观与窗口", symbol: "macwindow")
        zoom.segmentDistribution = .fillEqually
        zoom.setAccessibilityLabel("显示大小")
        zoom.target = owner
        zoom.action = #selector(PetController.resize(_:))
        zoom.widthAnchor.constraint(equalToConstant: 248).isActive = true
        row([NSTextField(labelWithString: "显示大小"), NSView(), zoom])

        opacity.setAccessibilityLabel("不透明度")
        opacity.isContinuous = true
        opacity.target = owner
        opacity.action = #selector(PetController.setOpacity(_:))
        opacity.widthAnchor.constraint(equalToConstant: 194).isActive = true
        opacityLabel.alignment = .right
        opacityLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        opacityLabel.widthAnchor.constraint(equalToConstant: 44).isActive = true
        row([NSTextField(labelWithString: "不透明度"), NSView(), opacity, opacityLabel])
        toggle(topSwitch, "始终置顶", #selector(PetController.setAlwaysOnTop(_:)))
        toggle(clickSwitch, "鼠标穿透", #selector(PetController.setClickThrough(_:)),
               note: NSTextField(labelWithString: "开启后，点菜单栏的月亮图标恢复鼠标交互。"))
        divider()

        heading("动作与互动", symbol: "hand.tap")
        toggle(motionSwitch, "启用动画", #selector(PetController.setMotion(_:)), note: motionNote)
        toggle(physicsSwitch, "物理交互", #selector(PetController.setPhysics(_:)),
               note: NSTextField(labelWithString: "拖动时轻微倾斜，快速松手后滑翔。关闭后松手即停。"))
        func options(_ control: NSSegmentedControl, _ title: String, _ action: Selector, note: NSTextField) {
            control.segmentDistribution = .fillEqually
            control.setAccessibilityLabel(title)
            control.target = owner
            control.action = action
            let choices = NSStackView(views: [NSTextField(labelWithString: title), NSView(), control])
            choices.alignment = .centerY
            note.font = .systemFont(ofSize: 11)
            note.textColor = .secondaryLabelColor
            let group = NSStackView(views: [choices, note])
            group.orientation = .vertical
            group.alignment = .leading
            group.spacing = 4
            row([group])
            choices.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            control.widthAnchor.constraint(equalTo: zoom.widthAnchor).isActive = true
        }
        options(pace, "自动轮换频率", #selector(PetController.setPace(_:)), note: paceNote)
        options(movement, "自动移动", #selector(PetController.setMovementMode(_:)), note: movementNote)
        toggle(bubbleSwitch, "显示对话气泡", #selector(PetController.setBubbles(_:)))
        toggle(eggSwitch, "分时问候与互动彩蛋", #selector(PetController.setEggs(_:)))
        divider()

        workSwitch.setAccessibilityLabel("工作陪伴")
        workSwitch.target = owner
        workSwitch.action = #selector(PetController.setWork(_:))
        preview.addItem(withTitle: "预览")
        preview.setAccessibilityLabel("预览工作陪伴效果")
        preview.toolTip = "仅播放本地效果，无需开启联动。"
        let samples: [(String, WorkStatus)] = [("专注编程", .coding), ("运行测试", .testing),
                                              ("等待确认", .waiting), ("报错冒汗", .error), ("成功撒星", .success)]
        for (title, status) in samples {
            preview.addItem(withTitle: title)
            let entry = preview.lastItem!
            entry.representedObject = status.rawValue
            entry.target = owner
            entry.action = #selector(PetController.previewEffect(_:))
        }
        preview.widthAnchor.constraint(equalToConstant: 78).isActive = true
        workNote.font = .systemFont(ofSize: 11)
        workNote.textColor = .secondaryLabelColor
        let workLabels = NSStackView(views: [NSTextField(labelWithString: "工作陪伴"), workNote])
        workLabels.orientation = .vertical
        workLabels.alignment = .leading
        workLabels.spacing = 3
        row([workLabels, NSView(), preview, workSwitch])
        divider()

        let reset = NSButton(title: "回到右下角", target: owner, action: #selector(PetController.resetPosition))
        let done = NSButton(title: "完成", target: self, action: #selector(performClose(_:)))
        done.keyEquivalent = "\r"
        done.widthAnchor.constraint(greaterThanOrEqualToConstant: 78).isActive = true
        row([reset, NSView(), done])
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -22),
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
        center()
    }

    func showWork(enabled: Bool, available: Bool, note: String) {
        workSwitch.state = enabled ? .on : .off
        workSwitch.toolTip = available ? "联动已就绪" : note
        workNote.stringValue = note
    }

    func updateOpacityLabel(_ value: Int) {
        opacityLabel.stringValue = "\(value)%"
    }

    func sync(percent: Int, motion: Bool) {
        let preferences = UserDefaults.standard
        zoom.selectedSegment = Self.sizes.firstIndex(of: percent) ?? 1
        opacity.integerValue = preferences.integer(forKey: "opacity")
        updateOpacityLabel(opacity.integerValue)
        topSwitch.state = preferences.bool(forKey: "alwaysOnTop") ? .on : .off
        clickSwitch.state = preferences.bool(forKey: "clickThrough") ? .on : .off
        bubbleSwitch.state = preferences.bool(forKey: "showBubbles") ? .on : .off
        physicsSwitch.state = preferences.bool(forKey: "physicsEnabled") ? .on : .off
        physicsSwitch.isEnabled = motion
        preview.isEnabled = motion
        eggSwitch.state = preferences.bool(forKey: "easterEggs") ? .on : .off
        eggSwitch.isEnabled = bubbleSwitch.state == .on
        let index = preferences.integer(forKey: "pace")
        pace.selectedSegment = Self.delays.indices.contains(index) ? index : 1
        pace.toolTip = Self.waitLabel(for: index)
        pace.isEnabled = motion
        let mode = MovementMode.saved(in: preferences)
        movement.isEnabled = motion
        movement.selectedSegment = mode.rawValue
        if !motion {
            paceNote.stringValue = "启用动画后才能自动轮换。"
            movementNote.stringValue = "动画已暂停，白璃会留在原地。"
        } else if let name = preferences.string(forKey: "pinnedPose"),
                  let pose = Pose(rawValue: name), Pose.selectable.contains(pose) {
            paceNote.stringValue = "已固定「\(pose.title)」，切回自动轮换后频率生效。"
            movementNote.stringValue = "固定姿势时暂停自动移动，仍可手动漫游。"
        } else {
            paceNote.stringValue = Self.waitLabel(for: index)
            switch mode {
            case .off:
                movementNote.stringValue = "留在原地轮换动作，仍可手动漫游。"
            case .roundTrip:
                movementNote.stringValue = "偶尔飞一圈，随后回到出发点。"
            case .roam:
                let full = preferences.string(forKey: "form") == Form.full.rawValue
                movementNote.stringValue = full ? "自己散步或飞到新位置休息，单击可中途停下。" :
                    "Q 版会飞到新位置休息，单击可中途停下。"
            }
        }
        motionSwitch.state = motion ? .on : .off
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        motionSwitch.isEnabled = !reduced
        motionNote.stringValue = reduced ? "系统已开启「减弱动态效果」" : "控制呼吸、眨眼、姿势过渡和自动轮换"
    }

    override func cancelOperation(_ sender: Any?) { close() }
}
