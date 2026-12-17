// Precision of the replay check (check_replays.js): how close to the real
// positions of the bike are the positions rebuilt from an official replay.
//
// Our physics (the same as X-Moto's) plays levels with random keys; its states
// are recorded like X-Moto records them (Scene::getSerializedBikeState: 25
// per second, 8-bit positions around the frame), decoded and interpolated by
// ReplayBikePhysics (all_states, the replay check) and compared, every
// hundredth, with the real positions: the wheels, the head and the body of the
// rider of the direction of the bike (in the replay), and the head of the
// other rider (not in the replay: simulated), and the speed for the scripts
// (Game.GetPlayerVelocity).
//
// Usage:
//   node test/replays/check_precision.js                 # a few levels
//   node test/replays/check_precision.js l1.lvl l2.lvl   # these levels
//   TURNS=0 node test/replays/check_precision.js         # without direction changes
//
// Requires the dev server (node server.js → http://localhost:3001).

const { chromium } = require('playwright');

const BASE     = process.env.XMOTO_URL || 'http://localhost:3001';
const PAGE_URL = BASE + '/test/level_loader.html';
const LEVELS   = process.argv.slice(2).length ? process.argv.slice(2) : ['l1.lvl', 'l2.lvl', 'l100.lvl', 'l1000.lvl', 'l2882.lvl', 'l648.lvl', 'l857.lvl', 'l1030.lvl'];
const TURNS    = process.env.TURNS !== undefined ? Number(process.env.TURNS) : 0.03; // chance of a direction change when the keys change

async function measure(page, file, seed) {
  await page.goto(PAGE_URL);
  return page.evaluate(async ([file, seed, turns]) => {
    $.xmoto(file, { width: 320, height: 240, playable: true, data_path: '../data' });
    await new Promise((ok) => {
      const t = setInterval(() => {
        if (window.level && window.level.moto && getComputedStyle(document.querySelector('#loading')).display === 'none') { clearInterval(t); ok(); }
      }, 50);
    });
    cancelAnimationFrame(window.game_loop);

    const level = window.level, scene = level.scene, F = Math.fround;
    let rnd = seed;
    const random = () => { rnd = (rnd * 9301 + 49297) % 233280; return rnd / 233280; };
    const d = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);
    const out = { wheels: [], head: [], body: [], other_head: [], speed: [] };

    // Scene::getSerializedBikeState
    const encode = (s, dir, time) => {
      const v = new DataView(new ArrayBuffer(44)), sfx = dir === 1 ? '' : '2';
      const points = [s.front_wheel, s.rear_wheel, s['elbow' + sfx], s['shoulder' + sfx], s['lower_body' + sfx], s['knee' + sfx]];
      let mx = 0, my = 0;
      for (const p of points) { mx = Math.max(mx, Math.abs(F(s.center.x - p.x))); my = Math.max(my, Math.abs(F(s.center.y - p.y))); }
      const matrix = (r) => { const c = (x) => Math.max(0, Math.min(255, Math.trunc(F(F(x * 127) + 127)))); return (c(r[0]) << 8) | c(r[2]); };
      const coord = (ref, max, x) => Math.max(-127, Math.min(127, max ? Math.trunc(F(F(127 * F(x - ref)) / max)) : 0));
      const point = (o, p) => { v.setInt8(o, coord(s.center.x, mx, p.x)); v.setInt8(o + 1, coord(s.center.y, my, p.y)); };
      v.setUint8(0, dir === 1 ? 2 : 1);                    // SER_BIKE_STATE_DIR_RIGHT / LEFT
      v.setFloat32(4, time / 100 + 0.001, true);           // GameApp::timeToFloat
      v.setFloat32(8, s.center.x, true); v.setFloat32(12, s.center.y, true);
      v.setFloat32(16, mx, true); v.setFloat32(20, my, true);
      v.setUint16(24, matrix(s.rear_wheel_rot), true); v.setUint16(26, matrix(s.front_wheel_rot), true); v.setUint16(28, matrix(s.frame_rot), true);
      point(31, s.rear_wheel); point(33, s.front_wheel);
      point(35, s['elbow' + sfx]); point(37, s['shoulder' + sfx]); point(39, s['lower_body' + sfx]); point(41, s['knee' + sfx]);
      return v;
    };

    for (let run = 0; run < 6; run++) {
      if (run > 0) level.restart();
      const moto = level.moto, truth = {}, states = [];
      let hold = 0;
      // random keys, held 0.1 to 0.5s, until the bike dies or wins (25s at most)
      for (let i = 0; i < 2500 && !moto.dead && !moto.finished; i++) {
        if (hold-- <= 0) {
          hold = 10 + Math.floor(random() * 40);
          const input = level.input, side = random();
          input.up    = random() < 0.75;
          input.down  = !input.up && random() < 0.5;
          input.left  = side < 0.3;
          input.right = side > 0.7;
          input.space = random() < turns;
        }
        level.time += 10;
        level.physics.update();
        const s = moto.physics.state;
        truth[scene.time] = JSON.parse(JSON.stringify(Object.assign({}, s, { dir: moto.physics.dir, speed: moto.physics.linear_velocity() })));
        if (scene.time % 4 === 1) states.push(encode(s, moto.physics.dir, scene.time));
      }
      if (states.length < 10) continue;

      // a replay with these states, followed like the replay check does
      const settings = moto.physics.p, anchors = moto.physics.constructor.anchors(settings);
      const decode = (unbiased) => states.map((v) => OfficialReplay.decode_state(v, 0, settings, anchors, unbiased));
      const replay = { states: decode(false), events: [], finished: false };
      replay.unbiased_states = () => (replay.unbiased = replay.unbiased || decode(true));
      level.options.check_replay = replay;
      const physics = level.new_player_moto().new_physics();
      level.options.check_replay = null;

      const first = replay.states[0].game_time, last = replay.states[replay.states.length - 1].game_time;
      let previous = null;
      for (let time = first + 1; time <= last; time++) {
        physics.step(time);
        const t = truth[time], s = physics.state;
        const sum = { x: s.front_wheel.x + s.rear_wheel.x, y: s.front_wheel.y + s.rear_wheel.y };
        if (t && previous && truth[time - 1]) {
          // Game.GetPlayerVelocity (getBikeLinearVel, km/h)
          out.speed.push(Math.abs(physics.linear_velocity() - t.speed));
        }
        previous = sum;
        if (!t) continue;
        out.wheels.push(Math.max(d(s.front_wheel, t.front_wheel), d(s.rear_wheel, t.rear_wheel)));
        if (physics.dir !== t.dir) continue;
        const sfx = t.dir === 1 ? '' : '2', other = t.dir === 1 ? '2' : '';
        out.head.push(d(s['head' + sfx], t['head' + sfx]));
        out.body.push(Math.max(...['elbow', 'shoulder', 'lower_body', 'knee'].map((n) => d(s[n + sfx], t[n + sfx]))));
        out.other_head.push(d(s['head' + other], t['head' + other]));
      }
    }
    return out;
  }, [file, seed, TURNS]);
}

(async () => {
  const browser = await chromium.launch({ headless: true, args: ['--use-gl=angle', '--use-angle=swiftshader', '--ignore-gpu-blocklist'] });
  const page = await browser.newPage();
  const all = { wheels: [], head: [], body: [], other_head: [], speed: [] };
  for (const [i, file] of LEVELS.entries()) {
    const res = await measure(page, file, i + 1);
    for (const k of Object.keys(all)) all[k].push(...res[k]);
    console.log(`${file}: ${res.wheels.length} hundredths`);
  }
  await browser.close();

  const mm = (x) => `${(x * 1000).toFixed(1)}mm`;
  const at = (sorted, p) => sorted[Math.min(sorted.length - 1, Math.floor(p * sorted.length))];
  const names = { wheels: 'wheels', head: 'head', body: 'body (rider)', other_head: 'head of the other rider (simulated)',
                  speed: 'speed (GetPlayerVelocity), in km/h' };
  console.log('\nDistance between the rebuilt and the real positions:');
  for (const k of Object.keys(all)) {
    const s = all[k].slice().sort((a, b) => a - b);
    const u = k.startsWith('speed') ? (x) => x.toFixed(2) : mm;
    console.log(`  ${names[k].padEnd(38)} median ${u(at(s, 0.5))}, 90% ${u(at(s, 0.9))}, 99% ${u(at(s, 0.99))}, 99.9% ${u(at(s, 0.999))}, max ${u(s[s.length - 1])}`);
  }
})().catch((e) => { console.error(e); process.exit(1); });
