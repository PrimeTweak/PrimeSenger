// Videos have a screen of their own, which asks itself the same questions as
// the one for photos. The answers are shared with PSGMedia.x.

#import "PSGMedia.h"
#import "PRMPrefs.h"
#import "PRMDebug.h"
#import <objc/message.h>

%hook LSMediaVideoViewController

#pragma mark - What can be done with a video

- (BOOL)canSaveMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, PSGHoldsMedia(self), @"video canSave");
}

- (BOOL)canShareMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, PSGHoldsMedia(self), @"video canShare");
}

- (BOOL)canForwardMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, PSGHoldsMedia(self), @"video canForward");
}

- (BOOL)canCopyMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, PSGHoldsMedia(self), @"video canCopy");
}

- (BOOL)canEditMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, YES, @"video canEdit");
}

- (BOOL)canReplyMedia {
    BOOL original = %orig;
    return PSGUnlockGate(original, YES, @"video canReply");
}

- (BOOL)canGetInfo {
    BOOL original = %orig;
    return PSGUnlockGate(original, YES, @"video canGetInfo");
}

- (BOOL)canShowLiveText {
    BOOL original = %orig;
    return PSGUnlockGate(original, YES, @"video canLiveText");
}

- (BOOL)canMediaAddToStory {
    BOOL original = %orig;
    return PSGUnlockGate(original, YES, @"video canAddToStory");
}

- (BOOL)canMediaAddToSharedAlbum {
    BOOL original = %orig;
    return PSGUnlockGate(original, YES, @"video canAddToAlbum");
}

- (BOOL)canOpenUnifiedShareSheet {
    BOOL original = %orig;
    return PSGUnlockGate(original, YES, @"video canShareSheet");
}

- (BOOL)isContentCensored {
    BOOL original = %orig;
    return PSGCensorGate(original, @"video censored");
}

#pragma mark - Looping

// Turns on Messenger's own loop setting as a video appears, so Messenger plays
// it again by itself.
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [PRMDebug noteHook:@"video appeared"];

    id controller = self;
    SEL toggle = @selector(mediaVideoControlsView:didToggleLoop:);
    if (![controller respondsToSelector:toggle] || !PRMActs(PRMKeyLoopVideos, @"video appeared")) return;
    ((void (*)(id, SEL, id, BOOL))objc_msgSend)(controller, toggle, nil, YES);
}

// A video reached its end: only recorded, since Messenger plays it again.
- (void)playDidEnd {
    [PRMDebug noteHook:@"video playDidEnd"];
    %orig;
    PRMActs(PRMKeyLoopVideos, @"video playDidEnd");
}

%end

// Asked again each time a video is loaded, which may happen after the viewer
// appeared. A View once video still plays once.
%hook LSMediaViewerVideoSettings

+ (BOOL)isAutoLoopEnabledForMailbox:(id)mailbox config:(id)config {
    BOOL original = %orig;
    [PRMDebug noteHook:@"video loop setting"];
    if (original || PSGAskQuietly(config, @selector(isViewOnce))) return original;
    return PRMActs(PRMKeyLoopVideos, @"video loop setting");
}

%end
