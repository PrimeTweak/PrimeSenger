// Photos and videos on their way out: HD switched on wherever Messenger offers
// it, and View once removed from the picker and the editor.

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import "PSGRuntime.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

%hook LSMediaPickerViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [PRMDebug noteHook:@"hd uploads"];

    id picker = self;
    UIButton *toggle = PSGIvar(picker, "_hdToggleButton");
    if (![toggle isKindOfClass:[UIButton class]] || toggle.selected) return;
    if (![picker respondsToSelector:@selector(_didTapHDToggle:)]) return;
    if (!PRMActs(PRMKeyUploadHD, @"hd uploads")) return;
    ((void (*)(id, SEL, id))objc_msgSend)(picker, @selector(_didTapHDToggle:), toggle);

    // The button can take a moment to light up. One still off a second later is
    // written to the log.
    if (![PRMDebug recording]) return;
    __weak UIButton *weakToggle = toggle;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        UIButton *tapped = weakToggle;
        if (tapped.window != nil && !tapped.selected) [PRMDebug log:@"hd uploads: still off after the tap"];
    });
}

// The View once button leaves the row. The two taps below are refused too, in
// case Messenger reaches them another way.
- (void)viewDidLayoutSubviews {
    %orig;

    UIView *toggle = PSGIvar(self, "_viewOnceToggleButton");
    if (![toggle isKindOfClass:[UIView class]] || toggle.hidden) return;
    if (PRMActs(PRMKeyBlockViewOnceSend, @"view once button")) toggle.hidden = YES;
}

- (void)_didTapViewOnceToggle {
    [PRMDebug noteHook:@"view once send"];
    if (!PRMActs(PRMKeyBlockViewOnceSend, @"view once send")) %orig;
}

- (void)viewOnceToggleTapHandlerWithIsToggleOn:(BOOL)on {
    [PRMDebug noteHook:@"view once send"];
    BOOL kept = on && !PRMActs(PRMKeyBlockViewOnceSend, @"view once send");
    %orig(kept);
}

%end

// The newer picker is told upfront whether to offer View once.
%hook _TtC26MSGMediaPickerComposerView26MSGMediaPickerComposerView

- (id)initWithBackgroundColor:(NSInteger)color
                 imageManager:(id)manager
                      mailbox:(id)mailbox
          isViewOnceSupported:(BOOL)supported {
    [PRMDebug noteHook:@"view once picker"];
    BOOL offered = supported && !PRMActs(PRMKeyBlockViewOnceSend, @"view once picker");
    return %orig(color, manager, mailbox, offered);
}

%end

#pragma mark - HD everywhere else

// Messenger remembers the last HD choice and reads it wherever media can be
// sent. It reads as on while the option is, and its own value is left alone.
%hook MSGUserScopedSettings

- (BOOL)migrationBoolForKey:(NSString *)key defaultValue:(BOOL)value mailbox:(id)mailbox {
    BOOL original = %orig;
    if (![key isEqualToString:@"kStickyHDToggleEnabledKey"]) return original;
    [PRMDebug noteHook:@"hd preference"];
    if ([PRMDebug stages:@"hd preference"]) original = NO;
    return original || PRMActs(PRMKeyUploadHD, @"hd preference");
}

%end

%hook _TtC21MSGStickyHDPreference21MSGStickyHDPreference

+ (void)setEnabledWithMailbox:(id)mailbox enabled:(BOOL)enabled {
    if (![PRMPrefs isEnabled:PRMKeyUploadHD]) %orig;
}

%end

#pragma mark - View once in the editor

// The editor's tools without the View once one, named by its action.
static NSArray *PSGWithoutViewOnce(NSArray *tools) {
    [PRMDebug noteHook:@"view once editor"];
    if (![tools isKindOfClass:[NSArray class]]) return tools;

    NSMutableArray *kept = [NSMutableArray array];
    for (id tool in tools) {
        id action = PSGValue(tool, @selector(actionContext));
        if (![PSGValue(action, @selector(dispatchKey)) isEqual:@"visual_message_toggle"]) [kept addObject:tool];
    }
    if (kept.count == tools.count) return tools;
    return PRMActs(PRMKeyBlockViewOnceSend, @"view once editor") ? kept : tools;
}

static NSArray *(*gEditorTools)(id props, SEL selector) = NULL;

static NSArray *PSGEditorTools(id props, SEL selector) {
    return PSGWithoutViewOnce(gEditorTools(props, selector));
}

// The list of tools is a property Messenger adds to its class while running,
// always there by the time the bar that shows it is made.
%hook MSGMediaEditorToolbar

- (id)initWithToolBarItemActionHandler:(id)handler navigationCoordinator:(id)coordinator {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class props = objc_getClass("MSGMediaEditorToolbarProps");
        Method getter = class_getInstanceMethod(props, @selector(toolbarItemsProps));
        if (getter != NULL) {
            gEditorTools = (NSArray *(*)(id, SEL))method_getImplementation(getter);
            method_setImplementation(getter, (IMP)PSGEditorTools);
        } else if (props != Nil) {
            [PRMDebug noteFailure:@"view once editor" detail:@"The editor's tools can't be read"];
        }
    });
    return %orig;
}

%end

// The editor for several photos asks for its options here.
%hook MSGMediaEditorViewController

- (NSArray *)sendOptionItemProps {
    NSArray *options = %orig;
    return PSGWithoutViewOnce(options);
}

%end
