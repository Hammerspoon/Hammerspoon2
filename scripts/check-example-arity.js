#!/usr/bin/env node

/**
 * Example Arity Check
 *
 * A Swift parameter is only optional in hammerspoon.d.ts when its doc comment says so (with
 * `- Parameter name?:`), because nothing in a Swift signature tells a parameter that's fine to
 * leave out (a `Bool` that's `false` when omitted, say) from one that isn't. If a docstring
 * forgets the `?`, TypeScript users get "Expected 2 arguments, but got 1" for a call that works.
 *
 * The docs' own examples are the best record of which parameters can be left out, so this
 * checks every call an example makes to the method it documents passes at least as many
 * arguments as the method's required parameters.
 *
 * Reads the extracted docs JSON, so run `npm run docs:extract` first (test-docs.sh does).
 */

const fs = require('fs');
const path = require('path');

const JSON_DIR = path.join(__dirname, '..', 'docs', 'json');

/**
 * Count the arguments of the call whose opening parenthesis is at code[open], or return null
 * if the call isn't closed. Commas inside strings, brackets, braces and nested calls don't count.
 */
function countCallArgs(code, open) {
    let depth = 0;
    let count = 0;
    let current = '';
    let quote = null;
    for (let i = open; i < code.length; i++) {
        const c = code[i];
        if (quote) {
            if (c === '\\') {
                i++;
            } else if (c === quote) {
                quote = null;
            }
            current += c;
            continue;
        }
        if (c === '"' || c === "'" || c === '`') {
            quote = c;
        } else if ('([{'.includes(c)) {
            depth++;
            if (depth === 1) continue;
        } else if (')]}'.includes(c)) {
            depth--;
            if (depth === 0) {
                return current.trim() ? count + 1 : count;
            }
        } else if (c === ',' && depth === 1) {
            count++;
            current = '';
            continue;
        }
        current += c;
    }
    return null;
}

/** Escape every character that has a meaning in a regular expression. */
function escapeRegExp(text) {
    return text.replace(/[\\^$.*+?()[\]{}|]/g, '\\$&');
}

/**
 * Find the calls to a method in an example's code. For a module function the call is to its
 * full name (`hs.fs.volumes(`). For a method of a type, the receiver is whatever the example
 * named its object, so any `.name(` counts, except one called on the hs namespace itself (so a
 * window's `.webview(view)` isn't confused with `hs.ui.webview()`).
 * Returns the argument count of each call.
 */
function exampleCallArgCounts(code, methodName, moduleName = null) {
    const escaped = escapeRegExp(methodName);
    const pattern = moduleName
        ? new RegExp(`(?<![\\w$.])${escapeRegExp(moduleName)}\\.${escaped}\\s*\\(`, 'g')
        : new RegExp(`(?<!(?:^|[^\\w$.])hs(?:\\.[\\w$]+)*)\\.${escaped}\\s*\\(`, 'g');
    const counts = [];
    let match;
    while ((match = pattern.exec(code)) !== null) {
        const count = countCallArgs(code, match.index + match[0].length - 1);
        if (count !== null) counts.push(count);
    }
    return counts;
}

/**
 * The example code of a method. Swift methods' examples are extracted into `examples`; a JS
 * method's are only in its raw JSDoc, as the lines after `@example` up to the next tag.
 */
function methodExamples(method) {
    if (method.examples) {
        return method.examples.map(example => (typeof example === 'string' ? example : example.code) || '');
    }
    if (method.source !== 'javascript' || !method.rawDocumentation) return [];
    const examples = [];
    let current = null;
    for (const line of method.rawDocumentation.split('\n').map(l => l.replace(/^\s*\*\s?/, ''))) {
        if (line.trim().startsWith('@')) {
            if (current) examples.push(current.join('\n'));
            current = line.trim().startsWith('@example') ? [] : null;
        } else if (current) {
            current.push(line);
        }
    }
    if (current) examples.push(current.join('\n'));
    return examples;
}

/**
 * Check one docs JSON file, returning a message for each example call that passes fewer
 * arguments than its method requires. A module's file has `methods` and usually `types`;
 * types.json, for the shared types in Engine/Types, has only `types`. Any other file (such as
 * index.json) has neither, and has nothing to check.
 */
function checkModule(moduleData) {
    const problems = [];
    if (!moduleData || !moduleData.name) return problems;
    const check = (owner, method, moduleName) => {
        const params = method.params || [];
        const required = params.filter(p => !p.optional && !p.rest);
        for (const code of methodExamples(method)) {
            for (const count of exampleCallArgCounts(code, method.name, moduleName)) {
                if (count < required.length) {
                    const missing = required.slice(count).map(p => p.name).join(', ');
                    problems.push(`${owner}.${method.name}() is called with ${count} argument(s) in its example, `
                        + `but requires ${required.length}: if ${missing} can be left out, mark it optional `
                        + `(\`- Parameter name?:\` in Swift, \`[name]\` in JSDoc)`);
                }
            }
        }
    };
    for (const method of moduleData.methods || []) {
        check(moduleData.name, method, moduleData.name);
    }
    for (const type of Array.isArray(moduleData.types) ? moduleData.types : []) {
        for (const method of type.methods || []) {
            check(type.name, method, null);
        }
    }
    return [...new Set(problems)];
}

function main() {
    if (!fs.existsSync(JSON_DIR)) {
        console.error('❌ docs/json not found - run `npm run docs:extract` first');
        process.exit(1);
    }

    const problems = [];
    for (const file of fs.readdirSync(JSON_DIR).filter(f => f.endsWith('.json')).sort()) {
        const moduleData = JSON.parse(fs.readFileSync(path.join(JSON_DIR, file), 'utf8'));
        problems.push(...checkModule(moduleData));
    }

    for (const problem of problems) {
        console.error(`❌ ${problem}`);
    }
    if (problems.length > 0) {
        process.exit(1);
    }
    console.log('✓ Every example passes its method\'s required arguments');
}

if (require.main === module) {
    main();
}

module.exports = { countCallArgs, exampleCallArgCounts, checkModule };
