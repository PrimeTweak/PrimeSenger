#import "PSGOpenChat.h"
#import "PRMDebug.h"
#import "PSGRuntime.h"
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>

// Messenger's own functions: one names a chat, the other a message in it.
typedef id (*PSGNameChat)(long long thread, int kind, int mailbox);
typedef id (*PSGNameMessage)(id chat, BOOL trusted, NSString *message, id details);

static Class PSGOpener(SEL open) {
    Class opener = objc_getClass("LSRTCNavigateToThreadHelper");
    return [opener respondsToSelector:open] ? opener : Nil;
}

// Where Messenger should go: a chat, at one of its messages when one is given.
static id PSGPlace(long long thread, int kind, int mailbox, NSString *message) {
    static PSGNameChat nameChat = NULL;
    static PSGNameMessage nameMessage = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        nameChat = (PSGNameChat)dlsym(RTLD_DEFAULT, "LSThreadQueryKeyCreate");
        nameMessage = (PSGNameMessage)dlsym(RTLD_DEFAULT,
            "MSGThreadNavigationDestinationDeprecatedThreadQueryKeyCreate");
    });
    if (nameChat == NULL || nameMessage == NULL || thread == 0) return nil;
    id chat = nameChat(thread, kind, mailbox);
    return chat != nil ? nameMessage(chat, NO, message, nil) : nil;
}

// The message a page of the viewer comes from, nil when it is not known.
static id PSGDestination(id page) {
    id context = PSGIvar(page, "_threadViewContext");
    NSString *message = PSGIvar(page, "_messageId");
    NSNumber *thread = PSGValue(context, @selector(threadKey));
    NSNumber *kind = PSGValue(context, @selector(threadType));
    SEL mailbox = @selector(mailboxType);
    if (message.length == 0 || ![context respondsToSelector:mailbox]) return nil;
    int mailboxType = ((int (*)(id, SEL))objc_msgSend)(context, mailbox);
    return PSGPlace(thread.longLongValue, kind.intValue, mailboxType, message);
}

static SEL PSGOpenSelector(void) {
    return @selector(showThreadViewControllerForNavigationDestination:navigationCoordinator:authDataContext:completion:);
}

BOOL PSGCanOpenChat(id page) {
    return PSGOpener(PSGOpenSelector()) != Nil && PSGDestination(page) != nil;
}

// The viewer goes first, the way it does for Messenger's own Open chat.
void PSGOpenChat(id page) {
    SEL open = PSGOpenSelector();
    Class opener = PSGOpener(open);
    id destination = PSGDestination(page);
    id coordinator = PSGValue(PSGIvar(page, "_threadViewContext"), @selector(navigationCoordinator));
    id session = PSGValue(PSGValue(PSGIvar(page, "_context"), @selector(sync)), @selector(authDataContext));
    if (opener == Nil || destination == nil || coordinator == nil || session == nil) {
        [PRMDebug log:@"open chat: Messenger did not say which chat the photo is from"];
        return;
    }

    id viewer = PSGIvar(page, "_delegate");
    if ([viewer respondsToSelector:@selector(dismissViewer)]) {
        ((void (*)(id, SEL))objc_msgSend)(viewer, @selector(dismissViewer));
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        ((void (*)(id, SEL, id, id, id, id))objc_msgSend)(opener, open, destination, coordinator, session, nil);
    });
}

#if PRIMESENGER_DEBUG
NSString *PSGShowChat(long long thread, int kind, int mailbox, id session, UIViewController *list) {
    SEL open = PSGOpenSelector();
    Class opener = PSGOpener(open);
    id place = PSGPlace(thread, kind, mailbox, nil);
    // The getter without IfAvailable aborts Messenger when there is none.
    id coordinator = PSGValue(list, @selector(msg_navigationCoordinatorIfAvailable));
    if (opener == Nil) return @"Messenger opens chats another way now";
    if (place == nil) return @"Messenger names chats another way now";
    if (session == nil) return @"Messenger did not say which account is open";
    if (coordinator == nil) return @"Messenger opens no chat from the chat list";
    ((void (*)(id, SEL, id, id, id, id))objc_msgSend)(opener, open, place, coordinator, session, nil);
    return nil;
}
#endif
