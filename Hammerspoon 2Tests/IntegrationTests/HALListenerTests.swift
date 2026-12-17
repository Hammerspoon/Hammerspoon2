//
//  HALListenerTests.swift
//  Hammerspoon 2Tests
//

import Testing
import CoreAudio
import CoreMediaIO
@testable import Hammerspoon_2

/// Checks that removed listeners really stop being called. The status the HAL returns can't be
/// relied on: it reports success even when it found no listener to remove (#641).
///
/// Each test changes whether this process lets the Mac sleep while doing I/O, as that needs no
/// audio device or camera, affects no other process, and isn't used by Hammerspoon.
@Suite("HALListener tests", .serialized)
struct HALListenerTests {
    @Test("a removed Core Audio listener is no longer called")
    func testAudioListenerRemoval() async throws {
        let object = AudioObjectID(kAudioObjectSystemObject)
        let address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertySleepingIsAllowed,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let size = UInt32(MemoryLayout<UInt32>.size)

        try await expectRemovalStopsCalls { handler in
            HALListener.audio(object, address, handler: handler)
        } set: { value in
            var address = address
            var value = value
            return unsafe AudioObjectSetPropertyData(object, &address, 0, nil, size, &value)
        }
    }

    @Test("a removed CoreMediaIO listener is no longer called")
    func testCMIOListenerRemoval() async throws {
        let object = CMIOObjectID(kCMIOObjectSystemObject)
        let address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertySleepingIsAllowed),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        let size = UInt32(MemoryLayout<UInt32>.size)

        try await expectRemovalStopsCalls { handler in
            HALListener.cmio(object, address, handler: handler)
        } set: { value in
            var address = address
            var value = value
            return unsafe CMIOObjectSetPropertyData(object, &address, 0, nil, size, &value)
        }
    }

    /// Registers two listeners and removes one. The other shows when a change has been delivered.
    /// - Parameter set: Sets the property, which starts (and is left) as 1
    private func expectRemovalStopsCalls(
        listen: (@escaping @MainActor @Sendable () -> Void) -> HALPropertyListener?,
        set: (UInt32) -> OSStatus
    ) async throws {
        let harness = JSTestHarness()
        var removedCalls = 0
        var remainingCalls = 0
        let removed = try #require(listen { removedCalls += 1 })
        defer { removed.remove() }
        let remaining = try #require(listen { remainingCalls += 1 })
        defer { remaining.remove() }

        #expect(set(0) == noErr)
        #expect(await harness.waitForAsync { removedCalls == 1 && remainingCalls == 1 })

        removed.remove()

        // Two changes, so that a call for the first would have arrived by the end of the second
        #expect(set(1) == noErr)
        #expect(await harness.waitForAsync { remainingCalls == 2 })
        #expect(set(0) == noErr)
        #expect(await harness.waitForAsync { remainingCalls == 3 })
        #expect(set(1) == noErr)
        #expect(removedCalls == 1)
    }
}
