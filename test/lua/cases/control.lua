for i = 1, 3 do print(i) end
for i = 3, 1, -1 do print(i) end
for i = 1, 0 do print('never') end
for i = 1, 2, 0.5 do print(i) end
for i = 0, 1, 0.1 do print(i) end
for i = 1, 0, -0.25 do print(i) end
for i = '1', '3' do print(i, type(i)) end
for i = 1, 3 do local i = i * 2 print(i) end
for i = 1, 5 do if i == 3 then break end print(i) end
local n = 0
for i = 1, 3 do for j = 1, 3 do if j == 2 then break end n = n + 1 end end
print(n)
for i = 1, math.huge do if i > 3 then break end print(i) end
for i = -math.huge, 0, math.huge do print(i) break end
local lim = 3
for i = 1, lim do lim = 1 print(i, lim) end
for i = 1, 3 do i = i * 10 print(i) end
local i = 'outer'
for i = 1, 2 do end
print(i)
-- while / repeat
local x = 0
while x < 5 do x = x + 1 if x == 4 then break end end
print(x)
repeat local y = x x = x - 1 until y <= 2
print(x)
repeat x = x + 1 if x > 10 then break end until false
print(x)
while true do break end
-- if chains
for v = 1, 5 do
  if v == 1 then print('one') elseif v == 2 then print('two') elseif v < 5 then print('small') else print('big') end
end
if nil then print('no') end
if false then print('no') else print('else') end
if 0 then print('zero is true') end
if '' then print('empty string is true') end
-- do blocks and shadowing
local s = 1
do local s = 2 print(s) end
print(s)
do local s = 3 do local s = 4 print(s) end print(s) end
-- return in the middle of loops
local function find(t, v) for i = 1, #t do if t[i] == v then return i end end return nil end
print(find({5, 6, 7}, 6), find({5}, 1))
local function first_even(t) for _, v in ipairs(t) do if v % 2 == 0 then return v end end end
print(first_even({1, 3, 4, 6}))
local function nested_return() while true do repeat do return 'deep' end until true end end
print(nested_return())
-- generic for with a custom iterator and state
local function range(n)
  return function(state, ctl) if ctl < state then return ctl + 1, ctl * 2 end end, n, 0
end
for a, b in range(3) do print(a, b) end
local function iter() local i = 0 return function() i = i + 1 if i <= 2 then return i end end end
for v in iter() do print('iter', v) end
for k, v, extra in pairs({'x'}) do print(k, v, extra) end
-- semicolons and empty statements
local z = 1; z = z + 1; print(z);
