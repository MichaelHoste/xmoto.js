local mt = {}
local V = {}
function V.new(x, y) return setmetatable({x = x, y = y}, mt) end
mt.__add = function(a, b) return V.new(a.x + b.x, a.y + b.y) end
mt.__sub = function(a, b) return V.new(a.x - b.x, a.y - b.y) end
mt.__mul = function(a, b)
  if type(a) == 'number' then return V.new(a * b.x, a * b.y) end
  if type(b) == 'number' then return V.new(a.x * b, a.y * b) end
  return a.x * b.x + a.y * b.y
end
mt.__div = function(a, b) return 'div' end
mt.__mod = function(a, b) return 'mod' end
mt.__pow = function(a, b) return 'pow' end
mt.__unm = function(a, b) return V.new(-a.x, -a.y), rawequal(a, b) end
mt.__len = function(a) return 'len' end
mt.__concat = function(a, b)
  local sa = type(a) == 'table' and ('V(' .. a.x .. ',' .. a.y .. ')') or a
  local sb = type(b) == 'table' and ('V(' .. b.x .. ',' .. b.y .. ')') or b
  return sa .. sb
end
mt.__eq = function(a, b) return a.x == b.x and a.y == b.y end
mt.__lt = function(a, b) return a.x < b.x end
mt.__le = function(a, b) return a.x <= b.x end
mt.__tostring = function(a) return 'V(' .. a.x .. ',' .. a.y .. ')' end
mt.__call = function(self, a, b) return 'called', self.x, a, b end
mt.__index = function(t, k) return 'missing ' .. k end
local a, b = V.new(1, 2), V.new(3, 4)
print(tostring(a + b), tostring(a - b), a * b, tostring(2 * a), tostring(a * 3))
print(a / b, a % b, a ^ b, a / 1, 1 % a, 2 ^ a)
print(tostring(-a), #a, #"abc")
print(a .. b, a .. '!', '!' .. a, 1 .. a, a .. 1 .. 2)
print(a == b, a == V.new(1, 2), a ~= V.new(1, 2), a == 1)
print(a < b, a <= b, a > b, a >= b)
print(a(10, 20))
print(a.z, a.x)
print(tostring(a), print == print)
-- __index chains
local base = {greet = function(self) return 'hello ' .. self.name end, kind = 'base'}
local derived = setmetatable({kind = 'derived'}, {__index = base})
local inst = setmetatable({name = 'inst'}, {__index = derived})
print(inst:greet(), inst.kind, base.kind, inst.nothing)
-- __newindex
local log = {}
local proxy = setmetatable({}, {__newindex = function(t, k, v) log[#log + 1] = k rawset(t, k, v * 2) end})
proxy.a = 1 proxy.b = 2 proxy.a = 5
print(proxy.a, proxy.b, #log)
local store = {}
local redirect = setmetatable({}, {__newindex = store})
redirect.x = 42
print(rawget(redirect, 'x'), store.x)
-- __eq only between tables with the same metamethod
local e1 = setmetatable({}, {__eq = function() return true end})
local e2 = setmetatable({}, {__eq = function() return true end})
local eqf = function() return true end
local e3 = setmetatable({}, {__eq = eqf})
local e4 = setmetatable({}, {__eq = eqf})
print(e1 == e2, e3 == e4, e3 == {}, e3 ~= e4)
-- __le falls back to not __lt
local lt_only = {__lt = function(a, b) return a.v < b.v end}
local l1, l2 = setmetatable({v = 1}, lt_only), setmetatable({v = 2}, lt_only)
print(l1 < l2, l1 <= l2, l2 <= l1, l1 >= l2)
print(pcall(function() return setmetatable({}, {__lt = function() return true end}) < setmetatable({}, {__lt = function() return true end}) end))
-- __len is not used for tables in 5.1
local lenmt = setmetatable({1, 2}, {__len = function() return 99 end})
print(#lenmt)
-- __metatable
local protected = setmetatable({}, {__metatable = 'locked'})
print(getmetatable(protected))
print(pcall(setmetatable, protected, {}))
print(getmetatable('abc'), getmetatable(1), getmetatable({}))
-- __tostring and print
local named = setmetatable({}, {__tostring = function() return 'NAMED' end})
print(named, tostring(named))
local bad = setmetatable({}, {__tostring = function() return 42 end})
print(tostring(bad))
local worse = setmetatable({}, {__tostring = function() return {} end})
print(pcall(print, worse))
-- __call chains and errors
local callable = setmetatable({}, {__call = function(self, ...) return select('#', ...) end})
print(callable(), callable(1, 2), pcall(callable, 1))
local notcallable = setmetatable({}, {__call = 1})
print(pcall(function() return notcallable() end))
-- __index on a non-table value (loop)
local chain = setmetatable({}, {__index = setmetatable({}, {__index = setmetatable({}, {__index = {deep = 'yes'}})})})
print(chain.deep)
local loop = {}
setmetatable(loop, {__index = loop})
print(loop.x)
local loop2 = setmetatable({}, {})
getmetatable(loop2).__index = setmetatable({}, getmetatable(loop2))
print(pcall(function() return loop2.x end))
-- metatable on _G
setmetatable(_G, {__index = function(t, k) return 'global ' .. k end})
print(undefined_global)
setmetatable(_G, nil)
print(undefined_global)
local strict = setmetatable({}, {__newindex = function(t, k) error('assign to ' .. k, 2) end})
print(pcall(function() strict.x = 1 end))
-- arithmetic metamethod from the second operand, with strings
local m2 = setmetatable({}, {__add = function(a, b) return 'add', type(a), type(b) end})
print('10' + m2, m2 + '10', 5 + m2)
print(pcall(function() return {} + m2 end))
print(pcall(function() return m2 < m2 end))
print(pcall(function() return m2 .. {} end))
print(setmetatable({}, {__concat = function(a, b) return 'cat' end}) .. 'x' .. 'y')
print('x' .. setmetatable({}, {__concat = function(a, b) return type(a) .. type(b) end}) .. 'y')
