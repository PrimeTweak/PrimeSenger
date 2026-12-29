#import "PSGTour.h"

#if PRIMESENGER_DEBUG

#import "PRMDebug.h"
#import "PSGCheckList.h"
#import "PSGMedia.h"
#import "PSGOpenChat.h"
#import "PSGProofs.h"
#import "PSGReadReceipts.h"
#import "PSGRuntime.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

// Outside the prefix of the settings, like the proofs. The step running is
// written down, so one that closes Messenger is known at the next launch.
static NSString *const kPSGStepKey = @"primesenger_check_step";
static NSString *const kPSGPendingKey = @"primesenger_check_pending";
static NSString *const kPSGClosed = @"Messenger closed on this screen, so the check skips it";

static NSString *const kPSGMenu = @"MSGMoreMenuViewController";
static NSString *const kPSGKeyboard = @"auto keyboard";

static const NSTimeInterval kPSGSettle = 0.4;
static const NSTimeInterval kPSGPoll = 0.25;
// How long a screen gets to open, then to bring its proofs once it shows. What
// comes over the network gets more.
static const NSTimeInterval kPSGOpening = 6.0;
static const NSTimeInterval kPSGProving = 2.5;
static const NSTimeInterval kPSGLoading = 5.0;
static const NSTimeInterval kPSGLaunchDelay = 4.0;
static const NSTimeInterval kPSGSecondsPerScreen = 5.0;
// A receipt may still leave just after a chat closed.
static const NSTimeInterval kPSGHoldAfter = 3.0;

static const NSUInteger kPSGMostChats = 5;
static const NSUInteger kPSGMostPages = 8;

// Messenger's numbers for what a message carries.
static const int kPSGPhoto = 2;
static const int kPSGVideo = 4;

#pragma mark - Asking Messenger's objects

static int PSGInteger(id owner, SEL getter) {
    return [owner respondsToSelector:getter] ? ((int (*)(id, SEL))objc_msgSend)(owner, getter) : 0;
}

static long long PSGLong(id owner, SEL getter) {
    return [owner respondsToSelector:getter] ? ((long long (*)(id, SEL))objc_msgSend)(owner, getter) : 0;
}

static BOOL PSGTell(id owner, SEL action) {
    if (![owner respondsToSelector:action]) return NO;
    ((void (*)(id, SEL))objc_msgSend)(owner, action);
    return YES;
}

#pragma mark - What is on screen

static UIWindow *gCover = nil;

static UIWindow *PSGMainWindow(void) {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.isKeyWindow && window != gCover) return window;
        }
    }
    return nil;
}

static BOOL PSGIsVisible(UIView *view) {
    for (UIView *node = view; node != nil; node = node.superview) if (node.hidden) return NO;
    return view.window != nil;
}

// The first view that fits, in any window of Messenger.
static UIView *PSGFindView(BOOL (^fits)(UIView *view)) {
    NSMutableArray<UIView *> *queue = [NSMutableArray array];
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) if (window != gCover) [queue addObject:window];
    }
    for (NSUInteger index = 0; index < queue.count; index++) {
        if (fits(queue[index])) return queue[index];
        [queue addObjectsFromArray:queue[index].subviews];
    }
    return nil;
}

static UIView *PSGViewNamed(NSString *name) {
    Class wanted = NSClassFromString(name);
    if (wanted == Nil) return nil;
    return PSGFindView(^BOOL(UIView *view) { return [view isKindOfClass:wanted] && PSGIsVisible(view); });
}

// The screen of that class in front of the user, nil when there is none.
static id PSGScreenNamed(NSString *name) {
    Class wanted = NSClassFromString(name);
    if (wanted == Nil) return nil;
    UIView *view = PSGFindView(^BOOL(UIView *candidate) {
        return [candidate.nextResponder isKindOfClass:wanted] && PSGIsVisible(candidate);
    });
    return view.nextResponder;
}

static id PSGChatList(void) {
    return PSGScreenNamed(@"_TtC20LightSpeedThreadList27MSGThreadListViewController");
}

static id PSGInbox(void) {
    return PSGScreenNamed(@"MSGInboxViewController");
}

// The open search. It belongs to the bar above the chats, so the chat list does
// not count it as its own.
static UISearchController *PSGSearch(void) {
    return PSGScreenNamed(@"UISearchController");
}

// Every screen now showing, from the back to the front, for the report.
static NSString *PSGFront(void) {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    PSGFindView(^BOOL(UIView *view) {
        UIResponder *owner = view.nextResponder;
        if ([owner isKindOfClass:[UIViewController class]] && PSGIsVisible(view)) {
            [names addObject:NSStringFromClass([owner class])];
        }
        return NO;
    });
    return [names componentsJoinedByString:@", "];
}

#pragma mark - Moving around

// Presses a tab, hidden or not. NO when the account does not have it.
static BOOL PSGOpenTab(NSString *identifier) {
    Class kind = NSClassFromString(@"_TtC15MDSModernTabBar15MDSModernTabBar");
    if (kind == Nil) return NO;
    UIView *bar = PSGFindView(^BOOL(UIView *view) { return [view isKindOfClass:kind]; });
    SEL find = @selector(viewForItem:);
    SEL press = @selector(didTapButton:);
    if (![bar respondsToSelector:find] || ![bar respondsToSelector:press]) return NO;
    for (UITabBarItem *item in PSGValue(bar, @selector(items))) {
        if (![item.accessibilityIdentifier isEqualToString:identifier]) continue;
        id button = ((id (*)(id, SEL, id))objc_msgSend)(bar, find, item);
        if (button == nil) return NO;
        ((void (*)(id, SEL, id))objc_msgSend)(bar, press, button);
        return YES;
    }
    return NO;
}

// The drawer behind the three bars, remembered as it opens so it can be closed.
static __weak id gDrawer = nil;

static void PSGWatchDrawers(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSString *name in @[@"MSGDrawerViewController", @"MSGOverlayDrawerController"]) {
            Method method = class_getInstanceMethod(NSClassFromString(name), @selector(openDrawer));
            if (method == NULL) continue;
            void (*original)(id, SEL) = (void (*)(id, SEL))method_getImplementation(method);
            method_setImplementation(method, imp_implementationWithBlock(^(id drawer) {
                gDrawer = drawer;
                original(drawer, @selector(openDrawer));
            }));
        }
    });
}

// Messenger may keep the keyboard down by itself. The chat the check opens is told
// to raise it, by the mark Messenger leaves on the chats where it does.
static void PSGStageKeyboard(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class composer = NSClassFromString(@"LSComposerViewController");
        SEL appeared = @selector(viewDidAppear:);
        Method method = class_getInstanceMethod(composer, appeared);
        Ivar raise = class_getInstanceVariable(composer, "_shouldAutoOpenKeyboardAfterEntry");
        if (method == NULL || raise == NULL) return;
        ptrdiff_t offset = ivar_getOffset(raise);
        void (*original)(id, SEL, BOOL) = (void (*)(id, SEL, BOOL))method_getImplementation(method);
        class_replaceMethod(composer, appeared, imp_implementationWithBlock(^(id screen, BOOL animated) {
            if (PSGProofIsStaged(kPSGKeyboard)) *(BOOL *)((uint8_t *)(__bridge void *)screen + offset) = YES;
            original(screen, appeared, animated);
        }), method_getTypeEncoding(method));
    });
}

// Presses the three bars over the chat list, through what Messenger tied to them.
static BOOL PSGOpenDrawer(void) {
    SEL press = @selector(_handleTapHamburgerButton);
    __block id keeper = nil;
    PSGFindView(^BOOL(UIView *view) {
        if (![view isKindOfClass:[UIControl class]]) return NO;
        for (id target in ((UIControl *)view).allTargets) {
            if ([target respondsToSelector:press]) keeper = target;
        }
        return keeper != nil;
    });
    return PSGTell(keeper, press);
}

#pragma mark - The cover

@interface PSGTourWindow : UIWindow
@end

@implementation PSGTourWindow

// The keyboard and the alerts stay with Messenger's own window.
- (BOOL)canBecomeKeyWindow {
    return NO;
}

@end

// Rounded to 5 seconds, since what Messenger loads makes it vary.
static NSInteger PSGTourSeconds(NSUInteger screens) {
    return MAX((NSInteger)round((double)screens * kPSGSecondsPerScreen / 5.0) * 5, 5);
}

#pragma mark - Messenger's own message

static UIColor *PSGShade(UIColor *light, UIColor *dark) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return traits.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : light;
    }];
}

static CGFloat PSGWidth(NSString *text, UIFont *font) {
    return ceil([text sizeWithAttributes:@{NSFontAttributeName: font}].width);
}

// Out of sight over the top of the screen, its shadow included.
static CGAffineTransform PSGAbove(UIView *pill) {
    return CGAffineTransformMakeTranslation(0.0, -pill.center.y - pill.bounds.size.height / 2.0 - 14.0);
}

static void PSGSlide(dispatch_block_t move, void (^done)(BOOL finished)) {
    [UIView animateWithDuration:0.8 delay:0.0 usingSpringWithDamping:1.0 initialSpringVelocity:0.0
                        options:UIViewAnimationOptionAllowUserInteraction animations:move completion:done];
}

@interface PSGTourStep : NSObject
@property (nonatomic, copy) NSString *screen;
@property (nonatomic, copy) NSString *label;
@property (nonatomic) NSTimeInterval patience;
// What Messenger is given on that screen for an option to change, by the name of
// its proof and in words. Nil for the screens taken as they are.
@property (nonatomic, copy) NSString *stages;
@property (nonatomic, copy) NSString *given;
// Opens the screen, then says so with nil, or with the reason it could not.
@property (nonatomic, copy) void (^open)(void (^opened)(NSString *reason));
@property (nonatomic, copy) BOOL (^shows)(void);
@property (nonatomic, copy) dispatch_block_t close;
@end

@implementation PSGTourStep
@end

@interface PSGTour : NSObject
@end

@implementation PSGTour {
    NSArray<PSGTourStep *> *_steps;
    BOOL _everything;
    NSUInteger _index;
    // Raised between screens, so what was still waiting on the last one does nothing.
    NSUInteger _generation;
    NSDate *_started;
    NSMutableArray<NSString *> *_journal;
    UIView *_pill;
    UILabel *_line;
    // The chats already read, in the order of the list, and the one now open.
    NSArray *_chats;
    NSUInteger _chat;
    // The chats searched to the end without a photo or a video, by kind.
    NSMutableDictionary<NSNumber *, NSMutableIndexSet *> *_barren;
    NSString *_pickerKey;
}

+ (PSGTour *)shared {
    static PSGTour *tour = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ tour = [[PSGTour alloc] init]; });
    return tour;
}

- (BOOL)running {
    return _journal != nil;
}

- (void)after:(NSTimeInterval)delay do:(dispatch_block_t)work {
    NSUInteger mine = _generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (mine != self->_generation) return;
        // What Messenger refuses with an exception ends the screen, not the check.
        @try {
            work();
        } @catch (NSException *problem) {
            [self conclude:[@"Stopped by Messenger: " stringByAppendingString:problem.name]];
        }
    });
}

// Looks again and again until something is true or the time is up.
- (void)wait:(NSTimeInterval)longest until:(BOOL (^)(void))ready then:(void (^)(BOOL ready))next {
    if (ready() || longest <= 0.0) {
        next(ready());
        return;
    }
    [self after:kPSGPoll do:^{ [self wait:longest - kPSGPoll until:ready then:next]; }];
}

// Drawn as Messenger draws its own message at the top of the screen: same pill,
// same text, same button, and it slides in the same way.
- (void)showCover {
    UIWindowScene *scene = PSGMainWindow().windowScene;
    if (scene == nil) return;
    gCover = [[PSGTourWindow alloc] initWithWindowScene:scene];
    gCover.windowLevel = UIWindowLevelAlert + 1.0;
    gCover.backgroundColor = [UIColor clearColor];

    UILabel *title = [[UILabel alloc] init];
    title.text = @"Checking options";
    title.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
    _line = [[UILabel alloc] init];
    _line.font = [UIFont systemFontOfSize:14.0];
    _line.text = @" ";
    UIStackView *words = [[UIStackView alloc] initWithArrangedSubviews:@[title, _line]];
    words.axis = UILayoutConstraintAxisVertical;
    words.spacing = 3.0;

    UIButton *cancel = [UIButton buttonWithType:UIButtonTypeSystem];
    [cancel setTitle:@"Cancel" forState:UIControlStateNormal];
    cancel.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
    cancel.tintColor = [UIColor labelColor];
    cancel.backgroundColor = PSGShade([UIColor colorWithWhite:0.0 alpha:0.04], [UIColor colorWithWhite:1.0 alpha:0.19]);
    cancel.layer.cornerRadius = 16.0;
    [cancel addTarget:self action:@selector(cancelTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[words, cancel]];
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 11.0;
    row.translatesAutoresizingMaskIntoConstraints = NO;

    _pill = [[UIView alloc] init];
    _pill.backgroundColor = PSGShade([UIColor whiteColor], [UIColor colorWithWhite:48.0 / 255.0 alpha:1.0]);
    _pill.layer.cornerRadius = 26.0;
    _pill.layer.shadowColor = [UIColor blackColor].CGColor;
    _pill.layer.shadowOpacity = 0.08;
    _pill.layer.shadowRadius = 14.0;
    _pill.layer.shadowOffset = CGSizeMake(0.0, 4.0);
    _pill.translatesAutoresizingMaskIntoConstraints = NO;
    [_pill addSubview:row];
    [gCover addSubview:_pill];

    // As wide as its longest line from the start, so it keeps still between screens.
    CGFloat widest = 0.0;
    for (NSUInteger index = 0; index < _steps.count; index++) {
        widest = MAX(widest, PSGWidth([self lineAt:index], _line.font));
    }
    [NSLayoutConstraint activateConstraints:@[
        [_pill.centerXAnchor constraintEqualToAnchor:gCover.centerXAnchor],
        [_pill.topAnchor constraintEqualToAnchor:gCover.safeAreaLayoutGuide.topAnchor constant:8.0],
        [_pill.leadingAnchor constraintGreaterThanOrEqualToAnchor:gCover.leadingAnchor constant:16.0],
        [row.topAnchor constraintEqualToAnchor:_pill.topAnchor constant:10.0],
        [row.bottomAnchor constraintEqualToAnchor:_pill.bottomAnchor constant:-10.0],
        [row.leadingAnchor constraintEqualToAnchor:_pill.leadingAnchor constant:20.0],
        [row.trailingAnchor constraintEqualToAnchor:_pill.trailingAnchor constant:-10.0],
        [_line.widthAnchor constraintGreaterThanOrEqualToConstant:widest],
        [cancel.widthAnchor constraintEqualToConstant:PSGWidth(@"Cancel", cancel.titleLabel.font) + 24.0],
        [cancel.heightAnchor constraintEqualToConstant:32.0],
    ]];
    gCover.hidden = NO;
    [gCover layoutIfNeeded];
    UIView *pill = _pill;
    pill.transform = PSGAbove(pill);
    PSGSlide(^{ pill.transform = CGAffineTransformIdentity; }, nil);
}

- (void)hideCover {
    UIWindow *cover = gCover;
    UIView *pill = _pill;
    gCover = nil;
    _pill = nil;
    _line = nil;
    cover.userInteractionEnabled = NO;
    PSGSlide(^{ pill.transform = PSGAbove(pill); }, ^(BOOL finished) { cover.hidden = YES; });
}

- (NSString *)lineAt:(NSUInteger)index {
    return [NSString stringWithFormat:@"%@ \u00b7 %lu of %lu", _steps[index].label, (unsigned long)index + 1,
                                      (unsigned long)_steps.count];
}

#pragma mark - Home

// Closes what is open over the chat list and comes back to it.
- (void)goHome {
    PSGSearch().active = NO;
    UIViewController *root = PSGMainWindow().rootViewController;
    if (root.presentedViewController != nil) [root dismissViewControllerAnimated:NO completion:nil];
    PSGTell(gDrawer, @selector(closeDrawer));
    gDrawer = nil;
    for (NSString *name in @[@"MSGThreadViewController", @"MSGSettingsViewController"]) {
        UIViewController *screen = PSGScreenNamed(name);
        [screen.navigationController popToRootViewControllerAnimated:NO];
    }
    PSGOpenTab(@"tabbar-chats");
}

- (void)goHomeThen:(dispatch_block_t)next {
    [self goHome];
    [self wait:3.0 until:^BOOL{ return PSGChatList() != nil && PSGSearch() == nil; } then:^(BOOL ready) {
        [self after:kPSGSettle do:next];
    }];
}

// The rows of the list that are chats, as Messenger describes them.
- (NSArray *)rowsOfList {
    NSMutableArray *models = [NSMutableArray array];
    id source = PSGIvar(PSGChatList(), "_dataSource");
    for (id row in PSGValue(source, @selector(inboxRows))) {
        if (PSGLong(row, @selector(adtValueSubtype)) != 0) continue;
        id model = PSGValue(row, @selector(inboxModel));
        if (PSGLong(model, @selector(threadKey)) != 0) [models addObject:model];
    }
    return models;
}

// A chat with nothing unread, and which is not a request or a suggestion.
static BOOL PSGIsRead(id model) {
    if (![model respondsToSelector:@selector(isUnread)]) return NO;
    if (PSGAskQuietly(model, @selector(isUnread)) || PSGInteger(model, @selector(unreadCount)) > 0) return NO;
    return !PSGAskQuietly(model, @selector(isFriendRequest)) && !PSGAskQuietly(model, @selector(isPymkSuggestion))
        && !PSGAskQuietly(model, @selector(hasPendingInvitation));
}

#pragma mark - Chats

- (void)openChat:(NSUInteger)number then:(void (^)(NSString *reason))next {
    [self goHomeThen:^{
        if (self->_chats == nil) {
            NSMutableArray *read = [NSMutableArray array];
            for (id model in [self rowsOfList]) {
                if (read.count < kPSGMostChats && PSGIsRead(model)) [read addObject:model];
            }
            self->_chats = read;
        }
        if (number >= self->_chats.count) {
            next(@"No read chat in the list");
            return;
        }

        id model = self->_chats[number];
        id session = PSGValue(PSGValue(PSGChatList(), @selector(mailbox)), @selector(authDataContext));
        self->_chat = number;
        NSString *problem = PSGShowChat(PSGLong(model, @selector(threadKey)),
            PSGInteger(model, @selector(threadType)), PSGInteger(model, @selector(mailboxType)), session, PSGInbox());
        if (problem != nil) {
            next(problem);
            return;
        }
        [self wait:4.0 until:^BOOL{ return PSGScreenNamed(@"MSGThreadViewController") != nil; } then:^(BOOL ready) {
            // The messages come a moment after the chat itself.
            [self after:2.0 * kPSGSettle do:^{ next(ready ? nil : @"The chat did not open"); }];
        }];
    }];
}

- (void)haveChatThen:(void (^)(NSString *reason))next {
    if (PSGScreenNamed(@"MSGThreadViewController") != nil) next(nil);
    else [self openChat:0 then:next];
}

#pragma mark - Photos and videos

// A single photo or video as chats show them, leaving out those that open once.
static int PSGKindOf(UIView *preview) {
    NSArray *models = PSGIvar(preview, "_attachmentModels");
    NSArray *views = PSGIvar(preview, "_previewViews");
    if (models.count != 1 || views.count != 1) return 0;
    id model = models.firstObject;
    if (PSGInteger(model, @selector(ephemeralMediaState)) != 0) return 0;
    if (PSGInteger(model, @selector(messageEphemeralStatus)) != 0) return 0;
    if (PSGAskQuietly(model, @selector(isViewOnce))) return 0;
    return PSGInteger(model, @selector(attachmentType));
}

static UIView *PSGPreviewOf(int kind) {
    Class wanted = NSClassFromString(@"LSMessageMediaPreviewView");
    if (wanted == Nil) return nil;
    return PSGFindView(^BOOL(UIView *view) {
        if (![view isKindOfClass:wanted] || !PSGIsVisible(view) || PSGKindOf(view) != kind) return NO;
        CGPoint middle = [view convertPoint:CGPointMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds))
                                     toView:nil];
        return CGRectContainsPoint(view.window.bounds, middle);
    });
}

// Presses it the way a finger does, past the part that reports the press.
static BOOL PSGPressPreview(UIView *preview) {
    id owner = PSGValue(preview, @selector(delegate));
    SEL press = @selector(componentDidTapMediaView:mediaViews:attachments:attachmentIndex:);
    if (![owner respondsToSelector:press]) return NO;
    NSArray *views = PSGIvar(preview, "_previewViews");
    ((void (*)(id, SEL, id, id, id, NSInteger))objc_msgSend)(
        owner, press, views.firstObject, views, PSGIvar(preview, "_attachmentModels"), 0);
    return YES;
}

// Reads the open chat page by page, from its last message to the older ones.
- (void)search:(int)kind page:(NSUInteger)page then:(void (^)(UIView *preview))next {
    UIView *preview = PSGPreviewOf(kind);
    UIScrollView *messages = (UIScrollView *)PSGViewNamed(@"MSGMessageListCollectionView");
    if (preview != nil || page >= kPSGMostPages || ![messages isKindOfClass:[UIScrollView class]]) {
        next(preview);
        return;
    }

    CGFloat top = -messages.adjustedContentInset.top;
    CGFloat bottom = MAX(top, messages.contentSize.height + messages.adjustedContentInset.bottom
                              - messages.bounds.size.height);
    CGPoint offset = messages.contentOffset;
    offset.y = page == 0 ? bottom : MAX(top, MIN(bottom, offset.y) - messages.bounds.size.height * 0.8);
    BOOL moves = page == 0 || fabs(offset.y - messages.contentOffset.y) > 1.0;
    [messages setContentOffset:offset animated:NO];
    // At the top, one more look: Messenger may be loading older messages.
    [self after:kPSGSettle do:^{ [self search:kind page:moves ? page + 1 : kPSGMostPages then:next]; }];
}

// Looks in the open chat first, then in the others.
- (void)find:(int)kind then:(void (^)(UIView *preview, NSString *reason))next {
    NSString *name = kind == kPSGPhoto ? @"photo" : @"video";
    [self haveChatThen:^(NSString *reason) {
        if (reason != nil) {
            next(nil, reason);
            return;
        }
        [self search:kind page:0 then:^(UIView *preview) {
            if (preview != nil) {
                next(preview, nil);
                return;
            }
            NSMutableIndexSet *barren = self->_barren[@(kind)] ?: [NSMutableIndexSet indexSet];
            self->_barren[@(kind)] = barren;
            [barren addIndex:self->_chat];
            NSUInteger other = 0;
            while ([barren containsIndex:other]) other++;
            if (other >= self->_chats.count) {
                next(nil, [NSString stringWithFormat:@"No %@ in the chats opened", name]);
                return;
            }
            [self openChat:other then:^(NSString *problem) {
                if (problem != nil) next(nil, problem);
                else [self find:kind then:next];
            }];
        }];
    }];
}

- (void)closeViewer {
    id page = PSGScreenNamed(@"LSThreadMediaViewerBucketViewController");
    if (PSGTell(PSGIvar(page, "_delegate"), @selector(dismissViewer))) return;
    [PSGMainWindow().rootViewController dismissViewControllerAnimated:NO completion:nil];
}

#pragma mark - The screens

- (PSGTourStep *)step:(NSString *)screen label:(NSString *)label {
    PSGTourStep *step = [[PSGTourStep alloc] init];
    step.screen = screen;
    step.label = label;
    step.patience = kPSGProving;
    step.close = ^{};
    return step;
}

- (PSGTourStep *)chatsStep {
    PSGTourStep *step = [self step:PSGScreenChats label:@"Chat list"];
    __weak PSGTour *tour = self;
    step.open = ^(void (^opened)(NSString *)) {
        [tour goHomeThen:^{
            UIView *list = [(UIViewController *)PSGChatList() viewIfLoaded];
            UIScrollView *scroll = nil;
            NSMutableArray<UIView *> *queue = list != nil ? [@[list] mutableCopy] : [NSMutableArray array];
            for (NSUInteger index = 0; index < queue.count && scroll == nil; index++) {
                if ([queue[index] isKindOfClass:[UITableView class]]) scroll = (UIScrollView *)queue[index];
                [queue addObjectsFromArray:queue[index].subviews];
            }
            [tour sweep:scroll left:4 then:^{ opened(nil); }];
        }];
    };
    step.shows = ^BOOL{ return PSGChatList() != nil; };
    return step;
}

// Suggestions come under the last chat, so the list is taken to its end and back.
- (void)sweep:(UIScrollView *)scroll left:(NSUInteger)left then:(dispatch_block_t)next {
    CGFloat top = -scroll.adjustedContentInset.top;
    CGFloat bottom = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.size.height;
    BOOL more = scroll != nil && left > 0 && bottom > top;
    [scroll setContentOffset:CGPointMake(scroll.contentOffset.x, more ? bottom : top) animated:NO];
    if (!more) {
        next();
        return;
    }
    [self after:kPSGSettle do:^{ [self sweep:scroll left:left - 1 then:next]; }];
}

- (PSGTourStep *)notificationsStep {
    PSGTourStep *step = [self step:PSGScreenNotifications label:@"Notifications"];
    __weak PSGTour *tour = self;
    step.open = ^(void (^opened)(NSString *)) {
        [tour goHomeThen:^{
            opened(PSGOpenTab(@"tabbar-jewel-notification-menu") ? nil : @"Your account has no Notifications tab");
        }];
    };
    step.shows = ^BOOL{
        return PSGScreenNamed(@"MSGJewelNotificationListViewController") != nil
            || PSGScreenNamed(@"_TtC25MSGJewelCoreUserInterface22MSGJewelListController") != nil;
    };
    return step;
}

- (PSGTourStep *)searchStep {
    PSGTourStep *step = [self step:PSGScreenSearch label:@"Search"];
    __weak PSGTour *tour = self;
    step.open = ^(void (^opened)(NSString *)) {
        [tour goHomeThen:^{
            opened(PSGTell(PSGInbox(), @selector(presentSearchBar)) ? nil : @"The search could not be opened");
        }];
    };
    step.shows = ^BOOL{ return PSGSearch() != nil; };
    step.close = ^{ PSGSearch().active = NO; };
    return step;
}

- (PSGTourStep *)chatStep {
    PSGTourStep *step = [self step:PSGScreenChat label:@"A chat"];
    step.stages = kPSGKeyboard;
    step.given = @"keyboard raised";
    __weak PSGTour *tour = self;
    step.open = ^(void (^opened)(NSString *)) { [tour openChat:0 then:opened]; };
    step.shows = ^BOOL{ return PSGScreenNamed(@"MSGThreadViewController") != nil; };
    return step;
}

// iOS asks before it lets an app see the photos. The check never brings that
// question up, and skips the picker instead.
static BOOL PSGSeesPhotos(void) {
    Class library = NSClassFromString(@"PHPhotoLibrary");
    SEL ask = @selector(authorizationStatusForAccessLevel:);
    if (![library respondsToSelector:ask]) return NO;
    static const NSInteger readAndWrite = 2, allowed = 3;
    return ((NSInteger (*)(id, SEL, NSInteger))objc_msgSend)(library, ask, readAndWrite) >= allowed;
}

- (PSGTourStep *)pickerStep {
    PSGTourStep *step = [self step:PSGScreenPicker label:@"Photo picker"];
    step.stages = @"hd preference";
    step.given = @"HD off";
    __weak PSGTour *tour = self;
    step.open = ^(void (^opened)(NSString *)) {
        if (!PSGSeesPhotos()) {
            opened(@"Messenger is not allowed to see your photos");
            return;
        }
        [tour haveChatThen:^(NSString *reason) {
            opened(reason ?: ([tour pressPicker] ? nil : @"The photo picker could not be opened"));
        }];
    };
    step.shows = ^BOOL{
        return PSGScreenNamed(@"LSMediaPickerViewController") != nil
            || PSGViewNamed(@"_TtC26MSGMediaPickerComposerView26MSGMediaPickerComposerView") != nil;
    };
    step.close = ^{ [tour closePicker]; };
    return step;
}

// Messenger names the two pickers it has; the one in this chat's bar is used.
- (BOOL)pressPicker {
    id composer = PSGScreenNamed(@"LSComposerViewController");
    SEL find = @selector(_buttonForDispatchKey:);
    SEL press = @selector(_activateBarItemActionHandlerForKey:actionHandlerInputSource:);
    if (![composer respondsToSelector:find] || ![composer respondsToSelector:press]) return NO;
    _pickerKey = @"media_picker";
    for (NSString *key in @[@"new_media_picker", @"media_picker"]) {
        if (((id (*)(id, SEL, id))objc_msgSend)(composer, find, key) != nil) _pickerKey = key;
    }
    ((void (*)(id, SEL, id, NSInteger))objc_msgSend)(composer, press, _pickerKey, 0);
    return YES;
}

- (void)closePicker {
    id composer = PSGScreenNamed(@"LSComposerViewController");
    SEL leave = @selector(_deactivateBarItemActionHandlerForKey:animated:);
    if (_pickerKey != nil && [composer respondsToSelector:leave]) {
        ((void (*)(id, SEL, id, BOOL))objc_msgSend)(composer, leave, _pickerKey, NO);
    }
    UIViewController *root = PSGMainWindow().rootViewController;
    if (root.presentedViewController != nil) [root dismissViewControllerAnimated:NO completion:nil];
    [PSGMainWindow() endEditing:YES];
}

- (PSGTourStep *)mediaStep:(int)kind {
    BOOL photo = kind == kPSGPhoto;
    PSGTourStep *step = [self step:photo ? PSGScreenPhoto : PSGScreenVideo label:photo ? @"A photo" : @"A video"];
    __weak PSGTour *tour = self;
    step.open = ^(void (^opened)(NSString *)) {
        [tour find:kind then:^(UIView *preview, NSString *reason) {
            opened(reason ?: (PSGPressPreview(preview) ? nil : @"It could not be opened"));
        }];
    };
    if (!photo) {
        step.patience = kPSGLoading;
        step.stages = @"sound on open";
        step.given = @"sound off";
    }
    NSString *viewer = photo ? @"LSMediaPhotoViewController" : @"LSMediaVideoViewController";
    step.shows = ^BOOL{ return PSGScreenNamed(viewer) != nil; };
    step.close = ^{ [tour closeViewer]; };
    return step;
}

// Opened from the chat list with the picture a chat goes by, so no profile is visited.
- (PSGTourStep *)profileStep {
    PSGTourStep *step = [self step:PSGScreenProfile label:@"A profile photo"];
    step.patience = kPSGLoading;
    __weak PSGTour *tour = self;
    step.open = ^(void (^opened)(NSString *)) {
        [tour goHomeThen:^{ opened([tour openProfilePhoto]); }];
    };
    step.shows = ^BOOL{
        return PSGScreenNamed(@"_TtC33LSThreadProfilePictureViewerSwift30LSProfilePictureViewController") != nil;
    };
    step.close = ^{ [tour goHome]; };
    return step;
}

- (NSString *)openProfilePhoto {
    Class opener = NSClassFromString(@"MSGContentRichImmersiveProfileHeaderActionOpener");
    SEL open = @selector(openProfilePictureViewerWithURLBundle:mailbox:sourceViewController:);
    Class holder = NSClassFromString(@"LSMediaURLInfoBundle");
    SEL make = @selector(initWithMediaURL:fallbackURLPath:urlExpirationTimestampMs:);
    if (![opener respondsToSelector:open] || ![holder instancesRespondToSelector:make]) {
        return @"The profile photo could not be opened";
    }

    for (id model in [self rowsOfList]) {
        NSString *address = PSGValue(model, @selector(threadPictureUrl));
        if (![address isKindOfClass:[NSString class]] || ![address hasPrefix:@"http"]) continue;
        NSURL *link = [NSURL URLWithString:address];
        if (link == nil) continue;
        id picture = ((id (*)(id, SEL, id, id, long long))objc_msgSend)(
            [holder alloc], make, link, PSGValue(model, @selector(threadPictureUrlFallback)),
            PSGLong(model, @selector(threadPictureUrlExpirationTimestampMs)));
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(opener, open, picture,
            PSGValue(PSGChatList(), @selector(mailbox)), PSGInbox());
        return nil;
    }
    return @"No chat of the list has a photo";
}

- (PSGTourStep *)settingsStep {
    PSGTourStep *step = [self step:PSGScreenSettings label:@"Settings"];
    __weak PSGTour *tour = self;
    step.open = ^(void (^opened)(NSString *)) {
        [tour goHomeThen:^{
            BOOL asked = PSGOpenTab(@"tabbar-more-menu") || PSGOpenTab(@"tabbar-me-setting") || PSGOpenDrawer();
            [tour wait:asked ? 3.0 : 0.0 until:^BOOL{ return PSGScreenNamed(kPSGMenu) != nil; }
                  then:^(BOOL ready) {
                [tour after:kPSGSettle do:^{
                    BOOL told = PSGTell(PSGScreenNamed(kPSGMenu), @selector(showSettings));
                    opened(told ? nil : @"Messenger's menu did not open");
                }];
            }];
        }];
    };
    step.shows = ^BOOL{ return PSGScreenNamed(@"MSGSettingsViewController") != nil; };
    step.close = ^{ [tour goHome]; };
    return step;
}

- (NSArray<PSGTourStep *> *)steps:(BOOL)everything {
    NSArray<PSGTourStep *> *all = @[
        [self chatsStep], [self notificationsStep], [self searchStep], [self chatStep], [self pickerStep],
        [self mediaStep:kPSGPhoto], [self mediaStep:kPSGVideo], [self profileStep], [self settingsStep],
    ];
    NSMutableArray<PSGTourStep *> *kept = [NSMutableArray array];
    for (PSGTourStep *step in all) {
        if ([PSGProofScreen(step.screen) isEqualToString:kPSGClosed]) continue;
        if (everything || PSGCheckOwed(step.screen).count > 0) [kept addObject:step];
    }
    return kept;
}

#pragma mark - Running

- (void)start:(BOOL)everything {
    if ([self running]) return;
    NSArray<PSGTourStep *> *steps = [self steps:everything];
    if (steps.count == 0) return;
    _steps = steps;
    _everything = everything;
    _index = 0;
    _generation++;
    _journal = [NSMutableArray arrayWithObject:everything ? @"every screen" : @"the screens left"];
    _chats = nil;
    _barren = [NSMutableDictionary dictionary];
    [PSGReadReceipts holdEverything:YES];
    PSGWatchDrawers();
    PSGStageKeyboard();
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(left)
                                                 name:UIApplicationDidEnterBackgroundNotification object:nil];

    UIViewController *root = PSGMainWindow().rootViewController;
    dispatch_block_t begin = ^{
        [self showCover];
        [self after:0.0 do:^{ [self goHomeThen:^{ [self runStep]; }]; }];
    };
    if (root.presentedViewController != nil) [root dismissViewControllerAnimated:YES completion:begin];
    else begin();
}

- (void)runStep {
    if (_index >= _steps.count) {
        [self finish];
        return;
    }
    PSGTourStep *step = _steps[_index];
    _line.text = [self lineAt:_index];
    [[NSUserDefaults standardUserDefaults] setObject:step.screen forKey:kPSGStepKey];
    _started = [NSDate date];
    PSGProofStage(step.stages);
    step.open(^(NSString *reason) {
        if (reason != nil) [self conclude:reason];
        else [self watch:NO until:[NSDate dateWithTimeIntervalSinceNow:kPSGOpening]];
    });
}

// Done once the screen shows and owes nothing, or when its time is up.
- (void)watch:(BOOL)before until:(NSDate *)end {
    PSGTourStep *step = _steps[_index];
    BOOL shown = before || step.shows();
    if (shown && !before) end = [NSDate dateWithTimeIntervalSinceNow:step.patience];
    BOOL done = shown && PSGCheckOwed(step.screen).count == 0;
    if (!done && end.timeIntervalSinceNow > 0.0) {
        [self after:kPSGPoll do:^{ [self watch:shown until:end]; }];
        return;
    }
    // Left on screen long enough to be seen.
    NSString *reason = shown ? nil : [step.label stringByAppendingString:@" did not open"];
    [self after:kPSGSettle do:^{ [self conclude:reason]; }];
}

// Writes down how the screen went, nil when it opened, and moves on.
- (void)conclude:(NSString *)reason {
    if (_index >= _steps.count) {
        [self stop:reason ?: @"finished"];
        return;
    }
    PSGTourStep *step = _steps[_index];
    _generation++;
    PSGProofStage(nil);
    PSGProofSetScreen(step.screen, reason ?: @"");
    NSArray<NSString *> *owed = PSGCheckOwed(step.screen);
    NSString *missed = owed.count == 0 ? @""
        : [@" \u00b7 not seen: " stringByAppendingString:[owed componentsJoinedByString:@", "]];
    NSString *given = step.given == nil ? @"" : [NSString stringWithFormat:@" (%@)", step.given];
    [_journal addObject:[NSString stringWithFormat:@"%@%@ \u00b7 %@ \u00b7 %.1f s%@", step.label, given,
                                                   reason ?: @"opened", -_started.timeIntervalSinceNow, missed]];
    if (reason != nil) [_journal addObject:[@"  on screen: " stringByAppendingString:PSGFront()]];
    [self closeStep:step];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kPSGStepKey];
    _index++;
    [self after:2.0 * kPSGSettle do:^{ [self runStep]; }];
}

- (void)closeStep:(PSGTourStep *)step {
    @try {
        step.close();
    } @catch (NSException *problem) {
        [_journal addObject:[@"  closing stopped by Messenger: " stringByAppendingString:problem.name]];
    }
}

- (void)finish {
    [self goHome];
    if (_everything) PSGProofCheckDone();
    [self stop:@"finished"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPSGSettle * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [PRMDebug openCompatibilityReport]; });
}

- (void)cancelTapped {
    if (_index < _steps.count) [self closeStep:_steps[_index]];
    [self goHome];
    [self stop:@"canceled"];
}

- (void)left {
    [self stop:@"stopped, Messenger left the screen"];
}

- (void)stop:(NSString *)how {
    if (![self running]) return;
    _generation++;
    PSGProofStage(nil);
    [_journal addObject:how];
    PSGProofSetJournal(_journal);
    PSGProofSave();
    _journal = nil;
    _steps = nil;
    _chats = nil;
    [self hideCover];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kPSGStepKey];
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:UIApplicationDidEnterBackgroundNotification object:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPSGHoldAfter * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (![self running]) [PSGReadReceipts holdEverything:NO];
    });
}

#pragma mark - At launch

- (void)launched {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:UIApplicationDidBecomeActiveNotification
                                                  object:nil];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *step = [defaults stringForKey:kPSGStepKey];
    if (step != nil) PSGProofSetScreen(step, kPSGClosed);
    [defaults removeObjectForKey:kPSGStepKey];
    BOOL asked = [defaults boolForKey:kPSGPendingKey];
    [defaults removeObjectForKey:kPSGPendingKey];
    if (asked || PSGProofCheckIsDue()) [self offer:asked tries:3];
}

// Waits for the chat list, which shows once an account is signed in.
- (void)offer:(BOOL)asked tries:(NSUInteger)tries {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPSGLaunchDelay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIViewController *root = PSGMainWindow().rootViewController;
        if ([self running]) return;
        if (root.presentedViewController != nil || PSGChatList() == nil) {
            if (tries > 1) [self offer:asked tries:tries - 1];
            return;
        }
        if (asked) [self start:YES];
        else [self askFrom:root];
    });
}

- (void)askFrom:(UIViewController *)root {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:[@"Check Messenger " stringByAppendingString:PSGMessengerVersion()]
                         message:[NSString stringWithFormat:@"Check every option on this version. The tour opens "
                                  "%lu screens on its own, about %ld s. Cancel stops it at any time.",
                                  (unsigned long)PSGTourScreens(YES), (long)PSGTourSeconds(PSGTourScreens(YES))]
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Later" style:UIAlertActionStyleCancel handler:nil]];
    UIAlertAction *now = [UIAlertAction actionWithTitle:@"Check now" style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *action) { [self start:YES]; }];
    [alert addAction:now];
    alert.preferredAction = now;
    [root presentViewController:alert animated:YES completion:nil];
}

@end

void PSGTourStart(BOOL everything) {
    [[PSGTour shared] start:everything];
}

NSUInteger PSGTourScreens(BOOL everything) {
    return [[PSGTour shared] steps:everything].count;
}

NSString *PSGTourLength(BOOL everything) {
    NSUInteger screens = PSGTourScreens(everything);
    return [NSString stringWithFormat:@"%lu screen%@, about %ld s", (unsigned long)screens,
                                      screens == 1 ? @"" : @"s", (long)PSGTourSeconds(screens)];
}

void PSGTourSchedule(void) {
    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kPSGPendingKey];
}

void PSGTourArm(void) {
    [[NSNotificationCenter defaultCenter] addObserver:[PSGTour shared] selector:@selector(launched)
                                                 name:UIApplicationDidBecomeActiveNotification object:nil];
}

#endif
