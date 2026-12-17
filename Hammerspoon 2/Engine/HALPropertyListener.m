//
//  HALPropertyListener.m
//  Hammerspoon 2
//

#import "HALPropertyListener.h"

@implementation HALPropertyListener {
    /// Removes the listener. Captures the block that was registered, so that the HAL is given the
    /// same pointer again.
    dispatch_block_t _removal;
}

- (instancetype)initWithRemoval:(dispatch_block_t)removal {
    self = [super init];
    if (self) {
        _removal = [removal copy];
    }
    return self;
}

+ (instancetype)listenerForAudioObject:(AudioObjectID)objectID
                               address:(AudioObjectPropertyAddress)address
                                 queue:(dispatch_queue_t)queue
                               handler:(void (^)(void))handler {
    AudioObjectPropertyListenerBlock block = [^(UInt32 count, const AudioObjectPropertyAddress *addresses) {
        handler();
    } copy];
    if (AudioObjectAddPropertyListenerBlock(objectID, &address, queue, block) != noErr) {
        return nil;
    }
    return [[self alloc] initWithRemoval:^{
        AudioObjectRemovePropertyListenerBlock(objectID, &address, queue, block);
    }];
}

+ (instancetype)listenerForCMIOObject:(CMIOObjectID)objectID
                              address:(CMIOObjectPropertyAddress)address
                                queue:(dispatch_queue_t)queue
                              handler:(void (^)(void))handler {
    CMIOObjectPropertyListenerBlock block = [^(UInt32 count, const CMIOObjectPropertyAddress *addresses) {
        handler();
    } copy];
    if (CMIOObjectAddPropertyListenerBlock(objectID, &address, queue, block) != noErr) {
        return nil;
    }
    return [[self alloc] initWithRemoval:^{
        CMIOObjectRemovePropertyListenerBlock(objectID, &address, queue, block);
    }];
}

- (void)remove {
    dispatch_block_t removal = _removal;
    _removal = nil;
    if (removal) {
        removal();
    }
}

@end
