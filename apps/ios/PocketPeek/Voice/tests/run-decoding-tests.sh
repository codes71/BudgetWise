#!/bin/sh
set -eu
VOICE_TEST_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
VOICE_TEST_TMP=$(mktemp -d "${TMPDIR:-/tmp}/pocket-peek-voice.XXXXXX")
trap 'rm -rf "$VOICE_TEST_TMP"' EXIT HUP INT TERM
cat > "$VOICE_TEST_TMP/main.swift" <<'SWIFT'
import Foundation

func check(_ condition: @autoclosure () -> Bool, _ name: String) {
    guard condition() else { fatalError("Failed: \(name)") }
}

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let data = try Data(contentsOf: root.appendingPathComponent("decode-fixtures.json"))
let fixture = try JSONSerialization.jsonObject(with: data) as! [String: Any]
let vocabulary = try JSONDecoder().decode([String: Int].self, from: Data(contentsOf: root.appendingPathComponent("vocab.json")))
let tokens = try VoiceDecoding.parseTokens(String(contentsOf: root.appendingPathComponent("tokens.txt"), encoding: .utf8))
check(tokens.count == 9812, "pinned vocabulary size")
check(VoiceDecoding.collapse([0, 5, 5, 0, 5, 7, 7, 0]) == [5, 5, 7], "collapse repeats before blanks")
check(VoiceDecoding.collapse([]).isEmpty, "empty CTC")
check(VoiceDecoding.freococo([0, 2, 2, 3, 0, 4, 9, 1], vocabulary: ["<blank>":0,"<unk>":1,"က":2,"":3,"ကော်":4]) == "က ကော် <unk>", "syllable spacing and unknown tokens")
let spaces = try VoiceDecoding.parseTokens("<s> 0\n<pad> 1\n  2\n▁ab 3\nc 4\r\n")
check(VoiceDecoding.omnilingual([3, 3, 0, 2, 4, 0, 3, 4], tokens: spaces) == "ab c abc", "tokens split on final space")
do { _ = try VoiceDecoding.parseTokens("invalid\n"); fatalError("Accepted malformed tokens") }
catch VoiceFailure.invalidModel { }
do { _ = try VoiceDecoding.parseTokens("a 0\nb 0\n"); fatalError("Accepted duplicate IDs") }
catch VoiceFailure.invalidModel { }
let clips = fixture["clips"] as! [String: [String: Any]]
check(clips.count == 4, "four recorded clips")
for (id, clip) in clips {
    let freoIDs = (clip["freococo_ids"] as! [NSNumber]).map(\.int64Value)
    check(VoiceDecoding.freococo(freoIDs, vocabulary: vocabulary) == clip["freococo_text"] as! String, "\(id) freococo Python golden")
    let topIDs = clip["omni_top2_ids"] as! [[NSNumber]]
    let topLogits = clip["omni_top2_logits"] as! [[NSNumber]]
    let best = zip(topIDs, topLogits).map { ids, logits -> Int64 in
        if logits[0].floatValue == logits[1].floatValue { return min(ids[0].int64Value, ids[1].int64Value) }
        return ids[logits[0].floatValue > logits[1].floatValue ? 0 : 1].int64Value
    }
    check(VoiceDecoding.omnilingual(best, tokens: tokens) == clip["omni_text"] as! String, "\(id) Omnilingual Python golden")
}
let normalization = fixture["normalize"] as! [String: Any]
let input = (normalization["pcm16"] as! [NSNumber]).map { $0.floatValue / 32768 }
let expected = (normalization["expected"] as! [NSNumber]).map(\.floatValue)
let output = VoiceDecoding.normalized(input)
check(output.count == expected.count, "normalization sample count")
check(zip(output, expected).allSatisfy { abs($0 - $1) <= 0.000001 }, "normalization Python golden")
check(VoiceDecoding.normalized(Array(repeating: 0, count: 800)).allSatisfy { $0 == 0 }, "finite silence normalization")
print("Voice decoder checks passed: 4 clips x 2 models, PCM normalization and malformed input checks.")
SWIFT
swiftc -swift-version 5 "$VOICE_TEST_ROOT/../VoiceDecoding.swift" "$VOICE_TEST_TMP/main.swift" -o "$VOICE_TEST_TMP/voice-tests"
"$VOICE_TEST_TMP/voice-tests" "$VOICE_TEST_ROOT/fixtures"
