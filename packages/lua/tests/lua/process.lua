-- Commands: their output, their input, and how they ended.
local f = io.popen("printf 'a\\0b\\nc'; exit 3")
print(#f:read("l"), f:read("a"), f:close())
print(io.popen("kill -s KILL $$"):close())
print(os.execute("exit 5"))
print(os.execute("kill -s TERM $$"))
print(os.execute("true"))
local name = os.tmpname()
local w = io.popen("cat > " .. name, "w")
w:write("written ", 12, "\n") print(w:close())
for l in io.lines(name) do print(l) end
print(os.remove(name), (io.open(name)))
local yes = io.popen("yes") print(yes:read()) print((yes:close()))
