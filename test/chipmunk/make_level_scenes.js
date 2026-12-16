// Plays the levels with physics blocks with the code of X-Moto
// (reference_simulator/xm_blocks, see build.sh) and saves the outputs in
// test/chipmunk/reference_levels/ (see level_scenes.js).
//
//   XM_BLOCKS=/path/to/xm_blocks node test/chipmunk/make_level_scenes.js [level names...]

const fs   = require('fs');
const os   = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { physics_levels, parse_level, level_commands, raw_level } = require('./level_scenes');

const XM_BLOCKS = process.env.XM_BLOCKS || path.join(__dirname, 'reference_simulator', 'build', 'xm_blocks');
const OUT       = path.join(__dirname, 'reference_levels');
const TMP       = fs.mkdtempSync(path.join(os.tmpdir(), 'xm_blocks_'));

fs.mkdirSync(OUT, { recursive: true });
const only = process.argv.slice(2);
for (const { name, file } of physics_levels()) {
  if (only.length && !only.includes(name)) continue;
  const level = parse_level(file);
  const input = path.join(TMP, `${name}.txt`);
  fs.writeFileSync(input, raw_level(level, level_commands(level)));
  const output = execFileSync(XM_BLOCKS, [input], { maxBuffer: 1 << 30 });
  fs.writeFileSync(path.join(OUT, `${name}.txt`), output);
  console.log(`${name}: ${output.length} bytes`);
}
fs.rmSync(TMP, { recursive: true, force: true });
