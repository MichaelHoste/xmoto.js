// Shared helpers for the visual-regression and performance tests.
//
// The game normally runs on requestAnimationFrame + performance.now(), which
// makes screenshots non-deterministic (physics steps, animation frames, sky
// wind all depend on wall-clock time). `installDeterminism` replaces both with
// a manual clock and a manual frame queue, so the test decides exactly when a
// frame is drawn and what time it is (and seeds Math.random).

const path = require('path');

const ROOT = path.join(__dirname, '..', '..');

// Same flags as test/check_levels.js: SwiftShader is a CPU WebGL implementation,
// so rendering is identical from one run (and one machine) to the next.
const CHROMIUM_ARGS = ['--use-gl=angle', '--use-angle=swiftshader', '--ignore-gpu-blocklist'];

// Size of the game canvas (game defaults, see src/main.coffee)
const WIDTH  = 800;
const HEIGHT = 600;

// Runs in the page before any game script (page.addInitScript).
function installDeterminism() {
  const realNow = performance.now.bind(performance);
  let clock = 0;

  performance.now = () => clock;

  // Seeded random numbers (mulberry32): the crash effects (dust, sparks,
  // pieces, wheels coming off) are random
  let seed = 1;
  Math.random = () => {
    seed = (seed + 0x6D2B79F5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };

  let queue  = [];
  let nextId = 1;

  window.requestAnimationFrame = (callback) => {
    const id = nextId++;
    queue.push({ id, callback });
    return id;
  };

  window.cancelAnimationFrame = (id) => {
    queue = queue.filter((item) => item.id !== id);
  };

  // WebGL draw calls, for the performance baseline
  const counters = { draw_calls: 0 };
  const draw_functions = ['drawElements', 'drawArrays', 'drawElementsInstanced', 'drawArraysInstanced', 'drawRangeElements'];

  for (const proto of [window.WebGLRenderingContext, window.WebGL2RenderingContext].map((c) => c && c.prototype)) {
    if (!proto) continue;
    for (const name of draw_functions) {
      const original = proto[name];
      if (!original) continue;
      proto[name] = function () {
        counters.draw_calls++;
        return original.apply(this, arguments);
      };
    }
  }

  window.__xmotoTest = {
    realNow,
    counters,
    setClock(ms) { clock = ms; },
    getClock()   { return clock; },

    // Run every queued requestAnimationFrame callback once (=> one game frame)
    frame() {
      const callbacks = queue;
      queue = [];
      for (const item of callbacks) item.callback(clock);
    },
  };
}

// Load a level in test/level_loader.html and wait until it is initialized.
// Resolves with the list of errors (uncaught exceptions / rejections).
// Camera effects (shake, tilt...), lighting and 2.5D blocks are off by default: screenshots
// are compared with the reference rendering at rest. VISUAL_LIGHTING can enable
// lighting with overrides, ex. '{"normal_maps":0,"headlight":0,"taillight":0,"fog":0}' (lit
// materials without relief must look like the references).
const DEFAULT_LIGHTING = process.env.VISUAL_LIGHTING ? JSON.parse(process.env.VISUAL_LIGHTING) : false;

async function loadLevel(page, level, { width = WIDTH, height = HEIGHT, timeout = 30000, camera_effects = false, optimize = true, lighting = DEFAULT_LIGHTING, extrude = false } = {}) {
  await page.goto('/test/level_loader.html', { waitUntil: 'load' });

  return page.evaluate(([level, width, height, timeout, camera_effects, optimize, lighting, extrude]) => new Promise((resolve) => {
    const errors = [];
    window.addEventListener('error', (e) => errors.push(e.message || String(e)));
    window.addEventListener('unhandledrejection', (e) => errors.push('unhandledrejection: ' + ((e.reason && e.reason.message) || e.reason)));

    const loading = document.querySelector('#loading');
    loading.style.display = 'block'; // the game hides it once the level is initialized

    try {
      $.xmoto(level, { width, height, playable: true, data_path: '../data', camera_effects, optimize, lighting, extrude, air: false, vignette: false, focus: false }); // (random, animated / same references)
    } catch (e) {
      errors.push('throw: ' + (e.message || e));
    }

    const started = Date.now();
    const poll = setInterval(() => {
      const ready = getComputedStyle(loading).display === 'none';
      if (ready || errors.length || Date.now() - started > timeout) {
        clearInterval(poll);
        if (!ready && !errors.length) errors.push('timeout: level never finished loading');
        resolve({ errors });
      }
    }, 20);
  }), [level, width, height, timeout, camera_effects, optimize, lighting, extrude]);
}

// Draw one frame at the given clock time (ms). Physics runs 100 steps/s, so
// moving the clock forward also moves the simulation forward.
async function frameAt(page, ms) {
  await page.evaluate((ms) => {
    window.__xmotoTest.setClock(ms);
    window.__xmotoTest.frame();
  }, ms);
}

// Point the camera at a fixed world position (instead of following the moto)
// and draw one frame. Returns false if `position` is null.
async function lookAt(page, position) {
  return page.evaluate((position) => {
    if (!position) return false;
    window.level.camera.target = () => ({ x: position.x, y: position.y });
    window.__xmotoTest.frame();
    return true;
  }, position);
}

// Turn the camera around the moto (degrees, like a mouse drag that's held) and
// draw one frame
async function turnCamera(page, yaw, pitch) {
  await page.evaluate(([yaw, pitch]) => {
    const orbit = window.level.camera.orbit;
    orbit.dragging = true; // (no easing back)
    orbit.yaw      = yaw;
    orbit.pitch    = pitch;
    window.__xmotoTest.frame();
  }, [yaw, pitch]);
}

// World position of the end-of-level flower (or null)
async function endOfLevelPosition(page) {
  return page.evaluate(() => {
    const end = window.level.entities.list.find((e) => e.typeid === 'EndOfLevel');
    return end ? { x: end.position.x, y: end.position.y } : null;
  });
}

module.exports = { ROOT, CHROMIUM_ARGS, WIDTH, HEIGHT, installDeterminism, loadLevel, frameAt, lookAt, turnCamera, endOfLevelPosition };
