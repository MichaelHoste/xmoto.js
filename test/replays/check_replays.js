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
//   node test/replays/check_replays.js --recycle=1         # a fresh page for each replay
//   node test/replays/check_replays.js --slowest=10        # and the 10 slowest replays
//
// The longest replays go first, and each worker plays its replays in the same
// page (loaded again every 50 replays and after an error).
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
  const args = { dir: path.join(os.homedir(), '.local', 'share', 'xmoto', 'Replays'), filter: '', workers: 6, verbose: false, timeout: 60000 };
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

const VALUES = ['x', 'y', 'angle', 'radius', 'zoom', 'speed', 'volume', 'period', 'start', 'end', 'torque', 'penalty'];

function sameValues(a, b) {
  for (const k of VALUES) {
    if (a[k] === undefined || b[k] === undefined) continue;
    const x = Number(a[k]), y = Number(b[k]);
    if (Math.abs(x - y) > 1e-3 * Math.max(1, Math.abs(x))) return false;
  }
  if (a.right !== undefined && b.right !== undefined && !!a.right !== !!b.right) return false;
  return true;
}

// Pairs the events of the replay with those of XMoto.js: the same event
// (key and values) at the closest time within NEAR, then the same key within
// NEAR with other values (values computed from the position or the speed of
// the bike: the positions of a replay are only precise to a few millimeters,
// its angles to 8 bits), then the same event at any time (later/earlier)
function compareEvents(original, ours) {
  const used = new Array(ours.length).fill(false);

  // indices of the events of a list by key, in the order of their times
  // (the lists can have tens of thousands of events: no comparison of each
  // event with all the others)
  const index = (list, keyOf) => {
    const map = new Map();
    list.forEach((e, i) => {
      const k = keyOf(e);
      if (!map.has(k)) map.set(k, []);
      map.get(k).push(i);
    });
    for (const ids of map.values()) ids.sort((a, b) => list[a].time - list[b].time);
    return map;
  };
  // first position in ids (sorted by time) of an event at time >= t
  const lowerBound = (list, ids, t) => {
    let lo = 0, hi = ids.length;
    while (lo < hi) { const mid = (lo + hi) >> 1; if (list[ids[mid]].time < t) lo = mid + 1; else hi = mid; }
    return lo;
  };
  const byKey = index(ours, eventKey);

  // the unused event of ours with this key, within maxDt, closest in time, that passes the test
  const closestNear = (e, maxDt, test) => {
    const ids = byKey.get(eventKey(e)) || [];
    let best = -1;
    for (let j = lowerBound(ours, ids, e.time - maxDt); j < ids.length && ours[ids[j]].time <= e.time + maxDt; j++) {
      const i = ids[j];
      if (used[i] || !test(ours[i])) continue;
      if (best === -1 || Math.abs(ours[i].time - e.time) < Math.abs(ours[best].time - e.time)) best = i;
    }
    return best;
  };

  // the same event (key and values) at any time: buckets of the same key and
  // rounded values (then sameValues), the used ones skipped (next/previous
  // unused position in the bucket, path compression)
  const rounded = (x) => (Math.abs(x) <= 1 ? Math.round(x * 1000) / 1000 : Number(x.toPrecision(4)));
  // (like sameValues, only the values that both lists have for this key: ex.
  // EntityDestroyed has x, y, size in the replays, taken in XMoto.js)
  const fieldsOf = (list) => {
    const map = new Map();
    for (const e of list) {
      const k = eventKey(e);
      if (!map.has(k)) map.set(k, new Set());
      for (const f of VALUES.concat(['right'])) if (e[f] !== undefined && e[f] !== null) map.get(k).add(f);
    }
    return map;
  };
  const oursFields = fieldsOf(ours), originalFields = fieldsOf(original);
  const common = new Map();
  for (const [k, set] of oursFields) common.set(k, [...set].filter((f) => originalFields.has(k) && originalFields.get(k).has(f)));
  const signature = (e) => {
    const k = eventKey(e);
    return k + '|' + (common.get(k) || []).map((f) => (e[f] === undefined || e[f] === null ? '' : f === 'right' ? !!e[f] : rounded(Number(e[f])))).join('|');
  };
  const buckets = index(ours, signature);
  const skips = new Map(); // signature => { right: [], left: [] }
  const skipsOf = (sig, n) => {
    if (!skips.has(sig)) skips.set(sig, { right: Array.from({ length: n + 1 }, (_, j) => j), left: Array.from({ length: n + 1 }, (_, j) => j) });
    return skips.get(sig);
  };
  const find = (arr, j) => { let r = j; while (arr[r] !== r) r = arr[r]; while (arr[j] !== r) { const n = arr[j]; arr[j] = r; j = n; } return r; };
  const closestAnyTime = (e) => {
    const sig = signature(e), ids = buckets.get(sig);
    if (!ids) return -1;
    const sk = skipsOf(sig, ids.length); // right: positions 0..n (n: none), left: positions shifted by 1 (0: none)
    const pos = lowerBound(ours, ids, e.time);
    let r = find(sk.right, pos), l = find(sk.left, pos) - 1; // (left[j] covers position j - 1)
    while (r < ids.length || l >= 0) {
      const dr = r < ids.length ? ours[ids[r]].time - e.time : Infinity;
      const dl = l >= 0 ? e.time - ours[ids[l]].time : Infinity;
      const j = dr <= dl ? r : l;
      const taken = used[ids[j]]; // (used by the passes within NEAR)
      if (taken || sameValues(e, ours[ids[j]])) {
        sk.right[j] = j + 1; sk.left[j + 1] = j; // (position j used)
        if (!taken) return ids[j];
        if (j === r) r = find(sk.right, r); else l = find(sk.left, l + 1) - 1;
        continue;
      }
      if (j === r) r = find(sk.right, r + 1); else l = find(sk.left, l) - 1;
    }
    return -1;
  };

  const pairs = [], approx = [], stillMissing = [];
  let rest = [];
  for (const e of original) { // the same event at the closest time, within NEAR
    const i = closestNear(e, NEAR, (o) => sameValues(e, o));
    if (i === -1) rest.push(e); else { used[i] = true; pairs.push({ original: e, ours: ours[i], diff: ours[i].time - e.time }); }
  }
  const rest2 = [];
  for (const e of rest) { // the same key within NEAR (other values)
    const i = closestNear(e, NEAR, () => true);
    if (i === -1) rest2.push(e); else { used[i] = true; approx.push({ original: e, ours: ours[i], diff: ours[i].time - e.time }); }
  }
  for (const e of rest2) { // the same event at any time (later/earlier)
    const i = closestAnyTime(e);
    if (i === -1) stillMissing.push(e); else { used[i] = true; pairs.push({ original: e, ours: ours[i], diff: ours[i].time - e.time }); }
  }

  // and an event repeated once more or once less (ex. each step while the
  // bike is in a zone, when it leaves the zone a step earlier or later)
  const byKeyOriginal = index(original, eventKey);
  const nearIn = (e, list, map) => {
    const ids = map.get(eventKey(e)) || [];
    for (let j = lowerBound(list, ids, e.time - NEAR); j < ids.length && list[ids[j]].time <= e.time + NEAR; j++) if (list[ids[j]] !== e) return true;
    return false;
  };
  const extraAll = ours.filter((_, i) => !used[i]);
  const repeated = stillMissing.filter((e) => nearIn(e, ours, byKey)).concat(extraAll.filter((e) => nearIn(e, original, byKeyOriginal)));
  return {
    pairs,
    approx,
    repeated,
    missing: stillMissing.filter((e) => !nearIn(e, ours, byKey)),
    extra:   extraAll.filter((e) => !nearIn(e, original, byKeyOriginal)),
  };
}

function describe(e) {
  const values = Object.keys(e).filter((k) => !['time', 'type', 'gap', 'wheels_gap', 'rider_gap'].includes(k) && e[k] !== undefined && e[k] !== null)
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

  // a browser for each worker: the pages of a browser share its GPU process
  // (WebGL rendered by the CPU, SwiftShader), it would be the bottleneck
  const launch = () => chromium.launch({ headless: true, args: ['--use-gl=angle', '--use-angle=swiftshader', '--ignore-gpu-blocklist'] });
  const results = [];
  let cursor = 0;

  // the longest replays first (the biggest files): no long one left alone at the end
  const queue = files.slice().sort((a, b) => fs.statSync(path.join(args.dir, b)).size - fs.statSync(path.join(args.dir, a)).size);

  // The replays are played one after the other in the same page (the scripts,
  // themes and textures stay loaded): the page is loaded again every RECYCLE
  // replays (each level has its own renderer: the old ones pile up) and after
  // an error
  const RECYCLE = args.recycle || 50;

  async function worker() {
    const browser = await launch();
    let context = await browser.newContext();
    let page    = await context.newPage();
    let loaded  = Infinity; // replays played in the page since it was loaded
    let file;
    while ((file = queue[cursor++]) !== undefined) {
      const bytes = fs.readFileSync(path.join(args.dir, file));
      const levelId = bytes.toString('latin1', 6, 6 + bytes[5]); // header: version, endianness, level id
      const level = levels[levelId];
      if (!level) { results.push({ file, levelId, error: 'level not found' }); continue; }

      let res;
      const started = Date.now();
      try {
        if (loaded >= RECYCLE) {
          await page.goto(PAGE_URL, { waitUntil: 'load', timeout: 30000 });
          loaded = 0;
        }
        loaded++;
        res = await page.evaluate(([f, b, t]) => window.checkReplayForTest(f, b, t), [level, bytes.toString('base64'), args.timeout]);
      } catch (e) {
        res = { error: 'harness: ' + (e.message || e) };
      }
      if (res.error) { // (a fresh page for the next one)
        try { await context.close(); } catch (_) {}
        context = await browser.newContext();
        page    = await context.newPage();
        loaded  = Infinity;
      }
      results.push(Object.assign({ file, level, levelId, ms: Date.now() - started }, res));
      report(results[results.length - 1], args);
    }
    await context.close();
    await browser.close();
  }

  await Promise.all(Array.from({ length: Math.max(1, args.workers) }, worker));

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
    `${keys.length} not checkable (keys, wheels, random), ${differ.length} different, ${failed.length} failed`);
  console.log('Details in test/replays/report.txt');
  if (args.slowest) {
    console.log(`\nThe ${args.slowest} slowest:`);
    for (const r of results.slice().sort((a, b) => b.ms - a.ms).slice(0, args.slowest)) {
      const length = r.replay ? `${(r.replay.finish_time / 100).toFixed(2)}s, ${r.replay.events.length} events` : '';
      console.log(`  ${(r.ms / 1000).toFixed(1)}s  ${r.file} ${r.levelId || ''} (${r.level || ''}) ${length}`);
    }
  }
  process.exit(differ.length || failed.length ? 1 : 0);
}

// The precision of the positions of the replays: 99.9% of the positions of
// the wheels and of the rider rebuilt from a replay (25 states per second,
// 8-bit positions around the frame) are closer than 4cm to the real ones
// (test/replays/check_precision.js: our physics recorded like X-Moto does;
// median 3mm, the largest errors are when the wheels hit the ground)
const PRECISION = 0.04;
const known = (g) => g !== undefined && g !== null;
// not touched, but closer than the precision
function missedWithin(wheels, rider) {
  return (known(wheels) && wheels <= PRECISION) || (known(rider) && rider <= PRECISION);
}
// touched, but not deeper than the precision
function touchedWithin(wheels, rider) {
  return (!known(wheels) || wheels >= -PRECISION) && (!known(rider) || rider >= -PRECISION);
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
  // (and the strawberries taken by the check, a few steps after the original)
  const byCheck = (e) => e.type === 'EntityDestroyed' && (r.forced || []).some((f) => f.id === e.id && e.time >= f.time && e.time <= f.time + 6);
  const cmp  = compareEvents(rp.events.filter((e) => !isForced(e)), r.recorded.filter((e) => !byCheck(e)));
  // a strawberry taken earlier or later than the original, but by a touch
  // within the precision of the replay (the bike skims it): precision
  const skimmed = (p) => {
    if (p.original.type !== 'EntityDestroyed' || !p.ours.taken) return false;
    if (p.diff < 0) { // taken earlier: by a touch not deeper than the precision
      const t = (r.touches || []).find((t) => t.id === p.ours.id && Math.abs(t.time - p.ours.time) <= 1);
      return !!t && touchedWithin(t.wheels_gap, t.rider_gap);
    }
    // taken later: the bike was as close as the precision when the original took it
    const o = (r.originalGaps || []).find((g) => g.id === p.original.id && g.time === p.original.time);
    return !!o && missedWithin(o.wheels_gap, o.rider_gap);
  };
  cmp.skimmed = cmp.pairs.filter((p) => Math.abs(p.diff) > NEAR && skimmed(p));
  cmp.pairs   = cmp.pairs.filter((p) => !(Math.abs(p.diff) > NEAR && skimmed(p)));
  cmp.approx  = cmp.approx.concat(cmp.skimmed);

  // an event of a zone entered or left at another step than the original,
  // while the bike skims the edge of a zone (closer than the precision of the
  // replay): precision
  // (or while the positions are guessed: direction change, just before a
  // teleportation; 4 hundredths between 2 states of the replay)
  // (tables by time: there can be tens of thousands of events and of runs)
  const table = (runs, margin) => {
    const set = new Set();
    for (const g of runs || []) for (let t = g.start - margin; t <= g.end + margin; t++) set.add(t);
    return set;
  };
  const guessedTimes = table(r.guessedRuns, NEAR), edgeTimes = table(r.zoneRuns, 1);
  const guessedAt = (t) => guessedTimes.has(t);
  // (or the events of the script of a strawberry taken by the check, missed
  // within the precision of the replay)
  const byForced = (t) => (r.forced || []).some((f) => f.forced_at === t && missedWithin(f.wheels_gap, f.rider_gap));
  const onEdge = (t) => edgeTimes.has(t) || guessedAt(t) || byForced(t);
  cmp.edge    = cmp.missing.filter((e) => onEdge(e.time)).concat(cmp.extra.filter((e) => onEdge(e.time)))
                   .concat(cmp.pairs.filter((p) => Math.abs(p.diff) > NEAR && (onEdge(p.original.time) || onEdge(p.ours.time))).map((p) => p.original));
  cmp.missing = cmp.missing.filter((e) => !onEdge(e.time));
  cmp.extra   = cmp.extra.filter((e) => !onEdge(e.time));
  cmp.pairs   = cmp.pairs.filter((p) => !(Math.abs(p.diff) > NEAR && (onEdge(p.original.time) || onEdge(p.ours.time))));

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
  const fuzzy = cmp.approx.length + cmp.repeated.length + cmp.edge.length;

  // Precision of the replays: a strawberry missed by less than the
  // precision, a wrecker touched by less than the precision where the
  // original didn't die (the record holders often skim the wreckers), the
  // flower missed by less than the precision
  const forced   = r.forced || [];
  const missedBy = (e) => missedWithin(e.wheels_gap, e.rider_gap);
  const grazes   = (r.grazes || []).map((g) => Object.assign({}, g, { depth: Math.max(0, ...g.wreckers.map((w) => -w.gap)) }));
  // (the original finished, XMoto.js didn't: by how much the bike missed the flower)
  // (or the bike skims the edge of a zone at the finish time: a zone that wins, Game.WinPlayer)
  const missedFlower = rp.finished && !r.finished && !r.dead && ((r.endGap !== null && r.endGap !== undefined && r.endGap <= PRECISION) || onEdge(rp.finish_time));
  // (finished at another time, during a direction change: guessed positions)
  const endGuessed = rp.finished && r.finished && (guessedAt(r.end_time) || guessedAt(rp.finish_time));
  const endFine  = endOk || endNear || missedFlower || endGuessed;
  // (during a direction change or just before a teleportation, the positions
  // of the rider are guessed: a wrecker touched then is within the precision)
  const real     = forced.some((e) => !missedBy(e)) || grazes.some((g) => g.depth > PRECISION && !g.guessed) || !endFine || !eventsSame;

  // the keys pressed are not in the replays: what the script does with them
  // (Game.SetKeyHook) can't be checked
  // (nor whether the wheels touch the level: OnWheel1Touchs, OnWheel2Touchs)
  // (nor the random numbers of the script: math.random, seeded at random by X-Moto)
  const unknown  = r.keyHooks ? 'keys' : r.wheelHooks ? 'the contacts of the wheels' : r.random ? 'random numbers' : null;
  r.status = real ? (unknown ? 'keys' : 'different')
           : endOk && close === 0 && fuzzy === 0 && !forced.length && !grazes.length ? 'same'
           : 'near';

  const mark = { same: '✓', near: '≈', keys: '⌨', different: '✗' }[r.status];
  const finish = rp.finished ? `${(rp.finish_time / 100).toFixed(2)}s` : 'unfinished';
  const endText = !rp.finished ? (r.finished ? 'XMoto.js wins' : 'not finished either')
                : end === null ? (r.dead ? 'XMoto.js: dead' : missedFlower ? (r.endGap !== null && r.endGap !== undefined && r.endGap <= PRECISION ? `XMoto.js missed the flower by ${Math.round(r.endGap * 1000)}mm (the precision of the replay)` : 'XMoto.js missed the zone that wins (at its edge: the precision of the replay)') : 'XMoto.js: not finished' + (r.endGap !== null && r.endGap !== undefined ? ` (${Math.round(r.endGap * 1000)}mm from the flower)` : ''))
                : end === 0 ? 'same finish' : `finish ${end > 0 ? '+' : ''}${end / 100}s` + (endGuessed && !endNear ? ' (during a direction change: guessed positions)' : '');

  const lines = [`${mark} ${r.file} ${r.levelId} (${r.level}) by ${rp.player}, ${finish}: ${endText}, ` +
    `events ${exact}/${rp.events.length} same time` + (close ? `, ${close} within ${NEAR / 100}s` : '') +
    (far.length ? `, ${far.length} later/earlier` : '') + (cmp.missing.length ? `, ${cmp.missing.length} missing` : '') +
    (cmp.extra.length ? `, ${cmp.extra.length} extra` : '') +
    (cmp.approx.length > cmp.skimmed.length ? `, ${cmp.approx.length - cmp.skimmed.length} with close values` : '') +
    (cmp.skimmed.length ? `, ${cmp.skimmed.length} strawberr${cmp.skimmed.length > 1 ? 'ies' : 'y'} skimmed (taken at another time: the precision of the replay)` : '') +
    (cmp.repeated.length ? `, ${cmp.repeated.length} repeated once more/less` : '') +
    (cmp.edge.length ? `, ${cmp.edge.length} at the edge of a zone or during a direction change (the precision of the replay)` : '') +
    (forced.length ? `, ${forced.length} destroyed by the check (not by the level)` : '') +
    (r.status === 'keys' ? ` (the script uses ${unknown}: not checkable)` : '')];
  for (const e of forced) {
    const g   = Math.min(known(e.wheels_gap) ? e.wheels_gap : Infinity, known(e.rider_gap) ? e.rider_gap : Infinity);
    const gap = !isFinite(g) ? '' : missedBy(e) ? ` (missed by ${Math.round(g * 1000)}mm: the precision of the replay)` : ` (${Math.round(g * 1000)}mm away)`;
    lines.push(`    not destroyed: ${describe(Object.assign({}, e, { gap: undefined, wheels_gap: undefined, rider_gap: undefined }))}${gap}`);
  }

  if (r.status !== 'same' || args.verbose) {
    const max = args.verbose ? Infinity : 6;
    for (const p of far.slice(0, max))          lines.push(`    time ${p.diff > 0 ? '+' : ''}${p.diff / 100}s: ${describe(p.original)}`);
    for (const e of cmp.missing.slice(0, max))  lines.push(`    missing: ${describe(e)}`);
    for (const e of cmp.extra.slice(0, max))    lines.push(`    extra:   ${describe(e)}`);
    if (args.verbose) {
      for (const p of cmp.approx) lines.push(`    values: ${describe(p.original)}  ≠  ${describe(p.ours)}`);
      for (const e of cmp.repeated) lines.push(`    repeated: ${describe(e)}`);
      for (const e of cmp.edge) lines.push(`    zone edge: ${describe(e)}`);
    }
    if (args.verbose) for (const p of cmp.pairs.filter((p) => p.diff !== 0 && Math.abs(p.diff) <= NEAR)) lines.push(`    time ${p.diff > 0 ? '+' : ''}${p.diff / 100}s: ${describe(p.original)}`);
  }
  if (grazes.length) {
    const deepest = grazes.reduce((x, y) => (y.depth > x.depth ? y : x));
    lines[0] += `, touches a wrecker the original survived (${grazes.length} step(s), deepest ${Math.round(deepest.depth * 1000)}mm at ${(deepest.time / 100).toFixed(2)}s: ${deepest.wreckers.map((w) => w.id).join(', ')}${deepest.guessed ? ', rider turning: guessed positions' : ''})`;
  }
  if (r.death) {
    const w = r.death.wreckers.map((e) => `${e.id} (${e.gap < 0 ? 'overlap ' + Math.round(-e.gap * 1000) + 'mm' : Math.round(e.gap * 1000) + 'mm away'})`).join(', ');
    lines.push(`    died at ${(r.death.time / 100).toFixed(2)}s: ${w || 'killed by the script'}`);
  }
  for (const e of r.scriptErrors || []) lines.push(`    script: ${e}`);

  r.text = lines.join('\n');
  console.log(r.text);
}

main().catch((e) => { console.error(e); process.exit(1); });
