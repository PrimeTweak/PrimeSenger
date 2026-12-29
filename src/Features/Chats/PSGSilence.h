// The chats silenced with the bell. The list stays on this phone: Messenger is
// never told, so none of them shows as muted anywhere.

#import <Foundation/Foundation.h>

@interface PSGSilence : NSObject

// The name a chat is listed under, whatever Messenger hands over for it.
+ (NSString *)identifierForThreadKey:(id)threadKey;

// A chat can go by more than one name; any of them counts.
+ (BOOL)isSilenced:(NSArray<NSString *> *)identifiers;
+ (void)setSilenced:(BOOL)silenced identifiers:(NSArray<NSString *> *)identifiers;

@end
