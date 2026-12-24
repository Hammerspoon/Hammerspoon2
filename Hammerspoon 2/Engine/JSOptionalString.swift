//
//  JSOptionalString.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore

/// The value of an optional string that a JSExport member was given, or nil if the script omitted
/// it or passed `undefined` or `null`.
///
/// JavaScriptCore never passes nil for a `String?` parameter or property. It converts whatever the
/// script passed to a string, so an omitted argument or `undefined` arrives as `"undefined"`, and
/// `null` as `"null"`. Pass every optional string through this before using it.
///
/// By default the strings `"undefined"` and `"null"` count as omitted too, which is fine for things
/// that are never called that: a network interface, a language, a file format. Where they could be
/// genuine values, such as a password or text to show or send, pass the parameter's position as
/// `index`. The value the script really passed then decides, so `"null"` is kept and `null` isn't.
///
/// - Parameters:
///   - value: The string as JavaScriptCore bridged it
///   - emptyIsOmitted: Whether an empty string also counts as omitted
///   - index: Set this if `"null"` and `"undefined"` are acceptable values: the parameter's
///     position in the JS call, from 0. A property's new value is at position 0. Only valid while
///     the member is being called, so not inside a `Task` or a Promise's executor
nonisolated func optionalJSString(_ value: String?, emptyIsOmitted: Bool = false,
                                  allowingNullTextAt index: Int? = nil) -> String? {
    guard let value else { return nil }
    if emptyIsOmitted && value.isEmpty { return nil }
    guard value == "undefined" || value == "null" else { return value }
    guard let index else { return nil }
    // Without arguments the caller is Swift, not a script, and means what it says
    guard let arguments = JSContext.currentArguments() as? [JSValue] else { return value }
    return arguments.indices.contains(index) && arguments[index].isString ? value : nil
}
