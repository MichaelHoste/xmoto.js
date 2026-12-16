-- length operator: borders of tables with holes (array + hash parts)
print(#{}, #{1}, #{1, 2, 3}, #{nil}, #{nil, nil}, #{1, nil}, #{nil, 2}, #{1, nil, 3}, #{1, 2, nil}, #{nil, nil, 3})
print(#{1, 2, 3, nil, 5}, #{1, nil, nil, nil, 5}, #{1, 2, 3, 4, 5, 6, 7, 8, nil, 10}, #{n = 1}, #{1, 2, x = 3})
local t = {}
t[1] = 1; t[2] = 2; t[4] = 4
print(#t)
t[4] = nil
print(#t)
t = {}
for i = 1, 10 do t[i] = i end
t[5] = nil
print(#t)
t[10] = nil
print(#t)
t[9] = nil t[8] = nil
print(#t)
t = {}
t[2] = 2
print(#t)
t[1] = 1
print(#t)
t[3] = 3
print(#t)
t = {}
t[3] = 3; t[2] = 2; t[1] = 1
print(#t)
t = {}
for i = 20, 1, -1 do t[i] = i end
print(#t)
t[20] = nil t[15] = nil
print(#t)
t = {}
t.x = 1; t.y = 2; t[1] = 1; t[2] = 2; t[3] = nil; t[4] = 4
print(#t)
t = {1, 2, 3}
t[5] = 5
print(#t)
t[4] = 4
print(#t)
t[7] = 7
print(#t)
t = {}
for i = 1, 100 do t[i] = i end
for i = 1, 100, 3 do t[i] = nil end
print(#t)
t = {}
for i = 1, 100 do t[i * 2] = i end
print(#t)
t = {}
for i = 1, 33 do t[i] = i end
t[17] = nil
print(#t)
t[33] = nil
print(#t)
t = {n = 0}
t[1] = 'a'; t[2] = 'b'; t[3] = 'c'
t[2] = nil
print(#t)
t = {}
t[1] = 1; t[2] = nil; t[3] = 3
print(#t)
t = {10, 20, 30, nil, 50, nil, nil, 80}
print(#t)
t[8] = nil
print(#t)
t = {}
t[-1] = 1; t[0] = 0; t[1.5] = 1.5
print(#t)
local big = {}
for i = 1, 1000 do big[i] = i end
for i = 1000, 501, -1 do big[i] = nil end
print(#big)
big[300] = nil
print(#big)
local u = {}
for i = 1, 8 do u[i] = i end
u.a = 1 u.b = 2 u.c = 3 u.d = 4 u.e = 5
u[8] = nil u[10] = 10
print(#u)
local w = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17}
w[17] = nil
print(#w)
w[16] = nil w[18] = 18
print(#w)
local function count(...) return #{...} end
print(count(), count(1), count(nil), count(1, nil), count(nil, nil, 3), count(1, 2, nil, nil))
