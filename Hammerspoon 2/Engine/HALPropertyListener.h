//
//  HALPropertyListener.h
//  Hammerspoon 2
//

#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreMediaIO/CMIOHardware.h>

NS_ASSUME_NONNULL_BEGIN

/// A listener registered for a property of a Core Audio or CoreMediaIO object.
///
/// This is Objective-C because such a listener can't be removed from Swift (#641). The HAL finds
/// the listener to remove by comparing block pointers, and Swift wraps its closure in a new block
/// for each call, even one stored in a @c \@convention(block) variable. So the block passed to
/// @c AudioObjectRemovePropertyListenerBlock is never the one that was added, yet it returns
/// @c noErr and the listener keeps firing. Here the same block reaches both calls.
///
/// Use it through @c HALListener, which supplies the queue and runs the handler on the main actor.
@interface HALPropertyListener : NSObject

/// Listens to a Core Audio object, calling @c handler on @c queue each time the property changes.
/// @return The listener, or @c nil if Core Audio refused to register it.
+ (nullable instancetype)listenerForAudioObject:(AudioObjectID)objectID
                                        address:(AudioObjectPropertyAddress)address
                                          queue:(dispatch_queue_t)queue
                                        handler:(void (^ NS_SWIFT_SENDABLE)(void))handler;

/// Listens to a CoreMediaIO object, calling @c handler on @c queue each time the property changes.
/// @return The listener, or @c nil if CoreMediaIO refused to register it.
+ (nullable instancetype)listenerForCMIOObject:(CMIOObjectID)objectID
                                       address:(CMIOObjectPropertyAddress)address
                                         queue:(dispatch_queue_t)queue
                                       handler:(void (^ NS_SWIFT_SENDABLE)(void))handler;

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

/// Stops listening. Calling it again does nothing.
///
/// This must be called to stop listening: releasing the object doesn't.
- (void)remove;

@end

NS_ASSUME_NONNULL_END
