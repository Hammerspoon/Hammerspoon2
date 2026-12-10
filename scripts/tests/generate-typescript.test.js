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

test('hs.spoons declares the Spoon types, and load() and use() return the Spoon they name', () => {
    const moduleData = {
        name: 'hs.spoons',
        description: 'Spoons',
        methods: [
            {
                name: 'load', source: 'swift',
                params: [{ name: 'name', type: 'String' }, { name: 'options', type: '[String: Any]?', optional: true, tsType: '{path?: string} | null' }],
                returns: { type: 'Object', description: 'The Spoon' },
            },
            {
                name: 'use', source: 'javascript',
                params: [
                    { name: 'name', type: 'any', tsType: 'string' },
                    {
                        name: 'options', type: 'any', optional: true,
                        tsType: '{config?: Record<string, any>, fn?: (spoon: Object) => void, start?: boolean}',
                        fields: [
                            { name: 'config', description: 'Settings', optional: true, tsType: 'Record<string, any>' },
                            { name: 'fn', description: 'Called with the Spoon', optional: true, tsType: '(spoon: Object) => void' },
                            { name: 'start', description: 'Starts it', optional: true, tsType: 'boolean' },
                        ],
                    },
                ],
                returns: { type: 'Promise<Object | null>', description: 'The Spoon' },
            },
        ],
        properties: [],
    };
    const output = generateModuleDefinitions(moduleData);
    assert.match(output, /^interface HSSpoons \{\}$/m);
    assert.match(output, /^type HSSpoonOf<Exports> = /m);
    assert.ok(output.indexOf('interface HSSpoon {') < output.indexOf('declare namespace hs.spoons {'));
    assert.match(output, /^ {4}function load<Name extends string>\(name: Name, options\?: \{path\?: string\} \| null\): HSSpoonNamed<Name>;$/m);
    assert.match(output, /^ {4}function use<Name extends string>\(name: Name, options\?: \{$/m);
    assert.match(output, /^ {8}config\?: HSSpoonConfig<Name>;$/m);
    assert.match(output, /^ {8}fn\?: \(spoon: HSSpoonNamed<Name>\) => void;$/m);
    assert.match(output, /^ {8}start\?: boolean;$/m);
    assert.match(output, /^ {4}\}\): Promise<HSSpoonNamed<Name> \| null>;$/m);
    // A `*\/` in the declarations' doc comments would end them early
    assert.doesNotMatch(output.slice(0, output.indexOf('declare namespace')), /Spoons\/\*\/init/);
});

test('other modules get no Spoon types or type parameters', () => {
    const output = generateModuleDefinitions({
        name: 'hs.foo', description: 'Foo', properties: [],
        methods: [{ name: 'load', source: 'swift', params: [{ name: 'name', type: 'String' }], returns: { type: 'Object' } }],
    });
    assert.doesNotMatch(output, /HSSpoon/);
    assert.match(output, /^ {4}function load\(name: string\): Object;$/m);
});
