-- table.sort without and with a comparison function.
local n, seed = tonumber(arg and arg[1]) or 200000, 7
local a, b = {}, {}
for i = 1, n do seed = (seed * 1103515245 + 12345) % 2147483648; a[i] = seed; b[i] = seed end
table.sort(a)
table.sort(b, function(x, y) return x > y end)
print(a[1] == b[n], a[n] == b[1])
