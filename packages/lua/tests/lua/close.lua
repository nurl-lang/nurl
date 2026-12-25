-- Blocks with several to-be-closed variables, whose `__close` is a library
-- function or not, left in every way.
local function var(name, f)
  return setmetatable({}, { __close = f or function(_, e) print("close", name, e) end })
end
do local a <close> = var "a" local b <close> = var "b" local c <close> = var "c" end
do
  local f <close> = assert(io.open(arg[0]))
  local g <close> = assert(io.open(arg[0]))
  F, G = f, g
end
print(io.type(F), io.type(G))
local function three()
  local a <close> = var "a" local f <close> = assert(io.open(arg[0])) local b <close> = var "b"
  F = f
  return 1, 2, 3
end
print(three())
print(io.type(F))
print(pcall(function() local a <close> = var "a" local b <close> = var "b" error "x" end))
print(pcall(function()
  local a <close> = var "a"
  local b <close> = var("b", function(_, e) print("b fails after", e) error("y", 0) end)
  error("x", 0)
end))
for i = 1, 3 do
  local a <close> = var("a" .. i)
  if i == 1 then goto continue end
  local b <close> = var("b" .. i)
  if i == 2 then break end
  ::continue::
end
local co = coroutine.wrap(function() local a <close> = var "a" coroutine.yield(1) return 2 end)
print(co(), co())
local co = coroutine.create(function() local a <close> = var "a" local b <close> = var "b" coroutine.yield(1) end)
coroutine.resume(co)
print(coroutine.close(co), coroutine.status(co))
for i in (function(_, i) i = (i or 0) + 1 if i < 3 then return i end end), nil, nil, var "loop" do print(i) end
