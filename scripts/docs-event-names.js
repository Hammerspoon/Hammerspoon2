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
 * [{ name, values: Set<string>, lineNumber }] with values in declaration order. Only `case` lines
 * at the enum's own top level are read, so a `switch` inside a computed property
 * (e.g. HSWifiEvent.cwEventType) is ignored.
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
        const readLine = (line) => {
            const caseMatch = line.match(/^\s*case\s+(.+)$/);
            if (!caseMatch) return;
            for (const part of caseMatch[1].split(',')) {
                const m = part.trim().match(/^(\w+)(?:\s*=\s*"((?:[^"\\]|\\.)*)")?/);
                if (m) values.add(m[2] !== undefined ? m[2] : m[1]);
            }
        };
        while (i < source.length && depth > 0) {
            const ch = source[i];
            if (ch === '{') depth++;
            else if (ch === '}') depth--;
            else if (ch === '\n') {
                if (depth === 1) readLine(source.slice(lineStart, i));
                lineStart = i + 1;
            }
            i++;
        }
        const lineNumber = source.slice(0, match.index).split('\n').length;
        enums.push({ name: match[1], values, lineNumber });
    }
    return enums;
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
