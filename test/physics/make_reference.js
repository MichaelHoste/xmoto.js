// node test/physics/make_reference.js ref_sim_output.out > test/physics/reference/<name>.txt
// Keeps the columns of columns.js, every STEP_INTERVAL steps.
const fs = require('fs');
const { STEP_INTERVAL, COLUMNS } = require('./columns');

let header;
const lines = [COLUMNS.join(' ')];
for (const line of fs.readFileSync(process.argv[2], 'utf8').split('\n')) {
  if (!line) continue;
  if (line[0] === '#') { header = line.slice(1).trim().split(/\s+/); continue; }
  const values = line.split(' ');
  if (Number(values[0]) % STEP_INTERVAL !== 0) continue;
  lines.push(COLUMNS.map((c) => values[header.indexOf(c)]).join(' '));
}
process.stdout.write(lines.join('\n') + '\n');
