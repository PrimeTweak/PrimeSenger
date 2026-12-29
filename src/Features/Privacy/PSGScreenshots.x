// The alerts Messenger sends when a chat or a photo is captured, by a screenshot
// or by a recording of the screen.

#import "PRMPrefs.h"
#import "PRMDebug.h"
#import <UIKit/UIKit.h>

#pragma mark - Chats

%hook MSGMessageListViewController

- (void)_handleUserDidTakeScreenshot:(id)note {
    [PRMDebug noteHook:@"screenshot chat"];
    if (!PRMActs(PRMKeyBlockScreenshotNotice, @"screenshot chat")) %orig;
}

%end

// An encrypted chat asks iOS to tell it of a capture, then alerts the others.
// With the option on, it is told nothing.
%hook NSNotificationCenter

- (id)addObserverForName:(id)name object:(id)object queue:(id)queue usingBlock:(id)block {
    BOOL capture = [name isKindOfClass:[NSString class]]
        && ([name isEqualToString:UIApplicationUserDidTakeScreenshotNotification]
            || [name isEqualToString:UIScreenCapturedDidChangeNotification]);
    if (!capture || block == nil) return %orig;

    void (^notify)(NSNotification *) = [block copy];
    void (^watched)(NSNotification *) = ^(NSNotification *note) {
        [PRMDebug noteHook:@"screenshot encrypted"];
        if (!PRMActs(PRMKeyBlockScreenshotNotice, @"screenshot encrypted")) notify(note);
    };
    return %orig(name, object, queue, watched);
}

%end

// A recording already running is reported as each new message shows.
%hook MSGArmadilloThreadMessageImpressionObserver

- (void)_triggerScreenRecordingNotificationIfNeeded {
    [PRMDebug noteHook:@"recording encrypted"];
    BOOL kept = UIScreen.mainScreen.captured ? PRMActs(PRMKeyBlockScreenshotNotice, @"recording encrypted")
                                             : [PRMPrefs isEnabled:PRMKeyBlockScreenshotNotice];
    if (!kept) %orig;
}

%end

#pragma mark - Photos and videos

%hook LSMediaPhotoViewController

- (void)_handleUserDidTakeScreenshot:(id)note {
    [PRMDebug noteHook:@"screenshot photo"];
    if (!PRMActs(PRMKeyBlockScreenshotNotice, @"screenshot photo")) %orig;
}

%end

// The older viewer, for disappearing photos.
%hook MSGEphemeralMediaViewController

- (void)_didCaptureContent {
    [PRMDebug noteHook:@"screenshot notice"];
    if (!PRMActs(PRMKeyBlockScreenshotNotice, @"screenshot notice")) %orig;
}

- (void)_screenCaptureStateDidChange:(id)notification {
    [PRMDebug noteHook:@"screen capture state"];
    if (!PRMActs(PRMKeyBlockScreenshotNotice, @"screen capture state")) %orig;
}

%end

// The viewer around every photo and video in full screen.
%hook LSMediaViewerViewController

- (void)_didCaptureContent {
    [PRMDebug noteHook:@"screenshot viewer"];
    if (!PRMActs(PRMKeyBlockScreenshotNotice, @"screenshot viewer")) %orig;
}

- (void)_screenCaptureStateDidChange:(id)note {
    [PRMDebug noteHook:@"screenshot viewer"];
    if (!PRMActs(PRMKeyBlockScreenshotNotice, @"screenshot viewer")) %orig;
}

%end
