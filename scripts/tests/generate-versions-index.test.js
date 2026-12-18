/**
 * Tests for scripts/generate-versions-index.js.
 *
 * Run with: npm run test:scripts
 */

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const { comparePrerelease, sortVersions, groupVersions, linkLatest } = require('../generate-versions-index');

const scriptPath = path.join(__dirname, '..', 'generate-versions-index.js');

/** Makes a temporary site directory containing the named version directories. */
function makeSite(t, versions) {
    const siteDir = fs.mkdtempSync(path.join(os.tmpdir(), 'hs2-site-'));
    t.after(() => fs.rmSync(siteDir, { recursive: true, force: true }));
    for (const v of versions) {
        fs.mkdirSync(path.join(siteDir, v, 'js'), { recursive: true });
        fs.writeFileSync(path.join(siteDir, v, 'js', 'index.html'), v);
    }
    return siteDir;
}

test('prereleases of the same version sort newest first', () => {
    assert.deepEqual(
        sortVersions(['1.0.0-beta.1', '1.0.0-beta.3', '1.0.0-beta.2']),
        ['1.0.0-beta.3', '1.0.0-beta.2', '1.0.0-beta.1']
    );
});

test('numeric prerelease identifiers compare numerically', () => {
    assert.deepEqual(sortVersions(['1.0.0-beta.2', '1.0.0-beta.10']), ['1.0.0-beta.10', '1.0.0-beta.2']);
});

test('a release outranks its prereleases, and main stays first', () => {
    assert.deepEqual(
        sortVersions(['1.0.0-beta.1', 'feature-x', '1.0.0', 'main', '1.0.0-rc.1', '0.9.0']),
        ['main', '1.0.0', '1.0.0-rc.1', '1.0.0-beta.1', '0.9.0', 'feature-x']
    );
});

test('2.0.0 release candidates follow the 1.0.0 betas, and the release follows them', () => {
    const sorted = sortVersions(['1.0.0-beta.9', '2.0.0-rc.1', '1.0.0-beta.10', '2.0.0-rc.2', '0.0.18']);
    assert.deepEqual(sorted, ['2.0.0-rc.2', '2.0.0-rc.1', '1.0.0-beta.10', '1.0.0-beta.9', '0.0.18']);
    assert.deepEqual(groupVersions(sorted).latest, ['2.0.0-rc.2']);
    assert.deepEqual(groupVersions(sortVersions([...sorted, '2.0.0'])).latest, ['2.0.0']);
});

test('comparePrerelease follows semver precedence', () => {
    assert.ok(comparePrerelease('alpha', 'alpha.1') < 0);
    assert.ok(comparePrerelease('alpha.1', 'alpha.beta') < 0);
    assert.ok(comparePrerelease('beta', 'rc') < 0);
    assert.ok(comparePrerelease('rc.1', undefined) < 0);
    assert.equal(comparePrerelease('beta.1', 'beta.1'), 0);
});

test('versions are grouped into latest, developer and previous sections', () => {
    const sorted = sortVersions(['main', '1.0.0-beta.1', '1.0.0-beta.2', '1.0.0-beta.3', 'feature-x']);
    assert.deepEqual(groupVersions(sorted), {
        latest: ['1.0.0-beta.3'],
        developer: ['main'],
        previous: ['1.0.0-beta.2', '1.0.0-beta.1', 'feature-x']
    });
});

test('sections without versions are empty', () => {
    assert.deepEqual(groupVersions(['main']), { latest: [], developer: ['main'], previous: [] });
    assert.deepEqual(groupVersions(['1.0.0']), { latest: ['1.0.0'], developer: [], previous: [] });
});

test('linkLatest points latest at the release, replacing an old link', (t) => {
    const siteDir = makeSite(t, ['1.0.0-beta.1', '1.0.0-beta.2']);
    linkLatest(siteDir, '1.0.0-beta.1');
    linkLatest(siteDir, '1.0.0-beta.2');
    const link = path.join(siteDir, 'latest');
    assert.equal(fs.readlinkSync(link), '1.0.0-beta.2');
    assert.equal(fs.readFileSync(path.join(link, 'js', 'index.html'), 'utf8'), '1.0.0-beta.2');
});

test('linkLatest removes the link when there is no release', (t) => {
    const siteDir = makeSite(t, ['1.0.0']);
    linkLatest(siteDir, '1.0.0');
    linkLatest(siteDir, undefined);
    assert.equal(fs.existsSync(path.join(siteDir, 'latest')), false);
});

test('linkLatest refuses to replace a real latest directory', (t) => {
    const siteDir = makeSite(t, ['latest']);
    assert.throws(() => linkLatest(siteDir, '1.0.0'), /not a symlink/);
});

test('the script links latest and does not list it as a version', (t) => {
    const siteDir = makeSite(t, ['main', '1.0.0-beta.5', '1.0.0-beta.6']);
    execFileSync(process.execPath, [scriptPath, siteDir]);
    // Run again, as CI does, with the link from the previous run in place.
    execFileSync(process.execPath, [scriptPath, siteDir]);
    assert.equal(fs.readlinkSync(path.join(siteDir, 'latest')), '1.0.0-beta.6');
    const html = fs.readFileSync(path.join(siteDir, 'index.html'), 'utf8');
    assert.ok(html.includes('href="1.0.0-beta.6/js/"'));
    assert.ok(!html.includes('href="latest/'));
});
