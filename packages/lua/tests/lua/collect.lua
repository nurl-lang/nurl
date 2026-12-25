-- What the collector does that a program can see.
local weak = setmetatable({}, { __mode = "v" })
weak[1], weak[2] = {}, "text"
local ring = {} ring.self = ring weak[3] = ring
collectgarbage()
print(weak[1], weak[2], weak[3] == ring)
ring = nil collectgarbage()
print(weak[3])
local eph = setmetatable({}, { __mode = "k" })
do local k = {} eph[k] = { k } end
collectgarbage()
print(next(eph))
local order = {}
for i = 1, 3 do setmetatable({}, { __gc = function() order[#order + 1] = i end }) end
collectgarbage()
print(table.concat(order, " "))
local kept
setmetatable({ name = "back" }, { __gc = function(o) kept = o end })
collectgarbage()
print(kept.name)
local before = collectgarbage "count"
for _ = 1, 100000 do local a = {} a.a = a end
collectgarbage()
print(collectgarbage "count" < before + 100)
setmetatable({}, { __gc = function() print "at the end" end })
