-- deep calls
local function depth(n) if n == 0 then return 0 end return 1 + depth(n - 1) end
print(depth(1000))
local function sum(t, i) if i > #t then return 0 end return t[i] + sum(t, i + 1) end
local t = {}
for i = 1, 500 do t[i] = i end
print(sum(t, 1))
-- nested C calls (metamethods, pcall): limited to 200 like in C Lua
local deep = setmetatable({}, {__index = function(t, k) if k <= 0 then return 0 end return t[k - 1] + 1 end})
print(deep[150])
print(pcall(function() return deep[300] end))
local function nest(n) if n == 0 then return 'bottom' end return select(2, pcall(nest, n - 1)) end
print(nest(150))
print(nest(300))
local function iter_deep(n)
  local count = 0
  for v in function() if count > 0 then return nil end count = 1 return n > 0 and iter_deep(n - 1) or 0 end do return v + 1 end
end
print(iter_deep(100))
print(pcall(iter_deep, 300))
-- tostring/__tostring recursion
local rec = setmetatable({}, {})
getmetatable(rec).__tostring = function(self) return 'x' end
print(tostring(rec))
-- __concat chains and __eq/__lt via sort with metamethods
local V = {}
V.__lt = function(a, b) return a.v < b.v end
local list = {}
for i = 1, 50 do list[i] = setmetatable({v = (i * 37) % 50}, V) end
table.sort(list)
local out = {}
for i = 1, 10 do out[i] = list[i].v end
print(table.concat(out, ' '))
-- many locals and upvalues within the limits
local a1, a2, a3, a4, a5, a6, a7, a8, a9, a10 = 1, 2, 3, 4, 5, 6, 7, 8, 9, 10
local function up() return a1 + a2 + a3 + a4 + a5 + a6 + a7 + a8 + a9 + a10 end
print(up())
-- long concatenation and big tables
local parts = {}
for i = 1, 10000 do parts[i] = i % 10 end
local s = table.concat(parts)
print(#s)
local big = {}
for i = 1, 100000 do big[i] = i end
print(#big, big[100000])
for i = 1, 100000, 2 do big[i] = nil end
print(#big)
local h = {}
for i = 1, 10000 do h['k' .. i] = i end
local n = 0
for k, v in pairs(h) do n = n + v end
print(n)
for i = 1, 10000 do h['k' .. i] = nil end
print(next(h))
