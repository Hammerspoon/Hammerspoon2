/**
 * Tests for scripts/vm-image-report.js.
 *
 * Run with: npm run test:scripts
 */

const test = require('node:test');
const assert = require('node:assert/strict');

const { renderComparison, REPORT_MARKER } = require('../vm-image-report');

test('lists changed, added and removed items, but not unchanged ones', () => {
    const report = renderComparison(
        { 'Main versions': { macOS: '27.2 (A)', gone: '1', same: '5' } },
        { 'Main versions': { macOS: '27.3 (B)', added: '2', same: '5' } });
    assert.ok(report.startsWith(REPORT_MARKER));
    assert.match(report, /\| `macOS` \| `27\.2 \(A\)` \| `27\.3 \(B\)` \|/);
    assert.match(report, /\| `gone` \| `1` \| – \|/);
    assert.match(report, /\| `added` \| – \| `2` \|/);
    assert.doesNotMatch(report, /`same`/);
});

test('names unchanged sections', () => {
    const report = renderComparison({ Settings: { a: '1' }, Applications: {} }, { Settings: { a: '1' }, Applications: {} });
    assert.match(report, /Unchanged: Settings, Applications\./);
});

test('reports unreadable sections rather than calling them unchanged', () => {
    const report = renderComparison({ Settings: null }, { Settings: null });
    assert.match(report, /Couldn't compare: Settings\./);
    assert.doesNotMatch(report, /Unchanged/);
});

test('collapses package lists', () => {
    const report = renderComparison({ 'Homebrew formulae': { gh: '1' } }, { 'Homebrew formulae': { gh: '2' } });
    assert.match(report, /<details><summary><b>Homebrew formulae<\/b> \(1 changed\)<\/summary>\n\n\| \|/);
});

test('escapes values that would break the table', () => {
    const report = renderComparison({ Settings: { a: 'x|y' } }, { Settings: { a: 'p`q\nr' } });
    assert.match(report, /\| `a` \| `x\\\|y` \| `p q r` \|/);
});
