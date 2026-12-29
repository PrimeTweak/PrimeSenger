// What marks a chat as read on purpose, while reading anonymously. A receipt is
// stopped in PSGSeenGates.m unless it was asked for here or with the eye.

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PSGReadReceipts.h"
#import "PSGRuntime.h"
#import <UIKit/UIKit.h>

#pragma mark - The chat list

// Mark as read, in the menu of a chat.
%hook MSGThreadListActionMarkAsReadActionHandler

+ (void)sendMessageReadReceiptForMailbox:(id)mailbox inboxModel:(id)model {
    [PSGReadReceipts beginAllowing];
    %orig;
    [PSGReadReceipts endAllowing];
}

%end

// Read, with several chats selected.
%hook MSGThreadListBulkEditActionHandlers

+ (void)readSelectedThreadsWithMailbox:(id)mailbox rows:(id)rows surface:(id)surface {
    [PSGReadReceipts beginAllowing];
    %orig;
    [PSGReadReceipts endAllowing];
}

%end

#pragma mark - Screens that do it themselves

// Catch Up, which reports the chats read in it as it closes.
%hook _TtC18MSGInboxCatchUpKit25MSGCatchUpModalController

- (void)viewDidAppear:(BOOL)animated {
    [PSGReadReceipts allowFrom:(UIViewController *)self];
    %orig;
}

- (void)viewDidDisappear:(BOOL)animated {
    [PSGReadReceipts allowFrom:(UIViewController *)self];
    %orig;
}

%end

// The list of Meta AI chats, which marks them all as read.
%hook _TtC18MSGMetaAIThreading39MSGMetaAIThreadingHistoryViewController

- (void)viewDidAppear:(BOOL)animated {
    [PSGReadReceipts allowFrom:(UIViewController *)self];
    %orig;
}

- (void)viewDidDisappear:(BOOL)animated {
    [PSGReadReceipts allowFrom:(UIViewController *)self];
    %orig;
}

%end

#pragma mark - Until reply

// In Until reply mode, answering a chat sends its read receipt, the same way the
// eye does. The chat on screen is used when none is given.
static void PSGReceiptForAnswer(UIViewController *chat, NSString *name) {
    [PRMDebug noteHook:name];
    if (![PRMPrefs isEnabled:PRMKeyReadOnReply]) return;

    id list = [PSGReadReceipts messageListIn:chat] ?: [PSGReadReceipts liveController];
    if (list == nil) {
        [PRMDebug log:@"%@: no chat to send a receipt for", name];
        return;
    }
    [PRMDebug noteAction:name];
    [PSGReadReceipts sendReceiptOn:list];
}

// Everything sent from an open chat ends here: text, stickers, GIFs, photos,
// videos, voice messages and files. An album comes once per item, so only the
// first one counts.
%hook MSGThreadViewMessageSendManager

- (void)updateRankingLoggingMessageSendWithEntryPoint:(NSUInteger)entryPoint rankingMetadata:(id)metadata {
    %orig;

    static NSTimeInterval last = 0.0;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - last < 0.5) return;
    last = now;

    id chat = PSGValue(self, @selector(delegate));
    UIViewController *owner = [chat isKindOfClass:[UIViewController class]] ? chat : nil;
    dispatch_async(dispatch_get_main_queue(), ^{ PSGReceiptForAnswer(owner, @"read on reply"); });
}

%end

// A reaction counts as an answer, picked from the tray or sent by a double tap.
%hook MSGFacebookReactionView

- (void)didTap {
    %orig;
    PSGReceiptForAnswer(nil, @"read on reaction");
}

%end

%hook MSGMessageRowCell

- (void)viewDidDoubleTap:(id)view {
    %orig;
    PSGReceiptForAnswer(nil, @"read on reaction");
}

%end
