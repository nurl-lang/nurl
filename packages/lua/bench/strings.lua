-- Building, cutting and matching strings.
local n = tonumber(arg and arg[1]) or 100000
local parts = {}
for i = 1, n do parts[#parts + 1] = string.format("%05d:%s;", i, ("x"):rep(i % 7)) end
local text = table.concat(parts)
local digits, letters = 0, 0
for d, x in text:gmatch("(%d+):(x*);") do digits = digits + tonumber(d); letters = letters + #x end
local upper = text:gsub("x+", function(s) return s:upper() end)
local acc = ""
for i = 1, 5000 do acc = acc .. i end
print(#text, digits, letters, #upper, #acc, upper:find("XXXXXX;", 1, true))
