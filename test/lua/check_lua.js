// Differential tests of the Lua interpreter (src/lua): each case of
// test/lua/cases/*.lua is run with LuaVM and its output compared with the
// output of the real Lua 5.1 (test/lua/expected/*.txt, see make_expected.js).
//
//   node test/lua/check_lua.js [case-name] [--verbose]

const fs   = require('fs');
const path = require('path');
const { run_case } = require('./run_case');

const CASES    = path.join(__dirname, 'cases');
const EXPECTED = path.join(__dirname, 'expected');
const VERBOSE  = process.argv.includes('--verbose');
const ONLY     = process.argv.slice(2).filter((a) => !a.startsWith('--'));

let passed = 0;
let failed = 0;

for (const file of fs.readdirSync(CASES).filter((f) => f.endsWith('.lua')).sort()) {
  const name = file.replace(/\.lua$/, '');
  if (ONLY.length && !ONLY.includes(name)) continue;

  const code     = fs.readFileSync(path.join(CASES, file), 'utf8');
  const expected = fs.readFileSync(path.join(EXPECTED, `${name}.txt`), 'utf8').split('\n');
  expected.pop(); // last newline
  const actual = run_case(code);

  // compare line by line
  const diffs = [];
  for (let i = 0; i < Math.max(expected.length, actual.length); i++) {
    if (expected[i] !== actual[i]) diffs.push({ line: i + 1, expected: expected[i], actual: actual[i] });
  }
  const lines = expected.length;
  if (diffs.length === 0) {
    passed += 1;
    console.log(`ok   ${name} (${lines} lines)`);
  } else {
    failed += 1;
    console.log(`FAIL ${name}: ${diffs.length} different line(s) of ${lines}`);
    for (const diff of diffs.slice(0, VERBOSE ? diffs.length : 5)) {
      console.log(`  line ${diff.line}:`);
      console.log(`    real Lua: ${diff.expected}`);
      console.log(`    LuaVM:    ${diff.actual}`);
    }
  }
}

console.log(`\n${passed} passed, ${failed} failed`);
process.exit(failed ? 1 : 0);
