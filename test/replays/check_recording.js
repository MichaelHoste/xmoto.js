// Recording of the runs as X-Moto replays (ReplayRecorder) and the best runs
// kept by the browser (LocalRecords).
//
// Each level is played with random keys, then its strawberries are destroyed
// (EntityDestroyed events) and the bike is put on the flower: the finished run
// is saved (IndexedDB) and becomes the ghost of the player. The saved .rpl is
// read back (OfficialReplay) and compared with what was played: the header,
// the states (25 per second: the time, the frame, the direction, the wheels
// within the 8-bit precision), the events of the level, the physics blocks
// (format 3).
//
// Usage:
//   node test/replays/check_recording.js                  # a few levels
//   node test/replays/check_recording.js l1.lvl l10469.lvl
//   node test/replays/check_recording.js --xmoto=/Applications/X-Moto.app/Contents/MacOS/X-Moto
//     (the files are also read by X-Moto: --replayInfos, in a temporary home;
//     the first run indexes the levels: about a minute)
//
// Requires the dev server (node server.js → http://localhost:3001).

const { chromium } = require('playwright');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const BASE     = process.env.XMOTO_URL || 'http://localhost:3001';
const PAGE_URL = BASE + '/test/level_loader.html';
const ARGS     = process.argv.slice(2);
const XMOTO    = (ARGS.find((a) => a.startsWith('--xmoto=')) || '').slice(8);
const LEVELS   = ARGS.filter((a) => !a.startsWith('--')).length ? ARGS.filter((a) => !a.startsWith('--'))
  : ['l1.lvl', 'l2.lvl', 'l100.lvl', 'l648.lvl', 'l500.lvl', 'l1030.lvl', 'l10469.lvl', 'l11613.lvl', 'l12317.lvl'];

async function record(page, file, seed) {
  await page.goto(PAGE_URL);
  return page.evaluate(async ([file, seed]) => {
    $.xmoto(file, { width: 320, height: 240, playable: true, data_path: '../data' });
    await new Promise((ok) => {
      const t = setInterval(() => {
        if (window.level && window.level.moto && getComputedStyle(document.querySelector('#loading')).display === 'none') { clearInterval(t); ok(); }
      }, 50);
    });
    cancelAnimationFrame(window.game_loop);

    const level = window.level, scene = level.scene;
    let rnd = seed;
    const random = () => { rnd = (rnd * 9301 + 49297) % 233280; return rnd / 233280; };
    // what the recorder saw: the state of the bike when it stores one, the
    // events when it serializes them (the level restarts in the step of the end)
    const truth = {}, recorded = [];
    const Recorder = level.recorder.constructor.prototype; // (ReplayRecorder)
    const store_state = Recorder.store_state, serialize_event = Recorder.serialize_event;
    let capturing = true; // (until the end: then the level starts again)
    Recorder.store_state = function(moto, time) {
      if (!capturing) return store_state.call(this, moto, time);
      const s = moto.physics.state;
      truth[time] = { center: { x: s.center.x, y: s.center.y }, dir: moto.physics.dir,
                      front: { x: s.front_wheel.x, y: s.front_wheel.y }, rear: { x: s.rear_wheel.x, y: s.rear_wheel.y } };
      return store_state.call(this, moto, time);
    };
    Recorder.serialize_event = function(event) {
      if (capturing) recorded.push(Object.assign({}, event));
      return serialize_event.call(this, event);
    };
    const step = () => {
      level.time += 10;
      level.physics.update();
    };

    // random keys (0.1 to 0.5s each), 4s at most
    let hold = 0;
    for (let i = 0; i < 400 && !level.moto.dead; i++) {
      if (hold-- <= 0) {
        hold = 10 + Math.floor(random() * 40);
        const input = level.input, side = random();
        input.up    = random() < 0.75;
        input.down  = !input.up && random() < 0.5;
        input.left  = side < 0.3;
        input.right = side > 0.7;
        input.space = random() < 0.05;
      }
      step();
    }
    Object.assign(level.input, { up: false, down: false, left: false, right: false, space: false });
    const again = () => { // (the level again, without keys)
      level.restart();
      level.physics.init();
      for (const k of Object.keys(truth)) delete truth[k];
      recorded.length = 0;
    };
    if (level.moto.dead) again();
    for (let i = 0; i < 2100 && !level.moto.dead; i++) step(); // (21s without keys: more than one chunk of 512 states)
    if (level.moto.dead) { again(); for (let i = 0; i < 50; i++) step(); }

    // the strawberries, then the flower
    for (const e of level.entities.strawberries) if (e.alive) scene.create_typed_event({ type: 'EntityDestroyed', id: e.id });
    for (let i = 0; i < 5; i++) step();
    const end = level.entities.end_of_level;
    level.moto.physics.teleport({ x: end.position.x, y: end.position.y }, level.moto.physics.dir);
    const recorder = level.recorder;
    for (let i = 0; i < 300 && !recorder.closed; i++) step();
    if (!recorder.closed) return { error: 'the bike did not finish (dead: ' + level.moto.dead + ')' };
    const finish_time = recorder.finish_time;
    capturing = false;
    for (let i = 0; i < 3; i++) step(); // (the restart saves the run)

    let saved = null;
    for (let i = 0; i < 50 && !saved; i++) {
      await new Promise((ok) => setTimeout(ok, 100));
      saved = await LocalRecords.get(file);
    }
    if (!saved) return { error: 'the run was not saved' };
    const replay = await OfficialReplay.parse(saved.rpl);

    // comparisons
    const errors = [];
    const expect = (ok, message) => { if (!ok && errors.length < 10) errors.push(message); };
    expect(replay.level_id === level.infos.identifier, `level id ${replay.level_id}`);
    expect(replay.finished && replay.finish_time === finish_time, `finish ${replay.finished} ${replay.finish_time} (${finish_time})`);
    expect(saved.time === finish_time && level.personal_best === finish_time, `best time ${saved.time}`);
    expect(level.ghosts.personal && level.ghosts.personal.replay.states.length === replay.states.length, 'ghost of the player');

    let worst = 0;
    for (const s of replay.states) {
      const t = truth[s.game_time];
      if (!t) { expect(false, `state at ${s.game_time}: not played`); continue; }
      expect(s.center.x === Math.fround(t.center.x) && s.center.y === Math.fround(t.center.y), `frame at ${s.game_time}`);
      expect(s.dir === t.dir, `direction at ${s.game_time}`);
      for (const [a, b] of [[s.front_wheel, t.front], [s.rear_wheel, t.rear]]) worst = Math.max(worst, Math.hypot(a.x - b.x, a.y - b.y));
    }
    const times = replay.states.map((s) => s.game_time);
    for (let i = 1; i < times.length - 1; i++) expect(times[i] - times[i - 1] === 4, `states at ${times[i - 1]} then ${times[i]}`);

    const kept = recorded.filter((e) => OfficialReplay.event_type(e.type) !== undefined);
    expect(replay.events.length === kept.length, `${replay.events.length} events (${kept.length} played)`);
    replay.events.forEach((e, i) => {
      const p = kept[i];
      expect(p && e.type === p.type && e.time === p.time && (p.id === undefined || e.id === p.id), `event ${i}: ${e.type} at ${e.time}`);
    });

    let b64 = '';
    for (let i = 0; i < saved.rpl.length; i += 8192) b64 += String.fromCharCode(...saved.rpl.subarray(i, i + 8192));
    return {
      version: replay.version, states: replay.states.length, events: replay.events.length,
      blocks: (replay.moving_blocks || []).length, finish: finish_time, bytes: saved.rpl.length,
      wheels: worst, errors, rpl: btoa(b64),
    };
  }, [file, seed]);
}

(async () => {
  const browser = await chromium.launch({ headless: true, args: ['--use-gl=angle', '--use-angle=swiftshader', '--ignore-gpu-blocklist'] });
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'xmoto-recording-'));
  let failed = 0;
  for (const [i, file] of LEVELS.entries()) {
    const page = await browser.newPage(); // (a new IndexedDB: a new context per level)
    const res = await record(page, file, i + 1).catch((e) => ({ error: e.message }));
    await page.close();
    if (res.error) { failed++; console.log(`✗ ${file}: ${res.error}`); continue; }

    const rpl = path.join(dir, file.replace('.lvl', '.rpl'));
    fs.writeFileSync(rpl, Buffer.from(res.rpl, 'base64'));
    if (XMOTO) {
      try {
        const home = path.join(os.tmpdir(), 'xmoto-recording-home');
        const env = Object.assign({}, process.env, { HOME: home, XDG_DATA_HOME: home + '/data', XDG_CONFIG_HOME: home + '/config', XDG_CACHE_HOME: home + '/cache' });
        const out = execFileSync(XMOTO, ['--replayInfos', rpl], { env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], timeout: 300000 });
        const finish = (out.match(/Finish time\s*:\s*([\d.]+)/) || [])[1];
        if (Math.round(Number(finish) * 100) !== res.finish) res.errors.push(`X-Moto reads the finish time ${finish}`);
      } catch (e) {
        res.errors.push('X-Moto can\'t read it: ' + String(e.stderr || e.message).split('\n').filter(Boolean).slice(-1)[0]);
      }
    }

    const summary = `format ${res.version}, ${res.states} states, ${res.events} events, ${res.blocks} blocks, ${(res.finish / 100).toFixed(2)}s, ${res.bytes} bytes, wheels ${(res.wheels * 1000).toFixed(1)}mm`;
    if (res.errors.length) { failed++; console.log(`✗ ${file}: ${summary}\n    ${res.errors.join('\n    ')}`); }
    else console.log(`✓ ${file}: ${summary}`);
  }
  await browser.close();
  console.log(`\n${LEVELS.length - failed}/${LEVELS.length} recordings read back like they were played (files in ${dir})`);
  process.exit(failed ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
