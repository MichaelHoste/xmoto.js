-- Runs a level script with the real Lua 5.1 like X-Moto (see check_corpus.js):
-- main chunk, OnLoad(), then Tick() 300 times (Game.GetTime() = step / 100).
--   lua corpus_driver.lua script.lua corpus_prelude.lua
local path, prelude_path, results = arg[1], arg[2], arg[3] or '1'

local function read(p)
  local file = assert(io.open(p, 'rb'))
  local code = file:read('*a')
  file:close()
  return code
end

local code    = read(path)
local prelude = read(prelude_path):gsub('STUB_RESULTS', results)

local print, tostring, loadstring, pcall, type, next, sort, ipairs = print, tostring, loadstring, pcall, type, next, table.sort, ipairs

debug.setmetatable('', nil)
string, os, io, debug, package, require, dofile, loadfile, module, arg = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
_G._LOADED = nil

local set_time = loadstring(prelude, '=prelude')()
local G = _G

local fn, err = loadstring(code, '=level')
if not fn then
  print('PARSE ERROR: ' .. err)
  return
end
print('PARSE: ok')

local ok, e = pcall(fn)
if not ok then
  print('LOAD ERROR: ' .. tostring(e))
  return
end
print('LOAD: ok')

-- scriptCallBool: called if it is a function, result converted to a boolean
local function call_bool(name)
  local f = G[name]
  if type(f) ~= 'function' then return true, true end
  local ok, r = pcall(f)
  if not ok then return false, r end
  return true, not not r
end

local ok, r = call_bool('OnLoad')
if not ok then
  print('ONLOAD ERROR: ' .. tostring(r))
  return
end
if not r then
  print('ONLOAD: false')
  return
end

local function ticks(from, to)
  for step = from, to do
    set_time(step / 100)
    local ok, r = call_bool('Tick')
    if not ok then
      print('TICK ' .. step .. ' ERROR: ' .. tostring(r))
      return false
    end
    if not r then
      print('TICK ' .. step .. ': false')
      return false
    end
  end
  return true
end

if not ticks(1, 300) then return end
print('TICKS: ok')

-- callbacks of the entities and zones (scriptCallTblVoid), sorted by name
local names = {}
for k, v in next, G do
  if type(k) == 'string' and type(v) == 'table' then names[#names + 1] = k end
end
sort(names)
local callbacks = {'Touch', 'TouchBy', 'OnEnter', 'OnEnterBy', 'OnLeave', 'OnLeaveBy', 'OnUse'}
local with_player = {TouchBy = true, OnEnterBy = true, OnLeaveBy = true}
for _, name in ipairs(names) do
  for _, cb in ipairs(callbacks) do
    local t = G[name]
    if type(t) == 'table' then
      local f = t[cb]
      if type(f) == 'function' then
        local ok, e
        if with_player[cb] then ok, e = pcall(f, 0) else ok, e = pcall(f) end
        print('CB ' .. name .. '.' .. cb .. (ok and ': ok' or ' ERROR: ' .. tostring(e)))
      end
    end
  end
end
-- scriptCallVoidNumberArg
for _, name in ipairs({'OnSomersault', 'OnWheel1Touchs', 'OnWheel2Touchs'}) do
  local f = G[name]
  if type(f) == 'function' then
    local ok, e = pcall(f, 1)
    print('CB ' .. name .. (ok and ': ok' or ' ERROR: ' .. tostring(e)))
  end
end

if not ticks(301, 400) then return end
print('END')
