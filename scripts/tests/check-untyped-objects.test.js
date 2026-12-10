/**
 * Tests for scripts/check-untyped-objects.js.
 *
 * Run with: npm run test:scripts
 */

const test = require('node:test');
const assert = require('node:assert/strict');

const { findUntypedObjects } = require('../check-untyped-objects');

test('findUntypedObjects names the member each untyped object belongs to', () => {
    const dts = [
        'declare namespace hs.foo {',
        '    /**',
        '     * Mentions Record<string, any> in a comment, which does not count',
        '     */',
        '    function bar(options: Record<string, any>): void;',
        '    function baz(): {',
        '        /** Nested */',
        '        extra: Record<string, any>;',
        '    };',
        '}',
        'declare class HSFoo {',
        '    readonly info: Record<string, any> | null;',
        '    constructor(path: string, options?: Record<string, any>);',
        '}',
        'interface HSFooThing {',
        '    payload?: Record<string, any>;',
        '}',
        'type HSFooOptions<Name> = Name extends string',
        '    ? { name: Name }',
        '    : Record<string, any>;',
        'type HSFooBag = Record<string, any>;'
    ].join('\n');
    assert.deepEqual(findUntypedObjects(dts), [
        { line: 5, owner: 'hs.foo.bar' },
        { line: 8, owner: 'hs.foo.baz' },
        { line: 12, owner: 'HSFoo.info' },
        { line: 13, owner: 'HSFoo.constructor' },
        { line: 16, owner: 'HSFooThing.payload' },
        { line: 20, owner: 'HSFooOptions' },
        { line: 21, owner: 'HSFooBag' }
    ]);
});
