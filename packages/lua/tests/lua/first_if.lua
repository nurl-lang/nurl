if true then print("a condition that needs no code, first in a chunk") end
local function f() if nil then return 1 elseif true then return 2 end end
print(f(), (function() while true do return 3 end end)())
print(load("if false then end")())
local lines = {}
debug.sethook(function(_, l) lines[#lines + 1] = l end, "l")
if f then
end
if true
then lines.x = 1 end
debug.sethook()
print(table.concat(lines, " "))
