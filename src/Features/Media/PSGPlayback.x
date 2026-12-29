// How a video plays in full screen: with its sound, and at the chosen speed from
// the moment it starts.

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PSGRuntime.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

// Messenger's number for a video that is playing.
static const NSInteger kPSGPlayerPlaying = 3;

// The last video that took the chosen speed, left on its screen.
static const char kPSGSpedMedia;

static float PSGChosenRate(void) {
    return [PRMPrefs isEnabled:PRMKeySpeed2] ? 2.0f : 1.5f;
}

// Whether the page on screen holds a video: photos are asked about as well.
static BOOL PSGShowsVideo(id viewer) {
    id media = PSGIvar(PSGValue(viewer, @selector(_currentThreadMediaViewerBucketViewController)), "_currentMediaVC");
    return [PSGIvar(media, "_mediaContentVC") isKindOfClass:objc_getClass("LSMediaVideoViewController")];
}

%hook LSThreadMediaViewerContentController

- (BOOL)isAudioMuted {
    BOOL original = %orig;
    [PRMDebug noteHook:@"sound on open"];
    if ([PRMDebug stages:@"sound on open"]) original = YES;
    if (!original) return NO;
    if (!PSGShowsVideo(self)) return ![PRMPrefs isEnabled:PRMKeySoundOnOpen];
    return !PRMActs(PRMKeySoundOnOpen, @"sound on open");
}

%end

#pragma mark - Messenger's speed menu

// Ticks the speed in that menu, which always lists the same four in order. Some
// videos have controls without a menu.
static void PSGTickMenuRate(UIView *controls, float rate) {
    float *shown = PSGSlot(controls, "_currentPlaybackSpeed");
    if (shown == NULL) return;
    *shown = rate;

    static const float rates[] = {0.5f, 1.0f, 1.5f, 2.0f};
    UIButton *button = PSGIvar(controls, "_settingsButton");
    if (![button isKindOfClass:[UIButton class]]) return;

    NSMutableArray<UIMenuElement *> *entries = [button.menu.children mutableCopy];
    for (NSUInteger index = 0; index < entries.count; index++) {
        UIMenu *speeds = (UIMenu *)entries[index];
        if (![speeds isKindOfClass:[UIMenu class]] || speeds.children.count != 4) continue;

        NSMutableArray<UIMenuElement *> *ticked = [NSMutableArray array];
        for (UIMenuElement *element in speeds.children) {
            if (![element isKindOfClass:[UIAction class]]) return;
            UIAction *action = [(UIAction *)element copy];
            action.state = rates[ticked.count] == rate ? UIMenuElementStateOn : UIMenuElementStateOff;
            [ticked addObject:action];
        }
        entries[index] = [speeds menuByReplacingChildren:ticked];
        button.menu = [button.menu menuByReplacingChildren:entries];
        return;
    }
}

#pragma mark - Speed

// The full screen showing this video, nil when it plays in a chat or a story.
static UIResponder *PSGFullScreenOwner(UIView *player) {
    Class viewer = objc_getClass("LSMediaVideoViewController");
    UIResponder *owner = player;
    while (owner != nil && ![owner isKindOfClass:viewer]) owner = owner.nextResponder;
    return owner;
}

// The first start of a video takes the chosen speed. Later starts take the
// one the menu shows, so a speed picked by hand is kept.
static void PSGApplySpeed(UIView *player) {
    UIResponder *owner = PSGFullScreenOwner(player);
    NSString *media = PSGIvar(owner, "_mediaId");
    if (media == nil) return;

    UIView *controls = PSGIvar(owner, "_videoControlsView");
    BOOL first = ![media isEqual:objc_getAssociatedObject(owner, &kPSGSpedMedia)];
    if (!(first ? PRMActs(PRMKeySpeed, @"speed") : [PRMPrefs isEnabled:PRMKeySpeed])) return;
    float *shown = PSGSlot(controls, "_currentPlaybackSpeed");
    float rate = first || shown == NULL ? PSGChosenRate() : *shown;

    if (first) {
        objc_setAssociatedObject(owner, &kPSGSpedMedia, media, OBJC_ASSOCIATION_COPY_NONATOMIC);
        PSGTickMenuRate(controls, rate);
    }
    if (rate == 1.0f) return;
    ((void (*)(id, SEL, float, id))objc_msgSend)(player, @selector(setRate:callsite:), rate, @"primesenger");
}

%hook LSVideoPlayerView

- (void)setState:(NSInteger)state {
    %orig;
    if (state != kPSGPlayerPlaying) return;
    [PRMDebug noteHook:@"speed"];
    PSGApplySpeed((UIView *)self);
}

// Messenger sets a rate itself in two places: story previews, which follow
// the switch, and its own speed menu, whose choice is left alone.
- (void)setRate:(float)rate callsite:(id)callsite {
    BOOL preview = [callsite isKindOfClass:[NSString class]] && [callsite isEqualToString:@"story_preview"];
    BOOL faster = preview && rate == 1.0f && PRMActs(PRMKeySpeed, @"speed");
    %orig(faster ? PSGChosenRate() : rate, callsite);
}

%end
