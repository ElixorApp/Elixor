#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface EXLibtorrentBridge : NSObject
@property (nonatomic, copy, nullable) void (^diagnosticHandler)(NSString *message);
- (nullable NSString *)startMagnet:(NSString *)magnetURI
                          savePath:(NSString *)savePath
                         fileIndex:(NSInteger)fileIndex
                           timeout:(NSTimeInterval)timeout
                             error:(NSError * _Nullable * _Nullable)error;
- (void)pause;
- (void)resume;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
