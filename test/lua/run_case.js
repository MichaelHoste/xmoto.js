// Runs a Lua file with LuaVM like driver.lua does with the real Lua.
// Returns the output (lines).

const { LuaVM, LuaError, LuaValue } = require('./lua_vm');

function run_case(code, prelude) {
  const lines = [];
  const vm    = new LuaVM({ print: (text) => lines.push(...text.split('\n')) });

  const report = (prefix, e) => {
    if (!(e instanceof LuaError)) throw e;
    lines.push(prefix + e.message);
  };

  if (prelude) vm.load(prelude, 'prelude');

  let main;
  try {
    main = vm.compile(LuaValue.to_bytes(code), '=level');
  } catch (e) {
    report('SYNTAX ERROR: ', e);
    return lines;
  }
  try {
    vm.call_function(main);
  } catch (e) {
    report('ERROR: ', e);
  }
  return lines;
}

module.exports = { run_case };
