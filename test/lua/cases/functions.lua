-- closures and upvalues
local function counter()
  local n = 0
  return function() n = n + 1 return n end, function() return n end
end
local inc, get = counter()
inc() inc()
print(get(), inc(), get())
local fs = {}
for i = 1, 3 do fs[i] = function() return i end end
print(fs[1](), fs[2](), fs[3]())
fs = {}
for _, v in ipairs({'a', 'b'}) do fs[#fs + 1] = function() return v end end
print(fs[1](), fs[2]())
fs = {}
local j = 0
while j < 3 do
  j = j + 1
  local k = j * 10
  fs[j] = function() k = k + 1 return k end
end
print(fs[1](), fs[1](), fs[2](), fs[3]())
fs = {}
repeat
  local x = #fs
  fs[#fs + 1] = function() return x end
until x >= 2
print(fs[1](), fs[2](), fs[3]())
local shared = 0
local function a() shared = shared + 1 end
local function b() return shared end
a() a()
print(b())
local function outer()
  local v = 1
  local function mid()
    local function inner() v = v * 2 return v end
    return inner
  end
  return mid(), function() return v end
end
local f1, f2 = outer()
f1() f1()
print(f2())
-- recursion
local function fact(n) if n <= 1 then return 1 end return n * fact(n - 1) end
print(fact(10), fact(20))
function fib(n) if n < 2 then return n end return fib(n - 1) + fib(n - 2) end
print(fib(20))
local function depth(n) if n == 0 then return 0 end return 1 + depth(n - 1) end
print(depth(150))
-- varargs
local function va(...)
  local a, b = ...
  return select('#', ...), a, b, ...
end
print(va())
print(va(1))
print(va(1, nil, 3))
print((va(1, 2)))
local function pack(...) return {...}, select('#', ...) end
local p, n = pack(nil, nil)
print(#p, n)
-- compat 'arg' table
local function old(...) return arg and arg.n, arg and arg[1], arg and #arg end
print(old('x', 'y'))
print(old())
local function new(...) return arg, ... end
print(new(1, 2))
local function both(a, ...) return a, arg.n, arg[1] end
print(both(1, 2, 3))
-- multiple assignment and results
local x, y, z = 1, 2
print(x, y, z)
x, y = y, x
print(x, y)
local function two() return 1, 2 end
x, y, z = two()
print(x, y, z)
x, y, z = two(), 10
print(x, y, z)
x, y, z = 0, two()
print(x, y, z)
x, y = (two())
print(x, y)
local t = {}
local i = 1
i, t[i] = i + 1, 20
print(i, t[1], t[2])
t = {}
t.a, t.b, t.a = 1, 2, 3
print(t.a, t.b)
local q = 1
q, q = 2, 3
print(q)
-- methods
local obj = {name = 'obj'}
function obj:get(x) return self.name .. (x or '') end
function obj.static(x) return x end
print(obj:get(), obj:get('!'), obj.get(obj, '?'), obj.static(5))
local o2 = {v = {name = 'inner', get = obj.get}}
print(o2.v:get('#'))
-- call syntax
local function id(...) return ... end
print(id"str", id[[long]], id{1}[1], #id{1, 2, 3})
print(type(id), type(print), id(id)(5))
-- functions as values
local ops = {add = function(a, b) return a + b end, ['mul'] = function(a, b) return a * b end}
print(ops.add(2, 3), ops['mul'](2, 3))
print((function(...) return select('#', ...) end)(1, 2, 3))
-- tail-ish calls
local function loop(n, acc) if n == 0 then return acc end return loop(n - 1, acc + n) end
print(loop(100, 0))
-- string methods are not available (no string library)
print(pcall(function() return ("x"):upper() end))
print(pcall(function() local s = "x" return s:len() end))
