#!/usr/bin/env node

/**
 * Event Name Consistency Check
 *
 * Watcher modules declare the event names they emit as a Swift enum conforming to
 * `HSEventName` (see "Hammerspoon 2/Engine/HSEventName.swift"). At runtime that enum is the
 * list on()/once() validate against; in the docs, the pipeline turns each enum into a named union
 * of its names (see scripts/docs-event-names.js), which on()/off()/once() docstrings refer to by
 * name (e.g. `- event: {HSPowerEvent}`). This checks the docs use them:
 *
 *  1. Every on/off/once `event` parameter in a module with HSEventName enums is typed as one of
 *     them, and none of an object's on/off/once has lost its type while its siblings kept theirs.
 *  2. Every HSEventName enum is used by at least one on/off/once.
 *  4. Every case of an HSEventName enum is on a line of its own, followed by a comment saying
 *     when it's emitted (`case screensDidLock // The screen was locked`), which the docs show.
 *  3. Every LazyWatcherEmitter/KeyedLazyWatcherEmitter in a module's JS is given a module's
 *     `_eventNames` as its known-events list, unless it's explicitly exempted below.
 *
 * Reads the extracted docs JSON, so run `npm run docs:extract` first (test-docs.sh does).
 */

const fs = require('fs');
const path = require('path');
const { parseSwiftEventEnums, eventMethodsOf } = require('./docs-event-names');

const REPO_ROOT = path.join(__dirname, '..');
const JSON_DIR = path.join(REPO_ROOT, 'docs', 'json');
const MODULES_DIR = path.join(REPO_ROOT, 'Hammerspoon 2', 'Modules');

// Emitters that legitimately accept any event name, keyed by their label (first constructor arg).
const UNVALIDATED_EMITTERS = new Set([
    'hs.userdefaults',   // event names are arbitrary user-chosen preference keys
    'hs.distributednotifications', // event names are arbitrary notification names
    'hs.camera device',  // per-camera on/off/once take no event name; Swift passes a fixed one
]);

/**
 * The type each on/off/once `event` parameter documents, as { refs, missing }: refs are
 * [{ where, typeName }] for those that give one, missing are where none is given.
 *
 * An object (the module, or one of its types) whose on/off/once take an event name must document
 * the type on EVERY one of them: otherwise a single method losing it would be skipped here while
 * its siblings still satisfied rule 2, and its generated declaration would silently degrade to a
 * plain string. Objects whose on/off/once take no event name at all (e.g. HSCamera, which has a
 * single implicit event) are left alone.
 */
function collectDocumentedEventTypes(moduleJSON) {
    const refs = [];
    const missing = [];
    for (const { owner, method, param } of eventMethodsOf(moduleJSON)) {
        const where = owner + '.' + method.name + '()';
        const typeName = param && typeof param.tsType === 'string' ? param.tsType.trim() : '';
        if (typeName) {
            refs.push({ where, typeName });
        } else {
            missing.push(where);
        }
    }
    return { refs, missing };
}

/**
 * Find every `new LazyWatcherEmitter(...)`/`new KeyedLazyWatcherEmitter(...)` in a JS source and
 * return { label, args } for each, where `args` is the source text of each top-level argument
 * (split by bracket matching, skipping string contents).
 */
function findEmitterConstructions(source) {
    const results = [];
    const pattern = /new\s+(?:Keyed)?LazyWatcherEmitter\s*\(/g;
    let match;
    while ((match = pattern.exec(source)) !== null) {
        let depth = 1;
        let i = pattern.lastIndex;
        let argStart = i;
        const args = [];
        let quote = null;
        while (i < source.length && depth > 0) {
            const ch = source[i];
            if (quote) {
                if (ch === '\\') i++;
                else if (ch === quote) quote = null;
            } else if (ch === '"' || ch === "'" || ch === '`') {
                quote = ch;
            } else if ('([{'.includes(ch)) {
                depth++;
            } else if (')]}'.includes(ch)) {
                depth--;
                if (depth === 0) args.push(source.slice(argStart, i).trim());
            } else if (ch === ',' && depth === 1) {
                args.push(source.slice(argStart, i).trim());
                argStart = i + 1;
            }
            i++;
        }
        const labelMatch = source.slice(pattern.lastIndex).match(/^\s*(["'])(.*?)\1/);
        results.push({ label: labelMatch ? labelMatch[2] : '<unknown>', args: args.filter((a) => a.length > 0) });
    }
    return results;
}

// The known-events argument must be derived from a Swift-backed `_eventNames` list (e.g.
// `hs.usb._eventNames`, `device._eventNames`, or a `.filter(...)` of one) - merely passing a 4th
// argument isn't enough, since `undefined`/`null` there silently disables validation again.
const KNOWN_EVENTS_ARG = /^[\w$.]+\._eventNames\b/;

function main() {
    if (!fs.existsSync(JSON_DIR)) {
        console.error('❌ docs/json not found - run `npm run docs:extract` first');
        process.exit(1);
    }

    const errors = [];
    let checkedModules = 0;

    for (const moduleDirName of fs.readdirSync(MODULES_DIR).sort()) {
        const moduleDir = path.join(MODULES_DIR, moduleDirName);
        if (!fs.statSync(moduleDir).isDirectory()) continue;
        const files = fs.readdirSync(moduleDir);

        // Rule 3: every watcher emitter must be given a known-events list.
        for (const file of files.filter((f) => f.endsWith('.js'))) {
            const source = fs.readFileSync(path.join(moduleDir, file), 'utf8');
            for (const { label, args } of findEmitterConstructions(source)) {
                if (UNVALIDATED_EMITTERS.has(label)) continue;
                if (args.length < 4 || !KNOWN_EVENTS_ARG.test(args[3])) {
                    const got = args.length < 4 ? 'no 4th argument' : `4th argument is \`${args[3]}\``;
                    errors.push(`${moduleDirName}/${file}: emitter '${label}' is not given a known-events list - ${got} ` +
                                `(pass the module's _eventNames as the 4th argument, or exempt it in scripts/check-event-names.js)`);
                }
            }
        }

        const enums = files
            .filter((f) => f.endsWith('.swift'))
            .flatMap((f) => parseSwiftEventEnums(fs.readFileSync(path.join(moduleDir, f), 'utf8')));
        if (enums.length === 0) continue;

        const jsonFile = path.join(JSON_DIR, moduleDirName + '.json');
        if (!fs.existsSync(jsonFile)) {
            errors.push(`${moduleDirName}: has HSEventName enums but no extracted docs at docs/json/${moduleDirName}.json`);
            continue;
        }
        checkedModules++;
        const { refs, missing } = collectDocumentedEventTypes(JSON.parse(fs.readFileSync(jsonFile, 'utf8')));
        for (const where of missing) {
            errors.push(`${where}: takes an event name but documents no event type ` +
                        `(its siblings do - type the event parameter as its HSEventName enum, e.g. {${enums[0].name}})`);
        }
        const enumNames = new Set(enums.map((e) => e.name));
        const used = new Set();

        // Rule 1: each documented event parameter is typed as one of the module's enums, by name.
        for (const { where, typeName } of refs) {
            if (enumNames.has(typeName)) {
                used.add(typeName);
                continue;
            }
            errors.push(`${where}: event parameter is documented as {${typeName}} - type it as one of this module's ` +
                        `HSEventName enums (${[...enumNames].join(', ')}) instead of listing event names`);
        }

        // Rule 4: each event is described.
        for (const e of enums) {
            const undescribed = [...e.values].filter((v) => !e.descriptions.get(v));
            if (undescribed.length) {
                errors.push(`${moduleDirName}: ${e.name} doesn't describe ${undescribed.map((v) => `"${v}"`).join(', ')} - ` +
                            `declare each case on its own line, followed by a comment saying when it's emitted ` +
                            `(e.g. \`case foo // When foo happens\`)`);
            }
        }

        // Rule 2: each enum is used by some on/off/once.
        for (const e of enums) {
            if (!used.has(e.name)) {
                errors.push(`${moduleDirName}: no on/off/once docstring takes an event of type {${e.name}}`);
            }
        }
    }

    if (errors.length > 0) {
        for (const error of errors) {
            console.error('❌ ' + error);
        }
        process.exit(1);
    }
    console.log(`✓ Event names consistent between Swift and docs (${checkedModules} modules checked)`);
}

main();
