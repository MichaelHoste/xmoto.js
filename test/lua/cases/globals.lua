-- only the base, math and table libraries (like X-Moto)
print(string, os, io, debug, package, require, dofile, loadfile, module)
print(type(coroutine), type(math), type(table), type(_G), _G == _G._G, _VERSION)
print(pcall(function() return string.format('%d', 1) end))
print(pcall(function() return os.time() end))
print(pcall(function() return io.write('x') end))
print(pcall(function() local s = string.rep('x', 2) end))
local names = {}
for k in pairs(math) do names[#names + 1] = k end
table.sort(names)
print(table.concat(names, ' '))
names = {}
for k in pairs(table) do names[#names + 1] = k end
table.sort(names)
print(table.concat(names, ' '))
names = {}
for k, v in pairs(_G) do if type(v) == 'function' then names[#names + 1] = k end end
table.sort(names)
print(table.concat(names, ' '))
print(type(gcinfo()), type(collectgarbage('count')), collectgarbage(), collectgarbage('collect'), collectgarbage('step'))
-- globals and environments
x = 1
print(x, _G.x, _G['x'], rawget(_G, 'x'))
_G.y = 2
print(y)
local env = {print = print}
local function f() z = 3 return z end
setfenv(f, env)
print(f(), env.z, z)
print(getfenv(f) == env, getfenv(print) == _G, getfenv() == _G, getfenv(1) == _G, getfenv(0) == _G)
local function g() setfenv(1, {print = print, tag = 'inner'}) print(tag) end
g()
print(tag)
local function h() return getfenv(2) end
print(h() == _G)
print(pcall(setfenv, print, {}))
local function k() local e = getfenv(1) return e end
print(k() == _G)
-- loadstring uses the global environment
local code = loadstring('return q')
q = 'from global'
print(code())
setfenv(code, {q = 'from env'})
print(code())
-- functions created inside a function with a custom env inherit it
local maker = function() return function() return w end end
setfenv(maker, {w = 'maker env'})
print(maker()())
-- _G is just a table
_G.print('via _G')
local saved = print
print = nil
saved(print)
print = saved
-- newproxy
local p = newproxy(true)
print(type(p), type(getmetatable(p)))
getmetatable(p).__index = function(t, k) return 'proxy ' .. k end
getmetatable(p).__len = function() return 7 end
print(p.x, #p)
local p2 = newproxy(p)
print(p2.y, getmetatable(p2) == getmetatable(p))
local p3 = newproxy(false)
print(type(p3), getmetatable(p3))
print(pcall(function() return p3.x end))
-- coroutine.running in the main thread
print(coroutine.running())
