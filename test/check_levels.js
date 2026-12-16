// Loads every level (data/Levels/*.lvl) through the real game in headless Chromium
// and reports which ones fail to load (throw / reject during parse, init or the
// first frames of the update loop).
//
// Usage:
//   node test/check_levels.js                 # all levels, 6 workers
//   node test/check_levels.js --workers=8
//   node test/check_levels.js --limit=50      # quick subset (first 50)
//   node test/check_levels.js --filter=l101   # only files whose name contains "l101"
//   node test/check_levels.js --timeout=30000 # per-level timeout (ms)
//   node test/check_levels.js --steps=3000    # then run 3000 physics steps (30s, no input)
//                                             # and report the errors of the Lua scripts
//   node test/check_levels.js --scripted      # only the levels with a script
//   node test/check_levels.js --recycle=1     # a fresh page for each level
//
// The biggest levels go first, and each worker loads its levels in the same
// page (loaded again every 50 levels and after an error).
//
// Requires the dev server running (node server.js → http://localhost:3001).
// Prints a summary to stdout and writes the failing levels to test/failing_levels.txt
// and levels that loaded but logged warnings to test/warning_levels.txt.

const { chromium } = require('playwright');
const fs      = require('fs');
const path    = require('path');
const readline = require('readline');

const BASE     = process.env.XMOTO_URL || 'http://localhost:3001';
const PAGE_URL = BASE + '/test/level_loader.html';

function parseArgs() {
  const args = { workers: 6, limit: 0, timeout: 20000, filter: '', steps: 0, scripted: false };
  for (const arg of process.argv.slice(2)) {
    const m = arg.match(/^--([^=]+)=(.*)$/);
    if (m) args[m[1]] = /^\d+$/.test(m[2]) ? Number(m[2]) : m[2];
    else if (arg.startsWith('--')) args[arg.slice(2)] = true;
  }
  return args;
}

async function main() {
  const args = parseArgs();

  const levelsDir = path.join(__dirname, '..', 'data', 'Levels');
  let files = fs.readdirSync(levelsDir).filter((f) => f.endsWith('.lvl')).sort();
  if (args.filter) files = files.filter((f) => f.includes(args.filter));
  if (args.scripted) files = files.filter((f) => /<script/.test(fs.readFileSync(path.join(levelsDir, f), 'latin1')));
  if (args.limit)  files = files.slice(0, args.limit);
  // the biggest levels first (the longest to load): no long one left alone at the end
  const sizes = new Map(files.map((f) => [f, fs.statSync(path.join(levelsDir, f)).size]));
  const queue = files.slice().sort((a, b) => sizes.get(b) - sizes.get(a));

  if (files.length === 0) { console.error('No level files matched.'); process.exit(2); }

  console.log(`Checking ${files.length} levels with ${args.workers} worker(s) via ${PAGE_URL}`);

  // a browser for each worker: the pages of a browser share its GPU process
  // (WebGL rendered by the CPU, SwiftShader), it would be the bottleneck
  const launch = () => chromium.launch({ headless: true, args: ['--use-gl=angle', '--use-angle=swiftshader', '--ignore-gpu-blocklist'] });

  const results = [];
  let cursor = 0, done = 0;
  const nextFile = () => (cursor < queue.length ? queue[cursor++] : null);

  // Hard ceiling so a wedged/crashed page (where the in-page timer can't fire and
  // page.evaluate never resolves) can't stall the whole run.
  const HARD_TIMEOUT = args.timeout + 10000;
  const withTimeout = (promise, ms) =>
    Promise.race([
      promise,
      new Promise((_, reject) => setTimeout(() => reject(new Error(`hard timeout after ${ms}ms`)), ms)),
    ]);

  // Keep the "… done/total" progress on its own line at the bottom instead of
  // interleaved with ✗/⚠ lines, so a scrolling log of errors stays readable.
  const isTTY = process.stdout.isTTY;
  const clearProgressLine = () => {
    if (!isTTY) return;
    readline.clearLine(process.stdout, 0);
    readline.cursorTo(process.stdout, 0);
  };
  const renderProgress = () => {
    const line = `  … ${done}/${files.length}`;
    if (isTTY) {
      clearProgressLine();
      process.stdout.write(line);
    } else if (done % 100 === 0) {
      console.log(line);
    }
  };
  const logLine = (text) => {
    clearProgressLine();
    console.log(text);
    renderProgress();
  };

  // The levels are loaded one after the other in the same page (the scripts,
  // themes and textures stay loaded): the page is loaded again every
  // RECYCLE levels (each level has its own renderer: the old ones pile up)
  // and after an error
  const RECYCLE = args.recycle || 50;

  async function worker() {
    const browser = await launch();
    let context = await browser.newContext();
    let page    = await context.newPage();
    let loaded  = Infinity; // levels loaded in the page since it was loaded

    const loadOne = async (file) => {
      if (loaded >= RECYCLE) {
        await page.goto(PAGE_URL, { waitUntil: 'load', timeout: 30000 });
        loaded = 0;
      }
      loaded++;
      return page.evaluate(([f, t, s]) => window.loadLevelForTest(f, t, s), [file, args.timeout, args.steps]);
    };

    let file;
    while ((file = nextFile()) !== null) {
      let res;
      try {
        res = await withTimeout(loadOne(file), HARD_TIMEOUT);
      } catch (e) {
        res = { ok: false, error: 'harness: ' + (e.message || String(e)) };
        // The page may be wedged (renderer/GPU crash); recreate it so the worker continues.
        try { await context.close(); } catch (_) {}
        context = await browser.newContext();
        page    = await context.newPage();
        loaded  = Infinity;
      }
      if (!res.ok) loaded = Infinity; // (a fresh page for the next one)

      results.push(Object.assign({ file }, res));
      done++;
      if (res.scriptErrors && res.scriptErrors.length) {
        logLine(`  ✗ ${file}  (script)\n` + res.scriptErrors.map((w) => `    - ${w}`).join('\n'));
      }
      if (!res.ok) {
        logLine(`  ✗ ${file}  —  ${res.error}`);
      } else if (res.warnings && res.warnings.length) {
        logLine(`  ⚠ ${file}\n` + res.warnings.map((w) => `    - ${w}`).join('\n'));
      } else {
        renderProgress();
      }
    }

    await context.close();
    await browser.close();
  }

  await Promise.all(Array.from({ length: Math.max(1, args.workers) }, worker));

  results.sort((a, b) => a.file.localeCompare(b.file));
  const failures = results.filter((r) => !r.ok);
  const warned   = results.filter((r) => r.ok && r.warnings && r.warnings.length);
  const scripted = results.filter((r) => r.scripted);
  const script_failures = results.filter((r) => r.scriptErrors && r.scriptErrors.length);

  fs.writeFileSync(
    path.join(__dirname, 'script_errors.txt'),
    script_failures.map((r) => `${r.file}\t${r.scriptErrors.join(' | ')}`).join('\n') + (script_failures.length ? '\n' : '')
  );

  fs.writeFileSync(
    path.join(__dirname, 'failing_levels.txt'),
    failures.map((r) => `${r.file}\t${r.error}`).join('\n') + (failures.length ? '\n' : '')
  );
  fs.writeFileSync(
    path.join(__dirname, 'warning_levels.txt'),
    warned.map((r) => `${r.file}\t${r.warnings.join(' | ')}`).join('\n') + (warned.length ? '\n' : '')
  );

  clearProgressLine();
  console.log(`\nDone. ${results.length} checked — ${failures.length} failed, ${warned.length} loaded with warnings.`);
  if (scripted.length) console.log(`Scripts: ${scripted.length} levels with a script, ${script_failures.length} with script errors (test/script_errors.txt)`);
  console.log('Failures written to test/failing_levels.txt');
  console.log('Warnings written to test/warning_levels.txt');
  process.exit(failures.length ? 1 : 0);
}

main().catch((e) => { console.error(e); process.exit(2); });
