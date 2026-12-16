// Scripts of the corpus: the <script> of every level (data/Levels/*.lvl).
// 3 levels (l1, l73, l74: the tutorials) only name an external file
// (<script source="TutorialN.lvs"/>) which isn't in data/: it's taken from a
// clone of X-Moto (XMOTO_DIR, bin/Levels/) when there is one, read like
// X-Moto's loadScriptFile (empty lines dropped).

const fs   = require('fs');
const path = require('path');
const crypto = require('crypto');
const { level_scripts } = require('./level_scripts');

const XMOTO_DIR = process.env.XMOTO_DIR || '/private/tmp/claude-501/s/417596604114/scratchpad/src/xmoto';

function corpus() {
  const scripts = [];
  for (const level of level_scripts()) {
    let code = level.code;
    if (level.source) {
      const file = path.join(XMOTO_DIR, 'bin', 'Levels', level.source);
      if (!fs.existsSync(file)) continue;
      code = fs.readFileSync(file, 'utf8').split(/\r?\n/).filter((line) => line.length > 0).map((line) => line + '\n').join('');
    }
    scripts.push({ file: level.file, source: level.source, code });
  }
  return scripts;
}

// Stored summary of an output: count, hash and first lines
function summary(lines) {
  const hash = crypto.createHash('sha1').update(lines.join('\n')).digest('hex');
  const parse = lines.find((line) => line.startsWith('PARSE')) || null;
  const load  = lines.find((line) => line.startsWith('LOAD')) || null;
  return { count: lines.length, hash, parse, load, head: lines.slice(0, 12) };
}

module.exports = { corpus, summary };
