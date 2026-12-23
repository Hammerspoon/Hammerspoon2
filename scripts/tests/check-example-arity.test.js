/**
 * Tests for scripts/check-example-arity.js.
 *
 * Run with: npm run test:scripts
 */

const test = require('node:test');
const assert = require('node:assert/strict');

const { countCallArgs, exampleCallArgCounts, checkModule } = require('../check-example-arity');

test('countCallArgs ignores commas inside strings, arrays, objects and nested calls', () => {
    const code = 'f("a, b", [1, 2], {x: 1, y: 2}, g(3, 4), (a, b) => a + b)';
    assert.equal(countCallArgs(code, code.indexOf('(')), 5);
    assert.equal(countCallArgs('f()', 1), 0);
    assert.equal(countCallArgs('f(  )', 1), 0);
    assert.equal(countCallArgs('f(\'it\\\'s, here\')', 1), 1);
    assert.equal(countCallArgs('f(1, 2', 1), null);
});

test('exampleCallArgCounts finds module calls by their full name', () => {
    const code = 'const v = hs.fs.volumes()\nhs.fs.volumes(true)\nnoths.fs.volumes(1, 2)';
    assert.deepEqual(exampleCallArgCounts(code, 'volumes', 'hs.fs'), [0, 1]);
});

test('exampleCallArgCounts matches punctuation in method and module names literally', () => {
    // `$` is the one regex metacharacter a JS identifier can contain.
    assert.deepEqual(exampleCallArgCounts('store.$get(1)', '$get'), [1]);
    assert.deepEqual(exampleCallArgCounts('hs.fs.$get(1)\nhs.fs.get(2)', '$get', 'hs.fs'), [1]);
    // The dots in a module name only match dots.
    assert.deepEqual(exampleCallArgCounts('hsxfs.volumes(1)\nhs.fs.volumes(2, 3)', 'volumes', 'hs.fs'), [2]);
    // Any other metacharacter is matched as itself, in either name.
    assert.deepEqual(exampleCallArgCounts('x.aab(1)\nx.a+b(2, 3)', 'a+b'), [2]);
    assert.deepEqual(exampleCallArgCounts('hs.m.f(1)\nhs.m(x).f(2, 3)', 'f', 'hs.m(x)'), [2]);
});

test('exampleCallArgCounts does not take a module call for a method of the same name', () => {
    const code = 'const wv = hs.ui.webview()\nhs.ui.window({}).webview(wv).show()';
    assert.deepEqual(exampleCallArgCounts(code, 'webview'), [1]);
});

test('checkModule reports a call that leaves out a required parameter', () => {
    const moduleData = {
        name: 'hs.foo',
        methods: [
            {
                name: 'bar',
                params: [{ name: 'a' }, { name: 'b' }],
                examples: [{ lang: 'js', code: 'hs.foo.bar(1)' }],
            },
            {
                name: 'baz',
                params: [{ name: 'a' }, { name: 'b', optional: true }, { name: 'rest', rest: true }],
                examples: [{ lang: 'js', code: 'hs.foo.baz(1)' }],
            },
        ],
        types: [
            {
                name: 'HSFooThing',
                methods: [{ name: 'qux', params: [{ name: 'x' }], examples: [{ lang: 'js', code: 'thing.qux()' }] }],
            },
        ],
    };
    const problems = checkModule(moduleData);
    assert.equal(problems.length, 2);
    assert.match(problems[0], /^hs\.foo\.bar\(\) is called with 1 argument\(s\).*requires 2: if b can/);
    assert.match(problems[1], /^HSFooThing\.qux\(\) is called with 0 argument\(s\).*if x can/);
});

test('checkModule reads JavaScript methods\' examples from their JSDoc', () => {
    const moduleData = {
        name: 'hs.foo',
        methods: [{
            name: 'run',
            source: 'javascript',
            params: [{ name: 'path' }, { name: 'options' }],
            rawDocumentation: '* Run it\n     * @param {string} path - Path\n     * @param {Object} options - Options\n'
                + '     * @example\n     * hs.foo.run("/bin/ls")\n     * @returns {Promise<void>} Done',
        }],
    };
    const problems = checkModule(moduleData);
    assert.equal(problems.length, 1);
    assert.match(problems[0], /^hs\.foo\.run\(\) is called with 1 argument\(s\).*if options can/);
});

test('checkModule checks types.json, which has types but no module methods', () => {
    const typesData = {
        name: 'types',
        types: [{
            name: 'HSColorAPI',
            methods: [{ name: 'rgb', isStatic: true, params: [{ name: 'r' }, { name: 'g' }, { name: 'b' }],
                examples: [{ lang: 'js', code: 'const c = HSColor.rgb(1, 0)' }] }],
        }],
    };
    const problems = checkModule(typesData);
    assert.equal(problems.length, 1);
    assert.match(problems[0], /^HSColorAPI\.rgb\(\) is called with 2 argument\(s\).*if b can/);
    assert.deepEqual(checkModule({ modules: [] }), []);
});
