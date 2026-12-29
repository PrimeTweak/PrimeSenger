// The message field of a chat: the keyboard stays down when the chat opens, and
// the one-tap emoji next to the field gives way to a send button.

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PSGRuntime.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// Raised while the message field is being used.
static BOOL gFieldFocused = NO;

// Left on a chat whose field was used: from then on, the keyboard is no longer
// kept down.
static const char kPSGFieldUsed;

#pragma mark - Keyboard

// Messenger reaches the first two only when it is about to raise the keyboard.
%hook LSComposerViewController

- (void)_autoOpenKeyboardAfterOpenComposerView {
    if (!PRMActs(PRMKeyNoAutoKeyboard, @"auto keyboard")) %orig;
}

- (void)_scheduleAutoOpenKeyboardAfterOpenComposerView {
    // A chat that opens starts with its field unused, whatever the last one left.
    gFieldFocused = NO;
    if (!PRMActs(PRMKeyNoAutoKeyboard, @"auto keyboard")) %orig;
}

// The other way up: a chat with a draft, or one opened to be written in, takes
// the keyboard as its text comes back.
- (void)_makeTextViewFirstResponderWithTLTVEventContext:(id)context
                                     shouldSetCollapsing:(BOOL)collapsing
                                              asAutoOpen:(BOOL)automatic {
    [PRMDebug noteHook:@"restored keyboard"];
    BOOL used = objc_getAssociatedObject(self, &kPSGFieldUsed) != nil;
    if (used || !PRMActs(PRMKeyNoAutoKeyboard, @"restored keyboard")) %orig;
}

- (void)textViewDidBeginEditing:(id)textView {
    %orig;
    gFieldFocused = YES;
    objc_setAssociatedObject(self, &kPSGFieldUsed, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)textViewDidEndEditing:(id)textView {
    %orig;
    gFieldFocused = NO;
}

// A swipe down puts the keyboard away through here instead.
- (void)_resignTextViewFirstResponderIfNeeded {
    %orig;
    gFieldFocused = NO;
}

%end

#pragma mark - Quick reaction

static UIButton *PSGSendButton(UIView *view) {
    UIButton *send = PSGIvar(view, "_sendButton");
    return [send isKindOfClass:[UIButton class]] ? send : nil;
}

// Messenger keeps no name for the emoji button: it is the one next to the send
// button that is not the send button.
static UIButton *PSGEmojiButton(UIView *view, UIButton *send) {
    if (send == nil) return nil;
    UIButton *emoji = nil;
    for (UIView *child in view.subviews) {
        if ([child isKindOfClass:[UIButton class]] && child != send) emoji = (UIButton *)child;
        for (UIView *leaf in child.subviews) {
            if ([leaf isKindOfClass:[UIButton class]] && leaf != send) emoji = (UIButton *)leaf;
        }
    }
    return emoji;
}

// While the field is used, the emoji button looks and works like the send
// button. The rest of the time it is hidden.
static void PSGDressEmojiAsSend(UIButton *emoji, UIButton *send) {
    // What the send button does is copied first: dressed without it, the button
    // would look like Send and still send the emoji.
    id target = send.allTargets.anyObject;
    NSString *action = target != nil
        ? [send actionsForTarget:target forControlEvent:UIControlEventTouchUpInside].firstObject : nil;
    if (!gFieldFocused || action == nil) {
        if (!emoji.hidden) emoji.hidden = YES;
        return;
    }

    if (![[emoji actionsForTarget:target forControlEvent:UIControlEventTouchUpInside] containsObject:action]) {
        [emoji removeTarget:nil action:NULL forControlEvents:UIControlEventTouchUpInside];
        [emoji addTarget:target action:NSSelectorFromString(action) forControlEvents:UIControlEventTouchUpInside];
    }
    if ([emoji titleForState:UIControlStateNormal].length > 0) [emoji setTitle:@"" forState:UIControlStateNormal];
    UIImage *glyph = [send imageForState:UIControlStateNormal];
    if (glyph != nil && [emoji imageForState:UIControlStateNormal] != glyph) {
        [emoji setImage:glyph forState:UIControlStateNormal];
    }
    if (emoji.hidden) emoji.hidden = NO;
}

%hook LSComposerActionView

- (void)setAction:(NSInteger)action animated:(BOOL)animated {
    %orig;
    [PRMDebug noteHook:@"quick reaction"];
    UIButton *send = PSGSendButton((UIView *)self);
    UIButton *emoji = PSGEmojiButton((UIView *)self, send);
    if (emoji != nil && PRMActs(PRMKeyHideQuickReaction, @"quick reaction")) PSGDressEmojiAsSend(emoji, send);
}

// Messenger may bring the emoji back whenever it lays the field out again.
- (void)layoutSubviews {
    %orig;
    if (![PRMPrefs isEnabled:PRMKeyHideQuickReaction]) return;
    UIButton *send = PSGSendButton((UIView *)self);
    UIButton *emoji = PSGEmojiButton((UIView *)self, send);
    if (emoji == nil) return;
    [PRMDebug noteAction:@"quick reaction"];
    PSGDressEmojiAsSend(emoji, send);
}

%end
