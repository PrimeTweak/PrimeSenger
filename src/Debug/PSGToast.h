// Messenger's own toast, at the top of the screen, with a button. It stays until
// it is closed or its button is tapped.

#if PRIMESENGER_DEBUG

#import <UIKit/UIKit.h>

@interface PSGToast : NSObject

// Shows the first text, as wide as the widest one so it keeps still between them.
// Nil when Messenger no longer has what the toast takes.
- (instancetype)initWithTexts:(NSArray<NSString *> *)texts
                       button:(NSString *)title
                      handler:(dispatch_block_t)handler;

// Two lines at most.
@property (nonatomic, copy) NSString *text;

// The window Messenger draws it in, once it shows.
@property (nonatomic, readonly) UIWindow *window;

- (void)showIn:(UIWindow *)window;
- (void)close;

@end

#endif
