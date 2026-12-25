-- Messages for what is not Lua.
for _, s in ipairs {
  "function f(x)\n\n", "a=[[x\n", 'a="\\\n', 'a="x', "--[[ x", "if x", "a=", "return f(", "x=1 y",
  'function f ( x )\n local a = [[\nxuxu\n]]\n local b = "\\', "a='\\z  \n", "a={", "repeat", "x = 3x", "x = '\\400'",
  "x = '\\u{110000000}'", "x = '\\xg0'", "goto l", "::l:: ::l::", "break", "local x <const> = 1; x = 2",
  "local x <foo> = 1", "for i = 1 do end", "for a, b do end", "x = }", "a.b:c = 1", "f() = 1", "local function f.a() end",
  "return return", "x = 1 = 2", "x = 'a\nb'", "x = ~", "local a <close>, b <close> = 1, 2", "goto l; local a; ::l:: print(a)",
  "x = 0x", "x = 1e", "x = 08", "@", "x = [==[ ]=]",
} do print(select(2, load(s, "=stdin"))) end
