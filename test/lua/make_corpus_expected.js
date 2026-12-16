// Runs every level script with the real Lua 5.1 (corpus_driver.lua) and stores
// the summaries of the outputs in corpus_expected.json (used by check_corpus.js).
//   LUA51=/path/to/lua node test/lua/make_corpus_expected.js

const fs   = require('fs');
const os   = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { corpus, summary } = require('./corpus');

const LUA = process.env.LUA51 || '/private/tmp/claude-501/s/417596604114/scratchpad/lua51/lua';
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'lua-corpus-'));

const expected = {};
for (const script of corpus()) {
  const file = path.join(TMP, script.file + '.lua');
  // the real Lua reads bytes: UTF-8, like the text that libxml2 gives to X-Moto
  fs.writeFileSync(file, script.code, 'utf8');
  for (const results of [1, 3]) {
    let output;
    try {
      output = execFileSync(LUA, [path.join(__dirname, 'corpus_driver.lua'), file, path.join(__dirname, 'corpus_prelude.lua'), String(results)], { timeout: 20000, maxBuffer: 256 * 1024 * 1024 }).toString();
    } catch (e) {
      output = (e.stdout ? e.stdout.toString() : '') + `CRASH: ${e.signal || e.status}\n`;
    }
    const lines = output.split('\n');
    lines.pop();
    expected[results == 1 ? script.file : `${script.file}#${results}`] = summary(lines);
  }
}
const json = '{\n' + Object.entries(expected).map(([k, v]) => `${JSON.stringify(k)}: ${JSON.stringify(v)}`).join(',\n') + '\n}\n';
fs.writeFileSync(path.join(__dirname, 'corpus_expected.json'), json);
fs.rmSync(TMP, { recursive: true });
console.log(`${Object.keys(expected).length} scripts`);
