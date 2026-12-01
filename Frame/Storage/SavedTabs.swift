import CoreGraphics
import Foundation
import ImageIO
import Observation
import OSLog
import UniformTypeIdentifiers

/// A page the user kept in a section, which its start page shows.
nonisolated struct SavedTab: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let url: URL
    var title: String
    let date: Date
    /// A PNG that Frame made.
    var icon: Data?

    /// The part of an address that is kept, or `nil` for one that can't be opened again later.
    static func address(_ url: URL?) -> URL? {
        guard let url, url.scheme?.lowercased() == "https", url.asciiHost?.isEmpty == false,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
        components.user = nil
        components.password = nil
        return components.url
    }
}

/// The pages kept in each section. All windows share them.
@Observable
final class SavedTabs {
    static let shared = SavedTabs(file: .applicationSupportDirectory.appending(path: "Frame/SavedTabs.plist"))

    /// Of each section, oldest first.
    private var sections: [[SavedTab]]
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var icons: [SavedTab.ID: SavedIcon] = [:]

    private struct Contents: Codable { var sections: [[SavedTab]] }

    init(file: URL) {
        self.file = file
        sections = Self.read(file)
        while sections.count < TabSection.count { sections.append([]) }
    }

    // MARK: Reading

    subscript(section: TabSection) -> [SavedTab] { sections[section.number - 1] }

    func find(_ url: URL?, in section: TabSection) -> SavedTab? {
        guard let address = SavedTab.address(url) else { return nil }
        return self[section].first { $0.url == address }
    }

    func icon(of tab: SavedTab) -> SavedIcon? {
        if let icon = icons[tab.id] { return icon }
        let icon = tab.icon.flatMap(SavedIcon.init)
        icons[tab.id] = icon
        return icon
    }

    // MARK: Changing

    func save(_ url: URL?, title: String, icon: CGImage?, in section: TabSection, on date: Date = .now) {
        guard let address = SavedTab.address(url), find(address, in: section) == nil else { return }
        sections[section.number - 1].append(
            SavedTab(id: UUID(), url: address, title: title, date: date, icon: icon.flatMap(SavedIcon.data)))
        write()
    }

    /// Fills in what the page hadn't shown yet when it was saved.
    func complete(_ url: URL?, title: String, icon: CGImage?, in section: TabSection) {
        guard let saved = find(url, in: section), let index = self[section].firstIndex(of: saved) else { return }
        var completed = saved
        if saved.title == saved.url.displayHost, !title.isEmpty { completed.title = title }
        if saved.icon == nil { completed.icon = icon.flatMap(SavedIcon.data) }
        guard completed != saved else { return }
        sections[section.number - 1][index] = completed
        write()
    }

    func remove(_ tab: SavedTab, from section: TabSection) {
        sections[section.number - 1].removeAll { $0.id == tab.id }
        icons[tab.id] = nil
        write()
    }

    /// To the end of another section, which may have the same page already.
    func move(_ tab: SavedTab, from source: TabSection, to destination: TabSection) {
        guard source !== destination, let tab = self[source].first(where: { $0.id == tab.id }) else { return }
        sections[source.number - 1].removeAll { $0.id == tab.id }
        if find(tab.url, in: destination) == nil { sections[destination.number - 1].append(tab) }
        write()
    }

    // MARK: File

    private static func read(_ file: URL) -> [[SavedTab]] {
        do {
            return try PropertyListDecoder().decode(Contents.self, from: Data(contentsOf: file)).sections
        } catch CocoaError.fileReadNoSuchFile {
            return []
        } catch {
            // Out of the way, rather than overwritten by the next change.
            Logger.savedTabs.error("Can't read the saved tabs: \(error)")
            let copy = file.deletingPathExtension().lastPathComponent + " \(Int(Date.now.timeIntervalSince1970))"
            try? FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent().appending(path: copy + ".plist"))
            return []
        }
    }

    private func write() {
        do {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(Contents(sections: sections)).write(to: file, options: .atomic)
        } catch {
            Logger.savedTabs.error("Can't keep the saved tabs: \(error)")
        }
    }
}

private extension Logger {
    nonisolated static let savedTabs = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Frame", category: "Saved tabs")
}

/// A saved tab's icon, with its colour.
nonisolated struct SavedIcon {
    let image: CGImage
    /// Of its colourful parts, 0 to 1.
    let hue: Double
    let saturation: Double

    init?(_ data: Data) {
        guard let image = FaviconLoader.decode(data) else { return nil }
        self.image = image
        (hue, saturation) = Self.color(of: image)
    }

    static func data(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// The average, in which grey counts for little.
    private static func color(of image: CGImage) -> (hue: Double, saturation: Double) {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard isDrawn else { return (0, 0) }
        var sum = (red: 0.0, green: 0.0, blue: 0.0), weights = 0.0
        for start in stride(from: 0, to: pixels.count, by: 4) {
            let color = (Double(pixels[start]), Double(pixels[start + 1]), Double(pixels[start + 2]))
            let weight = max(color.0, color.1, color.2) - min(color.0, color.1, color.2)
            sum = (sum.red + color.0 * weight, sum.green + color.1 * weight, sum.blue + color.2 * weight)
            weights += weight
        }
        let coverage = weights / Double(side * side) / 255
        guard coverage > 0.02 else { return (0, 0) }
        let highest = max(sum.red, sum.green, sum.blue), range = highest - min(sum.red, sum.green, sum.blue)
        guard range > 0 else { return (0, 0) }
        let sector = highest == sum.red ? (sum.green - sum.blue) / range
            : highest == sum.green ? 2 + (sum.blue - sum.red) / range : 4 + (sum.red - sum.green) / range
        return ((sector / 6 + 1).truncatingRemainder(dividingBy: 1), range / highest)
    }
}
