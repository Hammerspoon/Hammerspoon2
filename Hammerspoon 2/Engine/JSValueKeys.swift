//
//  JSValueKeys.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore

extension JSValue {
    /// The names of this object's enumerable string-keyed properties, or an empty array if it
    /// isn't an object.
    ///
    /// These are the names a `for…in` loop would visit, so unlike `Object.keys` they include
    /// enumerable properties inherited from the prototype chain. That makes no difference for
    /// the plain objects scripts usually pass. Symbols and non-enumerable properties are left out.
    ///
    /// Read with the C API rather than by calling `Object.keys`, which a user script could have
    /// replaced. Enumerating a proxy runs its traps, but no property getters run.
    var enumerableKeys: [String] {
        guard let ctx = unsafe context?.jsGlobalContextRef,
              let object = unsafe JSValueToObject(ctx, jsValueRef, nil) else { return [] }
        let names = unsafe JSObjectCopyPropertyNames(ctx, object)
        defer { unsafe JSPropertyNameArrayRelease(names) }
        let count = unsafe JSPropertyNameArrayGetCount(names)
        return (0..<count).compactMap { index in
            guard let name = unsafe JSPropertyNameArrayGetNameAtIndex(names, index) else { return nil }
            return unsafe JSStringCopyCFString(kCFAllocatorDefault, name) as String
        }
    }

    /// Whether this object has any of the properties ``enumerableKeys`` lists, without building
    /// their names. False if it isn't an object.
    var hasEnumerableKeys: Bool {
        guard let ctx = unsafe context?.jsGlobalContextRef,
              let object = unsafe JSValueToObject(ctx, jsValueRef, nil) else { return false }
        let names = unsafe JSObjectCopyPropertyNames(ctx, object)
        defer { unsafe JSPropertyNameArrayRelease(names) }
        return unsafe JSPropertyNameArrayGetCount(names) > 0
    }
}
