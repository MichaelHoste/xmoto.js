local a, b = 7, 2
print(a + b, a - b, a * b, a / b, a % b, a ^ b, -a, - -a)
print(2 ^ 3 ^ 2, -2 ^ 2, (-2) ^ 2, 2 ^ -1, 1 + 2 * 3 - 4 / 2)
print(1 .. 2 .. 3, "a" .. "b" .. "c" .. 1 + 2)
print(1 < 2, 1 <= 1, 2 > 1, 2 >= 3, 1 == 1, 1 ~= 1, not nil, not 0, not not nil)
print(1 and 2, nil and 2, false or 3, nil or false, 1 or error("x"), nil and error("x"))
print(0/0 == 0/0, 0/0 ~= 0/0, math.huge == math.huge, -0 == 0)
print(2^53 + 1 == 2^53, 0.1 + 0.2 == 0.3, 3 % math.huge, -3 % math.huge, 3 % -math.huge)
print(math.huge % 2 ~= math.huge % 2, 5.3 % 1 < 0.31)
for i = -3, 3 do print(i, i % 3, i % -3, i % 2.5, (i / 2) % 1) end
local x = 10
x = x + 1; x = x * 2; x = x - 0.5; x = x / 3; print(x)
print(1e308 + 1e308, -1e308 - 1e308, 1e-320 / 1e10)
print(pow, math.pow(2, 10), math.pow(1, 0/0), math.pow(-1, math.huge), 2^0.5 == math.sqrt(2))
