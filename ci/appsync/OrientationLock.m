// Fixed device orientation for backboardd on sheng (no motion sensor; locationd is disabled).
//
// iPadOS 27 (24A446) backboardd takes the device orientation from CoreMotion: BKOrientationManager starts
// -[CMDeviceOrientationManager startDeviceOrientationUpdatesToQueue:withHandler:] and reads -[CMDeviceOrientation orientation]
// in the handler (backboardd 0x100005b98, 0x10004e2a4), and reads -deviceOrientationBlocking on the synchronous paths. With
// sheng-display-rotation set, the main display is portrait for UIKit, so the interface must turn landscape to match the panel.
// This file answers those calls with one fixed orientation, sheng-orientation=3 (landscape left) or 4 (landscape right).
// Any other value, another process, or a method shape other than the one checked below leaves CoreMotion untouched.
// Built into UniXNUAppSync.dylib next to BacklightMode.m (UniXNU f383c9f), which backboardd already loads.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>

static long long lockedOrientation;
static id lockedValue;

static long long bootArgument(const char *name) {
    char arguments[2048] = "";
    size_t size = sizeof(arguments) - 1;
    if (sysctlbyname("kern.bootargs", arguments, &size, NULL, 0)) return 0;
    size_t length = strlen(name);
    char *state = NULL;
    for (char *word = strtok_r(arguments, " ", &state); word; word = strtok_r(NULL, " ", &state))
        if (!strncmp(word, name, length) && word[length] == '=') return strtoll(word + length + 1, NULL, 0);
    return 0;
}

// The class's own method only: replacing an inherited one would change every subclass of its superclass.
static Method ownMethod(Class cls, const char *name) {
    SEL selector = sel_registerName(name);
    Method method = class_getInstanceMethod(cls, selector);
    Class superclass = cls ? class_getSuperclass(cls) : Nil;
    if (method && superclass && class_getInstanceMethod(superclass, selector) == method) return NULL;
    return method;
}

static BOOL typeIs(char *type, const char *accepted) {
    BOOL result = type && type[0] && strchr(accepted, type[0]);
    free(type);
    return result;
}

static BOOL shapeIs(Method method, unsigned arguments, const char *returns, const char *first, const char *second) {
    if (!method || method_getNumberOfArguments(method) != arguments || !typeIs(method_copyReturnType(method), returns)) return NO;
    if (first && !typeIs(method_copyArgumentType(method, 2), first)) return NO;
    if (second && !typeIs(method_copyArgumentType(method, 3), second)) return NO;
    return YES;
}

static void startUpdates(id self, SEL command, id queue, void (^handler)(id, NSError *)) {
    (void)self; (void)command;
    if (!handler) return;
    id value = lockedValue;
    void (^call)(void) = ^{ handler(value, nil); };
    if ([queue isKindOfClass:[NSOperationQueue class]]) [(NSOperationQueue *)queue addOperationWithBlock:call];
    else dispatch_async(queue ? (dispatch_queue_t)queue : dispatch_get_main_queue(), call);
}

static id orientationBlocking(id self, SEL command) {
    (void)self; (void)command;
    return lockedValue;
}

static void stopUpdates(id self, SEL command) {
    (void)self; (void)command;
}

static BOOL orientationAvailable(id self, SEL command) {
    (void)self; (void)command;
    return YES;
}

typedef void *(*InitWithLong)(id, SEL, long long, double);
typedef void *(*InitWithInt)(id, SEL, int, double);

__attribute__((constructor)) static void start(void) {
    if (strcmp(getprogname(), "backboardd")) return;
    lockedOrientation = bootArgument("sheng-orientation");
    if (lockedOrientation != 3 && lockedOrientation != 4) return;
    @autoreleasepool {
        dlopen("/System/Library/Frameworks/CoreMotion.framework/CoreMotion", RTLD_NOW);
        Class manager = objc_getClass("CMDeviceOrientationManager"), orientation = objc_getClass("CMDeviceOrientation");
        Method startMethod = ownMethod(manager, "startDeviceOrientationUpdatesToQueue:withHandler:");
        Method blocking = ownMethod(manager, "deviceOrientationBlocking");
        Method stop = ownMethod(manager, "stopDeviceOrientationUpdates");
        Method available = ownMethod(manager, "isDeviceOrientationAvailable");
        SEL initSelector = sel_registerName("initWithOrientation:andTimestamp:");
        Method init = ownMethod(orientation, "initWithOrientation:andTimestamp:");
        if (!shapeIs(startMethod, 4, "v", "@", "@") || !shapeIs(blocking, 2, "@", NULL, NULL) || !shapeIs(stop, 2, "v", NULL, NULL) ||
            !shapeIs(init, 4, "@", "qQlLiI", "d")) {
            NSLog(@"[UniXNU orientation] CoreMotion ABI mismatch; inactive");
            return;
        }
        char *kind = method_copyArgumentType(init, 2);
        BOOL narrow = kind && strchr("iI", kind[0]);
        free(kind);
        // init consumes the allocated object and returns a retained one: hand both across explicitly, so the result is
        // owned once even if init returns another object.
        void *allocated = (__bridge_retained void *)[orientation alloc];
        NSTimeInterval now = [[NSProcessInfo processInfo] systemUptime];
        void *made = narrow
            ? ((InitWithInt)method_getImplementation(init))((__bridge id)allocated, initSelector, (int)lockedOrientation, now)
            : ((InitWithLong)method_getImplementation(init))((__bridge id)allocated, initSelector, lockedOrientation, now);
        lockedValue = (__bridge_transfer id)made;
        if (!lockedValue) {
            NSLog(@"[UniXNU orientation] CMDeviceOrientation init failed; inactive");
            return;
        }
        method_setImplementation(startMethod, (IMP)startUpdates);
        method_setImplementation(blocking, (IMP)orientationBlocking);
        method_setImplementation(stop, (IMP)stopUpdates);
        if (shapeIs(available, 2, "Bc", NULL, NULL)) method_setImplementation(available, (IMP)orientationAvailable);
        NSLog(@"[UniXNU orientation] device orientation fixed at %lld", lockedOrientation);
    }
}
