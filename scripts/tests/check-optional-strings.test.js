const test = require('node:test');
const assert = require('node:assert/strict');
const { findOptionalStrings } = require('../check-optional-strings.js');

test('finds String? parameters in JSExport protocols', () => {
    const source = [
        '@objc protocol HSFooAPI: HSTypeAPI, JSExport {',
        '    /// func commented(_ a: String?)',
        '    @objc func one(_ a: String, _ b: String?) -> Bool',
        '    func two(',
        '        _ a: Int,',
        '        _ b: String?',
        '    ) -> String?',
        '    @objc init?(_ a: String?)',
        '    @objc func ok(_ a: String, _ b: JSOptionalString, _ c: JSDictionary<String>?) -> String?',
        '}',
        'class HSFoo { func helper(_ a: String?) {} }',
        'protocol Other: Sendable { func f(_ a: String?) }',
    ].join('\n');
    assert.deepEqual(findOptionalStrings(source).map(f => [f.line, f.member]), [
        [3, 'one(b:)'],
        [4, 'two(b:)'],
        [8, 'init(a:)'],
    ]);
});

test('settable String? properties must convert newValue', () => {
    const source = [
        '@objc protocol HSFooAPI: JSExport {',
        '    @objc var good: String? { get set }',
        '    @objc var bad: String? { get set }',
        '    @objc var stored: String? { get set }',
        '    @objc var readOnly: String? { get }',
        '}',
        'class HSFoo: HSFooAPI {',
        '    @objc var bad: String? { get { _bad } set { _bad = newValue } }',
        '    @objc var good: String? { get { _good } set { _good = optionalPropertyString(newValue) } }',
        '    @objc var stored: String?',
        '}',
    ].join('\n');
    assert.deepEqual(findOptionalStrings(source).map(f => [f.line, f.member]), [[3, 'var bad'], [4, 'var stored']]);
});
