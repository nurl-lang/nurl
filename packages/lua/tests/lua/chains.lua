-- What leans to the left nests nothing: a chain may be as long as it likes.
local N = 100000

local function run(name, text)
  local f, e = load(text, "=" .. name)
  if not f then print(name, "does not load", e) return end
  print(name, pcall(f))
end

local function chain(before, link, after) return before .. link:rep(N) .. after end

run("sum", chain("local a = 1 return a", "+a", ""))
run("sum of constants", chain("local a = 1.5 return a", "+1", ""))
run("a constant first", chain("local a = 1 return 1", "+a", ""))
run("a global first", chain("a = 1 return a", "-a", ""))
run("concat of sums", chain("local a = 1 return a", "+a", " .. '' .. a"))
run("and", chain("local a = 1 return a", " and a", ""))
run("or", chain("local a = false return a", " or a", " or 7"))
run("if and", chain("local a = 1 if a", " and a", " then return 'then' else return 'else' end"))
run("if or", chain("local a = false if a", " or a", " then return 'then' else return 'else' end"))
run("if not and", chain("local a = 1 if not (a", " and a", ") then return 'then' else return 'else' end"))
run("while or", chain("local a = false while a", " or a", " or 1 do return 'in' end return 'out'"))
run("until and", chain("local a, n = 1, 0 repeat n = n + 1 until a", " and a", " and n > 2 return n"))
run("==", chain("local a = 1 return a", "==a", ""))
run("== with constants", chain("local a = 1 return a", "==false", ""))
run("if ~=", chain("local a = 1 if a", "~=a", " then return 'then' else return 'else' end"))
run("fields", chain("local a = {} a.b = a return a", ".b", " == a"))
run("global's fields", chain("a = {} a.b = a return a", ".b", " == a"))
run("elements", chain("local a = {} a[1] = a return a", "[1]", " == a"))
run("any key", chain("local a, k = {}, 'k' a.k = a return a", "[k]", " == a"))
run("calls", chain("local f f = function() return f end return f", "()", " == f"))
run("a statement of calls", chain("local n, f = 0 f = function() n = n + 1 return f end f", "()", " return n"))
run("methods", chain("local a = {} function a:m() return self end return a", ":m()", " == a"))
run("a store", chain("local a = {} a.b = a a", ".b", " = 7 return a.b"))
run("two stores", chain("local a = {} a.b = a a", ".b", ".c, a.d = 7, 8 return a.c, a.d"))
run("an operand on the right", chain("local a = {} a.b = a a.n = 2 return 3 * a", ".b", ".n"))
-- (The reference looks for the name through the whole chain, by calls: this one
-- ends its process. With a tenth of it, it says what stands here.)
run("a name at the end", chain("local a = {} a.b = a return a", ".b", ".x.y"))
run("mixed", ("local a = setmetatable({}, {__call = function(s) return s end}) a.b, a[1] = a, a " ..
  "function a:m() return self end return a" .. (".b[1]:m()()"):rep(N // 4) .. " == a"))

-- What leans to the right does, and so do parentheses.
print(load("local a = 1 return " .. ("a.."):rep(N) .. "a", "=right") == nil)
print(load("return " .. ("("):rep(N) .. "1" .. (")"):rep(N), "=parentheses") == nil)

-- Lines: an index before an operator is on the operator's.
local function where(text) return select(2, pcall(assert(load(text, "=where")))) end
print(where("local a\nreturn a\n.b\n+ 1"))
print(where("local a = {}\nreturn a\n.b\n.c\n+ 1"))
print(where("local a = {}\nreturn a\n.b\n+ 1\n+ a"))
print(where("local a = 1\nreturn a\n+ a\n+ {}\n+ a"))
print(where("local a = {}\nreturn a\n:m()\n:n()"))
print(where("local a = 1\nreturn a\n< a\n< a"))
