import AppKit

// 只由资源构建器和测试使用。以立绘自身高度换算线宽，保持透明轮廓和点击区域不变。
extension Form {
    func outlined(_ image: CGImage) throws -> CGImage {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { throw CocoaError(.coderInvalidValue) }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let rgba = data.assumingMemoryBound(to: UInt8.self)
        let width = Double(h) * (self == .mini ? 0.00184 : 0.00154)
        let limit = max(3.1, width * 1.83)
        var distance = [Double](repeating: limit + 1, count: w * h)
        for i in distance.indices {
            let alpha = rgba[4 * i + 3]
            if alpha < 224 {
                distance[i] = alpha < 128 ? -0.5 : Double(alpha) / 255 - 0.5
            }
        }
        // 从透明边界向内传播距离。正反各扫一次，对角以 √2 计。
        for step in [1, -1] {
            let first = step == 1 ? 0 : w * h - 1
            for i in stride(from: first, to: step == 1 ? w * h : -1, by: step) {
                var d = distance[i]
                guard d >= 0.5 else { continue }
                let x = i % w
                if (0..<w).contains(x - step) { d = min(d, distance[i - step] + 1) }
                let row = i - step * w
                if distance.indices.contains(row) {
                    d = min(d, distance[row] + 1)
                    if x > 0 { d = min(d, distance[row - 1] + sqrt(2.0)) }
                    if x + 1 < w { d = min(d, distance[row + 1] + sqrt(2.0)) }
                }
                distance[i] = d
            }
        }

        func smooth(_ low: Double, _ high: Double, _ x: Double) -> Double {
            let t = min(1, max(0, (x - low) / (high - low)))
            return t * t * (3 - 2 * t)
        }

        // 与深紫灰试样共用 #433455 和渐变。柔化黑线，加深浅线，保留半透明发梢。
        let ink: [Double] = [67, 52, 85]
        for i in distance.indices where distance[i] < limit {
            let k = i * 4, d = distance[i], a = Double(rgba[k + 3])
            guard a >= 20 else { continue }
            let scale = 255 / a
            let luma = (Double(rgba[k]) * 0.28 + Double(rgba[k+1]) * 0.56 + Double(rgba[k+2]) * 0.16) * scale
            let edge = (1 - smooth(width - 0.6, width + 0.62, d)) * 0.89
            let dark = (1 - smooth(50, 151, luma)) * (1 - smooth(width + 0.1, limit, d))
            let mix = max(edge, dark * 0.94) * (luma < 55 ? 1 : smooth(27, 158, a))
            let lift = max(-7, (luma - 57) * 0.12) + 9 * dark * (1 - edge)
            for c in 0..<3 {
                let old = Double(rgba[k + c])
                rgba[k + c] = UInt8((old + mix * ((ink[c] + lift) / scale - old)).rounded())
            }
        }
        guard let result = ctx.makeImage() else { throw CocoaError(.coderInvalidValue) }
        return result
    }
}
