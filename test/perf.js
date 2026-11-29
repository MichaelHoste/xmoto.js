// Rendering performance baseline: plays a scripted camera path through a few
// levels and reports WebGL draw calls and frame time.
//
// Usage:
//   node test/perf.js                        # default levels, SwiftShader (CPU WebGL)
//   node test/perf.js --gpu                  # real GPU (headless, Metal on macOS)
//   node test/perf.js --levels=l1.lvl,l943.lvl
//   node test/perf.js --frames=300           # frames per level (default 240)
//   node test/perf.js --effects              # with camera effects (shake, tilt...: larger culling area)
//   node test/perf.js --save                 # store results in test/perf_baseline.json (one entry per mode)
//
// - Draw calls don't depend on machine speed: the most useful number when
//   comparing two renderers (PixiJS batching can vary slightly with the
//   GPU's number of texture units).
// - Frame time = game update + render + waiting for the GPU to finish.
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
  const args = { levels: DEFAULT_LEVELS, frames: 240, gpu: false, save: false, effects: false, port: 3102 };
  for (const arg of process.argv.slice(2)) {
    const m = arg.match(/^--([^=]+)(?:=(.*))?$/);
    if (!m) continue;
    const [, key, value] = m;
    if (key === 'levels')      args.levels = value.split(',');
    else if (key === 'frames') args.frames = Number(value);
    else if (key === 'port')   args.port   = Number(value);
    else if (key === 'gpu')    args.gpu    = true;
    else if (key === 'save')    args.save    = true;
    else if (key === 'effects') args.effects = true;
  }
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

// Plays `frames` frames at 60fps of simulated time, moving the camera along
// the path at constant speed. Returns per-frame draw calls and times (ms).
async function playPath(page, points, frames) {
  return page.evaluate(([points, frames]) => {
    const t      = window.__xmotoTest;
    const camera = window.level.camera;
    const gl     = window.level.renderer.gl;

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

    // Reading back one pixel forces the GPU to finish the frame (gl.finish()
    // isn't a reliable sync point in Chrome).
    const pixel = new Uint8Array(4);
    const sync  = () => gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, pixel);

    const draw_calls = [];
    const times      = [];

    for (let f = 0; f < frames; f++) {
      target = positionAt(total * f / (frames - 1));
      camera.compute_aabb();
      t.setClock((f + 1) * 1000 / 60);

      t.counters.draw_calls = 0;
      const begin = t.realNow();
      t.frame();
      sync();
      times.push(t.realNow() - begin);
      draw_calls.push(t.counters.draw_calls);
    }

    return { draw_calls, times };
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

  try {
    const context = await browser.newContext({ baseURL: `http://localhost:${args.port}`, viewport: { width: 1000, height: 800 } });

    for (const level of args.levels) {
      const page = await context.newPage();
      await page.addInitScript(installDeterminism);

      const { errors } = await loadLevel(page, level, { camera_effects: args.effects });
      if (errors.length) {
        console.log(`✗ ${level}: ${errors.join(' | ')}`);
        await page.close();
        continue;
      }

      const info   = await page.evaluate(() => ({ blocks: window.level.blocks.blocks.length, entities: window.level.entities.list.length, layers: window.level.layers.list.length }));
      const points = await cameraPath(page);

      await playPath(page, points, 30); // warm-up (texture uploads, JIT)
      const { draw_calls, times } = await playPath(page, points, args.frames);

      const result = {
        level,
        ...info,
        draw_calls_median: median(draw_calls),
        draw_calls_max:    Math.max(...draw_calls),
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

  const renderer = args.gpu ? 'GPU' : 'SwiftShader';
  console.log(`\nRendering performance (${renderer}, ${args.frames} frames per level)\n`);
  console.table(results.map((r) => ({
    level:            r.level,
    blocks:           r.blocks,
    entities:         r.entities,
    layers:           r.layers,
    'draws (median)': r.draw_calls_median,
    'draws (max)':    r.draw_calls_max,
    'ms (median)':    r.frame_ms_median,
    'ms (p95)':       r.frame_ms_p95,
  })));

  if (args.save) {
    const file = path.join(__dirname, 'perf_baseline.json');
    const data = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : {};
    data[renderer] = {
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
