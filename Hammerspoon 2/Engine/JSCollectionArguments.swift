//
//  JSCollectionArguments.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore
import JavaScriptCoreExtras

/// A JavaScript array that a JSExport member takes, whose elements should all be `Element`s.
///
/// Never declare a JSExport parameter or settable property as a typed Swift collection (`[String]`,
/// `[Int]`, `[String: String]`, `[[String: Any]]`, ...). JavaScriptCore converts whatever the script
/// passes into an `NSArray` or `NSDictionary`, and Swift's bridging then force-casts every element,
/// aborting the whole app on the first one that doesn't match. Something as small as passing a
/// callback where `hs.task.create()` expects its arguments array was enough to crash at launch.
///
/// Declare the member with `JSArray<Element>` instead. To JavaScriptCore it's a plain `JSValue`, so
/// nothing is converted on the way in; convert it with ``JSValue/toArray(of:named:)`` inside
/// ``convertJSArguments(_:_:)``, which reports a mismatch as an error thrown into the calling
/// script. The element type is there for readers and for the docs pipeline, which documents the
/// member as taking `[Element]`. `scripts/check-bridged-collections.js` rejects typed collections.
typealias JSArray<Element> = JSValue

/// A JavaScript object that a JSExport member takes, whose values should all be `Value`s. See
/// ``JSArray`` for why. The docs pipeline documents it as `[String: Value]`.
typealias JSDictionary<Value> = JSValue

/// A type that the elements of a ``JSArray``, or the values of a ``JSDictionary``, can be
/// converted to.
///
/// Arrays and string-keyed dictionaries conform whatever they hold, so collections nest:
/// `toArray(of: [String].self, …)` takes an array of arrays of strings, and
/// `toDictionary(of: [String: Any].self, …)` an object whose values are objects. Every element at
/// every depth is checked when its type conforms. Collections of `Any` (`[Any]`, `[String: Any]`)
/// check only that the value is an array or object, and leave what's inside it unchecked, as
/// JavaScriptCore converted it.
protocol JSCollectionElement {
    /// What one of these is called in an error message, e.g. "a string"
    static var singularDescription: String { get }

    /// What several of these are called in an error message, e.g. "strings"
    static var pluralDescription: String { get }
}

extension String: JSCollectionElement {
    static var singularDescription: String { "a string" }
    static var pluralDescription: String { "strings" }
}

extension Int: JSCollectionElement {
    static var singularDescription: String { "an integer" }
    static var pluralDescription: String { "integers" }
}

extension Double: JSCollectionElement {
    static var singularDescription: String { "a number" }
    static var pluralDescription: String { "numbers" }
}

extension Array: JSCollectionElement {
    static var singularDescription: String { "an array\(Self.elementSuffix(" of "))" }
    static var pluralDescription: String { "arrays\(Self.elementSuffix(" of "))" }

    /// `prefix` and what the elements are, or nothing if they can be anything
    private static func elementSuffix(_ prefix: String) -> String {
        (Element.self as? any JSCollectionElement.Type).map { prefix + $0.pluralDescription } ?? ""
    }
}

// Unconstrained on Value, rather than one conformance for [String: Any] and another for typed
// values, because a type can only conform once
extension Dictionary: JSCollectionElement where Key == String {
    static var singularDescription: String { "an object\(Self.valueSuffix)" }
    static var pluralDescription: String { "objects\(Self.valueSuffix)" }

    /// What the values are, or nothing if they can be anything
    private static var valueSuffix: String {
        (Value.self as? any JSCollectionElement.Type).map { " whose values are " + $0.pluralDescription } ?? ""
    }
}

/// Why a ``JSArray`` or ``JSDictionary`` argument couldn't be converted. `message` begins with the
/// argument's name, e.g. "arguments must be an array of strings, not a function".
struct JSArgumentError: Error {
    let message: String
}

/// Runs `convert`, which converts a JSExport member's ``JSArray`` and ``JSDictionary`` arguments,
/// and returns its result. If a conversion fails, this throws an error into the calling script
/// (prefixed with `caller`, e.g. `"hs.task.create()"`) and returns nil, so the member can return
/// straight away; whatever it returns is ignored, because the script sees the exception instead.
func convertJSArguments<T>(_ caller: String, _ convert: () throws -> T) -> T? {
    do {
        return try convert()
    } catch {
        let reason = (error as? JSArgumentError)?.message ?? error.localizedDescription
        let message = "\(caller): \(reason)"
        if let context = JSContext.current() {
            context.exception = JSValue(newErrorFromMessage: message, in: context)
        } else {
            AKError(message)
        }
        return nil
    }
}

extension JSValue {
    /// This value as an array of `Element`s.
    /// - Throws: ``JSArgumentError`` (naming the argument `name`) if this isn't an array, or any of
    ///   its elements isn't an `Element`
    func toArray<Element: JSCollectionElement>(of _: Element.Type, named name: String) throws -> [Element] {
        let expected = [Element].singularDescription
        guard isArray, let items = toArray() else {
            throw JSArgumentError(message: "\(name) must be \(expected), not \(typeDescription)")
        }
        return try items.enumerated().map { index, item in
            // A conditional cast checks every element of a nested collection, and fails rather than traps
            guard let element = item as? Element else {
                let problem = Self.mismatch(atIndex(index), expected: Element.self)
                throw JSArgumentError(message: "\(name) must be \(expected), but item \(index) \(problem)")
            }
            return element
        }
    }

    /// This value as an array of `Element`s, or nil if it's `null` or `undefined`.
    /// - Throws: ``JSArgumentError`` as for ``toArray(of:named:)``
    func toOptionalArray<Element: JSCollectionElement>(of type: Element.Type, named name: String) throws -> [Element]? {
        isNull || isUndefined ? nil : try toArray(of: type, named: name)
    }

    /// This value as a dictionary of `Value`s, keyed by the object's property names.
    /// - Throws: ``JSArgumentError`` (naming the argument `name`) if this isn't a plain object, or
    ///   any of its values isn't a `Value`
    func toDictionary<Value: JSCollectionElement>(of _: Value.Type, named name: String) throws -> [String: Value] {
        let expected = [String: Value].singularDescription
        guard isObject, !isArray, !isFunction, let object = toDictionary() as? [String: Any] else {
            throw JSArgumentError(message: "\(name) must be \(expected), not \(typeDescription)")
        }
        return try object.reduce(into: [:]) { result, entry in
            guard let value = entry.value as? Value else {
                let problem = Self.mismatch(forProperty(entry.key), expected: Value.self)
                throw JSArgumentError(message: "\(name) must be \(expected), but its \"\(entry.key)\" value \(problem)")
            }
            result[entry.key] = value
        }
    }

    /// This value as a dictionary of `Value`s, or nil if it's `null` or `undefined`.
    /// - Throws: ``JSArgumentError`` as for ``toDictionary(of:named:)``
    func toOptionalDictionary<Value: JSCollectionElement>(of type: Value.Type, named name: String) throws -> [String: Value]? {
        isNull || isUndefined ? nil : try toDictionary(of: type, named: name)
    }

    /// `object` (an array or dictionary) as a value in the JS context of the call in progress, for
    /// the getter of a ``JSArray`` or ``JSDictionary`` property. Only JavaScript reads these, so
    /// there's always a current context; the fallback just avoids crashing if Swift ever does.
    static func bridging(_ object: Any) -> JSValue {
        JSValue(object: object, in: JSContext.current() ?? JSContext())
    }

    /// Why `value` isn't an `expected`, to follow "item 1" or "its "x" value": "is a number", or
    /// for a collection of the right kind with the wrong contents, "isn't an array of strings"
    private static func mismatch(_ value: JSValue?, expected: any JSCollectionElement.Type) -> String {
        guard let actual = value?.typeDescription else { return "isn't \(expected.singularDescription)" }
        return expected.singularDescription.hasPrefix(actual) ? "isn't \(expected.singularDescription)" : "is \(actual)"
    }

    /// This value's kind, for an error message: "a string", "null", "a function" and so on
    var typeDescription: String {
        if isUndefined { return "undefined" }
        if isNull { return "null" }
        if isBoolean { return "a boolean" }
        if isNumber { return "a number" }
        if isString { return "a string" }
        if isArray { return "an array" }
        if isDate { return "a date" }
        if isFunction { return "a function" }
        return "an object"
    }
}
