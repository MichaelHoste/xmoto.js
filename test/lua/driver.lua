-- Runs a Lua file with the real Lua 5.1 like X-Moto does: only the base, math
-- and table libraries, chunk named "level".
--   lua driver.lua file.lua [prelude.lua]
local path, prelude_path = arg[1], arg[2]

local function read(p)
  local file = assert(io.open(p, 'rb'))
  local code = file:read('*a')
  file:close()
  return code
end

local code    = read(path)
local prelude = prelude_path and read(prelude_path)

local print, tostring, loadstring, pcall = print, tostring, loadstring, pcall

-- no string library (and no metatable for the strings), os, io, debug, package
debug.setmetatable('', nil)
string, os, io, debug, package, require, dofile, loadfile, module, arg = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
_G._LOADED = nil

if prelude then
  local fn = assert(loadstring(prelude, '=prelude'))
  fn()
end

local fn, err = loadstring(code, '=level')
if not fn then
  print('SYNTAX ERROR: ' .. err)
  return
end
local ok, e = pcall(fn)
if not ok then
  print('ERROR: ' .. tostring(e))
end
