-- line numbers of the errors in multi-line code
print(pcall(function()
  local t = nil
  return t
    .x
end))
print(pcall(function()
  return 1 +
    nil
end))
print(pcall(function()
  local f
  f(
    1,
    2
  )
end))
print(pcall(function()
  local t = {}
  t.a.b
    .c = 1
end))
print(pcall(function()
  local t
  t.x =
    1
end))
print(pcall(function()
  local t = {}
  t.x = {
    a = 1,
    b = nil + 1,
  }
end))
print(pcall(function()
  return 'a' ..
    'b' ..
    {}
end))
print(pcall(function()
  local a = {}
  if a <
     1 then end
end))
print(pcall(function()
  for i = 1,
    'x' do end
end))
print(pcall(function()
  for i = 1, 2
    do local x = nil + i end
end))
print(pcall(function()
  local obj = {}
  obj:
    method()
end))
print(pcall(function()
  local obj
  obj --
    :method()
end))
print(pcall(function()
  error(
    'msg'
  )
end))
print(pcall(function()
  local x = undefined_a
    + undefined_b
end))
print(pcall(function()
  local t = {}
  return #t.x
end))
print(pcall(function()
  local x = - nil_global
end))
print(pcall(function()
  local t = {}
  t[nil] = 1
end))
print(pcall(function()
  local t = {
    [nil] = 1
  }
end))
print(pcall(function()
  local f = function() end
  local x = f() .. 'x'
end))
print(pcall(function() return math.floor(
  nil) end))
