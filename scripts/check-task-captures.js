#!/usr/bin/env node

/**
 * Task Capture Check
 *
 * Usage: node scripts/check-task-captures.js <xcodebuild log>
 *
 * Fails if a closure that runs later captures a JSValue: any async closure (which a Task ends up
 * running, even if it's passed to a helper first), and any closure passed to a Task, a dispatch
 * queue's async(), or an operation queue. A JSValue keeps its whole JSContext alive, so one captured
 * by a long-running Task leaks the old context when the user reloads their config.
 *
 * The compiler can't forbid it. JSValue isn't Sendable, but everything here is on the main actor, and
 * Swift allows a main actor closure to capture non-Sendable values from the main actor. So this
 * compiles the app again to SIL, the compiler's intermediate language, which lists what each closure
 * captures with its real type, whatever the source calls it. It takes the compiler command from the
 * log of an xcodebuild that compiled the app (in any configuration), whose DerivedData still exists.
 *
 * It doesn't see a JSValue held indirectly, by a captured object or by another closure. JSPromiseHolder
 * is the usual example, and has to be held until its Promise settles.
 */

const { spawnSync } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

const MODULE = 'Hammerspoon_2';

/** Compiler options needed to compile the app the same way: those that take a value, and flags. */
const OPTIONS_WITH_VALUE = new Set([
    '-module-name', '-import-objc-header', '-Xcc', '-I', '-F', '-sdk', '-target', '-swift-version',
    '-enable-upcoming-feature', '-enable-experimental-feature', '-default-isolation',
]);
const FLAGS = /^(@|-D|-default-isolation=|-strict-)/;

/** What comes before the { of a closure that's run later. */
const DEFERRED_CALL = /(\bTask(\.\w+)?|\baddTask\w*|\.async(After)?|\bDispatchWorkItem|\.addOperation)\s*(\((?:[^(){}]|\([^(){}]*\))*\)?)?\s*$/;

/** Split a command line from an xcodebuild log, which escapes special characters with backslashes. */
function splitCommand(line) {
    return (line.match(/(?:\\.|[^\s\\])+/g) || []).map(word => word.replace(/\\(.)/g, '$1'));
}

/** The arguments (the compiler first) to emit SIL to `output`, or null if the log didn't compile the app. */
function silCommand(log, output, moduleCache) {
    const marker = 'builtin-SwiftDriver -- ';
    const line = log.split('\n').filter(l => l.includes(marker) && l.includes(`-module-name ${MODULE} `)).pop();
    if (!line) return null;

    const [compiler, ...args] = splitCommand(line.slice(line.indexOf(marker) + marker.length));
    const kept = [];
    for (let i = 0; i < args.length; i++) {
        if (OPTIONS_WITH_VALUE.has(args[i])) {
            const option = args[i++];
            // The stat cache belongs to the original build, and comes as two -Xcc options
            if (args[i] === '-ivfsstatcache') i += 2;
            else kept.push(option, args[i]);
        } else if (FLAGS.test(args[i])) {
            kept.push(args[i]);
        }
    }
    return [compiler, ...kept, '-wmo', '-suppress-warnings', '-module-cache-path', moduleCache,
        '-emit-silgen', '-Xllvm', '-sil-print-debuginfo', '-o', output];
}

/** Whether a SIL function's type is async itself, rather than taking or returning something async. */
function isAsync(declaration) {
    const type = declaration.slice(declaration.indexOf(' : $') + 4).replace(/@convention\([^)]*\)/g, '');
    return /@async\b/.test(type.split('(')[0]);
}

/**
 * Find JSValues captured by closures that run later.
 * @param {string} sil - SIL printed with -sil-print-debuginfo
 * @param {(file: string) => string|null} readSource - Reads a source file named in the SIL
 * @returns {{ deferred: number, captures: {file: string, line: number, name: string}[] }} How many
 *     such closures there are, and the captures found
 */
function findCaptures(sil, readSource) {
    const sources = new Map();
    const linesOf = file => {
        if (!sources.has(file)) sources.set(file, (readSource(file) ?? '').split('\n'));
        return sources.get(file);
    };

    let deferred = 0;
    const captures = [];
    const closure = /^\/\/ closure #[^\n]*, loc "([^"\n]+)":(\d+):(\d+), scope \d+\n((?:\/\/[^\n]*\n)*)(sil [^\n]*)\n((?:\/\/[^\n]*\n)*)bb0(?:\(([^\n]*)\))?:/gm;
    for (const [, file, lineText, columnText, , declaration, comments, args = ''] of sil.matchAll(closure)) {
        const line = Number(lineText);
        const source = linesOf(file);
        const before = [...source.slice(Math.max(0, line - 6), line - 1), (source[line - 1] || '').slice(0, Number(columnText) - 1)];
        if (!isAsync(declaration) && !DEFERRED_CALL.test(before.join('\n'))) continue;
        deferred++;

        for (const arg of args.split(/, (?=%\d+ :)/)) {
            if (!arg.includes('@closureCapture') || arg.includes('@sil_weak') || !/\bJSValue\b/.test(arg)) continue;
            const id = arg.match(/^%\d+/)[0];
            const named = comments.match(new RegExp(`^// ${id} "([^"]*)"`, 'm'));
            captures.push({ file, line, name: named ? named[1] : 'a value' });
        }
    }
    return { deferred, captures };
}

function fail(message) {
    console.error(`❌ ${message}`);
    process.exit(1);
}

function main() {
    const logPath = process.argv[2];
    if (!logPath) fail('Usage: node scripts/check-task-captures.js <xcodebuild log>');

    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'hs2-captures-'));
    try {
        const output = path.join(dir, 'app.sil');
        const command = silCommand(fs.readFileSync(logPath, 'utf8'), output, path.join(dir, 'modules'));
        if (!command) fail(`${logPath} doesn't show the app being compiled. An incremental build with nothing to do skips it: change a Swift file, or clean, and build again.`);

        const result = spawnSync(command[0], command.slice(1), { encoding: 'utf8', maxBuffer: 1 << 28 });
        if (result.status !== 0) fail(`Couldn't compile the app to SIL:\n${result.error || result.stderr.slice(0, 5000)}`);

        const { deferred, captures } = findCaptures(fs.readFileSync(output, 'utf8'), file => {
            try {
                return fs.readFileSync(file, 'utf8');
            } catch {
                return null;   // generated by a macro
            }
        });
        // The app has well over 100. Finding none means the compiler's output has changed.
        if (deferred === 0) fail('Found no closures that run later, so this check no longer understands the compiler\'s output.');

        for (const { file, line, name } of captures) {
            console.error(`❌ ${path.relative(process.cwd(), file)}:${line}: this closure runs later, and captures ${name}, which is or holds a JSValue. That keeps the old JSContext alive after a reload. Convert it to a Swift type before the closure, or hold a function in a JSCallback.`);
        }
        if (captures.length) process.exitCode = 1;
        else console.log(`✓ None of the ${deferred} closures that run later capture a JSValue`);
    } finally {
        fs.rmSync(dir, { recursive: true, force: true });
    }
}

if (require.main === module) {
    main();
}

module.exports = { findCaptures, silCommand, splitCommand };
