// Performance of LuaVM on the level scripts: time per Tick() call (after a
// warm-up) and time to load (parse + compile + run the main chunk).
//   node test/lua/bench.js [count]

const fs   = require('fs');
const path = require('path');
const { corpus } = require('./corpus');
const { LuaVM } = require('./lua_vm');

const PRELUDE = fs.readFileSync(path.join(__dirname, 'corpus_prelude.lua'), 'utf8').replace('STUB_RESULTS', '3');
const COUNT   = Number(process.argv[2]) || 10;

function setup(code) {
  let time = 0;
  const vm = new LuaVM({ print: () => {} });
  vm.register('Game', { Message: () => {}, Log: () => {}, GetTime: () => time });
  vm.load(PRELUDE, 'prelude');
  const t0 = process.hrtime.bigint();
  vm.load(code, 'level');
  const load_ms = Number(process.hrtime.bigint() - t0) / 1e6;
  if (vm.has_function('OnLoad')) vm.call('OnLoad');
  return { vm, load_ms, set_time: (t) => { time = t; } };
}

const results = [];
for (const script of corpus()) {
  let env;
  try { env = setup(script.code); } catch (e) { continue; }
  if (!env.vm.has_function('Tick')) continue;
  let step = 0;
  const tick = () => { step++; env.set_time(step / 100); env.vm.call('Tick'); };
  try {
    for (let i = 0; i < 300; i++) tick(); // warm-up
    const n  = 2000;
    const t0 = process.hrtime.bigint();
    for (let i = 0; i < n; i++) tick();
    results.push({ file: script.file, tick_us: Number(process.hrtime.bigint() - t0) / n / 1000, load_ms: env.load_ms, size: script.code.length });
  } catch (e) {
    // scripts that fail with the stubs
  }
}

results.sort((a, b) => b.tick_us - a.tick_us);
console.log(`Tick() of ${results.length} scripts, after 300 calls of warm-up, average of 2000 calls:`);
for (const r of results.slice(0, COUNT)) console.log(`  ${r.file.padEnd(12)} ${r.tick_us.toFixed(2).padStart(8)} us/tick`);
const ticks = results.map((r) => r.tick_us).sort((a, b) => a - b);
console.log(`  median ${ticks[Math.floor(ticks.length / 2)].toFixed(3)} us, total of all scripts for one tick each: ${ticks.reduce((a, b) => a + b, 0).toFixed(0)} us`);

results.sort((a, b) => b.load_ms - a.load_ms);
console.log('\nslowest loads (parse + compile + main chunk, cold):');
for (const r of results.slice(0, 5)) console.log(`  ${r.file.padEnd(12)} ${r.load_ms.toFixed(1).padStart(8)} ms  (${r.size} chars)`);
