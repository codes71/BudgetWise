import Foundation

/// The same greedy CTC post-processing and PCM normalization used by the Android app.
enum VoiceDecoding {
    static func collapse(_ frameIDs: [Int64]) -> [Int64] {
        var previous: Int64 = -1
        return frameIDs.filter { id in
            defer { previous = id }
            return id != previous && id != 0
        }
    }

    static func freococo(_ frameIDs: [Int64], vocabulary: [String: Int]) -> String {
        let tokens = vocabulary.reduce(into: [Int64: String]()) { $0[Int64($1.value)] = $1.key }
        return collapse(frameIDs).compactMap { tokens[$0] }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func parseTokens(_ text: String) throws -> [Int64: String] {
        var tokens: [Int64: String] = [:]
        for rawLine in text.components(separatedBy: "\n") where !rawLine.isEmpty {
            // Split ASCII newlines without stripping Unicode characters that are real vocabulary tokens.
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
            // NSString finds the literal separator even when a Unicode prepend character joins it into
            // one extended grapheme cluster (the real token list contains Malayalam repha U+0D4E).
            let native = line as NSString
            let separator = native.range(of: " ", options: .backwards)
            guard separator.location != NSNotFound,
                  let id = Int64(native.substring(from: separator.location + 1).trimmingCharacters(in: .whitespaces)),
                  id >= 0, tokens[id] == nil else { throw VoiceFailure.invalidModel }
            tokens[id] = native.substring(to: separator.location)
        }
        guard !tokens.isEmpty, tokens.keys.max() == Int64(tokens.count - 1) else { throw VoiceFailure.invalidModel }
        return tokens
    }

    static func omnilingual(_ frameIDs: [Int64], tokens: [Int64: String]) -> String {
        collapse(frameIDs).compactMap { tokens[$0] }.joined()
            .replacingOccurrences(of: "▁", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func normalized(_ audio: [Float]) -> [Float] {
        guard !audio.isEmpty else { return [] }
        let mean = audio.reduce(0.0) { $0 + Double($1) } / Double(audio.count)
        let variance = audio.reduce(0.0) { total, sample in
            let centered = Double(sample) - mean
            return total + centered * centered
        } / Double(audio.count)
        let scale = sqrt(variance + 1e-5)
        return audio.map { Float((Double($0) - mean) / scale) }
    }
}

enum VoiceFailure: LocalizedError {
    case microphoneDenied, microphoneUnavailable, modelsMissing, invalidModel, notEnoughMemory
    case tooShort, noSpeech, downloadFailed, notEnoughStorage, busy

    var errorDescription: String? {
        switch self {
        case .microphoneDenied: return "Allow microphone access in iPhone Settings to use voice."
        case .microphoneUnavailable: return "The microphone is unavailable. Try again after the call or recording ends."
        case .modelsMissing: return "Download the Burmese voice models first."
        case .invalidModel: return "The voice model could not be verified. Remove it and download it again."
        case .notEnoughMemory: return "Voice needs more free memory. Close other apps and try again."
        case .tooShort: return "Speak for at least half a second, then try again."
        case .noSpeech: return "No speech was recognized. Try again in a quieter place."
        case .downloadFailed: return "The model download failed. Check your connection and try again."
        case .notEnoughStorage: return "Free at least 1.3 GB of iPhone storage to download voice models."
        case .busy: return "Wait for the current voice operation to finish."
        }
    }
}
