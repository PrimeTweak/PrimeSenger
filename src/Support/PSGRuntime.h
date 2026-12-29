// Reads Messenger's objects by name, without knowing their classes when the
// tweak is built.

#import <Foundation/Foundation.h>

// The object a class keeps under that name, nil when it has none.
FOUNDATION_EXPORT id PSGIvar(id owner, const char *name);

// Where a number or a flag is kept, to read or write it. NULL when it is gone.
FOUNDATION_EXPORT void *PSGSlot(id owner, const char *name);

// What a getter answers with, nil when the object does not have it.
FOUNDATION_EXPORT id PSGValue(id owner, SEL getter);
