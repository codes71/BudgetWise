import CryptoKit
import Foundation
import OSLog

struct VoiceModelFile {
    let name: String
    let url: URL
    let bytes: Int64
    let sha256: String
}

enum VoicePackTransferState: Equatable, Sendable {
    case idle
    case downloading(receivedBytes: Int64)
    case verifying(receivedBytes: Int64)
    case ready
    case failed(String)
}

/// Serializes app commands, disk commits and URLSession delegate callbacks on one utility queue.
final class VoiceModelStore: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let backgroundIdentifier = "app.budgetwise.voice-models.v1"
    static let shared: VoiceModelStore = {
        let config = URLSessionConfiguration.background(withIdentifier: backgroundIdentifier)
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        config.timeoutIntervalForResource = 7 * 24 * 3600
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VoiceModels/v1", isDirectory: true)
        return VoiceModelStore(directory: directory, files: files, configuration: config)
    }()

    static let files: [VoiceModelFile] = {
        let freococo = "https://huggingface.co/thura2/freococo-myanmar-asr-onnx/resolve/e5041e673745d9fcd62872710820c22d8ccb9307/"
        let omni = "https://huggingface.co/csukuangfj/sherpa-onnx-omnilingual-asr-1600-languages-1B-ctc-int8-2025-11-12/resolve/17db76eab583b0b868ffb0df104ab879145087e5/"
        return [
            VoiceModelFile(name: "freococo.onnx", url: URL(string: freococo + "freococo.onnx")!, bytes: 78_115_082,
                sha256: "07f445eb6fd7b558e3d59accd8bdbd579f4af13ef15cd2efb8d271eca0209a3c"),
            VoiceModelFile(name: "vocab.json", url: URL(string: freococo + "vocab.json")!, bytes: 60_989,
                sha256: "5154e188dec1e665f0d6411f003ba91bbdf62757f45c5188f39d018e058a4e8e"),
            VoiceModelFile(name: "model.int8.onnx", url: URL(string: omni + "model.int8.onnx")!, bytes: 1_031_628_252,
                sha256: "f7b74c964039162423b83e3fa950ce24810c9a635d9ff8468b5f4d142b7c1e8c"),
            VoiceModelFile(name: "tokens.txt", url: URL(string: omni + "tokens.txt")!, bytes: 86_423,
                sha256: "a7a044c52cb29cbe8b0dc1953e92cefd4ca16b0ed968177b6beab21f9a7d0b31")
        ]
    }()
    static let totalBytes = files.reduce(Int64(0)) { $0 + $1.bytes }
    private static let receipt = "pocket-peek-voice-v1-verified"
    let directory: URL
    private let manifest: [VoiceModelFile]
    private let configuration: URLSessionConfiguration
    private let queue = DispatchQueue(label: "app.budgetwise.voice-downloads", qos: .utility)
    private let logger = Logger(subsystem: "app.budgetwise.ios", category: "voice-download")
    private var session: URLSession?
    private var initialized = false
    private var intent: Intent?
    private var verifiedNames = Set<String>()
    private var received: [String: Int64] = [:]
    private var observers: [UUID: AsyncStream<VoicePackTransferState>.Continuation] = [:]
    private var state: VoicePackTransferState = .idle
    private var loggedBucket = -1
    private var lastProgressUpdate = -Double.infinity
    private var deferredProgress: DispatchWorkItem?
    private var backgroundCompletions: [() -> Void] = []

    private struct Intent: Codable {
        let id: UUID
        let allowCellular: Bool
        var taskIDs: [String: Int] = [:]
        var resumedFiles: Set<String>?
        var failure: String?
    }

    init(directory: URL, files: [VoiceModelFile], configuration: URLSessionConfiguration) {
        self.directory = directory
        self.manifest = files
        self.configuration = configuration
        super.init()
    }

    func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    var isReady: Bool {
        guard (try? String(contentsOf: url("verified.txt"), encoding: .utf8)) == Self.receipt else { return false }
        return manifest.allSatisfy { file in
            let size = try? url(file.name).resourceValues(forKeys: [.fileSizeKey]).fileSize
            return size.map { Int64($0) == file.bytes } ?? false
        }
    }

    func states() -> AsyncStream<VoicePackTransferState> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let id = UUID()
            queue.async {
                self.initializeIfNeeded()
                self.observers[id] = continuation
                continuation.yield(self.state)
            }
            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                self.queue.async { self.observers[id] = nil }
            }
        }
    }

    func startDownload(allowCellular: Bool) {
        queue.async {
            self.initializeIfNeeded()
            if self.isReady { self.publish(.ready); return }
            if let intent = self.intent, intent.failure == nil { return }
            do {
                try self.prepareDirectory()
                let fresh = Intent(id: UUID(), allowCellular: allowCellular)
                try self.persist(fresh)
                self.logger.info("start cellular=\(allowCellular, privacy: .public)")
                try self.prepareTransfer(fresh)
            } catch { self.fail(error) }
        }
    }

    func cancelDownload() {
        queue.async {
            self.initializeIfNeeded()
            do {
                try self.stopTransfer()
                self.publish(self.isReady ? .ready : .idle)
                self.logger.info("cancel")
            } catch { self.fail(error) }
        }
    }

    func remove() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                self.initializeIfNeeded()
                do {
                    try self.stopTransfer()
                    if FileManager.default.fileExists(atPath: self.directory.path) {
                        try FileManager.default.removeItem(at: self.directory)
                    }
                    self.publish(.idle)
                    continuation.resume()
                } catch {
                    self.fail(error)
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    static func handleBackgroundEvents(identifier: String, completionHandler: @escaping () -> Void) {
        guard identifier == backgroundIdentifier else { DispatchQueue.main.async { completionHandler() }; return }
        let store = shared
        store.queue.async {
            store.backgroundCompletions.append(completionHandler)
            store.initializeIfNeeded()
            _ = store.connectedSession()
            store.cancelOrphanedTasks()
        }
    }

    private var intentURL: URL { url("download.json") }

    private func initializeIfNeeded() {
        guard !initialized else { return }
        initialized = true
        do {
            if FileManager.default.fileExists(atPath: intentURL.path) {
                let saved = try JSONDecoder().decode(Intent.self, from: Data(contentsOf: intentURL))
                intent = saved
                if isReady {
                    try clearIntent()
                    publish(.ready)
                    cancelOrphanedTasks()
                } else if let failure = saved.failure {
                    publish(.failed(failure))
                    cancelOrphanedTasks()
                } else {
                    logger.info("restore cellular=\(saved.allowCellular, privacy: .public)")
                    try prepareTransfer(saved)
                }
            } else {
                if isReady { publish(.ready) }
                if FileManager.default.fileExists(atPath: directory.path) { cancelOrphanedTasks() }
            }
        } catch { fail(error) }
    }

    private func prepareDirectory() throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try protect(directory)
        var excluded = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try excluded.setResourceValues(values)
    }

    private func protect(_ file: URL) throws {
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                             ofItemAtPath: file.path)
        #endif
    }

    private func write(_ data: Data, to file: URL) throws {
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file, options: .atomic)
        #endif
    }

    private func persist(_ newIntent: Intent) throws {
        try write(try JSONEncoder().encode(newIntent), to: intentURL)
        intent = newIntent
    }

    private func clearIntent() throws {
        if FileManager.default.fileExists(atPath: intentURL.path) { try FileManager.default.removeItem(at: intentURL) }
        intent = nil
    }

    private func stopTransfer() throws {
        let old = intent
        try clearIntent()
        if let old { cancelTasks(for: old) }
        for file in manifest { discardResumeData(file) }
        verifiedNames.removeAll()
        received.removeAll()
    }

    private func connectedSession() -> URLSession {
        if let session { return session }
        let delegates = OperationQueue()
        delegates.maxConcurrentOperationCount = 1
        delegates.underlyingQueue = queue
        let created = URLSession(configuration: configuration, delegate: self, delegateQueue: delegates)
        session = created
        return created
    }

    private func prepareTransfer(_ saved: Intent) throws {
        verifiedNames.removeAll()
        received.removeAll()
        deferredProgress?.cancel()
        deferredProgress = nil
        loggedBucket = -1
        lastProgressUpdate = -Double.infinity
        let manager = FileManager.default
        if manager.fileExists(atPath: url("verified.txt").path) { try manager.removeItem(at: url("verified.txt")) }
        publish(.downloading(receivedBytes: 0))
        for file in manifest where manager.fileExists(atPath: url(file.name).path) {
            publish(.verifying(receivedBytes: totalReceived))
            if try verified(url(file.name), file: file) {
                try protect(url(file.name))
                verifiedNames.insert(file.name)
            } else { try manager.removeItem(at: url(file.name)) }
        }
        if try finishIfComplete() { return }
        let session = connectedSession()
        session.getAllTasks { tasks in
            self.queue.async {
                guard self.intent?.id == saved.id, self.intent?.failure == nil else { return }
                do { try self.reconcile(tasks, session: session, saved: saved) }
                catch { self.fail(error) }
            }
        }
    }

    private func reconcile(_ tasks: [URLSessionTask], session: URLSession, saved: Intent) throws {
        guard var current = intent else { return }
        var active = Set<String>()
        for task in tasks {
            guard let file = matching(task, intent: current), !verifiedNames.contains(file.name),
                  task.state != .canceling, active.insert(file.name).inserted else { task.cancel(); continue }
            received[file.name] = min(file.bytes, max(received[file.name] ?? 0, task.countOfBytesReceived))
            if task.state == .suspended { task.resume() }
        }
        let missing = manifest.filter { !verifiedNames.contains($0.name) && !active.contains($0.name) }
        if !missing.isEmpty {
            // Existing resumed partials occupy daemon-managed space. Their path is deliberately opaque.
            let remaining = manifest.filter { !FileManager.default.fileExists(atPath: resumeURL($0, cellular: saved.allowCellular).path) }
                .reduce(Int64(0)) { $0 + (verifiedNames.contains($1.name) ? 0 : $1.bytes - (received[$1.name] ?? 0)) }
            let available = try directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                .volumeAvailableCapacityForImportantUsage ?? 0
            guard available > remaining + 200_000_000 else { throw VoiceFailure.notEnoughStorage }
        }
        for file in missing { try schedule(file, session: session, current: &current, mayResume: true) }
        reportProgress(force: true)
    }

    private func resumeURL(_ file: VoiceModelFile, cellular: Bool) -> URL {
        let key = file.url.absoluteString + "/" + file.sha256 + (cellular ? "/mobile" : "/wifi")
        let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return url("resume-" + hash)
    }

    private func discardResumeData(_ file: VoiceModelFile) {
        for cellular in [true, false] { try? FileManager.default.removeItem(at: resumeURL(file, cellular: cellular)) }
    }

    private func schedule(_ file: VoiceModelFile, session: URLSession, current: inout Intent, mayResume: Bool) throws {
        let task: URLSessionDownloadTask
        var resumed = current.resumedFiles ?? []
        if mayResume, let data = try? Data(contentsOf: resumeURL(file, cellular: current.allowCellular)), !data.isEmpty {
            task = session.downloadTask(withResumeData: data)
            resumed.insert(file.name)
        } else {
            var request = URLRequest(url: file.url)
            request.allowsCellularAccess = current.allowCellular
            request.allowsExpensiveNetworkAccess = current.allowCellular
            task = session.downloadTask(with: request)
            resumed.remove(file.name)
        }
        current.resumedFiles = resumed
        task.taskDescription = current.id.uuidString + "/" + file.name
        current.taskIDs[file.name] = task.taskIdentifier
        do { try persist(current) } catch { task.cancel(); throw error }
        task.resume()
    }

    private func matching(_ task: URLSessionTask, intent: Intent) -> VoiceModelFile? {
        // Background redirects and resumed downloads may expose the CDN URL. Task IDs are scoped to
        // this private session. The journal is committed before resume; the description guards retries.
        manifest.first { file in
            intent.taskIDs[file.name] == task.taskIdentifier &&
            (task.taskDescription == nil || task.taskDescription == intent.id.uuidString + "/" + file.name)
        }
    }

    private func cancelOrphanedTasks() {
        connectedSession().getAllTasks { tasks in
            self.queue.async {
                for task in tasks {
                    if let current = self.intent, current.failure == nil, self.matching(task, intent: current) != nil { continue }
                    task.cancel()
                }
            }
        }
    }

    private func cancelTasks(for old: Intent) {
        connectedSession().getAllTasks { tasks in
            for task in tasks where self.matching(task, intent: old) != nil { task.cancel() }
        }
    }

    private var totalReceived: Int64 {
        manifest.reduce(Int64(0)) { sum, file in
            sum + (verifiedNames.contains(file.name) ? file.bytes : (received[file.name] ?? 0))
        }
    }

    private func reportProgress(force: Bool = false) {
        let bytes = totalReceived
        let total = manifest.reduce(Int64(0)) { $0 + $1.bytes }
        let bucket = total > 0 ? Int(bytes * 10 / total) : 0
        if bucket != loggedBucket {
            loggedBucket = bucket
            logger.info("progress percent=\(bucket * 10, privacy: .public)")
        }
        let now = ProcessInfo.processInfo.systemUptime
        let firstBytes = state == .downloading(receivedBytes: 0) && bytes > 0
        if force || firstBytes || now - lastProgressUpdate >= 0.1 {
            deferredProgress?.cancel()
            deferredProgress = nil
            lastProgressUpdate = now
            publish(.downloading(receivedBytes: bytes))
        } else if deferredProgress == nil, let id = intent?.id {
            let update = DispatchWorkItem { [weak self] in
                guard let self, self.intent?.id == id, self.intent?.failure == nil else { return }
                self.reportProgress(force: true)
            }
            deferredProgress = update
            queue.asyncAfter(deadline: .now() + 0.1, execute: update)
        }
    }

    private func publish(_ value: VoicePackTransferState) {
        state = value
        for continuation in observers.values { continuation.yield(value) }
    }

    @discardableResult private func finishIfComplete() throws -> Bool {
        guard verifiedNames.count == manifest.count else { return false }
        try write(Data(Self.receipt.utf8), to: url("verified.txt"))
        try clearIntent()
        for file in manifest { discardResumeData(file) }
        publish(.ready)
        logger.info("ready")
        return true
    }

    private func fail(_ error: Error) {
        let ns = error as NSError
        let code: String
        let message: String
        if let reason = error as? VoiceFailure {
            message = reason.localizedDescription
            code = String(describing: reason)
        } else {
            code = "system-" + String(ns.code)
            message = VoiceFailure.downloadFailed.localizedDescription + " (" + String(ns.code) + ")"
        }
        logger.error("failed code=\(code, privacy: .public)")
        if var current = intent, current.failure == nil {
            current.failure = message
            intent = current
            try? persist(current)
            cancelTasks(for: current)
        }
        publish(.failed(message))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let intent, intent.failure == nil, let file = matching(downloadTask, intent: intent) else { return }
        received[file.name] = min(file.bytes, max(0, totalBytesWritten))
        reportProgress()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let intent, intent.failure == nil, let file = matching(downloadTask, intent: intent) else { return }
        do {
            guard let response = downloadTask.response as? HTTPURLResponse,
                  response.statusCode == 200 || (response.statusCode == 206 && intent.resumedFiles?.contains(file.name) == true),
                  response.url?.scheme == file.url.scheme else {
                if try restartResumedFile(file, session: session, current: intent) { return }
                throw VoiceFailure.downloadFailed
            }
            received[file.name] = file.bytes
            publish(.verifying(receivedBytes: totalReceived))
            logger.info("verifying file=\(file.name, privacy: .public)")
            guard try verified(location, file: file) else {
                discardResumeData(file)
                if try restartResumedFile(file, session: session, current: intent) { return }
                throw VoiceFailure.invalidModel
            }
            let target = url(file.name)
            let manager = FileManager.default
            if manager.fileExists(atPath: target.path) { try manager.removeItem(at: target) }
            try protect(location)
            try manager.moveItem(at: location, to: target)
            discardResumeData(file)
            verifiedNames.insert(file.name)
            if try !finishIfComplete() { reportProgress(force: true) }
        } catch { fail(error) }
    }

    private func restartResumedFile(_ file: VoiceModelFile, session: URLSession, current: Intent) throws -> Bool {
        guard current.resumedFiles?.contains(file.name) == true else { return false }
        discardResumeData(file)
        received[file.name] = 0
        logger.info("restart expired partial")
        var fresh = current
        try schedule(file, session: session, current: &fresh, mayResume: false)
        reportProgress(force: true)
        return true
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let intent, intent.failure == nil, let file = matching(task, intent: intent),
              !verifiedNames.contains(file.name) else { return }
        if let error {
            do {
                if try restartResumedFile(file, session: session, current: intent) { return }
                if let partial = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
                    try? write(partial, to: resumeURL(file, cellular: intent.allowCellular))
                }
                fail(error)
            } catch { fail(error) }
        } else { fail(VoiceFailure.downloadFailed) }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        // UIKit supplies each wake's handler before its delivery batch. A foreground-only drain
        // must never be retained to acknowledge a later wake before its own events finish.
        let handlers = backgroundCompletions
        backgroundCompletions.removeAll()
        DispatchQueue.main.async { handlers.forEach { $0() } }
    }

    private func verified(_ url: URL, file: VoiceModelFile) throws -> Bool {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, Int64(size) == file.bytes else { return false }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 1_048_576), !data.isEmpty { hash.update(data: data) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined() == file.sha256
    }
}
