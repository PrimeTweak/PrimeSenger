#import "PSGSilence.h"
#import <objc/message.h>
#import <objc/runtime.h>

static NSString *const kPSGSilencedKeys = @"psg_silenced_thread_keys";

@implementation PSGSilence

+ (NSString *)identifierForThreadKey:(id)threadKey {
    if (threadKey == nil) return nil;
    // Used only when it really is a number: anything else read as one would
    // change at every launch.
    Method method = class_getInstanceMethod(object_getClass(threadKey), @selector(threadKey));
    if (method != NULL) {
        const char *types = method_getTypeEncoding(method);
        if (types != NULL && (types[0] == 'q' || types[0] == 'Q')) {
            long long key = ((long long (*)(id, SEL))objc_msgSend)(threadKey, @selector(threadKey));
            if (key != 0) return [NSString stringWithFormat:@"%lld", key];
        }
    }
    if ([threadKey isKindOfClass:[NSNumber class]]) return [threadKey stringValue];
    if ([threadKey isKindOfClass:[NSString class]]) return threadKey;
    return [threadKey description];
}

+ (NSArray<NSString *> *)stored {
    NSArray *list = [[NSUserDefaults standardUserDefaults] arrayForKey:kPSGSilencedKeys];
    return [list isKindOfClass:[NSArray class]] ? list : @[];
}

+ (BOOL)isSilenced:(NSArray<NSString *> *)identifiers {
    NSArray<NSString *> *stored = [self stored];
    for (NSString *identifier in identifiers) {
        if ([stored containsObject:identifier]) return YES;
    }
    return NO;
}

+ (void)setSilenced:(BOOL)silenced identifiers:(NSArray<NSString *> *)identifiers {
    NSArray<NSString *> *before = [self stored];
    NSMutableArray<NSString *> *list = [before mutableCopy];
    [list removeObjectsInArray:identifiers];
    if (silenced) [list addObjectsFromArray:identifiers];
    if ([[NSSet setWithArray:list] isEqualToSet:[NSSet setWithArray:before]]) return;
    [[NSUserDefaults standardUserDefaults] setObject:list forKey:kPSGSilencedKeys];
}

@end
