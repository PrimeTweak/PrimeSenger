#import "PRMDebug.h"
#import "PSGSettings.h"

@implementation PRMDebug (PRMLauncher)

+ (void)openSettings {
    [[self frontController] presentViewController:[PSGSettingsViewController presentable]
                                         animated:YES
                                       completion:nil];
}

// Requests come in bursts, so only the last one places the buttons.
+ (void)refreshFloatingButton {
    static NSUInteger generation = 0;
    NSUInteger mine = ++generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (mine == generation) [self installButton];
    });
}

@end
