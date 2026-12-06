# Native Burmese voice

VoiceController records at most 20 seconds, resamples with AVAudioConverter to 16 kHz mono float PCM and
runs both Android speech models locally. It returns only recognized text to the app. It never uploads audio.
The app must separately obtain consent before sending returned words to `/api/v1/voice/parse`.

Models are opt-in downloads of 1,109,890,746 bytes. The URLs, sizes and SHA256 hashes match Android's
VoicePack v1. A background URLSession downloads the pack over Wi-Fi by default and continues when the
screen locks or the user leaves Voice or Settings. Both screens observe the same byte counts. iOS manages
the transfer while the app is suspended. On relaunch the store reconnects to the session and checks its
saved download request. Each finished file must match its expected size and SHA-256 before the app marks
the pack ready. Retries reuse verified files and can resume an interrupted file when iOS supplies resume data for the same network policy. The pack is excluded from backups.
Model files remain shared across accounts because they contain no account data.

The app links the prebuilt native Apple XCFramework from Microsoft’s `Microsoft.ML.OnnxRuntime` NuGet package at exactly 1.24.2. The shared Xcode scheme prepares the framework automatically. CI runs `python3 scripts/prepare-onnxruntime.py` before building to check the download and pinned checksum.

The app target needs C++17, Objective-C ARC and the bridging header:
`PocketPeek/Voice/PocketPeekVoice-Bridging-Header.h`.
The bridge uses ONNX Runtime's public C++ API, including real run cancellation and the same session
configuration as Android: CPU only, two intra-op threads, one inter-op thread, sequential execution,
disabled graph optimization, KleidiAI, prepacking, CPU arena and memory patterns. Each model's session is
released before opening the other. iOS memory pressure, app backgrounding and audio interruptions cancel
the operation. The process needs at least 1.85 GB of available memory before inference starts.

## Verification boundary

The iOS app uses Microsoft's native ONNX Runtime 1.24.2. Android's recorded inference fixtures were
produced by ONNX Runtime 1.31.1. Greedy CTC decoding and PCM normalization can be checked against the
shared fixtures, but matching full model transcripts, latency and peak memory require a real iPhone run.
Neither Apple Speech nor cloud audio transcription is used as a substitute.

Audio preprocessing is not fully equivalent to Android. Both paths supply 16 kHz mono float PCM,
normalize the Omnilingual input to zero mean/unit variance, and pass unnormalized PCM to freococo.
Android additionally uses WebRTC voice activity detection to trim leading/trailing silence and require
at least 300 ms of speech. The iOS path currently keeps the complete bounded recording and rejects only
nonfinite, very short or near-silent audio. Its amplitude check is not a speech detector. Quiet speech,
background noise and long pauses therefore need physical-device testing before deciding whether to
port the Android trimming stage. Decoder fixtures do not exercise microphone capture or this difference.

Validated in source/build checks: iOS Swift compilation, Objective-C++ bridge compilation, four recorded
CTC output fixtures for both decoders, normalization fixtures, and model URL/size/hash agreement with
Android. Actual microphone recording, downloaded-model inference, cancellation under load, recognition
accuracy and iPhone memory/latency behavior remain unverified until a physical speech test.

The background downloader completed the full 1,109,890,746-byte pack on a physical iPhone 17 Pro Max while
locked on November 26, 2026. All four files read back from the device matched the pinned SHA-256 digests.
In the simulator, Settings restored live byte progress after process relaunch and displayed 11% before
explicit cancellation. Host tests cover progress during a stalled response, cancellation, retry, file
reuse, fresh-process recovery and rejection of a wrong digest.

From the repository root, run the decoder and download checks:

```sh
sh apps/ios/PocketPeek/Voice/tests/run-decoding-tests.sh
python3 apps/ios/PocketPeek/Voice/tests/run-download-tests.py
```

Exclude `Voice/tests` from the app's source/resource glob. Model notices and license texts in `Licenses`
must be included in the app's acknowledgements resources.

Primary API references:

- https://www.nuget.org/packages/Microsoft.ML.OnnxRuntime/1.24.2
- https://onnxruntime.ai/docs/api/c/struct_ort_api.html
- https://developer.apple.com/documentation/avfaudio/avaudioconverter
