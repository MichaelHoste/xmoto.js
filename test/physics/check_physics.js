// Compares the physics of the bike (src/moto/ode.coffee, collision_system.coffee,
// bike_physics.coffee) with the original X-Moto, step by step.
//
//   node test/physics/check_physics.js [--verbose]
//
// test/physics/reference/*.txt were made by reference_simulator/ref_sim: the
// code of the original X-Moto (and its own ODE), without rendering. Each
// scenario (test/physics/scenarios/*.txt) is a list of lines and inputs.
//
// The simulation is chaotic: a difference in the last bit of a cosine (the
// math libraries of C and JavaScript aren't always the same) grows until the
// paths differ, after a few hundred steps. So the check is strict (1e-6) for
// the first STRICT_STEPS steps, and only informative after.

const fs   = require('fs');
const path = require('path');
const { execSync } = require('child_process');
const { COLUMNS } = require('./columns');

const ROOT         = path.join(__dirname, '..', '..');
const STRICT_STEPS = 300;
const TOLERANCE    = 1e-6;
const VERBOSE      = process.argv.includes('--verbose');

const SOURCES = ['src/constants.coffee', 'src/moto/ode.coffee', 'src/moto/collision_system.coffee', 'src/moto/bike_physics.coffee']
  .map((file) => path.join(ROOT, file));

const coffee = path.join(ROOT, 'node_modules', '.bin', 'coffee');
const js     = execSync(`cat ${SOURCES.join(' ')} | ${coffee} -b -c -s`).toString();
const { Constants, BikePhysics, CollisionSystem } = new Function(`${js}\nreturn { Constants, BikePhysics, CollisionSystem };`)();

function parse_scenario(file) {
  const scenario = { lines: [], inputs: [], dir: 'right' };
  for (let line of fs.readFileSync(file, 'utf8').split('\n')) {
    line = line.replace(/#.*/, '').trim();
    if (!line) continue;
    const [key, ...values] = line.split(/\s+/);
    if      (key === 'bounds')  scenario.bounds  = values.map(Number);
    else if (key === 'start')   scenario.start   = values.map(Number);
    else if (key === 'dir')     scenario.dir     = values[0];
    else if (key === 'gravity') scenario.gravity = values.map(Number);
    else if (key === 'steps')   scenario.steps   = Number(values[0]);
    else if (key === 'line')    scenario.lines.push(values.map(Number));
    else if (key === 'input')   scenario.inputs.push(values.map(Number));
  }
  return scenario;
}

// Same loop as the reference: inputs, step, death at the end of the step
function simulate(scenario) {
  const collision = new CollisionSystem(...scenario.bounds);
  for (const line of scenario.lines) collision.define_line(...line);

  const settings = Object.assign({}, Constants.physics, { world_gravity: -scenario.gravity[1] });
  const bike     = new BikePhysics(collision, { x: scenario.start[0], y: scenario.start[1] }, scenario.dir === 'left' ? -1 : 1, settings);
  const rows     = {};

  for (let step = 1; step <= scenario.steps; step++) {
    for (const [at, drive, brake, pull, change_dir] of scenario.inputs) {
      if (at !== step || bike.dead) continue;
      bike.controller.set_throttle(drive);
      bike.controller.set_brake(brake);
      bike.controller.set_pull(pull);
      if (change_dir) bike.controller.set_change_dir(true);
    }

    bike.step(step);
    if (bike.head_touched) bike.kill();
    bike.head_touched = false;

    const s = bike.state;
    const b = (body) => [body.pos_x, body.pos_y];
    rows[step] = {
      'step': step, 'dead': bike.dead ? 1 : 0, 'dir': bike.dir,
      'frame.x': bike.frame.pos_x, 'frame.y': bike.frame.pos_y, 'frame.a': bike.frame.angle(),
      'frame.vx': bike.frame.lvel_x, 'frame.vy': bike.frame.lvel_y, 'frame.w': bike.frame.avel,
      'rearWheel.x': b(bike.rear_wheel)[0], 'rearWheel.y': b(bike.rear_wheel)[1], 'rearWheel.w': bike.rear_wheel.avel,
      'frontWheel.x': b(bike.front_wheel)[0], 'frontWheel.y': b(bike.front_wheel)[1], 'frontWheel.w': bike.front_wheel.avel,
      'HeadP.x': s.head.x, 'HeadP.y': s.head.y, 'Head2P.x': s.head2.x, 'Head2P.y': s.head2.y
    };
  }
  return rows;
}

function difference(column, a, b) {
  let d = Math.abs(a - b);
  if (column.endsWith('.a')) d = Math.min(d, Math.abs(d - 2 * Math.PI)); // angles modulo 2π
  return d;
}

let failures = 0;
const scenarios = fs.readdirSync(path.join(__dirname, 'scenarios')).filter((f) => f.endsWith('.txt')).sort();

for (const file of scenarios) {
  const name      = file.replace(/\.txt$/, '');
  const scenario  = parse_scenario(path.join(__dirname, 'scenarios', file));
  const rows      = simulate(scenario);
  const reference = fs.readFileSync(path.join(__dirname, 'reference', file), 'utf8').trim().split('\n').slice(1)
    .map((line) => line.split(' ').map(Number));

  let strict_max = 0, strict_where = '', divergence = null, death_ok = true;

  for (const values of reference) {
    const step = values[0];
    const row  = rows[step];
    COLUMNS.forEach((column, i) => {
      const d = difference(column, values[i], row[column]);
      if (step <= STRICT_STEPS && d > strict_max) { strict_max = d; strict_where = `step ${step} ${column}`; }
      if (divergence === null && d > TOLERANCE) divergence = `step ${step} (${column})`;
    });
    if (step <= STRICT_STEPS && values[1] !== row.dead) death_ok = false;
  }

  const deaths = (list) => { const r = list.find((v) => v.dead === 1 || v[1] === 1); return r ? (r.step || r[0]) : '-'; };
  const ok = strict_max <= TOLERANCE && death_ok;
  if (!ok) failures++;

  console.log(`${ok ? '✓' : '✗'} ${name.padEnd(26)} first ${STRICT_STEPS} steps: max diff ${strict_max.toExponential(1)}` +
              `${VERBOSE ? ` (${strict_where})` : ''} | whole run: ${divergence ? `differs from ${divergence}` : 'identical'}` +
              ` | death: ${deaths(reference)} (ref) / ${deaths(Object.values(rows).filter((r) => r.step % 10 === 0))} (js)`);
}

console.log(failures ? `\n${failures} scenario(s) differ from the original X-Moto.` : '\nThe physics behave like the original X-Moto.');
process.exit(failures ? 1 : 0);
