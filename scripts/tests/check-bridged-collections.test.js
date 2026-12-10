/**
 * Tests for scripts/check-bridged-collections.js.
 *
 * Run with: npm run test:scripts
 */

const test = require('node:test');
const assert = require('node:assert/strict');

const { findBridgedCollections, isUnsafeCollection } = require('../check-bridged-collections');

test('isUnsafeCollection allows only collections whose bridging casts cannot fail', () => {
    for (const type of ['[String]', '[Int]?', '[String: String]', '[String: Double]?', '[[String: Any]]', '[JSValue]', 'Set<String>', 'Array<Int>']) {
        assert.equal(isUnsafeCollection(type), true, type);
    }
    for (const type of ['[Any]', '[AnyObject]?', '[String: Any]', '[AnyHashable: Any]', 'JSArray<String>', 'JSDictionary<String>?', 'String', 'JSValue']) {
        assert.equal(isUnsafeCollection(type), false, type);
    }
});

test('findBridgedCollections finds typed collection parameters of @objc methods and initializers', () => {
    const source = [
        '@objc protocol HSFooAPI: JSExport {',
        '    /// Takes `[String]` in a comment, which does not count',
        '    @objc func bar(_ names: [String], _ fn: JSFunction?) -> [String]',
        '    @objc @discardableResult func baz(_ a: String,',
        '                                      _ env: [String: String]? = nil) -> HSFoo',
        '    @objc func ok(_ list: JSArray<String>, _ info: [String: Any]) -> Bool',
        '    init(_ items: [[String: Any]])',
        '}',
        'class Thing {',
        '    @objc(make:) init?(_ codes: [Int]) {}',
        '    func notObjC(_ names: [String]) {}',
        '}',
    ].join('\n');
    assert.deepEqual(findBridgedCollections(source), [
        { line: 3, member: 'bar(names:)', type: '[String]' },
        { line: 5, member: 'baz(env:)', type: '[String: String]?' },
        { line: 10, member: 'init(codes:)', type: '[Int]' },
    ]);
});

test('findBridgedCollections finds settable typed collection properties, but not read-only ones', () => {
    const source = [
        '@objc protocol HSFooAPI: JSExport {',
        '    @objc var flags: [String] { get set }',
        '    @objc var names: [String] { get }',
        '    @objc var location: JSDictionary<Double> { get set }',
        '}',
    ].join('\n');
    assert.deepEqual(findBridgedCollections(source), [
        { line: 2, member: 'var flags', type: '[String]' },
    ]);
});

test('findBridgedCollections still finds parameters after a closure parameter', () => {
    const source = [
        '@objc protocol HSFooAPI: JSExport {',
        '    @objc func install(_ callback: () -> Void, _ names: [String])',
        '    @objc func map(_ transform: ([String]) -> [Int], _ codes: Set<Int>?) -> Bool',
        '}',
    ].join('\n');
    assert.deepEqual(findBridgedCollections(source), [
        { line: 2, member: 'install(names:)', type: '[String]' },
        { line: 3, member: 'map(codes:)', type: 'Set<Int>?' },
    ]);
});
