# tests/cases.sh — the case list, sourced by nurlbox_test.sh.
#
# Grouped by applet. `dt` compares text output, `dtb` compares raw bytes
# (so a missing or extra trailing newline fails), `expect` states an
# answer outright.

echo "[echo]"
dt  echo hello world
dt  echo -n no trailing newline
dt  echo -e 'tab\there\nand a line'
dt  echo -E 'literal\tbackslash'
dt  echo
dt  echo -- --not-an-option
dt  echo -x -- keeps the dash

echo "[cat]"
dtb cat four.txt
dtb cat four.txt words.txt
dtb cat nonl.txt
dtb cat crlf.txt
dtb cat binary.bin
dtb cat empty.txt
dtb --stdin four.txt cat
dtb --stdin four.txt cat -
dtb cat -n four.txt
dtb cat -b words.txt
dtg cat -E four.txt
dtg cat -T tabs.txt
dtb cat -A tabs.txt
dtg cat -s words.txt
dtg cat -n nonl.txt
dtb cat -n crlf.txt

echo "[head]"
dtb head four.txt
dtb head -n 2 four.txt
dtb head -2 four.txt
dtb head -n 0 four.txt
dtb head -n 99 four.txt
dtb head -c 5 four.txt
dtb head four.txt words.txt
dtb head -q four.txt words.txt
dtb head -v four.txt
dtb --stdin hundred.txt head -n 3
dtb head -n 3 nonl.txt

echo "[tail]"
dtb tail four.txt
dtb tail -n 2 four.txt
dtb tail -2 four.txt
dtb tail -n 99 hundred.txt
dtb tail -n +95 hundred.txt
dtb tail -c 6 four.txt
dtb tail four.txt words.txt
dtb --stdin hundred.txt tail -n 3
dtb tail -n 1 nonl.txt

echo "[wc]"
dt  wc four.txt
dt  wc -l four.txt
dt  wc -w words.txt
dt  wc -c four.txt
dt  wc -L words.txt
dt  wc -lw four.txt
dt  wc four.txt words.txt
dt  wc -c four.txt words.txt
dt  --stdin words.txt wc
dt  wc empty.txt
dt  wc nonl.txt

echo "[seq]"
dt  seq 5
dt  seq 3 7
dt  seq 2 2 10
dt  seq 10 -2 2
dt  seq -s , 1 4
dt  seq 0

echo "[true/false]"
dt  true
dt  false

echo "[pwd/basename/dirname]"
dt  basename /a/b/c.txt
dt  basename /a/b/c.txt .txt
dt  basename /a/b/
dt  basename c.txt .txt
dt  dirname /a/b/c.txt
dt  dirname c.txt
dt  dirname /
dt  dirname /a/

echo "[system]"
dt  uname
dt  uname -a
dt  uname -srm
dt  hostname
dt  whoami
dt  id
dt  id -u
dt  id -g
dt  groups
dt  nproc
dt  arch
dt  which sh
dtg printenv HOME

echo "[printf]"
dt  printf 'plain\n'
dt  printf '%s|%s\n' a b
dt  printf '%d %i %u\n' 42 -7 9
dt  printf '%x %X %o\n' 255 255 8
dt  printf '%5d|%-5d|%05d\n' 42 42 42
dt  printf '%c%c\n' ab cd
dt  printf '%s\n' one two three
dt  printf 'tab\there\n'
dt  printf '%%\n'
dt  printf '%.2s\n' abcdef

echo "[ls]"
dt  ls .
dt  ls -1 .
dt  ls -a .
dt  ls -A .
dt  ls sub
dt  ls -R .
dt  ls -F .
dt  ls -d .
dt  ls four.txt words.txt
dt  ls nonexistent-entry
dt  ls -i four.txt
dt  ls -s four.txt

echo "[stat]"
dt  stat four.txt
dt  stat sub
dt  stat -c '%n %s %F %a %A %h %u %g' four.txt
dt  stat -c '%n' nonexistent-entry

echo "[du]"
dt  du sub
dt  du -s sub
dt  du -a sub
dt  du -k sub
dt  du -c sub

echo "[find]"
# find emits in directory order, which is the filesystem's business;
# nurlbox sorts each directory so a run is reproducible. Compare the two
# as SETS — the contents are the contract, the order is not.
dtsort find sub
dtsort find . -maxdepth 1 -type d
dtsort find . -name '*.txt'
dtsort find . -type f -name 'four*'
dtsort find . -maxdepth 1 ! -type d
dtsort find . -name 'a*' -o -name 'b*'

echo "[mutating: mkdir/rm/cp/mv/ln/touch]"
dtfs mkdir newdir
dtfs mkdir -p a/b/c
dtfs rmdir empty
dtfs rm src/a.txt
dtfs rm -r src
dtfs rm -f nonexistent
dtfs cp src/a.txt dst/
dtfs cp src/a.txt dst/renamed.txt
dtfs cp -r src dst/copied
dtfs cp -a src dst/arch
dtfs mv src/a.txt dst/
dtfs mv src dst/moved
dtfs ln -s a.txt src/newlink
dtfs ln src/a.txt src/hard.txt
dtfs touch src/brand-new
dtfs touch -c src/absent
dtfs chmod 600 src/a.txt
dtfs chmod u+x,go-r src/b.txt
dtfs chmod -R 700 src
dtfs truncate -s 2 src/a.txt

echo "[filters]"
dtb tac four.txt
dtb rev four.txt
dtb nl four.txt
dtb nl -ba words.txt
dtg nl -nrz -w4 four.txt
dtb sort dupes.txt
dtb sort -r dupes.txt
dtb sort -u dupes.txt
dtb sort -n hundred.txt
dtb sort -f dupes.txt
dtb uniq dupes.txt
dtb uniq -c dupes.txt
dtb uniq -d dupes.txt
dtb uniq -u dupes.txt
dtb cut -c1-3 four.txt
dtb cut -c2- four.txt
dtb cut -f1 tabs.txt
dtb cut -f2,3 tabs.txt
dtb cut -d: -f1 four.txt
dtb --stdin four.txt tac
dtb --stdin four.txt rev
dtb --stdin four.txt sort

echo "[tr]"
dtb --stdin four.txt tr a-z A-Z
dtb --stdin four.txt tr -d aeiou
dtb --stdin words.txt tr -s ' '
dtb --stdin four.txt tr '[:lower:]' '[:upper:]'
dtb --stdin four.txt tr -c 'a-z\n' .

echo "[hashes]"
dt  md5sum four.txt
dt  sha1sum four.txt
dt  sha256sum four.txt
dt  sha512sum four.txt
dt  md5sum four.txt words.txt
dt  md5sum binary.bin
dt  crc32 four.txt
dtg cksum four.txt
dt  --stdin four.txt md5sum
dtb base64 four.txt
dtb base64 binary.bin
dt  base64 -d /dev/null

echo "[grep]"
dt  grep alpha four.txt
dt  grep -i ALPHA four.txt
dt  grep -v alpha four.txt
dt  grep -n a four.txt
dt  grep -c a four.txt
dt  grep -l a four.txt words.txt
dt  grep -w one words.txt
dt  grep -x alpha four.txt
dt  grep -o 'a.*a' four.txt
dt  grep -E 'al(pha|ph)' four.txt
dt  grep 'al\(pha\|ph\)' four.txt
dt  grep -F 'a.*a' four.txt
dt  grep '^b' four.txt
dt  grep 'a$' four.txt
dt  grep nomatch four.txt
dt  grep -e alpha -e bravo four.txt
dt  grep -r alpha sub
dt  --stdin four.txt grep alpha
# every match of a line, and boundaries that another match than the leftmost
# and longest has (GNU's grep: busybox looks at one match of a line)
dtg grep -o a four.txt
dtg grep -on 'e\?' words.txt
dtg grep -ow '[a-z]*' words.txt
dtg grep -w 't.*e' words.txt
dtg grep -E -x 'al|alpha' four.txt
dtg grep -F -e alpha -e avo -o four.txt
dtg grep -F -w one words.txt
dtg grep '' words.txt
dtg grep -E 'a)|(b' four.txt

echo "[test]"
dt  test 1 -eq 1
dt  test 1 -eq 2
dt  test 1 -ne 2
dt  test 3 -lt 4
dt  test 4 -le 4
dt  test 5 -gt 4
dt  test 5 -ge 6
dt  test -f four.txt
dt  test -f sub
dt  test -d sub
dt  test -e four.txt
dt  test -s four.txt
dt  test -s empty.txt
dt  test -z ""
dt  test -n abc
dt  test abc = abc
dt  test abc != def
dt  test ! -f nope
dt  test 1 -eq 1 -a 2 -eq 2
dt  test 1 -eq 2 -o 2 -eq 2
dt  test -r four.txt
dt  test -w four.txt

echo "[expr]"
dt  expr 1 + 2
dt  expr 7 - 9
dt  expr 6 '*' 7
dt  expr 10 / 3
dt  expr 10 % 3
dt  expr 10 '>' 9
dt  expr 2 '<' 10
dt  expr abc = abc
dt  expr abc = def
dt  expr length abcdef
dt  expr substr abcdef 2 3
dt  expr index abcdef d
dt  expr 1 '|' 0
dt  expr 0 '&' 1

echo "[xargs]"
dtb --stdin four.txt xargs echo
dtb --stdin four.txt xargs -n1 echo
dtb --stdin four.txt xargs -n2 echo

echo "[sed]"
dtb sed 's/a/A/' four.txt
dtb sed 's/a/A/g' four.txt
dtb sed 's/a/A/2' words.txt
dtb sed -n '2p' four.txt
dtb sed -n '2,3p' four.txt
dtb sed '2d' four.txt
dtb sed '$d' four.txt
dtb sed -n '/bravo/p' four.txt
dtb sed '/bravo/d' four.txt
dtb sed -n '/alpha/,/charlie/p' four.txt
dtb sed 's/\(al\)\(pha\)/\2\1/' four.txt
dtb sed -E 's/(al)(pha)/\2\1/' four.txt
dtb sed 's/alpha/[&]/' four.txt
dtb sed 'y/abc/xyz/' four.txt
dtb sed -n '$=' four.txt
dtb sed '2q' four.txt
dtb sed -n '2{p;p}' four.txt
dtb sed '1!d' four.txt
dtb sed -e 's/a/A/' -e 's/b/B/' four.txt
dtb sed 'G' four.txt
dtb sed -n '1h;2,$H;${g;p}' four.txt
dtb sed '2i\INSERTED' four.txt
dtb sed '2a\APPENDED' four.txt
dtb sed '2c\CHANGED' four.txt
dtb --stdin four.txt sed 's/a/A/'
dtb sed 's/x/y/' nonl.txt
# the anchors are the line's ends, not the last match's, and an empty match
# beside a match is none
dtg sed 's/^./X/g' four.txt
dtg sed 's/a*/-/g' four.txt
dtg sed -E 's/(l?)(a|$)/<\2\1>/g' four.txt
dtg sed 's/[a-z]*/[&]/2g' words.txt
# A line of 1 MB with a match at every other byte: each is found from where
# the last one ended, in one pass (a pass per match would take hours).
printf 'ab%.0s' $(seq 500000) > "$FX/long.txt"; echo >> "$FX/long.txt"
long() { # what want command...
    local what="$1" want="$2"; shift 2
    local got; got="$(cd "$FX" && timeout 60 "$NB" "$@" | md5sum)"
    if [ "$got" = "$want" ]; then ok; else bad "a line of 1 MB: $what"; fi
}
long 's/a/x/g' "$(sed 's/a/x/g' "$FX/long.txt" | md5sum)" sed 's/a/x/g' long.txt
long 's with a group' "$(sed 's/ab/ba/g' "$FX/long.txt" | md5sum)" sed -E 's/(a)(b)/\2\1/g' long.txt
long 'grep -o' "$(yes a | head -500000 | md5sum)" grep -o a long.txt
long 'grep -w' "$(printf '' | md5sum)" grep -w a long.txt
long 'grep -x' "$(printf '' | md5sum)" grep -x a long.txt
rm -f "$FX/long.txt"

echo "[textmisc]"
# `paste` over ragged inputs: busybox drops the delimiter for an
# exhausted file, coreutils keeps it — the empty field is still a field,
# so the reference here is coreutils.
dtg comm four.txt dupes.txt
dtg comm -12 four.txt four.txt
dtg comm -3 four.txt dupes.txt
dtg paste four.txt words.txt
dtb paste -s four.txt
dtg paste -d, four.txt words.txt
dtb fold -w 4 four.txt
dtb fold -w 6 -s words.txt
dtb fold -3 four.txt
dtb expand tabs.txt
dtb expand -t 4 tabs.txt
dtg unexpand -a four.txt
dtg sum four.txt
dtg sum -s four.txt
dtb factor 90
dtb factor 97
dtb factor 1 2 3 4 100 101

echo "[binio]"
dtb od four.txt
dtb od -c four.txt
dtb od -b four.txt
dtb od -tx1 four.txt
dtb od -An -tx1 four.txt
dtb od -Ad -td2 four.txt
dtb od binary.bin
dtb hexdump -C four.txt
dtb hexdump four.txt
dtb hexdump -C binary.bin
dtb xxd four.txt
dtb xxd -p four.txt
dtb xxd -c 8 four.txt
dtb xxd binary.bin
dt  cmp four.txt four.txt
dt  cmp four.txt words.txt
dt  cmp -l four.txt words.txt
dt  cmp -s four.txt words.txt
dtb strings binary.bin
dtb strings -n 2 four.txt

echo "[archive/proc]"
dt  kill -l

echo "[sh]"
dtsh 'echo hello'
dtsh 'echo "a b" c'
dtsh "echo 'a b' c"
dtsh 'x=5; echo $x'
dtsh 'x=5; echo "${x}0"'
dtsh 'echo $((2+3*4))'
dtsh 'echo $(( (2+3) * 4 ))'
dtsh 'x=3; echo $((x*x))'
dtsh 'echo ${UNDEF:-fallback}'
dtsh 'v=abc; echo ${#v}'
dtsh 'v=hello; echo ${v%llo}; echo ${v#he}'
dtsh 'v=a.b.c; echo ${v##*.}; echo ${v%%.*}'
dtsh 'true && echo yes'
dtsh 'false || echo no'
dtsh 'if true; then echo t; else echo f; fi'
dtsh 'if false; then echo a; elif true; then echo b; else echo c; fi'
dtsh 'for i in a b c; do echo $i; done'
dtsh 'i=0; while [ $i -lt 3 ]; do echo $i; i=$((i+1)); done'
dtsh 'x=1; until [ $x -gt 3 ]; do echo $x; x=$((x+1)); done'
dtsh 'for i in 1 2 3 4; do if [ $i = 3 ]; then break; fi; echo $i; done'
dtsh 'for i in 1 2 3; do if [ $i = 2 ]; then continue; fi; echo $i; done'
dtsh 'case abc in a*) echo matched;; *) echo no;; esac'
dtsh 'case zzz in a*) echo matched;; *) echo no;; esac'
dtsh 'f() { echo "in f $1"; }; f arg'
dtsh 'f() { return 3; }; f; echo $?'
dtsh 'echo $(echo nested)'
dtsh 'echo `echo backtick`'
dtsh 'echo a | tr a-z A-Z'
dtsh 'echo one | cat | tr a-z A-Z'
dtsh 'echo $?; false; echo $?'
dtsh 'set a b c; echo $#; echo $1 $3; shift; echo $1'
dtsh 'set a b c; for x in "$@"; do echo [$x]; done'
dtsh 'set "a b" c; for x in "$@"; do echo [$x]; done'
dtsh 'echo *.txt'
dtsh 'echo nomatch-glob*'
dtsh 'for f in *.txt; do echo "f=$f"; done'
dtsh 'x=outer; ( x=inner ); echo $x'
dtsh 'x=outer; { x=inner; }; echo $x'
# (cat, not ls: busybox's sh may run the system's GNU ls, which exits 2)
dtsh 'cat nonexistent-entry 2>/dev/null; echo rc=$?'
dtsh 'echo out 2>&1 | cat'
dtsh 'seq 3 | while read n; do echo "got $n"; done'
dtsh 'a=1 b=2; echo $a$b'
dtsh 'FOO=bar; unset FOO; echo "[${FOO}]"'
dtsh 'echo a; exit 5; echo b'
dtsh 'cat <<EOF
one
two
EOF'
dtsh 'printf "%s-%s\n" x y'
dtsh 'wc -l < four.txt'
dtsh 'grep alpha four.txt | wc -l'

# What a word is made of, and what a script relies on: names that end where
# a quote does, words that vanish, patterns with quoted wildcards, functions
# from `eval` and `.`, here documents, $IFS, `read`, `elif` after `elif`.
dtsh 's=ab; echo $s"x"'
dtsh 's=ab; echo "$s"x'
dtsh 's=ab; echo "$s""x"'
dtsh 's=ab; echo $s'\''x'\'''
dtsh 's=ab; echo '\''$s'\''$s'
dtsh 'u=; set -- $u; echo $#'
dtsh 'set -- $nope a; echo $#'
dtsh 'set -- "" "$nope" '\'''\''; echo $#'
dtsh 'eval '\''f() { echo hi $1; }'\''; f 3'
dtsh 'eval '\''f() { echo one; }'\''; g() { echo two; }; f; g'
dtsh 'd=$(mktemp -d); printf '\''lib() { echo from lib; }\n'\'' > $d/L; . $d/L; rm -r $d; lib'
dtsh 'x=a.b.c; echo ${x#*.} ${x##*.} ${x%.*} ${x%%.*}'
dtsh 'x=/usr/lib/libx.so.1; echo ${x##*/} ${x%/*} ${x%%.so*}'
dtsh 'x='\''a*b*c'\''; echo "${x#*\*}" "${x##*"*"}"'
dtsh 'x=abc; echo ${x#b} ${x%b} ${x#} ${x%c} ${x#abc}. ${x##*}.'
dtsh 'x=aXbXc; p='\''*X'\''; echo ${x#$p} ${x##$p}'
dtsh 'x=foo.tar.gz; echo "${x%.gz}" "${x%.*z}" "${x%[a-z]z}"'
dtsh 'case abc in a*) echo 1;; *) echo 2;; esac'
dtsh 'case '\''*'\'' in "*") echo star;; *) echo any;; esac'
dtsh 'case abc in "*") echo star;; *) echo any;; esac'
dtsh 'case abc in '\''a'\''*) echo q;; esac'
dtsh 'case abc in x|abc) echo alt;; esac'
dtsh 'case "a|b" in "a|b") echo bar;; *) echo no;; esac'
dtsh 'p='\''a|b'\''; case a in $p) echo yes;; *) echo no;; esac'
dtsh 'b=1; a=2; set | grep '\''^[ab]='\'' | tr -d "'\''"'
dtsh 'a=1; unset a; echo "[$a]"'
dtsh 'a=1; b=2; unset a; a=3; echo $a$b'
dtsh 'f() { echo $1 $#; }; f a b; f; f "x y"'
dtsh 'f() { echo a; }; f() { echo b; }; f'
dtsh 'echo $((1+2*3)) $(( (1+2)*3 )) $((7%4)) $((-3+5)) $((1<2)) $((2==2&&1!=1)) $((0||3))'
dtsh 'i=5; echo $((i+1)) $(($i*2)) $((i*i-i/2))'
dtsh 'echo $((1<=0)) $((3>=3)) $((!0)) $((10/3))'
dtsh 'i=0; while [ $i -lt 5 ]; do i=$((i+1)); done; echo $i'
dtsh 'cat <<X
a $((1+1)) b
X'
dtsh 'v=q; cat <<X; echo after
$v ${v}z "$v"
X'
dtsh 'cat <<'\''X'\''
$v `no`
X'
dtsh 'f() { shift; echo $*; }; f 1 2 3'
dtsh 'set -- a b c; for i; do printf $i.; done; echo'
dtsh 'set -- a b c; shift 2; echo $1 $#'
dtsh 'set -- "a b" c; for i in "$@"; do echo "[$i]"; done'
dtsh 'true && true && false || echo f'
dtsh 'x=5; (x=6); echo $x'
dtsh 'x=`echo hi`; echo $x'
dtsh 'echo ${nope:-d} ${nope-e} ${nope:+f}g'
dtsh 'x=abc; echo ${#x}'
dtsh 'x=1; x=2 true; echo $x'
dtsh 'IFS=:; x=a:b:c; for i in $x; do echo $i; done'
dtsh 'x="a  b"; echo $x; echo "$x"'
dtsh 'type f 2>/dev/null || echo none'
dtsh 'if false; then echo 1; elif true; then echo 2; else echo 3; fi'
dtsh 'f() { local z=1; echo $z; }; f'
dtsh 'echo a{b}c "d}e"'
dtsh 'for i in 1 2 3; do [ $i = 2 ] && continue; echo $i; done'
dtsh 'for i in 1 2 3; do [ $i = 2 ] && break; echo $i; done'
dtsh 'echo "a$" '\''$'\'' $'
dtsh 'echo "$(echo "in ner")"'
dtsh 'echo $(echo a; echo b)'
dtsh 'x="$(echo "a b")"; echo "$x"'
dtsh 'echo "$(echo ")")" $(echo '\'')'\'')'
dtsh 'echo "`echo "q r"`"'
dtsh 'x=q; echo "$(echo "$x$(echo "z")")"'
dtsh 'echo ${nope:-"a b"} "${nope:-"a b"}" ${nope:-a b}'
dtsh 'echo "${nope:-a  b}" ${nope:-a  b}'
dtsh 'set -- ${nope:-a b} ; echo $#'
dtsh 'set -- "${nope:-a b}" ; echo $#'
dtsh 'set -- ${nope:-"a b"} ; echo $#'
dtsh 'x=1; echo ${nope:-${x}} ${nope:-$(echo k)}'
dtsh 'x=; echo ${x-d}. ${x:-d}. ${x+d}. ${x:+d}.'
dtsh 'echo ${y:=z}; echo $y'
dtsh 'set -- 1 2 3 4 5 6 7 8 9 10 11; echo ${11} $11 ${#} $#'
dtsh 'set -- a b; echo "${@}" "$*"'
dtsh 'set -- a b; for i in "x$@y"; do echo "[$i]"; done'
dtsh 'set --; for i in "$@"; do echo no; done; echo $#'
dtsh 'set -- "" b; for i in "$@"; do echo "[$i]"; done'
dtsh 'set -- "a b" "c"; for i in $@; do echo "[$i]"; done; for i in $*; do echo "[$i]"; done'
dtsh 'IFS=:; set -- a b; echo "$*"'
dtsh 'IFS=:; x=a::b:; for i in $x; do echo "[$i]"; done'
dtsh 'IFS=": "; x="a : b:c d"; for i in $x; do echo "[$i]"; done'
dtsh 'IFS=:; for i in a:b; do echo "[$i]"; done'
dtsh 'x=" a b "; for i in [$x]; do echo "$i"; done'
dtsh 'x='\''*'\''; echo "$x" '\''*'\'' "*" \*'
dtsh 'echo a\ b "a\
b"'
dtsh 'if false; then echo 1; elif false; then echo 2; elif true; then echo 3; else echo 4; fi'
dtsh 'if false; then echo 1; elif false; then echo 2; else echo 4; fi'
dtsh 'f() { f() { echo new; }; echo old; }; f; f'
dtsh 'f() { eval '\''echo $1'\''; }; f 7'
dtsh 'f() { echo $1; [ $1 -gt 0 ] && f $(($1-1)); }; f 3'
dtsh 'f() { set -- z; echo $1; }; set -- q; f; echo $1'
dtsh 'echo "a b" | while read -r l; do echo "<$l>"; done'
dtsh 'echo "  a   b  c  " | while read x y; do echo "<$x|$y>"; done'
dtsh 'echo "  a b  " | while read l; do echo "<$l>"; done'
dtsh 'echo '\''a:b:c'\'' | while IFS=: read x y; do echo "<$x|$y>"; done'
dtsh 'printf '\''a\\\nb\n'\'' | while read l; do echo "<$l>"; done'
dtsh 'printf '\''x y z\n'\'' | { read a b c d; echo "$a.$b.$c.$d."; }'
dtsh 'cat <<X
a'\''b "c" \$x \\ $(echo sub) `echo tick`
X'
dtsh 'cat <<-X
	tabbed
	  more
X'
dtsh 'x=5; cat <<X | cat
$((x*2)) ${x} ${x%5}. ${nope:-"d"}
X'
dtsh 'x='\''a b'\''; y=$x; echo "$y"'
dtsh 'x=a; y=b; echo $x$y ${x}$y $x.$y "$x$y"'
dtsh 'x=aaa; echo ${x%%a*}. ${x%a*}. ${x##*a}. ${x#*a}.'
dtsh 'x=/a/b/; echo ${x%/} ${x%%/*}. ${x#/}'
dtsh 'x='\''[a]b'\''; echo ${x#[a]} "${x#'\''[a]'\''}" ${x#\[a\]}'
dtsh 'x=abc; case $x in ?b?) echo m;; esac; case $x in [!a]*) echo n;; [a-c]bc) echo o;; esac'
dtsh 'case x in a|b) echo 1;; c|x) echo 2;; esac'
dtsh 'case "" in "") echo empty;; esac'
dtsh 'case a in ("a") echo paren;; esac'
dtsh 'x=b; case b in $x) echo var;; esac'
dtsh 'i=3; echo $((i*(i+1)/2)) $((${i}+1)) $(( $i > 2 ))'
dtsh 'echo $((1)) $(( 010 - 8 + 1))'
dtsh 'a=1 && b=2 && echo $a$b'
dtsh 'echo a;echo b'
dtsh 'echo a # comment'
dtsh 'echo a#b'
dtsh 'echo 1 2>&1'
dtsh '{ echo g; echo h; } | cat'
dtsh '(echo s; exit 3); echo $?'
dtsh 'false; echo $?'
dtsh 'true; ! true; echo $?'
dtsh 'x=$(false); echo $?'
dtsh 'for f in a b; do for g in 1 2; do echo $f$g; done; done'
dtsh 'n=0; until [ $n -ge 3 ]; do n=$((n+1)); done; echo $n'
dtsh 'for i in 1 2 3; do for j in 1 2; do [ $j = 2 ] && continue 2; echo $i$j; done; done'
dtsh 'set -- a "b c"; echo "$1|$2|$#"; shift; echo "$1|$#"'
dtsh 'type nosuchcmd_x; echo $?'
dtsh 'x=1; f() { x=2; }; f; echo $x'
dtsh 'echo "$((2+3))x" "${x:-1}y"'
dtsh 'echo $(echo $(echo $(echo deep)))'
dtsh 'echo ${x:-$(echo "}")}'
dtsh 'echo "a${nope}b" a${nope}b'
dtsh 'v="x y"; set -- $v$v; echo $#'
dtsh 'v="x y"; set -- "$v"$v; echo $# "$1"'
dtsh 'd=$(mktemp -d); cd $d; touch ab b; echo ** *""* "*"*; rm -r $d'
dtsh 'IFS=; set -- a a; v=$*; echo "$v"'
dtsh 'IFS=:; set -- '\'''\'' d d; printf '\''<%s>'\'' ${@}c'
dtsh 'set -- "b c" d; v=x$*.; echo "$v"'
dtsh 'set -- a '\'''\'' '\'''\''; v="${@}"; printf '\''<%s>'\'' "$v"'
dtsh 'u=; printf '\''<%s>'\'' ${u%%"a"}$u - ${u#\*} "${u:+x}"'
dtsh 'set -- "a b" c; printf '\''<%s>'\'' ${1+"$@"}; printf '\''<%s>'\'' "${1+$@}"; printf '\''<%s>'\'' ${1+$@}'
dtsh 'set --; printf '\''<%s>'\'' a ${1+"$@"} b'
dtsh 'set -- "a b" c; case $* in "a b c") echo joined;; esac'
dtsh 'x=abab; y='\''a*b'\''; echo ${x%[!a]"$y"} "${x%[!a]"$y"}" "${x%a*b}"'
dtsh 'printf '\''<%s>'\'' ""$nope '\'''\'' "$nope"$nope $nope'
dtsh 'x='\''~'\''; HOME=/h; echo $x ~ "~" "${nope:-~}" ${nope:-~} ~/a'
dtsh 'd=$(mktemp -d); cd $d; mkdir d e; touch f; echo */ d*/ f*/ */.; rm -r $d'
dtsh 'printf '\''a\\b\\\\c\n'\'' | while read l; do printf '\''<%s>\n'\'' "$l"; done'
dtsh 'printf '\''a\\b\\\\c\n'\'' | while read -r l; do printf '\''<%s>\n'\'' "$l"; done'
dtsh 'FOO=1 true; echo "[$FOO]"'
dtsh 'FOO=a; FOO=b printenv FOO; echo $FOO'
dtsh 'export FOO=a; FOO=b printenv FOO; printenv FOO; echo $FOO'
dtsh 'f() { echo $V; }; V=1; V=2 f; echo $V'
dtsh 'A=1 B=2 printenv A B; echo "[$A$B]"'
dtsh 'echo $((0x1f)) $((0X10+1)) $((017)) $((0))'
dtsh '! false; echo $?'
dtsh 'if ! false; then echo yes; fi'
dtsh '! false && echo and'
dtsh 'x=a.b; echo "${x%'\''.b'\''}" "${x%\.b}" "${x:-'\''q'\''}" "${nope:-'\''q'\''}" "${nope:-\q}"'
dtsh 'x='\''a"b'\''; echo "${x#a\"}" "${x%'\''"b'\''}"'

# Quoted bytes in a class stand for themselves; a `[` that nothing closes is one.
for c in 'case "*" in [\*]) echo yes;; *) echo no;; esac' 'case a in ["*"a]) echo yes;; esac' 'case "]" in [a"]"]) echo yes;; esac' \
    'case b in [a"-"c]) echo yes;; *) echo no;; esac' 'case - in [a"-"c]) echo yes;; esac' 'case b in [a-c]) echo yes;; esac' \
    'case "!" in ["!"a]) echo yes;; esac' 'case x in ["!"a]) echo yes;; *) echo no;; esac' 'case "*" in [!"*"a]) echo yes;; *) echo no;; esac' \
    'case "]" in []a]) echo yes;; esac' 'case . in [--/]) echo yes;; esac' 'case "[" in [) echo yes;; esac' 'case "a[" in a[) echo yes;; esac' \
    'case "^" in ["!^"]) echo yes;; esac' 'case x in ["!^"]) echo yes;; *) echo no;; esac' 'x="a*b"; echo "${x%%[\*]*}"' 'x="a]b"; echo "${x%%["]"]*}"'; do dtsh "$c"; done
# (…empty quotes in one are nothing, and a range backwards holds nothing)
for c in 'case b in [""!a]) echo yes;; esac' 'case a in [""!a]) echo yes;; *) echo no;; esac' 'case "]" in [""]a]) echo yes;; esac' 'case b in [a""-c]) echo yes;; esac' \
    'case b in [a-""c]) echo yes;; esac' 'case - in [a-""]) echo yes;; esac' 'case "[]" in [""]) echo yes;; esac' 'case a in [""]) echo yes;; *) echo no;; esac' \
    'case x in [!b-"-"]) echo yes;; esac' 'case b in [b-"-"]) echo yes;; *) echo no;; esac'; do dtsh "$c"; done
# The environment follows a variable from its `export` on, set by then or not.
for c in 'X=old; export X; X=new; sh -c "echo \$X"' 'X=old; export X; X=new :; sh -c "echo \$X"' 'export X; X=new; sh -c "echo a\$X"' "export X; X=new eval 'sh -c \"echo a\\\$X\"'" \
    'export X=1; f() { X=3; }; f; sh -c "echo a\$X"' 'export X=1; for X in 3; do :; done; sh -c "echo a\$X"' 'export X=1; X=2 true; sh -c "echo a\$X"' \
    'export X=1; unset X; X=2; sh -c "echo a\$X"' 'X=1; sh -c "echo a\$X"' 'export X; echo "${X-unset}"' 'export X=1; X=2 sh -c "echo a\$X"; sh -c "echo a\$X"'; do dtsh "$c"; done
# A shell in a shell changes nothing of the outer one's.
for c in "export X=old; sh -c 'X=new'; printenv X; echo \$X" "export X=old; sh -c 'unset X'; printenv X" "sh -c 'export Y=1'; echo \${Y-unset}; Y=2; printenv Y; echo \$?" \
    "cd /usr; sh -c 'cd /; exit 3'; echo \$?; pwd" "export X=1; sh -c 'sh -c \"X=3\"; echo \$X; X=2'; echo \$X; printenv X" "export X=1; f() { sh -c 'X=9'; }; f; printenv X" \
    "X=1; X=5 sh -c 'X=9'; echo \$X; printenv X; echo \$?"; do dtsh "$c"; done
# (…also where it gives the directory another name, and puts one in its place)
dtsh 'mkdir -p nd/one && cd nd/one && echo saved > marker && sh -c "mv ../one ../two; mkdir ../one"; cat marker; ls ..; cd ../..; rm -r nd'
# `env` runs its command beside the script, not in its place, and leaves its environment alone.
for c in 'env X=1 echo hi; echo after' 'env -i; echo "${HOME:+home}"' 'env X=2 >/dev/null; echo "[$X]"' 'export Q=1; env -u Q true; printenv Q' 'env sh -c "exit 7"; echo $?' \
    'env nosuch 2>/dev/null; echo $?' 'env -i A=1 env' 'env X=1 sh -c "echo \$X; X=3"; echo "[$X]"'; do dtsh "$c"; done
# The options behind the command are the command's.
for c in 'env X=4 sh -c "echo \$X"' 'env X=1 ls -d /' 'env -u HOME ls -d /' 'xargs echo -n </dev/null; echo after' 'echo a b | xargs -n 1 echo -n; echo' \
    'cd /usr; echo a b | xargs -n 1 sh -c "cd /; echo \$0"; pwd'; do dtsh "$c"; done
# `read` takes its line and not a byte more: what runs next reads on behind it.
for i in 'a\nb\nc\n' 'a\nb\nc' 'a\n' ''; do
    [ "$HAVE_BB" = 1 ] || { SKIP=$((SKIP+1)); break; }
    for c in 'read x; sh -c "read y; echo child:\$y"; read z; echo "$x:$z"' 'read x; (read y; echo "$y"); read z; echo "$? $x:$z"' 'read x; read y; read z; echo "$? $x:$y:$z"' \
        'while read l; do echo "<$l>"; done' 'read x; cat | cat' 'read x; env cat'; do
        want=$(printf "$i" | "$BUSYBOX" sh -c "$c" 2>/dev/null; echo "$?"); got=$(printf "$i" | "$NB" sh -c "$c" 2>/dev/null; echo "$?")
        [ "$got" = "$want" ] && ok || bad "stdin [$i] $c: got '$got', want '$want'"
        printf "$i" > "$FX/read.in"
        got=$("$NB" sh -c "$c" < "$FX/read.in" 2>/dev/null; echo "$?")
        [ "$got" = "$want" ] && ok || bad "stdin from a file [$i] $c: got '$got', want '$want'"
    done
done
rm -f "$FX/read.in"
got=$(printf 'read x\nhello\necho "$x"\nsh -c "read y; echo child:\$y"\nthere\necho end' | "$NB" sh 2>/dev/null | tr -d '$ ' | tr '\n' '~')
[ "$got" = "hello~child:there~end~" ] && ok || bad "a script on stdin, and what it reads: got '$got'"
# `kill` sends to the processes it is given, and to none where that is no number (0 is the whole group).
for c in 'kill -9 abc 2>/dev/null; echo "$? still here"' 'kill 99999999 2>/dev/null; echo $?' 'kill -9oops $$ 2>/dev/null; echo "$? still here"' 'kill -0 0000000$$; echo $?' 'kill -0 99999999999999999999 2>/dev/null; echo $?' 'sh -c "kill -- \$\$" 2>/dev/null; echo $?'; do dtsh "$c"; done
# A child that a signal ends: 128 and the signal.
for c in 'sh -c "kill -9 \$\$" 2>/dev/null; echo $?' 'env sh -c "kill -15 \$\$" 2>/dev/null; echo $?' '/bin/sh -c "kill -15 \$\$" 2>/dev/null; echo $?'; do dtsh "$c"; done
# (a class that holds no byte does not hold the last one either)
for c in 'case "$(printf "\377")" in [z-a]) echo yes;; *) echo no;; esac' 'case "$(printf "\377")" in ["!^"]) echo yes;; *) echo no;; esac'; do dtsh "$c"; done
# An empty word in quotes is an argument, whatever gave it.
for c in 'set -- "${x:-}"; echo $#' 'x=1; set -- "${x:+}" b; echo $#' 'set -- "${x-}" a; echo $#' 'set -- "${x:-""}"; echo $#' 'set -- ${x:-}; echo $#' \
    'set --; set -- "${x:-$@}"; echo $#' 'x=p; echo ${x:-$\{}' 'echo ${x:-$\{}' 'echo "${x:-a\}b}"' 'x="}b"; echo "${x#\}}"' \
    'echo "${u-"\}c"}"' 'echo ${u-"\}c"}' 'echo "a\}b"'; do dtsh "$c"; done
# What is assigned before a special builtin stays; before any other command it goes.
for c in 'unset X; X=v export X; echo "${X-unset}"' 'X=old; X=temp eval "X=new"; echo $X' 'X=old; X=temp eval "echo \$X"; echo $X' 'X=old; X=temp :; echo $X' \
    'X=old; X=temp true; echo $X' 'X=old; X=temp set -- a b; echo $X $#' 'X=old; X=temp unset Z; echo $X' 'f() { X=t return 0; }; X=o; f; echo $X' \
    'X=old; f() { echo in $X; X=changed; }; X=temp f; echo $X'; do dtsh "$c"; done
# A list of `cut` with no byte 0, no range backwards and no number too long; a key of `sort` that ends before it begins.
printf 'abc\n' > "$FX/abc.txt"; printf 'b:x\na:y\n' > "$FX/keys.txt"
for c in 0 0-2 3-1 -; do
    if (cd "$FX" && "$NB" cut -c"$c" abc.txt) > "$WORK/cut.out" 2> "$WORK/cut.err"; then bad "cut -c$c: taken"
    elif grep -q 'invalid list' "$WORK/cut.err" && [ ! -s "$WORK/cut.out" ]; then ok; else bad "cut -c$c: $(head -1 "$WORK/cut.err")"; fi
done
dtg cut -c1-9223372036854775807,2 abc.txt
dtg cut -c-2 abc.txt
for k in 2,1 2,2 3,2 1.3,1.1; do dt sort -t: -k"$k" keys.txt; done

echo "[data that must stay]"
# Written in place, a file keeps what lies before and behind.
cp "$FX/hundred.txt" "$WORK/image"; printf 'XXXX' > "$WORK/patch"
"$NB" dd if="$WORK/patch" of="$WORK/image" bs=1 seek=100 conv=notrunc status=none
want="$(head -c 100 "$FX/hundred.txt"; printf 'XXXX'; tail -c +105 "$FX/hundred.txt")"
[ "$(cat "$WORK/image")" = "$want" ] && ok || bad "dd conv=notrunc changes more than it writes"
"$NB" dd if="$WORK/patch" of="$WORK/image" bs=1 seek=50 status=none
[ "$(cat "$WORK/image")" = "$(head -c 50 "$FX/hundred.txt"; printf 'XXXX')" ] && ok || bad "dd seek= loses what lies before"
"$NB" dd if="$WORK/patch" of="$WORK/image" conv=ucase status=none 2>/dev/null && bad "dd passes over a conversion it does not know" || ok
# Names that ran out are no names to begin again with.
mkdir "$WORK/pieces"
"$NB" split -l 1 -a 1 "$FX/hundred.txt" "$WORK/pieces/x" 2>/dev/null && bad "split runs out of names and says nothing" || ok
[ "$(cat "$WORK/pieces/xa")" = 1 ] && ok || bad "split writes over its first file"
# What is written to is not what is read from, by whatever name.
printf 'abcdef' > "$WORK/in"; head -c 3000 "$FX/binary.bin" > "$WORK/xaa"; cat "$FX/hundred.txt" "$FX/hundred.txt" >> "$WORK/xaa"; cp "$WORK/xaa" "$WORK/xaa.was"
(cd "$WORK" && "$NB" split -b 100 xaa) 2>/dev/null && bad "split writes over its input" || ok
(cd "$WORK" && ln xaa pab && "$NB" split -b 100 - p < xaa) 2>/dev/null && bad "split writes over its input under another name" || ok
cmp -s "$WORK/xaa" "$WORK/xaa.was" && ok || bad "split leaves its input as it was"
ln -s in "$WORK/link"
"$NB" dd if="$WORK/in" of="$WORK/link" status=none 2>/dev/null && bad "dd empties its input" || ok
[ "$(cat "$WORK/in")" = abcdef ] && ok || bad "dd leaves its input as it was"
# An output is not emptied for an input that is not there.
"$NB" dd if="$WORK/nope" of="$WORK/in" status=none 2>/dev/null && bad "dd of nothing" || ok
"$NB" dd if="$WORK/nope" of="$WORK/in" count=0 status=none 2>/dev/null && bad "dd of nothing, no block of it" || ok
[ "$(cat "$WORK/in")" = abcdef ] && ok || bad "dd leaves the output of an input that is not there"
for c in "od -N 0" "hexdump -n 0" "xxd -l 0" "head -c 0" "tail -c 0" "cmp -n 0 $WORK/in" tac strings; do
    "$NB" $c "$WORK/nope" > /dev/null 2> "$WORK/err"
    [ $? != 0 ] && [ -s "$WORK/err" ] && ok || bad "$c of a file that is not there"
done
# `bs=` goes before the two others wherever it stands; `append` alone empties.
[ "$("$NB" dd if="$WORK/in" bs=1 ibs=2 obs=3 skip=1 status=none)" = bcdef ] && ok || bad "dd bs=1 ibs=2 skip=1"
printf new | "$NB" dd of="$WORK/in" oflag=append status=none; [ "$(cat "$WORK/in")" = new ] && ok || bad "dd oflag=append"
printf er | "$NB" dd of="$WORK/in" oflag=append conv=notrunc status=none; [ "$(cat "$WORK/in")" = newer ] && ok || bad "dd oflag=append conv=notrunc"
if [ "$(id -u)" = 0 ] && command -v setpriv > /dev/null; then
    # (One may write to a file that one may not read.)
    D="$(mktemp -d /tmp/nurlbox-dd.XXXXXX)"; chmod 755 "$D"; cp "$NB" "$D/nurlbox"; printf 0123456789 > "$D/image"; chmod 0222 "$D/image"
    printf XY | setpriv --reuid=65534 --regid=65534 --clear-groups "$D/nurlbox" dd of="$D/image" bs=1 seek=3 conv=notrunc status=none
    [ "$(cat "$D/image")" = 012XY56789 ] && ok || bad "dd into a file that cannot be read: $(cat "$D/image")"
    rm -rf "$D"
else SKIP=$((SKIP+1)); fi
# A FIFO is opened once: its writer does not come again.
mkfifo "$WORK/fifo"; (cat "$FX/four.txt" > "$WORK/fifo" &)
[ "$(timeout 10 "$NB" tac "$WORK/fifo")" = "$(tac "$FX/four.txt")" ] && ok || bad "tac of a FIFO"
[ "$(printf 'AA\vAB\fAA' | "$NB" base64 -d | od -An -tx1)" = " 00 00 01 00" ] && ok || bad "base64 -d of a text with a vertical tab"
(printf 0123456789 > "$WORK/fifo" &); [ "$(timeout 10 "$NB" tail -c 4 "$WORK/fifo")" = 6789 ] && ok || bad "tail -c of a FIFO"
# What has fewer bytes than it says.
if [ -r /sys/devices/system/cpu/online ]; then
    [ "$("$NB" tail -c 3 /sys/devices/system/cpu/online)" = "$(cat /sys/devices/system/cpu/online | tail -c 3)" ] && ok || bad "tail -c of a file of /sys"
else SKIP=$((SKIP+1)); fi
# A pipe has no places to write to: it is written on.
[ "$(printf abc | "$NB" dd of=/dev/stdout conv=notrunc status=none | cat)" = abc ] && ok || bad "dd of=/dev/stdout conv=notrunc into a pipe"
printf 123456 > "$WORK/in"; printf abc | "$NB" dd of=/dev/stdout conv=notrunc status=none 1<> "$WORK/in"
[ "$(cat "$WORK/in")" = abc456 ] && ok || bad "dd of=/dev/stdout conv=notrunc into a file"
# `tar -C` changes its own directory, not that of the shell it runs in.
mkdir -p "$WORK/here/sub"; printf outer > "$WORK/here/marker"; printf inner > "$WORK/here/sub/marker"
[ "$(cd "$WORK/here" && "$NB" sh -c 'tar -cf ../here.tar -C sub marker; cat marker; tar -cf ../here.tar -C sub nope 2>/dev/null; cat marker')" = outerouter ] && ok || bad "tar -C moves the shell"
# A copy that failed is nothing to make links to.
D="$(mktemp -d /tmp/nurlbox-cp.XXXXXX)"; chmod 755 "$D"; cp "$NB" "$D/nurlbox"; mkdir "$D/out"
printf secret > "$D/s1"; ln "$D/s1" "$D/s2"; printf other > "$D/out/s1"; chmod 0 "$D/s1"
as=; [ "$(id -u)" = 0 ] && { as="setpriv --reuid=65534 --regid=65534 --clear-groups"; chown -R 65534:65534 "$D/out"; }
if [ -z "$as" ] || command -v setpriv > /dev/null; then
    $as "$D/nurlbox" cp -a "$D/s1" "$D/s2" "$D/out" 2> /dev/null && bad "cp of files that cannot be read" || ok
    [ ! -e "$D/out/s2" ] && [ "$(cat "$D/out/s1")" = other ] && ok || bad "cp -a makes a link to a file that it did not copy"
    # …and what is there stays, one of several names of a file too; what can be read
    # takes the place of that one name.
    ln "$D/out/s1" "$D/out/alias"; printf fine > "$D/s3"; chmod 644 "$D/s3"
    $as "$D/nurlbox" cp -a "$D/s1" "$D/out" 2> /dev/null; [ "$(cat "$D/out/s1" 2> /dev/null)" = other ] && ok || bad "cp -a of a file that cannot be read takes away the one that is there"
    $as "$D/nurlbox" cp -a "$D/s3" "$D/out/s1"; [ "$(cat "$D/out/s1") $(cat "$D/out/alias")" = "fine other" ] && [ "$(ls -A "$D/out" | wc -l)" = 2 ] && ok || bad "cp -a writes through a hard link: $(cat "$D/out/alias")"
    # tar: a member gets what the umask leaves, its own mode with -p.
    mkdir "$D/m" "$D/m/d"; echo f > "$D/m/f"; chmod 666 "$D/m/f"; echo s > "$D/m/s"; chmod 4777 "$D/m/s"; chmod 1777 "$D/m/d"
    [ -z "$as" ] || chown -R 65534:65534 "$D/m"; chmod 4777 "$D/m/s"; "$NB" tar -cf "$D/m.tar" -C "$D" m; chmod 644 "$D/m.tar"
    (umask 077; $as "$D/nurlbox" tar -xf "$D/m.tar" -C "$D/out"); [ "$(stat -c %a "$D/out/m/f" "$D/out/m/s" "$D/out/m/d" | tr '\n' ' ')" = "600 700 700 " ] && ok || bad "tar -x and the umask: $(stat -c %a "$D/out/m/f" "$D/out/m/s" "$D/out/m/d" | tr '\n' ' ')"
    rm -rf "$D/out/m"; (umask 077; $as "$D/nurlbox" tar -xpf "$D/m.tar" -C "$D/out"); [ "$(stat -c %a "$D/out/m/f" "$D/out/m/s" "$D/out/m/d" | tr '\n' ' ')" = "666 4777 1777 " ] && ok || bad "tar -xp: $(stat -c %a "$D/out/m/f" "$D/out/m/s" "$D/out/m/d" | tr '\n' ' ')"
else SKIP=$((SKIP+6)); fi
rm -rf "$D"
# One link more to a file is not the file.
(cd "$WORK" && printf data > plain && ln -s plain one && ln -s ./plain two && "$NB" cp -af one two) && [ "$(readlink "$WORK/two")" = plain ] && [ "$(cat "$WORK/plain")" = data ] && ok || bad "cp -af of a link over another one to the same file"
# A member whose size is no number that a file can have.
if command -v python3 > /dev/null; then
    python3 -c '
import sys
h = bytearray(512)
h[0:4] = b"huge"; h[100:108] = b"0000644\0"; h[108:116] = h[116:124] = b"0000000\0"; h[136:148] = b"00000000000\0"
h[124:136] = b"\x80" + (2**63 - 511).to_bytes(11, "big"); h[156] = 48; h[257:265] = b"ustar\x0000"
h[148:156] = b" " * 8; h[148:156] = b"%06o\0 " % sum(h)
sys.stdout.buffer.write(h + bytes(1024))' > "$WORK/huge.tar"
    "$NB" tar -tf "$WORK/huge.tar" > /dev/null 2>&1 && bad "tar -t of a member of 2^63 bytes" || ok
    "$NB" tar -xf "$WORK/huge.tar" -C "$WORK/here" > /dev/null 2>&1 && bad "tar -x of a member of 2^63 bytes" || ok
else SKIP=$((SKIP+2)); fi

echo "[what goes wrong on the way]"
T="$WORK/way"; mkdir "$T"
# sed -i: all of a file larger than its buffer, a NUL, a file that is not there or
# that may not be read, one that has other names, its mode.
yes line | head -n 20000 > "$T/f"; chmod 640 "$T/f"
[ -z "$("$NB" sed -i 's/line/LINE/' "$T/f")" ] && [ "$(sort -u "$T/f") $(wc -c < "$T/f") $(stat -c %a "$T/f")" = "LINE 100000 640" ] && ok || bad "sed -i of 100 KB"
printf 'line one\0line two\nline three\n' > "$T/z"; "$NB" sed -i 's/line/LINE/' "$T/z"
[ "$(tr '\0' '@' < "$T/z")" = "$(printf 'LINE one@line two\nLINE three')" ] && ok || bad "sed -i of a file with a NUL"
"$NB" sed -i s/a/b/ "$T/none" 2> /dev/null && bad "sed -i of nothing" || { [ ! -e "$T/none" ] && ok || bad "sed -i makes a file"; }
# …and one whose end cannot be read keeps it. (A read of /proc/self/mem at 0 is an error.)
if [ -r /proc/self/mem ]; then "$NB" sed p /proc/self/mem > /dev/null 2>&1 && bad "sed of what cannot be read" || ok; else SKIP=$((SKIP+1)); fi
"$NB" sed -i 's/one/two/;q' "$T/z"; [ "$(tr '\0' '@' < "$T/z")" = "LINE two@line two" ] && ok || bad "sed -i with q"
[ -z "$(ls -A "$T" | grep '^\.')" ] && ok || bad "sed -i leaves its own files behind"
# A write that fails is the command's failure, inside of the shell too.
for c in "gzip -c $T/f" "cat $T/f" "echo x"; do
    [ "$("$NB" sh -c "$c > /dev/full; echo \$?; echo on" 2> /dev/null | tr '\n' ' ')" = "1 on " ] && ok || bad "sh: $c on a full disk"
done
# -n: a link to a directory is a link. -i asks, and no answer is no.
mkdir "$T/d1" "$T/d2"; ln -s d1 "$T/cur"; (cd "$T" && "$NB" ln -sfn d2 cur)
[ "$(readlink "$T/cur")" = d2 ] && [ -z "$(ls "$T/d1")" ] && ok || bad "ln -sfn of a link to a directory"
echo a > "$T/a"; echo b > "$T/b"
for c in "cp -i a b" "mv -i a b" "rm -i b"; do
    (cd "$T" && "$NB" $c < /dev/null > /dev/null 2>&1); [ "$(cat "$T/a" "$T/b" | tr '\n' ' ')" = "a b " ] && ok || bad "$c without an answer"
done
(cd "$T" && echo y | "$NB" cp -i a b 2> /dev/null); [ "$(cat "$T/b")" = a ] && ok || bad "cp -i with y"
# …a link in the place of a file is asked about, too, and of -f, -i and -n the last holds.
ln -s a "$T/la"; echo b > "$T/b"; (cd "$T" && "$NB" cp -ai la b < /dev/null > /dev/null 2>&1); [ ! -L "$T/b" ] && [ "$(cat "$T/b")" = b ] && ok || bad "cp -ai of a link without an answer"
for c in "rm -if b" "rm -fi b" "mv -if a b" "mv -fi a b" "mv -nf a b" "mv -fn a b" "mv -in a b" "cp -in a b" "cp -ni a b"; do
    echo a > "$T/a"; echo b > "$T/b"; (cd "$T" && "$NB" $c < /dev/null > /dev/null 2>&1); r="$(cat "$T/a" "$T/b" 2> /dev/null | tr '\n' ' ')"
    case "$c" in "rm -if b"|"mv -if a b"|"mv -nf a b") w="a ";; *) w="a b ";; esac
    [ "$r" = "$w" ] && ok || bad "$c: $r"
done
echo a > "$T/a"
# The archive that is there is not emptied for one that cannot be made.
cp "$T/f" "$T/x.tar"; "$NB" tar -cf "$T/x.tar" 2> /dev/null && bad "tar -c of nothing" || { cmp -s "$T/f" "$T/x.tar" && ok || bad "tar -c of nothing empties the archive"; }
"$NB" tar -cxf "$T/y.tar" "$T/a" 2> /dev/null && bad "tar -cx" || ok
"$NB" tar -xf "$T/x.tar" -C "$T/nodir" 2> /dev/null; [ ! -e "$T/nodir" ] && ok || bad "tar -C makes the directory"
# A directory that has made room for a link that cannot be, and one made anew under its
# name (and with its number, on many file systems): that has not the first one's mode.
if command -v python3 > /dev/null; then
    python3 - "$T/anew.tar" <<'PY'
import sys, tarfile
t = tarfile.open(sys.argv[1], "w")
for name, kind, link, mode in (("a", "0", "", 0o600), ("e", "5", "", 0o744), ("d/b", "0", "", 0o600), ("e", "1", "d", 0o755), ("e/f/g", "1", "a", 0o755)):
    m = tarfile.TarInfo(name)
    m.type, m.linkname, m.mode, m.mtime = kind.encode(), link, mode, 1000000001
    t.addfile(m)
t.close()
PY
    mkdir "$T/anew"; (umask 022; "$NB" tar -xf "$T/anew.tar" -C "$T/anew" 2> /dev/null); [ $? = 1 ] && [ "$(stat -c %a "$T/anew/e")" = 755 ] && [ "$(stat -c %Y "$T/anew/e")" != 1000000001 ] && [ "$(stat -c %h "$T/anew/a")" = 2 ] && ok || bad "tar -x of a directory made anew: $(stat -c '%a %Y' "$T/anew/e")"
else SKIP=$((SKIP+1)); fi
# No more rights than the source has, nor than the umask leaves, at the end and on
# the way.
mkdir -m 700 "$T/priv"; mkdir -m 555 "$T/r5"; touch "$T/open"; chmod 777 "$T/open"
"$NB" cp -r "$T/priv" "$T/p1"; "$NB" cp -r "$T/r5" "$T/p2"; (umask 027; "$NB" cp "$T/open" "$T/p3"; "$NB" cp -r "$T/d1" "$T/p4")
[ "$(stat -c %a "$T/p1" "$T/p2" "$T/p3" "$T/p4" | tr '\n' ' ')" = "700 $(umask 022; printf 555) 750 750 " ] && ok || bad "modes of copies: $(stat -c %a "$T/p1" "$T/p2" "$T/p3" "$T/p4" | tr '\n' ' ')"
head -c 3000 "$FX/binary.bin" > "$T/key"; chmod 600 "$T/key"; mkfifo "$T/slow"; chmod 600 "$T/slow"
(umask 022; timeout 5 "$NB" cp "$T/slow" "$T/half" & p=$!; { cat "$T/key"; sleep 0.5; } > "$T/slow" & sleep 0.3; stat -c %a "$T/half" > "$T/said"; wait $p)
[ "$(cat "$T/said")" = 600 ] && cmp -s "$T/key" "$T/half" && ok || bad "a private file is open while it is copied: $(cat "$T/said")"
# A directory's own way in is no name in the target.
mkdir -p "$T/s/x" "$T/into"; echo 1 > "$T/s/t"; "$NB" cp -r "$T/s/x/.." "$T/into"; [ -e "$T/into/t" ] && [ ! -e "$T/t" ] && ok || bad "cp -r d/.. leaves the target"
ln -s d2 "$T/dl"; touch "$T/d2/1"; "$NB" mv "$T/dl/" "$T/gone" 2> /dev/null; [ -e "$T/d2/1" ] && [ ! -e "$T/gone" ] && ok || bad "mv link/ empties the directory"
# -n leaves what is there, of its own making too, and a directory gets what it has not.
mkdir -p "$T/n1" "$T/n2" "$T/n3" "$T/n4/n1/sub" "$T/n1/sub"; echo 1 > "$T/n1/f"; echo 2 > "$T/n2/f"; echo 3 > "$T/n4/n1/f"; echo s > "$T/n1/sub/s"
"$NB" cp -n "$T/n1/f" "$T/n2/f" "$T/n3" && [ "$(cat "$T/n3/f")" = 1 ] && "$NB" cp -n "$T/n2/f" "$T/n1/f" "$T/n3" && [ "$(cat "$T/n3/f")" = 1 ] && ok || bad "cp -n of two files of one name"
"$NB" cp -rn "$T/n1" "$T/n4" && [ "$(cat "$T/n4/n1/f" "$T/n4/n1/sub/s" | tr '\n' ' ')" = "3 s " ] && ok || bad "cp -rn into a directory that is there"
# One tree laid over another: a further name of a file whose copy that has replaced is
# a copy of its own, with the bytes of the file.
mkdir -p "$T/j1/d" "$T/j2/d" "$T/j3" "$T/j4"; echo one > "$T/j1/d/x"; echo two > "$T/j2/d/x"; ln "$T/j1/d/x" "$T/j1/c"; ln "$T/j1/d/x" "$T/j1/e"
"$NB" cp -a "$T/j1/d" "$T/j2/d" "$T/j1/c" "$T/j1/e" "$T/j3" && [ "$(cat "$T/j3/d/x" "$T/j3/c" "$T/j3/e" | tr '\n' ' ')" = "two one one " ] && [ "$T/j3/c" -ef "$T/j3/e" ] && ok || bad "cp -a of a file whose first copy is replaced: $(cat "$T/j3/d/x" "$T/j3/c" "$T/j3/e" | tr '\n' ' ')"
"$NB" cp -a "$T/j1/d/." "$T/j2/d/." "$T/j1/c" "$T/j4" && [ "$(cat "$T/j4/x" "$T/j4/c" | tr '\n' ' ')" = "two one " ] && ok || bad "…by another spelling: $(cat "$T/j4/x" "$T/j4/c" | tr '\n' ' ')"
# …and through a link that is there: what it leads to is written, and is not what the
# further names are made links to, nor is the link itself.
mkdir -p "$T/k1/d" "$T/k2/d" "$T/k3/d" "$T/k4/a" "$T/k5/a" "$T/k5/b/n"; echo one > "$T/k1/d/x"; ln "$T/k1/d/x" "$T/k1/c"; echo two > "$T/k2/d/y"; ln -s x "$T/k3/d/y"
"$NB" cp -a "$T/k1/d" "$T/k2/d" "$T/k1/c" "$T/k3" && [ "$(cat "$T/k3/d/x" "$T/k3/c" | tr '\n' ' ')" = "two one " ] && ok || bad "cp -a through a link to an earlier copy: $(cat "$T/k3/d/x" "$T/k3/c" | tr '\n' ' ')"
echo one > "$T/k5/a/x"; ln "$T/k5/a/x" "$T/k5/b/n/x"; echo out > "$T/outside"; ln -s ../../outside "$T/k4/a/x"
"$NB" cp -a "$T/k5/a" "$T/k5/b" "$T/k4" && [ ! -L "$T/k4/b/n/x" ] && [ "$(cat "$T/k4/b/n/x")" = one ] && ok || bad "cp -a makes a further name of a link: $(ls -l "$T/k4/b/n/x")"
# Two names of one symlink are two names of one again.
mkdir "$T/k6"; ln -s x "$T/k5/a/l"; ln -P "$T/k5/a/l" "$T/k5/m" 2> /dev/null || true
if [ -L "$T/k5/m" ] && [ "$(stat -c %h "$T/k5/m")" = 2 ]; then
    "$NB" cp -a "$T/k5/a/l" "$T/k5/m" "$T/k6" && [ "$(readlink "$T/k6/m")" = x ] && [ "$(stat -c %i "$T/k6/l")" = "$(stat -c %i "$T/k6/m")" ] && ok || bad "cp -a of a symlink with two names"
else SKIP=$((SKIP+1)); fi
# A FIFO in a tree is not waited for.
mkdir "$T/pipes"; mkfifo "$T/pipes/p"; echo k > "$T/pipes/k"
timeout 5 "$NB" cp -a "$T/pipes" "$T/pipes2" 2> /dev/null; [ $? = 1 ] && [ "$(cat "$T/pipes2/k")" = k ] && ok || bad "cp -a of a tree with a FIFO"
# -L goes into no directory that it is in already; two links to one are two copies.
mkdir -p "$T/ring/in" "$T/twice"; ln -s . "$T/ring/a"; ln -s .. "$T/ring/in/b"; echo r > "$T/ring/f"; ln -s ../d1 "$T/twice/1"; ln -s ../d1 "$T/twice/2"; echo d > "$T/d1/f"
timeout 5 "$NB" cp -rL "$T/ring" "$T/ring2" 2> /dev/null; [ $? = 1 ] && [ "$(find "$T/ring2" | wc -l)" = 3 ] && [ "$(cat "$T/ring2/f")" = r ] && ok || bad "cp -rL round in a circle"
# …nor into what it makes: a link to where the copy goes.
mkdir "$T/back"; echo b > "$T/back/f"; ln -s ../back2 "$T/back/z"
timeout 5 "$NB" cp -rL "$T/back" "$T/back2" 2> /dev/null; [ $? = 1 ] && [ "$(find "$T/back2" | wc -l)" = 2 ] && [ "$(cat "$T/back2/f")" = b ] && ok || bad "cp -rL into its own copy: $(find "$T/back2" | wc -l) names"
"$NB" cp -rL "$T/twice" "$T/twice2" && [ "$(cat "$T/twice2/1/f" "$T/twice2/2/f" | tr '\n' ' ')" = "d d " ] && ok || bad "cp -rL of two links to one directory"
# -f: the copy takes the place of what cannot be written to, and is read once.
if [ "$(id -u)" != 0 ]; then
    echo old > "$T/shut"; chmod 400 "$T/shut"; mkfifo "$T/once"; { echo new > "$T/once"; } & w=$!; timeout 5 "$NB" cp -f "$T/once" "$T/shut"; kill $w 2> /dev/null; wait $w 2> /dev/null
    [ "$(cat "$T/shut")" = new ] && ok || bad "cp -f of a FIFO: $(cat "$T/shut")"
    chmod 755 "$T/open"; echo old > "$T/shut2"; chmod 400 "$T/shut2"; "$NB" cp -f "$T/open" "$T/shut2"; [ "$(stat -c %a "$T/shut2")" = 755 ] && ok || bad "cp -f: the mode of the new file, $(stat -c %a "$T/shut2")"
else SKIP=$((SKIP+2)); fi
# What the others may do is what they might with the original, however the directory
# has it for new files (its default access control list).
if command -v python3 > /dev/null && python3 - "$T" <<'PY'
import os, struct, sys
def acl(*entries): return struct.pack("<I", 2) + b"".join(struct.pack("<HHI", t, p, i) for t, p, i in entries)
NONE = 0xffffffff
d = os.path.join(sys.argv[1], "acl"); os.mkdir(d)
try: os.setxattr(d, "system.posix_acl_default", acl((1, 7, NONE), (2, 4, 4242), (4, 4, NONE), (16, 5, NONE), (32, 0, NONE)))
except OSError: sys.exit(1)
for n in ("plain", "listed"):
    p = os.path.join(d, n); open(p, "w").write("line\n")
    os.removexattr(p, "system.posix_acl_access"); os.chmod(p, 0o640)
os.setxattr(os.path.join(d, "listed"), "system.posix_acl_access", acl((1, 6, NONE), (2, 4, 5151), (4, 0, NONE), (16, 4, NONE), (32, 0, NONE)))
PY
then
    who() { python3 -c '
import os, struct, sys
for p in sys.argv[1:]:
    try: a = os.getxattr(p, "system.posix_acl_access")[4:]
    except OSError: a = b""
    print(oct(os.stat(p).st_mode & 0o777)[2:], *[struct.unpack("<HHI", a[k:k+8])[2] for k in range(0, len(a), 8) if a[k] == 2], end=" ")' "$@"; }
    D="$T/acl"
    "$NB" sed -i s/line/LINE/ "$D/plain" "$D/listed"; [ "$(cat "$D/plain") $(who "$D/plain" "$D/listed")" = "LINE 640 640 5151 " ] && ok || bad "sed -i lets others in: $(who "$D/plain" "$D/listed")"
    "$NB" cp -p "$D/plain" "$D/p1"; "$NB" cp -p "$D/listed" "$D/l1"; [ "$(who "$D/p1" "$D/l1")" = "640 640 5151 " ] && ok || bad "cp -p lets others in: $(who "$D/p1" "$D/l1")"
    "$NB" gzip -k "$D/plain" "$D/listed"; [ "$(who "$D/plain.gz" "$D/listed.gz")" = "640 640 5151 " ] && ok || bad "gzip lets others in: $(who "$D/plain.gz" "$D/listed.gz")"
    if [ -d /dev/shm ] && [ -w /dev/shm ] && [ "$(stat -c %d /dev/shm)" != "$(stat -c %d "$T")" ]; then
        SHM="$(mktemp -d /dev/shm/nurlbox-acl.XXXXXX)"; echo p > "$SHM/p"; chmod 640 "$SHM/p"; echo there > "$D/there"
        "$NB" mv "$SHM/p" "$D/there"; [ "$(cat "$D/there") $(who "$D/there")" = "p 640 " ] && ok || bad "mv to another file system lets others in: $(who "$D/there")"
        rm -rf "$SHM"
    else SKIP=$((SKIP+1)); fi
else SKIP=$((SKIP+4)); fi
# To another file system: what is there is replaced, never written into.
if [ -d /dev/shm ] && [ -w /dev/shm ] && [ "$(stat -c %d /dev/shm)" != "$(stat -c %d "$T")" ]; then
    M="$(mktemp -d /dev/shm/nurlbox-mv.XXXXXX)"; echo target > "$M/target"; ln -s target "$M/link"; ln -s nowhere "$M/lost"; mkfifo "$M/fifo"
    for t in link lost fifo new; do
        echo src > "$T/src"; timeout 5 "$NB" mv "$T/src" "$M/$t"
        [ -f "$M/$t" ] && [ ! -L "$M/$t" ] && [ "$(cat "$M/$t")" = src ] && [ ! -e "$T/src" ] && ok || bad "mv onto a $t of another file system"
    done
    [ "$(cat "$M/target")" = target ] && [ -z "$(ls -A "$M" | grep '^\.')" ] && ok || bad "mv writes through a link"
    timeout 5 "$NB" mv "$T/pipes" "$M/pipes" 2> /dev/null; [ -e "$T/pipes/k" ] && [ -p "$T/pipes/p" ] && ok || bad "mv of what it cannot copy loses it"
    rm -rf "$M"
else SKIP=$((SKIP+6)); fi
if [ "$(id -u)" = 0 ]; then
    # Whose a file was it stays, and only so is it a setuid program still.
    cp "$T/a" "$T/su"; chown 65534:65534 "$T/su"; chmod 6755 "$T/su"
    "$NB" cp -p "$T/su" "$T/su1"; "$NB" cp "$T/su" "$T/su2"
    [ "$(stat -c '%a %u:%g' "$T/su1" "$T/su2" | tr '\n' ' ')" = "6755 65534:65534 755 0:0 " ] && ok || bad "cp -p of a setuid file: $(stat -c '%a %u:%g' "$T/su1" "$T/su2" | tr '\n' ' ')"
    # …through a link, too: the file it leads to gets the owner, and the link keeps its own.
    echo root > "$T/target"; ln -s target "$T/through"; "$NB" cp -p "$T/su" "$T/through"
    [ "$(stat -c '%a %u:%g' "$T/target" "$T/through" | tr '\n' ' ')" = "6755 65534:65534 777 0:0 " ] && [ -L "$T/through" ] && ok || bad "cp -p onto a link: $(stat -c '%a %u:%g' "$T/target" "$T/through" | tr '\n' ' ')"
    # -f does not take away what can be opened and not written to.
    mknod "$T/full" c 1 7 2> /dev/null && { "$NB" cp -f "$T/a" "$T/full" 2> /dev/null; [ -c "$T/full" ] && ok || bad "cp -f replaces a device"; } || SKIP=$((SKIP+1))
else SKIP=$((SKIP+3)); fi
# Numbers as C has them, and none that is not one.
for a in "-l 0x10" "-s 0x10" "-s 010"; do command -v xxd > /dev/null || { SKIP=$((SKIP+1)); continue; }; [ "$("$NB" xxd $a "$T/key")" = "$(xxd $a "$T/key")" ] && ok || bad "xxd $a"; done
dtg od -j 0x10 -N 0x24 binary.bin
dtg od -j 010 -N 4 binary.bin
dtg od -N 1b -tu8 binary.bin
dtg od -txS -N 40 binary.bin
dtg od -tdL -N 40 binary.bin
for c in "od -N x" "od -tx3" "od -tq" "od -tx1 -tc" "od -Aq" "xxd -l x" "cmp -n x $T/a" "head -c 99999999999999999999"; do
    "$NB" $c "$T/a" > /dev/null 2>&1 && bad "$c is taken" || ok
done
# (…nor one that is too large in bytes, and the output is as it was.)
for c in "bs=1 count=18446744073709551617" "ibs=4096 count=4503599627370496" "ibs=4096 skip=4503599627370496" "obs=4096 seek=4503599627370496"; do
    echo kept > "$T/kept"; "$NB" dd $c if="$T/a" of="$T/kept" 2> /dev/null && bad "dd $c is taken" || { [ "$(cat "$T/kept")" = kept ] && ok || bad "dd $c empties its output"; }
done
printf 'a\0b\n' > "$T/c1"; printf 'a\0c\n' > "$T/c2"; [ "$("$NB" comm -3 "$T/c1" "$T/c2" | wc -l)" = 2 ] && ok || bad "comm compares up to a NUL"
# Archives with what is not unpacked: the rest is.
if tar --version 2> /dev/null | grep -q GNU; then
    for k in 0 1 2 3 4 5 6 7 8 9; do printf 'xxxx' | dd of="$T/holes" bs=1 seek=$((k*200000)) conv=notrunc status=none; done; printf after > "$T/after"
    for f in gnu pax; do
        (cd "$T" && tar -cSf "$f.tar" --format=$f holes after); rm -rf "$T/o"; mkdir "$T/o"
        [ "$("$NB" tar -tf "$T/$f.tar" | tail -n 1)" = after ] && ok || bad "tar -t of a $f archive with a sparse file"
        "$NB" tar -xf "$T/$f.tar" -C "$T/o" 2> /dev/null; [ $? = 1 ] && [ "$(cat "$T/o/after")" = after ] && [ "$(ls "$T/o")" = after ] && ok || bad "tar -x of a $f archive with a sparse file"
    done
else SKIP=$((SKIP+4)); fi
(cd "$T/s" && "$NB" tar -cf ../up.tar ../a ../../way/b 2> /dev/null); [ "$("$NB" tar -tf "$T/up.tar" | tr '\n' ' ')" = "a way/b " ] && ok || bad "tar -c of ../a"
{ gzip -c "$T/a"; head -c 700 /dev/zero; } > "$T/zeros.gz"; [ "$("$NB" gunzip -c "$T/zeros.gz")" = a ] && ok || bad "gunzip with zeros behind"
{ gzip -c "$T/a"; printf '\0\0x'; } > "$T/zeros.gz"; "$NB" gunzip -c "$T/zeros.gz" > /dev/null 2>&1 && bad "gunzip with other bytes behind" || ok
