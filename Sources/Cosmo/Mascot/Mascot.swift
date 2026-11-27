import AppKit

/// Sprites are 18×15 PNGs in Contents/Resources (`<animal>-<state>.png`); the animal is the Settings pick.
enum MascotState: String, CaseIterable {
    case idle, talk, work, confused, sleep, alert

    static let animals = ["tiger", "cat", "bear", "bunny", "dragon", "duck", "monkey", "mouse", "octopus", "penguin", "pig", "wolf"]
    static var animal: String { UserDefaults.standard.string(forKey: "mascot") ?? "tiger" }

    /// SF Mono mark drawn beside the sprite, not baked into the pixels.
    var mark: String? {
        switch self {
        case .sleep: "z"
        case .alert: "!"
        case .confused: "?"
        case .work: ">_"
        case .idle, .talk: nil
        }
    }

    static let spriteSize = CGSize(width: 18, height: 15)

    var image: NSImage? {
        Bundle.main.url(forResource: "\(Self.animal)-\(rawValue)", withExtension: "png").flatMap(NSImage.init(contentsOf:))
    }

    /// Nearest-neighbour upscale for notification attachments (UNNotificationAttachment needs a file).
    func pngFile(scale: Int) -> URL? {
        let url = URL.cachesDirectory.appending(path: "cosmo-\(Self.animal)-\(rawValue)@\(scale)x.png")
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
