import CoreGraphics
import Foundation
import ImageIO

/// A section's brush stroke, decoded.
///
/// Not in the asset catalog: that keeps every picture it has shown, and these take 14 MB each. They
/// last only as long as a start page shows them, in any number of windows.
final class Stroke {
    let image: CGImage

    private static let shown = NSMapTable<NSString, Stroke>.strongToWeakObjects()

    private init(image: CGImage) { self.image = image }

    /// One that is showing already.
    static func current(_ name: String) -> Stroke? { shown.object(forKey: name as NSString) }

    static func load(_ name: String) async -> Stroke? {
        if let stroke = current(name) { return stroke }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"), let image = await decode(url) else { return nil }
        // Another window may have been faster.
        if let stroke = current(name) { return stroke }
        let stroke = Stroke(image: image)
        shown.setObject(stroke, forKey: name as NSString)
        return stroke
    }

    /// Not on the main thread, which would stall for a moment.
    @concurrent
    private nonisolated static func decode(_ url: URL) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}
