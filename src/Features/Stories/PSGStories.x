// Stories without the reply bar, and with the sound of their videos.

#import "PRMPrefs.h"
#import "PRMDebug.h"

// Raised while a story sets up the bar under it.
static BOOL gPlacingBar = NO;

%hook LSStoryBucketViewController

- (void)_addReplyBarViewController {
    [PRMDebug noteHook:@"story reply bar"];
    if (!PRMActs(PRMKeyHideStoryReplyBar, @"story reply bar")) %orig;
}

// Runs in full, since it also places the sharing bar on the user's own stories.
- (void)_configureReplyBar {
    gPlacingBar = YES;
    %orig;
    gPlacingBar = NO;
}

// Videos in stories start muted because this answers YES.
- (BOOL)shouldDefaultVideoToMute {
    BOOL original = %orig;
    [PRMDebug noteHook:@"story sound"];
    return original && !PRMActs(PRMKeyStorySound, @"story sound");
}

%end

// Some accounts get a full composer instead of the reply bar. Refused while
// the bar is set up, the story falls back to the reply bar hidden above.
%hook _TtC20MSGTrayPostTapGating20MSGTrayPostTapGating

+ (BOOL)isFullComposerEnabledWithMailbox:(id)mailbox {
    BOOL original = %orig;
    if (!gPlacingBar) return original;
    [PRMDebug noteHook:@"story composer"];
    return original && !PRMActs(PRMKeyHideStoryReplyBar, @"story composer");
}

%end
