//
//  HSSpacesPrivate.m
//  Hammerspoon 2
//

#import "HSSpacesPrivate.h"
#import <objc/runtime.h>
#import <ApplicationServices/ApplicationServices.h>

// The parts of SkyLight's SLSBridgedMoveWindowsToManagedSpaceOperation (and its superclass,
// SLSAsynchronousBridgedWindowManagementOperation) that we use. Declared on NSObject so the
// compiler knows the signatures; whether the real class has them is checked at runtime.
@interface NSObject (HSSpacesBridgedMoveOperation)
- (instancetype)initWithWindows:(NSArray<NSNumber *> *)windows spaceID:(uint64_t)spaceID;
- (void)performWithWMBridgeDelegate;
@end

BOOL HSSpacesMoveWindowsToSpace(NSArray<NSNumber *> *windows, uint64_t spaceID) {
    Class operationClass = NSClassFromString(@"SLSBridgedMoveWindowsToManagedSpaceOperation");
    if (!operationClass
        || ![operationClass instancesRespondToSelector:@selector(initWithWindows:spaceID:)]
        || ![operationClass instancesRespondToSelector:@selector(performWithWMBridgeDelegate)]) {
        return NO;
    }

    id operation = [[operationClass alloc] initWithWindows:windows spaceID:spaceID];
    if (!operation) {
        return NO;
    }
    [operation performWithWMBridgeDelegate];
    return YES;
}

// SkyLight's own name for ProcessSerialNumber, which has the same layout.
typedef struct {
    uint32_t highLongOfPSN;
    uint32_t lowLongOfPSN;
} HSCPSProcessSerNum;

@interface NSObject (HSSpacesBridgedSetFrontPSNOperation)
- (instancetype)initWithSpaceID:(uint64_t)spaceID psn:(HSCPSProcessSerNum)psn;
@end

BOOL HSSpacesSetFrontProcess(uint64_t spaceID, pid_t pid) {
    Class operationClass = NSClassFromString(@"SLSBridgedSpaceSetFrontPSNOperation");
    if (!operationClass
        || ![operationClass instancesRespondToSelector:@selector(initWithSpaceID:psn:)]
        || ![operationClass instancesRespondToSelector:@selector(performWithWMBridgeDelegate)]) {
        return NO;
    }

    ProcessSerialNumber processSerialNumber;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (GetProcessForPID(pid, &processSerialNumber) != noErr) {
        return NO;
    }
#pragma clang diagnostic pop
    HSCPSProcessSerNum psn = { processSerialNumber.highLongOfPSN, processSerialNumber.lowLongOfPSN };

    id operation = [[operationClass alloc] initWithSpaceID:spaceID psn:psn];
    if (!operation) {
        return NO;
    }
    [operation performWithWMBridgeDelegate];
    return YES;
}
