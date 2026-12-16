// Runs a level script with LuaVM like corpus_driver.lua does with the real
// Lua (main chunk, OnLoad(), Tick() 300 times). Returns the output (lines).

const fs   = require('fs');
const path = require('path');
const { LuaVM, LuaError, LuaValue } = require('./lua_vm');

const PRELUDE = fs.readFileSync(path.join(__dirname, 'corpus_prelude.lua'), 'utf8');

function strings(name, args) {
  return args.map((v, i) => {
    const s = LuaVM.to_string(v);
    if (s === null) throw new LuaError(`bad argument #${i + 1} to '${name}' (string expected, got ${LuaVM.type(v)})`);
    return s;
  }).join('');
}

// code: JS string (decoded like the XML of the level)
function run_corpus_case(code, options = {}) {
  const results = options.results || 1;
  const lines = [];
  const out   = (text) => lines.push(...text.split('\n'));
  const vm    = new LuaVM({ print: out });
  let time    = 0;

  vm.register('Game', {
    Message: (...args) => { out('MSG: ' + strings('Message', args)); },
    Log:     (...args) => { out('LOG: ' + strings('Log', args)); },
    GetTime: () => time,
  });
  vm.load(PRELUDE.replace('STUB_RESULTS', results), 'prelude');

  const message = (e) => {
    if (!(e instanceof LuaError)) throw e;
    return e.message;
  };

  let main;
  try {
    main = vm.compile(LuaValue.to_bytes(code), '=level');
  } catch (e) {
    lines.push('PARSE ERROR: ' + message(e));
    return lines;
  }
  lines.push('PARSE: ok');
  try {
    vm.call_function(main);
  } catch (e) {
    lines.push('LOAD ERROR: ' + message(e));
    return lines;
  }
  lines.push('LOAD: ok');

  // X-Moto's scriptCallBool
  const call_bool = (name) => {
    if (!vm.has_function(name)) return [true, true];
    try {
      const results = vm.call(name);
      return [true, results[0] !== undefined && results[0] !== false];
    } catch (e) {
      return [false, message(e)];
    }
  };

  let [ok, r] = call_bool('OnLoad');
  if (!ok) { lines.push('ONLOAD ERROR: ' + r); return lines; }
  if (!r)  { lines.push('ONLOAD: false'); return lines; }

  const ticks = (from, to) => {
    for (let step = from; step <= to; step++) {
      time = step / 100;
      [ok, r] = call_bool('Tick');
      if (!ok) { lines.push(`TICK ${step} ERROR: ${r}`); return false; }
      if (!r)  { lines.push(`TICK ${step}: false`); return false; }
    }
    return true;
  };

  const t0 = process.hrtime.bigint();
  if (!ticks(1, 300)) return lines;
  if (options.timing) options.timing.tick_ns = Number(process.hrtime.bigint() - t0) / 300;
  lines.push('TICKS: ok');

  // callbacks of the entities and zones (X-Moto's scriptCallTblVoid), sorted by name
  const names = [];
  vm.globals.each((k, v) => { if (typeof k === 'string' && LuaVM.type(v) === 'table') names.push(k); });
  names.sort();
  const callbacks = ['Touch', 'TouchBy', 'OnEnter', 'OnEnterBy', 'OnLeave', 'OnLeaveBy', 'OnUse'];
  for (const name of names) {
    for (const cb of callbacks) {
      try {
        const results = cb.endsWith('By') ? vm.call_method(name, cb, 0) : vm.call_method(name, cb);
        if (results !== undefined) lines.push(`CB ${name}.${cb}: ok`);
      } catch (e) {
        lines.push(`CB ${name}.${cb} ERROR: ${message(e)}`);
      }
    }
  }
  // scriptCallVoidNumberArg
  for (const name of ['OnSomersault', 'OnWheel1Touchs', 'OnWheel2Touchs']) {
    if (!vm.has_function(name)) continue;
    try {
      vm.call(name, 1);
      lines.push(`CB ${name}: ok`);
    } catch (e) {
      lines.push(`CB ${name} ERROR: ${message(e)}`);
    }
  }

  if (!ticks(301, 400)) return lines;
  lines.push('END');
  return lines;
}

module.exports = { run_corpus_case };
