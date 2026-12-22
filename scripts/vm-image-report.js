#!/usr/bin/env node

/**
 * VM Base Image Report
 *
 * hs2vm's base image (scripts/vm/base-image) is pinned by digest, which says nothing about what's
 * in it. This lists what a Tart VM's disk holds and compares two of them, for
 * .github/workflows/vm-base-image.yml to comment on its pull requests:
 *
 *   inventory <disk.img>
 *       Prints JSON listing the macOS version, packages, settings etc. on a VM's disk. The disk is
 *       attached read-only and the VM is never booted, so this works on GitHub's macOS runners,
 *       which can't run VMs. macOS only.
 *
 *   compare <old.json> <new.json>
 *       Prints a Markdown summary of what changed between two inventories.
 */

const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const REPORT_MARKER = '<!-- vm-image-report -->';

/** Sections that are long and rarely matter, so are collapsed in the report. */
const COLLAPSED = new Set(['Homebrew formulae', 'Homebrew casks', 'Global npm packages', 'Installer packages']);

function run(command, ...args) {
    return execFileSync(command, args, { encoding: 'utf8', maxBuffer: 1 << 28, stdio: ['ignore', 'pipe', 'pipe'] });
}

/** Runs fn, returning undefined if it throws: for things an image may legitimately not have. */
function attempt(fn) {
    try { return fn(); } catch { return undefined; }
}

/** The visible names in a directory. A missing directory is empty; an unreadable one throws. */
function list(dir) {
    try {
        return fs.readdirSync(dir).filter(name => !name.startsWith('.')).sort();
    } catch (error) {
        if (error.code === 'ENOENT') return [];
        throw error;
    }
}

/** A short hash of a file's contents, or undefined if it doesn't exist. An unreadable one throws. */
function fileHash(file) {
    if (!fs.existsSync(file)) return undefined;
    return crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex').slice(0, 12);
}

function plistValue(file, key) {
    return attempt(() => run('plutil', '-extract', key, 'raw', '-o', '-', file).trim());
}

/** Attaches a disk image and calls fn with the mount points of its System and Data volumes. */
function withVolumes(image, fn) {
    const attached = run('diskutil', 'image', 'attach', '--readOnly', '--noMount', image);
    const device = /\/dev\/(disk\d+)/.exec(attached)[1];
    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'vm-image-'));
    const mounted = [];
    try {
        const plist = path.join(root, 'apfs.plist');
        fs.writeFileSync(plist, run('diskutil', 'apfs', 'list', '-plist'));
        const { Containers } = JSON.parse(run('plutil', '-convert', 'json', '-o', '-', plist));
        const volumes = Containers
            .filter(c => c.PhysicalStores.some(store => store.DeviceIdentifier.startsWith(`${device}s`)))
            .flatMap(c => c.Volumes);
        const mountPoints = ['System', 'Data'].map(role => {
            const volume = volumes.find(v => v.Roles.includes(role));
            if (!volume) throw new Error(`${image} has no ${role} volume`);
            const mountPoint = path.join(root, role);
            fs.mkdirSync(mountPoint);
            run('diskutil', 'mount', 'readOnly', 'nobrowse', '-mountPoint', mountPoint, volume.DeviceIdentifier);
            mounted.push(mountPoint);
            return mountPoint;
        });
        return fn(...mountPoints);
    } finally {
        for (const mountPoint of mounted) attempt(() => run('diskutil', 'unmount', 'force', mountPoint));
        run('diskutil', 'eject', device);
        // Not recursive, in case a volume is somehow still mounted.
        attempt(() => fs.unlinkSync(path.join(root, 'apfs.plist')));
        for (const dir of [...mounted, root]) attempt(() => fs.rmdirSync(dir));
    }
}

/**
 * Lists what's on an image as { section: { item: value } }. A section that couldn't be read is
 * null, so that the report says so instead of calling it unchanged.
 */
function takeInventory(system, data) {
    const home = path.join(data, 'Users/admin');
    const brew = path.join(data, 'opt/homebrew');
    const preferences = path.join(data, 'Library/Preferences');
    const inventory = {};
    const section = (name, readEntries, { required = false } = {}) => {
        try {
            const entries = readEntries().filter(([, value]) => value !== undefined && value !== '');
            if (required && entries.length === 0) throw new Error('nothing found');
            inventory[name] = Object.fromEntries(entries);
        } catch (error) {
            console.error(`Couldn't read ${name}: ${error.message}`);
            inventory[name] = null;
        }
    };
    const installed = (dir) => list(dir).map(name => [name, list(path.join(dir, name)).join(', ')]);

    const receipts = ['private/var/db/receipts', 'Library/Apple/System/Library/Receipts']
        .map(dir => path.join(data, dir))
        .flatMap(dir => list(dir).filter(file => file.endsWith('.plist'))
            .map(file => [file.slice(0, -'.plist'.length), plistValue(path.join(dir, file), 'PackageVersion')]));

    section('Main versions', () => {
        const file = path.join(system, 'System/Library/CoreServices/SystemVersion.plist');
        const version = plistValue(file, 'ProductVersion');
        if (!version) throw new Error('no macOS version');
        return [
            ['macOS', `${version} (${plistValue(file, 'ProductBuildVersion')})`],
            ['Command Line Tools', Object.fromEntries(receipts)['com.apple.pkg.CLTools_Executables']],
            // hs2vm does everything in the guest through this.
            ['tart-guest-agent', list(path.join(brew, 'Cellar/tart-guest-agent')).join(', ')],
            ['Ruby (rbenv)', list(path.join(home, '.rbenv/versions')).join(', ')],
        ];
    }, { required: true });

    section('Settings', () => {
        const global = path.join(preferences, '.GlobalPreferences.plist');
        const languages = attempt(() => JSON.parse(run('plutil', '-extract', 'AppleLanguages', 'json', '-o', '-', global)));
        return [
            ['System languages', languages?.join(', ')],
            ['System locale', plistValue(global, 'AppleLocale')],
            ['Country', plistValue(global, 'Country')],
            ['Keyboard layout', plistValue(path.join(preferences, 'com.apple.HIToolbox.plist'), 'AppleEnabledInputSources.0.KeyboardLayout Name')],
            ['Time zone', attempt(() => fs.readlinkSync(path.join(data, 'private/etc/localtime')).replace(/^.*zoneinfo\//, ''))],
            ['Auto-login user', plistValue(path.join(preferences, 'com.apple.loginwindow.plist'), 'autoLoginUser')],
        ];
    }, { required: true });

    section('Privacy grants (system TCC)', () => {
        const db = path.join(data, 'Library/Application Support/com.apple.TCC/TCC.db');
        const rows = JSON.parse(run('sqlite3', '-json', `file:${db}?immutable=1`, 'select service, client, auth_value from access') || '[]');
        const answers = { 0: 'denied', 1: 'unknown', 2: 'allowed', 3: 'limited' };
        return rows.map(({ service, client, auth_value: value }) => [
            // Homebrew's paths include the version, which would make every update a new client.
            `${service.replace(/^kTCCService/, '')}: ${client.replace(/(\/Cellar\/[^/]+)\/[^/]+\//, '$1/*/')}`,
            answers[value] ?? String(value),
        ]);
    }, { required: true });

    section('Configuration files (SHA-256)', () => [
        ...['LaunchDaemons', 'LaunchAgents'].flatMap(dir => list(path.join(data, 'Library', dir)).map(name => `Library/${dir}/${name}`)),
        'Users/admin/.zprofile',
        'Users/admin/.ssh/known_hosts',
        'private/etc/sudoers.d/admin-nopasswd',
    ].map(file => [`/${file}`, fileHash(path.join(data, file))]));

    section('Applications', () => list(path.join(data, 'Applications')).filter(name => name.endsWith('.app'))
        .map(name => [name, plistValue(path.join(data, 'Applications', name, 'Contents/Info.plist'), 'CFBundleShortVersionString')]));

    section('Homebrew formulae', () => installed(path.join(brew, 'Cellar')), { required: true });
    section('Homebrew casks', () => installed(path.join(brew, 'Caskroom')));
    section('Global npm packages', () => {
        const modules = path.join(brew, 'lib/node_modules');
        return list(modules)
            .flatMap(name => name.startsWith('@') ? list(path.join(modules, name)).map(child => `${name}/${child}`) : [name])
            .map(name => [name, attempt(() => JSON.parse(fs.readFileSync(path.join(modules, name, 'package.json'), 'utf8')).version)]);
    });
    section('Installer packages', () => receipts);
    return inventory;
}

function renderComparison(before, after, { oldImage, newImage } = {}) {
    // Backticks keep names like @scope/package from becoming mentions.
    const cell = (value) => value === undefined ? '–' : `\`${String(value).replace(/[`\r\n]/g, ' ').replace(/\|/g, '\\|')}\``;
    const lines = [REPORT_MARKER, '## What changed in the VM base image', ''];
    if (oldImage && newImage) lines.push(`- Old: \`${oldImage}\``, `- New: \`${newImage}\``, '');

    const unchanged = [];
    const unreadable = [];
    for (const name of new Set([...Object.keys(before), ...Object.keys(after)])) {
        if (!before[name] || !after[name]) {
            unreadable.push(name);
            continue;
        }
        const items = [...new Set([...Object.keys(before[name]), ...Object.keys(after[name])])].sort();
        const changed = items.filter(item => before[name][item] !== after[name][item]);
        if (changed.length === 0) {
            unchanged.push(name);
            continue;
        }
        const table = ['| | Old | New |', '| --- | --- | --- |',
            ...changed.map(item => `| ${cell(item)} | ${cell(before[name][item])} | ${cell(after[name][item])} |`)];
        if (COLLAPSED.has(name)) {
            lines.push(`<details><summary><b>${name}</b> (${changed.length} changed)</summary>`, '', ...table, '', '</details>', '');
        } else {
            lines.push(`### ${name}`, '', ...table, '');
        }
    }
    if (unchanged.length) lines.push(`Unchanged: ${unchanged.join(', ')}.`, '');
    if (unreadable.length) lines.push(`⚠️ Couldn't compare: ${unreadable.join(', ')}.`, '');
    lines.push('<sub>Read from the images\' disks without booting them, by `scripts/vm-image-report.js`. '
        + 'This doesn\'t test anything: run `scripts/vm/hs2vm provision` and `scripts/vm/hs2vm test` for that.</sub>');
    return lines.join('\n');
}

function main() {
    const [command, ...args] = process.argv.slice(2);
    if (command === 'inventory' && args.length === 1) {
        console.log(JSON.stringify(withVolumes(args[0], takeInventory), null, 2));
    } else if (command === 'compare' && args.length === 2) {
        const [before, after] = args.map(file => JSON.parse(fs.readFileSync(file, 'utf8')));
        const { OLD_IMAGE: oldImage, NEW_IMAGE: newImage } = process.env;
        console.log(renderComparison(before, after, { oldImage, newImage }));
    } else {
        console.error('Usage: node scripts/vm-image-report.js inventory <disk.img>');
        console.error('       node scripts/vm-image-report.js compare <old.json> <new.json>');
        process.exit(2);
    }
}

if (require.main === module) main();

module.exports = { renderComparison, REPORT_MARKER };
