print("double", 'single', [[long]], [==[with ]] inside]==], [[
first newline skipped]])
print("esc: \a\b|\f|\v" == "esc: \7\8|\12|\11", "\65\066\0677", "\x", "\q", '\'', "\"", "\\")
print(#"\0", #"\255", #"\1234", "a\
b")
print(#"é", #"日本", "é" == "\195\169", "\195\169")
print("a" < "b", "a" < "B", "abc" < "abd", "" == "", "a" .. "" == "a", "\0a" < "\0b", "a\0" > "a")
local s = "hello"
print(#s, s .. " world", s == "hel" .. "lo")
local long = [==[
line 1
line 2]] still
]==]
print(long, #long)
print([[a
b
c]])
local t = {}
for i = 1, 5 do t[#t + 1] = i .. '' end
print(table.concat(t))
print(tostring('x') == 'x', tostring(12) .. 'x')
print(10 .. "", 1e300 .. "", (1/3) .. "", -(1/3) .. "")
local comment = 1 --[[ inline ]] + 1
print(comment) --[==[ multi
line ]==] print('after comment')
-- [[ not a long comment
print('short comment above')
--[=[ ]] still in comment ]=] print('after level-1 comment')
