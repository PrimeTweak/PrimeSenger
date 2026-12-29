#import "PRMSuppress.h"
#import "PRMPrefs.h"

@implementation PRMSuppress

+ (NSDictionary<NSString *, NSString *> *)rules {
    static NSDictionary *rules = nil;
    static dispatch_once_t token;
    dispatch_once(&token, ^{
        // Part of a class name, and the switch that removes it. A part is enough
        // because the names of Swift classes also carry their module.
        rules = @{
            @"MetaAIFAB"        : PRMKeyHideMetaAIButton,
            @"MuseFAB"          : PRMKeyHideMetaAIButton,
            @"InboxTray"        : PRMKeyHideStoriesTray,
            @"PushabilityInbox" : PRMKeyHideNotificationsOff,
            @"PYMK"             : PRMKeyHidePeopleYouMayKnow,
            @"PeopleYouMayKnow" : PRMKeyHidePeopleYouMayKnow,
        };
    });
    return rules;
}

+ (NSString *)keyForControllerName:(NSString *)name {
    if (name.length == 0) return nil;
    // A full page with buttons of its own: hidden, it would leave no way out.
    if ([name isEqualToString:@"MSGPeopleYouMayKnowListViewController"]) return nil;
    NSDictionary *rules = [self rules];
    for (NSString *fragment in rules) {
        NSRange found = [name rangeOfString:fragment options:NSCaseInsensitiveSearch];
        if (found.location != NSNotFound) return rules[fragment];
    }
    return nil;
}

@end
