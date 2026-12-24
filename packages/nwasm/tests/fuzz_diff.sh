#!/usr/bin/env bash
# Differential fuzz for nwasm: random wasm modules (wasm-tools smith), every
# exported function invoked, with arguments fuzz_sigs.py draws, under nwasm's
# register-allocating JIT (tier 8, the default) / template JIT / template JIT
# without pins / interpreter and the reference wasmtime.
#
#   tests/fuzz_diff.sh <nwasm-binary> [N-modules] [first-seed]
#
# Result classes must agree everywhere (value vs trap; a crash or a timeout
# is neither and never passes); exact values are compared for all-integer
# signatures (float formatting and trap message text are engine-specific).
# Modules that reproduce a divergence are saved in the work dir as
# bad_<seed>_<fn>.wasm / ref_<seed>_<fn>.wasm.
# Needs: wasm-tools (smith/print), wasmtime, python3.
set -u
NW=${1:?usage: fuzz_diff.sh <nwasm-binary> [N] [seed0]}
N=${2:-200}
SEED0=${3:-1}
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${FUZZ_WORK:-$(mktemp -d)}
mkdir -p "$WORK"
fail=0
nmod=0
ninv=0
nval=0
for ((i=0;i<N;i++)); do
  seed=$((SEED0+i))
  python3 -c "import random,sys; random.seed($seed); sys.stdout.buffer.write(bytes(random.getrandbits(8) for _ in range(4096)))" > "$WORK/rnd.bin"
  wasm-tools smith --ensure-termination --fuel 1000 --bulk-memory-enabled true --saturating-float-to-int-enabled true --sign-extension-ops-enabled true \
    --min-funcs 3 --max-imports 0 --export-everything true --max-memories 1 --max-tables 1 --threads-enabled false \
    --gc-enabled false --simd-enabled true --canonicalize-nans true --relaxed-simd-enabled false --exceptions-enabled false --tail-call-enabled false \
    --memory64-enabled false --custom-page-sizes-enabled false --wide-arithmetic-enabled false --extended-const-enabled false \
    "$WORK/rnd.bin" -o "$WORK/m.wasm" 2>/dev/null || continue
  nmod=$((nmod+1))
  if ! python3 "$HERE/fuzz_sigs.py" "$WORK/m.wasm" "$seed" > "$WORK/calls"; then
    echo "REWRITE-FAILED seed=$seed"; cp "$WORK/m.wasm" "$WORK/bad_${seed}_rewrite.wasm"; fail=1; continue
  fi
  # shellcheck disable=SC2086  # $args: the call's arguments, one word each
  while IFS=$'\t' read -r flag f args; do
    [ -z "$f" ] && continue
    ref=$(timeout 10 wasmtime run -C cache=n --invoke "$f" "$WORK/m.wasm" $args 2>&1); rrc=$?
    a=$(timeout 10 "$NW" run --invoke "$f" "$WORK/m.wasm" $args 2>&1); arc=$?
    b=$(timeout 10 env NURL_NWASM_RJIT=0 NURL_NWASM_PIN=0 "$NW" run --invoke "$f" "$WORK/m.wasm" $args 2>&1); brc=$?
    d=$(timeout 10 env NURL_NWASM_RJIT=0 "$NW" run --invoke "$f" "$WORK/m.wasm" $args 2>&1); drc=$?
    c=$(timeout 10 env NURL_NWASM_JIT=0 "$NW" run --invoke "$f" "$WORK/m.wasm" $args 2>&1); crc=$?
    refv=$(grep -v '^warning:' <<<"$ref")
    # a value, a trap, or X: a crash, a timeout, an error of its own
    cls() {
      if [ "$1" = 0 ]; then echo "V:$2"
      elif grep -qE '^nwasm: (trap: |(data|element) segment does not fit)|^ *([0-9]+: )?wasm trap: ' <<<"$2" && ! grep -q panic <<<"$2"; then echo T
      else echo X; fi
    }
    ca=$(cls $arc "$a"); cb=$(cls $brc "$b"); cc=$(cls $crc "$c"); cd=$(cls $drc "$d")
    cr=$(cls $rrc "$refv")
    ninv=$((ninv+1)); [ "$arc" = 0 ] && nval=$((nval+1))
    if [ "$ca" != "$cb" ] || [ "$ca" != "$cc" ] || [ "$ca" != "$cd" ]; then
      echo "INTERNAL-DIVERGE seed=$seed f=$f $args rjit=[$arc:$a] tmpl=[$drc:$d] nopin=[$brc:$b] interp=[$crc:$c]"
      cp "$WORK/m.wasm" "$WORK/bad_${seed}_$f.wasm"; fail=1
    else
      ok=1
      an="$a"; [ "$an" = "(no result)" ] && an=""
      if [ "$arc" = 0 ] && [ "$rrc" = 0 ]; then
        if [ "$flag" = I ]; then [ "$an" = "$refv" ] || ok=0; fi
      else
        [ "$ca" = "$cr" ] && [ "$ca" != X ] || ok=0
      fi
      if [ "$ok" = 0 ]; then
        echo "REF-DIVERGE seed=$seed f=$f $args nwasm=[$arc:$a] ref=[$rrc:$refv]"
        cp "$WORK/m.wasm" "$WORK/ref_${seed}_$f.wasm"; fail=1
      fi
    fi
  done < "$WORK/calls"
done
echo "coverage: modules=$nmod invocations=$ninv value-returning=$nval (work dir: $WORK)"
[ $fail = 0 ] && [ $ninv -gt 0 ] && echo "FUZZ-CLEAN"
