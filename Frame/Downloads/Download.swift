import AppKit
import Observation
import UniformTypeIdentifiers
import WebKit

/// One file being downloaded, or downloaded. WebKit writes it as `name.part` and Frame gives it its
/// name once it is whole, and marks it as coming from the web so that macOS checks it before it
/// first opens. Frame never opens it by itself.
@Observable
final class Download: Identifiable {
    enum State: Equatable {
        case downloading
        case finished
        case failed(String)
        case stopped
    }

    let id = UUID()
    /// What the file is called, or will be.
    private(set) var name: String
    private(set) var state = State.downloading
    private(set) var receivedBytes: Int64 = 0
    /// `nil` when the server doesn't say.
    private(set) var expectedBytes: Int64?
    /// Where it is, once finished.
    private(set) var file: URL?
    /// What was downloaded, and the page it came from.
    let source: URL?
    let page: URL?
    let isPrivate: Bool

    @ObservationIgnored weak var list: DownloadList?
    @ObservationIgnored private var download: WKDownload?
    @ObservationIgnored private let delegate = DownloadDelegate()
    @ObservationIgnored private var partial: URL?
    @ObservationIgnored private var resumeData: Data?
    /// To try again with; a closed tab's is gone.
    @ObservationIgnored private weak var webView: WKWebView?
    @ObservationIgnored private var progressObservation: NSKeyValueObservation?

    init(_ download: WKDownload, page: URL?, isPrivate: Bool) {
        source = download.originalRequest?.url
        self.page = page
        self.isPrivate = isPrivate
        name = DownloadFile.safeName(source?.lastPathComponent)
        webView = download.webView
        delegate.owner = self
        attach(download)
    }

    var fractionCompleted: Double? {
        guard state == .downloading, let expectedBytes, expectedBytes > 0 else { return nil }
        return min(1, Double(receivedBytes) / Double(expectedBytes))
    }

    var canRetry: Bool {
        switch state {
        case .failed, .stopped: webView != nil && (resumeData != nil || source != nil)
        default: false
        }
    }

    /// The finished file is still where Frame put it.
    var fileExists: Bool { file.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    // MARK: Actions

    func stop() {
        guard state == .downloading, let download else { return }
        download.cancel { [weak self] data in
            Task { @MainActor in self?.end(.stopped, resumeData: data) }
        }
    }

    func retry() {
        guard canRetry, let webView else { return }
        state = .downloading
        if let resumeData {
            self.resumeData = nil
            webView.resumeDownload(fromResumeData: resumeData) { [weak self] in self?.attach($0) }
        } else if let source {
            webView.startDownload(using: URLRequest(url: source)) { [weak self] in self?.attach($0) }
        }
    }

    func open() {
        guard let file, fileExists else { NSSound.beep(); return }
        NSWorkspace.shared.open(file)
    }

    func showInFinder() {
        guard let file, fileExists else { NSSound.beep(); return }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }

    /// Stops it if need be, and takes away the unfinished file. A finished one stays.
    func discard() {
        if state == .downloading { download?.cancel(nil) }
        download = nil
        progressObservation = nil
        resumeData = nil
        // At once, even while WebKit still writes to it: the file goes when WebKit lets go of it.
        removePartial()
    }

    // MARK: WebKit

    private func attach(_ download: WKDownload) {
        self.download = download
        download.delegate = delegate
        state = .downloading
        progressObservation = download.progress.observe(\.completedUnitCount, options: [.initial]) { [weak self] progress, _ in
            let received = progress.completedUnitCount
            let expected = progress.totalUnitCount
            Task { @MainActor in
                guard let self, self.state == .downloading else { return }
                self.receivedBytes = received
                if expected > 0 { self.expectedBytes = expected }
            }
        }
    }

    fileprivate func destination(for response: URLResponse, suggestedName: String) -> URL? {
        guard let list else { return nil }
        if response.expectedContentLength > 0 { expectedBytes = response.expectedContentLength }
        let name = DownloadFile.available(
            DownloadFile.safeName(suggestedName), in: list.directory, taken: list.namesInUse(except: self))
        self.name = name
        let partial = list.directory.appending(path: name + "." + DownloadFile.partialExtension)
        self.partial = partial
        return partial
    }

    fileprivate func didFinish() {
        guard let list, let partial else { return end(.failed("Frame couldn’t save the file.")) }
        // Its name may have been taken while it downloaded.
        let name = DownloadFile.available(name, in: list.directory, taken: list.namesInUse(except: self), finishing: true)
        let file = list.directory.appending(path: name)
        do {
            try FileManager.default.moveItem(at: partial, to: file)
        } catch {
            return end(.failed("Frame couldn’t give the file its name."))
        }
        self.name = name
        self.file = file
        self.partial = nil
        markAsDownloaded(file)
        if let expectedBytes { receivedBytes = max(receivedBytes, expectedBytes) }
        end(.finished)
        // Bounces the Downloads stack in the Dock, as Safari does.
        DistributedNotificationCenter.default().post(name: .init("com.apple.DownloadFileFinished"), object: file.path)
    }

    fileprivate func didFail(_ error: any Error, resumeData: Data?) {
        let error = error as NSError
        let isCancelled = error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
        end(isCancelled ? .stopped : .failed(error.localizedDescription), resumeData: resumeData)
    }

    private func end(_ state: State, resumeData: Data? = nil) {
        guard self.state == .downloading else { return }
        self.state = state
        download = nil
        progressObservation = nil
        self.resumeData = resumeData
        // Without a way to carry on, half a file is of no use.
        if state != .finished, resumeData == nil { removePartial() }
    }

    private func removePartial() {
        if let partial { try? FileManager.default.removeItem(at: partial) }
        partial = nil
    }

    /// Gatekeeper checks a file with this mark before it first opens, as it does Safari's. Not where
    /// it came from, for a private window: macOS keeps that in a log of its own.
    private func markAsDownloaded(_ file: URL) {
        var values = URLResourceValues()
        values.quarantineProperties = Self.quarantine(source: source, page: page, isPrivate: isPrivate)
        var file = file
        try? file.setResourceValues(values)
    }
}

extension Download {
    /// What macOS is told about a downloaded file. The addresses go to a log of its own, which
    /// outlives the file.
    nonisolated static func quarantine(source: URL?, page: URL?, isPrivate: Bool) -> [String: Any] {
        var properties: [String: Any] = [
            kLSQuarantineAgentNameKey as String: "Frame",
            kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String,
        ]
        guard !isPrivate else { return properties }
        if let source, source.scheme?.lowercased() == "https" { properties[kLSQuarantineDataURLKey as String] = source }
        if let page { properties[kLSQuarantineOriginURLKey as String] = page }
        return properties
    }
}

/// WebKit holds on to a download's delegate weakly, and wants an `NSObject`.
private final class DownloadDelegate: NSObject, WKDownloadDelegate {
    weak var owner: Download?

    func download(
        _ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String
    ) async -> URL? {
        owner?.destination(for: response, suggestedName: suggestedFilename)
    }

    /// HTTPS only, as for pages.
    func download(
        _ download: WKDownload, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> WKDownload.RedirectPolicy {
        request.url?.scheme?.lowercased() == "https" ? .allow : .cancel
    }

    func downloadDidFinish(_ download: WKDownload) { owner?.didFinish() }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        owner?.didFail(error, resumeData: resumeData)
    }
}

/// The downloads of normal windows, or of one private window: newest first.
@Observable
final class DownloadList {
    private(set) var items: [Download] = []
    /// Where files go.
    let directory: URL

    /// Every list there is, to ask about before quitting.
    private static let all = NSHashTable<DownloadList>.weakObjects()

    /// The user's Downloads folder, which the sandbox lets Frame write to.
    static var downloadsFolder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].resolvingSymlinksInPath()
    }

    init(directory: URL = DownloadList.downloadsFolder) {
        self.directory = directory
        Self.all.add(self)
    }

    var active: [Download] { items.filter { $0.state == .downloading } }

    /// For the rail's ring: how much of what is downloading has arrived, if that is known.
    var fractionCompleted: Double? {
        let active = active
        guard !active.isEmpty else { return nil }
        let expected = active.compactMap(\.expectedBytes).reduce(0, +)
        guard expected > 0, active.allSatisfy({ $0.expectedBytes != nil }) else { return nil }
        return min(1, Double(active.map(\.receivedBytes).reduce(0, +)) / Double(expected))
    }

    static var activeCount: Int { all.allObjects.map(\.active.count).reduce(0, +) }

    /// For quitting: removes what hasn't finished, stopped downloads included. Their files are of no
    /// use once the list that could carry them on is gone.
    static func stopEverything() {
        for list in all.allObjects { for item in list.items { item.discard() } }
    }

    @discardableResult
    func add(_ download: WKDownload, page: URL?, isPrivate: Bool) -> Download {
        let item = Download(download, page: page, isPrivate: isPrivate)
        item.list = self
        items.insert(item, at: 0)
        return item
    }

    func remove(_ item: Download) {
        item.discard()
        items.removeAll { $0 === item }
    }

    /// Everything that isn't downloading. The files stay.
    func clear() {
        for item in items where item.state != .downloading { remove(item) }
    }

    /// Stops what is downloading and empties the list, for a private window that closes. Finished
    /// files stay; unfinished ones go.
    func stopAll() {
        for item in items { item.discard() }
        items = []
    }

    func namesInUse(except item: Download) -> Set<String> {
        Set(active.filter { $0 !== item }.map(\.name))
    }
}
