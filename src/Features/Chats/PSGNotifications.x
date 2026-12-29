// Notifications of the chats silenced with the bell. A silenced chat gets no
// banner, no sound and no badge, whichever way its message arrives.

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PSGRuntime.h"
#import "PSGSilence.h"
#import <UserNotifications/UserNotifications.h>
#import <objc/message.h>
#import <objc/runtime.h>

// The chat a notification comes from, looked up in the order Messenger uses:
// its own key, then the group, then the sender.
static NSString *PSGPayloadThread(id payload) {
    SEL key = @selector(threadKey);
    SEL group = @selector(isGroupNotification);
    if (![payload respondsToSelector:key] || ![payload respondsToSelector:group]) return nil;

    id thread = PSGValue(payload, key);
    if (thread == nil) {
        BOOL many = ((BOOL (*)(id, SEL))objc_msgSend)(payload, group);
        thread = PSGValue(payload, many ? @selector(threadFBID) : @selector(senderID));
    }
    return [PSGSilence identifierForThreadKey:thread];
}

static BOOL PSGPayloadIsSilenced(id payload, NSString *banner) {
    NSString *thread = PSGPayloadThread(payload);
    BOOL silenced = thread != nil && [PSGSilence isSilenced:@[thread]]
                 && PRMActs(PRMKeySilencedChats, @"silence");
    [PRMDebug log:@"%@ from chat %@ %@", banner, thread ?: @"unknown", silenced ? @"silenced" : @"let through"];
    return silenced;
}

// Messenger reads the notification while it decides, so what it read is picked
// up on the way rather than read a second time.
static BOOL gDeciding = NO;
static id gDecidedPayload = nil;

%hook MBIPushPayload

- (id)initWithMCIPushPayload:(void *)raw {
    id payload = %orig;
    if (gDeciding && [NSThread isMainThread]) gDecidedPayload = payload;
    return payload;
}

%end

// Every banner iOS shows while Messenger is open is decided here, whatever
// the screen.
%hook LSNotificationHandler

- (void)userNotificationCenter:(id)center
       willPresentNotification:(id)notification
         withCompletionHandler:(id)completion {
    [PRMDebug noteHook:@"silence"];
    if (completion == nil) {
        %orig;
        return;
    }

    void (^deliver)(NSUInteger) = [completion copy];
    __block id seen = nil;
    void (^decided)(NSUInteger) = ^(NSUInteger options) {
        BOOL silenced = PSGPayloadIsSilenced(seen ?: gDecidedPayload, @"iOS banner");
        deliver(silenced ? 0 : options);
    };

    gDecidedPayload = nil;
    gDeciding = YES;
    %orig(center, notification, decided);
    gDeciding = NO;
    seen = gDecidedPayload;
    gDecidedPayload = nil;
}

%end

// Messenger also draws a banner of its own, which iOS never hears about.
%hook MSGInAppNotificationsUserScopedPlugin

- (void)MSGInAppNotifHandler_LSHandleIntent:(id)payload {
    [PRMDebug noteHook:@"silence"];
    if (PSGPayloadIsSilenced(payload, @"Messenger banner")) return;
    %orig;
}

%end

// Messenger posts a notification itself for what reaches it in the background.
// What came from the server carries "aps" and is decided by iOS, not here.
%hook UNUserNotificationCenter

- (void)addNotificationRequest:(UNNotificationRequest *)request
         withCompletionHandler:(id)completion {
    [PRMDebug noteHook:@"silence local"];
    NSDictionary *details = request.content.userInfo;
    if (![PRMPrefs isEnabled:PRMKeySilencedChats] || details.count == 0 || details[@"aps"] != nil) {
        %orig;
        return;
    }

    Class parser = objc_getClass("MBIPushPayload");
    SEL read = @selector(initWithPushDictionary:);
    id payload = [parser instancesRespondToSelector:read]
        ? ((id (*)(id, SEL, id))objc_msgSend)([parser alloc], read, details) : nil;
    if (!PSGPayloadIsSilenced(payload, @"Messenger notification")) {
        %orig;
        return;
    }
    void (^posted)(NSError *) = completion;
    if (posted != nil) dispatch_async(dispatch_get_main_queue(), ^{ posted(nil); });
}

%end
