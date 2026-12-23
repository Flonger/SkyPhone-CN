// Modified by the SkyPhone CN project for the public 113 release.
// Modified for SkyPhone CN: optional local speech verification.
#import <WebRTC/RTCAudioDevice.h>

// The session owner explicitly starts and stops the physical microphone.
// WebRTC negotiation alone must never turn it on.
@interface SkydiveAudio : NSObject <RTCAudioDevice>
- (BOOL)startCapture;
- (void)stopCapture;
- (BOOL)startSpeechTap;
- (void)stopSpeechTap;
// Returns -1 on interruption or overflow. The caller must invalidate its turn.
- (NSInteger)readSpeechFrames:(int16_t * _Nonnull)destination capacity:(NSInteger)capacity
    NS_SWIFT_NAME(readSpeechFrames(_:capacity:));
@property(nonatomic,readonly) uint64_t waveformSnapshot;
@property(nonatomic,readonly) NSUInteger inputFrames;
@property(nonatomic,readonly) NSUInteger deliveredFrames;
@property(nonatomic,readonly) BOOL hasSignal;
@property(nonatomic,readonly) int32_t lastStatus;
@end
