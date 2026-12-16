// Downloads the world records of xmoto.org (one replay per level, room "WR")
// into records/ (not in git): records/records.json (level file => record) and
// the replays. The game shows "Watch the record" and "Race the record" for
// every level that has one.
//
// The list of the records comes from X-Moto's own cache by default
// (~/.cache/xmoto/webhighscores1.xml, written when X-Moto checks the
// high-scores), or from --list=<file or url>.
//
// Usage:
//   node test/replays/download_world_records.js
//   node test/replays/download_world_records.js --list=https://xmoto.org/highscores.xml
//   node test/replays/download_world_records.js --limit=20     # the first 20 levels only
//
// Already downloaded replays are kept (run it again to get the new records).
// records/ is not deployed by deploy.sh (it's not in git), but deploy.sh keeps
// it on the server: upload it with
//   rsync -r --progress records/ deploy@xmoto.io:/home/deploy/apps/xmoto_js/records/

const fs    = require('fs');
const os    = require('os');
const path  = require('path');
const https = require('https');

const ROOT    = path.join(__dirname, '..', '..');
const RECORDS = path.join(ROOT, 'records');
const WORKERS = 4;

function parseArgs() {
  const args = { list: path.join(os.homedir(), '.cache', 'xmoto', 'webhighscores1.xml'), limit: 0 };
  for (const arg of process.argv.slice(2)) {
    const m = arg.match(/^--([^=]+)=(.*)$/);
    if (m) args[m[1]] = /^\d+$/.test(m[2]) ? Number(m[2]) : m[2];
  }
  return args;
}

function get(url, redirects = 3) {
  return new Promise((resolve, reject) => {
    https.get(url, { headers: { 'User-Agent': 'XMoto.js world-record mirror' } }, (res) => {
      if ([301, 302, 303, 307, 308].includes(res.statusCode) && res.headers.location && redirects > 0) {
        res.resume();
        resolve(get(new URL(res.headers.location, url).toString(), redirects - 1));
        return;
      }
      if (res.statusCode !== 200) { res.resume(); reject(new Error(`${url}: HTTP ${res.statusCode}`)); return; }
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => resolve(Buffer.concat(chunks)));
      res.on('error', reject);
    }).on('error', reject);
  });
}

// "0:13:88" (minutes:seconds:hundredths) => hundredths
function parseTime(text) {
  const [m, s, c] = text.split(':').map(Number);
  return (m * 60 + s) * 100 + c;
}

const attr = (tag, name) => {
  const m = tag.match(new RegExp(`\\s${name}="([^"]*)"`));
  return m ? m[1].replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&') : '';
};

// The header of a .rpl: version (0, 1 or 3), endianness guard, level id
function replayLevelId(bytes) {
  if (bytes.length < 7 || ![0, 1, 3].includes(bytes[0]) || bytes.readInt32LE(1) !== 0x12345678) return null;
  return bytes.toString('latin1', 6, 6 + bytes[5]);
}

async function main() {
  const args   = parseArgs();
  const levels = JSON.parse(fs.readFileSync(path.join(ROOT, 'data', 'Levels', 'levels.json'), 'utf8'));
  const xml    = /^https?:/.test(args.list) ? (await get(args.list)).toString('utf8') : fs.readFileSync(args.list, 'utf8');

  let list = (xml.match(/<worldrecord\s[^>]*>/g) || []).map((tag) => ({
    id:     attr(tag, 'level_id'),
    player: attr(tag, 'player'),
    time:   parseTime(attr(tag, 'time')),
    date:   attr(tag, 'date'),
    url:    attr(tag, 'replay'),
  })).filter((r) => levels[r.id] && /^https:\/\/download\.xmoto\.org\/.*\/replay_\d+\.rpl$/.test(r.url));
  if (args.limit) list = list.slice(0, args.limit);

  fs.mkdirSync(RECORDS, { recursive: true });
  const indexFile = path.join(RECORDS, 'records.json');
  const records   = fs.existsSync(indexFile) ? JSON.parse(fs.readFileSync(indexFile, 'utf8')) : {};

  console.log(`${list.length} world records of levels of XMoto.js (from ${args.list})`);
  let cursor = 0, done = 0, downloaded = 0, failed = 0;

  async function worker() {
    let record;
    while ((record = list[cursor++]) !== undefined) {
      const file   = path.basename(record.url);
      const target = path.join(RECORDS, file);
      try {
        if (!fs.existsSync(target)) {
          let bytes, error;
          for (let attempt = 0; attempt < 3 && !bytes; attempt++) {
            try { bytes = await get(record.url); } catch (e) { error = e; await new Promise((r) => setTimeout(r, 1000 * (attempt + 1))); }
          }
          if (!bytes) throw error;
          if (replayLevelId(bytes) !== record.id) throw new Error(`not a replay of ${record.id}`);
          fs.writeFileSync(target + '.part', bytes);
          fs.renameSync(target + '.part', target);
          downloaded++;
        }
        records[levels[record.id]] = { id: record.id, player: record.player, time: record.time, date: record.date, replay: file };
      } catch (e) {
        failed++;
        console.log(`  ✗ ${record.id}: ${e.message}`);
      }
      if (++done % 100 === 0) console.log(`  … ${done}/${list.length}`);
    }
  }

  await Promise.all(Array.from({ length: WORKERS }, worker));

  const sorted = {};
  for (const key of Object.keys(records).sort()) sorted[key] = records[key];
  fs.writeFileSync(indexFile, JSON.stringify(sorted) + '\n');

  const size = fs.readdirSync(RECORDS).reduce((s, f) => s + fs.statSync(path.join(RECORDS, f)).size, 0);
  console.log(`Done: ${Object.keys(sorted).length} records in records/ (${downloaded} downloaded now, ${failed} failed, ${(size / 1048576).toFixed(0)} MB)`);
}

main().catch((e) => { console.error(e); process.exit(1); });
