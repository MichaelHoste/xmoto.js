// Writes the indexes of the levels of data/Levels:
//  - data/Levels/levels.json: the id of each level (<level id="...">) => its
//    file. The game uses it to open the level of an official replay (.rpl).
//  - data/Levels/levels_list.json: [number, name] of each level (file
//    l<number>.lvl), by number: the list of levels of index.html (filter by
//    name), with the world records of records/records.json.
//
//   node test/replays/build_levels_index.js
const fs   = require('fs');
const path = require('path');

const dir   = path.join(__dirname, '..', '..', 'data', 'Levels');
const index = {};
const list  = [];

// (the entities of XML in a name, ex. "Tom &amp; Jerry")
const entities = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" };
const decode = (text) => text.replace(/&(#x[0-9a-f]+|#\d+|\w+);/gi, (m, e) =>
  e[0] === '#' ? String.fromCodePoint(e[1] === 'x' || e[1] === 'X' ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10)) : (entities[e] ?? m));

for (const file of fs.readdirSync(dir).filter((f) => f.endsWith('.lvl')).sort()) {
  const bytes = fs.readFileSync(path.join(dir, file));
  let xml;
  if (bytes[0] === 0xff && bytes[1] === 0xfe) {        // UTF-16 (a few levels), little endian
    xml = bytes.toString('utf16le');
  } else if (bytes[0] === 0xfe && bytes[1] === 0xff) { // big endian
    xml = Buffer.from(bytes).swap16().toString('utf16le');
  } else {
    xml = bytes.toString('utf8');
    if (xml.includes('�')) xml = bytes.toString('latin1'); // (a few levels aren't in UTF-8)
  }

  const id = xml.match(/<level\s[^>]*id="([^"]*)"/);
  if (id && !index[id[1]]) index[id[1]] = file;

  const number = file.match(/^l(\d+)\.lvl$/);
  if (!number) continue;
  const name = xml.match(/<info\b[^>]*>[\s\S]*?<name>([\s\S]*?)<\/name>/);
  list.push([Number(number[1]), name ? decode(name[1]).replace(/\s+/g, ' ').trim() : '']);
}
list.sort((a, b) => a[0] - b[0]);

fs.writeFileSync(path.join(dir, 'levels.json'), JSON.stringify(index) + '\n');
fs.writeFileSync(path.join(dir, 'levels_list.json'), '[\n' + list.map((l) => JSON.stringify(l)).join(',\n') + '\n]\n');
console.log(`${Object.keys(index).length} levels in data/Levels/levels.json, ${list.length} in data/Levels/levels_list.json`);
