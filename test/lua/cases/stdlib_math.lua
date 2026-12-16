local values = {0, 1, -1, 0.5, -0.5, 2, 10, 100, 1e-10, 3.7, -3.7, 1e20}
local fns = {'abs', 'ceil', 'floor', 'sqrt', 'exp', 'log', 'log10', 'sin', 'cos', 'tan', 'asin', 'acos', 'atan', 'sinh', 'cosh', 'tanh', 'deg', 'rad'}
for _, name in ipairs(fns) do
  local out = {}
  for i, v in ipairs(values) do out[i] = tostring(math[name](v)) end
  print(name, table.concat(out, ' '))
end
print(math.atan2(1, 1), math.atan2(-1, -1), math.atan2(0, -1), math.atan2(1, 0), math.atan2(0, 0))
print(math.fmod(7, 3), math.fmod(-7, 3), math.fmod(7, -3), math.fmod(5.5, 2), math.fmod(1, 0) ~= math.fmod(1, 0))
print(math.mod(7, 3), math.mod == math.fmod)
print(math.modf(3.7), math.modf(-3.7), math.modf(5), math.modf(math.huge), math.modf(-0.5))
print(math.pow(2, 8), math.pow(2, 0.5), math.pow(-8, 1/3) ~= math.pow(-8, 1/3), math.pow(0, 0), math.pow(0, -1))
print(math.frexp(8), math.frexp(1), math.frexp(0.3), math.frexp(-5), math.frexp(0), math.frexp(1e-310))
print(math.ldexp(1, 3), math.ldexp(0.5, 1), math.ldexp(3, -2), math.ldexp(1, 1024), math.ldexp(1, -1074), math.ldexp(1.5, 2.9))
print(math.min(3, 1, 2), math.max(3, 1, 2), math.min(1), math.max(-1, -5), math.min(1, 0/0) ~= math.min(1, 0/0), math.max(0/0, 1))
print(math.huge, -math.huge, math.pi)
print(math.floor(-0.5), math.ceil(-0.5), math.floor(2^60 + 0.5), math.ceil(1e-300))
print(math.sqrt(-1) ~= math.sqrt(-1), math.log(0), math.log(-1) ~= math.log(-1), math.exp(1000))
-- random: types and ranges only (C rand() differs)
math.randomseed(42)
local ok = true
for i = 1, 1000 do
  local r = math.random()
  if r < 0 or r >= 1 then ok = false end
  local a = math.random(6)
  if a < 1 or a > 6 or a ~= math.floor(a) then ok = false end
  local b = math.random(-3, 3)
  if b < -3 or b > 3 or b ~= math.floor(b) then ok = false end
end
print(ok, math.random(1, 1), math.random(5, 5.9), math.random(1.9))
math.randomseed(7) local r1 = math.random() math.randomseed(7) print(r1 == math.random())
print(math.random(3, 3.5), pcall(math.random, 3.5, 3))
