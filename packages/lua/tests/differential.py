#!/usr/bin/env python3
"""differential.py LUA REFERENCE [--rounds N] [--seed S]

Random Lua programs, run by both interpreters: the same output, or the program
is printed and the exit code is 1. The programs call the library functions and
the operators with arguments near the borders, each call under `pcall`, so the
messages are compared too."""
import argparse, os, random, re, subprocess, sys, tempfile

NUMS = ["0", "1", "-1", "2", "3", "7", "10", "255", "256", "0.0", "-0.0", "0.5", "1.5", "-2.5", "1e15", "1e16", "1e100", "1e-5", "0.1",
        "1/3", "2^53", "2^63", "-2^63", "1/0", "-1/0", "0/0", "5e-324", "1.7976931348623157e308", "math.maxinteger", "math.mininteger",
        "math.pi", "123456789", "0x7fffffff", "1e308", "3.0", "-7", "64", "63", "-64"]
STRS = ['""', '"a"', '"abc"', '"10"', '"0x1p4"', '" 7 "', '"1e1"', '"a,b,,c"', '"hello world"', r'"a\0b"', r'"\n"', '"%d"', '"x=1, y=2"',
        r'"\xff\xfe"', '"äö€"', '("ab"):rep(50)', '"-0"', '"nan"', '"0x"', '"[a]"', '"THE (quick) fox"', '"aaa"', '"abcabc"']
PATS = ['"a"', '"."', '"%a+"', '"%d*"', '"(%w)(%w*)"', '"^a"', '"c$"', '"[a-c]+"', '"[^,]*"', '"%s"', '"()"', '"(a)(b)()"', '"%b()"',
        '"%f[%w]%w+"', '".-b"', '"a?b"', '"(.)%1"', '"[%]]"', '"%"', '"("', '"[a"', '"%1"', '""', '".*"', '"[^%s]"', '"%x%x"', '"([^=,]+)=(%d+)"']
REPL = ['"x"', '"%0%0"', '"<%1>"', '"%2"', '"%%"', '"%"', '{a="1", b=false}', 'function(a, b) return b end', 'string.upper', '7', '1.5']
FMTS = ["d", "5d", "-5d", "05d", "+d", " d", ".3d", "i", "u", "c", "x", "X", "#x", "#X", "o", "e", "E", ".0e", "10.3e", "f", ".0f", ".1f", "20.10f",
        "#.0f", "g", "G", ".3g", "#g", ".17g", ".14g", ".0g", "a", "A", ".2a", "s", "10s", "-10s", ".2s", "q", "%", "y", "5", "-+ #0d", ".20f", ".99f"]
OPS = ["+", "-", "*", "/", "//", "%", "^", "&", "|", "~", "<<", ">>", "..", "==", "~=", "<", "<=", ">", ">="]
OTHER = ["nil", "true", "false", "{}", "{1,2,3}", "print"]


def num(r): return r.choice(NUMS) if r.random() < .8 else str(r.choice([r.randint(-20, 20), r.randint(-2**63, 2**63 - 1), r.uniform(-1e3, 1e3), r.random() * 10.0**r.randint(-300, 300)]))
def st(r): return r.choice(STRS)
def idx(r): return r.choice(["1", "2", "3", "-1", "-2", "0", "-100", "100", "nil", "4"])
def any_(r):
    x = r.random()
    return num(r) if x < .5 else st(r) if x < .85 else r.choice(OTHER)


def call(r):
    k = r.randrange(24)
    # (Without "a\\0b": the reference cuts it in its messages, a C string.)
    # (And -0.0 less a constant 0 is asked with 0.0. The reference adds the integer
    # -0 there and says 0.0; with the 0 in a variable it says -0.0, which is right.)
    if k < 5: return ("(%s) %s (%s)" % tuple(x.replace(r'\0', '') for x in (any_(r), r.choice(OPS), any_(r)))).replace("(-0.0) - (0)", "(-0.0) - (0.0)")
    if k == 5: return "%s(%s)" % (r.choice(["-", "~", "#", "not "]), any_(r).replace(r"\0", ""))
    if k in (6, 7, 8): return 'string.format("%%%s", %s)' % (r.choice(FMTS), num(r) if r.random() < .75 else any_(r))
    if k == 9: return "tostring(%s)" % (num(r))
    if k == 10: return "tonumber(%s%s)" % (st(r) if r.random() < .7 else any_(r), r.choice(["", "", ", 10", ", 16", ", 36", ", 2"]))
    if k == 11: return "string.%s(%s, %s, %s)" % (r.choice(["sub", "byte"]), st(r), idx(r), idx(r))
    if k == 12: return "string.%s(%s, %s, %s, %s)" % (r.choice(["find", "find", "match"]), st(r), r.choice(PATS), idx(r), r.choice(["nil", "true"]))
    if k in (13, 14): return "string.gsub(%s, %s, %s%s)" % (st(r), r.choice(PATS), r.choice(REPL), r.choice(["", "", ", 1", ", 0", ", -1"]))
    if k == 15: return "(function() local t = {} for a, b in string.gmatch(%s, %s) do t[#t + 1] = tostring(a) .. '|' .. tostring(b) if #t > 99 then break end end return table.concat(t, ';') end)()" % (st(r), r.choice(PATS))
    if k == 16: return "string.%s(%s)" % (r.choice(["upper", "lower", "reverse", "len"]), any_(r))
    if k == 17: return "string.rep(%s, %s, %s)" % (st(r), r.choice(["0", "1", "3", "-1", "2.0", "1.5", '"2"']), r.choice(["nil", '","', '""']))
    if k == 18: return "math.%s(%s)" % (r.choice(["floor", "ceil", "abs", "sqrt", "tointeger", "type", "modf", "exp", "log", "sin", "cos", "tan", "asin", "atan", "deg", "rad"]), any_(r))
    if k == 19: return "math.%s(%s, %s)" % (r.choice(["max", "min", "ult", "log", "atan"]), any_(r), any_(r))
    if k == 20 and r.random() < .3: return "math.fmod(%s, %s)" % (any_(r), num(r))
    if k == 20: return "string.unpack(%s, string.pack(%s, %s))" % ((lambda f: (f, f))(r.choice(['"i4"', '">i2"', '"b"', '"B"', '"n"', '"f"', '"d"', '"j"', '"i16"', '"<I3"', '"s1"', '"z"', '"!4 b i4"', '"i0"', '"x"', '"c5"', '"q"'])) + (any_(r),))
    if k == 21: return "table.%s" % r.choice(["concat({1, 2.5, 'x'}, %s)" % any_(r), "concat({1, 2, 3}, ',', %s, %s)" % (idx(r), idx(r)), "unpack({1, 2, 3}, %s, %s)" % (idx(r), idx(r)), "remove({1, 2, 3}, %s)" % idx(r), "insert({1, 2, 3}, %s, 9)" % idx(r), "move({1, 2, 3}, 1, 3, %s)[2]" % idx(r)])
    if k == 22: return "utf8.%s" % r.choice(["char(%s, %s)" % (num(r), num(r)), "len(%s, %s)" % (st(r), idx(r)), "codepoint(%s, %s, %s)" % (st(r), idx(r), idx(r)), "offset(%s, %s, %s)" % (st(r), idx(r), idx(r))])
    return "select(%s, 'a', 'b', 'c')" % r.choice([idx(r), any_(r)])


def program(r):
    out = ["local function show(...) local n = select('#', ...) local t = {} for i = 1, n do local v = (select(i, ...))",
           "  t[i] = (type(v) == 'table' or type(v) == 'function') and type(v) or (type(v) == 'string' and ('%q'):format(v):gsub('\\n', 'n')) or tostring(v) end",
           "  print(table.concat(t, ' ')) end"]
    out += ["show(pcall(function() return %s end))" % call(r) for _ in range(200)]
    return "\n".join(out) + "\n"


def run(exe, path):
    p = subprocess.run([exe, path], capture_output=True, timeout=120)
    # (Addresses differ, and so does the sign of a NaN, the machine's.)
    return re.sub(rb"(builtin: )?0x[0-9a-f]{8,}", b"ADDRESS", p.stdout).replace(b"-nan", b"nan") + b"\n" + p.stderr[-2000:]


def main():
    a = argparse.ArgumentParser()
    a.add_argument("lua"), a.add_argument("reference")
    a.add_argument("--rounds", type=int, default=50), a.add_argument("--seed", type=int, default=1)
    a = a.parse_args()
    bad = 0
    with tempfile.TemporaryDirectory() as d:
        for k in range(a.rounds):
            text = program(random.Random(a.seed * 1000003 + k))
            path = os.path.join(d, "p.lua")
            open(path, "w").write(text)
            x, y = run(a.lua, path).split(b"\n"), run(a.reference, path).split(b"\n")
            if x == y: continue
            lines = text.split("\n")[3:]
            for i in range(max(len(x), len(y))):
                p, q = x[i:i + 1], y[i:i + 1]
                if p != q:
                    bad += 1
                    print("%s\n  lua       %r\n  reference %r" % (lines[i] if i < len(lines) else "(end)", p, q))
                    if len(x) != len(y): break
    print("%d rounds of 200 calls, %d differences" % (a.rounds, bad))
    sys.exit(bad > 0)


main()
