// Runs a scene of test/chipmunk/scenes/ with src/chipmunk/*.coffee, like
// reference_simulator/cp_sim.c does with the C Chipmunk of X-Moto.
//
//   const { load_chipmunk, run_scene } = require('./scene_runner')

const fs   = require('fs');
const path = require('path');
const { execSync } = require('child_process');

const ROOT = path.join(__dirname, '..', '..');
const F    = Math.fround;

// Compiles src/chipmunk/*.coffee (+ extra sources) in one scope, like the build
function load_chipmunk(extra_sources = [], names = []) {
  const dir     = path.join(ROOT, 'src', 'chipmunk');
  const sources = fs.readdirSync(dir).filter((f) => f.endsWith('.coffee')).sort().map((f) => path.join(dir, f))
    .concat(extra_sources.map((f) => path.join(ROOT, f)));
  const coffee  = path.join(ROOT, 'node_modules', '.bin', 'coffee');
  const js      = execSync(`cat ${sources.join(' ')} | ${coffee} -b -c -s`, { maxBuffer: 64 << 20 }).toString();
  const exported = ['CpSpace', 'CpBody', 'CpShape', 'CpPinJoint', 'CpPivotJoint', 'cpv', 'cpvzero', 'cpMomentForCircle', 'cpMomentForPoly'].concat(names);
  return new Function(`${js}\nreturn { ${exported.join(', ')} };`)();
}

const f32 = new Float32Array(1);
const u32 = new Uint32Array(f32.buffer);
function bits(value) {
  f32[0] = value;
  return u32[0];
}
function hex(value) {
  return bits(value).toString(16).padStart(8, '0');
}

// float of a token (strtod then (float), like cp_sim.c)
function ftok(token) {
  if (token === undefined) throw new Error('missing value');
  if (/^[-+]?inf/i.test(token)) return token[0] === '-' ? -Infinity : Infinity;
  return F(parseFloat(token));
}

// Returns the lines that cp_sim would print
function run_scene(cp, text) {
  const { CpSpace, CpBody, CpShape, CpPinJoint, CpPivotJoint, cpv, cpvzero, cpMomentForCircle, cpMomentForPoly } = cp;
  const named   = {};
  let space     = null;
  let recorded  = null;
  let full      = true;
  let every     = 100;
  let steps     = 0;
  const out     = [];

  const find = (name) => {
    if (!named[name]) throw new Error(`unknown body ${name}`);
    return named[name];
  };

  const print_state = () => {
    const list = recorded || space.bodies;
    if (full || steps % every === 0) {
      let line = `${steps}`;
      for (const b of list) line += ` ${hex(b.p.x)} ${hex(b.p.y)} ${hex(b.a)} ${hex(b.v.x)} ${hex(b.v.y)} ${hex(b.w)}`;
      out.push(line);
    }
    if (!full) {
      let h = 2166136261;
      for (const b of list) {
        for (const value of [b.p.x, b.p.y, b.a, b.v.x, b.v.y, b.w]) {
          const u = bits(value);
          for (let byte = 0; byte < 4; byte++) {
            h ^= (u >>> (8 * byte)) & 0xff;
            h = Math.imul(h, 16777619) >>> 0;
          }
        }
      }
      out.push(`d ${steps} ${h.toString(16).padStart(8, '0')}`);
    }
  };

  const verts_of = (t, i) => {
    const n = parseInt(t[i]);
    const verts = [];
    for (let k = 0; k < n; k++) verts.push(cpv(ftok(t[i + 1 + 2 * k]), ftok(t[i + 2 + 2 * k])));
    return [verts, i + 1 + 2 * n];
  };

  const shape_props = (shape, t, i, is_static) => {
    shape.u     = ftok(t[i]);
    shape.e     = ftok(t[i + 1]);
    shape.group = parseInt(t[i + 2]);
    if (is_static) space.add_static_shape(shape);
    else space.add_shape(shape);
  };

  for (const raw of text.split('\n')) {
    const t = raw.trim().split(/\s+/);
    const cmd = t[0];
    if (!cmd || cmd[0] === '#') continue;

    switch (cmd) {
      case 'space':
        space = new CpSpace();
        CpShape.reset_id_counter();
        break;
      case 'iterations':
        space.iterations = parseInt(t[1]);
        break;
      case 'hash':
        space.resize_active_hash(ftok(t[1]), parseInt(t[2]));
        space.resize_static_hash(ftok(t[1]), parseInt(t[2]));
        break;
      case 'gravity':
        space.gravity = cpv(ftok(t[1]), ftok(t[2]));
        break;
      case 'static':
        named[t[1]] = new CpBody(Infinity, Infinity);
        break;
      case 'body': {
        const [name, add, x, y, a, m, kind] = [t[1], t[2] === '1', ftok(t[3]), ftok(t[4]), ftok(t[5]), ftok(t[6]), t[7]];
        let moment;
        if (kind === 'moment') moment = ftok(t[8]);
        else if (kind === 'circle') moment = cpMomentForCircle(m, ftok(t[8]), 0, cpvzero());
        else moment = cpMomentForPoly(m, verts_of(t, 8)[0], cpvzero());
        const body = new CpBody(m, moment);
        body.p = cpv(x, y);
        if (a !== 0) body.set_angle(a);
        if (add) space.add_body(body);
        named[name] = body;
        break;
      }
      case 'seg':
        shape_props(CpShape.segment(find(t[1]), cpv(ftok(t[3]), ftok(t[4])), cpv(ftok(t[5]), ftok(t[6])), ftok(t[7])), t, 8, t[2] === '1');
        break;
      case 'circle':
        shape_props(CpShape.circle(find(t[1]), ftok(t[3]), cpv(ftok(t[4]), ftok(t[5]))), t, 6, t[2] === '1');
        break;
      case 'poly': {
        const [verts, next] = verts_of(t, 3);
        shape_props(CpShape.poly(find(t[1]), verts, cpvzero()), t, next, t[2] === '1');
        break;
      }
      case 'pin':
        space.add_joint(new CpPinJoint(find(t[1]), find(t[2]), cpv(ftok(t[3]), ftok(t[4])), cpv(ftok(t[5]), ftok(t[6]))));
        break;
      case 'pivot':
        space.add_joint(new CpPivotJoint(find(t[1]), find(t[2]), cpv(ftok(t[3]), ftok(t[4]))));
        break;
      case 'record':
        recorded = t.slice(1).map(find);
        break;
      case 'output':
        full = t[1] === 'full';
        if (!full) every = parseInt(t[2]);
        break;
      case 'step':
        space.step(1 / 100.0);
        steps++;
        print_state();
        break;
      case 'resetf':
        find(t[1]).reset_forces();
        break;
      case 'torque': {
        const b = find(t[1]);
        b.t = F(b.t + ftok(t[2]));
        break;
      }
      case 'force':
        find(t[1]).apply_force(cpv(ftok(t[2]), ftok(t[3])), cpvzero());
        break;
      case 'follow': { // ChipmunkWorld::updateWheelsPosition
        const b = find(t[1]);
        const x = ftok(t[2]);
        const y = ftok(t[3]);
        const dx = F(x * 10.0 - b.p.x);
        const dy = F(y * 10.0 - b.p.y);
        b.p.x = F(b.p.x + F(dx / 5));
        b.p.y = F(b.p.y + F(dy / 5));
        break;
      }
      case 'place': { // Block::setPhysicsPosition
        const b = find(t[1]);
        b.p.x = F(ftok(t[2]) * 10.0);
        b.p.y = F(ftok(t[3]) * 10.0);
        break;
      }
      default:
        throw new Error(`unknown command ${cmd}`);
    }
  }
  return out;
}

module.exports = { load_chipmunk, run_scene, bits, hex };
