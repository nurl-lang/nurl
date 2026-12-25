-- A long array of booleans.
local n, count = tonumber(arg and arg[1]) or 3000000, 0
local s = {}
for i = 2, n do s[i] = true end
for i = 2, n do
  if s[i] then count = count + 1 for j = i * i, n, i do s[j] = false end end
end
print(count)
