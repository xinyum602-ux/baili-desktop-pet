import AppKit

// 仅构建时使用。以两种形态各自的站姿为基准，校准白发、衣料和淡紫阴影。
private struct PortraitTone {
    private let reference: Double

    init(standing: CGImage) throws {
        reference = Self.brightness(try Self.bitmap(standing))
    }

    private static func bitmap(_ image: CGImage) throws -> CGContext {
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw CocoaError(.coderInvalidValue) }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx
    }

    // 白紫色区域中的绿色通道受红蓝偏色影响较小。取中位数和上四分位，避免深色道具拉低均值。
    private static func brightness(_ ctx: CGContext) -> Double {
        let data = ctx.data!.assumingMemoryBound(to: UInt8.self)
        var bins = [Int](repeating: 0, count: 256)
        for i in stride(from: 0, to: ctx.height * ctx.bytesPerRow, by: 4) {
            let a = Int(data[i + 3])
            guard a >= 240 else { continue }
            let r = Int(data[i]), g = Int(data[i + 1]), b = Int(data[i + 2])
            if g <= min(r, b), r - b <= 8, b - r <= 55, b - g <= 80 { bins[g * 255 / a] += 1 }
        }
        let count = bins.reduce(0, +)
        func percentile(_ rank: Int) -> Double {
            var left = count * rank / 100
            for (level, frequency) in bins.enumerated() {
                left -= frequency
                if left < 0 { return Double(level) }
            }
            return 255
        }
        return (percentile(50) + percentile(75)) / 2
    }

    func strength(for image: CGImage) throws -> Double {
        let level = Self.brightness(try Self.bitmap(image))
        return min(0.55, max(0, (reference - level) / max(1, 255 - level) * 0.87))
    }

    func render(_ image: CGImage, strength: Double) throws -> CGImage {
        let ctx = try Self.bitmap(image)
        let data = ctx.data!.assumingMemoryBound(to: UInt8.self)
        func ramp(_ value: Double) -> Double { min(1, max(0, value)) }
        for i in stride(from: 0, to: ctx.height * ctx.bytesPerRow, by: 4) {
            let a = Double(data[i + 3])
            guard a > 0 else { continue }
            let r = Double(data[i]) * 255 / a
            let g = Double(data[i + 1]) * 255 / a
            let b = Double(data[i + 2]) * 255 / a
            // 渐变选区保护肤色、道具、轮廓线和高饱和区域。按剩余亮度提升，保留白裙层次。
            let mask = ramp((g - 75) / 95) * ramp((b - r + 16) / 13) *
                ramp((r - g + 8) / 8) * ramp((b - g + 8) / 8) * ramp((92 - (b - g)) / 32)
            guard mask > 0 else { continue }
            let lift = mask * strength * ramp((g - 110) / 100)
            let pink = max(0, r - g - 0.43 * (b - g))
            func channel(_ v: Double) -> UInt8 {
                UInt8(clamping: Int(((v + (255 - v) * lift) * a / 255).rounded()))
            }
            data[i] = channel(r - pink * 0.78 * mask)
            data[i + 1] = channel(g)
            data[i + 2] = channel(b)
        }
        guard let result = ctx.makeImage() else { throw CocoaError(.coderInvalidValue) }
        return result
    }
}

extension Form {
    private var gaps: [(Int, Int)] {
        switch self {
        case .mini:
            [(315, 399), (630, 344), (650, 449), (669, 530), (235, 619), (285, 632),
             (717, 635), (206, 909), (761, 921), (723, 925), (155, 1073), (690, 1290)]
        case .full:
            [(605, 205), (329, 301), (641, 332), (655, 390), (684, 406), (229, 495),
             (275, 478), (708, 495), (189, 605), (218, 582), (615, 1040), (680, 1160)]
        }
    }

    func portrait(in directory: URL, blinking: Bool = false) throws -> CGImage {
        let image = try readImage(rawValue, in: directory)
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { throw CocoaError(.coderInvalidValue) }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var pending = [Int]()
        func visit(_ index: Int) {
            let offset = index * 4
            guard pixels[offset + 3] == 255 else { return }
            let brightness = min(pixels[offset], pixels[offset + 1], pixels[offset + 2])
            let background = brightness >= (index / width > 1450 ? 158 : 212)
            if background {
                pixels[offset + 3] = 0
                pending.append(index)
            } else {
                pixels[offset + 3] = 255 - brightness
            }
            for channel in offset...offset + 2 {
                pixels[channel] = background ? 0 : pixels[channel] - brightness
            }
        }
        visit(0)
        for (column, row) in gaps where column < width && row < height {
            visit(row * width + column)
        }
        while let index = pending.popLast() {
            if index >= width { visit(index - width) }
            if index < width * (height - 1) { visit(index + width) }
            if index % width > 0 { visit(index - 1) }
            if index % width < width - 1 { visit(index + 1) }
        }
        if blinking {
            let face = try readImage(rawValue + "-blink", in: directory)
            let eyes: [CGRect] = self == .mini
                ? [CGRect(x: 371, y: 366, width: 62, height: 39), CGRect(x: 468, y: 342, width: 68, height: 43)]
                : [CGRect(x: 385, y: 246, width: 54, height: 31), CGRect(x: 467, y: 221, width: 58, height: 34)]
            for eye in eyes {
                context.addEllipse(in: CGRect(x: eye.minX, y: CGFloat(height) - eye.maxY,
                                              width: eye.width, height: eye.height))
            }
            context.clip()
            let placement = self == .mini ? CGRect(x: 356, y: 276, width: 193, height: 193)
                                          : CGRect(x: 373, y: 166, width: 157, height: 160)
            context.interpolationQuality = .high
            context.draw(face, in: CGRect(x: placement.minX, y: CGFloat(height) - placement.maxY,
                                          width: placement.width, height: placement.height))
        }
        let crop = self == .mini ? CGRect(x: 30, y: 89, width: 885, height: 1488)
                                 : CGRect(x: 23, y: 7, width: 911, height: 1662)
        guard let portrait = context.makeImage()?.cropping(to: crop) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return portrait
    }

    private func dividers(for sheet: String, row: Int) -> (Int, Int) {
        switch (sheet, self) {
        case ("poses", .mini): (row < 430 ? 479 : 525, row < 690 ? 1050 : 1000)
        case ("poses", .full): (row < 890 ? 503 : 550, 1044)
        case ("cozy", .mini): (504, row < 720 ? 1018 : 997)
        case ("cozy", .full): (485, row < 720 ? 1035 : 1001)
        case ("magic", .mini): (542, 1012)
        case ("magic", .full): (550, 1008)
        default: (530, 1024)
        }
    }

    func splitActions(in directory: URL, sheet name: String, poses: [Pose]) throws -> [Pose: CGImage] {
        let sheet = try readImage(rawValue + "-" + name, in: directory)
        let width = sheet.width, height = sheet.height
        guard width == 1536, height == 1024, poses.count == 3 else { throw CocoaError(.fileReadCorruptFile) }
        func makeCanvas() throws -> CGContext {
            guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                         bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { throw CocoaError(.coderInvalidValue) }
            return canvas
        }
        let source = try makeCanvas()
        source.draw(sheet, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let pixels = source.data else { throw CocoaError(.coderInvalidValue) }
        var images: [Pose: CGImage] = [:]
        for (index, pose) in poses.enumerated() {
            let canvas = try makeCanvas()
            guard let output = canvas.data else { throw CocoaError(.coderInvalidValue) }
            var left = width, right = 0, top = height, bottom = 0
            for row in 0..<height {
                let (first, second) = dividers(for: name, row: row)
                let edges = [0, first, second, width]
                for column in edges[index]..<edges[index + 1] {
                    let offset = (row * width + column) * 4
                    guard pixels.load(fromByteOffset: offset + 3, as: UInt8.self) >= 12 else { continue }
                    guard column > edges[index], column < edges[index + 1] - 1 else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    let color = pixels.load(fromByteOffset: offset, as: UInt32.self)
                    output.storeBytes(of: color, toByteOffset: offset, as: UInt32.self)
                    left = min(left, column)
                    right = max(right, column)
                    top = min(top, row)
                    bottom = max(bottom, row)
                }
            }
            guard right > left, bottom > top else { throw CocoaError(.fileReadCorruptFile) }
            let rect = CGRect(x: left - 1, y: top - 1, width: right - left + 3, height: bottom - top + 3)
            images[pose] = canvas.makeImage()?.cropping(to: rect)
        }
        return images
    }
}

@main struct Prepare {
    private static func write(_ image: CGImage, to destination: URL) throws {
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: destination)
    }

    // 菜单图标为 24 点，按两倍分辨率生成，打开菜单时无需解码整张立绘。
    private static func thumbnail(_ image: CGImage) throws -> CGImage {
        let side = 48
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw CocoaError(.coderInvalidValue) }
        let scale = CGFloat(side) / CGFloat(max(image.width, image.height))
        let width = CGFloat(image.width) * scale
        let height = CGFloat(image.height) * scale
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: (CGFloat(side) - width) / 2, y: (CGFloat(side) - height) / 2,
                                       width: width, height: height))
        guard let result = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        return result
    }

    static func main() throws {
        let input = URL(fileURLWithPath: "Assets", isDirectory: true)
        let reviewed = input.appendingPathComponent("Reviewed", isDirectory: true)
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let icons = output.appendingPathComponent("Thumbnails", isDirectory: true)
        try FileManager.default.createDirectory(at: icons, withIntermediateDirectories: true)
        for form in Form.allCases {
            let sheets: [(String, [Pose])] = [
                ("poses", [.wave, .lift, .sleep]),
                ("react", [.heart, .curious, .pout]),
                ("daily", [.read, .tea, .stretch]),
                ("cozy", [.sit, .cuddle, .laptop]),
                ("magic", [.hover, .spell, .nap])
            ]
            var sprites: [Pose: CGImage] = [:]
            for (name, poses) in sheets {
                sprites.merge(try form.splitActions(in: input, sheet: name, poses: poses)) { _, new in new }
            }
            sprites[.idle] = try form.portrait(in: input)
            sprites[.blink] = try form.portrait(in: input, blinking: true)
            let tone = try PortraitTone(standing: sprites[.idle]!)
            for pose in Pose.allCases {
                let name = form.rawValue + "-" + pose.rawValue
                let destination = output.appendingPathComponent(name + ".png")
                // 审核通过的透明成品已校色。保留原始字节，菜单小图也从同一份成品生成。
                let ready = reviewed.appendingPathComponent(name + ".png")
                let useReviewed = FileManager.default.fileExists(atPath: ready.path)
                let image: CGImage
                let strength: Double
                if useReviewed {
                    image = try readImage(name, in: reviewed)
                    strength = 0
                    try FileManager.default.copyItem(at: ready, to: destination)
                } else {
                    let source = try sprites[pose] ?? readImage(name, in: input)
                    let original = pose == .idle || pose == .blink
                    strength = original ? 0 : try tone.strength(for: source)
                    image = original ? source : try tone.render(source, strength: strength)
                    try write(image, to: destination)
                }
                if pose.sleeping || Pose.selectable.contains(pose) {
                    try write(thumbnail(image), to: icons.appendingPathComponent(name + ".png"))
                }
                if pose.airborne {
                    let closed = name + "-closed"
                    let frame = try readImage(closed, in: useReviewed ? reviewed : input)
                    guard frame.width == image.width, frame.height == image.height else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    let target = output.appendingPathComponent(closed + ".png")
                    if useReviewed {
                        try FileManager.default.copyItem(at: reviewed.appendingPathComponent(closed + ".png"), to: target)
                    } else {
                        // 与睁眼帧共用系数，防止眨眼时衣服跟着闪动。
                        try write(tone.render(frame, strength: strength), to: target)
                    }
                }
                print(name, image.width, image.height)
            }
        }
    }
}
