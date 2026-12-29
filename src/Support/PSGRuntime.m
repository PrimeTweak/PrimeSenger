#import "PSGRuntime.h"
#import <objc/message.h>
#import <objc/runtime.h>

id PSGIvar(id owner, const char *name) {
    Ivar slot = owner ? class_getInstanceVariable(object_getClass(owner), name) : NULL;
    return slot ? object_getIvar(owner, slot) : nil;
}

void *PSGSlot(id owner, const char *name) {
    Ivar slot = owner ? class_getInstanceVariable(object_getClass(owner), name) : NULL;
    return slot ? (uint8_t *)(__bridge void *)owner + ivar_getOffset(slot) : NULL;
}

id PSGValue(id owner, SEL getter) {
    return [owner respondsToSelector:getter] ? ((id (*)(id, SEL))objc_msgSend)(owner, getter) : nil;
}
