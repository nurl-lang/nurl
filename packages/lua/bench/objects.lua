-- Methods found through metatables, and closures over changing state.
local Point = {}
Point.__index = Point
function Point.new(x, y) return setmetatable({ x = x, y = y }, Point) end
function Point:move(dx, dy) self.x = self.x + dx; self.y = self.y + dy end
local Named = setmetatable({}, { __index = Point })
Named.__index = Named
local function counter() local c = 0 return function(k) c = c + k return c end end
local p, add = setmetatable({ x = 0, y = 0 }, Named), counter()
for i = 1, tonumber(arg and arg[1]) or 3000000 do p:move(1, 2); add(i) end
print(p.x, p.y, add(0))
