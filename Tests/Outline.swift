import AppKit

// 审核稿只允许应用一次统一描边，不能被底稿或二次校色的版本替代。
@main struct OutlineTests {
    static func main() throws {
        let assets = URL(fileURLWithPath: "Assets/Reviewed", isDirectory: true)
        let bundle = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: assets, includingPropertiesForKeys: nil)
        for file in files where file.pathExtension == "png" {
            let name = file.deletingPathExtension().lastPathComponent
            let form = Form(rawValue: String(name.prefix { $0 != "-" }))!
            let original = try readImage(name, in: assets)
            let result = try form.outlined(original)
            let expected = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:])
            let actual = try Data(contentsOf: bundle.appendingPathComponent(file.lastPathComponent))
            precondition(expected == actual, name)

            let a = NSBitmapImageRep(cgImage: original)
            let b = NSBitmapImageRep(cgImage: result)
            precondition(a.pixelsWide == b.pixelsWide && a.pixelsHigh == b.pixelsHigh)
            precondition(a.samplesPerPixel == 4 && b.samplesPerPixel == 4 && a.hasAlpha && b.hasAlpha)
            let before = a.bitmapData!, after = b.bitmapData!
            let strideA = a.bytesPerRow, strideB = b.bytesPerRow
            for y in 0..<a.pixelsHigh {
                for x in 0..<a.pixelsWide {
                    precondition(before[y * strideA + x * 4 + 3] == after[y * strideB + x * 4 + 3], name)
                }
            }
        }
        print("审核稿逐张描边、透明通道及打包比对通过")
    }
}
