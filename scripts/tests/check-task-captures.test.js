const test = require('node:test');
const assert = require('node:assert/strict');
const { findCaptures, silCommand, splitCommand } = require('../check-task-captures.js');

/** A closure as the compiler prints it, starting at the { in `source`. */
function closure(source, type, args, names = '') {
    return [
        `// closure #1 in Foo.bar(_:), loc "Foo.swift":1:${source.indexOf('{') + 1}, scope 7`,
        '// Isolation: global_actor. type: MainActor',
        `sil private [ossa] @$s3Foo : ${type} {`,
        ...(names ? [names] : []),
        `bb0${args ? `(${args})` : ''}:`,
        '  %3 = tuple ()',
        '',
    ].join('\n');
}

const find = (source, type, args, names) => findCaptures(closure(source, type, args, names), () => source);

const TASK = '$@convention(thin) @Sendable @async @substituted <τ_0_0> (@guaranteed Optional<any Actor>, @guaranteed JSValue) -> @out τ_0_0 for <()>';
const SYNC = '$@convention(thin) @Sendable (@guaranteed JSValue) -> ()';

test('finds a JSValue captured by a Task, and names it', () => {
    const found = find('Task { print(v) }', TASK, '%0 : $*(), %1 : @guaranteed $Optional<any Actor>, %2 : @closureCapture @guaranteed $JSValue', '// %2 "v"    // users: %20, %3');
    assert.deepEqual(found, { deferred: 1, captures: [{ file: 'Foo.swift', line: 1, name: 'v' }] });
});

test('finds JSValues inside optionals, collections and boxes', () => {
    for (const type of ['$Optional<JSValue>', '$Array<JSValue>', '${ var JSValue }']) {
        assert.equal(find('Task { print(v) }', TASK, `%0 : @closureCapture @guaranteed ${type}`).captures.length, 1, type);
    }
});

test('finds captures of an async closure passed to anything', () => {
    assert.equal(find('perform("read") { print(v) }', TASK, '%0 : @closureCapture @guaranteed $JSValue').captures.length, 1);
});

test('finds captures of closures dispatched to a queue', () => {
    for (const source of ['DispatchQueue.main.async { print(v) }', 'queue.asyncAfter(deadline: .now() + 1) { print(v) }']) {
        assert.equal(find(source, SYNC, '%0 : @closureCapture @guaranteed $JSValue').captures.length, 1, source);
    }
});

test('allows captures by closures that run straight away', () => {
    assert.deepEqual(find('list.forEach { print(v) }', SYNC, '%0 : @closureCapture @guaranteed $JSValue'), { deferred: 0, captures: [] });
});

test('a closure that only takes an async closure is not async', () => {
    const type = '$@convention(thin) (@guaranteed @async @callee_guaranteed () -> (), @guaranteed JSValue) -> ()';
    assert.equal(find('list.forEach { print(v) }', type, '%0 : @closureCapture @guaranteed $JSValue').deferred, 0);
});

test('allows weak captures, other types and no captures', () => {
    for (const args of ['%0 : @closureCapture @guaranteed ${ var @sil_weak Optional<JSValue> }', '%0 : @closureCapture @guaranteed $JSPromiseHolder', '']) {
        assert.deepEqual(find('Task { print(v) }', TASK, args), { deferred: 1, captures: [] }, args);
    }
});

test('splitCommand undoes the escaping in an xcodebuild log', () => {
    assert.deepEqual(splitCommand('swiftc -a\\=b @/Hammerspoon\\ 2/list'), ['swiftc', '-a=b', '@/Hammerspoon 2/list']);
});

test('silCommand keeps the options that affect compiling, from the last build of the app', () => {
    const log = [
        '    builtin-SwiftDriver -- /old/swiftc -module-name Hammerspoon_2 @old',
        '    builtin-SwiftDriver -- /bin/swiftc -module-name Hammerspoon_2 -Onone @list -DDEBUG -swift-version 6 -Xcc -ivfsstatcache -Xcc /cache -Xcc -Ifoo -output-file-map map.json -c',
        '    builtin-SwiftDriver -- /bin/swiftc -module-name Hammerspoon_2Tests @tests',
    ].join('\n');
    const command = silCommand(log, 'out.sil', 'cache');
    assert.deepEqual(command.slice(0, 9), ['/bin/swiftc', '-module-name', 'Hammerspoon_2', '@list', '-DDEBUG', '-swift-version', '6', '-Xcc', '-Ifoo']);
    assert.equal(silCommand('** BUILD SUCCEEDED **', 'out.sil', 'cache'), null);
});

test('silCommand keeps the default isolation, as one word or two', () => {
    const isolation = option => silCommand(`builtin-SwiftDriver -- swiftc -module-name Hammerspoon_2 ${option} -c`, 'out.sil', 'cache').slice(3, 5);
    assert.equal(isolation('-default-isolation\\=MainActor')[0], '-default-isolation=MainActor');
    assert.deepEqual(isolation('-default-isolation MainActor'), ['-default-isolation', 'MainActor']);
});
