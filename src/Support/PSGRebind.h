// Replaces a C function one of Messenger's frameworks imports, by changing the
// pointer that framework calls it through. Every other caller is untouched.

#import <Foundation/Foundation.h>

// Meant for the tweak's constructors, before Messenger starts. Returns NO, and
// changes nothing, when the framework or the import is absent.
// The function being replaced is stored in original before the change.
FOUNDATION_EXPORT BOOL PSGRebind(const char *framework, const char *function,
                                 void *replacement, void **original);

// YES once a function was replaced, for the Compatibility report.
FOUNDATION_EXPORT BOOL PSGIsRebound(NSString *function);

// Where an instruction of Messenger's code calls to, 0 when it is not a call.
FOUNDATION_EXPORT uintptr_t PSGCallTarget(const uint32_t *instruction);
