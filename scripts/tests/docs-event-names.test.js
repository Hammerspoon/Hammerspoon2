/**
 * Tests for scripts/docs-event-names.js.
 *
 * Run with: npm run test:scripts
 */

const test = require('node:test');
const assert = require('node:assert/strict');

const { parseSwiftEventEnums, eventUnionType, eventMethodsOf } = require('../docs-event-names');

test('HSEventName enums are parsed with their raw values, in order, and their line', () => {
    const source = [
        'import Foundation',
        '',
        'nonisolated enum HSFooEvent: String, HSEventName {',
        '    case added, removed',
        '    case devicePlus = "dev+"',
        '',
        '    var other: Int {',
        '        switch self {',
        '        case .added: return 1',
        '        default: return 0',
        '        }',
        '    }',
        '}',
        '',
        'enum NotAnEvent: String { case nope }',
    ].join('\n');
    const enums = parseSwiftEventEnums(source);
    assert.equal(enums.length, 1);
    assert.equal(enums[0].name, 'HSFooEvent');
    assert.deepEqual([...enums[0].values], ['added', 'removed', 'dev+']);
    assert.equal(enums[0].lineNumber, 3);
    assert.equal(eventUnionType(enums[0].values), '"added" | "removed" | "dev+"');
});

test('event methods are found on the module and its types, flagging ones missing an event param', () => {
    const moduleData = {
        name: 'hs.foo',
        methods: [
            { name: 'on', params: [{ name: 'event', tsType: 'HSFooEvent' }] },
            { name: 'off', params: [{ name: 'listener' }] },
            { name: 'other', params: [{ name: 'event' }] },
        ],
        types: [
            { name: 'HSBarAPI', methods: [{ name: 'once', params: [{ name: 'event', tsType: 'HSBarEvent' }] }] },
            { name: 'HSBazAPI', methods: [{ name: 'on', params: [{ name: 'listener' }] }] },
        ],
    };
    const found = eventMethodsOf(moduleData).map(({ owner, method, param }) => [owner, method.name, param?.tsType]);
    assert.deepEqual(found, [
        ['hs.foo', 'on', 'HSFooEvent'],
        ['hs.foo', 'off', undefined],
        ['HSBar', 'once', 'HSBarEvent'],
    ]);
});

test('braces and commas in comments and strings don\'t change an enum\'s cases', () => {
    const source = [
        'nonisolated enum HSFooEvent: String, HSEventName {',
        '    case added // fires on {',
        '    case removed /* } */, changed // not, these',
        '    /* a block comment',
        '       case notACase }',
        '    */',
        '    case braced = "{"',
        '    case quoted = "a } b"',
        '    case last',
        '}',
        'enum Other: String, HSEventName { case x }',
    ].join('\n');
    const enums = parseSwiftEventEnums(source);
    assert.deepEqual(enums.map((e) => e.name), ['HSFooEvent', 'Other']);
    assert.deepEqual([...enums[0].values], ['added', 'removed', 'changed', '{', 'a } b', 'last']);
    // A comment after a lone case describes it; one after several cases can't say which it's about
    assert.deepEqual([...enums[0].descriptions], [['added', 'fires on {']]);
});

test('a comment after a case describes it', () => {
    const source = [
        'enum HSFooEvent: String, HSEventName {',
        '    case added // A device was added',
        '    case removed = "dev-" /// A device was removed',
        '    case quiet',
        '    case slashes = "a//b" // Named with // in it',
        '}',
    ].join('\n');
    const [e] = parseSwiftEventEnums(source);
    assert.deepEqual([...e.values], ['added', 'dev-', 'quiet', 'a//b']);
    assert.deepEqual(Object.fromEntries(e.descriptions), {
        'added': 'A device was added',
        'dev-': 'A device was removed',
        'a//b': 'Named with // in it',
    });
});
