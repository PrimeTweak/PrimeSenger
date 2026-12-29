// The eye that sends a read receipt and the bell that silences a chat, placed
// among the buttons at the top of a chat so they look like Messenger's own.

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PSGReadReceipts.h"
#import "PSGRuntime.h"
#import "PSGSilence.h"
#import <objc/runtime.h>
#import <objc/message.h>

static const char kPSGEyeKey;
static const char kPSGBellKey;
static const char kPSGTargetKey;
static const NSInteger kPSGEyeTag = 0x50534701;
static const NSInteger kPSGBellTag = 0x50534702;

// The size of the call buttons and of their icons.
static const CGFloat kPSGButtonSide = 36.0;
static const CGFloat kPSGGlyphSize = 19.0;

#pragma mark - Lookups

static BOOL PSGOnScreen(UIView *view) {
    if (view.window == nil) return NO;
    for (UIView *node = view; node != nil; node = node.superview) {
        if (node.hidden || node.alpha <= 0.01) return NO;
    }
    return YES;
}

static BOOL PSGIsCallButton(UIView *view) {
    return [NSStringFromClass([view class]) rangeOfString:@"RTCCallButton"].location != NSNotFound;
}

static BOOL PSGHoldsCallButton(UIView *view, NSInteger depth) {
    if (PSGIsCallButton(view)) return YES;
    if (depth >= 4) return NO;
    for (UIView *child in view.subviews) {
        if (PSGHoldsCallButton(child, depth + 1)) return YES;
    }
    return NO;
}

// The row holding the call buttons, or the eye and the bell in a chat that has
// none, recognized by what is in it.
static UIStackView *PSGCallButtonStack(UIView *root, NSInteger depth) {
    if (root == nil || depth > 16) return nil;

    if ([root isKindOfClass:[UIStackView class]] && PSGOnScreen(root)) {
        for (UIView *child in ((UIStackView *)root).arrangedSubviews) {
            if (PSGIsCallButton(child) || child.tag == kPSGEyeTag || child.tag == kPSGBellTag) {
                return (UIStackView *)root;
            }
        }
    }
    for (UIView *child in root.subviews) {
        UIStackView *found = PSGCallButtonStack(child, depth + 1);
        if (found != nil) return found;
    }
    return nil;
}

// Looked for in the navigation bar first, where it is found sooner.
static UIStackView *PSGBarStack(UIViewController *host) {
    UIView *window = host.viewIfLoaded.window;
    if (window == nil) return nil;
    return PSGCallButtonStack(host.navigationController.navigationBar, 0) ?: PSGCallButtonStack(window, 0);
}

// Hidden before it goes: that is how Messenger learns a button left the bar.
static void PSGTakeAway(UIViewController *host, const void *key) {
    UIButton *button = objc_getAssociatedObject(host, key);
    if (button == nil) return;
    button.hidden = YES;
    [button removeFromSuperview];
    objc_setAssociatedObject(host, key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

#pragma mark - Buttons

static void PSGSetGlyph(UIButton *button, NSString *symbol, BOOL bright) {
    UIImageSymbolConfiguration *configuration =
        [UIImageSymbolConfiguration configurationWithPointSize:kPSGGlyphSize
                                                        weight:UIImageSymbolWeightRegular];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:configuration]
            forState:UIControlStateNormal];
    button.alpha = bright ? 1.0 : 0.45;
}

// A button does not keep what it calls, so the target is tied to it.
static UIButton *PSGMakeButton(NSInteger tag, NSString *label, id target) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.tag = tag;
    button.accessibilityLabel = label;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button.widthAnchor constraintEqualToConstant:kPSGButtonSide].active = YES;
    [button.heightAnchor constraintEqualToConstant:kPSGButtonSide].active = YES;
    [button addTarget:target action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
    objc_setAssociatedObject(button, &kPSGTargetKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return button;
}

// A firm knock for a refusal, a softer one for a tap that did something.
static void PSGKnock(BOOL done) {
    UIImpactFeedbackStyle style = done ? UIImpactFeedbackStyleMedium : UIImpactFeedbackStyleRigid;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:style] impactOccurred];
}

#pragma mark - The eye

static BOOL PSGEyeWanted(void) {
    return [PRMPrefs isEnabled:PRMKeyReadAnonymously];
}

// Always mode leaves the eye in place, struck through: it sends nothing.
static BOOL PSGManualAllowed(void) {
    return [PRMPrefs isEnabled:PRMKeyReadReceiptsManual] || [PRMPrefs isEnabled:PRMKeyReadOnReply];
}

static void PSGApplyEyeGlyph(UIButton *button) {
    BOOL allowed = PSGManualAllowed();
    PSGSetGlyph(button, allowed ? @"eye.fill" : @"eye.slash.fill", allowed);
}

@interface PSGReceiptEye : NSObject
@property (nonatomic, weak) UIViewController *host;
@end

@implementation PSGReceiptEye

- (void)tapped:(UIButton *)button {
    BOOL sent = PSGManualAllowed() && [PSGReadReceipts sendReceiptOn:[PSGReadReceipts messageListIn:self.host]];
    PSGKnock(sent);
    // Dimmed once used, so the color of Messenger's buttons is kept.
    if (sent) [UIView animateWithDuration:0.2 animations:^{ button.alpha = 0.4; }];
}

@end

static UIButton *PSGEyeFor(UIViewController *host) {
    UIButton *button = objc_getAssociatedObject(host, &kPSGEyeKey);
    if (button == nil) {
        PSGReceiptEye *eye = [[PSGReceiptEye alloc] init];
        eye.host = host;
        button = PSGMakeButton(kPSGEyeTag, @"Mark as read", eye);
        objc_setAssociatedObject(host, &kPSGEyeKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    PSGApplyEyeGlyph(button);
    return button;
}

#pragma mark - The bell

// The names a chat goes by. Notifications carry its thread key when it is
// encrypted and its Facebook ID otherwise.
static NSArray<NSString *> *PSGThreadIdentifiers(UIViewController *host) {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    NSString *listed = [PSGSilence identifierForThreadKey:PSGValue(host, @selector(threadQueryKey))];
    if (listed != nil) [names addObject:listed];

    id model = PSGIvar(host, "_threadModel");
    if ([model respondsToSelector:@selector(threadFbId)]) {
        long long identifier = ((long long (*)(id, SEL))objc_msgSend)(model, @selector(threadFbId));
        NSString *name = [NSString stringWithFormat:@"%lld", identifier];
        if (identifier != 0 && ![names containsObject:name]) [names addObject:name];
    }
    return names;
}

@interface PSGSilenceBell : NSObject
@property (nonatomic, weak) UIViewController *host;
@end

static void PSGApplyBellGlyph(UIButton *button, BOOL silenced) {
    PSGSetGlyph(button, silenced ? @"bell.slash.fill" : @"bell.fill", silenced);
    button.accessibilityLabel = silenced ? @"Stop silencing this chat" : @"Silence this chat";
}

@implementation PSGSilenceBell

- (void)tapped:(UIButton *)button {
    NSArray<NSString *> *names = PSGThreadIdentifiers(self.host);
    PSGKnock(names.count > 0);
    if (names.count == 0) {
        [PRMDebug log:@"bell: Messenger did not say which chat this is"];
        return;
    }
    BOOL silenced = ![PSGSilence isSilenced:names];
    [PSGSilence setSilenced:silenced identifiers:names];
    PSGApplyBellGlyph(button, silenced);
    [PRMDebug log:@"bell: chat %@ %@", [names componentsJoinedByString:@", "], silenced ? @"silenced" : @"heard again"];
}

@end

static UIButton *PSGBellFor(UIViewController *host, BOOL silenced) {
    UIButton *button = objc_getAssociatedObject(host, &kPSGBellKey);
    if (button == nil) {
        PSGSilenceBell *bell = [[PSGSilenceBell alloc] init];
        bell.host = host;
        button = PSGMakeButton(kPSGBellTag, nil, bell);
        objc_setAssociatedObject(host, &kPSGBellKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    PSGApplyBellGlyph(button, silenced);
    return button;
}

#pragma mark - Placement

// Places the bell next to the eye, or brings it in line with the stored list.
static void PSGSyncBell(UIViewController *host) {
    if (![PRMPrefs isEnabled:PRMKeySilencedChats]) {
        PSGTakeAway(host, &kPSGBellKey);
        if ([PRMDebug owesProof:@"silence bell"] && PSGBarStack(host) != nil) [PRMDebug noteReady:@"silence bell"];
        return;
    }

    UIStackView *stack = PSGBarStack(host);
    UIButton *existing = stack ? (UIButton *)[stack viewWithTag:kPSGBellTag]
                               : objc_getAssociatedObject(host, &kPSGBellKey);
    if (stack == nil && existing == nil) return;

    // A chat silenced under one of its names is completed with the others.
    NSArray<NSString *> *identifiers = PSGThreadIdentifiers(host);
    BOOL silenced = [PSGSilence isSilenced:identifiers];
    if (silenced) [PSGSilence setSilenced:YES identifiers:identifiers];

    if (existing != nil) {
        PSGApplyBellGlyph(existing, silenced);
        return;
    }

    // After the eye when it is there, first otherwise.
    NSInteger index = [stack viewWithTag:kPSGEyeTag] != nil ? 1 : 0;
    [stack insertArrangedSubview:PSGBellFor(host, silenced) atIndex:index];
    [PRMDebug noteAction:@"silence bell"];
}

// Placed again on every pass, since Messenger drops the eye when it rebuilds
// its bar.
static void PSGSyncEye(UIViewController *host) {
    if (!PSGEyeWanted()) {
        PSGTakeAway(host, &kPSGEyeKey);
        return;
    }

    UIStackView *stack = PSGBarStack(host);
    UIButton *existing = stack ? (UIButton *)[stack viewWithTag:kPSGEyeTag]
                               : objc_getAssociatedObject(host, &kPSGEyeKey);
    if (stack == nil && existing == nil) return;

    if (existing != nil) {
        PSGApplyEyeGlyph(existing);
        return;
    }

    // Index 0 places it before the call buttons.
    [stack insertArrangedSubview:PSGEyeFor(host) atIndex:0];
}

#pragma mark - Chats without call buttons

// What rebuilds the bar of a chat, held while it does.
static __weak id gBarManager = nil;

static UIViewController *PSGChatOf(id manager) {
    id chat = PSGValue(manager, @selector(delegate));
    return [chat isKindOfClass:[UIViewController class]] ? chat : nil;
}

// The buttons Messenger is about to show, with the eye and the bell in front
// when no call button is among them to be placed next to.
static NSArray *PSGWithEyeAndBell(NSArray *buttons, UIViewController *host) {
    for (UIView *button in buttons) {
        if (![button isKindOfClass:[UIView class]] || PSGHoldsCallButton(button, 0)) return buttons;
    }

    NSMutableArray *all = [NSMutableArray array];
    if (PSGEyeWanted()) [all addObject:PSGEyeFor(host)];
    if (PRMActs(PRMKeySilencedChats, @"silence bell")) {
        [all addObject:PSGBellFor(host, [PSGSilence isSilenced:PSGThreadIdentifiers(host)])];
    }
    if (all.count == 0) return buttons;
    [PRMDebug noteAction:@"bar without calls"];
    [all addObjectsFromArray:buttons ?: @[]];
    return all;
}

// Under Liquid Glass, Messenger hands its buttons to the iOS bar and leaves
// its own title view without any.
static BOOL PSGUsesSystemBar(UIViewController *host) {
    SEL getter = @selector(navBarForwardsRightBarButtonItemsToNavigationItem);
    return [host respondsToSelector:getter] && ((BOOL (*)(id, SEL))objc_msgSend)(host, getter);
}

// The chat a title view belongs to, nil when its buttons go elsewhere. Another
// chat may have rebuilt its bar since, so the view has to be the one at hand.
static UIViewController *PSGChatShowing(id titleView) {
    id manager = gBarManager;
    UIViewController *host = PSGChatOf(manager);
    id shown = PSGValue(PSGValue(manager, @selector(titleViewRendererLoader)), @selector(item));
    if (host == nil || shown == nil || shown != titleView) return nil;
    return PSGUsesSystemBar(host) ? nil : host;
}

#pragma mark - Hooks

%hook MSGThreadViewController

- (void)viewDidLoad {
    %orig;
    PSGSyncEye((UIViewController *)self);
    PSGSyncBell((UIViewController *)self);
}

// The bar is built during layout, so its buttons only exist from here on.
- (void)viewDidLayoutSubviews {
    %orig;
    PSGSyncEye((UIViewController *)self);
    PSGSyncBell((UIViewController *)self);
}

%end

// Messenger rebuilds the buttons of its bar here, so the eye and the bell are
// placed again right after.
%hook MSGThreadViewNavBarManager

- (void)updateRightBarButtonItems {
    gBarManager = self;
    %orig;

    // Placing a button makes Messenger lay its bar out, and maybe rebuild it
    // again. The flag keeps that from going round in circles.
    static BOOL syncing = NO;
    UIViewController *owner = PSGChatOf(self);
    if (syncing || owner == nil) return;

    syncing = YES;
    PSGSyncEye(owner);
    PSGSyncBell(owner);
    syncing = NO;
}

// The buttons on their way to the iOS bar, where each becomes an item.
- (void)_forwardRightBarButtonViews:(NSArray *)buttons {
    [PRMDebug noteHook:@"bar without calls"];
    UIViewController *host = PSGChatOf(self);
    NSArray *all = host != nil ? PSGWithEyeAndBell(buttons, host) : buttons;
    %orig(all);
}

%end

// Messenger hands every button of the bar over here, and lays them out.
%hook MSGThreadNavigationTitleViewDefaultRenderer

- (void)setRightBarButtons:(NSArray *)buttons toView:(id)titleView {
    [PRMDebug noteHook:@"bar without calls"];
    UIViewController *host = PSGChatShowing(titleView);
    NSArray *all = host != nil ? PSGWithEyeAndBell(buttons, host) : buttons;
    %orig(all, titleView);
}

%end
