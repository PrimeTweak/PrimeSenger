// Read receipts and story views that leave from Messenger's C code, where there
// is no method to hook. The functions they go through are replaced instead.

#import "PSGReadReceipts.h"
#import "PSGRebind.h"
#import "PRMPrefs.h"
#import "PRMDebug.h"
#import <dlfcn.h>

#pragma mark - Read receipts

// Every receipt leaves through one function of Messenger. It asks for the
// mailbox, gives up when there is none, then hands the receipt over to this one.
static const char *const kPSGHandOver = "MSGRouteThreadMarkReadThroughSendService";
static uintptr_t gHandOver = 0;
static void *(*gMailboxSync)(void *mailbox) = NULL;

// YES when the code that asked for the mailbox goes on to call the function
// above. Only one place does, remembered once found.
static BOOL PSGSendsReceipt(const uint32_t *caller) {
    static _Atomic(const uint32_t *) sender = NULL;
    const uint32_t *known = sender;
    if (known != NULL || gHandOver == 0) return known != NULL && caller == known;

    static const uint32_t kReturn = 0xD65F03C0;
    for (NSUInteger step = 0; step < 64 && caller[step] != kReturn; step++) {
        if (PSGCallTarget(caller + step) != gHandOver) continue;
        sender = caller;
        return YES;
    }
    return NO;
}

static void *PSGMailboxSync(void *mailbox) {
    if (PSGSendsReceipt(__builtin_return_address(0))) {
        if (![PSGReadReceipts allowsReceipt]) {
            PRMActs(PRMKeyReadAnonymously, @"receipt stopped");
            return NULL;
        }
        [PRMDebug noteHook:@"receipt sent"];
        if (![PRMPrefs isEnabled:PRMKeyReadAnonymously]) [PRMDebug noteReady:@"receipt stopped"];
    }
    return gMailboxSync(mailbox);
}

#pragma mark - Stories

// Some accounts mark a story as seen through a mailbox function. It names the
// notice it waits for, then checks the mailbox and gives up if it is closed.
typedef uintptr_t (*PSGObserve)(uintptr_t center, CFStringRef name, uintptr_t token,
                                uintptr_t flag, uintptr_t context, uintptr_t block);
static PSGObserve gObserve = NULL;
static bool (*gMailboxValid)(void *mailbox) = NULL;
static _Thread_local BOOL gDropStory = NO;

static uintptr_t PSGObserveOnce(uintptr_t center, CFStringRef name, uintptr_t token,
                                uintptr_t flag, uintptr_t context, uintptr_t block) {
    static NSString *const story = @"MCAMailboxStoriesDidStoryOptimisticMarkReadNotification";
    if ([story isEqual:(__bridge id)name]) {
        [PRMDebug noteHook:@"story seen mailbox"];
        gDropStory = gMailboxValid != NULL && PRMActs(PRMKeyStoriesAnonymously, @"story seen mailbox");
    }
    return gObserve(center, name, token, flag, context, block);
}

static bool PSGMailboxValid(void *mailbox) {
    if (!gDropStory) return gMailboxValid(mailbox);
    gDropStory = NO;
    return false;
}

__attribute__((constructor)) static void PSGInstallSeenGates(void) {
    static const char *core = "LightSpeedCore";
    gHandOver = (uintptr_t)dlsym(RTLD_DEFAULT, kPSGHandOver);
    PSGRebind(core, "MBAMailboxGetSync", (void *)PSGMailboxSync, (void **)&gMailboxSync);
    PSGRebind(core, "MCAMailboxIsValid", (void *)PSGMailboxValid, (void **)&gMailboxValid);
    PSGRebind(core, "MBISessionedNotificationCenterRegisterSingleUseObserver",
              (void *)PSGObserveOnce, (void **)&gObserve);
}
