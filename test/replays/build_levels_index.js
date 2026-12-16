// Writes data/Levels/levels.json: the id of each level (<level id="...">) =>
// its file. The game uses it to open the level of an official replay (.rpl).
//
//   node test/replays/build_levels_index.js
const fs   = require('fs');
const path = require('path');

const dir   = path.join(__dirname, '..', '..', 'data', 'Levels');
const index = {};
for (const file of fs.readdirSync(dir).filter((f) => f.endsWith('.lvl')).sort()) {
  const m = fs.readFileSync(path.join(dir, file), 'latin1').match(/<level\s[^>]*id="([^"]*)"/);
  if (m && !index[m[1]]) index[m[1]] = file;
}
fs.writeFileSync(path.join(dir, 'levels.json'), JSON.stringify(index) + '\n');
console.log(`${Object.keys(index).length} levels in data/Levels/levels.json`);
