// Photos and what can be done with them. Messenger asks itself a question before
// each action and does the rest: only the answers are changed here.

#import "PSGMedia.h"
#import "PSGOpenChat.h"
#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PSGRebind.h"
#import "PSGRuntime.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

static BOOL gAskingQuietly = NO;

BOOL PSGAskQuietly(id owner, SEL question) {
    if (![owner respondsToSelector:question]) return NO;
    gAskingQuietly = YES;
    BOOL answer = ((BOOL (*)(id, SEL))objc_msgSend)(owner, question);
    gAskingQuietly = NO;
    return answer;
}

BOOL PSGUnlockGate(BOOL original, BOOL ready, NSString *name) {
    if (!gAskingQuietly) [PRMDebug noteHook:name];
    if (original) return YES;
    if (!ready) return NO;
    return gAskingQuietly ? [PRMPrefs isEnabled:PRMKeyUnlockMedia] : PRMActs(PRMKeyUnlockMedia, name);
}

BOOL PSGCensorGate(BOOL original, NSString *name) {
    [PRMDebug noteHook:name];
    return original && !PRMActs(PRMKeyRevealCensored, name);
}

#pragma mark - What is on screen

BOOL PSGHoldsMedia(id content) {
    return PSGIvar(content, "_mediaList") != nil && PSGIvar(content, "_mediaId") != nil;
}

// Messenger closes when it copies a photo that is not loaded, so its no stands
// until the viewer holds one.
static BOOL PSGViewerReady(id viewer) {
    BOOL *failed = PSGSlot(viewer, "_mediaLoadFailed");
    return failed != NULL && !*failed && PSGHoldsMedia(PSGIvar(viewer, "_mediaContentVC"));
}

// Whether Messenger knows the picture by the identifier it forwards with.
static BOOL PSGCanForward(id content) {
    id forward = PSGValue(PSGIvar(content, "_config"), @selector(forwardConfig));
    id identifiers = PSGValue(forward, @selector(attachmentIdByMediaId));
    id media = PSGIvar(content, "_mediaId");
    if (![identifiers isKindOfClass:[NSDictionary class]] || media == nil) return NO;
    id identifier = ((NSDictionary *)identifiers)[media];
    return [identifier respondsToSelector:@selector(longLongValue)] && [identifier longLongValue] != 0;
}

#pragma mark - The viewer

%hook LSMediaViewController

- (BOOL)canSaveMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, PSGViewerReady(self), @"canSaveMedia");
}

- (BOOL)canShareMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, PSGViewerReady(self), @"canShareMedia");
}

- (BOOL)canForwardMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, PSGViewerReady(self), @"canForwardMedia");
}

- (BOOL)canCopyMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, PSGViewerReady(self), @"canCopyMedia");
}

- (BOOL)canEditMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, YES, @"canEditMedia");
}

- (BOOL)canReplyMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, YES, @"canReplyMedia");
}

- (BOOL)canGetInfo {
    BOOL original = %orig;
    return PSGUnlockGate(original, YES, @"canGetInfo");
}

- (BOOL)canShowLiveText {
    BOOL original = %orig;
    return PSGUnlockGate(original, YES, @"canLiveText");
}

- (BOOL)canMediaAddToStory {
    BOOL original = %orig;
    return PSGUnlockGate(original, YES, @"canAddToStory");
}

- (BOOL)canMediaAddToSharedAlbum {
    BOOL original = %orig;
    return PSGUnlockGate(original, YES, @"canAddToAlbum");
}

- (BOOL)canOpenUnifiedShareSheet {
    BOOL original = %orig;
    return PSGUnlockGate(original, YES, @"canShareSheet");
}

- (BOOL)isContentCensored {
    BOOL original = %orig;
    return PSGCensorGate(original, @"censored");
}

// Forwarding needs an identifier only Meta's servers give. Messenger drops the
// request without a word when a photo has none, so the share sheet opens then.
- (void)forwardMedia {
    [PRMDebug noteHook:@"forward media"];
    id viewer = self;
    SEL share = @selector(shareMedia);
    BOOL dropped = PSGViewerReady(viewer) && !PSGCanForward(PSGIvar(viewer, "_mediaContentVC"))
                && [viewer respondsToSelector:share];
    if (!dropped || !PRMActs(PRMKeyUnlockMedia, @"forward media")) {
        %orig;
        return;
    }
    ((void (*)(id, SEL))objc_msgSend)(viewer, share);
}

// Edit with AI. The menu and the toolbar both ask this gate.
- (BOOL)canMediaEditWithAi {
    BOOL original = %orig;
    [PRMDebug noteHook:@"meta ai edit"];
    return original && !PRMActs(PRMKeyHideMetaAIMedia, @"meta ai edit");
}

// A View once photo is gone once Messenger marks it as opened, so that is
// skipped. Ordinary photos come through here too, and nothing changes for them.
- (void)markViewOnceMessageAsOpened:(id)message {
    [PRMDebug noteHook:@"view once"];
    SEL once = @selector(isEphemeral);
    BOOL ordinary = [message respondsToSelector:once] && !PSGAskQuietly(message, once);
    if (ordinary || !PRMActs(PRMKeyViewOnce, @"view once")) %orig;
}

%end

#pragma mark - The menu around the viewer

// The screen around the viewer reports a disappearing photo as opened, once.
// Told that this is already done, it reports nothing and the photo stays.
static void PSGKeepDisappearing(id bucket) {
    [PRMDebug noteHook:@"view once bucket"];
    BOOL once = PSGAskQuietly(PSGIvar(bucket, "_mediaConfig"), @selector(isViewOnce));
    if (!(once ? PRMActs(PRMKeyViewOnce, @"view once bucket") : [PRMPrefs isEnabled:PRMKeyViewOnce])) return;
    BOOL *reported = PSGSlot(bucket, "_didMarkAsRead");
    if (reported != NULL) *reported = YES;
}

// A read-only chat refuses these three here, before the viewer is asked.
%hook LSThreadMediaViewerBucketViewController

- (void)didDisplayBucket {
    PSGKeepDisappearing(self);
    %orig;
}

- (void)mediaViewController:(id)viewer
      loadedWithContentView:(id)content
          actualContentSize:(CGSize)size {
    PSGKeepDisappearing(self);
    %orig;
}

- (BOOL)canShareMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, PSGViewerReady(PSGIvar(self, "_currentMediaVC")), @"menu canShare");
}

- (BOOL)canForwardMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, PSGViewerReady(PSGIvar(self, "_currentMediaVC")), @"menu canForward");
}

- (BOOL)canCopyMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, PSGViewerReady(PSGIvar(self, "_currentMediaVC")), @"menu canCopy");
}

// Open chat in the media menu. Messenger offers it for Meta AI's photos alone;
// every other one gets it too, to go back to its message.
- (BOOL)canOpenMetaAIChat {
    BOOL original = %orig;
    [PRMDebug noteHook:@"meta ai media"];
    if (!original) return PSGUnlockGate(NO, PSGCanOpenChat(self), @"open chat");
    return !PRMActs(PRMKeyHideMetaAIMedia, @"meta ai media");
}

- (void)_openChatButtonTapped {
    BOOL fromMetaAI = PSGValue(PSGIvar(self, "_mediaConfig"), @selector(metaAIThreadKey)) != nil;
    if (fromMetaAI) {
        %orig;
        return;
    }
    PSGOpenChat(self);
}

// Describe photo with Meta AI, offered while VoiceOver runs.
- (BOOL)canGenerateAltText {
    BOOL original = %orig;
    [PRMDebug noteHook:@"meta ai describe"];
    return original && !PRMActs(PRMKeyHideMetaAIMedia, @"meta ai describe");
}

%end

// The older viewer for disappearing photos reports them by itself, along with
// the start of their countdown.
%hook MSGEphemeralMediaViewController

- (void)_updateSeenStatusStoreForCurrentMedia {
    [PRMDebug noteHook:@"view once viewer"];
    if (!PRMActs(PRMKeyViewOnce, @"view once viewer")) %orig;
}

%end

#pragma mark - Covered photos

// Messenger's own check for sensitive photos. Everything that covers one asks
// it first, and so does the warning shown before sending one.
%hook _TtC44MSGOnDeviceNudityDetectionEligibilityChecker44MSGOnDeviceNudityDetectionEligibilityChecker

- (BOOL)isODNCTurnedOnAndEligible {
    BOOL original = %orig;
    return PSGCensorGate(original, @"sensitive check");
}

%end

// YES when the code asking is what makes that check: the class method below
// calls it within its first few instructions.
static BOOL PSGMakesSafetyCheck(uintptr_t caller) {
    Class check = objc_getClass("_TtC44MSGOnDeviceNudityDetectionEligibilityChecker44MSGOnDeviceNudityDetectionEligibilityChecker");
    Method maker = class_getClassMethod(check, @selector(newWithMailbox:));
    const uint32_t *code = maker != NULL ? (const uint32_t *)method_getImplementation(maker) : NULL;
    for (NSUInteger step = 0; code != NULL && step < 8; step++) {
        uintptr_t target = PSGCallTarget(code + step);
        if (target != 0 && caller > target && caller - target < 0x60) return YES;
    }
    return NO;
}

// Parts of Messenger question the check directly, past the method above. Made
// without the account's safety settings, it finds nothing to cover.
%hook MBAMailbox

- (id)userSafetySettingsService {
    uintptr_t caller = (uintptr_t)__builtin_return_address(0);
    if (!PSGMakesSafetyCheck(caller)) return %orig;
    [PRMDebug noteHook:@"direct check"];
    return [PRMPrefs isEnabled:PRMKeyRevealCensored] ? nil : %orig;
}

%end

// The photo itself asks once more before it draws the warning.
%hook LSMediaPhotoViewController

- (BOOL)isContentCensored {
    BOOL original = %orig;
    return PSGCensorGate(original, @"photo censored");
}

%end

// In a chat, one answer decides whether a photo is blurred, the other whether it
// takes a tap to see it.
%hook MSGThreadInterventionsThreadScopedPlugin

- (BOOL)MSGMediaBlurViewProvider_MSGShouldEnableBlurMedia:(id)reason {
    BOOL original = %orig;
    return PSGCensorGate(original, @"chat blur");
}

- (BOOL)MSGThreadInterventionsMediaBlurMaskProvider_MSGGetMediaBlurMaskViewStateIsMasked:(id)attachment {
    BOOL original = %orig;
    return PSGCensorGate(original, @"chat blur tap");
}

%end
