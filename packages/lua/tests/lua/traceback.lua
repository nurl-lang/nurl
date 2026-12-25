-- What a traceback and a message handler see.
local function f(n) if n == 0 then return debug.traceback("m") end local r = f(n - 1) return r end
print(f(5))
print(f(30))
print(debug.traceback("hi", 0))
print(select(2, xpcall(function() error "x" end, debug.traceback)))
print(select(2, xpcall(function() local a = nil + 1 end, debug.traceback)))
print(select(2, xpcall(function() string.rep() end, function(m) return debug.traceback(m, 1) end)))
print(select(2, pcall(table.sort, { 3, 2, 1 }, function() error(debug.traceback("in a sort")) end)))
local function g(i) if i == 0 then error(i) else coroutine.yield() g(i - 1) end end
local co = coroutine.create(function(x) g(x) end)
coroutine.resume(co, 2)
while coroutine.status(co) == "suspended" do print(debug.traceback(co)) coroutine.resume(co) end
print(debug.traceback(co))
local t = setmetatable({}, { __index = function(_, k) print(debug.traceback(k)) return 1 end })
print(t.x + t[1])
