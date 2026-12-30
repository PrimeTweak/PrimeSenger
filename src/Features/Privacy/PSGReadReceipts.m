#import "PSGReadReceipts.h"
#import "PRMDebug.h"
#import "PRMPrefs.h"
#import <objc/message.h>

static __weak id gLiveController = nil;
static BOOL gGateOpen = NO;
static BOOL gHoldEverything = NO;

// How long the flag stays lowered: enough for Messenger to send the receipt,
// short enough that nothing else leaves.
static const NSTimeInterval kWindow = 2.0;

// How long a screen that closed may still report the chats read in it.
static const NSTimeInterval kClosing = 5.0;
static NSInteger gAllowing = 0;
static NSTimeInterval gAllowedUntil = 0.0;
static __weak UIViewController *gAllowedScreen = nil;

static id PSGListIn(UIViewController *root, NSInteger depth) {
    if (root == nil || depth > 6) return nil;
    if ([NSStringFromClass([root class]) isEqualToString:@"MSGMessageListViewController"]) return root;
    for (UIViewController *child in root.childViewControllers) {
        id found = PSGListIn(child, depth + 1);
        if (found != nil) return found;
    }
    return nil;
}

@implementation PSGReadReceipts

+ (void)setLiveController:(id)controller {
    gLiveController = controller;
}

+ (id)liveController {
    return gLiveController;
}

+ (id)messageListIn:(UIViewController *)chat {
    return PSGListIn(chat, 0);
}

+ (BOOL)setFlag:(BOOL)value on:(id)messageList {
    if (messageList == nil) return NO;
    @try {
        [messageList setValue:@(value) forKey:@"disableReadReceipts"];
        return YES;
    } @catch (NSException *problem) {
        [PRMDebug noteFailure:@"read receipt" detail:@"The receipts flag of a chat can't be set"];
        return NO;
    }
}

#pragma mark - Receipts sent by hand

+ (BOOL)consumeGate {
    BOOL open = gGateOpen;
    gGateOpen = NO;
    return open;
}

// Lowers the flag, then asks Messenger to do again what it does when a chat comes
// on screen, which sends the receipt. Whatever it no longer has is skipped.
+ (BOOL)sendReceiptOn:(id)messageList {
    id target = messageList ?: gLiveController;
    if (target == nil) {
        [PRMDebug log:@"receipt: no chat on screen"];
        return NO;
    }
    [self beginAllowing];
    BOOL lowered = [self setFlag:NO on:target];
    gGateOpen = YES;

    BOOL asked = NO;
    SEL becameActive = @selector(_handleApplicationDidBecomeActive:);
    if ([target respondsToSelector:becameActive]) {
        ((void (*)(id, SEL, id))objc_msgSend)(target, becameActive, nil);
        asked = YES;
    }
    SEL appeared = @selector(viewDidAppear:);
    if ([target respondsToSelector:appeared]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(target, appeared, NO);
        asked = YES;
    }
    // Only when neither of the two above has told Messenger yet.
    SEL notify = @selector(_notifyObserversDidSetAsRead:);
    if (gGateOpen && [target respondsToSelector:notify]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(target, notify, YES);
        asked = YES;
    }

    __weak id weakTarget = target;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kWindow * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [self setFlag:YES on:weakTarget];
        gGateOpen = NO;
        [self endAllowing];
    });
    return lowered && asked;
}

#pragma mark - Receipts sent on purpose

+ (void)beginAllowing {
    gAllowing++;
}

+ (void)endAllowing {
    gAllowing--;
}

+ (void)allowFrom:(UIViewController *)screen {
    gAllowedScreen = screen;
    gAllowedUntil = [NSDate timeIntervalSinceReferenceDate] + kClosing;
}

+ (void)holdEverything:(BOOL)hold {
    gHoldEverything = hold;
}

+ (BOOL)holdsEverything {
    return gHoldEverything;
}

+ (BOOL)allowsReceipt {
    if (gHoldEverything) return NO;
    if (![PRMPrefs isEnabled:PRMKeyReadAnonymously] || [PRMPrefs isEnabled:PRMKeyReadOnReply]) return YES;
    if (gAllowing > 0 || [NSDate timeIntervalSinceReferenceDate] < gAllowedUntil) return YES;
    return [NSThread isMainThread] && gAllowedScreen.viewIfLoaded.window != nil;
}

@end
