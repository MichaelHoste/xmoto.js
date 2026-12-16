-- Prelude of the corpus test (check_corpus.js), run before the level script
-- by the real Lua and by LuaVM: a stub of X-Moto's Game library and a
-- deterministic math.random (the real one depends on the rand() of the C
-- library). Returns the function that sets the time of Game.GetTime().

local select, type, error, print, concat, floor = select, type, error, print, table.concat, math.floor
local time = 0

local function strings(name, ...)
  local parts = {}
  for i = 1, select('#', ...) do
    local v = select(i, ...)
    local t = type(v)
    if t ~= 'string' and t ~= 'number' then
      error("bad argument #" .. i .. " to '" .. name .. "' (string expected, got " .. t .. ")", 3)
    end
    parts[i] = v
  end
  return concat(parts)
end

-- LuaVM: Game.Message, Game.Log and Game.GetTime are registered from JS
if Game == nil then
  Game = {
    Message = function(...) print('MSG: ' .. strings('Message', ...)) end,
    Log     = function(...) print('LOG: ' .. strings('Log', ...)) end,
    GetTime = function() return time end,
  }
end

-- every other function of Game returns 0 (or 0, 0, 0)
local results = STUB_RESULTS
setmetatable(Game, { __index = function(t, k)
  if results == 3 then return function() return 0, 0, 0 end end
  return function() return 0 end
end })

local seed = 1
math.randomseed = function(s) seed = floor(s) % 2147483646 + 1 end
math.random = function(m, n)
  seed = (seed * 16807) % 2147483647
  local r = seed / 2147483647
  if m == nil then return r end
  if n == nil then return floor(r * m) + 1 end
  return floor(r * (n - m + 1)) + m
end

return function(t) time = t end
