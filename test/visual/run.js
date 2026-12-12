// Visual-regression tests: compares what the current files draw with what a
// commit drew (the last one by default).
//
// Usage:
//   yarn test:visual                       # current files vs last commit
//   yarn test:visual --base=HEAD~3         # vs any commit, branch or tag
//   yarn test:visual -g l943               # other options are for Playwright
//
// The reference screenshots are not stored in git (77 PNGs, up to 30 MB more in
// the history at each visual change): they are taken here, with the code of the
// commit, the first time they are needed, and kept in test/visual/references/
// (ignored by git) until the commit or the tests change.

const { execFileSync, spawnSync } = require('child_process');
const crypto = require('crypto');
const fs     = require('fs');
const os     = require('os');
const path   = require('path');

const ROOT       = path.join(__dirname, '..', '..');
const REFERENCES = path.join(__dirname, 'references');
const PLAYWRIGHT = require.resolve('@playwright/test/cli');

const git = (...args) => execFileSync('git', args, { cwd: ROOT, maxBuffer: Infinity });

function playwright(args, env, stdio = 'inherit') {
  return spawnSync(process.execPath, [PLAYWRIGHT, 'test', '-c', __dirname, ...args], { cwd: ROOT, stdio, encoding: 'utf8', env: { ...process.env, ...env } });
}

// References depend on the commit, but also on the tests that take them
function cacheKey(sha) {
  const hash = crypto.createHash('sha1').update(require('@playwright/test/package.json').version);
  for (const file of ['harness.js', 'visual.spec.js', 'playwright.config.js', 'levels.json', 'depth_levels.json']) {
    hash.update(fs.readFileSync(path.join(__dirname, file)));
  }
  return `${sha.slice(0, 12)}-${hash.digest('hex').slice(0, 8)}`;
}

// Files of the commit needed to play a level. data/ is heavy (450 MB): the
// current one is used, unless it changed since the commit.
function checkout(sha, directory) {
  const extract = (...paths) => execFileSync('tar', ['-x', '-C', directory], { input: git('archive', sha, '--', ...paths) });

  extract('bin', 'lib', 'test/level_loader.html');

  if (spawnSync('git', ['diff', '--quiet', sha, '--', 'data'], { cwd: ROOT }).status === 0) {
    fs.symlinkSync(path.join(ROOT, 'data'), path.join(directory, 'data'));
  } else {
    extract('data');
  }

  fs.copyFileSync(path.join(ROOT, 'server.js'), path.join(directory, 'server.js'));
  fs.symlinkSync(path.join(ROOT, 'node_modules'), path.join(directory, 'node_modules'));
}

function takeReferences(sha, target) {
  const checkout_directory = fs.mkdtempSync(path.join(os.tmpdir(), 'xmoto-visual-'));
  const unfinished         = path.join(REFERENCES, 'unfinished');

  try {
    fs.rmSync(REFERENCES, { recursive: true, force: true }); // only the last ones are kept
    checkout(sha, checkout_directory);

    const { status, stdout, stderr } = playwright(['--update-snapshots=all', '--reporter=line'], { VISUAL_ROOT: checkout_directory, VISUAL_REFERENCES: unfinished }, 'pipe');
    if (status !== 0) {
      console.error(stdout, stderr);
      return false;
    }

    fs.renameSync(unfinished, target);
    return true;
  } finally {
    fs.rmSync(checkout_directory, { recursive: true, force: true }); // (doesn't follow the links)
  }
}

const args = process.argv.slice(2);
const base = (args.find((arg) => arg.startsWith('--base=')) || '--base=HEAD').slice('--base='.length);

let sha;
try {
  sha = git('rev-parse', '--verify', '--quiet', '--end-of-options', `${base}^{commit}`).toString().trim();
} catch (e) {
  console.error(`Unknown commit: ${base}`);
  process.exit(1);
}

const references = path.join(REFERENCES, cacheKey(sha));
const commit     = git('log', '-1', '--format=%h %s', sha).toString().trim();

if (!fs.existsSync(references)) {
  console.log(`Taking the reference screenshots with ${commit} (about 20 s)`);
  if (!takeReferences(sha, references)) {
    console.error(`Can't take the reference screenshots with ${commit}`);
    process.exit(1);
  }
}

console.log(`Comparing the current files with ${commit}`);
process.exit(playwright(args.filter((arg) => !arg.startsWith('--base=')), { VISUAL_REFERENCES: references }).status ?? 1);
