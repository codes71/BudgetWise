#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// A cancellable CPU-only ONNX inference operation. One instance belongs to one utterance.
@interface PPVoiceInference : NSObject
- (nullable NSData *)frameIDsForAudioData:(NSData *)audio
                              modelPath:(NSString *)modelPath
                            omnilingual:(BOOL)omnilingual
                         vocabularySize:(NSInteger)vocabularySize
                                  error:(NSError **)error
    NS_SWIFT_NAME(frameIDs(audio:modelPath:omnilingual:vocabularySize:));
- (void)cancel;
@end

NS_ASSUME_NONNULL_END
