// Read receipts, story views and the typing dots, stopped where Messenger sends
// them.

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PSGMedia.h"
#import "PSGReadReceipts.h"
#import "PSGRuntime.h"
#import <objc/message.h>
#import <objc/runtime.h>

#pragma mark - Read receipts

static const char kPSGRaisedKey;

static BOOL PSGIsUnread(id list) {
    return PSGAskQuietly(PSGValue(list, @selector(threadModel)), @selector(isUnread));
}

// Whether the option alone keeps the receipt of an unread chat: the flag is up, and
// it was down before the option raised it.
static BOOL PSGHoldsReceipt(id list) {
    BOOL *off = PSGSlot(list, "_disableReadReceipts");
    return off != NULL && *off && objc_getAssociatedObject(list, &kPSGRaisedKey) != nil && PSGIsUnread(list);
}

%hook MSGMessageListViewController

- (void)_notifyObserversDidSetAsRead:(BOOL)read {
    [PRMDebug noteHook:@"read receipt"];
    // The eye lets one through, asked for by hand.
    BOOL byHand = read && [PRMPrefs isEnabled:PRMKeyReadAnonymously] && [PSGReadReceipts consumeGate];
    if (read && !byHand && PRMActs(PRMKeyReadAnonymously, @"read receipt")) return;
    %orig;
}

// Messenger keeps a flag that turns receipts off for one chat. It is raised as
// the chat opens; with the option off, it keeps the value Messenger gave it.
- (void)viewDidLoad {
    %orig;
    BOOL wanted = [PRMPrefs isEnabled:PRMKeyReadAnonymously];
    [PSGReadReceipts setLiveController:wanted ? self : nil];
    if (!wanted) return;
    BOOL *off = PSGSlot(self, "_disableReadReceipts");
    if (off != NULL && !*off) {
        objc_setAssociatedObject(self, &kPSGRaisedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [PSGReadReceipts setFlag:YES on:self];
}

// Messenger sends the receipt of an unread chat here, unless the flag is up.
- (void)viewDidAppear:(BOOL)animated {
    [PRMDebug noteHook:@"read receipt"];
    if (PSGHoldsReceipt(self)) [PRMDebug noteAction:@"read receipt"];
    %orig;
}

%end

// A chat first shown as a preview has its receipts turned off. Messenger turns
// them on again as it opens, and sends one right then; told beforehand that they
// are on, it has nothing to send.
static void PSGSettlePreviewReceipt(id intent) {
    id chat = PSGValue(intent, @selector(threadViewController));
    id options = PSGIvar(chat, "_viewOptions");
    SEL read = @selector(disableReadReceipts);
    SEL write = @selector(setDisableReadReceipts:);
    if (![options respondsToSelector:read] || ![options respondsToSelector:write]) return;
    if (!((BOOL (*)(id, SEL))objc_msgSend)(options, read)) return;
    // A chat with nothing unread has no receipt to hold back.
    BOOL held = PSGIsUnread([PSGReadReceipts messageListIn:chat])
        ? PRMActs(PRMKeyReadAnonymously, @"receipt on show") : [PRMPrefs isEnabled:PRMKeyReadAnonymously];
    if (!held) return;
    ((void (*)(id, SEL, BOOL))objc_msgSend)(options, write, NO);
}

%hook MSGThreadViewUserScopedPlugin

- (void)MSGThreadViewControllerProvider_MSGShowThreadViewControllerInstance:(id)intent {
    [PRMDebug noteHook:@"receipt on show"];
    PSGSettlePreviewReceipt(intent);
    %orig;
}

%end

#pragma mark - Story views

static BOOL PSGHidesStoryView(void) {
    [PRMDebug noteHook:@"story seen"];
    return PRMActs(PRMKeyStoriesAnonymously, @"story seen");
}

// Messenger also keeps the stories it could not report yet and tries again
// later, so what fills that list is refused along with what sends it.
%hook MSGStoryBucketsDataManager

- (void)markStoriesAsSeen:(id)stories
                 bucketID:(id)bucketID
          isStoryPeekView:(BOOL)peek
               completion:(id)completion {
    if (!PSGHidesStoryView()) %orig;
}

- (void)markStoriesAsSeenWithoutLoggingPersistExposure:(id)stories
                                              bucketID:(id)bucketID
                                       isStoryPeekView:(BOOL)peek
                                            completion:(id)completion {
    if (!PSGHidesStoryView()) %orig;
}

- (void)markStoriesAsSeenLocallyAndRetry:(id)stories bucketID:(id)bucketID isStoryPeekView:(BOOL)peek {
    if (!PSGHidesStoryView()) %orig;
}

- (void)recordPendingSeenStoryIDs:(id)stories bucketID:(id)bucketID isStoryPeekView:(BOOL)peek {
    if (!PSGHidesStoryView()) %orig;
}

// What was already on that list leaves here.
- (void)_sendMarkStoriesAsSeen:(id)stories
                      bucketID:(id)bucketID
               isStoryPeekView:(BOOL)peek
              idempotenceToken:(id)token
                   isQueueSend:(BOOL)queued
                    completion:(id)completion {
    if (!PSGHidesStoryView()) %orig;
}

- (void)markTabViewTimeAndClearBadgeCount {
    [PRMDebug noteHook:@"stories badge"];
    if (!PRMActs(PRMKeyStoriesAnonymously, @"stories badge")) %orig;
}

%end

// Quicksnaps report who opened them another way. Messenger has a setting of its
// own that stops it before anything is stored or sent.
%hook _TtC18MSGQuicksnapGating18MSGQuicksnapGating

+ (BOOL)isMarkSeenDisabledForDebugWithMailbox:(id)mailbox {
    BOOL original = %orig;
    [PRMDebug noteHook:@"quicksnap seen"];
    return original || PRMActs(PRMKeyStoriesAnonymously, @"quicksnap seen");
}

%end

#pragma mark - The typing dots

// Every chat announces typing here, encrypted or not.
%hook MSGTypingIndicatorSender

+ (void)sendTypingIndicatorWithMailbox:(id)mailbox threadViewContext:(id)context isTyping:(BOOL)typing {
    [PRMDebug noteHook:@"typing"];
    BOOL kept = typing ? PRMActs(PRMKeyHideTypingIndicator, @"typing")
                       : [PRMPrefs isEnabled:PRMKeyHideTypingIndicator];
    if (!kept && ![PSGReadReceipts holdsEverything]) %orig;
}

%end

#pragma mark - What a reply marks as read

// Only Until reply lets an answer mark its chat as read by itself.
static BOOL PSGMarkReadAllowed(BOOL requested) {
    if (!requested || [PRMPrefs isEnabled:PRMKeyReadOnReply]) return requested;
    return !PRMActs(PRMKeyReadAnonymously, @"send mark read");
}

%hook MSGSendMessageTextOptionalInputBuilder

- (id)withMarkRead:(BOOL)markRead {
    [PRMDebug noteHook:@"send mark read"];
    BOOL allowed = PSGMarkReadAllowed(markRead);
    return %orig(allowed);
}

%end

%hook MSGSendMessageStickerOptionalInputBuilder

- (id)withMarkRead:(BOOL)markRead {
    [PRMDebug noteHook:@"send mark read"];
    BOOL allowed = PSGMarkReadAllowed(markRead);
    return %orig(allowed);
}

%end

#pragma mark - The settings encrypted chats go by

%hook MPESettings

- (BOOL)_isReadReceiptsDisabledFromPersistentStorage {
    BOOL original = %orig;
    [PRMDebug noteHook:@"mpe read receipts"];
    return original || PRMActs(PRMKeyReadAnonymously, @"mpe read receipts");
}

- (BOOL)_isTypingIndicatorsDisabledFromPersistentStorage {
    BOOL original = %orig;
    [PRMDebug noteHook:@"mpe typing"];
    return original || PRMActs(PRMKeyHideTypingIndicator, @"mpe typing");
}

%end
