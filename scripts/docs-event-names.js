/**
 * Watcher event names, read straight from the Swift source.
 *
 * Watcher modules declare the event names they emit as a Swift enum conforming to `HSEventName`
 * (see "Hammerspoon 2/Engine/HSEventName.swift"). The docs pipeline turns each such enum into a
 * named string-literal union (e.g. `type HSPowerEvent = "screensDidSleep" | ...`), which the
 * `event` parameter of a module's on()/off()/once() docstrings refer to by name. Shared by
 * extract-docs.js, which records the unions, and check-event-names.js, which checks the
 * docstrings use them.
 */

const EVENT_METHODS = new Set(['on', 'off', 'once']);

/**
 * Parse every `enum Foo: String, HSEventName { ... }` in a Swift source, returning
 * [{ name, values: Set<string>, descriptions: Map<string, string>, lineNumber }] with values in
 * declaration order. Only `case` lines at the enum's own top level are read, so a `switch` inside
 * a computed property (e.g. HSWifiEvent.cwEventType) is ignored.
 *
 * Each case is declared on a line of its own, followed by a comment saying when it's emitted,
 * which becomes its description in the docs:
 *
 *     case screensDidLock // The screen was locked
 */
function parseSwiftEventEnums(source) {
    const enums = [];
    const header = /enum\s+(\w+)\s*:\s*String\s*,\s*HSEventName\s*\{/g;
    let match;
    while ((match = header.exec(source)) !== null) {
        let depth = 1;
        let i = header.lastIndex;
        let lineStart = i;
        const values = new Set();
        const descriptions = new Map();
        const readLine = (line) => {
            const { code, comment } = splitComment(line);
            const caseMatch = code.match(/^\s*case\s+(.+)$/);
            if (!caseMatch) return;
            const names = [];
            for (const part of caseMatch[1].split(',')) {
                const m = part.trim().match(/^(\w+)(?:\s*=\s*"((?:[^"\\]|\\.)*)")?/);
                if (m) names.push(m[2] !== undefined ? m[2] : m[1]);
            }
            for (const name of names) values.add(name);
            // `case foo // When foo happens` describes foo; a comment can't say which of several it's about
            if (names.length === 1 && comment) descriptions.set(names[0], comment);
        };
        // Braces inside comments and string literals don't open or close anything
        let inBlockComment = false;
        while (i < source.length && depth > 0) {
            const ch = source[i];
            if (inBlockComment) {
                if (ch === '*' && source[i + 1] === '/') {
                    inBlockComment = false;
                    i++;
                }
            } else if (ch === '/' && source[i + 1] === '/') {
                while (i + 1 < source.length && source[i + 1] !== '\n') i++;
            } else if (ch === '/' && source[i + 1] === '*') {
                inBlockComment = true;
                i++;
            } else if (ch === '"') {
                i++;
                while (i < source.length && source[i] !== '"' && source[i] !== '\n') {
                    if (source[i] === '\\') i++;
                    i++;
                }
            } else if (ch === '{') {
                depth++;
            } else if (ch === '}') {
                depth--;
            }
            if (source[i] === '\n') {
                if (depth === 1 && !inBlockComment) readLine(source.slice(lineStart, i));
                lineStart = i + 1;
            }
            i++;
        }
        const lineNumber = source.slice(0, match.index).split('\n').length;
        enums.push({ name: match[1], values, descriptions, lineNumber });
    }
    return enums;
}

/**
 * Split a line of Swift into its code and the text of its trailing comment (`//` or `/* ... *\/`,
 * with the comment markers and surrounding whitespace removed; '' if there's none). String
 * literals, which may contain either marker, are left in the code.
 */
function splitComment(line) {
    let code = '';
    for (let i = 0; i < line.length; i++) {
        const ch = line[i];
        if (ch === '"') {
            let j = i + 1;
            while (j < line.length && line[j] !== '"') j += line[j] === '\\' ? 2 : 1;
            code += line.slice(i, j + 1);
            i = j;
        } else if (ch === '/' && line[i + 1] === '/') {
            return { code, comment: line.slice(i).replace(/^\/+/, '').trim() };
        } else if (ch === '/' && line[i + 1] === '*') {
            const end = line.indexOf('*/', i + 2);
            if (end === -1) return { code, comment: line.slice(i + 2).trim() };
            i = end + 1;
        } else {
            code += ch;
        }
    }
    return { code, comment: '' };
}

/**
 * The TypeScript type of a set of event names: a union of string literals.
 */
function eventUnionType(values) {
    return [...values].map((v) => JSON.stringify(v)).join(' | ');
}

/**
 * Every on()/off()/once() method of a module's docs (the module's own, and its types') that takes
 * an `event` parameter, as [{ owner, method, param }]. `param` is undefined for a method whose
 * siblings take an event name but which doesn't document one itself.
 */
function eventMethodsOf(moduleData) {
    const found = [];
    const visit = (owner, methods) => {
        const eventMethods = (methods ?? []).filter((m) => EVENT_METHODS.has(m.name));
        const eventParam = (m) => (m.params ?? []).find((p) => p.name === 'event');
        if (!eventMethods.some(eventParam)) return;
        for (const method of eventMethods) {
            found.push({ owner, method, param: eventParam(method) });
        }
    };
    visit(moduleData.name, moduleData.methods);
    for (const type of moduleData.types ?? []) {
        visit(type.name.replace(/API$/, ''), type.methods);
    }
    return found;
}

module.exports = { parseSwiftEventEnums, eventUnionType, eventMethodsOf };
