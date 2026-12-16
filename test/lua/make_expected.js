// Runs the cases (test/lua/cases/*.lua) with the real Lua 5.1 and stores the
// outputs in test/lua/expected/*.txt (used by check_lua.js).
//
//   LUA51=/path/to/lua node test/lua/make_expected.js
//
// The real Lua 5.1 is the one vendored by X-Moto (vendor/lua/lua), built with:
//   clang -O2 -DLUA_USE_POSIX -o lua $(ls vendor/lua/lua/*.c | grep -v luac.c) -lm

const fs   = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const LUA   = process.env.LUA51 || '/private/tmp/claude-501/s/417596604114/scratchpad/lua51/lua';
const CASES = path.join(__dirname, 'cases');
const OUT   = path.join(__dirname, 'expected');

for (const file of fs.readdirSync(CASES).filter((f) => f.endsWith('.lua')).sort()) {
  const output = execFileSync(LUA, [path.join(__dirname, 'driver.lua'), path.join(CASES, file)]).toString();
  fs.writeFileSync(path.join(OUT, file.replace(/\.lua$/, '.txt')), output);
  console.log(`${file}: ${output.split('\n').length - 1} lines`);
}
