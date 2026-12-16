// The levels with physics blocks (data/Levels/*.lvl), played with
// PhysicsBlocks (src/level_elements/physics_blocks.coffee) and with the code
// of X-Moto (reference_simulator/xm_blocks.cpp): the same commands (wheels of
// a bike driving through the level, a torque, a SetBlockPos) for both.
//
//   const { physics_levels, parse_level, level_commands, raw_level, run_level } = require('./level_scenes')

const fs   = require('fs');
const path = require('path');

const ROOT       = path.join(__dirname, '..', '..');
const LEVELS_DIR = path.join(ROOT, 'data', 'Levels');
const F          = Math.fround;
const STEPS      = 1000;
const NONE       = '\\N';

function decode_file(buffer) {
  if (buffer[0] === 0xEF && buffer[1] === 0xBB && buffer[2] === 0xBF) return buffer.slice(3).toString('utf8');
  const head = buffer.slice(0, 200).toString('latin1');
  if (/encoding\s*=\s*["'](iso-8859-1|latin-?1)["']/i.test(head)) return buffer.toString('latin1');
  return buffer.toString('utf8');
}

const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" };
function decode_entities(text) {
  return text.replace(/&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);/g, (all, name) => {
    if (name[0] === '#') return String.fromCodePoint(name[1] === 'x' || name[1] === 'X' ? parseInt(name.slice(2), 16) : parseInt(name.slice(1), 10));
    return ENTITIES[name] !== undefined ? ENTITIES[name] : all;
  });
}

function attributes(tag) {
  const attrs = {};
  for (const m of tag.matchAll(/([A-Za-z_][\w.-]*)\s*=\s*(?:"([^"]*)"|'([^']*)')/g)) {
    attrs[m[1]] = decode_entities(m[2] !== undefined ? m[2] : m[3]);
  }
  return attrs;
}

// first <name ...> tag in the text: its attributes, or null
function first_tag(text, name) {
  const m = text.match(new RegExp(`<${name}(\\s[^>]*)?/?>`));
  return m ? attributes(m[0].slice(name.length + 1)) : null;
}

function elements(text, name) {
  const out = [];
  const re  = new RegExp(`<${name}(\\s[^>]*?)?(/>|>([\\s\\S]*?)</${name}\\s*>)`, 'g');
  for (const m of text.matchAll(re)) out.push({ attrs: attributes(m[1] || ''), inner: m[3] || '' });
  return out;
}

const val = (attrs, name) => (attrs && attrs[name] !== undefined ? attrs[name] : null);

// The descriptions of PhysicsBlocks.parse (same fields, strings), and the
// player start
function parse_level(file) {
  let xml = decode_file(fs.readFileSync(file));
  xml = xml.replace(/<!--[\s\S]*?-->/g, '').replace(/<script[\s\S]*?<\/script>/g, '');

  const blocks = elements(xml, 'block').map(({ attrs, inner }) => {
    const position  = first_tag(inner, 'position');
    const physics   = first_tag(inner, 'physics');
    const collision = first_tag(inner, 'collision');
    return {
      id:          val(attrs, 'id') || '',
      x:           val(position, 'x') || '0',
      y:           val(position, 'y') || '0',
      background:  val(position, 'background') === 'true',
      dynamic:     val(position, 'dynamic') === 'true',
      physics:     val(position, 'physics') === 'true',
      layerid:     val(position, 'layerid') || '-1',
      has_physics: !!physics,
      mass:        val(physics, 'mass'),
      friction:    val(physics, 'friction'),
      elasticity:  val(physics, 'elasticity'),
      collision:   collision ? { type: val(collision, 'type') || 'None', radius: val(collision, 'radius') || '0.0' } : null,
      vertices:    elements(inner, 'vertex').map(({ attrs: v }) => ({ x: val(v, 'x') || '0', y: val(v, 'y') || '0' })),
    };
  });

  const joints = [];
  let start = { x: 0, y: 0 };
  for (const { attrs, inner } of elements(xml, 'entity')) {
    const position = first_tag(inner, 'position');
    if (attrs.typeid === 'PlayerStart' && position) start = { x: parseFloat(position.x), y: parseFloat(position.y) };
    if (attrs.typeid !== 'Joint') continue;
    const joint = first_tag(inner, 'joint');
    joints.push({
      id:    val(attrs, 'id') || '',
      x:     val(position, 'x') || '0',
      y:     val(position, 'y') || '0',
      type:  val(joint, 'type') || '',
      start: val(joint, 'connection-start') || '',
      end:   val(joint, 'connection-end') || '',
    });
  }

  const l = first_tag(xml, 'limits');
  const limits = l
    ? { left: val(l, 'left') || '-50', right: val(l, 'right') || '50', top: val(l, 'top') || '50', bottom: val(l, 'bottom') || '-50' }
    : { left: '-50', right: '50', top: '50', bottom: '-50' };

  return { descriptions: { blocks, joints, limits }, start };
}

function physics_levels() {
  return fs.readdirSync(LEVELS_DIR).filter((f) => f.endsWith('.lvl')).sort()
    .filter((f) => fs.readFileSync(path.join(LEVELS_DIR, f), 'latin1').includes('physics="true"'))
    .map((f) => ({ name: f.replace(/\.lvl$/, ''), file: path.join(LEVELS_DIR, f) }));
}

const fmt = (x) => (Object.is(x, -0) ? '-0' : String(x));

// Wheels of a bike that drives from the start of the level to the right and
// back (bumps), a torque on the first physics block, then a SetBlockPos of it
function level_commands({ descriptions, start }, steps = STEPS) {
  const first = descriptions.blocks.find((b) => b.physics);
  const wheel = (t) => {
    const x = t < 6 ? start.x + 2.0 * t : start.x + 12 - 2.0 * (t - 6);
    const y = start.y + 0.2 + 0.4 * Math.abs(Math.sin(t * 2));
    return [F(x + 0.75), F(y), F(x - 0.75), F(y)];
  };
  const commands = [['build', ...wheel(0)], ['output', 'digest', '250']];
  for (let s = 1; s <= steps; s++) {
    commands.push(['step']);
    if (first && s >= 100 && s < 300) commands.push(['torque', first.id, '1500']);
    if (first && s === 500) commands.push(['setpos', first.id, fmt(F(parseFloat(first.x) + 0.25)), fmt(F(parseFloat(first.y) + 0.5))]);
    if (s === 700) commands.push(['gravity', '1.5', '-9.81']);
    commands.push(['wheels', ...wheel(s / 100)]);
  }
  return commands;
}

// Input of xm_blocks
function raw_level({ descriptions }, commands) {
  const n = (v) => (v === null || v === undefined ? NONE : v);
  const lines = [];
  const l = descriptions.limits;
  lines.push(['limits', l.left, l.right, l.top, l.bottom]);
  for (const b of descriptions.blocks) {
    lines.push(['block', b.id, b.x, b.y, b.background ? 'true' : 'false', b.dynamic ? 'true' : 'false', b.physics ? 'true' : 'false',
      b.layerid, b.has_physics ? '1' : '0', n(b.mass), n(b.friction), n(b.elasticity),
      b.collision ? '1' : '0', b.collision ? b.collision.type : NONE, b.collision ? b.collision.radius : NONE]);
    for (const v of b.vertices) lines.push(['vertex', v.x, v.y]);
  }
  for (const j of descriptions.joints) lines.push(['joint', j.id, j.x, j.y, j.type, j.start, j.end]);
  lines.push(['settings', '9.81', '0.35']);
  return lines.concat(commands).map((fields) => fields.map(fmt).join('\t')).join('\n') + '\n';
}

// The blocks of the game (Blocks.parse + init_dynamic_states, without PIXI)
function js_blocks(descriptions) {
  const blocks = [];
  for (const d of descriptions.blocks) {
    if (d.vertices.length < 3) continue;
    const block = {
      id: d.id,
      position: { x: parseFloat(d.x), y: parseFloat(d.y), dynamic: d.dynamic, physics: d.physics, background: d.background },
      vertices: d.vertices.map((v) => ({ x: parseFloat(v.x.replaceAll('--', '-')), y: parseFloat(v.y.replaceAll('--', '-')) })),
    };
    let vertices = block.vertices.map((v) => ({ x: F(v.x), y: F(v.y) }));
    const position = { x: F(block.position.x), y: F(block.position.y) };
    if (d.physics) {
      let tx = F(0), ty = F(0);
      for (const v of vertices) { tx = F(tx + v.x); ty = F(ty + v.y); }
      const mdx = F(tx / vertices.length), mdy = F(ty / vertices.length);
      vertices = vertices.map((v) => ({ x: F(v.x - mdx), y: F(v.y - mdy) }));
      position.x = F(position.x + mdx);
      position.y = F(position.y + mdy);
    }
    block.dynamic_state = {
      dynamic: d.dynamic || d.physics, vertices, initial: { x: position.x, y: position.y }, position,
      rotation: F(0), center: { x: F(0), y: F(0) }, moved: false,
    };
    blocks.push(block);
  }
  return blocks;
}

// Runs the commands with PhysicsBlocks; returns the lines that xm_blocks prints
function run_level(cp, level, commands) {
  const { PhysicsBlocks } = cp;
  const in_file_order = js_blocks(level.descriptions);
  const stub = {
    blocks: {
      in_file_order,
      // Blocks.set_block_position / set_block_rotation (without the lines)
      set_block_position: (block, x, y) => {
        const s = block.dynamic_state;
        if (!s.dynamic) return;
        s.position = { x: F(F(x) - s.center.x), y: F(F(y) - s.center.y) };
      },
      set_block_rotation: (block, angle) => {
        const s = block.dynamic_state;
        if (!s.dynamic) return;
        s.rotation = F(angle);
      },
    },
    moto: {
      physics: {
        state:   { front_wheel: { x: 0, y: 0 }, rear_wheel: { x: 0, y: 0 } },
        p:       { bike_wheel_radius: 0.35 },
        gravity: { x: 0, y: -9.81 },
      },
    },
  };
  const moto = stub.moto;
  const physics_blocks = new PhysicsBlocks(stub).set_descriptions(level.descriptions);
  const out = [];
  let steps = 0, full = true, every = 250;

  const f32 = new Float32Array(1), u32 = new Uint32Array(f32.buffer);
  const bits = (v) => { f32[0] = v; return u32[0]; };

  const print_state = () => {
    const values = [];
    for (const b of physics_blocks.space.bodies) values.push(b.p.x, b.p.y, b.a, b.v.x, b.v.y, b.w);
    for (const pb of physics_blocks.blocks) {
      const state   = pb.js_block && pb.js_block.dynamic_state;
      const current = state && !pb.offset ? state : pb;
      values.push(current.position.x, current.position.y, current.rotation, 0, 0, 0);
    }
    if (full || steps % every === 0) out.push(`${steps} ${values.map((v) => bits(v).toString(16).padStart(8, '0')).join(' ')}`);
    if (!full) {
      let h = 2166136261;
      for (const v of values) {
        const u = bits(v);
        for (let byte = 0; byte < 4; byte++) {
          h ^= (u >>> (8 * byte)) & 0xff;
          h = Math.imul(h, 16777619) >>> 0;
        }
      }
      out.push(`d ${steps} ${h.toString(16).padStart(8, '0')}`);
    }
  };

  const set_wheels = (c) => {
    moto.physics.state.front_wheel = { x: F(parseFloat(c[1])), y: F(parseFloat(c[2])) };
    moto.physics.state.rear_wheel  = { x: F(parseFloat(c[3])), y: F(parseFloat(c[4])) };
  };

  for (const c of commands) {
    switch (c[0]) {
      case 'build':
        set_wheels(c);
        physics_blocks.init([moto]);
        break;
      case 'output':
        full = c[1] === 'full';
        if (!full) every = parseInt(c[2]);
        break;
      case 'step':
        physics_blocks.step();
        steps++;
        print_state();
        break;
      case 'wheels':
        set_wheels(c);
        physics_blocks.update_wheels([moto]);
        break;
      case 'torque':
        physics_blocks.apply_torque(c[1], parseInt(c[2]));
        break;
      case 'setpos': { // Scene::SetBlockPos: the block of the game, then the body
        const block = in_file_order.find((b) => b.id === c[1]);
        if (block) stub.blocks.set_block_position(block, F(parseFloat(c[2])), F(parseFloat(c[3])));
        physics_blocks.set_position(c[1], F(parseFloat(c[2])), F(parseFloat(c[3])));
        break;
      }
      case 'gravity':
        physics_blocks.set_gravity(F(parseFloat(c[1])), F(parseFloat(c[2])));
        break;
    }
  }
  return out;
}

module.exports = { physics_levels, parse_level, level_commands, raw_level, run_level, STEPS };
