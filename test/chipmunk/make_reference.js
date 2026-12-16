// Runs the scenes of test/chipmunk/scenes/ with the C Chipmunk of X-Moto
// (reference_simulator/cp_sim, see build.sh) and saves the outputs in
// test/chipmunk/reference/.
//
//   CP_SIM=/path/to/cp_sim node test/chipmunk/make_reference.js [scene names...]

const fs   = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const CP_SIM = process.env.CP_SIM || path.join(__dirname, 'reference_simulator', 'build', 'cp_sim');
const SCENES = path.join(__dirname, 'scenes');
const OUT    = path.join(__dirname, 'reference');

fs.mkdirSync(OUT, { recursive: true });
const only = process.argv.slice(2);
for (const file of fs.readdirSync(SCENES).filter((f) => f.endsWith('.txt')).sort()) {
  const name = file.replace(/\.txt$/, '');
  if (only.length && !only.includes(name)) continue;
  const output = execFileSync(CP_SIM, [path.join(SCENES, file)], { maxBuffer: 1 << 30 });
  fs.writeFileSync(path.join(OUT, file), output);
  console.log(`${name}: ${output.toString().split('\n').length - 1} lines`);
}
