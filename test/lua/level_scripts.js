// Extracts the Lua script of the X-Moto levels (data/Levels/*.lvl), like
// X-Moto does with libxml2 (xmlNodeGetContent of <level><script>): the text
// and the CDATA sections of the element, entities decoded, comments dropped,
// line ends normalized (CRLF and CR -> LF).
//
//   const { level_scripts } = require('./level_scripts')
//   level_scripts() -> [{ file, code, source }]  (source: external script file name, if any)

const fs   = require('fs');
const path = require('path');

const ROOT       = path.join(__dirname, '..', '..');
const LEVELS_DIR = path.join(ROOT, 'data', 'Levels');

function decode_file(buffer) {
  if (buffer[0] === 0xFF && buffer[1] === 0xFE) return buffer.slice(2).toString('utf16le');
  if (buffer[0] === 0xFE && buffer[1] === 0xFF) {
    const swapped = Buffer.from(buffer.slice(2));
    swapped.swap16();
    return swapped.toString('utf16le');
  }
  if (buffer[0] === 0xEF && buffer[1] === 0xBB && buffer[2] === 0xBF) return buffer.slice(3).toString('utf8');
  // ISO-8859-1 declared?
  const head = buffer.slice(0, 200).toString('latin1');
  if (/encoding\s*=\s*["'](iso-8859-1|latin-?1)["']/i.test(head)) return buffer.toString('latin1');
  return buffer.toString('utf8');
}

const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" };

function decode_entities(text) {
  return text.replace(/&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);/g, (all, name) => {
    if (name[0] === '#') {
      const code = name[1] === 'x' || name[1] === 'X' ? parseInt(name.slice(2), 16) : parseInt(name.slice(1), 10);
      return String.fromCodePoint(code);
    }
    return ENTITIES[name] !== undefined ? ENTITIES[name] : all;
  });
}

// Content of the element as libxml2's xmlNodeGetContent
function element_content(inner) {
  let out = '';
  let i   = 0;
  while (i < inner.length) {
    if (inner.startsWith('<![CDATA[', i)) {
      const end = inner.indexOf(']]>', i + 9);
      out += inner.slice(i + 9, end < 0 ? inner.length : end);
      i = end < 0 ? inner.length : end + 3;
    } else if (inner.startsWith('<!--', i)) {
      const end = inner.indexOf('-->', i + 4);
      i = end < 0 ? inner.length : end + 3;
    } else if (inner[i] === '<') {
      // nested element: keep its text content
      const end = inner.indexOf('>', i);
      i = end < 0 ? inner.length : end + 1;
    } else {
      let next = inner.indexOf('<', i);
      if (next < 0) next = inner.length;
      out += decode_entities(inner.slice(i, next));
      i = next;
    }
  }
  return out;
}

function extract_script(xml) {
  xml = xml.replace(/\r\n?/g, '\n');
  const match = /<script(\s[^>]*?)?(\/>|>([\s\S]*?)<\/script\s*>)/.exec(xml);
  if (!match) return null;
  const attributes = match[1] || '';
  const source     = /source\s*=\s*["']([^"']*)["']/.exec(attributes);
  return {
    code:   match[3] !== undefined ? element_content(match[3]) : '',
    source: source ? source[1] : null,
  };
}

function level_scripts(dir = LEVELS_DIR) {
  const result = [];
  for (const file of fs.readdirSync(dir).filter((f) => f.endsWith('.lvl')).sort()) {
    const script = extract_script(decode_file(fs.readFileSync(path.join(dir, file))));
    if (script) result.push(Object.assign({ file }, script));
  }
  return result;
}

module.exports = { level_scripts, extract_script, decode_file };
