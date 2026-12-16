local t = {10, 20, 30, x = 1, ["y"] = 2, [1 + 1] = 99}
print(t[1], t[2], t[3], t.x, t.y, t["x"])
t = {[1] = 'a', 'b'}
print(t[1])
t = {'b', [1] = 'a'}
print(t[1])
local function three() return 1, 2, 3 end
t = {three(), three()}
print(#t, t[1], t[2], t[4])
t = {three(), (three())}
print(#t)
t = {(three())}
print(#t)
t = {three(), x = 1}
print(#t)
local function none() end
t = {none(), none()}
print(#t, t[1])
t = {1, 2, 3, ...}
print(#t)
local list = {}
for i = 1, 120 do list[i] = i end
local big = {unpack(list)}
print(#big, big[1], big[60], big[120])
local lit = {1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,57,58,59,60, x = 1, 61, [62] = 'no', 62}
print(#lit, lit[50], lit[51], lit[61], lit[62], lit.x)
local nested = {a = {b = {c = 'deep'}}, {1, {2, {3}}}}
print(nested.a.b.c, nested[1][2][2][1])
t = {}
t[1.0] = 'one'; t[2^53] = 'big'; t[-0] = 'zero'
print(t[1], t[2^53], t[0], t[-0])
t = {}
t["1"] = 'string'; t[1] = 'number'
print(t["1"], t[1])
t = {[true] = 'yes', [false] = 'no'}
print(t[true], t[false])
local k = {}
t[k] = 'table key'
print(t[k], t[{}])
t[print] = 'function key'
print(t[print])
print(pcall(function() local t = {} t[nil] = 1 end))
print(pcall(function() local t = {} t[0/0] = 1 end))
print(pcall(function() return ({})[nil] end))
print(rawget({}, 0/0))
-- next / pairs / ipairs
t = {1, 2, 3, nil, 5}
local s = 0
for i, v in ipairs(t) do s = s + v end
print(s)
s = 0
local n = 0
for k, v in pairs({a = 1, b = 2, c = 3, 10, 20}) do s = s + v n = n + 1 end
print(s, n)
print(next({}), next({1}), next({1}, 1))
print(pcall(next, {}, 'nope'))
t = {1, 2, 3, a = 1, b = 2}
for k in pairs(t) do t[k] = nil end
print(next(t))
t = {}
for i = 1, 10 do t[i] = i end
n = 0
for k, v in pairs(t) do n = n + k end
print(n)
for i, v in ipairs({'a', 'b', nil, 'd'}) do print(i, v) end
-- unpack / select
print(unpack({1, 2, 3}))
print(unpack({1, 2, 3}, 2))
print(unpack({1, 2, 3}, 2, 5))
print(unpack({1, 2, 3}, 3, 1))
print(unpack({}, 1, 0))
print(select('#'), select('#', nil, nil), select(2, 'a', 'b', 'c'), select(-1, 'a', 'b', 'c'))
print(select(5, 'a', 'b'))
print(pcall(select, 0, 'a'))
print(pcall(select, -5, 'a'))
print(select('#', unpack({1, nil, 3})))
-- rawequal, rawget, rawset
t = setmetatable({}, {__index = function() return 'meta' end, __newindex = function() end})
print(t.x, rawget(t, 'x'))
t.y = 1
print(rawget(t, 'y'))
rawset(t, 'y', 2)
print(rawget(t, 'y'), t.y)
print(rawequal(t, t), rawequal(t, {}), rawequal(1, 1), rawequal('a', 'a'), rawequal(1, '1'))
print(pcall(rawset, t, nil, 1))
print(pcall(rawget, 1, 1))
print(pcall(rawequal, 1))
