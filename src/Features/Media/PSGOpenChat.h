// The way back from a photo or video to the message it came with.

#import <UIKit/UIKit.h>

// Whether the chat and the message behind a page of the viewer are known.
BOOL PSGCanOpenChat(id page);

// Closes the viewer and opens that chat at that message.
void PSGOpenChat(id page);

#if PRIMESENGER_DEBUG
// Opens a chat from the chat list, for the Compatibility check. Nil when Messenger
// was asked to, otherwise what is missing.
NSString *PSGShowChat(long long thread, int kind, int mailbox, id session, UIViewController *list);
#endif
