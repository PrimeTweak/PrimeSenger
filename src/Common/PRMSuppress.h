// What Messenger shows that a switch removes, recognized by the name of the
// class behind it. PSGScreens.x hides its view, PSGInbox.x drops its row.

#import <Foundation/Foundation.h>

@interface PRMSuppress : NSObject

// The switch that removes a class, nil when none does.
+ (NSString *)keyForControllerName:(NSString *)name;

@end
