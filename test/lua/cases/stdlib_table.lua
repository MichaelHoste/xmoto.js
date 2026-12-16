local t = {}
table.insert(t, 'a')
table.insert(t, 'c')
table.insert(t, 2, 'b')
table.insert(t, 1, 'z')
print(table.concat(t, ','), #t)
table.insert(t, 10, 'far')
print(#t, t[10])
print(table.remove(t), table.remove(t, 1), table.concat(t, ','))
print(table.remove({}), select('#', table.remove({})), table.remove({}, 1), select('#', table.remove({1}, 5)))
local r = {1, 2, 3}
print(table.remove(r, 2), table.concat(r, ' '), #r)
print(table.concat({}), table.concat({1, 2, 3}), table.concat({1, 2, 3}, ', ', 2), table.concat({1, 2, 3}, ', ', 2, 2), table.concat({1, 2, 3}, '-', 3, 2))
print(table.concat({1.5, 'x', 2^53}, ' '), table.concat({'a', 'b'}, 3))
print(table.getn({1, 2, 3}), table.getn({}), table.maxn({1, 2, [10] = 3, [3.5] = 4, x = 5}), table.maxn({}), table.maxn({[-1] = 1}))
local sorted = {5, 3, 8, 1, 9, 2, 7, 4, 6, 0}
table.sort(sorted)
print(table.concat(sorted, ' '))
table.sort(sorted, function(a, b) return a > b end)
print(table.concat(sorted, ' '))
local words = {'banana', 'apple', 'Cherry', 'date', 'apple'}
table.sort(words)
print(table.concat(words, ' '))
local records = {}
for i = 1, 30 do records[i] = {key = (i * 7) % 10, id = i} end
table.sort(records, function(a, b) return a.key < b.key end)
local out = {}
for i, rec in ipairs(records) do out[i] = rec.key .. ':' .. rec.id end
print(table.concat(out, ' '))
local big = {}
for i = 1, 200 do big[i] = (i * 7919) % 211 end
table.sort(big)
local okay = true
for i = 2, #big do if big[i - 1] > big[i] then okay = false end end
print(okay, big[1], big[200])
local calls = 0
table.sort({3, 1, 2}, function(a, b) calls = calls + 1 return a < b end)
print(calls)
print(pcall(table.sort, {1, 2, 3, 4, 5}, function(a, b) return true end))
local sorted_one = {1}
table.sort(sorted_one)
table.sort({})
print(sorted_one[1])
local fe = {}
table.foreachi({'a', 'b', 'c'}, function(i, v) fe[#fe + 1] = i .. v end)
print(table.concat(fe, ' '))
print(table.foreachi({'a', 'b', 'c'}, function(i, v) if v == 'b' then return i end end))
local sum = 0
table.foreach({1, 2, 3}, function(k, v) sum = sum + v end)
print(sum, table.foreach({x = 1}, function(k, v) return k .. v end))
print(pcall(table.setn, {}, 1))
print(unpack({1, 2, 3}))
-- table functions with holes
local holes = {1, 2, nil, 4}
print(#holes, table.getn(holes))
table.insert(holes, 5)
print(holes[5], #holes)
-- nil insert keeps length
local ni = {1, 2}
table.insert(ni, nil)
print(#ni)
table.insert(ni, 1, nil)
print(#ni, ni[1], ni[2])
