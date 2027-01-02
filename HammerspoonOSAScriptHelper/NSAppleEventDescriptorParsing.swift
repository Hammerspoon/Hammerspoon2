//
//  NSAppleEventDescriptorParsing.swift
//  HammerspoonOSAScriptHelper
//
//  Converts an NSAppleEventDescriptor returned by OSAScript into a value
//  suitable for JSON serialisation. Originally a port of Hammerspoon v1's
//  NSAppleEventDescriptor+Parsing category.
//

import Foundation

// ---------------------------------------------------------------------------
// Four-char-code constants used below (avoiding a Carbon import).
// Each constant is the big-endian byte sequence of its four-character tag.
// ---------------------------------------------------------------------------
// swiftlint:disable colon
nonisolated private let kTypeUnicodeText:             DescType = 0x75747874  // 'utxt'
nonisolated private let kTypeUTF8Text:                DescType = 0x75746638  // 'utf8'
nonisolated private let kTypeUTF16ExternalRep:        DescType = 0x75743136  // 'ut16'
nonisolated private let kTypeChar:                    DescType = 0x54455854  // 'TEXT'
nonisolated private let kTypeStyledText:              DescType = 0x7374796C  // 'styl'
nonisolated private let kTypeIntlText:                DescType = 0x69747874  // 'itxt'
nonisolated private let kTypeTrue:                    DescType = 0x74727565  // 'true'
nonisolated private let kTypeFalse:                   DescType = 0x66616C73  // 'fals'
nonisolated private let kTypeBoolean:                 DescType = 0x626F6F6C  // 'bool'
nonisolated private let kTypeSInt16:                  DescType = 0x73686F72  // 'shor'
nonisolated private let kTypeSInt32:                  DescType = 0x6C6F6E67  // 'long'
nonisolated private let kTypeSInt64:                  DescType = 0x636F6D70  // 'comp'
nonisolated private let kTypeUInt16:                  DescType = 0x75736872  // 'ushr'
nonisolated private let kTypeUInt32:                  DescType = 0x6D61676E  // 'magn'
nonisolated private let kTypeUInt64:                  DescType = 0x75636F6D  // 'ucom'
nonisolated private let kTypeIEEE32BitFloatingPoint:  DescType = 0x73696E67  // 'sing'
nonisolated private let kTypeIEEE64BitFloatingPoint:  DescType = 0x646F7562  // 'doub'
nonisolated private let kType128BitFloatingPoint:     DescType = 0x6C64626C  // 'ldbl'
nonisolated private let kTypeExtended:                DescType = 0x65787465  // 'exte'
nonisolated private let kTypeAEList:                  DescType = 0x6C697374  // 'list'
nonisolated private let kTypeAERecord:                DescType = 0x7265636F  // 'reco'
nonisolated private let kTypeNull:                    DescType = 0x6E756C6C  // 'null'
nonisolated private let kTypeType:                    DescType = 0x74797065  // 'type'
nonisolated private let kTypeEnumerated:              DescType = 0x656E756D  // 'enum'
nonisolated private let kTypeMissingValue:            DescType = 0x6D736E67  // 'msng'
nonisolated private let kTypeLongDateTime:            DescType = 0x6C647420  // 'ldt '
nonisolated private let kTypeAlias:                   DescType = 0x616C6973  // 'alis'
nonisolated private let kTypeFileURL:                 DescType = 0x6675726C  // 'furl'
nonisolated private let kTypeFSS:                     DescType = 0x66737320  // 'fss '
nonisolated private let kTypeFSRef:                   DescType = 0x66737266  // 'fsrf'
nonisolated private let kTypeBookmarkData:            DescType = 0x626D726B  // 'bmrk'
nonisolated private let kTypeObjectSpecifier:         DescType = 0x6F626A20  // 'obj '
nonisolated private let kTypeInsertionLoc:            DescType = 0x696E736C  // 'insl'
nonisolated private let kTypeRangeDescriptor:         DescType = 0x72616E67  // 'rang'
nonisolated private let kTypeCompDescriptor:          DescType = 0x636D7064  // 'cmpd'
nonisolated private let kTypeLogicalDescriptor:       DescType = 0x6C6F6769  // 'logi'
nonisolated private let kTypeWhoseDescriptor:         DescType = 0x77686F73  // 'whos'
nonisolated private let kTypeWhoseRange:              DescType = 0x77726E67  // 'wrng'
nonisolated private let kTypeAppleEvent:              DescType = 0x61657674  // 'aevt'
nonisolated private let kTypeFile:                    DescType = 0x66696C65  // 'file'
nonisolated private let kKeywordWant:                 AEKeyword = 0x77616E74 // 'want'
nonisolated private let kKeywordFrom:                 AEKeyword = 0x66726F6D // 'from'
nonisolated private let kKeywordUsrf:                 AEKeyword = 0x75737266 // 'usrf'
nonisolated private let kKeywordClass:                AEKeyword = 0x70636C73 // 'pcls'
// swiftlint:enable colon

/// Descriptors that are AE records internally, but describe a reference or a
/// test rather than holding data, so they are shown as source text instead of
/// being unpacked into objects.
nonisolated private let referenceTypes: Set<DescType> = [
    kTypeObjectSpecifier, kTypeInsertionLoc, kTypeRangeDescriptor, kTypeCompDescriptor,
    kTypeLogicalDescriptor, kTypeWhoseDescriptor, kTypeWhoseRange, kTypeAppleEvent
]

extension NSAppleEventDescriptor {

    /// Whether this descriptor holds text, which `stringValue` returns as is.
    nonisolated var isTextDescriptor: Bool {
        switch descriptorType {
        case kTypeUnicodeText, kTypeUTF8Text, kTypeUTF16ExternalRep, kTypeChar, kTypeStyledText, kTypeIntlText:
            return true
        default:
            return false
        }
    }

    /// Recursively converts an `NSAppleEventDescriptor` into a value that
    /// `JSONSerialization` can handle: `String`, `Bool`, `NSNumber`, `[Any]`,
    /// `[String: Any]`, or `NSNull`.
    ///
    /// Names of record keys and constants, and the text of object specifiers and
    /// anything else without a JSON equivalent, come from `displayer`, so they
    /// read the way the script's language shows them.
    nonisolated func toJSONCompatibleObject(using displayer: OSADescriptorDisplayer) -> Any {
        // A record with a `class` field comes back typed as that class (e.g. Finder's
        // `properties of home` is a 'cfol', and `{class:integer}` is even a 'long'),
        // so records have to be recognised before their descriptor type is looked at.
        if isRecordDescriptor, !referenceTypes.contains(descriptorType) {
            return recordObject(using: displayer)
        }

        if isTextDescriptor {
            return stringValue ?? NSNull()
        }

        switch descriptorType {

        // ── Booleans ─────────────────────────────────────────────────────────
        case kTypeTrue:
            return true
        case kTypeFalse:
            return false
        case kTypeBoolean:
            return booleanValue

        // ── Numbers ──────────────────────────────────────────────────────────
        case kTypeSInt16, kTypeSInt32:
            // NSAppleEventDescriptor widens a 'shor' when asked for its int32Value.
            return NSNumber(value: int32Value)

        case kTypeSInt64, kTypeUInt16, kTypeUInt32, kTypeUInt64,
             kTypeIEEE32BitFloatingPoint, kTypeIEEE64BitFloatingPoint,
             kType128BitFloatingPoint, kTypeExtended:
            // JSON numbers are doubles, which is also what these are coerced to
            // when they reach JavaScript.
            if descriptorType == kTypeIEEE64BitFloatingPoint {
                return NSNumber(value: doubleValue)
            }
            if let coerced = coerce(toDescriptorType: kTypeIEEE64BitFloatingPoint) {
                return NSNumber(value: coerced.doubleValue)
            }
            return displayedValue(using: displayer)

        // ── List ─────────────────────────────────────────────────────────────
        case kTypeAEList:
            var result: [Any] = []
            let count = numberOfItems
            if count > 0 {
                for i in 1...count {
                    if let item = atIndex(i) {
                        result.append(item.toJSONCompatibleObject(using: displayer))
                    }
                }
            }
            return result

        // ── Dates ────────────────────────────────────────────────────────────
        case kTypeLongDateTime:
            guard let date = dateValue else { return displayedValue(using: displayer) }
            return date.formatted(.iso8601)

        // ── Files ────────────────────────────────────────────────────────────
        case kTypeAlias, kTypeFileURL, kTypeFSS, kTypeFSRef, kTypeBookmarkData:
            guard let url = fileURLValue else { return displayedValue(using: displayer) }
            return url.path(percentEncoded: false)

        // ── Null / type codes / enumerations ─────────────────────────────────
        case kTypeNull:
            return NSNull()

        case kTypeType:
            let code = typeCodeValue
            if code == kTypeMissingValue || code == kTypeNull {
                return NSNull()
            }
            return displayer.constantName(for: self, code: code)

        case kTypeEnumerated:
            return displayer.constantName(for: self, code: enumCodeValue)

        // ── Object specifiers ────────────────────────────────────────────────
        case kTypeObjectSpecifier:
            // `file "Macintosh HD:tmp"` (and OSA JavaScript's `Path("/tmp")`) is a
            // file reference, not an application object, so it becomes a path too.
            if isFileSpecifier, let url = fileURLValue {
                return url.path(percentEncoded: false)
            }
            return displayedValue(using: displayer)

        // ── Anything else: show it as source ─────────────────────────────────
        default:
            return displayedValue(using: displayer)
        }
    }

    /// Whether this object specifier is a bare `file "..."` or `alias "..."`, rather
    /// than one of an application's objects (`alias "..." of application "System Events"`).
    nonisolated private var isFileSpecifier: Bool {
        guard let wanted = forKeyword(kKeywordWant)?.typeCodeValue,
              wanted == kTypeFile || wanted == kTypeAlias,
              let container = forKeyword(kKeywordFrom) else {
            return false
        }
        return container.descriptorType == kTypeNull
    }

    /// The source text of a value with no JSON equivalent, e.g.
    /// `folder "Users" of startup disk of application "Finder"`.
    nonisolated private func displayedValue(using displayer: OSADescriptorDisplayer) -> Any {
        if let text = displayer.display(self) ?? stringValue {
            return text
        }
        return NSNull()
    }

    /// Converts an AE record into a dictionary that keeps every field.
    ///
    /// Fields with user-defined keys (`{firstName:"Alice"}`) are stored under the
    /// `usrf` keyword as an alternating key/value list, and keep the key as
    /// written. Every other field is keyed by an Apple event keyword
    /// (`{name:"Bob"}` is 'pnam'), which is named the way the script's language
    /// shows it. A record typed as a class (e.g. Finder's `properties of`) also
    /// gets a `class` field naming that class.
    nonisolated private func recordObject(using displayer: OSADescriptorDisplayer) -> [String: Any] {
        var dict: [String: Any] = [:]
        var keywordFields: [(AEKeyword, NSAppleEventDescriptor)] = []

        let count = numberOfItems
        if count > 0 {
            for i in 1...count {
                let keyword = keywordForDescriptor(at: i)
                guard let value = atIndex(i) else { continue }
                guard keyword == kKeywordUsrf else {
                    keywordFields.append((keyword, value))
                    continue
                }
                var j = 1
                while j + 1 <= value.numberOfItems {
                    if let key = value.atIndex(j)?.stringValue, let fieldValue = value.atIndex(j + 1) {
                        dict[key] = fieldValue.toJSONCompatibleObject(using: displayer)
                    }
                    j += 2
                }
            }
        }

        // User-defined keys go in first, as they are exactly what the script wrote.
        // A keyword field whose name is already taken (`{name:1, |name|:2}`) keeps
        // its raw form, numbered if even that is taken, so that it isn't lost either.
        func insert(_ value: Any, keyword: AEKeyword) {
            var key = displayer.recordKey(for: keyword)
            if dict[key] != nil {
                let rawKey = "«class \(fourCharCode(keyword))»"
                key = rawKey
                var suffix = 2
                while dict[key] != nil {
                    key = "\(rawKey) \(suffix)"
                    suffix += 1
                }
            }
            dict[key] = value
        }

        if descriptorType != kTypeAERecord {
            let classCode = NSAppleEventDescriptor(typeCode: descriptorType)
            insert(displayer.constantName(for: classCode, code: descriptorType), keyword: kKeywordClass)
        }
        for (keyword, value) in keywordFields {
            insert(value.toJSONCompatibleObject(using: displayer), keyword: keyword)
        }

        return dict
    }
}
