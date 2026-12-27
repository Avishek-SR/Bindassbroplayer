import Foundation
import Combine

struct BatchDownloadRequest {
    let key: String
    let title: String
    let subtitle: String
    let streamUrl: String
    let subFolder: String
    let ext: String
}

/// Background URLSession video downloader storing files inside Documents/BindaasBroPlayer
/// so downloaded Movies & Episodes appear in the iOS Files app and play offline.
final class VideoDownloadManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    @Published private(set) var tasks: [String: DownloadTaskInfo] = [:]

    private let fm = FileManager.default
    private let indexFile: URL
    private let downloadsRoot: URL
    private let stateLock = NSLock()
    private var activeTaskKeys: [Int: String] = [:]
    private var nextTaskId: Int64 = 1
    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.background(withIdentifier: "com.bindaas.broplayer.downloads")
        cfg.isDiscretionary = false
        cfg.sessionSendsLaunchEvents = true
        cfg.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }()

    override init() {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
        downloadsRoot = docs.appendingPathComponent("BindaasBroPlayer", isDirectory: true)
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? docs
        let supportDir = appSupport.appendingPathComponent("BindaasBroPlayer", isDirectory: true)
        try? fm.createDirectory(at: downloadsRoot, withIntermediateDirectories: true)
        try? fm.createDirectory(at: supportDir, withIntermediateDirectories: true)
        indexFile = supportDir.appendingPathComponent("downloads_index.json")
        super.init()
        loadPersistedTasks()
        // Touch session so pending background events reconnect
        _ = session
    }

    @discardableResult
    func enqueueDownload(
        key: String,
        title: String,
        subtitle: String,
        streamUrl: String,
        subFolder: String,
        ext: String,
        settings: AppSettings
    ) -> Bool {
        guard let url = URL(string: streamUrl), !streamUrl.isEmpty else { return false }
        stateLock.lock()
        if let existing = tasks[key], existing.isActive || existing.isCompleted {
            stateLock.unlock()
            return false
        }
        let taskId = nextTaskId
        nextTaskId += 1
        stateLock.unlock()

        let cleanExt = ext.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .nonEmptyOr("mp4")
        let safeTitle = OrderHelpers.sanitizeFileName(title, maxLen: 80, fallback: "video")
        let fileName = safeTitle.lowercased().hasSuffix(".\(cleanExt.lowercased())") ? safeTitle : "\(safeTitle).\(cleanExt)"
        let cleanFolder = subFolder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let relativePath = cleanFolder.isEmpty ? fileName : "\(cleanFolder)/\(fileName)"

        var req = URLRequest(url: url)
        for (k, v) in NetworkClient.buildIptvHeaders(settings: settings) {
            req.setValue(v, forHTTPHeaderField: k)
        }

        let dlTask = session.downloadTask(with: req)
        let info = DownloadTaskInfo(
            key: key,
            taskId: taskId,
            title: title,
            subtitle: subtitle,
            streamUrl: streamUrl,
            fileName: fileName,
            relativePath: relativePath,
            status: 1,
            bytesDownloaded: 0,
            bytesTotal: 0,
            localFileUrl: "",
            speedBytesPerSec: 0,
            lastUpdatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )

        stateLock.lock()
        activeTaskKeys[dlTask.taskIdentifier] = key
        var updated = tasks
        updated[key] = info
        stateLock.unlock()

        DispatchQueue.main.async {
            self.tasks = updated
            self.persistTasks()
        }
        dlTask.taskDescription = key
        dlTask.resume()
        return true
    }

    func enqueueBatchDownloads(_ items: [BatchDownloadRequest], settings: AppSettings) -> Int {
        var added = 0
        for item in items {
            if enqueueDownload(
                key: item.key,
                title: item.title,
                subtitle: item.subtitle,
                streamUrl: item.streamUrl,
                subFolder: item.subFolder,
                ext: item.ext,
                settings: settings
            ) {
                added += 1
            }
        }
        return added
    }

    func removeDownload(key: String) {
        session.getTasksWithCompletionHandler { [weak self] _, _, downloadTasks in
            for t in downloadTasks where t.taskDescription == key {
                t.cancel()
            }
            guard let self = self else { return }
            self.stateLock.lock()
            let existing = self.tasks[key]
            var updated = self.tasks
            updated.removeValue(forKey: key)
            self.stateLock.unlock()

            if let local = existing?.localFileUrl, let fileUrl = URL(string: local), fileUrl.isFileURL {
                try? self.fm.removeItem(at: fileUrl)
            }
            DispatchQueue.main.async {
                self.tasks = updated
                self.persistTasks()
            }
        }
    }

    func clearFinished() {
        stateLock.lock()
        let updated = tasks.filter { $0.value.isActive }
        stateLock.unlock()
        DispatchQueue.main.async {
            self.tasks = updated
            self.persistTasks()
        }
    }

    func localFileIfExists(for task: DownloadTaskInfo) -> URL? {
        if let url = URL(string: task.localFileUrl), url.isFileURL, fm.fileExists(atPath: url.path) {
            return url
        }
        if !task.relativePath.isEmpty {
            let candidate = downloadsRoot.appendingPathComponent(task.relativePath)
            if fm.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    // MARK: - URLSessionDownloadDelegate

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let key = resolveKey(for: downloadTask) else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        stateLock.lock()
        guard var info = tasks[key] else {
            stateLock.unlock()
            return
        }
        let dtMs = max(250, nowMs - info.lastUpdatedAtMs)
        // Throttle UI updates slightly to avoid spamming SwiftUI
        if info.status == 2 && dtMs < 400 && totalBytesWritten != totalBytesExpectedToWrite {
            stateLock.unlock()
            return
        }
        let deltaBytes = max(0, totalBytesWritten - info.bytesDownloaded)
        let speed = (deltaBytes * 1000) / dtMs
        info.status = 2
        info.bytesDownloaded = totalBytesWritten
        info.bytesTotal = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : info.bytesTotal
        info.speedBytesPerSec = speed
        info.lastUpdatedAtMs = nowMs
        var updated = tasks
        updated[key] = info
        stateLock.unlock()

        DispatchQueue.main.async {
            self.tasks = updated
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let key = resolveKey(for: downloadTask) else { return }

        stateLock.lock()
        guard var info = tasks[key] else {
            stateLock.unlock()
            return
        }
        stateLock.unlock()

        let destUrl = downloadsRoot.appendingPathComponent(info.relativePath.nonEmptyOr(info.fileName))
        let parentDir = destUrl.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
            if fm.fileExists(atPath: destUrl.path) {
                try fm.removeItem(at: destUrl)
            }
            try fm.moveItem(at: location, to: destUrl)
            let attrs = try? fm.attributesOfItem(atPath: destUrl.path)
            let size = (attrs?[.size] as? Int64) ?? info.bytesTotal
            info.status = 8
            info.bytesDownloaded = size
            info.bytesTotal = size
            info.speedBytesPerSec = 0
            info.localFileUrl = destUrl.absoluteString
            info.lastUpdatedAtMs = Int64(Date().timeIntervalSince1970 * 1000)
        } catch {
            info.status = 16
            info.speedBytesPerSec = 0
        }

        stateLock.lock()
        activeTaskKeys.removeValue(forKey: downloadTask.taskIdentifier)
        var updated = tasks
        updated[key] = info
        stateLock.unlock()

        DispatchQueue.main.async {
            self.tasks = updated
            self.persistTasks()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error, let key = task.taskDescription ?? activeTaskKeys[task.taskIdentifier] else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        stateLock.lock()
        activeTaskKeys.removeValue(forKey: task.taskIdentifier)
        guard var info = tasks[key], !info.isCompleted else {
            stateLock.unlock()
            return
        }
        info.status = 16
        info.speedBytesPerSec = 0
        var updated = tasks
        updated[key] = info
        stateLock.unlock()

        DispatchQueue.main.async {
            self.tasks = updated
            self.persistTasks()
        }
    }

    private func resolveKey(for task: URLSessionDownloadTask) -> String? {
        if let desc = task.taskDescription, !desc.isEmpty { return desc }
        stateLock.lock()
        defer { stateLock.unlock() }
        return activeTaskKeys[task.taskIdentifier]
    }

    private func persistTasks() {
        let list = Array(tasks.values)
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: indexFile, options: .atomic)
        }
    }

    private func loadPersistedTasks() {
        guard let data = try? Data(contentsOf: indexFile),
              let list = try? JSONDecoder().decode([DownloadTaskInfo].self, from: data) else {
            return
        }
        var map: [String: DownloadTaskInfo] = [:]
        var maxId: Int64 = 0
        for var item in list {
            if item.isCompleted, localFileIfExists(for: item) == nil {
                continue
            }
            if item.isActive {
                // Will be refreshed if background session still owns it
                item.speedBytesPerSec = 0
            }
            map[item.key] = item
            maxId = max(maxId, item.taskId)
        }
        nextTaskId = maxId + 1
        tasks = map
    }
}
