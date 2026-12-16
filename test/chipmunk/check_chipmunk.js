// Compares src/chipmunk/*.coffee (the Chipmunk of X-Moto ported to
// CoffeeScript) with the original C code, step by step.
//
//   node test/chipmunk/check_chipmunk.js [--verbose] [scene names...]
//
// 1. The engine: test/chipmunk/reference/*.txt were made by
//    reference_simulator/cp_sim (the vendored Chipmunk of X-Moto, compiled
//    without fused multiply-add) from the scenes of test/chipmunk/scenes/
//    (make_scenes.js).
// 2. PhysicsBlocks (src/level_elements/physics_blocks.coffee) on the levels
//    with physics blocks: test/chipmunk/reference_levels/*.txt were made by
//    reference_simulator/xm_blocks (the code of X-Moto that makes and moves
//    the physics blocks, with its BSP and Chipmunk) with the commands of
//    level_scenes.js (make_level_scenes.js).
//
// Each step, the position, angle and velocities of every body (and the
// position and rotation of the physics blocks, for the levels) are compared
// bit for bit (floats), with a hash for the levels. A difference in the last
// bit of a cosine (the math libraries of C and JavaScript aren't always the
// same) can make the paths differ after a while: the check fails if a scene
// differs before STRICT_STEPS, and tells how long each scene agrees.

const fs   = require('fs');
const path = require('path');
const { load_chipmunk, run_scene } = require('./scene_runner');
const { physics_levels, parse_level, level_commands, run_level } = require('./level_scenes');

const STRICT_STEPS = 300;
const VERBOSE      = process.argv.includes('--verbose');
const ONLY         = process.argv.slice(2).filter((a) => !a.startsWith('--'));
const SCENES       = path.join(__dirname, 'scenes');
const REFERENCE    = path.join(__dirname, 'reference');
const REF_LEVELS   = path.join(__dirname, 'reference_levels');

global.Constants = { physics: { world_gravity: 9.81, bike_wheel_radius: 0.35 } };

const f32 = new Float32Array(1);
const u32 = new Uint32Array(f32.buffer);
function value(hex) {
  u32[0] = parseInt(hex, 16);
  return f32[0];
}

// Lines "<step> <values...>" (full) or "d <step> <digest>"
function parse(lines) {
  const full = {};
  const digests = {};
  for (const line of lines) {
    if (!line) continue;
    const t = line.split(' ');
    if (t[0] === 'd') digests[t[1]] = t[2];
    else full[t[0]] = t.slice(1);
  }
  return { full, digests };
}

const cp = load_chipmunk(['src/level_elements/physics_blocks.coffee'], ['PhysicsBlocks', 'PhysicsBlocksBSP']);
let failed = false;

const cases = [];
for (const file of fs.readdirSync(SCENES).filter((f) => f.endsWith('.txt')).sort()) {
  const name = file.replace(/\.txt$/, '');
  cases.push({ name, reference_file: path.join(REFERENCE, file), run: () => run_scene(cp, fs.readFileSync(path.join(SCENES, file), 'utf8')) });
}
for (const { name, file } of physics_levels()) {
  cases.push({ name, reference_file: path.join(REF_LEVELS, `${name}.txt`), run: () => {
    const level = parse_level(file);
    return run_level(cp, level, level_commands(level));
  } });
}

let identical = 0;
for (const { name, reference_file, run } of cases) {
  if (ONLY.length && !ONLY.includes(name)) continue;
  if (!fs.existsSync(reference_file)) {
    console.log(`${name}: no reference (run make_reference.js / make_level_scenes.js)`);
    continue;
  }

  const started = Date.now();
  const js  = parse(run());
  const ms  = Date.now() - started;
  const ref = parse(fs.readFileSync(reference_file, 'utf8').split('\n'));

  const steps = Object.keys(ref.digests).length ? Object.keys(ref.digests) : Object.keys(ref.full);
  const total = steps.length;
  let first_diff = null;

  for (const step of steps) {
    const same = Object.keys(ref.digests).length
      ? js.digests[step] === ref.digests[step]
      : (js.full[step] || []).join(' ') === ref.full[step].join(' ');
    if (!same) {
      first_diff = Number(step);
      break;
    }
  }

  // Largest difference of position (Chipmunk units) on the steps with every value
  let max_diff = 0;
  for (const step of Object.keys(ref.full)) {
    const a = ref.full[step];
    const b = js.full[step] || [];
    for (let i = 0; i < a.length; i += 6) {
      for (const k of [0, 1]) {
        const d = Math.abs(value(a[i + k]) - value(b[i + k]));
        if (d > max_diff || isNaN(d)) max_diff = isNaN(d) ? Infinity : d;
      }
    }
  }

  const bodies = (Object.values(ref.full)[0] || []).length / 6; // (+ the physics blocks, for the levels)
  if (first_diff === null) {
    identical++;
    console.log(`${name}: ${bodies} bodies, identical on all ${total} steps (${ms} ms)`);
  } else {
    const strict = first_diff <= STRICT_STEPS;
    if (strict) failed = true;
    console.log(`${name}: ${bodies} bodies, identical until step ${first_diff - 1} / ${total}, ` +
                `max position difference ${max_diff.toExponential(2)} after that${strict ? '  <-- FAIL' : ''} (${ms} ms)`);
    if (VERBOSE && ref.full[first_diff]) {
      const a = ref.full[first_diff];
      const b = js.full[first_diff] || [];
      for (let i = 0; i < a.length; i++) {
        if (a[i] !== b[i]) console.log(`  body ${Math.floor(i / 6)} value ${i % 6}: C ${value(a[i])} JS ${value(b[i])}`);
      }
    }
  }
}

console.log(`${identical} scenes identical on every step`);
process.exit(failed ? 1 : 0);
