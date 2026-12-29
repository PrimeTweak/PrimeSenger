// Asks before a call starts. The button in a chat is stopped at the tap; every
// other way to call is stopped by a step added to the ones Messenger goes through.

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PSGRebind.h"
#import "PSGRuntime.h"
#import <objc/message.h>
#import <objc/runtime.h>

// Messenger's numbers for the steps of an outgoing call: its own confirmation,
// and the check that follows once it is known to be a new call.
static const NSUInteger kPSGStepConfirm = 1;
static const NSUInteger kPSGStepValidate = 8;

static const char kPSGCallAsked;

// Raised when the button's question was answered, so the step does not repeat it.
static BOOL gCallConfirmed = NO;
static NSTimeInterval gConfirmedUntil = 0.0;

static void PSGInstallCallStep(void);

#pragma mark - The question

static UIAlertController *PSGCallQuestion(void (^answer)(BOOL call)) {
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"Start call"
                                            message:nil
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel"
                                              style:UIAlertActionStyleCancel
                                            handler:^(UIAlertAction *action) { answer(NO); }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Call"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) { answer(YES); }]];
    return alert;
}

// Shows the question once whatever sheet the call was started from has closed,
// since iOS refuses a second screen while the first is still moving.
static void PSGShowQuestion(UIAlertController *alert, NSInteger tries, void (^refused)(void)) {
    UIViewController *presenter = [PRMDebug frontController];
    if (presenter != nil && !presenter.isBeingDismissed && !presenter.isBeingPresented) {
        [presenter presentViewController:alert animated:YES completion:nil];
    }
    if (alert.presentingViewController != nil) return;
    if (tries <= 0) {
        refused();
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        PSGShowQuestion(alert, tries - 1, refused);
    });
}

// A call asked of Siri or from the lock screen starts before Messenger is on
// screen, so the question waits for it. Unanswered for too long, it is a no.
static void PSGWhenOnScreen(void (^ready)(BOOL shown)) {
    if ([UIApplication sharedApplication].applicationState == UIApplicationStateActive) {
        ready(YES);
        return;
    }

    __block BOOL done = NO;
    __block id observer = nil;
    void (^finish)(BOOL) = ^(BOOL shown) {
        if (done) return;
        done = YES;
        [[NSNotificationCenter defaultCenter] removeObserver:observer];
        observer = nil;
        ready(shown);
    };
    observer = [[NSNotificationCenter defaultCenter]
        addObserverForName:UIApplicationDidBecomeActiveNotification
                    object:nil
                     queue:nil
                usingBlock:^(NSNotification *note) { finish(YES); }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(30 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ finish(NO); });
}

#pragma mark - The button in a chat

%hook LSRTCCallButton

// Once answered, the tap is played again, and goes through this time.
- (void)handleButtonTap {
    [PRMDebug noteHook:@"call button"];
    PSGInstallCallStep();

    UIViewController *presenter = gCallConfirmed ? nil : [PRMDebug frontController];
    if (presenter == nil || !PRMActs(PRMKeyCallConfirmation, @"call button")) {
        gCallConfirmed = NO;
        %orig;
        return;
    }

    __weak id target = self;
    UIAlertController *alert = PSGCallQuestion(^(BOOL call) {
        id button = target;
        if (!call || ![button respondsToSelector:@selector(handleButtonTap)]) return;
        gCallConfirmed = YES;
        gConfirmedUntil = [NSDate timeIntervalSinceReferenceDate] + 10.0;
        ((void (*)(id, SEL))objc_msgSend)(button, @selector(handleButtonTap));
    });
    [presenter presentViewController:alert animated:YES completion:nil];
}

%end

#pragma mark - Every other call

static NSUInteger PSGStepType(id step) {
    if (![step respondsToSelector:@selector(type)]) return 0;
    return ((NSUInteger (*)(id, SEL))objc_msgSend)(step, @selector(type));
}

// A step like Messenger's own: it is handed the call, then tells its delegate
// whether the call goes on or was given up.
@interface PSGCallStep : NSObject
@property (nonatomic, weak) id delegate;
@property (nonatomic, strong) id next;
- (NSUInteger)type;
- (void)performStepForOutboundCallIntent:(id)intent;
@end

@implementation PSGCallStep

- (NSUInteger)type {
    return kPSGStepConfirm;
}

- (void)performStepForOutboundCallIntent:(id)intent {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self performStepForOutboundCallIntent:intent]; });
        return;
    }
    PSGWhenOnScreen(^(BOOL shown) {
        if (!shown) {
            [self finish:intent call:NO];
            return;
        }
        UIAlertController *alert = PSGCallQuestion(^(BOOL call) { [self finish:intent call:call]; });
        PSGShowQuestion(alert, 6, ^{ [self finish:intent call:YES]; });
    });
}

- (void)finish:(id)intent call:(BOOL)call {
    id delegate = self.delegate;
    if (call) {
        SEL done = @selector(didSuccessfullyCompleteStepForCallIntent:);
        if ([delegate respondsToSelector:done]) ((void (*)(id, SEL, id))objc_msgSend)(delegate, done, intent);
        return;
    }

    // What Messenger does when its own question is refused.
    void (^handled)(BOOL, BOOL, id) = PSGValue(PSGIvar(intent, "_originalIntent"), @selector(callHandlingCompletion));
    if (handled != nil) handled(NO, NO, nil);
    SEL failed = @selector(didFailStepForCallIntent:failureReason:failureSubreason:errorToDisplay:);
    if (![delegate respondsToSelector:failed]) return;
    ((void (*)(id, SEL, id, long long, id, id))objc_msgSend)(delegate, failed, intent, 7,
                                                             @"user cancelled call attempt", nil);
}

@end

// Messenger's own confirmation step passes without a question when it has
// neither an audio nor a video entry to offer.
static BOOL PSGMessengerAsks(id intent) {
    id request = PSGIvar(intent, "_originalIntent");
    for (NSString *name in @[@"shouldShowAudioEntryForConfirmation", @"shouldShowVideoEntryForConfirmation"]) {
        SEL entry = NSSelectorFromString(name);
        if (![request respondsToSelector:entry]) continue;
        if (((BOOL (*)(id, SEL))objc_msgSend)(request, entry)) return YES;
    }
    return NO;
}

// Asks once per call, only for a new one, and not when Messenger asked itself.
static BOOL PSGAsksBefore(id intent, id previous, id next) {
    NSUInteger type = PSGStepType(next);
    if (type == kPSGStepConfirm && PSGMessengerAsks(intent)) {
        objc_setAssociatedObject(intent, &kPSGCallAsked, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (type < kPSGStepValidate || PSGStepType(previous) >= kPSGStepValidate) return NO;
    [PRMDebug noteHook:@"call step"];

    BOOL confirmed = [NSDate timeIntervalSinceReferenceDate] < gConfirmedUntil;
    gConfirmedUntil = 0.0;
    if (confirmed || objc_getAssociatedObject(intent, &kPSGCallAsked) != nil) return NO;
    return PRMActs(PRMKeyCallConfirmation, @"call step");
}

%group PSGCallSteps

%hook LSPluginRTC

- (id)getNextStepForCallIntent:(id)intent previousStep:(id)previous {
    if ([previous isKindOfClass:[PSGCallStep class]]) return ((PSGCallStep *)previous).next;
    id next = %orig;
    if (intent == nil || next == nil || !PSGAsksBefore(intent, previous, next)) return next;

    PSGCallStep *step = [[PSGCallStep alloc] init];
    step.next = next;
    return step;
}

%end

%end

#pragma mark - Loading

// Messenger loads its calling framework the first time it needs it, so the hook
// above is installed as soon as the framework is there.
static void PSGInstallCallStep(void) {
    static dispatch_once_t once;
    if (objc_getClass("LSPluginRTC") == Nil) return;
    dispatch_once(&once, ^{
        %init(PSGCallSteps);
    });
}

static void *(*gOpenLibrary)(const char *path, int mode) = NULL;

static void *PSGOpenLibrary(const char *path, int mode) {
    void *library = gOpenLibrary(path, mode);
    PSGInstallCallStep();
    return library;
}

%ctor {
    %init;
    PSGRebind("LightSpeedEngine", "dlopen", (void *)PSGOpenLibrary, (void **)&gOpenLibrary);
    PSGInstallCallStep();
}
