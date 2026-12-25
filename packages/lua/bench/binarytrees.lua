-- Many small tables that live and die: binary trees.
local function make(d) if d == 0 then return {} end return { make(d - 1), make(d - 1) } end
local function check(t) if t[1] then return 1 + check(t[1]) + check(t[2]) end return 1 end
local n = tonumber(arg and arg[1]) or 14
print("stretch", check(make(n + 1)))
local long = make(n)
for d = 4, n, 4 do
  local iterations, c = 1 << (n - d + 4), 0
  for _ = 1, iterations do c = c + check(make(d)) end
  print(iterations, d, c)
end
print("long", check(long))
