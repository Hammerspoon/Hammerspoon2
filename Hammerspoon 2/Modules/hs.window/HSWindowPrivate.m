//
//  HSWindowPrivate.m
//  Hammerspoon 2
//

#import "HSWindowPrivate.h"
#import <ApplicationServices/ApplicationServices.h>
#import <dlfcn.h>

// The signature follows AltTab and yabai, which have relied on it for years.
typedef CGError (*HSSetFrontProcessWithWindowFn)(ProcessSerialNumber *psn, uint32_t windowID, uint32_t mode);

typedef CGError (*HSPostEventRecordToFn)(ProcessSerialNumber *psn, uint8_t *bytes);

// _SLPSSetFrontProcessWithOptions mode: activate as though the user had chosen the window.
static const uint32_t kHSCPSUserGenerated = 0x200;
// _SLPSSetFrontProcessWithOptions mode: activate without bringing any windows forward.
static const uint32_t kHSCPSNoWindows = 0x400;

static HSSetFrontProcessWithWindowFn setFrontProcessWithWindow;
static HSPostEventRecordToFn postEventRecordTo;

static void HSLoadSkyLight(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
        if (handle) {
            setFrontProcessWithWindow = (HSSetFrontProcessWithWindowFn)dlsym(handle, "_SLPSSetFrontProcessWithOptions");
            postEventRecordTo = (HSPostEventRecordToFn)dlsym(handle, "SLPSPostEventRecordTo");
        }
    });
}

static BOOL HSProcessForPID(pid_t pid, ProcessSerialNumber *psn) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    return GetProcessForPID(pid, psn) == noErr;
#pragma clang diagnostic pop
}

BOOL HSWindowBringToFront(pid_t pid, CGWindowID windowID) {
    HSLoadSkyLight();
    ProcessSerialNumber psn;
    if (!setFrontProcessWithWindow || !HSProcessForPID(pid, &psn)) {
        return NO;
    }
    return setFrontProcessWithWindow(&psn, windowID, kHSCPSUserGenerated) == kCGErrorSuccess;
}

BOOL HSWindowActivateWithoutWindows(pid_t pid) {
    HSLoadSkyLight();
    ProcessSerialNumber psn;
    if (!setFrontProcessWithWindow || !HSProcessForPID(pid, &psn)) {
        return NO;
    }
    return setFrontProcessWithWindow(&psn, 0, kHSCPSNoWindows) == kCGErrorSuccess;
}

BOOL HSWindowMakeKey(pid_t pid, CGWindowID windowID) {
    HSLoadSkyLight();
    ProcessSerialNumber psn;
    if (!postEventRecordTo || !HSProcessForPID(pid, &psn)) {
        return NO;
    }

    // The layout follows AltTab and yabai: a pair of records (0x01, then 0x02) addressed to the
    // window, with an invalid location (0xFF bytes) so that they don't land on any of its controls.
    uint8_t bytes[0xf8] = { 0 };
    bytes[0x04] = 0xf8;
    bytes[0x3a] = 0x10;
    memset(bytes + 0x20, 0xFF, 0x10);
    memcpy(bytes + 0x3c, &windowID, sizeof(uint32_t));

    bytes[0x08] = 0x01;
    if (postEventRecordTo(&psn, bytes) != kCGErrorSuccess) {
        return NO;
    }
    bytes[0x08] = 0x02;
    return postEventRecordTo(&psn, bytes) == kCGErrorSuccess;
}
