import AppKit

/// Tiger only in the MVP. Sprites are 18×15 PNGs in Contents/Resources (`tiger-<state>.png`).
enum MascotState: String, CaseIterable {
    case idle, talk, sleep, alert

    /// SF Mono mark drawn beside the sprite, not baked into the pixels.
    var mark: String? {
        switch self {
        case .sleep: "z"
        case .alert: "!"
        case .idle, .talk: nil
        }
    }

    static let spriteSize = CGSize(width: 18, height: 15)

    var image: NSImage? {
        Bundle.main.url(forResource: "tiger-\(rawValue)", withExtension: "png").flatMap(NSImage.init(contentsOf:))
    }

    /// Nearest-neighbour upscale for notification attachments (UNNotificationAttachment needs a file).
    func pngFile(scale: Int) -> URL? {
        let url = URL.cachesDirectory.appending(path: "cosmo-tiger-\(rawValue)@\(scale)x.png")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        guard let src = image?.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(data: nil, width: src.width * scale, height: src.height * scale, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .none
        ctx.draw(src, in: CGRect(x: 0, y: 0, width: src.width * scale, height: src.height * scale))
        guard let out = ctx.makeImage(),
              let data = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]) else { return nil }
        try? data.write(to: url)
        return url
    }
}
