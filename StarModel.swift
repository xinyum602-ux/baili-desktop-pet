import AppKit
import simd

/// 单位半径的五角抱枕。碰撞与着色共用同一个圆角轮廓，角度从正上方逆时针起算。
enum StarModel {
    static func outline(_ theta: Double) -> Double {
        0.812 + 0.188 * asin(0.84 * cos(5 * theta)) / asin(0.84)
    }

    // 在局部空间投影外轮廓，返回支撑距离和接触点的切向偏移。
    // 五个角相同，仅需存一段 72° 的支撑函数。
    private static let supports: [SIMD2<Double>] = (0...144).map { index in
        let direction = Double(index) * .pi / 360
        var best = SIMD2<Double>.zero
        for i in -90...90 {
            let a = Double(i) * .pi / 360
            let length = outline(direction + a)
            let distance = length * cos(a)
            if distance > best.x { best = SIMD2(distance, length * sin(a)) }
        }
        return best
    }

    static func support(_ direction: Double) -> SIMD2<Double> {
        let unit = direction * (360 / .pi)
        let coordinate = unit - floor(unit / 144) * 144
        let i = min(143, max(0, Int(coordinate)))
        let a = supports[i], b = supports[i+1]
        let t = coordinate - Double(i)
        // 支撑距离连续。越过两脚等高的位置时，接触点会从一只脚切换到另一只脚。
        return SIMD2(a.x + (b.x - a.x) * t, t < 0.5 ? a.y : b.y)
    }

    // 将绒布高度场正交投影成法线和材质。只在首次召唤时生成，共用各个入光方向的缓存。
    static let diameter = 192
    private static let directions = 24
    private static let surfaces = makeSurfaces()

    static func image(angle: Double) -> CGImage {
        let turns = angle / (2 * .pi)
        let frame = Int(((turns - floor(turns)) * Double(directions)).rounded()) % directions
        return surfaces[frame]
    }

    private static func height(_ x: Double, _ y: Double) -> Double {
        let r = hypot(x, y)
        let edge = outline(atan2(-x, y))
        let d = max(0, 1 - r / edge)
        // 中央鼓起，靠近五角逐渐减薄，边缘有一圈缝线凹槽。
        let body = 0.27 * (1 - r * r) + 0.25 * sqrt(1 - pow(1 - d, 5))
        return body - 0.014 * exp(-pow((d - 0.106) / 0.026, 2))
    }

    private static func makeSurfaces() -> [CGImage] {
        let n = diameter
        let unit = 2.06 / Double(n)
        let lights = (0..<directions).map { i -> SIMD3<Double> in
            let theta = 0.62 - Double(i) * (2 * .pi / Double(directions))
            return SIMD3(-0.8 * sin(theta), 0.8 * cos(theta), 0.6)
        }
        var images = (0..<directions).map { _ in [UInt32](repeating: 0, count: n * n) }
        var seed: UInt64 = 71
        func noise() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 40) / 16777216 - 0.5
        }
        for row in 0..<n {
            let y = (Double(n-1) / 2 - Double(row)) * unit
            for col in 0..<n {
                let x = (Double(col) - Double(n-1) / 2) * unit
                let a = atan2(-x, y)
                let r = hypot(x, y)
                let edge = outline(a)
                let fuzz = noise()
                let depth = edge - r + 0.014 * fuzz
                let alpha = min(1, max(0, 0.5 + depth / unit))
                guard alpha > 0 else { continue }
                let u = depth / edge
                let dx = height(x-unit, y) - height(x+unit, y)
                let dy = height(x, y-unit) - height(x, y+unit)
                let normal = simd_normalize(SIMD3(dx, dy, 2 * unit))
                let pile = 16 * fuzz + 9 * noise() + 4 * sin(136*x + 47*y + sin(92*y))
                let rim = min(1, max(0, (0.036 - depth) * 80))
                let seam = abs(u - 0.106 + fuzz * 0.016) < 0.014 && cos(60 * a) > -0.32
                let blush = exp(-pow((abs(x)-0.365)/0.117, 2) - pow((y+0.108)/0.068, 2))
                let eye = hypot((abs(x)-0.238)/0.060, (y-0.022)/0.094)
                let smile = hypot(max(0,abs(x)-0.092), y + 0.11 - 4.1 * pow(min(0.092,abs(x)),2))
                let ink = min(1, max(0, max((1-eye) * 6, (0.029-smile)*120)))
                let glint = hypot(abs(x)-0.218, y-0.066) < 0.022
                let stitch = SIMD3<Double>(98, 49, 53) + (pile + 9 * cos(270*y))
                let face = glint ? SIMD3<Double>(255, 244, 213) : stitch
                for i in lights.indices {
                    let f = simd_dot(normal, lights[i])
                    let brightness = max(0, min(1, 0.35 + 0.62*f + 0.065*y - 0.24*exp(-u*22)))
                    var rgb = SIMD3<Double>(194, 101, 38) + SIMD3(102, 154, 108) * brightness
                    rgb += SIMD3(0, 0.1, 1.3) * (28 * exp(-pow((1-brightness)*6,2)))
                    rgb += pile
                    rgb += SIMD3(6, -83, -55) * blush
                    if seam { rgb = rgb * 0.37 + SIMD3(255,245,192) * 0.63 }
                    if ink > 0 { rgb = rgb * (1-ink) + face * ink }
                    rgb = rgb * (1-rim) + SIMD3(105, 56, 49) * rim
                    func byte(_ c: Double) -> UInt32 { UInt32(min(255, max(0, c)) * alpha) }
                    images[i][row*n+col] = byte(rgb.x) | byte(rgb.y) << 8 | byte(rgb.z) << 16 | byte(255) << 24
                }
            }
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        return images.map { rgba in
            let data = rgba.withUnsafeBytes { Data($0) }
            let provider = CGDataProvider(data: data as CFData)!
            return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 4*n,
                           space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        }
    }
}
