// Runs the Lua script of every level (data/Levels) with LuaVM like X-Moto
// (main chunk, OnLoad(), Tick() 300 times, callbacks of the entities and
// zones, Tick() 100 more times; Game stubbed by corpus_prelude.lua, its
// functions returning 0, then 0, 0, 0) and compares the output with the one of
// the real Lua 5.1 (corpus_expected.json, see make_corpus_expected.js).
//
//   node test/lua/check_corpus.js [--verbose] [--perf] [level.lvl...]

const fs   = require('fs');
const path = require('path');
const { corpus, summary } = require('./corpus');
const { run_corpus_case } = require('./run_corpus_case');

const VERBOSE  = process.argv.includes('--verbose');
const PERF     = process.argv.includes('--perf');
const ONLY     = process.argv.slice(2).filter((a) => !a.startsWith('--'));
const expected = JSON.parse(fs.readFileSync(path.join(__dirname, 'corpus_expected.json'), 'utf8'));

const VARIANTS = [1, 3];
const stats = {};
for (const v of VARIANTS) stats[v] = { runs: 0, parse_ok: 0, parse_agree: 0, load_ok: 0, load_agree: 0, agree: 0, ended: 0, callbacks: 0 };
const broken = [];
const differences = [];
const timings = [];


for (const script of corpus()) {
  if (ONLY.length && !ONLY.includes(script.file)) continue;
  for (const results of VARIANTS) {
    const key = results == 1 ? script.file : `${script.file}#${results}`;
    const reference = expected[key];
    if (!reference) continue;
    const s = stats[results];
    s.runs += 1;

    const timing = {};
    const t0 = process.hrtime.bigint();
    let lines;
    try {
      lines = run_corpus_case(script.code, { timing, results });
    } catch (e) {
      lines = [`CRASH: ${e.stack}`];
    }
    const total_ms = Number(process.hrtime.bigint() - t0) / 1e6;
    if (results == 1 && timing.tick_ns !== undefined) timings.push({ file: script.file, tick_us: timing.tick_ns / 1000, total_ms });

    const actual = summary(lines);
    const head   = reference.head;

    const real_parse = reference.parse === 'PARSE: ok';
    if (real_parse) s.parse_ok += 1;
    if (real_parse === (actual.parse === 'PARSE: ok')) s.parse_agree += 1;
    if (results == 1 && !real_parse) broken.push(`${script.file}: ${reference.parse}`);

    const real_load = reference.load === 'LOAD: ok';
    if (real_load) s.load_ok += 1;
    if (real_parse && real_load === (actual.load === 'LOAD: ok')) s.load_agree += 1;
    if (results == 1 && real_parse && !real_load) broken.push(`${script.file}: ${reference.load}`);
    if (actual.hash === reference.hash && lines[lines.length - 1] === 'END') s.ended += 1;
    s.callbacks += lines.filter((line) => line.startsWith('CB ')).length;

    if (actual.hash === reference.hash) {
      s.agree += 1;
    } else {
      let i = 0;
      while (i < head.length && head[i] === lines[i]) i++;
      differences.push({ key, line: i + 1, real: head[i], vm: lines[i] });
    }
  }
}

for (const results of VARIANTS) {
  const s = stats[results];
  console.log(`Game stubs returning ${results == 1 ? '0' : '0, 0, 0'}: ${s.runs} scripts`);
  console.log(`  parse: ${s.parse_ok} parse with the real Lua, same result with LuaVM for ${s.parse_agree}/${s.runs}`);
  console.log(`  load:  ${s.load_ok} main chunks run with the real Lua, same result with LuaVM for ${s.load_agree}/${s.parse_ok}`);
  console.log(`  run:   same output (messages, errors, results of OnLoad/Tick/callbacks) for ${s.agree}/${s.runs}` +
              ` (${s.ended} reach the end of the 400 ticks, ${s.callbacks} callbacks called)`);
}
console.log(`\nscripts that fail with the real Lua too (${broken.length})${broken.length ? ':' : ''}`);
for (const line of broken) console.log('  ' + line);
if (differences.length) {
  console.log(`\ndifferences (${differences.length}):`);
  for (const d of differences.slice(0, VERBOSE ? differences.length : 20)) {
    console.log(`  ${d.key} line ${d.line}:\n    real Lua: ${d.real}\n    LuaVM:    ${d.vm}`);
  }
}
if (PERF) {
  timings.sort((a, b) => b.tick_us - a.tick_us);
  console.log('\nslowest Tick() (microseconds per call, average of 300):');
  for (const t of timings.slice(0, 15)) console.log(`  ${t.file.padEnd(14)} ${t.tick_us.toFixed(1).padStart(9)} us   (whole run ${t.total_ms.toFixed(0)} ms)`);
  const all = timings.map((t) => t.tick_us).sort((a, b) => a - b);
  if (all.length) console.log(`  median of ${all.length} scripts with a Tick(): ${all[Math.floor(all.length / 2)].toFixed(2)} us`);
}
process.exit(differences.length ? 1 : 0);
