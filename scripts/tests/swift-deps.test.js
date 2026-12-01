/**
 * Tests for scripts/swift-deps.js.
 *
 * Run with: npm run test:scripts
 */

const test = require('node:test');
const assert = require('node:assert/strict');

const {
    githubRepo,
    parseResolved,
    diffPins,
    renderUpdateSummary,
    collectForks,
    renderForkReport,
    REPORT_MARKER,
} = require('../swift-deps');

const SHA_A = 'a'.repeat(40);
const SHA_B = 'b'.repeat(40);
const SHA_C = 'c'.repeat(40);

function resolved(pins) {
    return JSON.stringify({
        originHash: 'x',
        pins: pins.map(({ identity, location, ...state }) => ({ identity, kind: 'remoteSourceControl', location, state })),
        version: 3,
    });
}

// A fake GitHub API: maps request paths (query strings included) to responses.
function fakeAPI(routes) {
    const requested = [];
    const api = async (apiPath) => {
        requested.push(apiPath);
        if (!(apiPath in routes)) {
            throw new Error(`GET ${apiPath} failed: 404`);
        }
        return routes[apiPath];
    };
    api.requested = requested;
    return api;
}

test('githubRepo extracts owner/repo from GitHub URLs only', () => {
    assert.equal(githubRepo('https://github.com/Hammerspoon/AXSwift'), 'Hammerspoon/AXSwift');
    assert.equal(githubRepo('https://github.com/sparkle-project/Sparkle.git'), 'sparkle-project/Sparkle');
    assert.equal(githubRepo('https://github.com/a/b/'), 'a/b');
    assert.equal(githubRepo('https://gitlab.com/a/b'), null);
    assert.equal(githubRepo(undefined), null);
});

test('parseResolved reads branch and version pins', () => {
    const pins = parseResolved(resolved([
        { identity: 'axswift', location: 'https://github.com/Hammerspoon/AXSwift', branch: 'main', revision: SHA_A },
        { identity: 'sparkle', location: 'https://github.com/sparkle-project/Sparkle', revision: SHA_B, version: '2.9.6' },
    ]));
    assert.deepEqual(pins, [
        { identity: 'axswift', location: 'https://github.com/Hammerspoon/AXSwift', repo: 'Hammerspoon/AXSwift', branch: 'main', revision: SHA_A, version: null },
        { identity: 'sparkle', location: 'https://github.com/sparkle-project/Sparkle', repo: 'sparkle-project/Sparkle', branch: null, revision: SHA_B, version: '2.9.6' },
    ]);
});

test('diffPins reports updated, added and removed packages, and skips unchanged ones', () => {
    const oldPins = parseResolved(resolved([
        { identity: 'axswift', location: 'https://github.com/Hammerspoon/AXSwift', branch: 'main', revision: SHA_A },
        { identity: 'gone', location: 'https://github.com/x/gone', revision: SHA_A, version: '1.0.0' },
        { identity: 'sparkle', location: 'https://github.com/sparkle-project/Sparkle', revision: SHA_A, version: '2.9.6' },
    ]));
    const newPins = parseResolved(resolved([
        { identity: 'axswift', location: 'https://github.com/Hammerspoon/AXSwift', branch: 'main', revision: SHA_A },
        { identity: 'new', location: 'https://github.com/x/new', revision: SHA_C, version: '0.1.0' },
        { identity: 'sparkle', location: 'https://github.com/sparkle-project/Sparkle', revision: SHA_B, version: '2.10.1' },
    ]));
    const changes = diffPins(oldPins, newPins);
    assert.deepEqual(changes.map(({ identity, from, to }) => [identity, Boolean(from), Boolean(to)]), [
        ['gone', true, false],
        ['new', false, true],
        ['sparkle', true, true],
    ]);

    const summary = renderUpdateSummary(changes);
    assert.match(summary, /\| \[sparkle\]\(https:\/\/github\.com\/sparkle-project\/Sparkle\) \| 2\.9\.6 \| 2\.10\.1 \| \[Diff\]\(https:\/\/github\.com\/sparkle-project\/Sparkle\/compare\/a{40}\.\.\.b{40}\) \|/);
    assert.match(summary, /\| \[new\]\(https:\/\/github\.com\/x\/new\) \| \| 0\.1\.0 \| New dependency \|/);
    assert.match(summary, /\| \[gone\]\(https:\/\/github\.com\/x\/gone\) \| 1\.0\.0 \| \| No longer a dependency \|/);
});

test('renderUpdateSummary shows branch pins as branch@revision', () => {
    const changes = diffPins(
        parseResolved(resolved([{ identity: 'axswift', location: 'https://github.com/Hammerspoon/AXSwift', branch: 'main', revision: SHA_A }])),
        parseResolved(resolved([{ identity: 'axswift', location: 'https://github.com/Hammerspoon/AXSwift', branch: 'main', revision: SHA_B }]))
    );
    assert.match(renderUpdateSummary(changes), /\| main@aaaaaaa \| main@bbbbbbb \|/);
    assert.equal(renderUpdateSummary([]), 'No Swift package updates.');
});

test('collectForks compares our forks\' branches with their parent and root, and ignores everything else', async () => {
    const pins = parseResolved(resolved([
        { identity: 'axswift', location: 'https://github.com/Hammerspoon/AXSwift', branch: 'main', revision: SHA_A },
        { identity: 'mqtt', location: 'https://github.com/Hammerspoon/swift-mqtt', revision: SHA_B, version: '1.0.0' },
        { identity: 'mine', location: 'https://github.com/Hammerspoon/not-a-fork', branch: 'main', revision: SHA_C },
        { identity: 'theirs', location: 'https://github.com/someone/their-fork', branch: 'main', revision: SHA_C },
    ]));
    const api = fakeAPI({
        '/repos/Hammerspoon/AXSwift': {
            full_name: 'Hammerspoon/AXSwift', fork: true,
            parent: { full_name: 'mredig/AXSwift', default_branch: 'main' },
            source: { full_name: 'tmandry/AXSwift', default_branch: 'main' },
        },
        '/repos/Hammerspoon/AXSwift/compare/mredig%3Amain...main': { ahead_by: 4, behind_by: 0 },
        '/repos/Hammerspoon/AXSwift/compare/tmandry%3Amain...main': { ahead_by: 43, behind_by: 2 },
        '/repos/Hammerspoon/swift-mqtt': {
            full_name: 'Hammerspoon/swift-mqtt', fork: true, default_branch: 'main',
            parent: { full_name: 'emqx/swift-mqtt', default_branch: 'main' },
            source: { full_name: 'emqx/swift-mqtt', default_branch: 'main' },
        },
        '/repos/Hammerspoon/swift-mqtt/compare/emqx%3Amain...main': { ahead_by: 0, behind_by: 7 },
        '/repos/Hammerspoon/not-a-fork': { full_name: 'Hammerspoon/not-a-fork', fork: false },
    });

    const forks = await collectForks(api, pins, 'HAMMERSPOON');
    assert.deepEqual(forks, [
        { identity: 'axswift', repo: 'Hammerspoon/AXSwift', ref: 'main', upstream: 'mredig/AXSwift', upstreamBranch: 'main', ahead: 4, behind: 0 },
        { identity: 'axswift', repo: 'Hammerspoon/AXSwift', ref: 'main', upstream: 'tmandry/AXSwift', upstreamBranch: 'main', ahead: 43, behind: 2 },
        { identity: 'mqtt', repo: 'Hammerspoon/swift-mqtt', ref: 'main', upstream: 'emqx/swift-mqtt', upstreamBranch: 'main', ahead: 0, behind: 7 },
    ]);
    assert.ok(!api.requested.some(apiPath => apiPath.includes('someone')), 'other people\'s forks are never looked up');
});

test('renderForkReport lists only forks behind upstream', () => {
    const upToDate = { identity: 'axswift', repo: 'Hammerspoon/AXSwift', ref: 'main', upstream: 'mredig/AXSwift', upstreamBranch: 'main', ahead: 4, behind: 0 };
    const identical = { ...upToDate, identity: 'clk', repo: 'Hammerspoon/swift-commandlinekit', ref: 'master', upstream: 'objecthub/swift-commandlinekit', upstreamBranch: 'master', ahead: 0 };
    const quiet = renderForkReport([upToDate, identical], { runURL: 'https://example.com/run/1' });
    assert.equal(quiet.actionable, false, 'a fork identical to upstream needs nothing doing');
    assert.ok(quiet.body.startsWith(REPORT_MARKER));
    assert.doesNotMatch(quiet.body, /AXSwift|commandlinekit|\|/);
    assert.match(quiet.body, /in sync with upstream/);
    assert.match(quiet.body, /\[this run\]\(https:\/\/example\.com\/run\/1\)/);

    const behind = { ...upToDate, identity: 'mqtt', repo: 'Hammerspoon/swift-mqtt', upstream: 'emqx/swift-mqtt', ahead: 2, behind: 7 };
    const resync = renderForkReport([upToDate, behind]);
    assert.equal(resync.actionable, true);
    assert.match(resync.body, /\| \[Hammerspoon\/swift-mqtt@main\]\(https:\/\/github\.com\/Hammerspoon\/swift-mqtt\/tree\/main\) \| \[emqx\/swift-mqtt@main\]\(https:\/\/github\.com\/emqx\/swift-mqtt\) \| \[7\]\(https:\/\/github\.com\/Hammerspoon\/swift-mqtt\/compare\/main\.\.\.emqx:main\) \|/);
    assert.doesNotMatch(resync.body, /AXSwift/, 'forks that are in sync are left out');
});
