import AVFoundation
import ImageIO
import SwiftUI

/// The cover picture inside a music file, read once at the size it is shown.
enum Artwork {
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 600
        return cache
    }()
    /// Files without a picture, so they are not opened again.
    private static var without = Set<String>()

    private static func key(_ path: String, _ pixels: Int) -> NSString { "\(pixels)|\(path)" as NSString }

    /// Rows, cards, and the full player.
    static func pixels(for size: CGFloat) -> Int { size > 240 ? 1024 : size > 64 ? 480 : 128 }

    static func cached(_ path: String, pixels: Int) -> CGImage? { cache.object(forKey: key(path, pixels)) }

    static func load(_ path: String, pixels: Int) async -> CGImage? {
        if let saved = cached(path, pixels: pixels) { return saved }
        guard !without.contains(path) else { return nil }
        // A row that scrolls past quickly never opens its file.
        try? await Task.sleep(for: .milliseconds(60))
        guard !Task.isCancelled else { return nil }
        let image = await Task.detached(priority: .utility) { await read(path, pixels: pixels) }.value
        if let image { cache.setObject(image, forKey: key(path, pixels)) } else { without.insert(path) }
        return image
    }

    nonisolated static func read(_ path: String, pixels: Int) async -> CGImage? {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        guard let items = try? await asset.load(.commonMetadata),
              let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierArtwork).first,
              let data = try? await item.load(.dataValue),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            // Wide pictures are cut to a square, so ask for a little more.
            kCGImageSourceThumbnailMaxPixelSize: pixels * 16 / 9,
        ] as CFDictionary)
    }
}

/// Covers of songs that are not on this Mac, made small away from the main thread and kept, so scrolling back does not load them again.
enum WebArtwork {
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 200_000_000
        return cache
    }()

    private static func key(_ url: URL, _ pixels: Int) -> NSString { "\(pixels)|\(url.absoluteString)" as NSString }

    static func cached(_ url: URL, pixels: Int) -> CGImage? { cache.object(forKey: key(url, pixels)) }

    static func load(_ url: URL, pixels: Int) async -> CGImage? {
        if let saved = cached(url, pixels: pixels) { return saved }
        guard let image = await read(url, pixels: pixels) else { return nil }
        cache.setObject(image, forKey: key(url, pixels), cost: image.bytesPerRow * image.height)
        return image
    }

    @concurrent nonisolated private static func read(_ url: URL, pixels: Int) async -> CGImage? {
        guard let (data, _) = try? await URLSession.shared.data(from: url), !Task.isCancelled,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let size = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = size[kCGImagePropertyPixelWidth] as? Int, let height = size[kCGImagePropertyPixelHeight] as? Int, min(width, height) > 0 else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            // Wide pictures are cut to a square, so the short side counts.
            kCGImageSourceThumbnailMaxPixelSize: pixels * max(width, height) / min(width, height),
        ] as CFDictionary)
    }
}

/// A track's cover: the picture in the file, or a drawing made from its title when there is none.
struct Cover: View {
    let path: String
    let title: String
    let size: CGFloat
    @State private var image: CGImage?

    init(track: Track, size: CGFloat = 40) { self.init(path: track.path, title: track.title, size: size) }
    init(path: String, title: String, size: CGFloat) { self.path = path; self.title = title; self.size = size }

    private var pixels: Int { Artwork.pixels(for: size) }
    private var radius: CGFloat { size > 240 ? Space.xl : size > 64 ? Space.md : size > 44 ? Space.sm : Space.sm * 0.75 }

    var body: some View {
        ZStack {
            if let image = image ?? Artwork.cached(path, pixels: pixels) ?? (pixels > 480 ? Artwork.cached(path, pixels: 480) ?? Artwork.cached(path, pixels: 128) : nil) {
                Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fill)
            } else {
                DrawnCover(title: title, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: radius))
        .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(.white.opacity(0.18), lineWidth: 1) }
        .accessibilityHidden(true)
        .task(id: path) { image = await Artwork.load(path, pixels: pixels) }
    }

}

/// A picture made from a title, for a song without a cover.
struct DrawnCover: View {
    let title: String
    let size: CGFloat
    var body: some View {
        let n = title.utf8.reduce(0) { ($0 * 31 + Int($1)) % 997 }
        let colors = [StudioStyle.rose, StudioStyle.sky, StudioStyle.gold, StudioStyle.aqua, StudioStyle.lilac]
        Canvas { ctx, s in
            let gradient = Gradient(colors: [colors[n % 5], colors[(n + 1) % 5]])
            ctx.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: s.width, y: s.height)))
            ctx.translateBy(x: size * CGFloat(n % 7) / 7, y: size * 0.65)
            ctx.rotate(by: .degrees(Double(n % 180)))
            for i in 1...10 {
                let d = size * CGFloat(i) * 0.15
                ctx.stroke(Path(ellipseIn: CGRect(x: -d / 2, y: -d / 3, width: d, height: d * 0.66)), with: .color(StudioStyle.ink.opacity(0.85)), lineWidth: size * 0.035)
            }
        }
    }
}
