// FLEX, the explorer used to look inside Messenger. It is looked up by name, so a
// build without it still works.

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import <objc/message.h>

// Its window needs a scene, without which it is created but never shown.
static UIWindowScene *PSGActiveScene(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive
            && [scene isKindOfClass:[UIWindowScene class]]) return (UIWindowScene *)scene;
    }
    return nil;
}

@implementation PRMDebug (PSGFlex)

// Goes by the setting rather than by what is on screen, so it comes back when
// Messenger starts again.
+ (void)applyFlexState {
    Class manager = NSClassFromString(@"FLEXManager");
    id shared = manager ? ((id (*)(id, SEL))objc_msgSend)(manager, @selector(sharedManager)) : nil;
    if (shared == nil) {
        [PRMDebug log:@"flex: missing from this build"];
        return;
    }

    BOOL wanted = [PRMPrefs isEnabled:PRMKeyFlexEnabled];
    BOOL showing = [shared respondsToSelector:@selector(isHidden)]
        && !((BOOL (*)(id, SEL))objc_msgSend)(shared, @selector(isHidden));
    if (wanted == showing) return;

    if (!wanted) {
        if ([shared respondsToSelector:@selector(hideExplorer)]) {
            ((void (*)(id, SEL))objc_msgSend)(shared, @selector(hideExplorer));
        }
        return;
    }

    UIWindowScene *scene = PSGActiveScene();
    if (scene != nil && [shared respondsToSelector:@selector(showExplorerFromScene:)]) {
        ((void (*)(id, SEL, id))objc_msgSend)(shared, @selector(showExplorerFromScene:), scene);
    } else if ([shared respondsToSelector:@selector(showExplorer)]) {
        ((void (*)(id, SEL))objc_msgSend)(shared, @selector(showExplorer));
    }
}

@end
