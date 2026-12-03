/**
 * Tests for scripts/generate-typescript.js.
 *
 * Run with: npm run test:scripts
 */

const test = require('node:test');
const assert = require('node:assert/strict');

const { generateModuleDefinitions, moduleFitsNamespace } = require('../generate-typescript');

const property = (name, signature = `@objc var ${name}: String { get }`) => ({ name, signature, description: `The ${name}` });

test('a module whose members can all be declared in a namespace is a namespace', () => {
    const moduleData = {
        name: 'hs.foo',
        description: 'Foo things',
        methods: [{ name: 'bar', source: 'swift', params: [], returns: { type: 'Bool' } }],
        properties: [property('version'), property('level', '@objc var level: Int { get set }')],
    };
    assert.ok(moduleFitsNamespace(moduleData));
    const output = generateModuleDefinitions(moduleData);
    assert.match(output, /^declare namespace hs\.foo \{$/m);
    assert.match(output, /^ {4}function bar\(\): boolean;$/m);
    assert.match(output, /^ {4}const version: string;$/m);
    assert.match(output, /^ {4}let level: number;$/m);
});

test('a module with a member strict mode won\'t let a namespace declare is an interface', () => {
    // `declare namespace hs.foo { const arguments: string[] }` is TS1100 in TypeScript 7
    const moduleData = {
        name: 'hs.foo',
        description: 'Foo things',
        methods: [{ name: 'new', source: 'swift', params: [{ name: 'x', type: 'Int' }], returns: { type: 'Bool' } }],
        properties: [property('arguments', '@objc var arguments: [String] { get }'), property('level', '@objc var level: Int { get set }')],
    };
    assert.ok(!moduleFitsNamespace(moduleData));
    const output = generateModuleDefinitions(moduleData);
    assert.doesNotMatch(output, /declare namespace hs\.foo\b/);
    assert.match(output, /^interface HSFooModule \{$/m);
    // Quoted, as a bare `new(...)` in an interface is a construct signature
    assert.match(output, /^ {4}"new"\(x: number\): boolean;$/m);
    assert.match(output, /^ {4}readonly arguments: string\[\];$/m);
    assert.match(output, /^ {4}level: number;$/m);
    assert.match(output, /^declare namespace hs \{\n {4}\/\*\*\n {5}\* Foo things\n {5}\*\/\n {4}const foo: HSFooModule;\n\}$/m);
});

test('a module\'s event types are declared as named unions its on/off/once refer to', () => {
    const moduleData = {
        name: 'hs.foo',
        description: 'Foo things',
        methods: [{ name: 'on', source: 'js', params: [{ name: 'event', tsType: 'HSFooEvent' }, { name: 'listener', tsType: '() => void' }], returns: { type: 'void' } }],
        properties: [],
        eventTypes: [{
            name: 'HSFooEvent',
            description: 'An event name for `hs.foo.on()`',
            tsType: '"added" | "removed"',
            events: [{ name: 'added', description: 'A foo was added' }, { name: 'removed', description: '' }],
        }],
    };
    const output = generateModuleDefinitions(moduleData);
    assert.match(output, /^type HSFooEvent = "added" \| "removed";$/m);
    // Each event is listed in the type's doc comment, with its description if it has one
    assert.match(output, /\/\*\*\n \* An event name for `hs\.foo\.on\(\)`\n \*\n \* - `"added"`: A foo was added\n \* - `"removed"`\n \*\/\ntype HSFooEvent/);
    assert.match(output, /function on\(event: HSFooEvent, listener: \(\) => void\): void;/);
});
