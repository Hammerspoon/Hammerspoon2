//
//  APICompletionData.swift
//  Hammerspoon 2
//
//  What Tab completion (JSCompletionEngine) knows from api.json. Compiled into both
//  Hammerspoon 2, for the Console, and hs2.
//

import Foundation

// MARK: - API data model

nonisolated struct APICompletionItem: Sendable {
    let name: String
    let paramNames: [String]
    let isProperty: Bool

    var formattedCompletion: String {
        if isProperty { return name }
        if paramNames.isEmpty { return "\(name)()" }
        return "\(name)(\(paramNames.joined(separator: ", ")))"
    }
}

/// The parts of api.json that completion needs.
///
/// api.json lists a module's own functions in `modules[].methods`/`properties`, and the
/// objects it hands out (e.g. `HSScreenAPI`) in `modules[].types[]`. Shared types such as
/// `HSRectAPI` live in the top-level `types[]`.
nonisolated struct APICompletionData: Sendable {
    /// Every documented module name (e.g. `"hs"`, `"hs.screen"`), including ones with no members.
    let moduleNames: Set<String>
    /// Module-level items keyed by module name (e.g. `"hs.screen"`).
    let moduleItems: [String: [APICompletionItem]]
    /// Instance-level items keyed by JS type name (e.g. `"HSScreen"`, as `obj.typeName` reports it).
    let instanceItems: [String: [APICompletionItem]]
    /// Return-type map: `"hs.screen.primary"` → `"HSScreen"`. Only single-object returns are recorded.
    let returnTypes: [String: String]

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url) else { return nil }
        self.init(data: data)
    }

    /// Reads and parses api.json, off the caller's actor.
    /// - Parameter url: Where api.json is
    /// - Returns: The parsed data, or nil if it couldn't be read or parsed
    @concurrent
    static func load(from url: URL) async -> APICompletionData? {
        APICompletionData(url: url)
    }

    init?(data: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let modules = json["modules"] as? [[String: Any]] else { return nil }

        var names: Set<String> = []
        var modItems: [String: [APICompletionItem]] = [:]
        var instItems: [String: [APICompletionItem]] = [:]
        var retTypes: [String: String] = [:]

        func addInstanceItems(of types: [[String: Any]]) {
            for type in types {
                guard let protocolName = type["name"] as? String else { continue }
                let items = Self.items(methods: type["methods"], properties: type["properties"], includeStatic: false)
                if !items.isEmpty {
                    instItems[Self.typeName(fromProtocol: protocolName), default: []].append(contentsOf: items)
                }
            }
        }

        for module in modules {
            guard let moduleName = module["name"] as? String else { continue }
            names.insert(moduleName)

            let items = Self.items(methods: module["methods"], properties: module["properties"], includeStatic: true)
            if !items.isEmpty {
                modItems[moduleName, default: []].append(contentsOf: items)
            }

            for method in module["methods"] as? [[String: Any]] ?? [] {
                guard let name = method["name"] as? String,
                      let returns = method["returns"] as? [String: Any],
                      let returnType = returns["type"] as? String,
                      let normalized = Self.objectTypeName(returnType) else { continue }
                retTypes["\(moduleName).\(name)"] = normalized
            }

            addInstanceItems(of: module["types"] as? [[String: Any]] ?? [])
        }
        addInstanceItems(of: json["types"] as? [[String: Any]] ?? [])

        self.moduleNames = names
        self.moduleItems = modItems
        self.instanceItems = instItems
        self.returnTypes = retTypes
    }

    /// JavaScript that evaluates to an array of the names of the Spoons loaded onto `hs.spoons`.
    ///
    /// They're attached at runtime, so api.json can't list them. They're the namespace's only
    /// own object-valued properties; its functions (`use`, `load`, …) come from api.json.
    ///
    /// Names that aren't JavaScript identifiers (a Spoon may be called `My-Spoon` or `1Spoon`) are
    /// left out: completion always inserts after `hs.spoons.`, and `hs.spoons.My-Spoon` isn't valid.
    /// So are names starting with `_`, which are private.
    static let loadedSpoonNamesJS = """
        (function(){try{var s=hs.spoons;return Object.keys(s).filter(function(k){\
        return /^[A-Za-z$][A-Za-z0-9_$]*$/.test(k)&&typeof s[k]==='object'&&s[k]!==null})}\
        catch(e){return []}})()
        """

    /// Names of the modules directly below `moduleName` (e.g. `"hs"` → `["screen", "window", …]`).
    func subModuleNames(of moduleName: String) -> [String] {
        let prefix = moduleName + "."
        return moduleNames.compactMap { name in
            guard name.hasPrefix(prefix) else { return nil }
            let remainder = String(name.dropFirst(prefix.count))
            return remainder.contains(".") ? nil : remainder
        }
    }

    private static func items(methods: Any?, properties: Any?, includeStatic: Bool) -> [APICompletionItem] {
        var items: [APICompletionItem] = []
        for method in methods as? [[String: Any]] ?? [] {
            guard let name = method["name"] as? String else { continue }
            if !includeStatic, method["isStatic"] as? Bool == true { continue }
            let params = (method["params"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
            items.append(APICompletionItem(name: name, paramNames: params, isProperty: false))
        }
        for property in properties as? [[String: Any]] ?? [] {
            guard let name = property["name"] as? String else { continue }
            items.append(APICompletionItem(name: name, paramNames: [], isProperty: true))
        }
        return items
    }

    /// `"HSScreenAPI"` → `"HSScreen"`, the name the object reports as its `typeName`.
    private static func typeName(fromProtocol name: String) -> String {
        name.hasSuffix("API") ? String(name.dropLast(3)) : name
    }

    /// The type named by a single-object return type (`"HSScreen"`, `"HSFile | null"`),
    /// or `nil` for arrays, dictionaries, unions and anything that isn't one plain identifier.
    static func objectTypeName(_ type: String) -> String? {
        var t = type.trimmingCharacters(in: .whitespaces)
        for suffix in [" | null", " | undefined", "?"] where t.hasSuffix(suffix) {
            t = String(t.dropLast(suffix.count))
        }
        guard let first = t.first, first.isLetter,
              t.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { return nil }
        return t
    }
}
