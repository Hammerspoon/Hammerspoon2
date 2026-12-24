//
//  JSOptionalString.swift
//  Hammerspoon 2
//

import Foundation
import JavaScriptCore

/// An optional string parameter of a JSExport method.
///
/// Never declare one as `String?`. JavaScriptCore doesn't pass nil for those: it converts whatever
/// the script passed to a string, so an omitted argument arrives as `"undefined"` and `null` as
/// `"null"`, and they get used as real values. `hs.http.post(url, null)` sent the text `null`.
///
/// Declare the parameter as `JSOptionalString` instead. To JavaScriptCore it's a plain `JSValue`, so
/// nothing is converted on the way in. Convert it with ``JSValue/optionalString(emptyIsOmitted:)`` as
/// the first thing the method does. The docs pipeline documents it as `String?`, and
/// `scripts/check-optional-strings.js` rejects `String?` parameters.
///
/// Settable properties are the exception: they stay `String?`, so that their getters can return one,
/// and their setters use ``optionalPropertyString(_:emptyIsOmitted:)``.
typealias JSOptionalString = JSValue

extension JSValue {
    /// The string a ``JSOptionalString`` parameter was given, or nil if the script omitted it or
    /// passed `undefined` or `null`. The text `"null"` is a string like any other. Anything that isn't
    /// a string is converted to one as JavaScript would, as for a `String` parameter.
    /// - Parameter emptyIsOmitted: Whether an empty string also counts as omitted
    func optionalString(emptyIsOmitted: Bool = false) -> String? {
        guard !isUndefined, !isNull, let string = toString() else { return nil }
        return emptyIsOmitted && string.isEmpty ? nil : string
    }
}

/// The value a script is setting a JSExport `String?` property to, or nil if it's `undefined` or
/// `null`, which JavaScriptCore passes to the setter as the strings `"undefined"` and `"null"`. Only
/// for use in the property's setter, on its `newValue`.
///
/// - Parameters:
///   - newValue: The string as JavaScriptCore bridged it
///   - emptyIsOmitted: Whether an empty string also counts as nil
func optionalPropertyString(_ newValue: String?, emptyIsOmitted: Bool = false) -> String? {
    guard let newValue else { return nil }
    if emptyIsOmitted && newValue.isEmpty { return nil }
    guard newValue == "undefined" || newValue == "null" else { return newValue }
    // It could really be that text, so look at the value the script passed. Without arguments the
    // setter was called from Swift, which means what it says.
    guard let value = (JSContext.currentArguments() as? [JSValue])?.first else { return newValue }
    return value.isString ? newValue : nil
}
