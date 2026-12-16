// Loads the Lua interpreter (src/lua/*.coffee) in node.
//   const { LuaVM, LuaTable, LuaError } = require('./lua_vm')

const fs   = require('fs');
const path = require('path');
const { execSync } = require('child_process');

const ROOT    = path.join(__dirname, '..', '..');
const SOURCES = fs.readdirSync(path.join(ROOT, 'src', 'lua'))
  .filter((file) => file.endsWith('.coffee'))
  .sort()
  .map((file) => path.join(ROOT, 'src', 'lua', file));

const coffee = path.join(ROOT, 'node_modules', '.bin', 'coffee');
const js     = execSync(`cat ${SOURCES.join(' ')} | ${coffee} -b -c -s`, { maxBuffer: 64 * 1024 * 1024 }).toString();

module.exports = new Function(`${js}\nreturn { LuaVM, LuaTable, LuaError, LuaValue, LuaFunction, LuaParser, LuaLexer };`)();
