//
//  OSADescriptorDisplayer.swift
//  HammerspoonOSAScriptHelper
//
//  Renders Apple event descriptors as source text, using the OSA component
//  instance that ran the script.
//

import Foundation
import OSAKit
import Carbon

/// Renders descriptors the way the script's own language displays them, for
/// example AppleScript's `folder "Users" of startup disk of application "Finder"`
/// or `read write`.
///
/// Terminology comes from the component instance the script ran in. It has
/// loaded the terms of every application the script's `tell` blocks target, plus
/// AppleScript's and the scripting additions' own, so keywords and constants from
/// those applications resolve to their names.
///
/// Not thread-safe: use one displayer per request, on the thread that ran the
/// script, as the component instance itself must not be shared between threads.
nonisolated final class OSADescriptorDisplayer {
    private let languageInstance: OSALanguageInstance
    private var keyNames: [AEKeyword: String] = [:]
    private var constantNames: [DescType: String] = [:]

    init(languageInstance: OSALanguageInstance) {
        self.languageInstance = languageInstance
    }

    /// The source text the script's language shows for `descriptor`, or `nil` if
    /// it can't be displayed.
    func display(_ descriptor: NSAppleEventDescriptor) -> String? {
        guard let aeDesc = descriptor.aeDesc else { return nil }
        let component = languageInstance.componentInstance

        var valueID = OSAID(kOSANullScript)
        guard OSACoerceFromDesc(component, aeDesc, Int32(kOSAModeNull), &valueID) == noErr else {
            return nil
        }
        defer { OSADispose(component, valueID) }

        var text = AEDesc()
        guard OSADisplay(component, valueID, DescType(typeUnicodeText), Int32(kOSAModeNull), &text) == noErr else {
            return nil
        }
        return NSAppleEventDescriptor(aeDescNoCopy: &text).stringValue
    }

    /// The name a record field with this keyword has in the script's language,
    /// e.g. `button returned` for `bhit`.
    ///
    /// AppleScript shows a keyword it has no term for as `«class xxxx»`, and OSA
    /// JavaScript shows every keyword as its four-character code.
    func recordKey(for keyword: AEKeyword) -> String {
        if let cached = keyNames[keyword] { return cached }

        // Display a one-field record, `{<key>:0}`, and take the key back out.
        let probe = NSAppleEventDescriptor.record()
        probe.setDescriptor(NSAppleEventDescriptor(int32: 0), forKeyword: keyword)

        var name = fourCharCode(keyword)
        if let shown = display(probe), shown.hasPrefix("{"), shown.hasSuffix(":0}") {
            let key = String(shown.dropFirst().dropLast(3))
            if let unquoted = Self.unquoted(key) ?? (key.isEmpty ? nil : key) {
                name = unquoted
            }
        }

        keyNames[keyword] = name
        return name
    }

    /// The name of a type or enumerated constant in the script's language, e.g.
    /// `folder` for `cfol` or `read write` for `rdwr`.
    ///
    /// AppleScript shows a constant it has no term for as `«class xxxx»` or
    /// `«constant ****xxxx»`; for OSA JavaScript, which has no names for them,
    /// this is the four-character code.
    func constantName(for descriptor: NSAppleEventDescriptor, code: DescType) -> String {
        if let cached = constantNames[code] { return cached }

        var name = fourCharCode(code)
        if let shown = display(descriptor) {
            if let unquoted = Self.unquoted(shown) {
                name = unquoted
            } else if !shown.isEmpty, shown != "undefined", shown != "null" {
                name = shown
            }
        }

        constantNames[code] = name
        return name
    }

    /// `"text"` → `text`, for the JSON-style string literals OSA JavaScript shows.
    private static func unquoted(_ text: String) -> String? {
        guard text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\""),
              let data = text.data(using: .utf8) else {
            return nil
        }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? String
    }
}

/// The four characters of a four-character code, e.g. `pnam`.
nonisolated func fourCharCode(_ code: FourCharCode) -> String {
    let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }
    return String(bytes: bytes, encoding: .macOSRoman) ?? String(format: "%08x", code)
}
