import Foundation

/// Offline downloads of original files (MP4/M4V/MOV only — those play without the server).
/// Uses a background URLSession so downloads keep going when the app is closed.
final class DownloadManager: NSObject, URLSessionDownloadDelegate {
    static let shared = DownloadManager()

    enum State: Equatable { case none, downloading(Double), done, unsupported }

    struct Record: Codable {
        var item: PlexItem
        var fileName: String?
        var bytes: Int64?
        var id: String { item.ratingKey }
    }

    private(set) var records: [Record] = [] { didSet { changed() } }
    private(set) var progress: [String: Double] = [:] { didSet { changed() } }
    var lastError: String? { didSet { changed() } }

    private var changePending = false

    /// Tells the screens to redraw, at most a few times a second.
    private func changed() {
        guard !changePending else { return }
        changePending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            self.changePending = false
            NotificationCenter.default.post(name: .downloadsChanged, object: nil)
        }
    }

    private var session: URLSession!
    private var tasks: [String: URLSessionDownloadTask] = [:]

    static var folder: URL {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private static var indexURL: URL { folder.appendingPathComponent("index.json") }

    override init() {
        super.init()
        if let d = try? Data(contentsOf: Self.indexURL),
           let r = try? JSONDecoder().decode([Record].self, from: d) {
            records = r
        }
        let cfg = URLSessionConfiguration.background(withIdentifier: "app.marquee.downloads")
        cfg.sessionSendsLaunchEvents = true
        cfg.isDiscretionary = false
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: .main)
        session.getAllTasks { tasks in
            DispatchQueue.main.async {
                for t in tasks {
                    if let d = t as? URLSessionDownloadTask, let k = t.taskDescription {
                        self.tasks[k] = d
                        if self.progress[k] == nil { self.progress[k] = 0 }
                    }
                }
                // Drop records whose download died while the app was gone.
                self.records.removeAll { $0.fileName == nil && self.tasks[$0.id] == nil }
                self.save()
            }
        }
    }

    static func canDownload(_ item: PlexItem) -> Bool {
        guard let m = item.Media?.first, let p = m.Part?.first, p.key != nil, PlexServer.canDecodeVideo(m) else { return false }
        return ["mp4", "m4v", "mov"].contains((p.container ?? m.container ?? "").lowercased())
    }

    func state(for item: PlexItem) -> State {
        if let p = progress[item.ratingKey] { return .downloading(p) }
        if localURL(for: item.ratingKey) != nil { return .done }
        return Self.canDownload(item) ? .none : .unsupported
    }

    func localURL(for ratingKey: String) -> URL? {
        guard let name = records.first(where: { $0.id == ratingKey })?.fileName else { return nil }
        let u = Self.folder.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    var usedBytes: Int64 {
        records.filter { $0.fileName != nil }.compactMap { $0.bytes }.reduce(0, +)
    }

    func start(_ item: PlexItem, api: PlexServer) {
        guard let url = api.downloadURL(for: item) else { return }
        let k = item.ratingKey
        let t = session.downloadTask(with: url)
        t.taskDescription = k
        tasks[k] = t
        progress[k] = 0
        records.removeAll { $0.id == k }
        records.insert(Record(item: item, fileName: nil, bytes: item.Media?.first?.Part?.first?.size), at: 0)
        save()
        t.resume()
    }

    func cancel(_ ratingKey: String) {
        tasks[ratingKey]?.cancel()
        tasks[ratingKey] = nil
        progress[ratingKey] = nil
        records.removeAll { $0.id == ratingKey && $0.fileName == nil }
        save()
    }

    func delete(_ ratingKey: String) {
        cancel(ratingKey)
        if let name = records.first(where: { $0.id == ratingKey })?.fileName {
            try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(name))
        }
        records.removeAll { $0.id == ratingKey }
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(records) { try? d.write(to: Self.indexURL) }
    }

    // MARK: URLSessionDownloadDelegate (delivered on the main queue)

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let k = downloadTask.taskDescription, totalBytesExpectedToWrite > 0 else { return }
        progress[k] = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let k = downloadTask.taskDescription else { return }
        if let h = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            lastError = "Download failed (HTTP \(h.statusCode))."
            return
        }
        let ext = records.first(where: { $0.id == k })?.item.Media?.first?.Part?.first?.container ?? "mp4"
        let name = "\(k).\(ext)"
        var dest = Self.folder.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.moveItem(at: location, to: dest)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? dest.setResourceValues(values)
            if let i = records.firstIndex(where: { $0.id == k }) {
                records[i].fileName = name
                save()
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let k = task.taskDescription else { return }
        tasks[k] = nil
        progress[k] = nil
        if let error = error, (error as NSError).code != NSURLErrorCancelled {
            lastError = error.localizedDescription
        }
        records.removeAll { $0.id == k && $0.fileName == nil }
        save()
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            AppDelegate.backgroundCompletion?()
            AppDelegate.backgroundCompletion = nil
        }
    }
}
