-- Integer arrays: the most flips of a permutation.
local n = tonumber(arg and arg[1]) or 9
local p, q, s = {}, {}, {}
local sign, maxflips, sum = 1, 0, 0
for i = 1, n do p[i] = i; q[i] = i; s[i] = i end
while true do
  local q0 = p[1]
  if q0 ~= 1 then
    for i = 2, n do q[i] = p[i] end
    local flips = 1
    while true do
      local qq = q[q0]
      if qq == 1 then
        sum = sum + sign * flips
        if flips > maxflips then maxflips = flips end
        break
      end
      q[q0] = q0
      if q0 >= 4 then
        local i, j = 2, q0 - 1
        repeat q[i], q[j] = q[j], q[i]; i = i + 1; j = j - 1 until i >= j
      end
      q0 = qq; flips = flips + 1
    end
  end
  if sign == 1 then
    p[2], p[1] = p[1], p[2]; sign = -1
  else
    p[2], p[3] = p[3], p[2]; sign = 1
    for i = 3, n do
      local sx = s[i]
      if sx ~= 1 then s[i] = sx - 1; break end
      if i == n then print(sum, maxflips) return end
      s[i] = i
      local t = p[1]
      for j = 1, i do p[j] = p[j + 1] end
      p[i + 1] = t
    end
  end
end
