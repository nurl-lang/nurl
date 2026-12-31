# Changelog

## [0.7.2] — 2026-12-31

### Performance

- `sh`: a `[` that no `]` closes is no pattern, and no directory is read for it (AGORA-2224). The command `[` was one, so `while [ $i -lt 3000 ]` read the names of the directory 3,000 times: in one with 1,000 files the loop takes 114 M instructions, not 2,834 M, and what it does in an empty one.

## [0.7.1] — 2026-12-31

### Fixed

- `cp -a` and `cp -d` of a symlink with two names make one symlink with two names, as they do of a file; it was two symlinks (AGORA-2216).
- `tar -x`: a directory that an archive replaces by something else, and makes anew by a file under that name, does not get the mode and the time of the first one. The file system may give the new one the number of the old, and by that they were told apart (AGORA-2216).

## [0.7.0] — 2026-12-31

Requires NURL 0.109.0 (`bufreader_read_line_lf`; MD5, SHA-1, SHA-512 and gzip in pieces; `tar_scan`; `stat_same`, `PFILE_WRITE`).

### Data loss

- **`dd conv=notrunc` cut the file off behind what it wrote** (AGORA-2166): a patch of 4 bytes in an image of 8,893 left 104. It writes in place now, and nothing else changes. Without `notrunc`, what lies before `seek=` is kept as well: it became zeros.
- **`split` began again at the first name when the names ran out**, wrote over its first files and answered 0. It stops with an error, as the original does; without `-a` the names grow longer (`xyz`, `xzaaa`), as GNU's do.
- **`gunzip FILE` of a name without `.gz` deleted the file** and answered 0 (AGORA-2174). It says `unknown suffix - ignored` and leaves it.
- **`cp` emptied the file it was to copy** when the target was the same file by another name (`cp f f`, a hard link, a symlink, `cp f .`), and answered 0; `cp -f f f` deleted it, and so did `ln -f f f`. `mv LINK FILE`, `LINK` leading to `FILE`, and `ln -sf f f` left a link to itself in the file's place. They say `are the same file`, as the originals do.
- **`cp DIRLINK FILE` emptied `FILE`** before it saw that a directory cannot be read, and `cp -f` and `ln -f` deleted the target of a copy or a link that could not be made (`cp -f nope f`, `ln -f DIR f`). The target goes when its successor is there.
- **`mv a/x b/x DIR` kept the second file only**, as did `cp` and `ln -f`, and `cp a b FILE` and `mv a b FILE` wrote both into one. The second one is refused.
- **`mv -T DIR DIR2` put one directory's files over the other's** where `DIR2` was not empty. `cp -r d d` and `mv d d/n` copied a directory into itself until its names were too long.
- **`gzip` and `gunzip` wrote over a file that was there.** They refuse without `-f`. When the input is damaged or the disk is full, the original stays and nothing is left beside it.

- **`sed -i` cut a file off** (AGORA-2166): of more than 32 KB of output all but the last part went to standard output, a file with a NUL ended there, one that may not be read was emptied, and one that is not there was made. What the script makes of a file takes its place when it is whole.
- **`mv` to another file system wrote through what was there**: through a symlink into its target, into a device, where the data was gone, or to a FIFO, for ever. The file is copied beside it and takes its place. It copies only where a rename cannot do it: `mv link/ x` emptied the directory that the link leads to. What it cannot copy, a FIFO in a tree, stays where it was.
- **`cp`, `mv` and `rm` passed over `-i`** and overwrote or deleted without a question. No answer is a no. The last one holds: of `-i`, `-f` and `-n` for `mv`, of `-i` and `-n` for `cp`, of `-i` and `-f` for `rm`.
- **`cp -rL` of a tree with a link to a directory above it, or to where the copy goes, filled the disk.** It says so and leaves the link out.
- **`cp -rn DIR D` copied nothing where `D/DIR` was there**, and answered 0. The directory gets the files that it has not.
- **`ln -sfn NEW LINK` left `LINK` as it was**, where it leads to a directory, and made a link in there.
- **`tar -cf x.tar` without a name emptied `x.tar`**, as `tar -cxf` wrote over it. `cp -f` replaced a device that it could not write to with a file.
- **In `sh`, `cmd > file` was a success on a full disk**: `gzip -c x > y && rm x` lost `x`.

### Security

- **`cp -p`, `cp -a`, and `mv` to another file system, run by root, made a user's setuid program one of root's** (AGORA-2166). They keep the owner and the group, and where that cannot be, drop setuid and setgid.
- `cp -p`, `mv` to another file system, `sed -i` and `gzip` give the new file the access control list of the old one, or none where that had none. In a directory with a default list the new file would have let in whoever is on it.
- `cp -r` made a copy of a private directory (0700) that all could read, a copy of a private file could be read while it was made, and no copy asked the umask.

### Memory

- **Twenty tools read all of their input before they did anything** (AGORA-2166): `od` held 607 MB for a text of 127, `base64` 448, `dd` 366, `tac` 318, `cmp` 244. They hold 2 MB now, however much there is, and so `yes | uniq -c`, `head -c 10 /dev/zero` and `dd if=/dev/zero count=3` work: the first never wrote anything, the others ended for want of memory. `tac` reads a file from its end: the last line of 127 MB is there after 2 ms.
- **`gzip`, `gunzip` and `tar` hold 3 to 6 MB** for any size (AGORA-2174). An archive of 139 MB took 273 MB to write, 409 to list and 544 to unpack; `gunzip` of 127 MB took 276. Listing does not read the members' bytes (0.25 seconds, now 0.00), unpacking takes 0.07 seconds where it took 0.42, `gunzip` 0.08 where it took 0.19.
- A single block of gzip's may stand for any number of bytes: one of 256 MB is unpacked in 6 MB, too.
- `tests/memory.py` holds all of this.

### Changed

- **`tar` is a tar for real archives** (AGORA-2174). It reads GNU's, pax's and ustar's, and writes GNU's: symlinks and hard links, which were stored as copies and could not be unpacked, names of more than 100 bytes, which were refused, files of more than 8 GB. Unpacked files have their times, and their modes: those of the archive for root and with `-p`, else the permission bits that the umask leaves. A script was no longer executable. `-O`, `-k` and the names of single members work, which were passed over, and `-tv` prints owner and time as busybox does.
- Members that are there twice, that go through links of the archive or take the place of one, end as with GNU's tar (`tests/tar_fuzz.py`: random archives, unpacked by both). No member is unpacked outside of the directory, whatever the archive's links say. (A link out of it that was there before is followed, as one that you have made yourself.) With `-p` or for root, a setuid or setgid bit is set only where the file's owner or group is the one in the archive: who unpacks a file is its owner.
- A packed archive that is cut short or damaged behind its last member is an error.
- `tar` leaves out a file with holes, GNU's way or pax's, and says so: with GNU's, all that came after it in the archive was passed over as well, and with pax's it was unpacked under another name with a table in front. `../a` is put into an archive as `a`, as GNU's does.
- `gunzip` and `tar` take a gzip file with zeros behind it.
- `gzip` knows its levels, and keeps the mode and the time of the file.
- `cp` gives a new file the permission bits of what a link leads to, not the link's own (0777), and leaves those of a file that was there; setuid is copied by `-p` only. `-a` and `-d` keep hard links among what is copied, and an old target's other names keep the old bytes. A link that leads nowhere is not written through.

### Fixed

Over random inputs (`tests/bytes_fuzz.py`), 936 runs in 3,000 gave neither busybox's bytes nor GNU's. None in 20,000 does now. Of random `cp`, `mv` and `ln` commands on names of a few files (`tests/names_fuzz.py`), 351 in 1,500 left another tree or another kind of status than GNU's; none in 16,000 does now.

- **A `\r` before the newline is kept** by `cut`, `grep`, `sort`, `uniq`, `nl`, `rev`, `tac`, `comm`, `paste`, `expand`, `unexpand` and `fold`. They took it away.
- **`dd`** knows `ibs=`, `obs=`, `conv=sync`, `conv=fsync`, `iflag=skip_bytes,count_bytes`, `oflag=seek_bytes,append`, and refuses what it does not know: `ibs=2 skip=1` copied nothing, `count=x` everything, and `conv=ucase` was passed over, each with status 0.
- **`xxd -r`** gives the bytes back. It read the text column as hex, and forgot the lines before the last. `-r -p` takes a digit of a pair from the next line, passes over other characters, and leaves the rest of a line that is no dump, all as xxd does. The text column stands where it should for any `-c` and `-g`.
- `od`, `xxd`, `hexdump` and `cmp` read offsets as C does (`0x10`, `010`) and refuse what is no number, and `od` a type that it does not have: they went on as if nothing had been said. `od -tu8` shows numbers from 2^63 on.
- `od` and `hexdump` take several files, as one input, and `od` refuses to pass over more than there is. A last row that is shorter than the one before is shown, whatever it holds.
- `uniq -f` and `-s`, `nl`'s empty lines, `sum`'s leading zeros, `strings -t` and `-o`, `strings -f` of standard input, `base64 -w 0`, `cmp -n` and `cmp -l` at the end of the shorter file, `cat -n` and `-b` of a file that ends within a line, `cat -e` and `-v` of a `\r`, `grep -o -v`, `ls -i` in its column.
- `fold` counts columns: a tab goes to the next multiple of eight, a `\r` to the first. `unexpand` converts blanks as GNU's does. `rev`, `fold`, `expand` and `unexpand` add no newline to a last line that has none.

### Performance

- Instructions on 12 MB of text: `uniq` 370 → 89 M, `unexpand` 548 → 125 M, `expand` 362 → 139 M, `comm` 394 → 145 M, `cut -f 2` 206 → 85 M, `tac` 147 → 77 M, `nl` 125 → 78 M, `od` 2,460 → 1,378 M, `md5sum` 146 → 126 M. `cmp` of 127 MB takes 0.03 seconds, not 0.22, `base64` 0.07, not 0.22.

## [0.6.3] — 2026-12-30

### Performance

- `printf` reads a text of many escapes in proportion to its length (AGORA-2080): each escape measured all of it, 8.6 seconds for 400,000 of them in `%b`, 0.03 now.

## [0.6.2] — 2026-12-30

### Performance

- **`sed` reads a script in proportion to its length** (AGORA-2080): each command measured all of it, 29 seconds for 80,000 commands, 0.26 now. So does `sh` a script with many numbered redirections (`2>&1`).

## [0.6.1] — 2026-12-29

### Fixed

- **`env CMD` in a script no longer ends the script**, and `env -i` and `env X=1` leave the script's own environment as it is (AGORA-2052). `env` and a nested `sh` get a process of their own. On a machine without processes what they did to the environment and the directory is undone behind them (the directory by its name).
- **`kill` sends the signal**: it took no process for one. A process or a signal that is no number, or that has something behind it (`-9x`), is refused, in `killall` too. A program that a signal ended gives 128 and the signal as its status, which was -1.
- **`read` takes its line and no byte more**: what a script ran next, `(cat)` or another `sh`, missed what `read` had read ahead, or read it twice. The commands of a script on stdin are read the same way. A last line without a newline is read, with status 1.
- **`env` and `xargs` leave the command's options to the command**: `env X=4 sh -c …`, `xargs echo -n` were refused.

## [0.6.0] — 2026-12-29

Requires NURL 0.107.0 (`fs_match_prefix`, `fs_match_suffix`).

### Fixed

`sh` read many ordinary scripts otherwise than every other shell (AGORA-2037).
Its answers are now compared with busybox's over 200 more scripts, and with
dash's and busybox's over random words (`tests/sh_fuzz.py`).

- **A function defined by `eval` or in a file read with `.` runs.** It crashed the shell, or ran another function's body: a function kept a number in the syntax tree of a script that was gone.
- **`"$(echo "a b")"` ends**: quotes inside `$( … )` closed the ones outside, and the shell never came back.
- **A name ends where a quote does**: `$s"x"` read the variable `sx`, so `s=$s"x"` in a loop left `s` empty.
- **A here document is expanded** (`$x`, `$( … )`, `$(( … ))`), and taken as it stands when its delimiter is quoted.
- **An unquoted word that expands to nothing is no argument**, `""` is one, and `"$@"` without parameters is none.
- **`"*"` in a pattern is a star**, in `case`, in `${x#…}` and in a file name; `|` in a value is no alternative of a `case`.
- **Quoted bytes in a class stand for themselves**, `["*"a]`, `[a"-"c]`, `["]"]`; a `[` that no `]` closes is a byte like any other.
- **The environment follows an exported variable**: after `export X; X=new` a command saw the value it had at its `export`. A `sh` that a script runs has an environment and a directory of its own: `sh -c 'cd /'` moved the script.
- What is assigned before `export`, `eval`, `:`, `set` and the other special builtins stays (`X=v export X`).
- **`cut`** refuses byte 0, a range backwards (`-c3-1`) and takes a number of any length; a `sort` key that ends before it begins is empty.
- `elif` after `elif`; `!` before a command; `read -r`, and `read a b` by `$IFS`; `IFS=: read a b`, whose assignment is the command's alone and gone after it; `$IFS` with bytes other than blanks; `${x-word}` for a variable that is set to nothing; `${x:-a b}`; `$(( $i * 2 ))`, octal and hexadecimal numbers; `*/`; `**`, which gave an empty name.
- `set` lists the variables by name, each as a script could read it back.

### Performance

Instructions, for n = 8 000 unless it says otherwise:

- **`${x#p}`, `${x##p}`, `${x%p}`, `${x%%p}`** on 24 KB of text, four of them: 18 084 M → 23 M. Each prefix was copied and matched by itself.
- **`cut -c` with 2 000 fields**: 1 055 M → 1.1 M. **`sort -n`**: 237 M → 28 M; the number was read again at each comparison.
- **4 000 variables set**: 680 M → 65 M; **2 000 functions defined and called**: 627 M → 116 M; both were lists read from the start. **`$(( 1+1+… ))`**: 77 M → 4 M.
- A pattern with several stars in `case` and `find -name` takes at most length times pattern (AGORA-2037, `fs_match`).
- `tests/scaling.sh` counts what sixteen of these cost at n and at 4n.

## [0.5.4] — 2026-12-24

Requires NURL 0.106.0 (ext/regex's `RegexScan`).

### Performance

- **`grep`, `grep -o` and `sed s///g` cost what the line is long, not its square** (AGORA-1427). Each match copied the rest of the line, so a line of 1 MB with a match at every other byte took hours; it takes a tenth of a second. A pattern's table is kept from line to line, and several `-e` patterns are looked for in one pass.

### Fixed

- **`grep -o` prints every match of a line**; it printed the first.
- **`grep -w` and `-x` find any match with the boundaries**, not only the leftmost and longest one: `grep -Ex 'a|ab'` takes the line `a`, and `grep -w 'a.*b'` the line `a b bx`.
- `grep ''` takes every line; it was an invalid regular expression.
- **`sed s///g`: `^` is the line's start alone**: `s/^a/x/g` turned `aaa` into `xxx`. An empty match where the last one ended is none: `s/b*/-/g` makes `-a-c-` of `abc`.

## [0.5.3] — 2026-12-23

### Fixed

- **`tee` exits 1 when a file's last bytes did not reach the disk** (AGORA-1567).

## [0.5.2] — 2026-11-11

### Changed

- No `unsafe` (Agora #470): `bx_set_name` (the name diagnostics carry) kept the caller's strings as raw string globals, which takes an `unsafe` setter. The configuration is now a `Locked` value made at start and set before serving. Each string is the configuration's own copy, read whole by any worker, and a global set at start and changed only through its lock is what the proof's A3.6 and A3.2 cover. The public functions keep their names and arguments.

## [0.5.1] — 2026-11-03

Requires NURL 0.86.0.

### Changed

- Builds with NURL 0.86.0 (Agora #422): `bx_set_name` keeps a copy of the dispatcher's name, which may go before the global does.

## [0.5.0] — 2026-10-15

### Changed

- No `unsafe` left. Process control goes through the new safe stdlib
  surface in stdlib/std/process.nu (`process_run_inherit`, `posix_execvp`,
  `posix_wait_exit`, `posix_pipe`, `posix_read_append`) instead of hand-built
  argv arrays, status words and pipe buffers: external commands, `exec`,
  `env`, `find -exec`, `xargs`, pipelines and `$(…)`.

### Fixed

- The shell test compared `ls nonexistent-entry` against busybox's sh,
  which may run the system's GNU ls (exit 2) rather than its own applet
  (exit 1, as nurlbox's); the case uses `cat`, whose status is 1
  everywhere.

## [0.4.0] — 2026-10-14

### Changed

- 8 `unsafe` functions left of 90, all of them process control the
  standard library has no safe form of: the shell's fork / pipe / exec
  and waitpid, `find -exec`, `xargs` and `env`'s exec.
- The shell's state is one value its `sh` run owns and lends `inout` to
  the interpreter, where it was a raw word in a global read back through
  `arc_ptr` — nothing tied it to the state's owner, and a nested `sh`
  (an applet run from a script) swapped it by hand.
- Strings are appended with `string_append` / `string_push_window` and
  written with `write_slice` (NUL-exact, checked) instead of a raw
  pointer and a length; `od`, `hexdump`, `xxd`, `strings` and `tr` read
  their input and tables through checked byte views.
- `whoami`, `id`, `groups`, `test -O/-G` and `ln` use the standard
  library's `proc_self_*` and `fs_link` instead of declaring libc's
  `getuid` / `getgroups` / `link` themselves; `getgroups` was read back four
  bytes at a time through a raw pointer.
- `grep -F` and `sed` hold a real `Regex` (compiled from `^`) in a slot
  that needs none, where a zero bit pattern posed as one.
- The applet hook (`bx_dispatch_set`) is a `Locked` global set at start; a
  dispatch copies the closure out and runs it unlocked, so an applet may
  dispatch again.

The busybox differential gives the same result as 0.3.5 (347 of 348, the
one difference `ls`'s exit status for a missing entry, 2 as GNU against
busybox's 1). `tr`, `grep -F`, `od` and `sed` on 32 MB run as fast or
faster (125/145/846/2827 ms against 127/154/893/2817).

## [0.3.5] — 2026-10-14

Requires NURL 0.73.0 (`slice_at`, `slice_put`, `rc_take`, `locked_take`).

### Changed

- Loops that read or wrote through `vec_data` pointers index slices (`slice_at` / `slice_put`, as fast as the pointers), and functions with nothing raw in them are no longer marked `unsafe`.
- 11 fewer functions are `unsafe` than in 0.3.4 (90 left).

## [0.3.4] — 2026-10-12

Requires NURL 0.73.0, in which a field written through a raw pointer
drops what it held, a mutable module global may own a `String`, a `Vec`
or a handle, and a foreign function may take an `inout` parameter.
The published 0.3.3 does not compile under it.

### Changed

- The zero `Regex` handles `sed` and `grep` keep until a pattern is
  compiled are built with the cast `# Regex # s 0`: a standard-library
  handle now holds its state in a `( Shared T )`.
- The dispatch table is a module global that owns it, where it was raw
  memory kept as an address.

## [0.3.3] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.3.2 does not compile under it.

### Changed

- `ShState` keeps its state in an `Arc` (stdlib/std/arc.nu) instead of an
  `rcbox`. The share and drop hooks are ordinary safe functions — the Arc
  does the counting — and so are the constructors that build one from a
  whole value; every copy is still the same state, and its last owner
  releases it.
- Its `--version` (or the version it reports) is read from `nurl.toml`
  with `( pkg_version )` instead of being written by hand, so it can no
  longer drift from the manifest.
- `bx_dispatch_set` is `unsafe`: it keeps the dispatch table in an `rcbox`
  behind a module global, which NURL 0.73.0 allows only in `unsafe` code.

## [0.3.2] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.3.1 does not compile under 0.72.0. The functions that do are
declared `unsafe`. Output is written with `write_string`, where
`nurl_print_bytes` took a raw pointer and a length. No change in
behaviour.

Loops that walked a string with `nurl_str_get` — which measures the
string from its start on every call, so a scan is quadratic in the
string's length, and nurlc 0.72 warns about the shape — read through a
view measured once (`slice_of_str` + `slice_byte`). No change in
behaviour.

## [0.3.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.3.0 does
not compile under 0.71.0.

## [0.3.0] — 2026-10-03

Requires NURL 0.69.0.

Nothing is released by hand any more.

- Every `string_free`, `vec_free`, `vec_free_with`, `bx_opts_free`,
  `path_free`, `regex_free`, `tar_entries_free` and `rng_free` call is gone
  (525 calls), and so are the package's own release helpers (`bx_opts_free`,
  `bx_free_lines`, the `__*_free` functions of `ls`, `cut`, `grep`, `mount`,
  `sed`, `dd` and the shell): every one only released what the compiler now
  drops at the end of its owner's scope.
- The shell's state was a `nurl_alloc`'d block reached through a global and
  freed by hand. It is now a handle (`ShState`, over an rcbox) that `sh`
  owns; the global only points at the innermost running shell's state.
  Fixed: an in-process `sh -c …` run from a script (`sh -c 'sh -c "echo
  inner"; echo outer'`) set the outer shell's state pointer to null when it
  returned, and the outer shell crashed on its next command. Each run now
  gets its own state and hands the outer one back.
- `set` and function calls replaced the positional parameters with a store
  through the state pointer, which never dropped the old ones; they now
  empty the list in place.
- `tr`'s byte tables and the `waitpid` / `pipe` / `execvp` / `getgroups`
  scratch buffers are owned `Vec`s instead of `nurl_zalloc` blocks freed by
  hand; the applet-dispatch hook is an rcbox the global owns.
- `grep -i` lowers each line into one reused buffer instead of a fresh
  String per line: 6.4 % fewer instructions on a 200 000-line file. The other
  applets measured (`grep`, `sed`, `sort`, `uniq`, `wc`, `cut`, `tr`,
  `md5sum`, `find`, `du`, `ls -lR`, a `sh` loop) are within ±0.3 % or better
  (`sh` −1.3 %), with identical output.

## 0.2.1

The shell applet no longer reaches into the program's entry point, and the
free functions take a **`sink`**.

`src/sh.nu` called `bx_run_applet` — the dispatch table in `src/main.nu` that
names every applet there is. The publish gate typechecks every module ALONE,
and a library module cannot import the entry point without making a circle,
so this package could not be published at all. `main.nu` now hands the table
over as a value at startup (`bx_dispatch_set`) and the shell calls what it was
given; `bx_is_applet` and the applet-name list move to `bx.nu` beside it. Five
other modules gained the imports they were resolving through some other file's
`$` lines.

The `sink` half is the ownership hardening in toolchain 0.65.0 (#1107): a free
function must consume the handle it releases. That landed in the monorepo and
this package was never republished, so the registry has been serving 0.2.0
with different source ever since.

No behaviour changes: 348 tests pass, including the shell section that runs
applets through the new hook.
