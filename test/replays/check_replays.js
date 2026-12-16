// World-record check: plays official X-Moto replays (.rpl) through the level
// rules of XMoto.js and compares what the level does with what the replay
// recorded in the original game.
//
// The bike of the player follows the replay (its states, 25 per second, are
// interpolated for the steps in between: ReplayBikePhysics with all_states)
// while the level is played normally: zones, entities, Lua script, events. The
// replay recorded the events of the level with their time (strawberries taken,
// messages, every Game.* action of the script) and the finish time: XMoto.js
// must give the same events at the same time, and the same finish time.
//
// Usage:
//   node test/replays/check_replays.js                     # ~/.local/share/xmoto/Replays
//   node test/replays/check_replays.js --dir=path/to/rpl   # another folder
//   node test/replays/check_replays.js --filter=1044910    # only these files
//   node test/replays/check_replays.js --verbose           # every difference
//
// Requires the dev server (node server.js → http://localhost:3001) and
// data/Levels/levels.json (node test/replays/build_levels_index.js).
// Writes the details in test/replays/report.txt.

const { chromium } = require('playwright');
const fs   = require('fs');
const os   = require('os');
const path = require('path');

const BASE     = process.env.XMOTO_URL || 'http://localhost:3001';
const PAGE_URL = BASE + '/test/level_loader.html';
const ROOT     = path.join(__dirname, '..', '..');

// The replay states are every 4 hundredths and their positions are rounded
// (8 bits around the frame): an event can be a step or two away from the
// original. Beyond this, it's a real difference.
const NEAR = 4;

function parseArgs() {
  const args = { dir: path.join(os.homedir(), '.local', 'share', 'xmoto', 'Replays'), filter: '', workers: 4, verbose: false, timeout: 60000 };
  for (const arg of process.argv.slice(2)) {
    const m = arg.match(/^--([^=]+)=(.*)$/);
    if (m) args[m[1]] = /^\d+$/.test(m[2]) ? Number(m[2]) : m[2];
    else if (arg.startsWith('--')) args[arg.slice(2)] = true;
  }
  return args;
}

// What identifies an event (its type and the object or text it is about)
// (SetPlayersPosition: the type of SetPlayerPosition before X-Moto 0.3.0)
function eventKey(e) {
  // (the messages are compared without their text: they are translated in the
  // language of the player)
  const type = e.type === 'SetPlayersPosition' ? 'SetPlayerPosition' : e.type;
  if (type === 'Message') return type;
  return [type, e.id ?? e.name ?? ''].join(' ');
}

const VALUES = ['x', 'y', 'angle', 'radius', 'zoom', 'speed', 'volume', 'period', 'start', 'end', 'torque', 'time'];

function sameValues(a, b) {
  for (const k of VALUES) {
    if (k === 'time' && a.type !== 'PenaltyTime') continue;
    if (a[k] === undefined || b[k] === undefined) continue;
    const x = Number(a[k]), y = Number(b[k]);
    if (Math.abs(x - y) > 1e-3 * Math.max(1, Math.abs(x))) return false;
  }
  if (a.right !== undefined && b.right !== undefined && !!a.right !== !!b.right) return false;
  return true;
}

// Pairs the events of the replay with those of XMoto.js (same key and values,
// closest time)
function compareEvents(original, ours) {
  const used = new Array(ours.length).fill(false);
  const pairs = [], missing = [];

  for (const e of original) {
    let best = -1;
    for (let i = 0; i < ours.length; i++) {
      if (used[i] || eventKey(ours[i]) !== eventKey(e) || !sameValues(e, ours[i])) continue;
      if (best === -1 || Math.abs(ours[i].time - e.time) < Math.abs(ours[best].time - e.time)) best = i;
    }
    if (best === -1) missing.push(e);
    else { used[best] = true; pairs.push({ original: e, ours: ours[best], diff: ours[best].time - e.time }); }
  }
  // then, the same events a step or two away whose values differ: values
  // computed from the position or the speed of the bike (the positions of a
  // replay are only precise to a few millimeters)
  const stillMissing = [], approx = [];
  for (const e of missing) {
    let best = -1;
    for (let i = 0; i < ours.length; i++) {
      if (used[i] || eventKey(ours[i]) !== eventKey(e) || Math.abs(ours[i].time - e.time) > NEAR) continue;
      if (best === -1 || Math.abs(ours[i].time - e.time) < Math.abs(ours[best].time - e.time)) best = i;
    }
    if (best === -1) stillMissing.push(e);
    else { used[best] = true; approx.push({ original: e, ours: ours[best], diff: ours[best].time - e.time }); }
  }

  // and an event repeated once more or once less (ex. each step while the
  // bike is in a zone, when it leaves the zone a step earlier or later)
  const near = (e, list) => list.some((o) => eventKey(o) === eventKey(e) && o !== e && Math.abs(o.time - e.time) <= NEAR);
  const extraAll = ours.filter((_, i) => !used[i]);
  const repeated = stillMissing.filter((e) => near(e, ours)).concat(extraAll.filter((e) => near(e, original)));
  return {
    pairs,
    approx,
    repeated,
    missing: stillMissing.filter((e) => !near(e, ours)),
    extra:   extraAll.filter((e) => !near(e, original)),
  };
}

function describe(e) {
  const values = Object.keys(e).filter((k) => !['time', 'type'].includes(k) && e[k] !== undefined)
    .map((k) => `${k}=${typeof e[k] === 'number' ? Math.round(e[k] * 1000) / 1000 : JSON.stringify(e[k])}`);
  return `${(e.time / 100).toFixed(2)}s ${e.type}${values.length ? ' ' + values.join(' ') : ''}`;
}

async function main() {
  const args   = parseArgs();
  const levels = JSON.parse(fs.readFileSync(path.join(ROOT, 'data', 'Levels', 'levels.json'), 'utf8'));
  let files    = fs.readdirSync(args.dir).filter((f) => f.endsWith('.rpl')).sort();
  if (args.filter) files = files.filter((f) => f.includes(args.filter));
  if (!files.length) { console.error(`No .rpl file in ${args.dir}`); process.exit(2); }

  console.log(`Checking ${files.length} replays of ${args.dir}`);

  const browser = await chromium.launch({ headless: true, args: ['--use-gl=angle', '--use-angle=swiftshader', '--ignore-gpu-blocklist'] });
  const results = [];
  let cursor = 0;

  async function worker() {
    const context = await browser.newContext();
    const page    = await context.newPage();
    let file;
    while ((file = files[cursor++]) !== undefined) {
      const bytes = fs.readFileSync(path.join(args.dir, file));
      const levelId = bytes.toString('latin1', 6, 6 + bytes[5]); // header: version, endianness, level id
      const level = levels[levelId];
      if (!level) { results.push({ file, levelId, error: 'level not found' }); continue; }

      let res;
      try {
        await page.goto(PAGE_URL, { waitUntil: 'load', timeout: 30000 });
        res = await page.evaluate(([f, b, t]) => window.checkReplayForTest(f, b, t), [level, bytes.toString('base64'), args.timeout]);
      } catch (e) {
        res = { error: 'harness: ' + (e.message || e) };
      }
      results.push(Object.assign({ file, level, levelId }, res));
      report(results[results.length - 1], args);
    }
    await context.close();
  }

  await Promise.all(Array.from({ length: Math.max(1, args.workers) }, worker));
  await browser.close();

  // summary
  results.sort((a, b) => a.file.localeCompare(b.file));
  const ok      = results.filter((r) => r.status === 'same');
  const near    = results.filter((r) => r.status === 'near');
  const keys    = results.filter((r) => r.status === 'keys');
  const differ  = results.filter((r) => r.status === 'different');
  const failed  = results.filter((r) => r.error);
  const lines   = results.map((r) => r.text).filter(Boolean);
  fs.writeFileSync(path.join(__dirname, 'report.txt'), lines.join('\n') + '\n');

  console.log(`\nDone. ${results.length} replays: ${ok.length} identical, ${near.length} within ${NEAR / 100}s, ` +
    `${keys.length} with keys (not checkable), ${differ.length} different, ${failed.length} failed`);
  console.log('Details in test/replays/report.txt');
  process.exit(differ.length || failed.length ? 1 : 0);
}

function report(r, args) {
  if (r.error) {
    r.text = `✗ ${r.file} (${r.levelId}): ${r.error}`;
    console.log(r.text);
    return;
  }

  const rp   = r.replay;
  // (the entities destroyed by the check are reported apart)
  const isForced = (e) => e.type === 'EntityDestroyed' && (r.forced || []).some((f) => f.id === e.id && f.time === e.time);
  const cmp  = compareEvents(rp.events.filter((e) => !isForced(e)), r.recorded);
  const diffs = cmp.pairs.map((p) => Math.abs(p.diff));
  const exact = diffs.filter((d) => d === 0).length;
  const close = diffs.filter((d) => d > 0 && d <= NEAR).length;
  const far   = cmp.pairs.filter((p) => Math.abs(p.diff) > NEAR);

  let end;
  if (rp.finished) {
    end = r.finished ? r.end_time - rp.finish_time : null;
  } else {
    end = r.finished ? 'won' : 0;
  }

  const endOk   = end === 0;
  const endNear = typeof end === 'number' && Math.abs(end) <= NEAR;
  const eventsSame = cmp.missing.length === 0 && cmp.extra.length === 0 && far.length === 0;
  const fuzzy = cmp.approx.length + cmp.repeated.length;

  // the keys pressed are not in the replays: what the script does with them
  // (Game.SetKeyHook) can't be checked
  // a strawberry missed by less than 1cm: the precision of the positions of the replay
  const PRECISION = 0.01;
  const forced = r.forced || [];
  const missedBy = (e) => e.gap !== undefined && e.gap !== null && e.gap <= PRECISION;
  r.status = forced.some((e) => !missedBy(e)) ? (r.keyHooks ? 'keys' : 'different')
           : forced.length && (endOk || endNear) && eventsSame ? 'near'
           : forced.length ? (r.keyHooks ? 'keys' : 'different')
           : endOk && eventsSame && close === 0 && fuzzy === 0 ? 'same'
           : (endOk || endNear) && eventsSame ? 'near'
           : r.keyHooks && (endOk || endNear || !rp.finished) ? 'keys'
           : 'different';

  const mark = { same: '✓', near: '≈', keys: '⌨', different: '✗' }[r.status];
  const finish = rp.finished ? `${(rp.finish_time / 100).toFixed(2)}s` : 'unfinished';
  const endText = !rp.finished ? (r.finished ? 'XMoto.js wins' : 'not finished either')
                : end === null ? (r.dead ? 'XMoto.js: dead' : 'XMoto.js: not finished')
                : end === 0 ? 'same finish' : `finish ${end > 0 ? '+' : ''}${end / 100}s`;

  const lines = [`${mark} ${r.file} ${r.levelId} (${r.level}) by ${rp.player}, ${finish}: ${endText}, ` +
    `events ${exact}/${rp.events.length} same time` + (close ? `, ${close} within ${NEAR / 100}s` : '') +
    (far.length ? `, ${far.length} later/earlier` : '') + (cmp.missing.length ? `, ${cmp.missing.length} missing` : '') +
    (cmp.extra.length ? `, ${cmp.extra.length} extra` : '') +
    (cmp.approx.length ? `, ${cmp.approx.length} with close values` : '') +
    (cmp.repeated.length ? `, ${cmp.repeated.length} repeated once more/less` : '') +
    (forced.length ? `, ${forced.length} destroyed by the check (not by the level)` : '') +
    (r.status === 'keys' ? ' (the script uses keys: not checkable)' : '')];
  for (const e of forced) {
    const gap = e.gap === undefined || e.gap === null ? '' : missedBy(e) ? ` (missed by ${Math.round(e.gap * 1000)}mm: the precision of the replay)` : ` (${Math.round(e.gap * 1000)}mm away)`;
    lines.push(`    not destroyed: ${describe(Object.assign({}, e, { gap: undefined }))}${gap}`);
  }

  if (r.status !== 'same' || args.verbose) {
    const max = args.verbose ? Infinity : 6;
    for (const p of far.slice(0, max))          lines.push(`    time ${p.diff > 0 ? '+' : ''}${p.diff / 100}s: ${describe(p.original)}`);
    for (const e of cmp.missing.slice(0, max))  lines.push(`    missing: ${describe(e)}`);
    for (const e of cmp.extra.slice(0, max))    lines.push(`    extra:   ${describe(e)}`);
    if (args.verbose) {
      for (const p of cmp.approx) lines.push(`    values: ${describe(p.original)}  ≠  ${describe(p.ours)}`);
      for (const e of cmp.repeated) lines.push(`    repeated: ${describe(e)}`);
    }
    if (args.verbose) for (const p of cmp.pairs.filter((p) => p.diff !== 0 && Math.abs(p.diff) <= NEAR)) lines.push(`    time ${p.diff > 0 ? '+' : ''}${p.diff / 100}s: ${describe(p.original)}`);
  }
  for (const e of r.scriptErrors || []) lines.push(`    script: ${e}`);

  r.text = lines.join('\n');
  console.log(r.text);
}

main().catch((e) => { console.error(e); process.exit(1); });
