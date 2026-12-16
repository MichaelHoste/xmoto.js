// Tests of the JS API of LuaVM (src/lua/lua_interpreter.coffee).
//   node test/lua/check_api.js

const assert = require('assert');
const { LuaVM, LuaTable, LuaError } = require('./lua_vm');

let count = 0;
function test(name, fn) {
  try {
    fn();
    count += 1;
  } catch (e) {
    console.log(`FAIL ${name}\n${e.stack}`);
    process.exitCode = 1;
  }
}

function error_of(fn) {
  try { fn(); } catch (e) { return e; }
  throw new Error('no error');
}

test('load, globals, print', () => {
  const out = [];
  const vm  = new LuaVM({ print: (text) => out.push(text) });
  const results = vm.load('x = 1 + 1 print("x", x, nil, 1.5) return x, "two"');
  assert.deepStrictEqual(results, [2, 'two']);
  assert.deepStrictEqual(out, ['x\t2\tnil\t1.5']);
  assert.strictEqual(vm.get_global('x'), 2);
  vm.set_global('y', 'hello');
  assert.deepStrictEqual(vm.load('return y .. "!"'), ['hello!']);
  assert.strictEqual(vm.get_global('nothing'), undefined);
  assert(vm.get_global('math') instanceof LuaTable);
});

test('only base, math and table', () => {
  const vm = new LuaVM();
  for (const name of ['string', 'os', 'io', 'debug', 'package', 'require', 'dofile', 'loadfile', 'module']) {
    assert.strictEqual(vm.get_global(name), undefined, name);
  }
  const e = error_of(() => vm.load('local n = string.len("x")'));
  assert(e instanceof LuaError);
  assert.strictEqual(e.message, "level:1: attempt to index global 'string' (a nil value)");
});

test('register, call, results', () => {
  const vm = new LuaVM();
  const calls = [];
  vm.register('Game', {
    GetTime:  () => 1.5,
    Nothing:  () => undefined,
    Several:  () => [1, null, 'x'],
    Record:   (...args) => { calls.push(args); },
  });
  vm.load(`
    function Tick()
      Game.Record(Game.GetTime(), select('#', Game.Nothing()), Game.Several())
      return true
    end
    function Args(...) return select('#', ...), ... end
  `);
  assert(vm.has_function('Tick'));
  assert(!vm.has_function('OnLoad'));
  assert(!vm.has_function('Game'));
  assert.deepStrictEqual(vm.call('Tick'), [true]);
  assert.deepStrictEqual(calls, [[1.5, 0, 1, undefined, 'x']]);
  assert.deepStrictEqual(vm.call('Args', 1, undefined, 'a', null), [4, 1, undefined, 'a', undefined]);
  // the JS functions get the arguments given (extra ones undefined)
  vm.load('Game.Record() Game.Record(nil, nil)');
  assert.deepStrictEqual(calls.slice(1), [[], [undefined, undefined]]);
});

test('call_method (scriptCallTblVoid)', () => {
  const vm  = new LuaVM();
  const out = [];
  vm.register('Game', { Message: (text) => { out.push(text); } });
  vm.load(`
    Strawberry1 = {}
    function Strawberry1.Touch() Game.Message("touched") end
    function Strawberry1.TouchBy(player) Game.Message("by " .. player) end
    NotATable = 5
    Proxy = setmetatable({}, { __index = function(t, k) if k == 'OnEnter' then return function() Game.Message('proxy') end end end })
  `);
  assert.deepStrictEqual(vm.call_method('Strawberry1', 'Touch'), []);
  assert.deepStrictEqual(vm.call_method('Strawberry1', 'TouchBy', 0), []);
  assert.strictEqual(vm.call_method('Strawberry1', 'OnEnter'), undefined);
  assert.strictEqual(vm.call_method('Missing', 'Touch'), undefined);
  assert.strictEqual(vm.call_method('NotATable', 'Touch'), undefined);
  assert.deepStrictEqual(vm.call_method('Proxy', 'OnEnter'), []);
  assert.deepStrictEqual(out, ['touched', 'by 0', 'proxy']);
});

test('errors of Lua functions', () => {
  const vm = new LuaVM();
  vm.load('function Tick()\n  local t = nil\n  return t.x\nend\nfunction Fail() error("custom") end\nfunction Obj() error({}) end');
  let e = error_of(() => vm.call('Tick'));
  assert(e instanceof LuaError);
  assert.strictEqual(e.message, "level:3: attempt to index local 't' (a nil value)");
  e = error_of(() => vm.call('Fail'));
  assert.strictEqual(e.message, 'level:5: custom');
  assert.strictEqual(e.value, 'level:5: custom');
  e = error_of(() => vm.call('Obj'));
  assert(e.value instanceof LuaTable);
  assert.strictEqual(e.message, '(error object is a table value)');
  e = error_of(() => vm.call('Missing'));
  assert.strictEqual(e.message, "attempt to call global 'Missing' (a nil value)");
  e = error_of(() => vm.load('x = = 1', 'my level'));
  assert.strictEqual(e.message, "my level:1: unexpected symbol near '='");
  // the VM still works after errors
  assert.deepStrictEqual(vm.load('return 1'), [1]);
  assert.strictEqual(vm.depth, 0);
});

test('errors of JS functions become Lua errors where they are called', () => {
  const vm = new LuaVM();
  vm.register('Game', {
    SetGravity: (x, y) => {
      if (LuaVM.to_number(x) === null) throw new LuaError(`bad argument #1 to 'SetGravity' (number expected, got ${LuaVM.type(x)})`);
    },
    Crash: () => { throw new Error('js failure'); },
    Accents: () => { throw new LuaError('déjà vu'); },
    Stack: () => { const f = () => f(); f(); },
  });
  vm.load(`
    function A()
      Game.SetGravity(nil, 1)
    end
    function B()
      return pcall(Game.SetGravity, nil)
    end
    function C()
      return pcall(function()
        Game.SetGravity({})
      end)
    end
    function D() Game.Crash() end
    function E() return pcall(Game.Stack) end
    function F() return pcall(Game.Accents) end
  `);
  let e = error_of(() => vm.call('A'));
  assert(e instanceof LuaError);
  assert.strictEqual(e.message, "level:3: bad argument #1 to 'SetGravity' (number expected, got nil)");
  // called directly by pcall: no position (like luaL_error)
  assert.deepStrictEqual(vm.call('B'), [false, "bad argument #1 to 'SetGravity' (number expected, got nil)"]);
  assert.deepStrictEqual(vm.call('C'), [false, "level:10: bad argument #1 to 'SetGravity' (number expected, got table)"]);
  e = error_of(() => vm.call('D'));
  assert.strictEqual(e.message, 'level:13: js failure');
  assert.deepStrictEqual(vm.call('E'), [false, 'stack overflow']);
  assert.deepStrictEqual(vm.call('F'), [false, 'déjà vu']);
  e = error_of(() => vm.load('Game.Accents()'));
  assert.strictEqual(e.message, 'level:1: déjà vu');
});

test('JS function calling back into Lua', () => {
  const vm = new LuaVM();
  vm.register('Host', {
    CallBack: (name) => vm.call(name)[0] * 2,
  });
  vm.load('function Inner() return 21 end function Bad() error("inner error") end');
  assert.deepStrictEqual(vm.load('return Host.CallBack("Inner")'), [42]);
  // a Lua error raised by the nested call keeps its own position
  assert.deepStrictEqual(vm.load('return pcall(Host.CallBack, "Bad")'), [false, 'level:1: inner error']);
});

test('conversions', () => {
  assert.strictEqual(LuaVM.to_number(5), 5);
  assert.strictEqual(LuaVM.to_number(' 0x10 '), 16);
  assert.strictEqual(LuaVM.to_number('1e2'), 100);
  assert.strictEqual(LuaVM.to_number('abc'), null);
  assert.strictEqual(LuaVM.to_number(undefined), null);
  assert.strictEqual(LuaVM.to_number(true), null);
  assert.strictEqual(LuaVM.to_number({}), null);
  assert.strictEqual(LuaVM.to_string(3), '3');
  assert.strictEqual(LuaVM.to_string(0.1), '0.1');
  assert.strictEqual(LuaVM.to_string(1e15), '1e+15');
  assert.strictEqual(LuaVM.to_string('x'), 'x');
  assert.strictEqual(LuaVM.to_string(undefined), null);
  assert.strictEqual(LuaVM.to_string(false), null);
  assert.strictEqual(LuaVM.type(new LuaTable()), 'table');
  assert.strictEqual(LuaVM.type(() => 1), 'function');
});

test('unicode strings (UTF-8 inside Lua, JS strings outside)', () => {
  const out = [];
  const vm  = new LuaVM({ print: (text) => out.push(text) });
  const got = [];
  vm.register('Game', { Message: (text) => { got.push(text); }, Name: () => 'Zoé' });
  vm.load('local s = "Été ☃" Game.Message(s .. " " .. #s) print(Game.Name(), #Game.Name()) T = { ["clé"] = 1 }');
  assert.deepStrictEqual(got, ['Été ☃ 9']);
  assert.deepStrictEqual(out, ['Zoé\t4']);
  vm.set_global('greeting', 'héllo');
  assert.deepStrictEqual(vm.load('return #greeting, greeting'), [6, 'héllo']);
  assert.deepStrictEqual(vm.call_function(vm.load('return function(s) return s .. "!" end')[0], 'à'), ['à!']);
});

test('independent VMs', () => {
  const a = new LuaVM();
  const b = new LuaVM();
  a.load('x = 1 math.randomseed(5)');
  b.load('x = 2');
  assert.deepStrictEqual(a.load('return x'), [1]);
  assert.deepStrictEqual(b.load('return x'), [2]);
  a.load('math.floor = nil');
  assert.deepStrictEqual(b.load('return math.floor(1.5)'), [1]);
});

test('LuaTable', () => {
  const t = new LuaTable();
  t.set(1, 'a'); t.set(2, 'b'); t.set('k', 'v'); t.set(4, 'd');
  assert.strictEqual(t.get(1), 'a');
  assert.strictEqual(t.get('k'), 'v');
  assert.strictEqual(t.get('missing'), undefined);
  assert.strictEqual(t.length(), 4);
  const seen = [];
  t.each((k, v) => seen.push([k, v]));
  assert.deepStrictEqual(seen, [[1, 'a'], [2, 'b'], [4, 'd'], ['k', 'v']]);
  t.set(4, undefined);
  assert.strictEqual(t.length(), 2);
  assert.throws(() => t.set(undefined, 1), LuaError);
  const vm = new LuaVM();
  vm.set_global('T', t);
  assert.deepStrictEqual(vm.load('return #T, T.k, T[2]'), [2, 'v', 'b']);
});

test('math.random is deterministic (glibc rand())', () => {
  const vm = new LuaVM();
  // srand(1) of glibc: first rand() values are 1804289383, 846930886, 1681692777
  const r = vm.load('return math.random(), math.random(), math.random()');
  assert.deepStrictEqual(r, [1804289383 / 2147483647, 846930886 / 2147483647, 1681692777 / 2147483647]);
  const vm2 = new LuaVM();
  assert.deepStrictEqual(vm2.load('math.randomseed(42) return math.random(100)'), new LuaVM().load('math.randomseed(42) return math.random(100)'));
});

test('performance: a small Tick() 100 times per second', () => {
  const vm = new LuaVM();
  let time = 0;
  vm.register('Game', { GetTime: () => time, SetBlockPos: () => {} });
  vm.load(`
    local blocks = {}
    for i = 1, 20 do blocks[i] = { x = i, y = 0 } end
    function Tick()
      local t = Game.GetTime()
      for i, b in ipairs(blocks) do
        b.y = math.sin(t + i) * 2
        Game.SetBlockPos("block" .. i, b.x, b.y)
      end
      return true
    end
  `);
  for (let i = 0; i < 1000; i++) { time = i / 100; vm.call('Tick'); }
  const t0 = process.hrtime.bigint();
  for (let i = 0; i < 10000; i++) { time = i / 100; vm.call('Tick'); }
  const us = Number(process.hrtime.bigint() - t0) / 10000 / 1000;
  assert(us < 200, `${us} us per Tick`);
});

console.log(`${count} API tests passed${process.exitCode ? ', some FAILED' : ''}`);
