#import "PPVoiceInference.h"
#include <onnxruntime/onnxruntime_cxx_api.h>
#include <atomic>
#include <memory>
#include <mutex>
#include <stdexcept>
#include <vector>

namespace {
Ort::Env &environment() {
    static Ort::Env env = [] {
        Ort::Env value(ORT_LOGGING_LEVEL_WARNING, "pocket-peek-voice");
        value.DisableTelemetryEvents();
        return value;
    }();
    return env;
}
}

@implementation PPVoiceInference {
    std::atomic<bool> _cancelled;
    std::mutex _runMutex;
    std::shared_ptr<Ort::RunOptions> _running;
}

- (instancetype)init {
    self = [super init];
    if (self) _cancelled.store(false);
    return self;
}

- (void)cancel {
    _cancelled.store(true);
    std::lock_guard<std::mutex> lock(_runMutex);
    if (_running) {
        try { _running->SetTerminate(); } catch (...) { }
    }
}

- (nullable NSData *)frameIDsForAudioData:(NSData *)audio
                              modelPath:(NSString *)modelPath
                            omnilingual:(BOOL)omnilingual
                         vocabularySize:(NSInteger)vocabularySize
                                  error:(NSError **)error {
    try {
        if (_cancelled.load()) throw std::runtime_error("Voice cancelled");
        if (audio.length == 0 || audio.length % sizeof(float) != 0) {
            throw std::runtime_error("Invalid voice samples");
        }
        Ort::SessionOptions options;
        // Match Android's CPU arithmetic and bounded allocation. Never enable a remote provider.
        options.SetIntraOpNumThreads(2);
        options.SetInterOpNumThreads(1);
        options.SetExecutionMode(ExecutionMode::ORT_SEQUENTIAL);
        options.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_DISABLE_ALL);
        options.DisableCpuMemArena();
        options.DisableMemPattern();
        options.AddConfigEntry("mlas.disable_kleidiai", "1");
        options.AddConfigEntry("session.disable_prepacking", "1");
        Ort::Session session(environment(), modelPath.fileSystemRepresentation, options);
        if (_cancelled.load()) throw std::runtime_error("Voice cancelled");
        const int64_t dimensions[] = {1, static_cast<int64_t>(audio.length / sizeof(float))};
        auto memory = Ort::MemoryInfo::CreateCpu(OrtDeviceAllocator, OrtMemTypeDefault);
        auto input = Ort::Value::CreateTensor<float>(memory,
            const_cast<float *>(static_cast<const float *>(audio.bytes)),
            audio.length / sizeof(float), dimensions, 2);
        const char *inputName = omnilingual ? "x" : "audio";
        const char *outputName = omnilingual ? "logits" : "ids";
        auto run = std::make_shared<Ort::RunOptions>();
        {
            std::lock_guard<std::mutex> lock(_runMutex);
            if (_cancelled.load()) throw std::runtime_error("Voice cancelled");
            _running = run;
        }
        std::vector<Ort::Value> output;
        try {
            output = session.Run(*run, &inputName, &input, 1, &outputName, 1);
        } catch (...) {
            std::lock_guard<std::mutex> lock(_runMutex);
            _running.reset();
            throw;
        }
        {
            std::lock_guard<std::mutex> lock(_runMutex);
            _running.reset();
        }
        if (_cancelled.load()) throw std::runtime_error("Voice cancelled");
        auto info = output.at(0).GetTensorTypeAndShapeInfo();
        const auto shape = info.GetShape();
        std::vector<int64_t> ids;
        if (omnilingual) {
            if (info.GetElementType() != ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT ||
                shape.size() != 3 || shape[0] != 1 || shape[1] < 0 ||
                shape[2] != vocabularySize || vocabularySize <= 0) {
                throw std::runtime_error("Unexpected Omnilingual model output");
            }
            const float *logits = output[0].GetTensorData<float>();
            ids.reserve(static_cast<size_t>(shape[1]));
            for (int64_t frame = 0; frame < shape[1]; ++frame) {
                const float *row = logits + frame * vocabularySize;
                int64_t best = 0;
                for (int64_t token = 1; token < vocabularySize; ++token) {
                    if (row[token] > row[best]) best = token;
                }
                ids.push_back(best);
            }
        } else {
            if (info.GetElementType() != ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64 ||
                shape.size() != 2 || shape[0] != 1 || shape[1] < 0) {
                throw std::runtime_error("Unexpected Burmese model output");
            }
            const int64_t *frames = output[0].GetTensorData<int64_t>();
            ids.assign(frames, frames + info.GetElementCount());
        }
        return [NSData dataWithBytes:ids.data() length:ids.size() * sizeof(int64_t)];
    } catch (const std::exception &failure) {
        if (error) {
            *error = [NSError errorWithDomain:@"PocketPeekVoice" code:_cancelled.load() ? 2 : 1
                userInfo:@{NSLocalizedDescriptionKey: @(failure.what())}];
        }
        return nil;
    }
}
@end
