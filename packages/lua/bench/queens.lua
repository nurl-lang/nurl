-- Integer arrays and recursion: the ways to place n queens.
local n, count = tonumber(arg and arg[1]) or 11, 0
local cols, d1, d2 = {}, {}, {}
local function place(r)
  if r > n then count = count + 1 return end
  for c = 1, n do
    if not cols[c] and not d1[r + c] and not d2[r - c + n] then
      cols[c], d1[r + c], d2[r - c + n] = true, true, true
      place(r + 1)
      cols[c], d1[r + c], d2[r - c + n] = false, false, false
    end
  end
end
place(1)
print(count)
