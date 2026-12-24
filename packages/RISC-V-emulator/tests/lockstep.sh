#!/usr/bin/env bash
# Random programs on generated code and on the interpreter, in lockstep.
#
#   tests/lockstep.sh BINARIES FIRST_SEED PROGRAMS
#
# Each seed gives three programs: straight ones, ones with functions and
# loops, and ones that also rewrite their code or run into a fault. Where the
# host cannot run generated code the programs are only translated. One that
# fails is kept and named.
set -u
BIN=${1:?usage: lockstep.sh BINARIES SEED N} SEED=${2:?} N=${3:?}
WORK=${LOCKSTEP_WORK:-$(mktemp -d)}
mkdir -p "$WORK"
bad=0 ran=0 only=0 regions=0
for ((n = 0; n < N; n++)); do
    k=$((SEED + n))
    for shape in "" flow wild; do
        p="$WORK/p$k$shape"
        # shellcheck disable=SC2086
        "$BIN/fuzz_gen" "$k" 400 "$p" $shape || { echo "FAIL: no program for seed $k $shape"; exit 1; }
        # stretches of up to 60 instructions, and of up to 5000, where all is
        # translated at once, and the latter where it has to be jumped to a few
        # times first, so that code knows what has run; a few in ten thousand
        # programs never end, so not more than five million in all
        for how in "60 1" "5000 1" "5000 $((k % 5 + 2))"; do
            # shellcheck disable=SC2086
            timeout 120 "$BIN/lockstep" "$p" "$k" $how 5000000 > /dev/null 2> "$p.err"; rc=$?
            [ $rc = 2 ] && break
            ran=$((ran + 1))
            if [ $rc != 0 ]; then
                echo "FAIL: seed $k $shape, steps and heat $how: exit $rc; program $p"
                head -5 "$p.err"
                bad=$((bad + 1)); break
            fi
            regions=$((regions + $(sed -n 's/.*regions translated: //p' "$p.err")))
        done
        if [ $rc = 2 ]; then
            only=$((only + 1))
            timeout 300 "$BIN/emit_test" "$p" > "$p.err" 2>&1 || { echo "FAIL: seed $k $shape does not translate: $(head -5 "$p.err")"; bad=$((bad + 1)); continue; }
        fi
        [ $rc = 0 ] || [ $rc = 2 ] || continue
        rm -f "$p" "$p.err"
    done
done
echo "lockstep: $ran runs of $((3 * N)) programs from seed $SEED, $regions regions translated, $only programs only translated, $bad failures"
[ $bad = 0 ]
