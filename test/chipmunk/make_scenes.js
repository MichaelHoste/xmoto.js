// Writes the basic scenes of test/chipmunk/scenes/ (format: see
// reference_simulator/cp_sim.c). Coordinates in Chipmunk units, like X-Moto
// (meters x 10, gravity x 3.6).
//
//   node test/chipmunk/make_scenes.js

const fs   = require('fs');
const path = require('path');

const DIR     = path.join(__dirname, 'scenes');
const GRAVITY = -9.81 * 3.6;

function box(w, h) { // clockwise (outward normals for Chipmunk)
  return [[-w / 2, -h / 2], [-w / 2, h / 2], [w / 2, h / 2], [w / 2, -h / 2]];
}

function poly_tokens(verts) {
  return `${verts.length} ${verts.map(([x, y]) => `${x} ${y}`).join(' ')}`;
}

function header(lines, dim, count) {
  lines.push('space', 'iterations 8', `hash ${dim} ${count}`, `gravity 0 ${GRAVITY}`, 'static ground');
}

const scenes = {};

// Boxes stacked (a bit shifted) on a static floor, falling over
scenes['01_stacked_boxes'] = () => {
  const lines = [];
  header(lines, 2, 60);
  lines.push('seg ground 1 -200 0 200 0 0 0.5 0 0');
  lines.push('seg ground 1 -200 80 -200 0 0 0.5 0 0');
  const names = [];
  for (let i = 0; i < 6; i++) {
    const name = `box${i}`;
    const verts = box(10, 10);
    lines.push(`body ${name} 1 ${i * 1.7} ${5.2 + i * 10.4} 0 30 poly ${poly_tokens(verts)}`);
    lines.push(`poly ${name} 0 ${poly_tokens(verts)} 0.5 0 0`);
    names.push(name);
  }
  // a small circle dropped on the stack
  lines.push('body ball 1 9 90 0 5 circle 2.5');
  lines.push('circle ball 0 2.5 0 0 0.5 0.3 0');
  for (let s = 0; s < 800; s++) {
    lines.push('step');
    for (const name of names.concat(['ball'])) lines.push(`resetf ${name}`);
  }
  return lines;
};

// Pendulum: a box hanging on a pin joint from a static point, hitting a
// stack of 2 boxes
scenes['02_pendulum_pin'] = () => {
  const lines = [];
  header(lines, 2, 40);
  lines.push('seg ground 1 -200 0 200 0 0 0.6 0 0');
  lines.push('static hook');
  lines.push('body bob 1 40 56 0.3 20 poly ' + poly_tokens(box(6, 6)));
  lines.push('poly bob 0 ' + poly_tokens(box(6, 6)) + ' 0.6 0.1 0');
  lines.push('pin hook bob 0 56 0 0');
  lines.push('body b1 1 -2 4 0 10 poly ' + poly_tokens(box(8, 8)));
  lines.push('poly b1 0 ' + poly_tokens(box(8, 8)) + ' 0.6 0 0');
  lines.push('body b2 1 -1 12.5 0 10 poly ' + poly_tokens(box(8, 8)));
  lines.push('poly b2 0 ' + poly_tokens(box(8, 8)) + ' 0.6 0 0');
  for (let s = 0; s < 800; s++) {
    lines.push('step');
    for (const name of ['bob', 'b1', 'b2']) lines.push(`resetf ${name}`);
  }
  return lines;
};

// Two boxes joined by a pivot (one heavy, X-Moto's INFINITY mass is 5e15),
// falling on a slope; a 3rd box hangs on a pivot from the static body
scenes['03_pivot'] = () => {
  const lines = [];
  header(lines, 3, 50);
  lines.push('seg ground 1 -100 40 100 -10 0 0.7 0 0');
  lines.push('seg ground 1 100 -10 200 -10 0 0.7 0 0');
  lines.push('body p1 1 -20 70 0 5 poly ' + poly_tokens(box(12, 4)));
  lines.push('poly p1 0 ' + poly_tokens(box(12, 4)) + ' 0.7 0 2');
  lines.push('body p2 1 -8 70 0 5 poly ' + poly_tokens(box(12, 4)));
  lines.push('poly p2 0 ' + poly_tokens(box(12, 4)) + ' 0.7 0 2');
  lines.push('pivot p1 p2 -14 70');
  lines.push('body door 1 60 60 0 30 poly ' + poly_tokens(box(4, 20)));
  lines.push('poly door 0 ' + poly_tokens(box(4, 20)) + ' 0.7 0 0');
  lines.push('pivot ground door 60 70');
  lines.push('body heavy 1 60 20 0 5e15 poly ' + poly_tokens(box(6, 6)));
  lines.push('poly heavy 0 ' + poly_tokens(box(6, 6)) + ' 0.7 0 0');
  for (let s = 0; s < 800; s++) {
    lines.push('step');
    for (const name of ['p1', 'p2', 'door', 'heavy']) lines.push(`resetf ${name}`);
    if (s > 100 && s < 300) lines.push('torque door 4000');
  }
  return lines;
};

// Circles rolling on segments (a slope, a bump, a wall), one turned by a torque
scenes['04_rolling_circles'] = () => {
  const lines = [];
  header(lines, 2, 40);
  const ground = [[-80, 60], [-40, 30], [0, 20], [20, 24], [30, 20], [120, 10], [120, 60]];
  for (let i = 0; i + 1 < ground.length; i++) {
    lines.push(`seg ground 1 ${ground[i][0]} ${ground[i][1]} ${ground[i + 1][0]} ${ground[i + 1][1]} 0 0.8 0.2 0`);
  }
  lines.push('body c1 1 -70 66 0 9 circle 3');
  lines.push('circle c1 0 3 0 0 0.8 0.2 0');
  lines.push('body c2 1 -55 60 0 1 circle 1.5');
  lines.push('circle c2 0 1.5 0 0 0.8 0.5 0');
  lines.push('body c3 1 40 25 0 16.1 circle 4');
  lines.push('circle c3 0 4 0 0 1 0 0');
  for (let s = 0; s < 900; s++) {
    lines.push('step');
    for (const name of ['c1', 'c2', 'c3']) lines.push(`resetf ${name}`);
    lines.push('torque c3 -300');
  }
  return lines;
};

// X-Moto's wheel surrogates (ChipmunkWorld::addPlayer): 2 wheels pin-jointed
// to anchors that follow the ODE wheels (here: a path), pushing boxes;
// SetPhysicsBlockTranslation-like forces and SetPhysicsBlockPos
scenes['05_wheels_push'] = () => {
  const lines = [];
  header(lines, 2, 50);
  lines.push('seg ground 1 -200 0 400 0 0 0.5 0 0');
  lines.push('seg ground 1 400 0 400 100 0 0.5 0 0');
  const blocks = [];
  for (let i = 0; i < 4; i++) {
    const name = `crate${i}`;
    const verts = box(6, 6);
    lines.push(`body ${name} 1 ${20 + i * 6.5} ${3 + (i % 2) * 7} 0 9 poly ${poly_tokens(verts)}`);
    lines.push(`poly ${name} 0 ${poly_tokens(verts)} 0.5 0 0`);
    blocks.push(name);
  }
  lines.push('body lift 1 100 30 0 30 poly ' + poly_tokens(box(20, 2)));
  lines.push('poly lift 0 ' + poly_tokens(box(20, 2)) + ' 0.5 0 0');
  blocks.push('lift');
  // the player (addPlayer): anchors, wheels in the space, pin joints, shapes
  // (front wheel shape first), group 1
  const radius = 0.35 * 10;
  lines.push('static ab', 'static af');
  lines.push(`body wb 1 0 0 0 20 circle ${radius}`);
  lines.push(`body wf 1 0 0 0 20 circle ${radius}`);
  lines.push('pin ab wb 0 0 0 0', 'pin af wf 0 0 0 0');
  lines.push(`circle wf 0 ${radius} 0 0 1 0.1 1`);
  lines.push(`circle wb 0 ${radius} 0 0 1 0.1 1`);
  lines.push('place ab -1 0.35', 'place wb -1 0.35', 'place af 0.5 0.35', 'place wf 0.5 0.35');
  for (let s = 1; s <= 900; s++) {
    lines.push('step');
    for (const name of blocks) lines.push(`resetf ${name}`);
    // SPhysicBlockTranslation: up and down, mult 25000
    const up = Math.floor(s / 150) % 2 == 0;
    lines.push(`force lift 0 ${(up ? 1.25 : 0.85) * 0.04 * 25000}`);
    if (s == 600) lines.push('place crate3 8 1');
    // ODE wheels: forward 1.5 m/s then back, a jump in the middle
    const t = s / 100;
    const x = t < 6 ? -1 + 1.5 * t : 8 - 1.5 * (t - 6);
    const y = 0.35 + (t > 2 && t < 3 ? 1.5 * Math.sin((t - 2) * Math.PI) : 0);
    lines.push(`follow af ${Math.fround(x + 1.5)} ${Math.fround(y)}`);
    lines.push(`follow ab ${Math.fround(x)} ${Math.fround(y)}`);
  }
  lines.push('record wb wf crate0 crate1 crate2 crate3 lift');
  return lines;
};

fs.mkdirSync(DIR, { recursive: true });
for (const [name, make] of Object.entries(scenes)) {
  let lines = make();
  // "record" must come before the steps
  const record = lines.filter((l) => l.startsWith('record'));
  lines = lines.filter((l) => !l.startsWith('record'));
  const first_step = lines.indexOf('step');
  lines.splice(first_step, 0, ...record);
  fs.writeFileSync(path.join(DIR, `${name}.txt`), lines.join('\n') + '\n');
  console.log(`${name}: ${lines.length} lines`);
}
