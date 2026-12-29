#import "PRMDebug.h"
#import "PRMPrefs.h"
#import "PSGHiddenTabs.h"
#import "PSGProofs.h"
#import "PSGCheckList.h"
#import "PSGTour.h"

// The diameter of a floating button, and the size of its icon as a share of it.
static const CGFloat kFloatingSize = 50.0;
static const CGFloat kFloatingGlyphRatio = 0.38;
static const CGFloat kFloatingEdgeInset = 16.0;

// How high Messenger's own floating button sits, and the step that clears it:
// its 52 points plus a gap of 16.
static const CGFloat kHostSlotLift = 65.0;
static const CGFloat kStackedExtra = 68.0;

// How long dragged buttons stay put, and how close to the edge they may come.
static const NSTimeInterval kReturnDelay = 4.0;
static const CGFloat kDragEdgeInset = 4.0;

static UIButton *gButton = nil;
#if PRIMESENGER_DEBUG
static UIButton *gScope = nil;
#endif

// How far the buttons were dragged from their place, zero at rest. They move
// together, so the report button stays above the settings button.
static CGPoint gStackOffset = {0.0, 0.0};
static NSUInteger gReturnGeneration = 0;

// Raised while the keyboard shows, when the buttons are hidden.
static BOOL gKeyboardUp = NO;

@implementation PRMDebug

+ (void)arm {
#if PRIMESENGER_DEBUG
    PSGCheckArm();
    PSGTourArm();
#endif
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self
               selector:@selector(applicationDidBecomeActive)
                   name:UIApplicationDidBecomeActiveNotification
                 object:nil];
    [center addObserver:self
               selector:@selector(returnButtonToSlot)
                   name:UIApplicationWillEnterForegroundNotification
                 object:nil];
    [center addObserver:self
               selector:@selector(keyboardFrameChanged:)
                   name:UIKeyboardWillChangeFrameNotification
                 object:nil];
    [center addObserver:self
               selector:@selector(keyboardFrameChanged:)
                   name:UIKeyboardDidHideNotification
                 object:nil];
}

// The window of Messenger exists a moment after it becomes active, and FLEX
// needs a little longer. FLEX forgets it was open, so its switch is applied again.
+ (void)applicationDidBecomeActive {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [self installButton]; });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [self applyFlexState]; });
}

+ (UIWindow *)keyWindow {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.isKeyWindow) return window;
        }
    }
    return nil;
}

+ (UIViewController *)frontController {
    UIViewController *front = [self keyWindow].rootViewController;
    while (front.presentedViewController != nil) front = front.presentedViewController;
    return front;
}

#pragma mark - The record behind the Compatibility page

+ (void)noteHook:(NSString *)name {
#if PRIMESENGER_DEBUG
    PSGProofNote(PSGProofAsked, name);
#endif
}

+ (void)noteAction:(NSString *)name {
#if PRIMESENGER_DEBUG
    PSGProofNote(PSGProofActed, name);
#endif
}

+ (void)noteReady:(NSString *)name {
#if PRIMESENGER_DEBUG
    PSGProofNote(PSGProofReady, name);
#endif
}

+ (void)noteFailure:(NSString *)name detail:(NSString *)detail {
#if PRIMESENGER_DEBUG
    PSGProofFail(name, detail);
#endif
}

+ (BOOL)owesProof:(NSString *)name {
#if PRIMESENGER_DEBUG
    return PSGProofCount(PSGProofActed, @[name]) + PSGProofCount(PSGProofReady, @[name]) == 0;
#else
    return NO;
#endif
}

+ (BOOL)stages:(NSString *)name {
#if PRIMESENGER_DEBUG
    return PSGProofIsStaged(name);
#else
    return NO;
#endif
}

#pragma mark - The log of Record activity

#if PRIMESENGER_DEBUG

static const NSUInteger kMaxLogLines = 4000;
static NSMutableArray<NSString *> *gLog = nil;

// The log is filled and read on this queue only.
static dispatch_queue_t PRMLogQueue(void) {
    static dispatch_queue_t queue = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.primesenger.log", DISPATCH_QUEUE_SERIAL);
        gLog = [NSMutableArray array];
    });
    return queue;
}

+ (BOOL)recording {
    return [PRMPrefs isEnabled:PRMKeyDebugEnabled];
}

+ (void)log:(NSString *)format, ... {
    if (![self recording]) return;
    va_list args;
    va_start(args, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);

    NSTimeInterval stamp = [NSDate timeIntervalSinceReferenceDate];
    dispatch_async(PRMLogQueue(), ^{
        [gLog addObject:[NSString stringWithFormat:@"%8.3f  %@", fmod(stamp, 1000.0), line]];
        while (gLog.count > kMaxLogLines) [gLog removeObjectAtIndex:0];
    });
}

+ (NSString *)logText {
    __block NSString *text = nil;
    dispatch_sync(PRMLogQueue(), ^{ text = [gLog componentsJoinedByString:@"\n"]; });
    return text;
}

#else

+ (BOOL)recording {
    return NO;
}

+ (void)log:(NSString *)format, ... {
}

#endif

#pragma mark - Placing the floating buttons

+ (void)installButton {
    [self installFloatingButton];
#if PRIMESENGER_DEBUG
    [self installScope];
#endif
}

// Shown on demand, and whenever the Menu tab is hidden: settings live under that
// tab. Accounts with the menu at the top of the chat list always have a way in.
+ (BOOL)floatingButtonWanted {
    return [PRMPrefs isEnabled:PRMKeyFloatingButton] || PSGMenuTabIsHidden();
}

// Drawn like Messenger's own floating button: a plain circle with a soft
// shadow, here with the sparkles that stand for PrimeSenger.
+ (void)installFloatingButton {
    UIWindow *window = [self keyWindow];
    if (window == nil) return;
    if (![self floatingButtonWanted]) {
        [gButton removeFromSuperview];
        gButton = nil;
        return;
    }
    if (gButton.superview != window) {
        [gButton removeFromSuperview];
        UIButton *button = [self circleWithSymbol:@"sparkles" action:@selector(openSettings)];
        button.backgroundColor = [UIColor systemBackgroundColor];
        button.tintColor = [UIColor labelColor];
        button.layer.shadowColor = [UIColor blackColor].CGColor;
        button.layer.shadowOpacity = 0.16;
        button.layer.shadowRadius = 10.0;
        button.layer.shadowOffset = CGSizeMake(0.0, 3.0);
        button.accessibilityLabel = @"PrimeSenger settings";
        button.alpha = 0.0;
        [window addSubview:button];
        gButton = button;
    }
    [self settle:gButton inWindow:window];
}

#if PRIMESENGER_DEBUG
// White on near-black, so it never reads as the settings button. Holding it
// turns FLEX on or off.
+ (void)installScope {
    UIWindow *window = [self keyWindow];
    if (window == nil) return;
    if (![self recording]) {
        [gScope removeFromSuperview];
        gScope = nil;
        return;
    }
    if (gScope.superview != window) {
        [gScope removeFromSuperview];
        UIButton *scope = [self circleWithSymbol:@"stethoscope" action:@selector(openCompatibilityReport)];
        scope.backgroundColor = [UIColor colorWithWhite:0.09 alpha:0.82];
        scope.tintColor = [UIColor whiteColor];
        scope.layer.borderWidth = 1.0;
        scope.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
        scope.accessibilityLabel = @"Compatibility report";
        UILongPressGestureRecognizer *hold =
            [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleHold:)];
        hold.minimumPressDuration = 0.6;
        [scope addGestureRecognizer:hold];
        scope.alpha = 0.0;
        [window addSubview:scope];
        gScope = scope;
    }
    [self settle:gScope inWindow:window];
}

+ (void)handleHold:(UILongPressGestureRecognizer *)hold {
    if (hold.state != UIGestureRecognizerStateBegan) return;
    [PRMPrefs setEnabled:![PRMPrefs isEnabled:PRMKeyFlexEnabled] forKey:PRMKeyFlexEnabled];
    [self applyFlexState];
}
#endif

+ (UIButton *)circleWithSymbol:(NSString *)symbol action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.bounds = CGRectMake(0.0, 0.0, kFloatingSize, kFloatingSize);
    button.layer.cornerRadius = kFloatingSize / 2.0;
    button.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin;
    UIImageSymbolConfiguration *configuration =
        [UIImageSymbolConfiguration configurationWithPointSize:kFloatingSize * kFloatingGlyphRatio
                                                        weight:UIImageSymbolWeightSemibold];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:configuration]
            forState:UIControlStateNormal];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [button addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self
                                                                         action:@selector(handlePan:)]];
    return button;
}

// Puts a button in its place, over everything, and lets it appear.
+ (void)settle:(UIButton *)button inWindow:(UIWindow *)window {
    [self layoutStackInWindow:window];
    [window bringSubviewToFront:button];
    if (button.alpha < 1.0 && !gKeyboardUp) {
        [UIView animateWithDuration:0.18 animations:^{ button.alpha = 1.0; }];
    }
}

#pragma mark - Where they sit

// Above the tab bar, where Messenger puts its own floating button, or one step
// higher while the Meta AI button is there.
+ (CGRect)slotInWindow:(UIWindow *)window {
    CGFloat left = window.bounds.size.width - window.safeAreaInsets.right - kFloatingEdgeInset - kFloatingSize;
    CGFloat lift = window.safeAreaInsets.bottom + kHostSlotLift;
    if (![PRMPrefs isEnabled:PRMKeyHideMetaAIButton]) lift += kStackedExtra;
    return CGRectMake(left, window.bounds.size.height - lift - kFloatingSize, kFloatingSize, kFloatingSize);
}

#if PRIMESENGER_DEBUG
// One step above the settings button, or in its place when it does not show.
+ (CGRect)scopeSlotInWindow:(UIWindow *)window {
    CGRect slot = [self slotInWindow:window];
    return gButton.superview == window ? CGRectOffset(slot, 0.0, -kStackedExtra) : slot;
}
#endif

// Both buttons at their place, shifted together by the current drag.
+ (void)layoutStackInWindow:(UIWindow *)window {
    if (gButton.superview == window) {
        gButton.frame = CGRectOffset([self slotInWindow:window], gStackOffset.x, gStackOffset.y);
    }
#if PRIMESENGER_DEBUG
    if (gScope.superview == window) {
        gScope.frame = CGRectOffset([self scopeSlotInWindow:window], gStackOffset.x, gStackOffset.y);
    }
#endif
}

+ (void)keyboardFrameChanged:(NSNotification *)note {
    CGRect final = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGFloat screenHeight = UIScreen.mainScreen.bounds.size.height;
    BOOL up = CGRectGetMinY(final) < screenHeight - 1.0 && final.size.height > 0.0;
    if (up == gKeyboardUp) return;
    gKeyboardUp = up;

    CGFloat alpha = up ? 0.0 : 1.0;
    [UIView animateWithDuration:0.2 animations:^{
        gButton.alpha = alpha;
#if PRIMESENGER_DEBUG
        gScope.alpha = alpha;
#endif
    }];
}

#pragma mark - Dragging

// Either button drags both, which glide back a few seconds after the last drag.
+ (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIWindow *window = pan.view.window;
    if (window == nil) return;
    if (pan.state == UIGestureRecognizerStateBegan) gReturnGeneration++;

    CGPoint delta = [pan translationInView:window];
    [pan setTranslation:CGPointZero inView:window];
    gStackOffset = [self clampedOffset:CGPointMake(gStackOffset.x + delta.x, gStackOffset.y + delta.y)
                              inWindow:window];
    [self layoutStackInWindow:window];

    UIGestureRecognizerState state = pan.state;
    if (state != UIGestureRecognizerStateEnded && state != UIGestureRecognizerStateCancelled) return;
    NSUInteger mine = ++gReturnGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kReturnDelay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (mine == gReturnGeneration) [self returnButtonToSlot];
    });
}

// The offset that keeps every button on screen.
+ (CGPoint)clampedOffset:(CGPoint)offset inWindow:(UIWindow *)window {
    CGRect rest = CGRectNull;
    if (gButton.superview == window) rest = CGRectUnion(rest, [self slotInWindow:window]);
#if PRIMESENGER_DEBUG
    if (gScope.superview == window) rest = CGRectUnion(rest, [self scopeSlotInWindow:window]);
#endif
    if (CGRectIsNull(rest)) return CGPointZero;

    CGRect area = CGRectInset(window.bounds, kDragEdgeInset, kDragEdgeInset);
    offset.x = MAX(CGRectGetMinX(area) - CGRectGetMinX(rest),
                   MIN(CGRectGetMaxX(area) - CGRectGetMaxX(rest), offset.x));
    offset.y = MAX(CGRectGetMinY(area) - CGRectGetMinY(rest),
                   MIN(CGRectGetMaxY(area) - CGRectGetMaxY(rest), offset.y));
    return offset;
}

// Nothing is stored: a move is temporary, and a relaunch starts from the slots.
+ (void)returnButtonToSlot {
    if (CGPointEqualToPoint(gStackOffset, CGPointZero)) return;
    gStackOffset = CGPointZero;
    gReturnGeneration++;

    UIWindow *window = gButton.window;
#if PRIMESENGER_DEBUG
    if (window == nil) window = gScope.window;
#endif
    if (window == nil) return;
    [UIView animateWithDuration:0.28
                          delay:0.0
         usingSpringWithDamping:0.82
          initialSpringVelocity:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState
                     animations:^{ [self layoutStackInWindow:window]; }
                     completion:nil];
}

@end

BOOL PRMActs(NSString *key, NSString *name) {
    BOOL on = [PRMPrefs isEnabled:key];
    if (on) [PRMDebug noteAction:name];
    else [PRMDebug noteReady:name];
    return on;
}
