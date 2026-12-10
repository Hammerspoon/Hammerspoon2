#!/usr/bin/env node
//
//  check-untyped-objects.js
//  Hammerspoon 2
//
//  Fails if the generated TypeScript definitions use `Record<string, any>` anywhere but the
//  members listed below, whose objects really can hold anything. Everywhere else, document the
//  object's fields (nested bullets under `- Parameter`/`- Returns`, a `{type}` hint, or a shared
//  `- Typedef`) so that TypeScript users get them. Run after `npm run docs:typescript`.
//

const fs = require('fs');
const path = require('path');

const DTS_PATH = path.join(__dirname, '..', 'docs', 'hammerspoon.d.ts');
const UNTYPED = 'Record<string, any>';

// Members (namespace, class or interface, then member) allowed an untyped object, and why
const ALLOWED = {
    'hs.distributednotifications.post': 'userInfo is whatever the posting app chooses to send',
    'hs.distributednotifications.on': 'userInfo is whatever the posting app chooses to send',
    'hs.distributednotifications.off': 'userInfo is whatever the posting app chooses to send',
    'hs.distributednotifications.once': 'userInfo is whatever the posting app chooses to send',
    'hs.network.configurationStore': 'the raw contents of the SystemConfiguration dynamic store',
    'hs.plist.toFile': 'any property list',
    'hs.plist.toString': 'any property list',
    'hs.serial.availablePortDetails': 'raw IOKit registry properties, which vary by device',
    'HSSpoonConfig': 'a Spoon without type declarations can have any settings',
    'HSSpoonHotkeys': 'a Spoon without type declarations can have any hotkey actions',
    'HSNotificationResponse.userInfo': 'your own payload, passed back unchanged',
    'HSNotificationOptions.userInfo': 'your own payload, passed back unchanged',
};

/**
 * Find each use of an untyped object in a .d.ts file's text, and the member it belongs to.
 * Returns [{ line, owner }], where owner is e.g. `hs.fs.attributes` or `HSWindow.toJSON`.
 */
function findUntypedObjects(text) {
    const found = [];
    let container = null;
    let member = null;
    text.split('\n').forEach((line, index) => {
        const declaration = line.match(/^(?:declare\s+(?:namespace|class)|interface|type)\s+([\w.$]+)/);
        if (declaration) {
            container = declaration[1];
            member = null;
            return;
        }
        // Members are indented one level; deeper lines continue the member above them
        const memberMatch = line.match(/^ {4}(?:(?:readonly|static|function|let|const)\s+)*(?:constructor|([\w$]+))\??\s*[(:<]/);
        if (memberMatch) {
            member = memberMatch[1] || 'constructor';
        }
        if (line.includes(UNTYPED) && !line.trim().startsWith('*') && !line.trim().startsWith('/**')) {
            found.push({ line: index + 1, owner: member ? `${container}.${member}` : container });
        }
    });
    return found;
}

function main() {
    if (!fs.existsSync(DTS_PATH)) {
        console.error(`❌ ${DTS_PATH} not found; run npm run docs:typescript first`);
        process.exit(1);
    }

    const found = findUntypedObjects(fs.readFileSync(DTS_PATH, 'utf8'));
    const unexpected = found.filter(f => !ALLOWED[f.owner]);
    const used = new Set(found.map(f => f.owner));
    const stale = Object.keys(ALLOWED).filter(owner => !used.has(owner));

    for (const f of unexpected) {
        console.error(`❌ ${f.owner} (hammerspoon.d.ts:${f.line}) uses ${UNTYPED}: document the object's fields so TypeScript users get them`);
    }
    for (const owner of stale) {
        console.error(`❌ ${owner} is allowed ${UNTYPED} in scripts/check-untyped-objects.js, but no longer uses it: remove it from ALLOWED`);
    }
    if (unexpected.length > 0 || stale.length > 0) {
        process.exit(1);
    }
    console.log(`✓ No undocumented objects (${found.length} allowed uses of ${UNTYPED})`);
}

if (require.main === module) {
    main();
}

module.exports = { findUntypedObjects, ALLOWED };
