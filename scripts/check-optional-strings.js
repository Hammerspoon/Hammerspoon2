#!/usr/bin/env node

/**
 * Optional String Check
 *
 * Fails if a JSExport protocol declares a method or initializer that takes a `String?`, or a
 * settable `String?` property whose setter doesn't use `optionalPropertyString()`.
 *
 * JavaScriptCore never passes nil for these. An omitted argument arrives as the string "undefined",
 * and null as "null", so unless every member remembers to check, they're used as real values:
 * `hs.http.post(url, null)` sent the text "null". Take a `JSOptionalString` instead, which can't be
 * used as a string without converting it. See "Hammerspoon 2/Engine/JSOptionalString.swift".
 */

const fs = require('fs');
const path = require('path');
const { parenthesised, splitParams, swiftFiles } = require('./check-bridged-collections.js');

const SOURCE_DIR = path.join(__dirname, '..', 'Hammerspoon 2');

const isOptionalString = type => /^(String\s*\?|Optional\s*<\s*String\s*>)$/.test(type.trim());

/** The index just past the `}` matching the `{` at `open`. */
function blockEnd(text, open) {
    let depth = 0;
    for (let i = open; i < text.length; i++) {
        if (text[i] === '{') depth++;
        else if (text[i] === '}' && --depth === 0) return i + 1;
    }
    return text.length;
}

/**
 * Find the unsafe optional strings in a Swift file's source.
 * Returns [{ line, member, kind }], where line is 1-based and kind is 'parameter' or 'property'.
 */
function findOptionalStrings(source) {
    const found = [];
    // Blank out comments, keeping offsets (and so line numbers) intact
    const code = source.replace(/\/\/[^\n]*|\/\*[\s\S]*?\*\//g, match => match.replace(/[^\n]/g, ' '));
    const lineOf = offset => code.slice(0, offset).split('\n').length;

    for (const protocol of code.matchAll(/\bprotocol\s+\w+\s*:[^{]*\bJSExport\b[^{]*\{/g)) {
        const start = protocol.index + protocol[0].length - 1;
        const end = blockEnd(code, start);
        const body = code.slice(start, end);

        for (const member of body.matchAll(/\b(?:func\s+(\w+)|(init)\??)\s*\(/g)) {
            const list = parenthesised(body, member.index + member[0].length - 1) || '';
            for (const param of splitParams(list)) {
                const colon = param.indexOf(':');
                if (colon === -1 || !isOptionalString(param.slice(colon + 1).split('=')[0])) continue;
                const label = param.slice(0, colon).trim().split(/\s+/).pop();
                found.push({ line: lineOf(start + member.index), member: `${member[1] || member[2]}(${label}:)`, kind: 'parameter' });
            }
        }

        for (const property of body.matchAll(/\bvar\s+(\w+)\s*:\s*([^{\n]+?)\s*\{\s*get\s+set\s*\}/g)) {
            if (!isOptionalString(property[2])) continue;
            // The implementation is in the same file as the protocol, outside it
            const outside = code.slice(0, start) + code.slice(end);
            const declaration = new RegExp(`\\bvar\\s+${property[1]}\\s*:\\s*String\\?\\s*\\{`).exec(outside);
            const open = declaration ? declaration.index + declaration[0].length - 1 : -1;
            if (open !== -1 && /\boptionalPropertyString\(newValue\b/.test(outside.slice(open, blockEnd(outside, open)))) continue;
            found.push({ line: lineOf(start + property.index), member: `var ${property[1]}`, kind: 'property' });
        }
    }
    return found.sort((a, b) => a.line - b.line);
}

function main() {
    const errors = [];
    for (const file of swiftFiles(SOURCE_DIR)) {
        const rel = path.relative(path.join(SOURCE_DIR, '..'), file).split(path.sep).join('/');
        for (const { line, member, kind } of findOptionalStrings(fs.readFileSync(file, 'utf8'))) {
            const fix = kind === 'parameter'
                ? 'is a String?, which is "undefined" or "null" rather than nil when a script leaves it out or passes null. Use JSOptionalString'
                : 'is a settable String?, which is "null" rather than nil when a script sets it to null. Use optionalPropertyString(newValue) in its setter, in the same file';
            errors.push(`${rel}:${line}: ${member} ${fix} (Engine/JSOptionalString.swift).`);
        }
    }
    if (errors.length) {
        for (const error of errors) console.error(`❌ ${error}`);
        process.exit(1);
    }
    console.log('✓ No JS-visible members use a String? without handling null and undefined');
}

if (require.main === module) {
    main();
}

module.exports = { findOptionalStrings };
