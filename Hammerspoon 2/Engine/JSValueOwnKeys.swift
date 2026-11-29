//
//  JSValueOwnKeys.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore

extension JSValue {
    /// The names of this object's own enumerable properties, or an empty array if it isn't an
    /// object.
    ///
    /// Read with the C API rather than by calling `Object.keys`, which a user script could have
    /// replaced. Enumerating a proxy runs its `ownKeys` trap, but no property getters run.
    var ownEnumerableKeys: [String] {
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
}
