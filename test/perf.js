// Rendering performance: plays a few levels the way a player sees them and
// reports WebGL draw calls and frame times.
//
// Scenarios:
//   ride (default): holds the throttle for `frames` frames at 60 fps; the camera
//                   follows the moto with its effects (shake, tilt, speed field
//                   of view), the moto respawns after a crash. Deterministic, so
//                   draw calls can be compared between commits and renderers.
//   path:           moves the camera along player start → strawberries → end of
//                   level (more of the level, but no real riding).
//
// Usage:
//   node test/perf.js                        # ride, SwiftShader (CPU WebGL)
//   node test/perf.js --gpu                  # real GPU (headless, Metal on macOS)
//   node test/perf.js --scenario=path
//   node test/perf.js --levels=l1.lvl,l943.lvl
//   node test/perf.js --frames=600           # frames per level (default 300 = 5s)
//   node test/perf.js --no-effects           # without camera effects
//   node test/perf.js --no-optimize          # without renderer optimizations (mesh merging)
//   node test/perf.js --no-lighting          # without lights, relief and fog
//   node test/perf.js --no-extrude           # without 2.5D blocks
//   node test/perf.js --save                 # store results in test/perf_baseline.json
//
// - Draw calls don't depend on machine speed: the most useful number to
//   compare two commits. (test/perf_baseline.json also keeps the last
//   measurements of the former PixiJS renderer, for comparison.)
// - cpu ms   = game update + render calls (JavaScript side)
// - frame ms = cpu ms + waiting for the GPU to finish the frame.
//   With SwiftShader the GPU work runs on the CPU, so only compare timings
//   measured on the same machine with the same mode.

const { chromium } = require('playwright');
const { spawn }    = require('child_process');
const fs           = require('fs');
const path         = require('path');
const { ROOT, CHROMIUM_ARGS, installDeterminism, loadLevel } = require('./visual/harness');

const DEFAULT_LEVELS = [
  'l1.lvl',     // first level, typical
  'l943.lvl',   // README comparison level
  'l10563.lvl', // parallax layers + many features
  'l12918.lvl', // parallax + drifted/animated sky
  'l14124.lvl', // heaviest level (24k vertices)
  'l13801.lvl', // heavy
  'l12060.lvl', // heavy (328 blocks)
];

function parseArgs() {
  const args = { levels: DEFAULT_LEVELS, frames: 300, scenario: 'ride', gpu: false, save: false, effects: true, optimize: true, lighting: true, extrude: true, port: 3102 };
  for (const arg of process.argv.slice(2)) {
    const m = arg.match(/^--([^=]+)(?:=(.*))?$/);
    if (!m) continue;
    const [, key, value] = m;
    if (key === 'levels')          args.levels   = value.split(',');
    else if (key === 'frames')     args.frames   = Number(value);
    else if (key === 'scenario')   args.scenario = value;
    else if (key === 'port')       args.port     = Number(value);
    else if (key === 'gpu')        args.gpu      = true;
    else if (key === 'save')       args.save     = true;
    else if (key === 'no-effects')  args.effects  = false;
    else if (key === 'no-optimize') args.optimize = false;
    else if (key === 'no-lighting') args.lighting = false;
    else if (key === 'no-extrude')  args.extrude  = false;
  }
  if (!['ride', 'path'].includes(args.scenario)) throw new Error(`unknown scenario "${args.scenario}"`);
  return args;
}

function startServer(port) {
  return new Promise((resolve, reject) => {
    const server = spawn('node', ['server.js'], { cwd: ROOT, env: { ...process.env, PORT: String(port) } });
    server.stdout.on('data', (data) => { if (/listening/i.test(data)) resolve(server); });
    server.on('error', reject);
    server.on('exit', (code) => reject(new Error(`server exited with code ${code}`)));
  });
}

// Camera path: player start → strawberries (nearest first) → end of level.
// That's roughly the part of the level a player sees.
async function cameraPath(page) {
  return page.evaluate(() => {
    const entities = window.level.entities;
    const start    = entities.player_start;
    const end      = entities.list.find((e) => e.typeid === 'EndOfLevel');
    const todo     = entities.strawberries.map((e) => ({ x: e.position.x, y: e.position.y }));
    const points   = [{ x: start.x, y: start.y }];

    while (todo.length) {
      const last = points[points.length - 1];
      todo.sort((a, b) => Math.hypot(a.x - last.x, a.y - last.y) - Math.hypot(b.x - last.x, b.y - last.y));
      points.push(todo.shift());
    }
    if (end) points.push({ x: end.position.x, y: end.position.y });
    if (points.length === 1) points.push({ x: start.x + 20, y: start.y });

    return points;
  });
}

// Installs window.__xmotoMeasure(before_frame): plays one frame at the next
// 60fps clock tick and records its draw calls, CPU time and total time.
async function installMeasure(page) {
  await page.evaluate(() => {
    const t  = window.__xmotoTest;
    const gl = window.level.renderer.gl;

    // Reading back one pixel forces the GPU to finish the frame (gl.finish()
    // isn't a reliable sync point in Chrome).
    const pixel = new Uint8Array(4);
    const sync  = () => gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, pixel);

    window.__xmotoMeasure = { draw_calls: [], cpu: [], times: [], tick: Math.round(t.getClock() * 60 / 1000) };
    window.__xmotoMeasure.frame = () => {
      const m = window.__xmotoMeasure;
      m.tick += 1;
      t.setClock(m.tick * 1000 / 60);

      t.counters.draw_calls = 0;
      const begin = t.realNow();
      t.frame();
      const cpu = t.realNow() - begin;
      sync();

      m.cpu.push(cpu);
      m.times.push(t.realNow() - begin);
      m.draw_calls.push(t.counters.draw_calls);
    };
    window.__xmotoMeasure.reset = () => {
      const m = window.__xmotoMeasure;
      m.draw_calls = []; m.cpu = []; m.times = [];
    };
  });
}

// Holds the throttle; respawns 40 frames after a crash.
async function playRide(page, frames) {
  return page.evaluate((frames) => {
    const m = window.__xmotoMeasure;
    m.reset();
    let dead_frames = 0;

    for (let f = 0; f < frames; f++) {
      window.level.input.up = true;

      dead_frames = window.level.moto.dead ? dead_frames + 1 : 0;
      if (dead_frames > 40) {
        window.level.restart();
        dead_frames = 0;
      }

      m.frame();
    }

    return { draw_calls: m.draw_calls, cpu: m.cpu, times: m.times };
  }, frames);
}

// Moves the camera along the path at constant speed.
async function playPath(page, points, frames) {
  return page.evaluate(([points, frames]) => {
    const m      = window.__xmotoMeasure;
    const camera = window.level.camera;
    m.reset();

    // Cumulative lengths for constant-speed interpolation
    const lengths = [0];
    for (let i = 1; i < points.length; i++) {
      lengths.push(lengths[i - 1] + Math.hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y));
    }
    const total = lengths[lengths.length - 1] || 1;

    const positionAt = (distance) => {
      let i = 1;
      while (i < points.length - 1 && lengths[i] < distance) i++;
      const a = points[i - 1], b = points[i];
      const segment = (lengths[i] - lengths[i - 1]) || 1;
      const k = Math.min(1, Math.max(0, (distance - lengths[i - 1]) / segment));
      return { x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k };
    };

    let target = points[0];
    camera.target = () => target;

    for (let f = 0; f < frames; f++) {
      target = positionAt(total * f / (frames - 1));
      camera.compute_aabb();
      m.frame();
    }

    return { draw_calls: m.draw_calls, cpu: m.cpu, times: m.times };
  }, [points, frames]);
}

const median = (values) => {
  const sorted = [...values].sort((a, b) => a - b);
  return sorted[Math.floor(sorted.length / 2)];
};
const percentile = (values, p) => {
  const sorted = [...values].sort((a, b) => a - b);
  return sorted[Math.min(sorted.length - 1, Math.floor(sorted.length * p))];
};
const round = (n) => Math.round(n * 100) / 100;

async function main() {
  const args   = parseArgs();
  const server = await startServer(args.port);
  const gpu_args = process.platform === 'darwin'
    ? ['--use-angle=metal', '--enable-gpu', '--ignore-gpu-blocklist']
    : ['--enable-gpu', '--ignore-gpu-blocklist'];
  const browser = await chromium.launch({ headless: true, args: args.gpu ? gpu_args : CHROMIUM_ARGS });

  const results = [];
  const engine  = 'three';

  try {
    const context = await browser.newContext({ baseURL: `http://localhost:${args.port}`, viewport: { width: 1000, height: 800 } });

    for (const level of args.levels) {
      const page = await context.newPage();
      await page.addInitScript(installDeterminism);

      const { errors } = await loadLevel(page, level, { camera_effects: args.effects, optimize: args.optimize, lighting: args.lighting, extrude: args.extrude });
      if (errors.length) {
        console.log(`✗ ${level}: ${errors.join(' | ')}`);
        await page.close();
        continue;
      }

      const info = await page.evaluate(() => ({ blocks: window.level.blocks.blocks.length, entities: window.level.entities.list.length, layers: window.level.layers.list.length }));
      await installMeasure(page);

      let measures;
      if (args.scenario === 'ride') {
        await playRide(page, 30);                  // warm-up (texture uploads, JIT)
        await page.evaluate(() => window.level.restart());
        measures = await playRide(page, args.frames);
      } else {
        const points = await cameraPath(page);
        await playPath(page, points, 30);          // warm-up
        measures = await playPath(page, points, args.frames);
      }
      const { draw_calls, cpu, times } = measures;

      const result = {
        level,
        ...info,
        draw_calls_median: median(draw_calls),
        draw_calls_max:    Math.max(...draw_calls),
        cpu_ms_median:     round(median(cpu)),
        frame_ms_median:   round(median(times)),
        frame_ms_p95:      round(percentile(times, 0.95)),
      };
      results.push(result);
      await page.close();
    }
  } finally {
    await browser.close();
    server.kill();
  }

  const device = args.gpu ? 'GPU' : 'SwiftShader';
  const mode   = `${engine} / ${device} / ${args.scenario}${args.effects ? '' : ' (no effects)'}${args.optimize ? '' : ' (no optimize)'}${args.lighting ? '' : ' (no lighting)'}${args.extrude ? '' : ' (no extrude)'}`;
  console.log(`\nRendering performance: ${mode}, ${args.frames} frames per level\n`);
  console.table(results.map((r) => ({
    level:               r.level,
    blocks:              r.blocks,
    entities:            r.entities,
    layers:              r.layers,
    'draws (median)':    r.draw_calls_median,
    'draws (max)':       r.draw_calls_max,
    'cpu ms (median)':   r.cpu_ms_median,
    'frame ms (median)': r.frame_ms_median,
    'frame ms (p95)':    r.frame_ms_p95,
  })));

  if (args.save) {
    const file = path.join(__dirname, 'perf_baseline.json');
    const data = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : {};
    data[mode] = {
      date:   new Date().toISOString(),
      commit: require('child_process').execSync('git rev-parse --short HEAD', { cwd: ROOT }).toString().trim(),
      frames: args.frames,
      results,
    };
    fs.writeFileSync(file, JSON.stringify(data, null, 2) + '\n');
    console.log(`Saved to ${path.relative(ROOT, file)}`);
  }
}

main().catch((e) => { console.error(e); process.exit(1); });
