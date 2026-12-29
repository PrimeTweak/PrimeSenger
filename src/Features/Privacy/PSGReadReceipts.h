// Which read receipts may leave. Messenger keeps a flag that turns them off for
// one chat: raised while reading anonymously, it is lowered for a moment to send
// a receipt asked for by hand.

#import <UIKit/UIKit.h>

@interface PSGReadReceipts : NSObject

// The list of messages on screen, held weakly.
+ (void)setLiveController:(id)controller;
+ (id)liveController;

// The list of messages of a chat, or nil.
+ (id)messageListIn:(UIViewController *)chat;

// Raises or lowers the flag of a chat. NO when it cannot be reached.
+ (BOOL)setFlag:(BOOL)value on:(id)messageList;

// Sends the receipt of a chat, the one on screen when none is given. Returns NO
// when it could not.
+ (BOOL)sendReceiptOn:(id)messageList;

// YES once after a receipt was asked for by hand, so it is let through.
+ (BOOL)consumeGate;

// Around an action that marks a chat as read on purpose.
+ (void)beginAllowing;
+ (void)endAllowing;

// The same for a screen that does so while it is up, or as it closes.
+ (void)allowFrom:(UIViewController *)screen;

// Whether a receipt about to leave may do so. In Until reply mode, only the
// chat on screen is held back, by its own flag.
+ (BOOL)allowsReceipt;

// While the Compatibility check opens chats by itself, nothing leaves: neither a
// receipt nor the typing dots.
+ (void)holdEverything:(BOOL)hold;
+ (BOOL)holdsEverything;

@end
