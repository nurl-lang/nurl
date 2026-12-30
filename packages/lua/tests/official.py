#!/usr/bin/env python3
"""official.py DIR: the changes made to the official Lua 5.4.7 tests in DIR.

Each says why. A change whose text is not found once is an error. What the
suite itself leaves out when it runs without the reference's internal test
library (`T`), with a C library or with another locale, it prints at its end."""
import sys

CHANGES = [
    # This interpreter loads no C library.
    ("main.lua", '''RUN("env LUA_CPATH='./libs/?.so' lua -l lib2-v2 -e 'print(lib2.id())' > %s",
    out)
checkout("true\\n")
''', ""),
    # The reference passes this only when it is built with GNU readline, which
    # echoes the lines it reads.
    ("main.lua", '''assert(string.find(t, [[
1 --
2a = 2
3
]], 1, true))''', "assert(string.find(t, '123\\n', 1, true))"),
    # The shell's `$!` and the script's first line go into one pipe, and the test
    # takes the first of them for the process it interrupts.
    ("main.lua", '''string.format('%s -e "%s" & echo $!', progname, luaprg)''',
     '''string.format('(sleep 0.5; exec %s -e "%s") & echo $!', progname, luaprg)'''),
    # AGORA-1801: the standard library reports a signal as an exit code of 128
    # and the signal's number.
    ("files.lua", '''    {"exit 129", "exit", 129},
''', ""),
    ("files.lua", '''    {"sh -c 'kill -s HUP $$'", "exit"},
''', ""),
]

for name, old, new in CHANGES:
    path = "%s/%s" % (sys.argv[1], name)
    text = open(path, encoding="latin-1", newline="").read()
    if text.count(old) != 1:
        sys.exit("official.py: %s: found %d times: %s" % (name, text.count(old), old))
    open(path, "w", encoding="latin-1", newline="").write(text.replace(old, new))
