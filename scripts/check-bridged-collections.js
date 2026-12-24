#!/usr/bin/env node

/**
 * Bridged Collection Check
 *
 * Fails if an `@objc` method or initializer takes a typed Swift collection (`[String]`, `[Int]`,
 * `[String: String]`, `[[String: Any]]`, `Set<String>`, ...), or a JSExport protocol declares a
 * settable property of one.
 *
 * JavaScriptCore converts whatever a script passes for such a parameter into an NSArray or
 * NSDictionary, and Swift's bridging then force-casts each element to the declared type. One
 * element of the wrong type aborts the whole app (`hs.task.create(path, callback, args)` crashed
 * Hammerspoon at launch), so a script can't catch the error, and the user's config never gets a
 * chance to run again. Declare the member with `JSArray<Element>` or `JSDictionary<Value>` instead,
 * and convert it with the helpers in "Hammerspoon 2/Engine/JSCollectionArguments.swift", which
 * throw a catchable error into the script.
 *
 * Collections of `Any` are fine, because the casts can't fail: `[Any]`, `[AnyObject]`,
 * `[String: Any]` and `[AnyHashable: Any]` (JavaScript property names are always strings).
 * Return types are fine too, because the bridge only converts them from Swift to JavaScript.
 */

const fs = require('fs');
const path = require('path');

const SOURCE_DIR = path.join(__dirname, '..', 'Hammerspoon 2');

const SAFE_COLLECTIONS = new Set(['[Any]', '[AnyObject]', '[String: Any]', '[AnyHashable: Any]']);

/** Whether a Swift type is a collection whose bridging from JavaScript can abort the app. */
function isUnsafeCollection(type) {
    const bare = type.replace(/\s+/g, ' ').trim().replace(/[?!]$/, '').replace(/^inout /, '');
    if (SAFE_COLLECTIONS.has(bare)) return false;
    return bare.startsWith('[') || /^(Set|Array|Dictionary)</.test(bare);
}

/** The text from `open` (an index of `(`) to its matching `)`, or null if it isn't closed. */
function parenthesised(text, open) {
    let depth = 0;
    for (let i = open; i < text.length; i++) {
        if (text[i] === '(') depth++;
        else if (text[i] === ')' && --depth === 0) return text.slice(open + 1, i);
    }
    return null;
}

/** Split a parameter list at its top-level commas. */
function splitParams(list) {
    const parts = [];
    let depth = 0;
    let current = '';
    for (const [i, char] of [...list].entries()) {
        if ('([<'.includes(char)) depth++;
        // The > of a closure type's -> closes nothing
        else if (')]'.includes(char) || (char === '>' && list[i - 1] !== '-')) depth--;
        if (char === ',' && depth === 0) {
            parts.push(current);
            current = '';
        } else {
            current += char;
        }
    }
    if (current.trim()) parts.push(current);
    return parts;
}

/**
 * Find typed collections in the JS-visible members declared in a Swift file's source.
 * Returns [{ line, member, type }], where line is 1-based and member names the parameter or
 * property, e.g. `create(arguments:)` or `var flags`.
 */
function findBridgedCollections(source) {
    const found = [];
    // Blank out comments, keeping offsets (and so line numbers) intact
    const code = source.replace(/\/\/[^\n]*|\/\*[\s\S]*?\*\//g, match => match.replace(/[^\n]/g, ' '));
    const lineOf = offset => code.slice(0, offset).split('\n').length;

    // @objc methods and initializers, whose signatures may span several lines
    const member = /@objc\b(?:\([^)]*\))?[\w\s@]*?\b(?:func\s+(\w+)\s*(?:<[^>]*>)?|(init)\??)\s*\(/g;
    let match;
    while ((match = member.exec(code)) !== null) {
        const open = member.lastIndex - 1;
        const list = parenthesised(code, open);
        if (list === null) continue;
        const name = match[1] || match[2];
        for (const param of splitParams(list)) {
            const colon = param.indexOf(':');
            if (colon === -1) continue;
            const type = param.slice(colon + 1).split('=')[0];
            if (isUnsafeCollection(type)) {
                const label = param.slice(0, colon).trim().split(/\s+/).pop();
                const offset = open + 1 + list.indexOf(param) + colon;
                found.push({ line: lineOf(offset), member: `${name}(${label}:)`, type: type.trim() });
            }
        }
    }

    // Settable properties in protocols (every JS-visible property is declared in a JSExport one)
    const property = /@objc\b[\w\s@]*?\bvar\s+(\w+)\s*:\s*([^{\n]+?)\s*\{\s*get\s+set\s*\}/g;
    while ((match = property.exec(code)) !== null) {
        if (isUnsafeCollection(match[2])) {
            found.push({ line: lineOf(match.index), member: `var ${match[1]}`, type: match[2].trim() });
        }
    }

    return found.sort((a, b) => a.line - b.line);
}

function swiftFiles(dir) {
    return fs.readdirSync(dir, { withFileTypes: true }).flatMap(entry => {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) return swiftFiles(full);
        return entry.name.endsWith('.swift') ? [full] : [];
    });
}

function main() {
    const errors = [];
    for (const file of swiftFiles(SOURCE_DIR)) {
        const rel = path.relative(path.join(SOURCE_DIR, '..'), file).split(path.sep).join('/');
        for (const { line, member, type } of findBridgedCollections(fs.readFileSync(file, 'utf8'))) {
            errors.push(`${rel}:${line}: ${member} is a ${type}, which aborts the app if a script passes the wrong element type. Use JSArray<Element> or JSDictionary<Value> (Engine/JSCollectionArguments.swift) instead.`);
        }
    }
    if (errors.length) {
        for (const error of errors) console.error(`❌ ${error}`);
        process.exit(1);
    }
    console.log('✓ No JS-visible members take typed Swift collections');
}

if (require.main === module) {
    main();
}

module.exports = { findBridgedCollections, isUnsafeCollection, parenthesised, splitParams, swiftFiles };
