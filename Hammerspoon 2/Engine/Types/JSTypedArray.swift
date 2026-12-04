//
//  JSTypedArray.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore

// Bridging between Swift byte buffers and JavaScript typed arrays.
//
// JSExport has no automatic bridging for binary data, so these helpers use the
// JavaScriptCore C API directly. Type checks are done natively (JSValueGetTypedArrayType)
// rather than via JS globals like `instanceof Uint8Array`, which user code could replace.

/// Deallocator for buffers handed to `JSObjectMakeTypedArrayWithBytesNoCopy`.
///
/// This must be `nonisolated`: JavaScriptCore may call it from its heap collector thread, and
/// with the module's default MainActor isolation a closure literal here would get a MainActor
/// executor check that traps (EXC_BREAKPOINT) whenever the buffer is freed off the main thread.
nonisolated private func freeTypedArrayBytes(_ bytes: UnsafeMutableRawPointer?, _ context: UnsafeMutableRawPointer?) {
    unsafe free(bytes)
}

extension JSContext {
    /// Create a new `Uint8Array` in this context holding a copy of `bytes`.
    ///
    /// - Returns: The `Uint8Array`, or `nil` if JavaScriptCore could not allocate it.
    func makeUint8Array<Bytes: Collection>(_ bytes: Bytes) -> JSValue? where Bytes.Element == UInt8 {
        let count = bytes.count
        // malloc(0) may legitimately return NULL, so always allocate at least one byte.
        guard let buffer = unsafe malloc(max(count, 1)) else { return nil }
        let typed = unsafe buffer.bindMemory(to: UInt8.self, capacity: max(count, 1))
        for (i, byte) in bytes.enumerated() {
            unsafe typed[i] = byte
        }

        var exception: JSValueRef?
        // The typed array takes ownership of `buffer` and frees it when it is garbage collected.
        guard let object = unsafe JSObjectMakeTypedArrayWithBytesNoCopy(
            jsGlobalContextRef,
            kJSTypedArrayTypeUint8Array,
            buffer,
            count,
            freeTypedArrayBytes,
            nil,
            &exception
        ), unsafe exception == nil else {
            unsafe free(buffer)
            return nil
        }
        return unsafe JSValue(jsValueRef: object, in: self)
    }
}

extension JSValue {
    /// Whether this value is a typed array (e.g. `Uint8Array`) or an `ArrayBuffer`, checked
    /// without copying its bytes.
    var isTypedArrayOrArrayBuffer: Bool {
        var exception: JSValueRef?
        let type = unsafe JSValueGetTypedArrayType(context.jsGlobalContextRef, jsValueRef, &exception)
        return unsafe exception == nil && type != kJSTypedArrayTypeNone
    }

    /// If this value is a typed array (e.g. `Uint8Array`) or an `ArrayBuffer`, return a copy of
    /// the bytes it covers. Returns `nil` for any other value (including `DataView`).
    var typedArrayBytes: [UInt8]? {
        unsafe withTypedArrayBytes { (buffer: UnsafeRawBufferPointer) -> [UInt8] in unsafe Array(buffer) }
    }

    /// Like `typedArrayBytes`, but copies the bytes straight into a `Data`, for APIs that take
    /// one, rather than copying them twice via `Data([UInt8])`.
    var typedArrayData: Data? {
        unsafe withTypedArrayBytes { (buffer: UnsafeRawBufferPointer) -> Data in unsafe Data(buffer) }
    }

    /// The bytes a JS value stands for, for APIs that take "bytes" in any of the forms JS code
    /// tends to have them: a typed array (e.g. `Uint8Array`) or `ArrayBuffer`, an array of
    /// integers from 0 to 255, or a string (as its UTF-8 encoding).
    ///
    /// Returns `nil` for anything else, including an array holding anything other than such
    /// integers, so the caller can report it rather than quietly using some other bytes.
    var byteData: Data? {
        if let data = typedArrayData { return data }
        if isString { return toString().data(using: .utf8) }
        guard isArray else { return nil }
        let count = Int(forProperty("length").toUInt32())
        var bytes = [UInt8]()
        bytes.reserveCapacity(count)
        for index in 0..<count {
            // Checked element by element, so booleans (which bridge as NSNumber) are rejected
            guard let element = atIndex(index), element.isNumber,
                  let byte = UInt8(exactly: element.toDouble()) else { return nil }
            bytes.append(byte)
        }
        return Data(bytes)
    }

    /// If this value is a typed array or an `ArrayBuffer`, call `body` with the bytes it covers.
    /// The buffer is only valid during the call, and `body` must not run any JavaScript.
    /// - Returns: `body`'s result, or `nil` for any other value (including `DataView`).
    private func withTypedArrayBytes<T>(_ body: (UnsafeRawBufferPointer) -> T) -> T? {
        let ctx = unsafe context.jsGlobalContextRef
        let ref = unsafe jsValueRef
        var exception: JSValueRef?

        let type = unsafe JSValueGetTypedArrayType(ctx, ref, &exception)
        guard unsafe exception == nil, type != kJSTypedArrayTypeNone,
              let object = unsafe JSValueToObject(ctx, ref, &exception) else {
            return nil
        }

        let base: UnsafeMutableRawPointer?
        let offset: Int
        let length: Int
        if type == kJSTypedArrayTypeArrayBuffer {
            unsafe base = unsafe JSObjectGetArrayBufferBytesPtr(ctx, object, &exception)
            offset = 0
            length = unsafe JSObjectGetArrayBufferByteLength(ctx, object, &exception)
        } else {
            // JSObjectGetTypedArrayBytesPtr returns the start of the view's *underlying buffer*,
            // not the view's first byte, so the view's byte offset must be added. This is
            // verified by the `subarray()` and end-of-buffer view cases in
            // HSFSFileIntegrationTests ("writeBytes writes typed arrays, views, and ArrayBuffers"),
            // which would copy the wrong bytes if the pointer were already offset.
            unsafe base = unsafe JSObjectGetTypedArrayBytesPtr(ctx, object, &exception)
            offset = unsafe JSObjectGetTypedArrayByteOffset(ctx, object, &exception)
            length = unsafe JSObjectGetTypedArrayByteLength(ctx, object, &exception)
        }
        guard unsafe exception == nil else { return nil }
        guard length > 0 else { return unsafe body(UnsafeRawBufferPointer(start: nil, count: 0)) }
        guard let base = unsafe base else { return nil }

        return unsafe body(UnsafeRawBufferPointer(start: base.advanced(by: offset), count: length))
    }
}
