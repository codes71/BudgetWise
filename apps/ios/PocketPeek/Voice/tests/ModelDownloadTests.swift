import CryptoKit
import Foundation

private struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

@main
private enum ModelDownloadTests {
    static func main() async {
        do {
            try await run()
        } catch {
            FileHandle.standardError.write(Data(("Download checks failed: " + error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }

    private static func run() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let server = URL(string: CommandLine.arguments[2])!
        let contents = Data(repeating: 65, count: 262_144)
        let digest = SHA256.hash(data: contents).map { String(format: "%02x", $0) }.joined()

        func file(_ name: String) -> VoiceModelFile {
            VoiceModelFile(name: name + ".onnx", url: server.appendingPathComponent(name),
                           bytes: Int64(contents.count), sha256: digest)
        }

        func store(_ folder: String, _ names: [String]) -> VoiceModelStore {
            VoiceModelStore(directory: root.appendingPathComponent(folder, isDirectory: true),
                            files: names.map(file), configuration: .ephemeral)
        }

        let interrupted = store("relaunch", ["relaunch"])
        if CommandLine.arguments.contains("--interrupt") {
            let updates = interrupted.states()
            interrupted.startDownload(allowCellular: false)
            for await state in updates {
                if case .downloading(let received) = state, received > 0, received < contents.count {
                    guard !interrupted.isReady else { throw Failure("Interrupted pack is unexpectedly ready") }
                    return  // Exit the process with a real transfer and the durable intent still active.
                }
                if case .failed(let reason) = state { throw Failure("Interrupted fixture failed: " + reason) }
                if case .ready = state { throw Failure("Server completed the gated transfer too soon") }
            }
            throw Failure("No transfer to interrupt")
        }

        // Attaching an observer in this fresh process must recover the intent without tapping Download.
        for await state in interrupted.states() {
            if case .ready = state { break }
            if case .idle = state { throw Failure("Reopening lost the active download intent") }
            if case .failed(let reason) = state { throw Failure("Relaunch recovery failed: " + reason) }
        }
        guard interrupted.isReady, try Data(contentsOf: interrupted.url("relaunch.onnx")) == contents else {
            throw Failure("Reopened store did not finish the interrupted pack")
        }
        print("PASS  Fresh process recovers an interrupted intent and completes the pack")

        // Hold the first download at 64 KiB. One other file is already intact locally.
        let progress = store("progress", ["slow", "reuse"])
        try FileManager.default.createDirectory(at: root.appendingPathComponent("progress"), withIntermediateDirectories: true)
        try contents.write(to: progress.url("reuse.onnx"))
        var sawPartial = false
        var verified = false
        let updates = progress.states()
        progress.startDownload(allowCellular: false)
        for await state in updates {
            switch state {
            case .downloading(let received) where received > 0 && received % Int64(contents.count) != 0:
                if !sawPartial {
                    guard !progress.isReady else { throw Failure("Pack marked ready before the response completed") }
                    sawPartial = true
                    try Data().write(to: root.appendingPathComponent("release-slow"))
                }
            case .ready: verified = true
            case .failed(let reason): throw Failure("Fixture download failed: " + reason)
            default: break
            }
            if verified { break }
        }
        guard sawPartial, verified, progress.isReady else { throw Failure("Missing partial or ready transition") }
        guard try Data(contentsOf: progress.url("slow.onnx")) == contents else { throw Failure("Installed bytes differ") }
        guard !FileManager.default.fileExists(atPath: root.appendingPathComponent("requested-reuse").path) else {
            throw Failure("A verified local file was downloaded again")
        }
        let reopened = store("progress", ["slow", "reuse"])
        guard reopened.isReady else { throw Failure("Verified pack did not survive reopening") }
        print("PASS  Partial progress while the server is stalled, file reuse, and readiness after reopening")

        let invalid = store("invalid", ["bad"])
        let invalidUpdates = invalid.states()
        invalid.startDownload(allowCellular: false)
        var rejected = false
        for await state in invalidUpdates {
            if case .ready = state { throw Failure("Accepted a wrong SHA-256 digest") }
            if case .failed = state { rejected = true; break }
        }
        guard rejected, FileManager.default.fileExists(atPath: root.appendingPathComponent("requested-bad").path),
              !invalid.isReady, !FileManager.default.fileExists(atPath: invalid.url("bad.onnx").path) else {
            throw Failure("Invalid model was published")
        }
        print("PASS  Wrong digest with the correct file length is rejected")

        let cancelled = store("cancelled", ["cancel"])
        let cancelUpdates = cancelled.states()
        cancelled.startDownload(allowCellular: false)
        var requestedCancel = false
        var stopped = false
        for await state in cancelUpdates {
            switch state {
            case .downloading(let received) where received > 0 && received < contents.count && !requestedCancel:
                requestedCancel = true
                cancelled.cancelDownload()
            case .idle where requestedCancel: stopped = true
            case .ready: throw Failure("Cancelled transfer became ready")
            case .failed(let reason): throw Failure("Cancellation reported a failure: " + reason)
            default: break
            }
            if stopped { break }
        }
        try Data().write(to: root.appendingPathComponent("release-cancel"))
        guard stopped, !cancelled.isReady, !FileManager.default.fileExists(atPath: cancelled.url("cancel.onnx").path) else {
            throw Failure("Cancelled transfer published a model")
        }
        let retryUpdates = cancelled.states()
        cancelled.startDownload(allowCellular: false)
        for await state in retryUpdates {
            if case .failed(let reason) = state { throw Failure("Retry after cancellation failed: " + reason) }
            if case .ready = state { break }
        }
        guard cancelled.isReady else { throw Failure("Retry never published the complete pack") }
        print("PASS  Explicit cancellation avoids a partial install and the same store can retry")
    }
}
