-- String keys in a hash table: counting words.
local n, seed, count = tonumber(arg and arg[1]) or 1000000, 42, {}
for _ = 1, n do
  seed = (seed * 1103515245 + 12345) % 2147483648
  local w = "w" .. (seed // 65536) % 5000
  count[w] = (count[w] or 0) + 1
end
local keys = {}
for k in pairs(count) do keys[#keys + 1] = k end
table.sort(keys, function(a, b) if count[a] ~= count[b] then return count[a] > count[b] end return a < b end)
print(#keys, keys[1], count[keys[1]])
