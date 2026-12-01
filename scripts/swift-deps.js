#!/usr/bin/env node

/**
 * Swift Package Dependency Report
 *
 * Dependabot can't update Swift packages that are referenced from an Xcode project (it only
 * understands a standalone Package.swift), so .github/workflows/swift-deps.yml does it instead.
 * This script is the part of that workflow that isn't xcodebuild:
 *
 *   update-summary <old Package.resolved> <new Package.resolved>
 *       Prints a Markdown summary of what changed between two resolutions, with links to each
 *       package's upstream diff. Used as the body of the update pull request.
 *
 *   fork-report [--json]
 *       Most of our packages are forks. For each of our forks in Package.resolved (those owned by
 *       this repository's owner, whether we depend on them directly or not), compares the fork's
 *       branch with its upstream's default branch, and with the root of the fork network when
 *       that's a different repository, and lists the forks that upstream has moved on from.
 *       Prints Markdown, or with --json, { actionable, body } for the workflow to put in an
 *       issue asking for those forks to be re-synced.
 *
 * fork-report calls the GitHub API, using GITHUB_TOKEN when it's set.
 */

const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const RESOLVED_PATH = path.join(ROOT, 'Hammerspoon 2.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved');

const REPORT_MARKER = '<!-- swift-deps-fork-report -->';
const REPORT_TITLE = 'Swift package forks need re-syncing with upstream';
/** "https://github.com/owner/repo(.git)" -> "owner/repo", or null for anything not on GitHub. */
function githubRepo(location) {
    const match = /^https:\/\/github\.com\/([^/]+)\/([^/]+?)(?:\.git)?\/?$/i.exec(location || '');
    return match ? `${match[1]}/${match[2]}` : null;
}

/** The pins in a Package.resolved file (format version 2 or 3). */
function parseResolved(text) {
    const resolved = JSON.parse(text);
    return (resolved.pins || []).map(pin => ({
        identity: pin.identity,
        location: pin.location,
        repo: githubRepo(pin.location),
        branch: pin.state.branch || null,
        revision: pin.state.revision,
        version: pin.state.version || null,
    }));
}

function shortRevision(revision) {
    return revision ? revision.slice(0, 7) : '?';
}

/** How a pin reads in a summary: its version, or branch@revision. */
function describePin(pin) {
    if (pin.version) {
        return pin.version;
    }
    return pin.branch ? `${pin.branch}@${shortRevision(pin.revision)}` : shortRevision(pin.revision);
}

/** The packages whose pins differ between two resolutions, sorted by identity. */
function diffPins(oldPins, newPins) {
    const before = new Map(oldPins.map(pin => [pin.identity, pin]));
    const after = new Map(newPins.map(pin => [pin.identity, pin]));
    const identities = [...new Set([...before.keys(), ...after.keys()])].sort();
    const changes = [];
    for (const identity of identities) {
        const from = before.get(identity) || null;
        const to = after.get(identity) || null;
        if (from && to && from.revision === to.revision && from.location === to.location) {
            continue;
        }
        changes.push({ identity, from, to });
    }
    return changes;
}

function renderUpdateSummary(changes) {
    if (changes.length === 0) {
        return 'No Swift package updates.';
    }
    const rows = changes.map(({ identity, from, to }) => {
        const pin = to || from;
        const name = pin.repo ? `[${identity}](https://github.com/${pin.repo})` : identity;
        if (!from) {
            return `| ${name} | | ${describePin(to)} | New dependency |`;
        }
        if (!to) {
            return `| ${name} | ${describePin(from)} | | No longer a dependency |`;
        }
        const diff = to.repo && from.location === to.location
            ? `[Diff](https://github.com/${to.repo}/compare/${from.revision}...${to.revision})`
            : `Moved from ${from.location}`;
        return `| ${name} | ${describePin(from)} | ${describePin(to)} | ${diff} |`;
    });
    return [
        'Updates Swift packages to the newest versions their requirements allow.',
        '',
        '| Package | From | To | Changes |',
        '| --- | --- | --- | --- |',
        ...rows,
        '',
        '<sub>Opened by `.github/workflows/swift-deps.yml`, which also starts the tests, since pull requests opened by GitHub Actions don\'t.</sub>',
    ].join('\n');
}

/**
 * A GitHub REST client: api('/repos/...') resolves to the parsed JSON response.
 * Reads GITHUB_TOKEN when set; anonymous requests work too, with a much lower rate limit.
 */
function makeAPI(token = process.env.GITHUB_TOKEN) {
    return async function api(apiPath) {
        const response = await fetch(`${process.env.GITHUB_API_URL || 'https://api.github.com'}${apiPath}`, {
            headers: {
                Accept: 'application/vnd.github+json',
                ...(token ? { Authorization: `Bearer ${token}` } : {}),
                'X-GitHub-Api-Version': '2022-11-28',
            },
        });
        if (!response.ok) {
            throw new Error(`GET ${apiPath} failed: ${response.status} ${await response.text()}`);
        }
        return response.json();
    };
}

/**
 * Compares a fork's ref with an upstream repository's default branch. The compare is made in
 * the fork, with upstream's branch as the base, so ahead_by counts the fork's own commits and
 * behind_by counts upstream's new ones.
 */
async function compareWithUpstream(api, fork, ref, upstream) {
    const [owner] = upstream.full_name.split('/');
    const base = `${owner}:${upstream.default_branch}`;
    const comparison = await api(`/repos/${fork}/compare/${encodeURIComponent(base)}...${encodeURIComponent(ref)}`);
    return {
        upstream: upstream.full_name,
        upstreamBranch: upstream.default_branch,
        ahead: comparison.ahead_by,
        behind: comparison.behind_by,
    };
}

/**
 * Our forks among some pins (those owned by `owner`, so other people's forks that we merely
 * depend on aren't included), each compared with its parent and, if different, its root.
 */
async function collectForks(api, pins, owner) {
    const forks = [];
    for (const pin of pins) {
        if (!pin.repo || pin.repo.split('/')[0].toLowerCase() !== owner.toLowerCase()) {
            continue;
        }
        const info = await api(`/repos/${pin.repo}`);
        if (!info.fork || !info.parent) {
            continue;
        }
        // A version-pinned fork is still re-synced on its branch, so compare that.
        const ref = pin.branch || info.default_branch;
        const upstreams = [info.parent];
        if (info.source && info.source.full_name !== info.parent.full_name) {
            upstreams.push(info.source);
        }
        for (const upstream of upstreams) {
            forks.push({
                identity: pin.identity,
                repo: info.full_name,
                ref,
                ...await compareWithUpstream(api, info.full_name, ref, upstream),
            });
        }
    }
    return forks;
}

/**
 * The tracking issue's body: the forks that upstream has commits for that they don't have.
 * Forks with nothing new upstream aren't listed, whether or not they have commits of their own.
 * Returns { actionable, body }.
 */
function renderForkReport(forks, { runURL } = {}) {
    const behind = forks.filter(fork => fork.behind > 0);
    const lines = [REPORT_MARKER];

    if (behind.length === 0) {
        lines.push('All of our Swift package forks are in sync with upstream.');
    } else {
        lines.push(
            'Upstream has new commits for these forks. Merge them in, and the next Swift dependencies workflow run will open a pull request that updates our pins.',
            '',
            '| Fork | Upstream | New upstream commits |',
            '| --- | --- | ---: |'
        );
        for (const fork of behind) {
            const [upstreamOwner] = fork.upstream.split('/');
            const compare = `https://github.com/${fork.repo}/compare/${fork.ref}...${upstreamOwner}:${fork.upstreamBranch}`;
            lines.push(`| [${fork.repo}@${fork.ref}](https://github.com/${fork.repo}/tree/${fork.ref}) | [${fork.upstream}@${fork.upstreamBranch}](https://github.com/${fork.upstream}) | [${fork.behind}](${compare}) |`);
        }
    }
    if (runURL) {
        lines.push('', `<sub>From [this run](${runURL}) of the Swift dependencies workflow.</sub>`);
    }
    return { actionable: behind.length > 0, body: lines.join('\n') };
}

/** The owner of this repository: from Actions' environment, or else the origin remote. */
function repositoryOwner() {
    if (process.env.GITHUB_REPOSITORY_OWNER) {
        return process.env.GITHUB_REPOSITORY_OWNER;
    }
    const origin = execFileSync('git', ['remote', 'get-url', 'origin'], { cwd: ROOT, encoding: 'utf8' }).trim();
    const match = /github\.com[:/]([^/]+)\//.exec(origin);
    if (!match) {
        throw new Error(`Can't tell who owns this repository from its origin remote, ${origin}; set GITHUB_REPOSITORY_OWNER`);
    }
    return match[1];
}

async function main() {
    const [command, ...args] = process.argv.slice(2);
    if (command === 'update-summary' && args.length === 2) {
        const [oldPins, newPins] = args.map(file => parseResolved(fs.readFileSync(file, 'utf8')));
        console.log(renderUpdateSummary(diffPins(oldPins, newPins)));
        return;
    }
    if (command === 'fork-report') {
        const api = makeAPI();
        const pins = parseResolved(fs.readFileSync(RESOLVED_PATH, 'utf8'));
        const runURL = process.env.GITHUB_RUN_ID &&
            `${process.env.GITHUB_SERVER_URL}/${process.env.GITHUB_REPOSITORY}/actions/runs/${process.env.GITHUB_RUN_ID}`;
        const report = renderForkReport(await collectForks(api, pins, repositoryOwner()), { runURL });
        console.log(args.includes('--json') ? JSON.stringify(report) : report.body);
        return;
    }
    console.error('Usage: node scripts/swift-deps.js update-summary <old Package.resolved> <new Package.resolved>');
    console.error('       node scripts/swift-deps.js fork-report [--json]');
    process.exit(2);
}

if (require.main === module) {
    main().catch(error => {
        console.error(error.message);
        process.exit(1);
    });
}

module.exports = {
    githubRepo,
    parseResolved,
    diffPins,
    renderUpdateSummary,
    collectForks,
    renderForkReport,
    REPORT_MARKER,
    REPORT_TITLE,
};
