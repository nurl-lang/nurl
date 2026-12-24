-- Values handed through a chain of coroutines: a sieve of primes.
local function numbers(n) return coroutine.wrap(function() for i = 2, n do coroutine.yield(i) end end) end
local function filter(p, g)
  return coroutine.wrap(function() for x in g do if x % p ~= 0 then coroutine.yield(x) end end end)
end
local last, count = 0, 0
for _ = 1, tonumber(arg and arg[1]) or 200 do
  local g = numbers(500)
  while true do
    local x = g()
    if not x then break end
    last, count = x, count + 1
    g = filter(x, g)
  end
end
print(count, last)
