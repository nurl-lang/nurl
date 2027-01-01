#!/usr/bin/env bash
# selftest.sh: formal phase D's pure-NURL validator (`nurl-cert tv`, AGORA-1017)
# must catch what a wrong drop insertion does, and emit Lean `Drops.lean`
# verified by `D.checkCFGs` (`decide +kernel`) on every positive control.
set -u
D="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$D/../../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
NURL_CERT="${NURL_CERT:-$ROOT/build/nurl-cert}"
cd "$ROOT" || exit 1
TMP="$(mktemp -d)"
# NURL_TV_KEEP=1 keeps the edited LLVM and the refutations for a look
if [ -n "${NURL_TV_KEEP:-}" ]; then echo "kept: $TMP"; else trap 'rm -rf "$TMP"' EXIT; fi
"$NURLC" "$D/owner_assigned_on_one_branch.nu" > "$TMP/a.ll" || exit 1
tv() { "$NURL_CERT" tv "$1" | tail -1; }
fail=0
# Optional Lean kernel check for positive controls when `lean` + `formal/.lake` are built
LEAN_BIN="${LEAN:-$(command -v lean 2>/dev/null || ([ -x "$HOME/.elan/bin/lean" ] && echo "$HOME/.elan/bin/lean") || true)}"
if [ -n "$LEAN_BIN" ] && [ -d "$ROOT/formal/.lake/build/lib/lean" ]; then
  export LEAN_PATH="$ROOT/formal/.lake/build/lib/lean"
  [ -z "${ELAN_TOOLCHAIN:-}" ] && [ -f "$ROOT/formal/lean-toolchain" ] && export ELAN_TOOLCHAIN="$(cat "$ROOT/formal/lean-toolchain")"
else
  LEAN_BIN=""
fi
# CI sets NURL_TV_REQUIRE_LEAN=1: the kernel check of every positive control
# is then part of the run, and its absence a failure, not a skip.
if [ "${NURL_TV_REQUIRE_LEAN:-0}" = 1 ] && [ -z "$LEAN_BIN" ]; then
  echo "FAIL: NURL_TV_REQUIRE_LEAN=1, but no lean or no built formal/.lake/build/lib/lean"; exit 1
fi
# The kernel's part is by far the longest and its files share nothing: each is
# kept in KERNEL_DIR with the name of what it proves, and they are checked
# side by side at the end.
KERNEL_DIR="$TMP/kernel"; mkdir -p "$KERNEL_DIR"
# AGORA-1056: a refusal is the kernel's too. Every `tv` run below goes
# through a wrapper that also writes, for each refused function, the graph
# read and a failing run of it (`--refute-lean`); at the end the kernel
# checks every one (`D.refutesPre` / `D.refutesRet`, so no invariants make
# `D.checkCFG` accept that graph). A refusal with no failing run is a
# failure. A D0b/D0d refusal (the LLVM moves what the core IR never moves,
# on paths that may be memory-safe) gets a run that hands that slot's live
# block on where its protection forbids it (`D.refutesKeep`).
REF_DIR="$TMP/refute"; mkdir -p "$REF_DIR"
# (the binary itself, for a run that must print no summary)
NURL_CERT_BIN="$NURL_CERT"
cat > "$TMP/nurl-cert-ref" <<WRAP
#!/usr/bin/env bash
if [ "\$1" = tv ]; then
  f="$REF_DIR/r\$\$.\$RANDOM.lean"
  out="\$("$NURL_CERT" "\$@" --refute-lean "\$f")"; rc=\$?
  # every refusal of this run must come with a theorem: its count, recorded
  n=\$(printf '%s\n' "\$out" | tail -1 | sed -n 's/^validated [0-9]*, unsupported [0-9]*, mismatch \([0-9][0-9]*\).*/\1/p')
  # no summary (the refutation not written, a crash): a sentinel the gate checks
  [ -n "\$n" ] || { printf '%s\n' "\$*" > "\$f.broken"; n=0; }
  if [ "\$n" -gt 0 ]; then echo "\$n" > "\$f.expect"; else rm -f "\$f"; fi
  # (last: a reader that has seen enough closes the pipe, which ends this)
  printf '%s\n' "\$out"
  exit \$rc
fi
exec "$NURL_CERT" "\$@"
WRAP
chmod +x "$TMP/nurl-cert-ref"
NURL_CERT="$TMP/nurl-cert-ref"
# f's registers, read from its LLVM (an edit names them; their numbers move
# with nurlc's code generation): v's and w's slots and flags, in the order
# they are allocated, and the condition of the branch
regs_a() {
  awk '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
    m && /= alloca %Vec__i64$/ { s[++n] = $1; want = 1; next }
    m && want && /= alloca i1$/ { f[n] = $1; want = 0 }
    m && /^  br i1 %r[0-9]+, label %then_/ && !c { c = $3; sub(/,$/, "", c) }
    END { print s[1], f[1], s[2], f[2], c }' "$1"
}
read -r VS VF WS WF AC <<< "$(regs_a "$TMP/a.ll")"
[ -n "$AC" ] || { echo "FAIL: f's slots and branch are not found in the LLVM"; fail=1; }
# vok <fn> <.ll> [args]: a positive control: no mismatch in the module,
# <fn> itself validated (not merely left unsupported), and Lean `Drops.lean`
# passes `decide +kernel` when Lean is available (kept here, checked at the end).
vok() {
  local fn="$1" out; shift
  out="$("$NURL_CERT" tv "$@" --emit-lean "$TMP/vok_drops.lean" -v)"
  # (something validated: a `--fn` that names no function validates nothing)
  case "$(echo "$out" | tail -1)" in "validated "[1-9]*) ;; *) return 1 ;; esac
  case "$(echo "$out" | tail -1)" in *"mismatch 0"*) ;; *) return 1 ;; esac
  ! echo "$out" | grep -q "$fn[: ]" || return 1
  if [ -n "$LEAN_BIN" ]; then
    local kept; kept="$(mktemp "$KERNEL_DIR/control.XXXXXX")" || return 1
    cp "$TMP/vok_drops.lean" "$kept.lean" || return 1
    printf '%s of %s\n' "$fn" "$(basename "$1")" > "$kept.what"
  fi
}
vok __nurl_fn.f "$TMP/a.ll" || { echo "FAIL: the unedited program does not validate"; fail=1; }
fn='/define i64 @__nurl_fn.f\(/'
# the flags and drops of f, by their order in the function
mut() {  # mut <name> <awk program over f's lines>
  awk -v VS="$VS" -v VF="$VF" -v WS="$WS" -v WF="$WF" "$fn{m=1} m && /^}/{m=0} {if (m) { $2 } else print}" "$TMP/a.ll" > "$TMP/$1.ll"
  case "$(tv "$TMP/$1.ll")" in *"mismatch 1") echo "ok: $1 caught" ;; *) echo "FAIL: $1 not caught"; fail=1 ;; esac
}
mut no_flag_clear_on_move 'if ($0 ~ /store i1 0, i1\*/ && !c++) next; print'
mut old_value_not_released 'if ($0 ~ /call void @__dropif_/ && !c++) next; print'
mut last_release_missing 'if ($0 ~ /call void @__dropif_/) { n++; if (n==2) next }; print'
mut released_twice 'print; if ($0 ~ /call void @__dropif_/) { n++; if (n==3) { sub(/^/, ""); print "  store i1 1, i1* " VF; print } }'
# `= w v` with w's flag set outright, not handed v's, and v's kept: one
# value in two slots, each released (w's value is v's, not a new one)
mut moved_value_owned_by_both_slots 'if ($0 ~ ("store i1 %r[0-9]+, i1\\* " WF "$")) { print "  store i1 true, i1* " WF; next } if ($0 == "  store i1 0, i1* " VF) next; print'
# every release of f deleted: f must not validate (its owning slots are
# found from their types, not from the drops being checked)
awk "$fn{m=1} m && /^}/{m=0} {if (m && \$0 ~ /call void @__dropif_/) next; print}" "$TMP/a.ll" > "$TMP/none.ll"
if "$NURL_CERT" tv "$TMP/none.ll" -v | grep "__nurl_fn.f[: ]" >/dev/null; then
  echo "ok: all_releases_deleted not validated"
else
  echo "FAIL: all_releases_deleted validated"; fail=1
fi
# D0b: the core IR never moves f's `w`; a codegen that hands it on (its
# flag cleared while it owns) passes D0's conservation, not D0b
"$NURLC" --emit-core "$D/owner_assigned_on_one_branch.nu" > "$TMP/a.core" || exit 1
"$NURLC" --g "$D/owner_assigned_on_one_branch.nu" > "$TMP/a.g.ll" || exit 1
"$NURL_CERT" tvir "$TMP/a.core" "$TMP/a.g.ll" > "$TMP/protect"
wslot=$(awk '$1 == "__nurl_fn.f" && NF == 3 && $2 !~ /^call:/ {print $2; exit}' "$TMP/protect")
[ -n "$wslot" ] || { echo "FAIL: D0b found no never-moved binding in f"; fail=1; }
# its flag: the first one set after a store into the slot; the edit clears
# it right there. Nothing is handed on after it: on the path where `= w v`
# overwrites w, its first value leaks (D2's `new; off`), which D0 itself
# refuses now, and D0b too
awk -v W="$wslot" '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { print }
  m && index($0, "* " W) && $1 == "store" && $2 !~ /^i1$/ { s = 1; next }
  m && s && /store i1 true, i1\* %r/ { f = $NF; print "  store i1 0, i1* " f; s = 0 }' "$TMP/a.ll" > "$TMP/handed.ll"
case "$(tv "$TMP/handed.ll")" in
  *"mismatch 1") echo "ok: never_moved_binding_cleared_with_nothing_handed_on caught (D0, a leak)" ;;
  *) echo "FAIL: never_moved_binding_cleared_with_nothing_handed_on not caught by D0"; fail=1 ;; esac
case "$("$NURL_CERT" tv "$TMP/handed.ll" --protect "$TMP/protect" | tail -1)" in
  *"mismatch 1") echo "ok: never_moved_binding_cleared_with_nothing_handed_on caught (D0b)" ;;
  *) echo "FAIL: never_moved_binding_cleared_with_nothing_handed_on not caught by D0b"; fail=1 ;; esac
# the same flag cleared where w's value is loaded for `keep w`: a hand-on to
# D0, which has no summary to say keep borrows; D0b refuses it (w is never
# moved), and D0c (keep's summary: a borrow, so w's value leaks). Since
# AGORA-1290 the call-time load sits beside a dead early load of the same
# slot, whose read no drop could discharge once the flag is cleared: the
# edit drops the dead loads and clears the flag after the load that feeds
# the call.
wflag=$(awk -v W="$wslot" '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  m && index($0, "* " W) && $1 == "store" && $2 !~ /^i1$/ { s = 1; next }
  m && s && /store i1 true, i1\* %r/ { print $NF; exit }' "$TMP/a.ll")
python3 - "$TMP/a.ll" "$TMP/handed2.ll" "$wslot" "$wflag" <<'PY'
import sys, re
src, dst, W, F = sys.argv[1:5]
L = open(src).read().split("\n")
s = next(i for i, l in enumerate(L) if l.startswith("define i64 @__nurl_fn.f("))
e = next(k for k in range(s, len(L)) if L[k] == "}")
body = L[s:e + 1]
def used_later(reg, i):
    pat = re.compile(r"(?<![A-Za-z0-9_])" + re.escape(reg) + r"(?![A-Za-z0-9_])")
    return any(pat.search(l) for l in body[i + 1:])
loads = []
for i, l in enumerate(body):
    m = re.search(r"(%r\d+) = load %Vec__i64, %Vec__i64\* " + re.escape(W) + r"$", l)
    if m:
        loads.append((i, m.group(1)))
dead = {i for i, reg in loads if not used_later(reg, i)}
live = [i for i, _ in loads if i not in dead]
out = []
for i, l in enumerate(body):
    if i in dead:
        continue
    out.append(l)
    if live and i == live[-1]:
        out.append("  store i1 0, i1* " + F)
L[s:e + 1] = out
open(dst, "w").write("\n".join(L))
PY
cmp -s "$TMP/a.ll" "$TMP/handed2.ll" && { echo "FAIL: the hand-on edit did not apply"; fail=1; }
case "$(tv "$TMP/handed2.ll")" in *"mismatch 0") ;; *) echo "FAIL: D0 refuses a plain hand-on"; fail=1 ;; esac
case "$("$NURL_CERT" tv "$TMP/handed2.ll" --protect "$TMP/protect" | tail -1)" in
  *"mismatch 1") echo "ok: never_moved_binding_handed_on caught (D0b)" ;;
  *) echo "FAIL: never_moved_binding_handed_on not caught"; fail=1 ;; esac
# D0c: what conservation alone cannot see, checked with the core IR's
# summaries (`--sums`): the edited LLVM still releases each value once
"$NURLC" --emit-core "$D/owner_assigned_on_one_branch.nu" > "$TMP/o.core" || exit 1
cv() { "$NURL_CERT" tv "$1" --sums "$2" | tail -1; }
cmut() {  # cmut <name> <edited .ll> <core>
  case "$(cv "$2" "$3")" in *"mismatch 1") echo "ok: $1 caught (D0c)" ;; *) echo "FAIL: $1 not caught"; fail=1 ;; esac
}
vok __nurl_fn.f "$TMP/a.ll" --sums "$TMP/o.core" || { echo "FAIL: the unedited program does not validate with --sums"; fail=1; }
# (the hand-on above: keep borrows, so w's value is handed nowhere)
cmut never_moved_binding_cleared_before_a_borrow "$TMP/handed2.ll" "$TMP/o.core"
# w's release moved from its scope's end to before w is read
python3 - "$TMP/a.ll" "$TMP/early.ll" <<'PY'
import sys
L = open(sys.argv[1]).read().split("\n")
s = L.index(next(l for l in L if l.startswith("define i64 @__nurl_fn.f(")))
e = next(k for k in range(s, len(L)) if L[k] == "}")
end = next(k for k in range(s, e) if L[k] == "end_3:")
d = next(k for k in range(end, e) if "@__dropif_" in L[k])
pair = [L[d - 1], L[d]]
del L[d - 1:d + 1]
L[end + 1:end + 1] = pair
open(sys.argv[2], "w").write("\n".join(L))
PY
cmut release_moved_to_an_earlier_point "$TMP/early.ll" "$TMP/o.core"
# keep borrows its parameter (no `sink`); the edit gives it a flag and releases it
awk '/define i64 @__nurl_fn.keep\(/{m=1} m && /^}/{m=0}
  { if (m && /= alloca %Vec__i64$/ && !xa++) { print; print "  %xf = alloca i1"; next }
    if (m && /store %Vec__i64 %.v,/) { print; print "  store i1 true, i1* %xf"; next }
    if (m && /^  ret /) { print "  %xl = load i1, i1* %xf"; print "  call void @__dropif_Vec__i64(i1 %xl, ptr %r0)" }
    print }' "$TMP/a.ll" > "$TMP/lent.ll"
case "$(tv "$TMP/lent.ll")" in *"mismatch 0") ;; *) echo "FAIL: D0 alone was expected to miss a borrowed parameter's release"; fail=1 ;; esac
cmut borrowed_parameter_released "$TMP/lent.ll" "$TMP/o.core"
# the same parameter released unconditionally (`__dropif(true, …)`)
awk '/define i64 @__nurl_fn.keep\(/{m=1} m && /^}/{m=0}
  { if (m && /^  ret /) print "  call void @__dropif_Vec__i64(i1 true, ptr %r0)"; print }' "$TMP/a.ll" > "$TMP/lent1.ll"
cmut borrowed_parameter_released_unconditionally "$TMP/lent1.ll" "$TMP/o.core"
# f moves v into eat's `sink` on one branch; the edit keeps v's flag set
# there, so the frame releases what eat took
K="$D/binding_moved_into_a_sink_on_one_branch.nu"
"$NURLC" "$K" > "$TMP/k.ll" || exit 1
"$NURLC" --emit-core "$K" > "$TMP/k.core" || exit 1
vok __nurl_fn.f "$TMP/k.ll" --sums "$TMP/k.core" || { echo "FAIL: the sink program does not validate"; fail=1; }
awk '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { if (m && /^then_1:/) t = 1; if (t && m && /store i1 0, i1\*/ && !c++) next; print }' "$TMP/k.ll" > "$TMP/given.ll"
case "$(tv "$TMP/given.ll")" in *"mismatch 0") ;; *) echo "FAIL: D0 alone was expected to miss the sink's double ownership"; fail=1 ;; esac
cmut a_move_released_instead "$TMP/given.ll" "$TMP/k.core"
# v's flag cleared where the frame releases it on the path that does not
# call eat: nothing takes v (D2's `new; off; drop`), a leak conservation
# alone accepted
awk '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { if (m && /^end_3:/) e = 1
    if (e && m && /= load i1, i1\* %r[0-9]+$/ && !c++) print "  store i1 0, i1* " $NF
    print }' "$TMP/k.ll" > "$TMP/off.ll"
cmp -s "$TMP/k.ll" "$TMP/off.ll" && { echo "FAIL: the flag-clear edit did not apply"; fail=1; }
case "$(tv "$TMP/off.ll")" in
  *"mismatch 1") echo "ok: flag_cleared_with_nothing_handed_on caught (D0)" ;;
  *) echo "FAIL: flag_cleared_with_nothing_handed_on not caught"; fail=1 ;; esac
cmut flag_cleared_with_nothing_handed_on "$TMP/off.ll" "$TMP/k.core"
# the value handed to eat through a `__nurl_cloneifk` whose key is false:
# the result is v itself, and the frame still releases it
awk '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { if (m && /^then_1:/) t = 1; if (t && m && /store i1 0, i1\*/ && !c++) next
    if (t && m && /call i64 @__nurl_fn.eat\(/) {
      r = $0; sub(/.*eat\(%Vec__i64 /, "", r); sub(/\).*/, "", r)
      print "  %kc = call %Vec__i64 @__nurl_cloneifk_Vec__i64(ptr @.__nurl_sink.0, i1 true, %Vec__i64 " r ")"
      sub(/%Vec__i64 %r[0-9]+\)/, "%Vec__i64 %kc)") }
    print }' "$TMP/k.ll" > "$TMP/kclone.ll"
grep -q "@.__nurl_sink.0 = private constant i1 false" "$TMP/kclone.ll" && grep -q "eat(%Vec__i64 %kc)" "$TMP/kclone.ll" \
  || { echo "FAIL: the cloneifk edit did not apply"; fail=1; }
cmut a_move_through_a_cloneifk_of_the_value_itself_released_instead "$TMP/kclone.ll" "$TMP/k.core"
# eat takes a constant beside its `sink` (`eat(%Vec__i64 %.v, i64 0)`): the
# same mistake, at a call whose every argument must be read
C="$D/binding_moved_into_a_sink_beside_a_constant_argument.nu"
"$NURLC" "$C" > "$TMP/c.ll" || exit 1
"$NURLC" --emit-core "$C" > "$TMP/c.core" || exit 1
grep -q "call i64 @__nurl_fn.eat(%Vec__i64 %r[0-9]*, i64 0)" "$TMP/c.ll" || { echo "FAIL: eat's constant argument is not in the LLVM"; fail=1; }
vok __nurl_fn.f "$TMP/c.ll" --sums "$TMP/c.core" || { echo "FAIL: the constant-argument sink program does not validate"; fail=1; }
awk '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { if (m && /^then_1:/) t = 1; if (t && m && /store i1 0, i1\*/ && !c++) next; print }' "$TMP/c.ll" > "$TMP/cgiven.ll"
cmut a_move_beside_a_constant_argument_released_instead "$TMP/cgiven.ll" "$TMP/c.core"
# f hands eat a clone of a Vec's element (`__nurl_cloneif(i1 true, …)`), and
# keep borrows its parameter: the edits hand the clone to eat twice, and
# keep's parameter, as it came (`%.v`), to eat
E="$D/element_clone_handed_to_a_sink_beside_a_borrowing_function.nu"
"$NURLC" "$E" > "$TMP/e.ll" || exit 1
"$NURLC" --emit-core "$E" > "$TMP/e.core" || exit 1
grep -q "call %Vec__i64 @__nurl_cloneif_Vec__i64(i1 true," "$TMP/e.ll" || { echo "FAIL: f's known clone is not in the LLVM"; fail=1; }
vok __nurl_fn.f "$TMP/e.ll" --sums "$TMP/e.core" || { echo "FAIL: the clone program does not validate"; fail=1; }
vok __nurl_fn.keep "$TMP/e.ll" --sums "$TMP/e.core" || { echo "FAIL: the clone program's keep does not validate"; fail=1; }
awk '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { print; if (m && /= call i64 @__nurl_fn.eat\(%Vec__i64 %r[0-9]+\)/) { l = $0; sub(/%r[0-9]+ = /, "%e2 = ", l); print l } }' "$TMP/e.ll" > "$TMP/clone2.ll"
grep -q "%e2 = call i64 @__nurl_fn.eat" "$TMP/clone2.ll" || { echo "FAIL: the second handover edit did not apply"; fail=1; }
cmut a_known_clone_handed_to_a_sink_twice "$TMP/clone2.ll" "$TMP/e.core"
awk '/define i64 @__nurl_fn.keep\(/{m=1} m && /^}/{m=0}
  { if (m && /^  ret /) print "  %kz = call i64 @__nurl_fn.eat(%Vec__i64 %.v)"; print }' "$TMP/e.ll" > "$TMP/lentp.ll"
cmut a_borrowed_parameter_register_handed_to_a_sink "$TMP/lentp.ll" "$TMP/e.core"
# 0b. A loop over a Vec it borrows (AGORA-1165): `total` is written as
# `total.ctl`, which takes the Vec's control block and rebuilds the handle
# at entry (`%.v.vz`, `%.v.vh`, `%.v = insertvalue`), and `total`, inlined
# everywhere, which hands it the block (`%vcN.e/.z/.s`). The validator reads that back to the handle form
# (llvm_ir.nu, __ll_vctl_line): read whole, each function validates, and
# as its handle form does (hform writes the module that way, by the same
# rule); with selected corruptions of those lines (below), the function
# holding them is unsupported, never read as the handle. Where its loop is entered, `total.ctl` states
# its block dereferenceable (`llvm.assume`, a `dereferenceable` bundle per
# block): that line, exactly, is dropped as well.
hform() {
  awk -v Z='bitcast ([3 x i64]* @.nurl.peek.zero to i8*)' '
  function rep(s, f, r,   o, k) {
    o = ""
    while ((k = index(s, f)) > 0) { o = o substr(s, 1, k - 1) r; s = substr(s, k + length(f)) }
    return o s
  }
  function emit(   i, l, b, ty, k, r, as) {
    as = ""
    for (i = 1; i <= n; i++) {
      l = buf[i]
      if (l ~ /^  %[.A-Za-z0-9_]+ = insertvalue %[^ ]+ undef, i8\* %[.A-Za-z0-9_]+\.vh, 0$/) {
        b = l; sub(/^  /, "", b); sub(/ = .*/, "", b)
        ty = l; sub(/^.* = insertvalue /, "", ty); sub(/ undef, .*/, "", ty)
        if (buf[i - 2] == "  " b ".vz = icmp eq i8* " b ".ctl, " Z \
            && buf[i - 1] == "  " b ".vh = select i1 " b ".vz, i8* null, i8* " b ".ctl") {
          drop[i] = drop[i - 1] = drop[i - 2] = 1
          hdr = rep(hdr, "i8* nonnull dereferenceable(24) align 8 " b ".ctl", ty " " b)
          as = as (as == "" ? "" : ", ") "\"dereferenceable\"(i8* " b ".ctl, i64 24)"
        }
      }
      if (l ~ /^  %vc[0-9]+\.e = extractvalue / && l ~ /, 0$/) {
        r = l; sub(/^  /, "", r); sub(/\.e = .*/, "", r)
        if (buf[i + 1] == "  " r ".z = icmp eq i8* " r ".e, null" \
            && buf[i + 2] == "  " r ".s = select i1 " r ".z, i8* " Z ", i8* " r ".e") {
          k = l; sub(/^  %vc[0-9]+\.e = extractvalue /, "", k); sub(/, 0$/, "", k)
          hv["i8* " r ".s"] = k; drop[i] = drop[i + 1] = drop[i + 2] = 1
        }
      }
    }
    print hdr
    for (i = 1; i <= n; i++) {
      if (drop[i]) continue
      if (as != "" && buf[i] == "  call void @llvm.assume(i1 true) [ " as " ]") continue
      l = buf[i]
      if (index(l, "%vc")) for (k in hv) l = rep(l, k, hv[k])
      print l
    }
    n = 0; delete buf; delete drop; delete hv
  }
  /^define / { hdr = $0; inf = 1; next }
  inf { buf[++n] = $0; if ($0 == "}") { emit(); inf = 0 }; next }
  { print }'
}
V="$D/vec_borrowed_in_a_loop_through_its_block.nu"
"$NURLC" "$V" > "$TMP/vb.ll" || exit 1
"$NURLC" --emit-core "$V" > "$TMP/vb.core" || exit 1
grep -q '^define linkonce_odr i64 @__nurl_fn.total(%Vec__i64 %.v) alwaysinline {$' "$TMP/vb.ll" \
  && grep -q '^define i64 @__nurl_fn.total.ctl(i8\* nonnull dereferenceable(24) align 8 %.v.ctl) {$' "$TMP/vb.ll" \
  && grep -q '^define i64 @__nurl_fn.eat(%Vec__i64 %.v) {$' "$TMP/vb.ll" \
  || { echo "FAIL: total's body does not take its Vec as its block, or eat's (which takes it over) does"; fail=1; }
grep -q '^  call void @llvm.assume(i1 true) \[ "dereferenceable"(i8\* %.v.ctl, i64 24) \]$' "$TMP/vb.ll" \
  || { echo "FAIL: total.ctl does not state its block where its loop is entered"; fail=1; }
for fnv in total total.ctl eat; do
  vok "__nurl_fn.$fnv" "$TMP/vb.ll" --sums "$TMP/vb.core" || { echo "FAIL: $fnv does not validate as nurlc writes it"; fail=1; }
done
hform < "$TMP/vb.ll" > "$TMP/vb.h.ll"
grep -q '^define i64 @__nurl_fn.total.ctl(%Vec__i64 %.v) {$' "$TMP/vb.h.ll" || { echo "FAIL: hform did not write total.ctl as the handle"; fail=1; }
"$NURL_CERT" tv "$TMP/vb.ll" --sums "$TMP/vb.core" -v > "$TMP/vb.tv" 2>&1
"$NURL_CERT" tv "$TMP/vb.h.ll" --sums "$TMP/vb.core" -v > "$TMP/vb.h.tv" 2>&1
if cmp -s "$TMP/vb.tv" "$TMP/vb.h.tv"; then echo "ok: the module reads function by function as its handle form does"
else echo "FAIL: the module and its handle form read differently:"; diff "$TMP/vb.tv" "$TMP/vb.h.tv" | head -5; fail=1; fi
unsup() {  # unsup <name> <function> <awk edit of that function's lines>
  awk -v F="@__nurl_fn.$2(" 'index($0, "define ") == 1 && index($0, F) {m=1} m && /^}/{m=0} { '"$3"'; print }' "$TMP/vb.ll" > "$TMP/vb.$1.ll"
  if cmp -s "$TMP/vb.ll" "$TMP/vb.$1.ll"; then echo "FAIL: $1: the edit did not apply"; fail=1
  elif "$NURL_CERT" tv "$TMP/vb.$1.ll" --sums "$TMP/vb.core" -v | grep -q "^unsupported: __nurl_fn.$2: "; then echo "ok: $1 unsupported"
  else echo "FAIL: $1 not unsupported"; fail=1; fi
}
unsup a_block_handed_on_without_the_null_map total 'if (m && /call i64 @__nurl_fn.total.ctl\(i8\* %vc0\.s\)/) sub(/%vc0\.s\)/, "%vc0.e)")'
unsup a_null_block_mapped_to_null total 'if (m && /^  %vc0\.s = select /) sub(/i8\* bitcast \(\[3 x i64\]\* @\.nurl\.peek\.zero to i8\*\)/, "i8* null")'
unsup a_null_test_of_another_block total 'if (m && /^  %vc0\.z = icmp eq /) sub(/%vc0\.e, null$/, "%vc0.e, %vc0.e")'
unsup the_null_map_left_out total 'if (m && /^  %vc0\.z = icmp eq /) next'
unsup a_body_that_keeps_the_zero_block total.ctl 'if (m && $0 == "  %.v.vh = select i1 %.v.vz, i8* null, i8* %.v.ctl") $0 = "  %.v.vh = select i1 %.v.vz, i8* %.v.ctl, i8* %.v.ctl"'
unsup the_block_named_past_the_rebuild total.ctl 'if (m && /^  ret /) print "  %kq = getelementptr i8, i8* %.v.ctl, i64 8"'
unsup a_block_parameter_never_rebuilt total.ctl 'if (m && /^  %\.v = insertvalue /) next'
unsup the_block_named_before_its_rebuild total.ctl 'if (m && /^  %\.v\.vz = icmp eq /) print "  %kp = getelementptr i8, i8* %.v.ctl, i64 8"'
unsup a_block_stated_of_another_size total.ctl 'if (m && /^  call void @llvm.assume\(i1 true\) \[ "dereferenceable"/) sub(/i64 24\)/, "i64 32)")'
unsup a_block_stated_twice total.ctl 'if (m && /^  call void @llvm.assume\(i1 true\) \[ "dereferenceable"/) sub(/ \]$/, ", \"dereferenceable\"(i8* %.v.ctl, i64 24) ]")'
# a crossing under a name nurlc does not write (`%vcx`, not `%vcN`) is read
# as it stands, so a release of its block is seen (taken for a crossing,
# its lines were dropped and the release named a register nothing
# defined: the function validated)
# a block handed to its body that the reader did not trace to the wrapper's
# handle: the walk would take it for an untracked pointer
unsup a_block_handed_to_its_body_untraced total 'if (m) gsub(/%vc0\./, "%raw.")'
unsup a_block_released_under_a_crossing_nurlc_does_not_name total 'if (m) gsub(/%vc0\./, "%vcx."); if (m && /^  ret /) print "  call void @nurl_free(i8* %vcx.e)"'
# `@"F.ctl"` is LLVM's quoted spelling of `@F.ctl`, and `@F.ctl (` its
# call with a blank before the arguments: nurlc writes neither, and each
# check by name (a summary, a helper, the body's call rule) would take it
# for another callee, so either leaves the function unread
unsup the_body_called_under_its_quoted_name total 'if (m) sub(/@__nurl_fn\.total\.ctl\(/, "@\"__nurl_fn.total.ctl\"(")'
unsup a_block_handed_to_its_body_untraced_under_its_quoted_name total 'if (m) { sub(/@__nurl_fn\.total\.ctl\(/, "@\"__nurl_fn.total.ctl\"("); gsub(/%vc0\./, "%raw.") }'
unsup the_body_called_with_a_blank_before_its_arguments total 'if (m) sub(/@__nurl_fn\.total\.ctl\(/, "@__nurl_fn.total.ctl (")'
# a struct of 64 leaves beside the Vec: nurlc passes it through memory
# (`ptr byval(%Big) align 8 %.m.bv`), and the wrapper hands its body that
# parameter as its own header writes it (a check of `ptr %.m.bv` alone left
# heavy unread); the same memory handed on without its `byval` leaves it
# unread
H="$D/vec_block_beside_a_large_struct.nu"
"$NURLC" "$H" > "$TMP/hv.ll" || exit 1
"$NURLC" --emit-core "$H" > "$TMP/hv.core" || exit 1
grep -q '^  %ret\.vc = call i64 @__nurl_fn\.heavy\.ctl(i8\* %vc0\.s, ptr byval(%Big) align 8 %\.m\.bv)$' "$TMP/hv.ll" \
  || { echo "FAIL: heavy does not hand its body the struct's memory as its header has it"; fail=1; }
for fnv in heavy heavy.ctl; do
  vok "__nurl_fn.$fnv" "$TMP/hv.ll" --sums "$TMP/hv.core" || { echo "FAIL: $fnv does not validate as nurlc writes it"; fail=1; }
done
awk -v F="@__nurl_fn.heavy(" 'index($0, "define ") == 1 && index($0, F) {m=1} m && /^}/{m=0} { if (m && /call i64 @__nurl_fn\.heavy\.ctl\(/) sub(/ptr byval\(%Big\) align 8 %\.m\.bv\)/, "ptr %.m.bv)"); print }' "$TMP/hv.ll" > "$TMP/hv.nobv.ll"
if cmp -s "$TMP/hv.ll" "$TMP/hv.nobv.ll"; then echo "FAIL: a_struct_handed_on_without_its_byval: the edit did not apply"; fail=1
elif "$NURL_CERT" tv "$TMP/hv.nobv.ll" --sums "$TMP/hv.core" -v | grep -q '^unsupported: __nurl_fn.heavy: '; then echo "ok: a_struct_handed_on_without_its_byval unsupported"
else echo "FAIL: a_struct_handed_on_without_its_byval not unsupported"; fail=1; fi
# the struct parameter named `vc0`: its memory is `%.vc0.bv`, a parameter,
# not a crossing's register (`%vcN.e`, `.z`, `.s`), and validates
sed 's/Big m /Big vc0 /; s/\. m a3/. vc0 a3/' "$H" > "$TMP/hv0.nu"
"$NURLC" "$TMP/hv0.nu" > "$TMP/hv0.ll" || exit 1
"$NURLC" --emit-core "$TMP/hv0.nu" > "$TMP/hv0.core" || exit 1
grep -q '^  %ret\.vc = call i64 @__nurl_fn\.heavy\.ctl(i8\* %vc0\.s, ptr byval(%Big) align 8 %\.vc0\.bv)$' "$TMP/hv0.ll" \
  || { echo "FAIL: heavy does not hand its body the struct named vc0 as its header has it"; fail=1; }
for fnv in heavy heavy.ctl; do
  vok "__nurl_fn.$fnv" "$TMP/hv0.ll" --sums "$TMP/hv0.core" || { echo "FAIL: $fnv with its struct named vc0 does not validate"; fail=1; }
done
# a String the function takes over beside the Vec: the wrapper hands its
# body both, and the body consumes the String. A second call of the body
# consumes it twice: under the bare name a mismatch; under the quoted name,
# the quoted name with its `.` escaped (`\2E`) or a blank before the
# arguments the wrapper is unread (under a quoted name it was taken for an
# unsummarized callee, which borrows, and the wrapper validated). A
# release helper called under its quoted name or with a blank leaves its
# function unread too (it was read as no release at all)
SK="$D/vec_block_beside_a_sink.nu"
"$NURLC" "$SK" > "$TMP/sk.ll" || exit 1
"$NURLC" --emit-core "$SK" > "$TMP/sk.core" || exit 1
grep -q '^  %ret\.vc = call i64 @__nurl_fn\.tally\.ctl(i8\* %vc0\.s, %String %\.s)$' "$TMP/sk.ll" \
  || { echo "FAIL: tally does not hand its body the block and the String"; fail=1; }
for fnv in tally tally.ctl keep; do
  vok "__nurl_fn.$fnv" "$TMP/sk.ll" --sums "$TMP/sk.core" || { echo "FAIL: $fnv does not validate as nurlc writes it"; fail=1; }
done
for sp in bare quoted escaped blank; do
  awk -v SP="$sp" 'index($0, "define ") == 1 && index($0, "@__nurl_fn.tally(") {m=1} m && /^}/{m=0}
    { if (m && /%ret\.vc = call i64 @__nurl_fn\.tally\.ctl\(/) {
        if (SP == "quoted") sub(/@__nurl_fn\.tally\.ctl\(/, "@\"__nurl_fn.tally.ctl\"(")
        if (SP == "escaped") sub(/@__nurl_fn\.tally\.ctl\(/, "@\"__nurl_fn.tally\\2Ectl\"(")
        if (SP == "blank") sub(/@__nurl_fn\.tally\.ctl\(/, "@__nurl_fn.tally.ctl (")
        d = $0; sub(/%ret\.vc =/, "%ret.vd =", d); print d
      } print }' "$TMP/sk.ll" > "$TMP/sk.$sp.ll"
  want='^mismatch: __nurl_fn.tally '; [ "$sp" = bare ] || want='^unsupported: __nurl_fn.tally: '
  if [ "$(grep -c 'ret\.v[cd] = call' "$TMP/sk.$sp.ll")" != 2 ] || { [ "$sp" != bare ] && ! grep -q 'call i64 @\("__nurl_fn\.tally\|__nurl_fn\.tally\.ctl (\)' "$TMP/sk.$sp.ll"; }; then echo "FAIL: a_sink_handed_to_its_body_twice_$sp: the edit did not apply"; fail=1
  elif "$NURL_CERT" tv "$TMP/sk.$sp.ll" --sums "$TMP/sk.core" -v | grep -q "$want"; then echo "ok: a_sink_handed_to_its_body_twice_$sp refused"
  else echo "FAIL: a_sink_handed_to_its_body_twice_$sp not refused"; fail=1; fi
done
for sp in quoted blank; do
  awk -v SP="$sp" 'index($0, "define ") == 1 && index($0, "@__nurl_fn.keep(") {m=1} m && /^}/{m=0}
    { if (m && /call void @__dropif_String\(i1 true, /) {
        if (SP == "quoted") sub(/@__dropif_String\(/, "@\"__dropif_String\"(")
        if (SP == "blank") sub(/@__dropif_String\(/, "@__dropif_String (")
      } print }' "$TMP/sk.ll" > "$TMP/sk.rel.$sp.ll"
  if cmp -s "$TMP/sk.ll" "$TMP/sk.rel.$sp.ll"; then echo "FAIL: a_release_helper_called_$sp: the edit did not apply"; fail=1
  elif "$NURL_CERT" tv "$TMP/sk.rel.$sp.ll" --sums "$TMP/sk.core" -v | grep -q '^unsupported: __nurl_fn.keep: '; then echo "ok: a_release_helper_called_$sp unsupported"
  else echo "FAIL: a_release_helper_called_$sp not unsupported"; fail=1; fi
done
# D1, the panic journal: flat's registrations, edited
J="$D/bindings_journaled_across_a_call_that_may_panic.nu"
"$NURLC" "$J" > "$TMP/j.ll" || exit 1
"$NURLC" --emit-core "$J" > "$TMP/j.core" || exit 1
# (with the summaries, as certify runs it: a fresh call result put into a
# literal is a temporary the walk tracks, AGORA-1067)
jv() { "$NURL_CERT" tv "$1" --sums "$TMP/j.core" --journal --core "$TMP/j.core" --nurlc "$NURLC" -v | grep "__nurl_fn.flat[: ]"; }
if jv "$TMP/j.ll" | grep -q .; then echo "FAIL: flat does not validate with the journal"; fail=1; fi
jf='/define void @__nurl_fn.flat\(/'
jmut() {  # jmut <name> <awk program over flat's lines>
  awk "$jf{m=1} m && /^}/{m=0} {if (m) { $2 } else print}" "$TMP/j.ll" > "$TMP/$1.ll"
  case "$(jv "$TMP/$1.ll")" in *mismatch*) echo "ok: $1 caught" ;; *) echo "FAIL: $1 not caught"; fail=1 ;; esac
}
jmut registration_missing_before_a_panicking_call 'if ($0 ~ /nurl_journal_push_drop2/ && !c++) next; print'
jmut forget_missing_before_the_return 'if ($0 ~ /nurl_journal_forget_slot\(ptr %r2\)/) next; print'
jmut registered_twice 'print; if ($0 ~ /nurl_journal_push_drop2/ && !c++) print'
# b registered under the journal-only temporary's flag, not its own: the
# drain would release b by a flag that does not say whether b owns
jmut registered_with_another_flag 'if ($0 ~ /nurl_journal_push_drop2\(ptr %r2, ptr %r3,/) sub(/ptr %r3,/, "ptr %k11,"); print'
# the calls that may panic made indirect, through a pointer, and b's
# registration deleted: an indirect call may panic as a direct one does
jmut registration_missing_before_an_indirect_call 'if ($0 ~ /nurl_journal_push_drop2\(ptr %r2,/) next
  if ($0 ~ /call %Bomb @__nurl_fn\.(bomb|late)\(i64 1\)/) { n++; print "  %fp" n " = select i1 true, ptr @__nurl_fn.late, ptr @__nurl_fn.bomb"; sub(/@__nurl_fn\.(bomb|late)\(/, "%fp" n "(") }
  print'
# AGORA-1057, which functions a panic's journal is read in: the closure
# recover runs is bound to a name first (main, which is outside the extent,
# was taken as inside it), outside is reached from the extent only through
# run's indirect call, indrop only through Holder's destructor, which the
# helper __dropif_Holder runs (no call of the core IR shows it), and handed
# gives w to eat, a sink that may panic (eat's panic comes after it took w,
# and eat journals what it took). The previous extractor refused handed and
# main, and passed indrop with its registration deleted. A registration
# deleted in any function the extent reaches is caught.
X="$D/functions_a_recover_extent_runs.nu"
"$NURLC" "$X" > "$TMP/x.ll" || exit 1
"$NURLC" --emit-core "$X" > "$TMP/x.core" || exit 1
vok '\(__nurl_fn\.handed\|__nurl_fn\.outside\|__nurl_fn\.indrop\|_nurl_main\)' "$TMP/x.ll" --sums "$TMP/x.core" --journal --core "$TMP/x.core" --nurlc "$NURLC" \
  && echo "ok: the journal's reach validates" || { echo "FAIL: handed, outside, indrop or main does not validate with the journal"; fail=1; }
# (AGORA-1057 review) run's indirect call made `call fastcc`, and outside's
# registration deleted: the call's type is read past its calling convention
awk '/define .*@__nurl_fn\.run\(/{r=1} r && /^}/{r=0} /define .*@__nurl_fn\.outside\(/{m=1} m && /^}/{m=0}
  { if (r && /call void %r0\(/) sub(/call void %r0\(/, "call fastcc void %r0("); if (m && /nurl_journal_push_drop2/) next; print }' "$TMP/x.ll" > "$TMP/x_fastcc.ll"
grep -q "call fastcc void %r0(" "$TMP/x_fastcc.ll" || { echo "FAIL: the fastcc edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/x_fastcc.ll" --sums "$TMP/x.core" --journal --core "$TMP/x.core" --nurlc "$NURLC" -v)" in
  *"mismatch: __nurl_fn.outside "*) echo "ok: registration_missing_behind_a_fastcc_indirect_call caught" ;;
  *) echo "FAIL: registration_missing_behind_a_fastcc_indirect_call not caught"; fail=1 ;;
esac
# (AGORA-1057 review) a dispatch clone of outside (`outside.x86v3`, nurlc's
# CPU dispatch) with its registration deleted: a clone runs where its
# function does, so its body is checked under the journal too
awk '/define .*@__nurl_fn\.outside\(/{m=1; buf=""} m { buf = buf $0 "\n" } { print }
  m && /^}/ { m=0; c=buf; sub(/@__nurl_fn\.outside\(/, "@__nurl_fn.outside.x86v3(", c); n=split(c, L, "\n"); print ""
    for (i=1;i<n;i++) if (L[i] !~ /nurl_journal_push_drop2/) print L[i] }' "$TMP/x.ll" > "$TMP/x_clone.ll"
grep -q "define .*@__nurl_fn.outside.x86v3(" "$TMP/x_clone.ll" || { echo "FAIL: the clone edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/x_clone.ll" --sums "$TMP/x.core" --journal --core "$TMP/x.core" --nurlc "$NURLC" -v)" in
  *"mismatch: __nurl_fn.outside.x86v3 "*) echo "ok: registration_missing_in_a_dispatch_clone caught" ;;
  *) echo "FAIL: registration_missing_in_a_dispatch_clone not caught"; fail=1 ;;
esac
# (AGORA-1057 review) indrop reached only through a call spelled with a
# tab after `call`, its registration deleted: the scans read `call` as the
# call parser does. (a) hold hands __dropif_Holder to the runtime, which
# runs it; (b) __dropif_Holder calls the destructor through a pointer.
xjm() {  # xjm <name> <awk program over x.ll>: indrop's registration must be caught
  awk "/define .*@__nurl_fn\\.indrop\\(/{m=1} m && /^}/{m=0} { if (m && /nurl_journal_push_drop2/) next; $2 }" "$TMP/x.ll" > "$TMP/x_$1.ll"
  grep -qP "call\tvoid" "$TMP/x_$1.ll" || { echo "FAIL: the $1 edit did not apply"; fail=1; }
  case "$("$NURL_CERT" tv "$TMP/x_$1.ll" --sums "$TMP/x.core" --journal --core "$TMP/x.core" --nurlc "$NURLC" -v)" in
    *"mismatch: __nurl_fn.indrop "*) echo "ok: $1 caught" ;;
    *) echo "FAIL: $1 not caught"; fail=1 ;;
  esac
}
xjm registration_missing_behind_a_tab_spelled_runtime_callback \
  'if ($0 ~ /define .*@__nurl_fn\.hold\(/) h=1; if (h && $0 ~ /^}/) h=0; if (h && $0 ~ /call void @__dropif_Holder\(/) { print "  call\tvoid @nurl_vec_drop(i8* null, ptr @__dropif_Holder, i64 0)"; next } print'
xjm registration_missing_behind_a_tab_spelled_indirect_call_in_a_helper \
  'if ($0 ~ /define .*@__dropif_Holder\(/) h=1; if (h && $0 ~ /^}/) h=0; if (h && $0 ~ /call void @__nurl_fn.drop__Holder\(/) { print "  %fp = select i1 true, ptr @__nurl_fn.drop__Holder, ptr null"; print "  call\tvoid %fp(%Holder %v)"; next } print'
for xf in handed outside indrop; do
  awk "/define .*@__nurl_fn\\.$xf\\(/{m=1} m && /^}/{m=0} {if (m && /nurl_journal_push_drop2/) next; print}" "$TMP/x.ll" > "$TMP/x_$xf.ll"
  grep -q "nurl_journal_push_drop2" "$TMP/x.ll" && ! cmp -s "$TMP/x.ll" "$TMP/x_$xf.ll" || { echo "FAIL: the $xf edit did not apply"; fail=1; }
  case "$("$NURL_CERT" tv "$TMP/x_$xf.ll" --sums "$TMP/x.core" --journal --core "$TMP/x.core" --nurlc "$NURLC" -v)" in
    *"mismatch: __nurl_fn.$xf "*) echo "ok: registration_missing_in_$xf caught" ;;
    *) echo "FAIL: registration_missing_in_$xf not caught"; fail=1 ;;
  esac
done
# flat moves b into w (`: Bomb w b`), then hands w to eat's `sink`, with
# calls that may panic between: each edit delays a flag's clear past such a
# call, which plain conservation accepts (each value is released once)
M="$D/binding_moved_then_handed_to_a_sink_across_calls_that_may_panic.nu"
"$NURLC" "$M" > "$TMP/m.ll" || exit 1
"$NURLC" --emit-core "$M" > "$TMP/m.core" || exit 1
mv_() { "$NURL_CERT" tv "$1" --sums "$TMP/m.core" --journal --core "$TMP/m.core" --nurlc "$NURLC" "${@:2}"; }
vok __nurl_fn.flat "$TMP/m.ll" --sums "$TMP/m.core" --journal --core "$TMP/m.core" --nurlc "$NURLC" || { echo "FAIL: the moved-binding flat does not validate with the journal"; fail=1; }
mmut() {  # mmut <name> <flag slot> <call to delay its first clear past>
  awk -v F="$2" -v C="$3" '/define void @__nurl_fn.flat\(/{m=1} m && /^}/{m=0}
    { if (m && $0 == "  store i1 0, i1* " F && !c++) { held = $0; next }
      print; if (m && held != "" && index($0, C)) { print held; held = "" } }' "$TMP/m.ll" > "$TMP/$1.ll"
  cmp -s "$TMP/m.ll" "$TMP/$1.ll" && { echo "FAIL: the $1 edit did not apply"; fail=1; }
  case "$("$NURL_CERT" tv "$TMP/$1.ll" --sums "$TMP/m.core" | tail -1)" in
    *"mismatch 0") ;; *) echo "FAIL: D0c alone was expected to miss $1"; fail=1 ;; esac
  case "$(mv_ "$TMP/$1.ll" | tail -1)" in *"mismatch 1"*) echo "ok: $1 caught" ;; *) echo "FAIL: $1 not caught"; fail=1 ;; esac
}
# b's flag still set at late(n), after its value moved into w: one
# value registered twice, both enabled
flags=$(awk '/define void @__nurl_fn.flat\(/{m=1} m && /^}/{m=0} m' "$TMP/m.ll" | sed -n 's/.*push_drop2(ptr %r[0-9]*, ptr \(%r[0-9]*\),.*/\1/p')
bflag=$(echo "$flags" | sed -n 1p) wflag=$(echo "$flags" | sed -n 2p)
mmut one_value_journaled_twice_through_a_move "$bflag" "call %Bomb @__nurl_fn.late(i64 %.n)"
# w's flag still set at late(0), after eat took its value
mmut journaled_after_a_sink_took_it "$wflag" "call %Bomb @__nurl_fn.late(i64 0)"
# third round of github#2242's review: each edit below validated before
# nv <name> <fn> <.ll> [args]: <fn> must not validate (unsupported, or a
# mismatch): what the edit does is not followed, and nothing is claimed
nv() {
  local n="$1" fn="$2" out; shift 2
  out="$("$NURL_CERT" tv "$@" -v)"
  if echo "$out" | grep "$fn[: ]" >/dev/null; then echo "ok: $n not validated"; else echo "FAIL: $n validated"; fail=1; fi
}
# a diamond added at f's join: one side gives a new slot B, the other gives
# it A, clears A's flag with A handed nowhere, then gives it B. The two
# sides meet in states that differ only in A, which is owed: the leaking
# side must not be taken for the other
awk -v WF="$WF" -v AC="$AC" '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { if (m && $0 == "  " WF " = alloca i1") { print; print "  %ms = alloca %Vec__i64"; print "  %mf = alloca i1"; next }
    if (m && /^end_3:$/) {
      print; print "  br i1 " AC ", label %mt, label %me"; print "mt:"
      print "  %mb1 = call %Vec__i64 @__nurl_fn.vec_new__i64()"; print "  store %Vec__i64 %mb1, %Vec__i64* %ms"
      print "  store i1 true, i1* %mf"; print "  br label %mj"; print "me:"
      print "  %ma = call %Vec__i64 @__nurl_fn.vec_new__i64()"; print "  store %Vec__i64 %ma, %Vec__i64* %ms"
      print "  store i1 true, i1* %mf"; print "  store i1 0, i1* %mf"
      print "  %mb2 = call %Vec__i64 @__nurl_fn.vec_new__i64()"; print "  store %Vec__i64 %mb2, %Vec__i64* %ms"
      print "  store i1 true, i1* %mf"; print "  br label %mj"; print "mj:"; next }
    if (m && /^  ret i64 /) { print "  %mfl = load i1, i1* %mf"; print "  call void @__dropif_Vec__i64(i1 %mfl, ptr %ms)" }
    print }' "$TMP/a.ll" > "$TMP/join.ll"
grep -q "^mj:" "$TMP/join.ll" || { echo "FAIL: the join edit did not apply"; fail=1; }
case "$(tv "$TMP/join.ll")" in
  *"mismatch 1") echo "ok: a_leak_on_one_side_of_a_join_taken_for_the_other caught" ;;
  *) echo "FAIL: a_leak_on_one_side_of_a_join_taken_for_the_other not caught"; fail=1 ;; esac
# w's value moved in, and w's flag set to false, not to v's: v's flag is
# cleared first, then v is stored into w, which never owns it (nothing
# releases v). A store into a slot whose flag stays clear is no hand-on
awk -v VS="$VS" -v VF="$VF" -v WF="$WF" '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { if (m && /^then_1:/) t = 1
    if (t && m && $0 == "  store i1 0, i1* " VF) next
    if (t && m && $0 ~ ("store i1 %r[0-9]+, i1\\* " WF "$")) { print "  store i1 false, i1* " WF; next }
    print; if (t && m && $0 ~ ("= load %Vec__i64, %Vec__i64\\* " VS "$") && !c++) print "  store i1 0, i1* " VF }' "$TMP/a.ll" > "$TMP/dis.ll"
grep -q "store i1 false, i1\* $WF" "$TMP/dis.ll" || { echo "FAIL: the disabled-slot edit did not apply"; fail=1; }
cmut a_value_stored_into_a_slot_whose_flag_stays_clear "$TMP/dis.ll" "$TMP/o.core"
# `= w v` with the store of v into w deleted: w's flag is given v's, but w
# still holds its own (released) value. The flag copy says w owns v; it
# does not hold it
awk -v WS="$WS" '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { if (m && /^then_1:/) t = 1; if (t && m && $0 ~ ("store %Vec__i64 %r[0-9]+, %Vec__i64\\* " WS "$") && !c++) next; print }' "$TMP/a.ll" > "$TMP/fcopy.ll"
cmp -s "$TMP/a.ll" "$TMP/fcopy.ll" && { echo "FAIL: the flag-copy edit did not apply"; fail=1; }
nv a_flag_copied_into_a_slot_that_does_not_hold_the_value __nurl_fn.f "$TMP/fcopy.ll"
# v's flag cleared, and v put into an aggregate that is thrown away (in
# place of eat's call): an aggregate is a hand-on only where it goes on
awk '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { if (m && /^then_1:/) t = 1
    if (t && m && /= call i64 @__nurl_fn.eat\(%Vec__i64 %r[0-9]+\)/ && !c++) {
      r = $0; sub(/.*eat\(%Vec__i64 /, "", r); sub(/\).*/, "", r); res = $1
      print "  %ka = insertvalue { %Vec__i64 } undef, %Vec__i64 " r ", 0"; print "  " res " = add i64 0, 0"; next }
    print }' "$TMP/k.ll" > "$TMP/agg.ll"
grep -q "%ka = insertvalue" "$TMP/agg.ll" || { echo "FAIL: the aggregate edit did not apply"; fail=1; }
case "$(tv "$TMP/agg.ll")" in
  *"mismatch 1") echo "ok: a_cleared_value_moved_into_an_aggregate_thrown_away caught" ;;
  *) echo "FAIL: a_cleared_value_moved_into_an_aggregate_thrown_away not caught"; fail=1 ;; esac
# v stored, before its flag is cleared, to memory elsewhere through a
# `__nurl_cloneif` whose condition the path does not know, and not handed
# to eat: if that was a clone, v leaks; if not, it moved. Not followed
read -r KVS KVF _ _ KC <<< "$(regs_a "$TMP/k.ll")"
KV=$(awk '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0} m && /call i64 @__nurl_fn.eat\(%Vec__i64 %r[0-9]+\)/ { r = $0; sub(/.*eat\(%Vec__i64 /, "", r); sub(/\).*/, "", r); print r; exit }' "$TMP/k.ll")
awk -v KVF="$KVF" -v KC="$KC" -v KV="$KV" '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { if (m && /^then_1:/) t = 1
    if (t && m && $0 == "  store i1 0, i1* " KVF && !d++) {
      print "  %kc = call %Vec__i64 @__nurl_cloneif_Vec__i64(i1 " KC ", %Vec__i64 " KV ")"
      print "  %kp = getelementptr i8, ptr null, i64 0"; print "  store %Vec__i64 %kc, ptr %kp" }
    if (t && m && index($0, "= call i64 @__nurl_fn.eat(%Vec__i64 " KV ")") && !c++) { print "  " $1 " = add i64 0, 0"; next }
    print }' "$TMP/k.ll" > "$TMP/earlyclone.ll"
grep -q "store %Vec__i64 %kc, ptr %kp" "$TMP/earlyclone.ll" && ! grep -q "eat(%Vec__i64 $KV)" "$TMP/earlyclone.ll" \
  || { echo "FAIL: the early-clone edit did not apply"; fail=1; }
nv a_value_handed_on_early_as_a_possible_clone __nurl_fn.f "$TMP/earlyclone.ll"
# a second known clone of the element, made and thrown away
awk '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { print; if (m && /= call %Vec__i64 @__nurl_cloneif_Vec__i64\(i1 true, /) { l = $0; sub(/%r[0-9]+ = /, "%c2 = ", l); print l } }' "$TMP/e.ll" > "$TMP/clone0.ll"
grep -q "%c2 = call" "$TMP/clone0.ll" || { echo "FAIL: the thrown-away clone edit did not apply"; fail=1; }
cmut a_known_clone_thrown_away "$TMP/clone0.ll" "$TMP/e.core"
# keep's parameter stored into its slot (which only ever holds it, so has
# no flag), loaded back and handed to eat's `sink`
awk '/define i64 @__nurl_fn.keep\(/{m=1} m && /^}/{m=0}
  { if (m && /^  ret /) { print "  %kb = load %Vec__i64, %Vec__i64* %r0"; print "  %kz = call i64 @__nurl_fn.eat(%Vec__i64 %kb)" }
    print }' "$TMP/e.ll" > "$TMP/lents.ll"
cmut a_borrowed_parameter_loaded_from_its_slot_handed_to_a_sink "$TMP/lents.ll" "$TMP/e.core"
# ...and moved into an aggregate that is handed to eat's `sink`: the
# caller's value, carried inside the aggregate (not followed)
awk '/define i64 @__nurl_fn.keep\(/{m=1} m && /^}/{m=0}
  { if (m && /^  ret /) { print "  %kb = load %Vec__i64, %Vec__i64* %r0"; print "  %ka = insertvalue { %Vec__i64 } zeroinitializer, %Vec__i64 %kb, 0"; print "  %kz = call i64 @__nurl_fn.eat({ %Vec__i64 } %ka)" }
    print }' "$TMP/e.ll" > "$TMP/lentagg.ll"
grep -q "insertvalue { %Vec__i64 } zeroinitializer, %Vec__i64 %kb, 0" "$TMP/lentagg.ll" || { echo "FAIL: the borrowed-into-aggregate edit did not apply"; fail=1; }
nv a_borrowed_parameter_moved_into_an_aggregate_handed_to_a_sink __nurl_fn.keep "$TMP/lentagg.ll" --sums "$TMP/e.core"
# (--journal) b stored into the journal-only temporary in place of the
# `bomb 1` value, registered there, and taken out of the aggregate: b's
# flag is cleared with b handed nowhere. The journal-only slot is no owner
# the frame releases by, and its forget hands nothing on
awk '/define void @__nurl_fn.flat\(/{m=1} m && /^}/{m=0}
  { if (m && /= insertvalue %Two zeroinitializer, %Bomb %r6, 0$/) sub(/%Bomb %r6, 0$/, "%Bomb zeroinitializer, 0")
    if (m && (/^  store %Bomb %r8, ptr %j11$/ || /^  store i1 true, ptr %k11$/ || /push_drop2\(ptr %j11, /)) next
    if (m && $0 == "  store i1 0, i1* %r3") {
      print "  store %Bomb %r6, ptr %j11"; print "  store i1 true, ptr %k11"
      print "  call void @nurl_journal_push_drop2(ptr %j11, ptr %k11, ptr @__jdrop_Bomb)" }
    print }' "$TMP/j.ll" > "$TMP/jalias.ll"
grep -q "store %Bomb %r6, ptr %j11" "$TMP/jalias.ll" || { echo "FAIL: the journal-alias edit did not apply"; fail=1; }
case "$(jv "$TMP/jalias.ll")" in *mismatch*) echo "ok: a_value_cleared_beside_a_journal_only_alias caught" ;;
  *) echo "FAIL: a_value_cleared_beside_a_journal_only_alias not caught"; fail=1 ;; esac
# (--journal) w's flag cleared ahead of late(n), which may panic, and w
# handed to eat after it: on the panic edge no enabled registration holds
# w's value, and eat is never reached
awk -v F="$wflag" '/define void @__nurl_fn.flat\(/{m=1} m && /^}/{m=0}
  { if (m && $0 == "  store i1 0, i1* " F) next
    if (m && index($0, "call %Bomb @__nurl_fn.late(i64 %.n)")) print "  store i1 0, i1* " F
    print }' "$TMP/m.ll" > "$TMP/panicowed.ll"
cmp -s "$TMP/m.ll" "$TMP/panicowed.ll" && { echo "FAIL: the panic-edge edit did not apply"; fail=1; }
# (D.checkCFG already rejects clearing w's flag before w is loaded even without
# --journal, and --journal catches it on the panic edge too)
case "$(mv_ "$TMP/panicowed.ll" | tail -1)" in *"mismatch 1"*) echo "ok: a_cleared_value_across_a_call_that_may_panic caught" ;;
  *) echo "FAIL: a_cleared_value_across_a_call_that_may_panic not caught"; fail=1 ;; esac
# fourth round of github#2242's review: each edit below validated before.
# A function whose only release is by value (`__dropifv_T`), with no drop
# flag: keep releases the parameter it borrows. Such a function is checked,
# not skipped
awk '/define i64 @__nurl_fn.keep\(/{m=1} m && /^}/{m=0}
  { if (m && /^  ret /) print "  call void @__dropifv_Vec__i64(i1 true, %Vec__i64 %.v)"; print }' "$TMP/e.ll" > "$TMP/lentv.ll"
grep -q "__dropifv_Vec__i64(i1 true, %Vec__i64 %.v)" "$TMP/lentv.ll" || { echo "FAIL: the by-value release edit did not apply"; fail=1; }
cmut a_borrowed_parameter_released_by_value_with_no_drop_flag "$TMP/lentv.ll" "$TMP/e.core"
# (--journal) b registered in the journal-only temporary in place of the
# `bomb 1` value, and b's flag cleared before late(1): at that call the
# aggregate owes its hand-on, and the registration holds b, one value it
# carries, not the `bomb 1` value it carries too. Not claimed
awk '/define void @__nurl_fn.flat\(/{m=1} m && /^}/{m=0}
  { if (m && $0 == "  store %Bomb %r8, ptr %j11") { print "  store %Bomb %r6, ptr %j11"; next }
    if (m && $0 == "  store i1 0, i1* %r3") next
    if (m && index($0, "call %Bomb @__nurl_fn.late(i64 1)")) print "  store i1 0, i1* %r3"
    print }' "$TMP/j.ll" > "$TMP/jpart.ll"
grep -q "store %Bomb %r6, ptr %j11" "$TMP/jpart.ll" || { echo "FAIL: the partial-registration edit did not apply"; fail=1; }
nv an_aggregate_held_at_a_panic_by_a_registration_of_one_value_it_carries __nurl_fn.flat \
  "$TMP/jpart.ll" --journal --core "$TMP/j.core" --nurlc "$NURLC"
# e's clone handed to eat's `sink`, then released by value under a flag
# whose value is not known: if it is set, eat's value is released twice.
# Under a flag known false, the release is nothing
awk '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { print; if (m && /= call i64 @__nurl_fn.eat\(%Vec__i64 %r[0-9]+\)/) { r = $0; sub(/.*eat\(%Vec__i64 /, "", r); sub(/\).*/, "", r)
      print "  %kg = icmp sgt i64 %n, 5"; print "  call void @__dropifv_Vec__i64(i1 %kg, %Vec__i64 " r ")" } }' "$TMP/e.ll" > "$TMP/givenv.ll"
grep -q "__dropifv_Vec__i64(i1 %kg," "$TMP/givenv.ll" || { echo "FAIL: the guarded release edit did not apply"; fail=1; }
nv a_value_a_sink_took_released_by_value_under_an_unknown_flag __nurl_fn.f "$TMP/givenv.ll" --sums "$TMP/e.core"
sed 's/__dropifv_Vec__i64(i1 %kg,/__dropifv_Vec__i64(i1 false,/' "$TMP/givenv.ll" > "$TMP/givenv0.ll"
vok __nurl_fn.f "$TMP/givenv0.ll" --sums "$TMP/e.core" || { echo "FAIL: a release under a flag known false does not validate"; fail=1; }
# v's flag cleared on f's else side after a by-value release of what a
# `__nurl_cloneif` whose condition is not known returned: if that was a
# clone, v leaks. With the condition known false it is v, released
awk -v VS="$VS" -v VF="$VF" '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { print; if (m && /^else_2:$/) {
      print "  %kx = load %Vec__i64, %Vec__i64* " VS; print "  %kg = icmp sgt i64 %n, 5"
      print "  %kc = call %Vec__i64 @__nurl_cloneif_Vec__i64(i1 %kg, %Vec__i64 %kx)"
      print "  call void @__dropifv_Vec__i64(i1 true, %Vec__i64 %kc)"; print "  store i1 0, i1* " VF } }' "$TMP/a.ll" > "$TMP/relclone.ll"
grep -q "%kc = call %Vec__i64 @__nurl_cloneif_Vec__i64(i1 %kg," "$TMP/relclone.ll" || { echo "FAIL: the possible-clone release edit did not apply"; fail=1; }
nv a_possible_clone_released_by_value_for_the_value_itself __nurl_fn.f "$TMP/relclone.ll" --sums "$TMP/o.core"
sed 's/@__nurl_cloneif_Vec__i64(i1 %kg,/@__nurl_cloneif_Vec__i64(i1 false,/' "$TMP/relclone.ll" > "$TMP/relorig.ll"
vok __nurl_fn.f "$TMP/relorig.ll" --sums "$TMP/o.core" || { echo "FAIL: a by-value release of the value itself does not validate"; fail=1; }
# mk moves two clones of vv's elements into the literal it returns
L="$D/element_clones_moved_into_a_returned_literal.nu"
"$NURLC" "$L" > "$TMP/l.ll" || exit 1
"$NURLC" --emit-core "$L" > "$TMP/l.core" || exit 1
grep -q "= insertvalue %Two %r[0-9]*, %Vec__i64 %r[0-9]*, 1" "$TMP/l.ll" || { echo "FAIL: mk's literal is not in the LLVM"; fail=1; }
vok __nurl_fn.mk "$TMP/l.ll" --sums "$TMP/l.core" || { echo "FAIL: the literal of two clones does not validate"; fail=1; }
lf='/define %Two @__nurl_fn.mk\(/'
# the literal stored into a field of a %Two slot of mk's own (unused), and
# not returned: frame-local storage is no hand-on
awk "$lf"'{m=1} m && /^}/{m=0}
  { if (m && /^entry:$/) { print; print "  %ks = alloca %Two"; next }
    if (m && /^  ret %Two %r[0-9]+$/) { r = $3; print "  %kp = getelementptr %Two, ptr %ks, i32 0"
      print "  store %Two " r ", ptr %kp"; print "  ret %Two zeroinitializer"; next } print }' "$TMP/l.ll" > "$TMP/lstore.ll"
grep -q "store %Two %r[0-9]*, ptr %kp" "$TMP/lstore.ll" || { echo "FAIL: the frame-store edit did not apply"; fail=1; }
nv a_literal_stored_into_a_field_of_the_frames_own_slot __nurl_fn.mk "$TMP/lstore.ll" --sums "$TMP/l.core"
# the same store through a pointer a call returned, given the frame's own
# slot through a value not traced (a select): the call may hand it back
awk "$lf"'{m=1} m && /^}/{m=0}
  { if (m && /^entry:$/) { print; print "  %ks = alloca %Two"; next }
    if (m && /^  ret %Two %r[0-9]+$/) { r = $3; print "  %kp0 = select i1 true, ptr %ks, ptr %ks"; print "  %kp = call ptr @__nurl_fn.id_ptr(ptr %kp0)"
      print "  store %Two " r ", ptr %kp"; print "  ret %Two zeroinitializer"; next } print }' "$TMP/l.ll" > "$TMP/lcall.ll"
grep -q "call ptr @__nurl_fn.id_ptr(ptr %kp0)" "$TMP/lcall.ll" || { echo "FAIL: the call-returned pointer edit did not apply"; fail=1; }
nv a_literal_stored_through_a_pointer_a_call_returned_from_an_untraced_argument __nurl_fn.mk "$TMP/lcall.ll" --sums "$TMP/l.core"
# the same store through a pointer read back out of a global the frame
# stored its own slot into: a load gives what was stored, not the global
awk "$lf"'{m=1} m && /^}/{m=0}
  { if (m && /^entry:$/) { print; print "  %ks = alloca %Two"; next }
    if (m && /^  ret %Two %r[0-9]+$/) { r = $3; print "  store ptr %ks, ptr @.tv_g"; print "  %kp = load ptr, ptr @.tv_g"
      print "  store %Two " r ", ptr %kp"; print "  ret %Two zeroinitializer"; next } print }' "$TMP/l.ll" > "$TMP/lglob.ll"
grep -q "load ptr, ptr @.tv_g" "$TMP/lglob.ll" || { echo "FAIL: the global round-trip edit did not apply"; fail=1; }
nv a_literal_stored_through_a_frame_slot_read_back_out_of_a_global __nurl_fn.mk "$TMP/lglob.ll" --sums "$TMP/l.core"
# the same store through a pointer a call returned from an integer: the
# frame's own slot as `ptrtoint`, which the callee may turn back
awk "$lf"'{m=1} m && /^}/{m=0}
  { if (m && /^entry:$/) { print; print "  %ks = alloca %Two"; next }
    if (m && /^  ret %Two %r[0-9]+$/) { r = $3; print "  %ki = ptrtoint ptr %ks to i64"; print "  %kp = call ptr @__nurl_fn.ptr_of(i64 %ki)"
      print "  store %Two " r ", ptr %kp"; print "  ret %Two zeroinitializer"; next } print }' "$TMP/l.ll" > "$TMP/lint.ll"
grep -q "ptrtoint ptr %ks to i64" "$TMP/lint.ll" || { echo "FAIL: the ptrtoint edit did not apply"; fail=1; }
nv a_literal_stored_through_a_pointer_a_call_returned_from_the_frames_slot_as_an_integer __nurl_fn.mk "$TMP/lint.ll" --sums "$TMP/l.core"
# ...and as those bits in a double (`ptrtoint`, then `bitcast` to a float)
awk "$lf"'{m=1} m && /^}/{m=0}
  { if (m && /^entry:$/) { print; print "  %ks = alloca %Two"; next }
    if (m && /^  ret %Two %r[0-9]+$/) { r = $3; print "  %ki = ptrtoint ptr %ks to i64"; print "  %kd = bitcast i64 %ki to double"; print "  %kp = call ptr @__nurl_fn.ptr_of_bits(double %kd)"
      print "  store %Two " r ", ptr %kp"; print "  ret %Two zeroinitializer"; next } print }' "$TMP/l.ll" > "$TMP/ldbl.ll"
grep -q "bitcast i64 %ki to double" "$TMP/ldbl.ll" || { echo "FAIL: the float-bits edit did not apply"; fail=1; }
nv a_literal_stored_through_a_pointer_a_call_returned_from_the_frames_slot_as_float_bits __nurl_fn.mk "$TMP/ldbl.ll" --sums "$TMP/l.core"
# a `ptrtoint` of a pointer a call returned from an integer register: the
# question of what the frame turns into integers asks itself (not followed,
# not a crash)
awk "$lf"'{m=1} m && /^}/{m=0}
  { if (m && /^entry:$/) { print; print "  %ks = alloca %Two"; next }
    if (m && /^  ret %Two %r[0-9]+$/) { r = $3; print "  %ki = add i64 0, 0"; print "  %kq = call ptr @__nurl_fn.ptr_of(i64 %ki)"; print "  %kj = ptrtoint ptr %kq to i64"
      print "  store %Two " r ", ptr %kq"; print "  ret %Two zeroinitializer"; next } print }' "$TMP/l.ll" > "$TMP/lrec.ll"
grep -q "%kj = ptrtoint ptr %kq to i64" "$TMP/lrec.ll" || { echo "FAIL: the recursive-ptrtoint edit did not apply"; fail=1; }
nv a_literal_stored_through_a_pointer_whose_ptrtoint_asks_itself __nurl_fn.mk "$TMP/lrec.ll" --sums "$TMP/l.core"
# field 0, which holds the first clone, replaced in the literal returned:
# the result does not carry that clone
awk "$lf"'{m=1} m && /^}/{m=0}
  { if (m && /^entry:$/) { print; print "  %ks = alloca %Two"; next }
    if (m && /^  ret %Two %r[0-9]+$/) { print "  %kr = insertvalue %Two " $3 ", %Vec__i64 zeroinitializer, 0"; print "  ret %Two %kr"; next } print }' "$TMP/l.ll" > "$TMP/lrepl.ll"
grep -q "ret %Two %kr" "$TMP/lrepl.ll" || { echo "FAIL: the field-replacement edit did not apply"; fail=1; }
nv a_field_holding_a_clone_replaced_in_the_literal_returned __nurl_fn.mk "$TMP/lrepl.ll" --sums "$TMP/l.core"
# the same replacement with the literal's first field set in a block listed
# after the one that sets its second: a chain read in text order lost it
awk "$lf"'{m=1} m && /^}/{m=0}
  { if (m && /= insertvalue %Two zeroinitializer, %Vec__i64 %r[0-9]+, 0$/) { a = $0; print "  br label %kA"; print "kB:"; next }
    if (m && a != "" && /^  ret %Two %r[0-9]+$/) { print "  %kr = insertvalue %Two " $3 ", %Vec__i64 zeroinitializer, 0"; print "  ret %Two %kr"; print "kA:"; print a; print "  br label %kB"; next } print }' "$TMP/l.ll" > "$TMP/lreord.ll"
grep -q "^kA:" "$TMP/lreord.ll" || { echo "FAIL: the reordered-block edit did not apply"; fail=1; }
nv a_field_replaced_through_a_chain_whose_first_field_is_set_in_a_later_listed_block __nurl_fn.mk "$TMP/lreord.ll" --sums "$TMP/l.core"
# the first clone moved into both fields (the second clone not made): one
# value with two owners
awk "$lf"'{m=1} m && /^}/{m=0}
  { if (m && /= call %Vec__i64 @__nurl_cloneif_Vec__i64\(i1 true, /) { c++; if (c == 1) first = $1; else { second = $1; next } }
    if (m && second != "" && index($0, "%Vec__i64 " second ", 1")) sub("%Vec__i64 " second ", 1", "%Vec__i64 " first ", 1")
    print }' "$TMP/l.ll" > "$TMP/ltwice.ll"
[ "$(grep -c "@__nurl_cloneif_Vec__i64(i1 true" "$TMP/ltwice.ll")" = 1 ] || { echo "FAIL: the double-insertion edit did not apply"; fail=1; }
cmut one_clone_moved_into_two_fields "$TMP/ltwice.ll" "$TMP/l.core"
# a diamond before the literal's second field: one side stores the second
# clone into heap memory, the other moves it into an aggregate it stores
# there. The literal then takes it again: on the second side a value moved
# into an aggregate twice. The sides meet in states that differ only in
# what that aggregate, handed on, carries: they must not be merged
awk "$lf"'{m=1} m && /^}/{m=0}
  { if (m && /= call %Vec__i64 @__nurl_cloneif_Vec__i64\(i1 true, /) { c++; if (c == 2) {
      print; r = $1; print "  %kg = icmp eq i8* %r9, null"; print "  %kp = call i8* @nurl_malloc(i64 24)"
      print "  br i1 %kg, label %kt, label %ke"; print "kt:"; print "  store %Vec__i64 " r ", ptr %kp"; print "  br label %kj"
      print "ke:"; print "  %ka = insertvalue { %Vec__i64 } zeroinitializer, %Vec__i64 " r ", 0"
      print "  store { %Vec__i64 } %ka, ptr %kp"; print "  br label %kj"; print "kj:"; next } }
    print }' "$TMP/l.ll" > "$TMP/ljoin.ll"
grep -q "^kj:" "$TMP/ljoin.ll" || { echo "FAIL: the aggregate-join edit did not apply"; fail=1; }
cmut a_value_moved_twice_on_one_side_of_a_join_taken_for_the_other "$TMP/ljoin.ll" "$TMP/l.core"
# a slot of a literal aggregate type (`alloca { i1, %String }`, an option):
# f moves v into eat's `sink` on one branch. Such a slot's releases are
# checked as a named type's: each edit below validated before, when the
# slot was taken for another frame's
P="$D/option_owner_assigned_on_one_branch.nu"
"$NURLC" "$P" > "$TMP/p.ll" || exit 1
"$NURLC" --emit-core "$P" > "$TMP/p.core" || exit 1
grep -q "= alloca { i1, %String }" "$TMP/p.ll" || { echo "FAIL: f's option slot is not in the LLVM"; fail=1; }
vok __nurl_fn.f "$TMP/p.ll" --sums "$TMP/p.core" || { echo "FAIL: the option program does not validate"; fail=1; }
vok __nurl_fn.eat "$TMP/p.ll" --sums "$TMP/p.core" || { echo "FAIL: the option program's eat does not validate"; fail=1; }
pf='/define i64 @__nurl_fn.f\(/'
# v's flag cleared and v handed nowhere (eat's call taken out): a leak
awk "$pf"'{m=1} m && /^}/{m=0} { if (m && /= call i64 @__nurl_fn.eat\(/) { print "  " $1 " = add i64 0, 0"; next } print }' "$TMP/p.ll" > "$TMP/pleak.ll"
cmp -s "$TMP/p.ll" "$TMP/pleak.ll" && { echo "FAIL: the option leak edit did not apply"; fail=1; }
cmut an_option_slot_cleared_with_its_value_handed_nowhere "$TMP/pleak.ll" "$TMP/p.core"
# v released twice at the end
awk "$pf"'{m=1} m && /^}/{m=0} { print; if (m && /call void @__dropif___opt.String\(i1 %r[0-9]+, ptr %r[0-9]+\)/ && !c++) print }' "$TMP/p.ll" > "$TMP/ptwice.ll"
cmp -s "$TMP/p.ll" "$TMP/ptwice.ll" && { echo "FAIL: the option double-release edit did not apply"; fail=1; }
cmut an_option_slot_released_twice "$TMP/ptwice.ll" "$TMP/p.core"
# v's flag kept set where eat takes it: the frame releases what eat took
awk "$pf"'{m=1} m && /^}/{m=0} { if (m && /^then_1:/) t = 1; if (t && m && /store i1 0, i1\*/ && !c++) next; print }' "$TMP/p.ll" > "$TMP/pgiven.ll"
cmp -s "$TMP/p.ll" "$TMP/pgiven.ll" && { echo "FAIL: the option sink edit did not apply"; fail=1; }
cmut an_option_moved_into_a_sink_released_instead "$TMP/pgiven.ll" "$TMP/p.core"
# the option leak again with the slot's type written without spaces
# (`{i1,%String}`): one LLVM type either way, and an owning one
awk "$pf"'{m=1} m && /^}/{m=0} { if (m) gsub(/\{ i1, %String \}/, "{i1,%String}"); print }' "$TMP/pleak.ll" > "$TMP/pcompact.ll"
grep -q "= alloca {i1,%String}" "$TMP/pcompact.ll" || { echo "FAIL: the compact-type edit did not apply"; fail=1; }
cmut an_option_slot_of_a_type_written_without_spaces_left_owning "$TMP/pcompact.ll" "$TMP/p.core"
# every flag store of f made `volatile`: each sets its flag as a plain
# store does, so f still validates
awk "$fn"'{m=1} m && /^}/{m=0} { if (m) sub(/^  store i1 /, "  store volatile i1 "); print }' "$TMP/a.ll" > "$TMP/avol.ll"
grep -q "store volatile i1 " "$TMP/avol.ll" || { echo "FAIL: the volatile-store edit did not apply"; fail=1; }
vok __nurl_fn.f "$TMP/avol.ll" || { echo "FAIL: f with volatile flag stores does not validate"; fail=1; }
# an owning slot of f allocated with a count of two (an array): not read
awk "$fn"'{m=1} m && /^}/{m=0} { if (m && /= alloca %Vec__i64$/ && !c++) sub(/alloca %Vec__i64$/, "alloca %Vec__i64, i32 2"); print }' "$TMP/a.ll" > "$TMP/acount.ll"
grep -q "alloca %Vec__i64, i32 2" "$TMP/acount.ll" || { echo "FAIL: the alloca-count edit did not apply"; fail=1; }
nv an_owning_slot_allocated_with_a_count_of_two __nurl_fn.f "$TMP/acount.ll"
# give moves two clones into a literal and hands it to keep, which takes it:
# a clone it carries released after that releases what keep owns now
G="$D/literal_of_clones_handed_to_a_sink.nu"
"$NURLC" "$G" > "$TMP/g.ll" || exit 1
"$NURLC" --emit-core "$G" > "$TMP/g.core" || exit 1
vok __nurl_fn.give "$TMP/g.ll" --sums "$TMP/g.core" || { echo "FAIL: the literal handed to a sink does not validate"; fail=1; }
awk '/define void @__nurl_fn.give\(/{m=1} m && /^}/{m=0}
  { if (m && /= call %Vec__i64 @__nurl_cloneif_Vec__i64\(i1 true, / && c == "") c = $1
    print
    if (m && /call void @__nurl_fn.keep\(/) print "  call void @__dropifv_Vec__i64(i1 true, %Vec__i64 " c ")" }' "$TMP/g.ll" > "$TMP/grel.ll"
grep -q "call void @__dropifv_Vec__i64(i1 true, %Vec__i64 %r" "$TMP/grel.ll" || { echo "FAIL: the member-release edit did not apply"; fail=1; }
cmut a_clone_released_after_the_literal_carrying_it_was_handed_to_a_sink "$TMP/grel.ll" "$TMP/g.core"
# a clone the literal carries released before keep takes the literal: what
# keep is handed was released already
awk '/define void @__nurl_fn.give\(/{m=1} m && /^}/{m=0}
  { if (m && /= call %Vec__i64 @__nurl_cloneif_Vec__i64\(i1 true, / && c == "") c = $1
    if (m && /call void @__nurl_fn.keep\(/) print "  call void @__dropifv_Vec__i64(i1 true, %Vec__i64 " c ")"
    print }' "$TMP/g.ll" > "$TMP/gpre.ll"
grep -q "call void @__dropifv_Vec__i64(i1 true, %Vec__i64 %r" "$TMP/gpre.ll" || { echo "FAIL: the member-release-before edit did not apply"; fail=1; }
cmut a_clone_released_before_the_literal_carrying_it_was_handed_to_a_sink "$TMP/gpre.ll" "$TMP/g.core"
# D0d (AGORA-992): a temporary the core IR never moves - `mk`'s result, read
# by `look` - handed by the LLVM to a `sink` instead of released: each path
# is consistent (no release, one hand-on), so only the IR tells
T="$D/temporary_read_by_a_borrowing_call.nu"
"$NURLC" "$T" > "$TMP/t.ll" || exit 1
"$NURLC" --emit-core "$T" > "$TMP/t.core" || exit 1
"$NURLC" --g "$T" > "$TMP/t.g.ll" || exit 1
"$NURL_CERT" tvir "$TMP/t.core" "$TMP/t.g.ll" > "$TMP/t.protect"
grep -q "^__nurl_fn.f call:mk:1:" "$TMP/t.protect" || { echo "FAIL: D0d found no never-moved temporary in f"; fail=1; }
vok __nurl_fn.f "$TMP/t.ll" --protect "$TMP/t.protect" --sums "$TMP/t.core" || { echo "FAIL: the temporary program does not validate"; fail=1; }
treg=$(awk '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0} m && /call [^@]*@__nurl_fn.look\(/ { sub(/.*@__nurl_fn.look\(/, ""); sub(/\).*/, ""); n = split($0, a, " "); print a[n]; exit }' "$TMP/t.ll")
awk -v R="$treg" '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  { if (m && /@__nurl_fn.look\(/) sub(/@__nurl_fn.look\(/, "@__nurl_fn.eat(")
    if (m && /call void @__dropifv_/ && index($0, R ")")) next
    print }' "$TMP/t.ll" > "$TMP/thand.ll"
grep -q "@__nurl_fn.eat(%Vec__i64 $treg)" "$TMP/thand.ll" || { echo "FAIL: the temporary hand-on edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/thand.ll" --protect "$TMP/t.protect" --sums "$TMP/t.core" | tail -1)" in
  *"mismatch 1") echo "ok: never_moved_temporary_handed_to_a_sink caught (D0d)" ;;
  *) echo "FAIL: never_moved_temporary_handed_to_a_sink not caught"; fail=1 ;;
esac
# …with one more call of `mk` that no run reaches: the protection knows its call by how many
# the function has, so the function is read with it (github#4083 review)
sed '/^define i64 @__nurl_fn\.f(/,/^}/s/^  ret i64 .*/  br i1 false, label %dd1, label %dd2\ndd1:\n  %ddt = call %Vec__i64 @__nurl_fn.mk(i64 %.n)\n  br label %dd2\ndd2:\n&/' "$TMP/thand.ll" > "$TMP/thandd.ll"
sed 's/^\(__nurl_fn\.f call:mk:1:\)2 /\13 /' "$TMP/t.protect" > "$TMP/td.protect"
grep -q '^  %ddt = ' "$TMP/thandd.ll" && grep -q '^__nurl_fn\.f call:mk:1:3 ' "$TMP/td.protect" || { echo "FAIL: the call no run reaches was not put in"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/thandd.ll" --protect "$TMP/td.protect" --sums "$TMP/t.core" | tail -1)" in
  *"mismatch 1") echo "ok: never_moved_temporary_handed_to_a_sink_beside_a_call_no_run_reaches caught (D0d)" ;;
  *) echo "FAIL: never_moved_temporary_handed_to_a_sink_beside_a_call_no_run_reaches not caught"; fail=1 ;;
esac
# A temporary (`mk`'s result, fresh by its summary) released twice: the
# model takes it up at its first release, so the second is seen
awk '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0} { print; if (m && /call void @__dropifv_Vec__i64\(/) print }' "$TMP/t.ll" > "$TMP/ttwice.ll"
case "$("$NURL_CERT" tv "$TMP/ttwice.ll" --protect "$TMP/t.protect" --sums "$TMP/t.core" | tail -1)" in
  *"mismatch 1") echo "ok: a_temporary_released_twice caught" ;;
  *) echo "FAIL: a_temporary_released_twice not caught"; fail=1 ;;
esac
# A source function named `ctl` is its own, not the `.ctl` body of a
# function named by the namespace alone: its protected temporary is found
# under its name, and the same hand-on to a sink is caught
sed -e 's/^@ f i n/@ ctl i n/' -e 's/( f 3 )/( ctl 3 )/' "$D/temporary_read_by_a_borrowing_call.nu" > "$TMP/tctl.nu"
"$NURLC" "$TMP/tctl.nu" > "$TMP/tc.ll" || exit 1
"$NURLC" --emit-core "$TMP/tctl.nu" > "$TMP/tc.core" || exit 1
"$NURLC" --g "$TMP/tctl.nu" > "$TMP/tc.g.ll" || exit 1
"$NURL_CERT" tvir "$TMP/tc.core" "$TMP/tc.g.ll" > "$TMP/tc.protect"
grep -q "^__nurl_fn.ctl call:mk:1:" "$TMP/tc.protect" || { echo "FAIL: D0d found no never-moved temporary in ctl"; fail=1; }
vok __nurl_fn.ctl "$TMP/tc.ll" --protect "$TMP/tc.protect" --sums "$TMP/tc.core" || { echo "FAIL: the program with a function named ctl does not validate"; fail=1; }
vok _nurl_main "$TMP/tc.ll" --protect "$TMP/tc.protect" --sums "$TMP/tc.core" || { echo "FAIL: the caller of a function named ctl does not validate"; fail=1; }
treg=$(awk '/define i64 @__nurl_fn.ctl\(/{m=1} m && /^}/{m=0} m && /call [^@]*@__nurl_fn.look\(/ { sub(/.*@__nurl_fn.look\(/, ""); sub(/\).*/, ""); n = split($0, a, " "); print a[n]; exit }' "$TMP/tc.ll")
awk -v R="$treg" '/define i64 @__nurl_fn.ctl\(/{m=1} m && /^}/{m=0}
  { if (m && /@__nurl_fn.look\(/) sub(/@__nurl_fn.look\(/, "@__nurl_fn.eat(")
    if (m && /call void @__dropifv_/ && index($0, R ")")) next
    print }' "$TMP/tc.ll" > "$TMP/tchand.ll"
grep -q "@__nurl_fn.eat(%Vec__i64 $treg)" "$TMP/tchand.ll" || { echo "FAIL: the hand-on edit in ctl did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/tchand.ll" --protect "$TMP/tc.protect" --sums "$TMP/tc.core" | tail -1)" in
  *"mismatch 1") echo "ok: a_temporary_handed_to_a_sink_in_a_function_named_ctl caught" ;;
  *) echo "FAIL: a_temporary_handed_to_a_sink_in_a_function_named_ctl not caught"; fail=1 ;;
esac
# D0b/D0d through the split (AGORA-1165): `g` borrows a Vec and loops, so
# its body is `g.ctl`. The binding `u`, whose debug slot is in `g.ctl`, is
# protected for `g` (a match by the definition's own name recorded
# nothing), and the protection of `mk`'s temporary, recorded for `g`, holds
# in that body too (a lookup by the definition's own name missed it).
T="$D/temporary_read_in_a_split_function.nu"
"$NURLC" "$T" > "$TMP/ts.ll" || exit 1
"$NURLC" --emit-core "$T" > "$TMP/ts.core" || exit 1
"$NURLC" --g "$T" > "$TMP/ts.g.ll" || exit 1
"$NURL_CERT" tvir "$TMP/ts.core" "$TMP/ts.g.ll" > "$TMP/ts.protect"
awk '$1 == "__nurl_fn.g" && NF == 3 && $2 !~ /^call:/ && $3 == "u" { f = 1 } END { exit !f }' "$TMP/ts.protect" \
  && echo "ok: a_binding_of_a_ctl_body_protected_for_its_function (D0b)" \
  || { echo "FAIL: D0b found no never-moved binding u in g (its slot is in g.ctl)"; fail=1; }
grep -q "^__nurl_fn.g call:mk:2:" "$TMP/ts.protect" || { echo "FAIL: D0d found no never-moved temporary in g"; fail=1; }
grep -q "define i64 @__nurl_fn.g.ctl(" "$TMP/ts.ll" || { echo "FAIL: g is not split"; fail=1; }
vok __nurl_fn.g.ctl "$TMP/ts.ll" --protect "$TMP/ts.protect" --sums "$TMP/ts.core" || { echo "FAIL: the split temporary program does not validate"; fail=1; }
treg=$(awk '/define i64 @__nurl_fn.g.ctl\(/{m=1} m && /^}/{m=0} m && /call [^@]*@__nurl_fn.look\(/ { sub(/.*@__nurl_fn.look\(/, ""); sub(/\).*/, ""); n = split($0, a, " "); print a[n]; exit }' "$TMP/ts.ll")
awk -v R="$treg" '/define i64 @__nurl_fn.g.ctl\(/{m=1} m && /^}/{m=0}
  { if (m && !d && /@__nurl_fn.look\(/) { sub(/@__nurl_fn.look\(/, "@__nurl_fn.eat("); d = 1 }
    if (m && /call void @__dropifv_/ && index($0, R ")")) next
    print }' "$TMP/ts.ll" > "$TMP/tshand.ll"
grep -q "@__nurl_fn.eat(%Vec__i64 $treg)" "$TMP/tshand.ll" || { echo "FAIL: the split temporary hand-on edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/tshand.ll" --protect "$TMP/ts.protect" --sums "$TMP/ts.core" | tail -1)" in
  *"mismatch 1") echo "ok: never_moved_temporary_handed_to_a_sink_in_a_ctl_body caught (D0d)" ;;
  *) echo "FAIL: never_moved_temporary_handed_to_a_sink_in_a_ctl_body not caught"; fail=1 ;;
esac
# D0d: `v` moved into `eat` on the then arm only, in the IR; the LLVM's arms
# swapped, so it is handed on the else arm (and released on the then arm):
# each path is consistent, only the IR's arm tells
A="$D/binding_moved_into_a_sink_on_the_then_arm_only.nu"
"$NURLC" "$A" > "$TMP/arm.ll" || exit 1
"$NURLC" --emit-core "$A" > "$TMP/arm.core" || exit 1
"$NURLC" --g "$A" > "$TMP/arm.g.ll" || exit 1
"$NURL_CERT" tvir "$TMP/arm.core" "$TMP/arm.g.ll" > "$TMP/arm.protect"
grep -q "^__nurl_fn.f .* v arm:1:1:t$" "$TMP/arm.protect" || { echo "FAIL: D0d found no one-arm move in f"; fail=1; }
vok __nurl_fn.f "$TMP/arm.ll" --protect "$TMP/arm.protect" --sums "$TMP/arm.core" || { echo "FAIL: the one-arm program does not validate"; fail=1; }
awk '/define i64 @__nurl_fn.f\(/{m=1} m && /^}/{m=0}
  !m { print; next }
  /^then_[0-9]+:/ { t = $0; cur = "t"; next }
  /^else_[0-9]+:/ { e = $0; cur = "e"; next }
  /^end_[0-9]+:/ && cur != "" { print t; printf "%s", eb; print e; printf "%s", tb; print; cur = ""; next }
  cur == "t" { tb = tb $0 "\n"; next }
  cur == "e" { eb = eb $0 "\n"; next }
  { print }' "$TMP/arm.ll" > "$TMP/armswap.ll"
cmp -s "$TMP/arm.ll" "$TMP/armswap.ll" && { echo "FAIL: the arm-swap edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/armswap.ll" --protect "$TMP/arm.protect" --sums "$TMP/arm.core" | tail -1)" in
  *"mismatch 1") echo "ok: one_arm_move_handed_on_the_other_arm caught (D0d)" ;;
  *) echo "FAIL: one_arm_move_handed_on_the_other_arm not caught"; fail=1 ;;
esac
# …with one more `if` whose condition is a constant (github#4083 review)
sed '/^define i64 @__nurl_fn\.f(/,/^}/s/^  ret i64 .*/  br i1 false, label %then_91, label %else_92\nthen_91:\n  br label %end_93\nelse_92:\n  br label %end_93\nend_93:\n&/' "$TMP/armswap.ll" > "$TMP/armswapd.ll"
sed 's/ v arm:1:1:t$/ v arm:1:2:t/' "$TMP/arm.protect" > "$TMP/armd.protect"
grep -q '^then_91:' "$TMP/armswapd.ll" && grep -q ' v arm:1:2:t$' "$TMP/armd.protect" || { echo "FAIL: the constant if was not put in"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/armswapd.ll" --protect "$TMP/armd.protect" --sums "$TMP/arm.core" | tail -1)" in
  *"mismatch 1") echo "ok: one_arm_move_handed_on_the_other_arm_beside_a_constant_if caught (D0d)" ;;
  *) echo "FAIL: one_arm_move_handed_on_the_other_arm_beside_a_constant_if not caught"; fail=1 ;;
esac
# …and the same under the function's bare name, its protection kept under the prefixed one,
# which is what is known where the panic sets are given (github#4083 review)
{ sed 's/@__nurl_fn\.f(/@f(/g' "$TMP/armswapd.ll"; printf 'declare i64 @nurl_recover(i8*, i8*)\ndefine void @asks() {\nentry:\n  %%x = call i64 @nurl_recover(i8* null, i8* null)\n  ret void\n}\n'; } > "$TMP/armbare.ll"
case "$("$NURL_CERT" tv "$TMP/armbare.ll" --protect "$TMP/armd.protect" --sums "$TMP/arm.core" --core "$TMP/arm.core" --journal --nurlc "$NURLC" --fn f -v | head -1)" in
  "mismatch: f "*) echo "ok: one_arm_move_handed_on_the_other_arm_of_a_function_by_its_bare_name caught (D0d)" ;;
  *) echo "FAIL: one_arm_move_handed_on_the_other_arm_of_a_function_by_its_bare_name not caught"; fail=1 ;;
esac
# Fail-closed extraction (AGORA-1017 review). `done` is set by `setit`
# through its address: no branch may be pruned on the value stored before
# the call, and what the extractor cannot read makes the function
# unsupported, not read in part.
B="$D/a_callee_sets_the_bool_a_release_is_under.nu"
"$NURLC" "$B" > "$TMP/b.ll" || exit 1
"$NURLC" --emit-core "$B" > "$TMP/b.core" || exit 1
vok _nurl_main "$TMP/b.ll" --sums "$TMP/b.core" || { echo "FAIL: the callee-set bool program does not validate"; fail=1; }
# main's String slot, its drop flag, and the bool, in allocation order
read -r BS BF BB <<< "$(awk '/define i64 @_nurl_main\(/{m=1} m && /^}/{m=0}
  m && /= alloca %String$/ && !s { s = $1 } m && /= alloca i1$/ { if (!f) f = $1; else if (!b) b = $1 }
  END { print s, f, b }' "$TMP/b.ll")"
[ -n "$BB" ] || { echo "FAIL: main's slot, flag and bool are not found in the LLVM"; fail=1; }
bmut() {  # bmut <name> <expected: "mismatch" or an unsupported reason> <awk program over main's lines>
  awk -v BS="$BS" -v BF="$BF" -v BB="$BB" "/define i64 @_nurl_main\\(/{m=1} m && /^}/{m=0} {if (m) { $3 } else print}" "$TMP/b.ll" > "$TMP/$1.ll"
  out="$("$NURL_CERT" tv "$TMP/$1.ll" --sums "$TMP/b.core" -v)"
  if [ "$2" = mismatch ]; then
    case "$(echo "$out" | tail -1)" in *"mismatch 1") echo "ok: $1 caught" ;; *) echo "FAIL: $1 not caught"; fail=1 ;; esac
  elif echo "$out" | grep -qF "unsupported: _nurl_main: $2"; then
    echo "ok: $1 unsupported"
  else
    echo "FAIL: $1 not unsupported ($2)"; fail=1
  fi
}
# the release's flag left set after the hand-on to string_free: a double
# free on the path where setit set `done` (the extractor used to prune it)
bmut flag_clear_missing_on_a_branch_a_callee_decides mismatch 'if ($0 == "  store i1 0, i1* " BF) next; print'
bmut drop_flag_address_handed_to_a_callee "a drop flag whose address leaves the function" \
  'print; if ($0 ~ /call void @__nurl_fn.string_free\(/) print "  call void @__nurl_fn.setit(i1* " BF ")"'
bmut raw_free_of_a_tracked_value "a raw free, copy or destructor call on memory a tracked value owns" \
  'if ($0 ~ /call void @__dropif_String\(/) { print "  %q1 = load %String, %String* " BS; print "  %q3 = extractvalue %String %q1, 0"; print "  call void @nurl_free(i8* %q3)" } print'
bmut destructor_called_on_a_tracked_value "a raw free, copy or destructor call on memory a tracked value owns" \
  'if ($0 ~ /call void @__dropif_String\(/) { print "  %q1 = load %String, %String* " BS; print "  call void @__drop_String(%String %q1)" } print'
bmut value_used_after_its_release "a value used after it may have been released or handed on" \
  'if ($0 ~ /call void @__dropif_String\(/) { print "  %q1 = load %String, %String* " BS; print; print "  %q2 = call i64 @__nurl_fn.string_len(%String %q1)"; next } print'
bmut a_terminator_not_read "a block whose terminator is not read" \
  'if ($0 ~ /call void @__nurl_fn.string_free\(/) { print; getline; print "  callbr void asm \"\", \"!i\"() to label %end_3 [label %end_3]"; next } print'
bmut value_cloned_after_its_release "a value cloned after it may have been released or handed on" \
  'if ($0 ~ /call void @__dropif_String\(/) { print "  %q1 = load %String, %String* " BS; print; print "  %q2 = call %String @__nurl_cloneif_String(i1 true, %String %q1)"; next } print'
# (a phi whose result is read: one nothing reads forwards nothing, and its
# operands are dead past their arms, AGORA-1106)
bmut a_tracked_value_through_a_phi "a tracked value forwarded through a phi" \
  'if ($0 ~ /^  br i1 /) print "  %q1 = load %String, %String* " BS; if ($0 == "end_3:") { print; print "  %ph = phi %String [ %q1, %then_1 ], [ %q1, %else_2 ]"; print "  %ph2 = call i64 @__nurl_fn.string_len(%String %ph)"; next } print'
# (AGORA-1057 review) a bool read back from an aggregate whose field a
# newer insertvalue replaced: the element at 0,0 is false, though the older
# insertion at 0,0 put true. Read as true, the branch pruned the arm that
# releases s a second time.
bmut a_bool_read_through_an_insertion_a_newer_one_replaced mismatch \
  'if ($0 ~ /call void @__dropif_String\(/) { print "  %xi = insertvalue { i1 } poison, i1 false, 0"; print "  %xa = insertvalue { { i1 } } poison, i1 true, 0, 0"
     print "  %xb = insertvalue { { i1 } } %xa, { i1 } %xi, 0"; print "  %xt = extractvalue { { i1 } } %xb, 0, 0"; print "  br i1 %xt, label %xok, label %xbad"
     print "xbad:"; print; print "  br label %xok"; print "xok:" } print'
# (AGORA-1057 review) a raw free of the buffer of a call's result that was
# stored into s, in a later block: the guard's walk does not go through the
# call, and the result's register names s's memory (s is released again)
bmut raw_free_of_a_stored_call_result_in_a_later_block "a raw free, copy or destructor call on memory a tracked value owns" \
  'if ($0 ~ /^  br i1 /) print "  %q3 = extractvalue %String %r2, 0"; print; if ($0 == "then_1:") print "  call void @nurl_free(i8* %q3)"'
# (AGORA-1057 review) s released a second time by a call spelled with a
# tab after `call`: the call parser reads it, so the line's kind must too
bmut released_again_by_a_tab_spelled_call mismatch \
  'if ($0 ~ /call void @__dropif_String\(/) { l = $0; sub(/call void/, "call\tvoid", l); print l } print'
# A memory copy through a pointer of a 17-edge phi cycle that starts at a
# global derives from no tracked memory: validated (the derivation walk
# stops at a register it has seen). The same copy through a chain of 20
# GEPs from the tracked String slot is unsupported.
BG=$(awk '/define i64 @_nurl_main\(/{m=1} m && /^}/{m=0} m && match($0, /@\.str\.[0-9]+/) { print substr($0, RSTART, RLENGTH); exit }' "$TMP/b.ll")
awk -v BG="$BG" '/define i64 @_nurl_main\(/{m=1} m && /^}/{m=0}
  { if (m && $0 == "  ret i64 0") {
      print "  br label %cyc"; print "cyc:"
      print "  %c0 = phi ptr [ " BG ", %end_3 ], [ %c17, %cyc ]"
      for (i = 1; i <= 17; i++) printf "  %%c%d = getelementptr i8, ptr %%c%d, i64 1\n", i, i - 1
      print "  call void @llvm.memcpy.p0.p0.i64(ptr %c17, ptr %c0, i64 0, i1 false)"
      print "  %cc = icmp eq ptr %c17, null"; print "  br i1 %cc, label %cyc, label %out"
      print "out:"; print "  ret i64 0"; next }
    print }' "$TMP/b.ll" > "$TMP/bcyc.ll"
if vok _nurl_main "$TMP/bcyc.ll" --sums "$TMP/b.core"; then
  echo "ok: a_copy_through_a_17_edge_phi_cycle_from_a_global validated"
else
  echo "FAIL: a_copy_through_a_17_edge_phi_cycle_from_a_global is not validated"; fail=1
fi
bmut a_copy_through_a_long_chain_from_a_tracked_slot "a raw free, copy or destructor call on memory a tracked value owns" \
  'if ($0 ~ /call void @__dropif_String\(/) { print "  %d0 = getelementptr i8, ptr " BS ", i64 0"; for (i = 1; i <= 20; i++) printf "  %%d%d = getelementptr i8, ptr %%d%d, i64 1\n", i, i - 1; print "  call void @llvm.memcpy.p0.p0.i64(ptr %d20, ptr %d20, i64 0, i1 false)" } print'

# AGORA-1067: the extractor fails closed where it learned what to check from
# the LLVM it checks. Each edit below was accepted before (`validated`); each
# must now be refused (unsupported) or caught (a mismatch), on certify's own
# path: `--sums` the program's core IR, `--fn` one own function and its simd
# tiers, as certify asks for them.
FO="$D/fail_open_shapes.nu"
"$NURLC" "$FO" > "$TMP/fo.ll" || exit 1
"$NURLC" --emit-core "$FO" > "$TMP/fo.core" || exit 1
for g in cp d3 d4 d5 d6 d8 d9; do
  vok "__nurl_fn.$g" "$TMP/fo.ll" --sums "$TMP/fo.core" || { echo "FAIL: fail_open_shapes' $g does not validate unedited"; fail=1; }
done
# fo <name> <function> <awk program over that function's lines>: the edit
# must apply, and the function must not validate
fo() {
  awk -v F="@__nurl_fn.$2(" 'index($0, "define") && index($0, F) { m = 1 } { if (m) { '"$3"' } else print } m && /^}/ { m = 0 }' "$TMP/fo.ll" > "$TMP/fo_$1.ll"
  cmp -s "$TMP/fo.ll" "$TMP/fo_$1.ll" && { echo "FAIL: $1: the edit did not apply"; fail=1; return; }
  foc "$1" "$TMP/fo_$1.ll" "${2%%.*}"
}
foc() {  # foc <name> <.ll> <function>: refused or caught on certify's path
  local out; out="$("$NURL_CERT" tv "$2" --sums "$TMP/fo.core" --fn "__nurl_fn.$3" -v)"
  case "$(echo "$out" | tail -1)" in
    *"mismatch 0") if echo "$out" | grep -q "^unsupported: __nurl_fn.$3[.:]"; then echo "ok: $1 refused (unsupported)"; else echo "FAIL: $1 validated"; fail=1; fi ;;
    *"mismatch "[1-9]*) echo "ok: $1 caught" ;;
    *) echo "FAIL: $1: no summary from tv"; fail=1 ;;
  esac
}
# 1. a field moved out through `extractvalue` into a sink, the field not
# zeroed: the frame's release of the Pair frees it again. The register is
# no slot, aggregate or temporary the walk tracks: refused at the hand-on
fo a_field_handed_to_a_sink_and_released_with_its_struct d1 'if ($0 ~ /store %String zeroinitializer/) next; print'
# 2. the clone left out: cp returns the parameter it borrows as its own.
# The function shows no ownership operation then, and was certified as a
# placeholder graph; every function is walked now
fo a_borrowed_parameter_returned_with_its_clone_left_out cp 'if ($0 ~ /string_clone/) next; sub(/ret %String %r[0-9]+$/, "ret %String " prev); if ($0 ~ /= load %String, %String\* %r/) { prev = $1 } print'
fo a_borrowed_parameter_returned_with_no_slot cp 'if ($0 ~ /alloca|store %String %\.s|load %String|string_clone/) next; sub(/ret %String %r[0-9]+$/, "ret %String %.s"); print'
# 2b. (AGORA-1104) a borrowed parameter handed back where the summary says
# the result lends it (`lkind`): a view, read by the return, validated, and
# Drops.lean checked. The same LLVM with a summary that lends nothing, that
# lends the other parameter only, or that answers per call (`retdyn`):
# the return hands the borrowed block on as the caller's own, caught
"$NURLC" "$D/borrowed_parameters_handed_back_as_views.nu" > "$TMP/rv.ll" || exit 1
"$NURLC" --emit-core "$D/borrowed_parameters_handed_back_as_views.nu" > "$TMP/rv.core" || exit 1
vok __nurl_fn.fwd "$TMP/rv.ll" --sums "$TMP/rv.core" --fn __nurl_fn.fwd || { echo "FAIL: a forwarder of its borrowed parameter does not validate"; fail=1; }
vok __nurl_fn.pick "$TMP/rv.ll" --sums "$TMP/rv.core" --fn __nurl_fn.pick || { echo "FAIL: a function handing back one of two borrowed parameters does not validate"; fail=1; }
rvbad() {  # rvbad <name> <fn> <sed on its sum line>
  sed "/^sum\t$2\t/ { $3 }" "$TMP/rv.core" > "$TMP/rv_$1.core"
  cmp -s "$TMP/rv.core" "$TMP/rv_$1.core" && { echo "FAIL: $1: the summary edit did not apply"; fail=1; return; }
  case "$("$NURL_CERT" tv "$TMP/rv.ll" --sums "$TMP/rv_$1.core" --fn "__nurl_fn.$2" | tail -1)" in
    *"mismatch "[1-9]*) echo "ok: $1 caught" ;;
    *) echo "FAIL: $1 not caught"; fail=1 ;;
  esac
}
rvbad a_borrowed_parameter_handed_back_by_a_function_that_lends_nothing fwd 's/\tlkind=1/\tlkind=0/'
rvbad a_borrowed_parameter_handed_back_by_a_function_that_lends_another pick 's/\tlkind=[0-9]*/\tlkind=200/'
# (AGORA-1637) …one that answers per call is not validated, and is no mismatch
# either: its callers ask at run time whose the result is, a word the graph
# does not have (`pick` of a parameter or a lent element is such a function)
# (AGORA-1969: one that never says which it is lends on every call, and its body proves it)
sed "/^sum\tfwd\t/ { s/\$/\tretdyn=1/ }" "$TMP/rv.core" > "$TMP/rv_dyn.core"
per_call() {  # per_call <name> <expected verdict> <line put before the return>
  awk -v L="$3" 'index($0, "define ") == 1 && /@__nurl_fn\.fwd\(/ {m=1} m && /^}/ {m=0} m && L != "" && /^  ret / {print L} {print}' "$TMP/rv.ll" > "$TMP/rv_dyn.ll"
  case "$("$NURL_CERT" tv "$TMP/rv_dyn.ll" --sums "$TMP/rv_dyn.core" --fn __nurl_fn.fwd | tail -1)" in
    "$2"*) echo "ok: $1" ;;
    *) echo "FAIL: $1"; fail=1 ;;
  esac
}
for q in 'void @__nurl_hown_pub(ptr @.__nurl_retdyn.0, ptr null)' 'void @nurl_ret_owned_set(i64 0)' 'void @__nurl_ret_owned_pub(i1 false)'; do
  per_call "a_borrowed_parameter_handed_back_by_a_function_owned_or_lent_per_call has no answer (${q%%(*})" "validated 0, unsupported 1, mismatch 0" "  call $q"
done
if vok __nurl_fn.fwd "$TMP/rv.ll" --sums "$TMP/rv_dyn.core" --fn __nurl_fn.fwd; then echo "ok: a_borrowed_parameter_handed_back_by_a_function_that_never_says_whose_it_is"
else echo "FAIL: a_borrowed_parameter_handed_back_by_a_function_that_never_says_whose_it_is"; fail=1; fi
# (AGORA-1637) the programs whose drops are right and were mismatches: none is
# one. (A parameter a thread's closure takes; a lent parameter a closure hands
# back, told at run time; a text given to a `dyn` method; a released slot whose
# address alone is compared; a text a callee keeps a view of; a capture given
# to a call through a value; a literal that copies what a call lends.)
for q in thread_over_a_closure_capturing_a_vec_param_joined_runs_clean slice_temporary_handed_back_by_a_closure_runs_clean \
         string_consume_method_and_trait_object returned_literal_call_field_param \
         view_of_a_result_lent_by_either_argument_pushed_into_the_callers_vec_runs_clean; do
  case "$(NURLC="$NURLC" NURL_CERT="$NURL_CERT" bash "$ROOT/tools/ncore/tv.sh" "$ROOT/tools/fuzz/holes/$q.nu" --journal | tail -1)" in
    *"mismatch 0"*) echo "ok: $q: no mismatch" ;;
    *) echo "FAIL: $q: a mismatch, or no answer"; fail=1 ;;
  esac
done
# …and a literal made for a call that lends it back whole: its result is that
# literal, released once. Released twice, or its field not cloned out of the
# parameter: caught; not released: never validated
"$NURLC" "$ROOT/compiler/tests/sink_parameter_in_a_literal_handed_back.nu" > "$TMP/lw.ll" || exit 1
"$NURLC" --emit-core "$ROOT/compiler/tests/sink_parameter_in_a_literal_handed_back.nu" > "$TMP/lw.core" || exit 1
lw() {  # lw <what> <the last line's start> <sed on own_name>
  sed "/^define i64 @__nurl_fn.own_name(/,/^}/{ $3 }" "$TMP/lw.ll" > "$TMP/lw_e.ll"
  if [ -n "$3" ] && cmp -s "$TMP/lw.ll" "$TMP/lw_e.ll"; then echo "FAIL: $1: the edit did not apply"; fail=1; return; fi
  case "$("$NURL_CERT" tv "$TMP/lw_e.ll" --sums "$TMP/lw.core" --fn __nurl_fn.own_name | tail -1)" in
    "$2"*) echo "ok: $1" ;;
    *) echo "FAIL: $1"; fail=1 ;;
  esac
}
lw a_literal_lent_back_whole_by_a_call_is_the_result "validated 1, unsupported 0, mismatch 0" ""
lw a_literal_lent_back_whole_released_twice_is_caught "validated 0, unsupported 0, mismatch 1" "/@__dropif_W/p"
lw a_literal_lent_back_whole_its_field_not_cloned_is_caught "validated 0, unsupported 0, mismatch 1" "s/@__nurl_cloneif_String(i1 true/@__nurl_cloneif_String(i1 false/"
lw a_literal_lent_back_whole_never_released_is_not_validated "validated 0," "/@__dropif_W/d"
# (AGORA-1867) …and a binding that moves into a call, its flag down first, and
# is read out of its slot for a later argument: one value. Released by the
# frame as well, its flag left up: caught. Read after the call took it: not validated
"$NURLC" "$D/binding_moved_into_a_call_read_for_its_later_argument.nu" > "$TMP/lw.ll" || exit 1
"$NURLC" --emit-core "$D/binding_moved_into_a_call_read_for_its_later_argument.nu" > "$TMP/lw.core" || exit 1
vok __nurl_fn.mk "$TMP/lw.ll" --sums "$TMP/lw.core" --fn __nurl_fn.mk || { echo "FAIL: a binding read for a later argument after its move does not validate"; fail=1; }
# (The compiler reads the binding for the later argument first; the flag down in
# front of that read, as it was written before, is one value all the same: the
# edits below are of that form)
read -r MS ML MR <<< "$(awk '/^define %M @__nurl_fn.mk\(/{m=1} m && /= load %C, %C\* /{s=$NF; l[$1]=1; q=p; p=$1} m && /= call %M @__nurl_fn.blank\(/{print s, p, q; exit}' "$TMP/lw.ll")"
[ -n "$MR" ] || { echo "FAIL: mk's slot and reads are not found in the LLVM"; fail=1; }
awk -v r="$MR" '/^define %M @__nurl_fn.mk\(/{m=1} m && /^}/{m=0} FNR==NR{if(m && /^  store i1 0, ptr /)f=$0; next} m && $0==f{next} m && $1==r{print f} {print}' "$TMP/lw.ll" "$TMP/lw.ll" > "$TMP/lw_first.ll"
cmp -s "$TMP/lw.ll" "$TMP/lw_first.ll" && { echo "FAIL: the flag down in front of the read: the edit did not apply"; fail=1; }
mv "$TMP/lw_first.ll" "$TMP/lw.ll"
vok __nurl_fn.mk "$TMP/lw.ll" --sums "$TMP/lw.core" --fn __nurl_fn.mk || { echo "FAIL: a binding read for a later argument with its flag down does not validate"; fail=1; }
mv1() {  # mv1 <what> <sed on mk> [<the last line's start>]
  sed "/^define %M @__nurl_fn.mk(/,/^}/{ $2 }" "$TMP/lw.ll" > "$TMP/lw_e.ll"
  if cmp -s "$TMP/lw.ll" "$TMP/lw_e.ll"; then echo "FAIL: $1: the edit did not apply"; fail=1; return; fi
  case "$("$NURL_CERT" tv "$TMP/lw_e.ll" --sums "$TMP/lw.core" --fn __nurl_fn.mk | tail -1)" in
    "${3:-validated 0, unsupported 0, mismatch 1}"*) echo "ok: $1" ;;
    *) echo "FAIL: $1"; fail=1 ;;
  esac
}
mv1 a_binding_moved_into_a_call_released_by_its_frame_is_caught 's/@__dropif_C(i1 %[a-z0-9]*,/@__dropif_C(i1 true,/'
mv1 a_binding_moved_into_a_call_its_flag_left_up_is_caught '/store i1 0/d'
# (…its slot written to in between, by the address of a field or by a callee
# handed that address: what is read there then is not known to be that value)
mv1 a_binding_moved_into_a_call_a_field_of_it_cleared_before_the_read 's/^  '"$ML"' = load/  %zf = getelementptr %C, ptr '"$MS"', i32 0, i32 0\n  store %Vec__i64 zeroinitializer, ptr %zf\n&/' "validated 0, unsupported 1, mismatch 0"
mv1 a_binding_moved_into_a_call_its_address_handed_on_before_the_read 's/^  '"$ML"' = load/  %zf = getelementptr %C, ptr '"$MS"', i32 0, i32 0\n  call void @__nurl_zero_if.9(i1 true, ptr %zf)\n&/' "validated 0, unsupported 1, mismatch 0"
mv1 a_binding_moved_into_a_call_a_field_of_it_cleared_by_a_selected_address 's/^  '"$ML"' = load/  %zf = getelementptr %C, ptr '"$MS"', i32 0, i32 0\n  %zs = select i1 true, ptr %zf, ptr %zf\n  store %Vec__i64 zeroinitializer, ptr %zs\n&/' "validated 0, unsupported 1, mismatch 0"
mv1 a_binding_moved_into_a_call_a_field_of_it_cleared_by_an_address_named_load 's/^  '"$ML"' = load/  %load = getelementptr %C, ptr '"$MS"', i32 0, i32 0\n  %zs = bitcast ptr %load to ptr\n  store %Vec__i64 zeroinitializer, ptr %zs\n&/' "validated 0, unsupported 1, mismatch 0"
mv1 a_binding_moved_into_a_call_a_field_of_it_given_the_address_of_a_journal_call 's/^  '"$ML"' = load/  %zf = getelementptr %C, ptr '"$MS"', i32 0, i32 0\n  store ptr @nurl_journal_forget_slot, ptr %zf\n&/' "validated 0, unsupported 1, mismatch 0"
# (the callee keeps it, so it may still be there: no answer, never `validated`)
mv1 a_binding_moved_into_a_call_read_after_it_is_not_validated 's/^  ret %M .*/  %zq = load %C, %C* '"$MS"'\n  %zr = call i64 @__nurl_fn.full(%C %zq)\n&/' "validated 0,"
# (AGORA-1840) A capture handed to a call through a value, with no mark that it
# was given away: a closure's type names no `sink`, so the callee borrows it, and
# the capture is its owner's still (AGORA-1874). A value of the body's own that a
# path does not release: caught.
ed1() {  # ed1 <what> <program> <function> <the last line's start> <sed on it>
  "$NURLC" "$2" > "$TMP/lw.ll" && "$NURLC" --emit-core "$2" > "$TMP/lw.core" || { echo "FAIL: $1: not compiled"; fail=1; return; }
  sed "/^define .*@$3(/,/^}/{ $5 }" "$TMP/lw.ll" > "$TMP/lw_e.ll"
  if [ -n "$5" ] && cmp -s "$TMP/lw.ll" "$TMP/lw_e.ll"; then echo "FAIL: $1: the edit did not apply"; fail=1; return; fi
  # (a positive control: its graph checked by the kernel too)
  if [ "$4" = "validated 1, unsupported 0, mismatch 0" ]; then
    if vok "$3" "$TMP/lw_e.ll" --sums "$TMP/lw.core" --fn "$3"; then echo "ok: $1"; else echo "FAIL: $1"; fail=1; fi
    return
  fi
  case "$("$NURL_CERT" tv "$TMP/lw_e.ll" --sums "$TMP/lw.core" --fn "$3" | tail -1)" in
    "$4"*) echo "ok: $1" ;;
    *) echo "FAIL: $1"; fail=1 ;;
  esac
}
MIS="validated 0, unsupported 0, mismatch 1"
GIV="$D/capture_given_away_in_a_call_through_a_value.nu"
# (its registers: the capture's slot and flag, the two bits of the check, the value
# read, the callee and its environment, the call's result, the last read of the flag)
read -r GS GF GB GT GA GC GE GR GL <<< "$("$NURLC" "$GIV" | awk '/^define void @__closure_1\(/{m=1} m && /= alloca %String$/{s=$1} m && /= load i1, /{if(!b)b=$1; else if(!k)k=$1; else l=$1}
  m && /= load %String, / && $NF==s{a=$1} m && /^  store i1 0, i1\* /{f=$NF} m && /= extractvalue /{e=c0; c0=$1; if($NF==0)c=$1; else e=$1} m && /= call i1 %r/{r=$1} m && /^}/{print s, f, b, k, a, c, e, r, l; exit}')"
[ -n "$GL" ] || { echo "FAIL: the closure's registers are not found in the LLVM"; fail=1; }
ed1 a_capture_lent_to_a_call_through_a_value "$GIV" __closure_1 "validated 1, unsupported 0, mismatch 0" ""
OWN='s/^entry:/&\n  %zo = alloca %String\n  %zf = alloca i1\n  store i1 0, i1* %zf/;s/^  ret void/  %zs = call %String @__nurl_fn.string_new()\n  store %String %zs, %String* %zo\n  store i1 1, i1* %zf\n  GOTO\nzd:\n  %zg = load i1, i1* %zf\n  call void @__dropif_String(i1 %zg, ptr %zo)\n  br label %zx\nzx:\n&/'
ed1 beside_it_a_value_released_on_every_path "$GIV" __closure_1 "validated 1, unsupported 0, mismatch 0" "${OWN/GOTO/br label %zd}"
# (a value of its own that the flag says went with such a call: no answer)
ed1 a_value_given_away_in_a_call_through_a_value_has_no_answer "$GIV" __closure_1 "validated 0, unsupported 1, mismatch 0" "${OWN/GOTO/%zp = load %String, ptr %zo\\n  store i1 0, i1* %zf\\n  %zc = call i1 ${GC}(i8* ${GE}, %String %zp)\\n  br label %zd}"
ed1 beside_it_a_value_released_on_one_path_is_caught "$GIV" __closure_1 "$MIS" "${OWN/GOTO/br i1 %r0, label %zd, label %zx}"
ed1 beside_it_a_value_released_where_no_path_goes_is_caught "$GIV" __closure_1 "$MIS" "${OWN/GOTO/ret void}"
# (…nor does the slot's name stand for the value: given another one after the
# call, or named by a call that no path reaches)
ed1 its_slot_given_another_value_never_released_is_caught "$GIV" __closure_1 "$MIS" 's/^  ret void/  call void @__nurl_fn.drop__String(%String '"${GA}"')\n  %zs = call %String @__nurl_fn.string_new()\n  store %String %zs, %String* '"${GS}"'\n  store i1 1, i1* '"${GF}"'\n&/'
# (a body that releases a capture lent to it: its owner releases it again, a call
# in a block that no path reaches or not; a part of a released value handed over is
# none of what its slot holds now; one path hands it over, the other does not:
# lent on both)
RELS='/^  store i1 0, i1\* '"${GF}"'/d;s/^  '"${GR}"' = call i1 .*/  '"${GR}"' = icmp eq i64 0, 0/'
ed1 a_capture_lent_released_by_the_body_is_caught "$GIV" __closure_1 "$MIS" "$RELS"
ed1 a_capture_lent_released_beside_a_call_where_no_path_goes_is_caught "$GIV" __closure_1 "$MIS" "$RELS;"'s/^}/zc:\n  %zr = call i1 '"${GC}"'(i8* '"${GE}"', %String '"${GA}"')\n  ret void\n}/'
ed1 a_part_of_a_released_value_given_away_is_caught "$GIV" __closure_1 "$MIS" '/^  store i1 0, i1\* '"${GF}"'/d;s/^  '"${GR}"' = call i1 .*/  %zt = extractvalue %String '"${GA}"', 0\n  %zg = load i1, i1* '"${GF}"'\n  call void @__dropif_String(i1 %zg, ptr '"${GS}"')\n  %zs = call %String @__nurl_fn.string_new()\n  store %String %zs, %String* '"${GS}"'\n  store i1 1, i1* '"${GF}"'\n  '"${GR}"' = call i1 '"${GC}"'(i8* '"${GE}"', i64 %zt)/;s/^  '"${GL}"' = load i1.*/  store i1 0, i1* '"${GF}"'\n&/'
ed1 a_capture_lent_to_a_call_on_one_path "$GIV" __closure_1 "validated 1, unsupported 0, mismatch 0" 's/^  '"${GR}"' = call i1 .*/  '"${GR}"' = icmp eq i64 0, 0\n  br i1 '"${GT}"', label %zskip, label %zhand\nzhand:\n  %zq = load %String, %String* '"${GS}"'\n  %zr = call i1 '"${GC}"'(i8* '"${GE}"', %String %zq)\n  br label %zskip\nzskip:/'
# (…nor does a scalar read at the slot's address stand for its value, nor a
# call on one path for the leak of another that a join cannot take in)
ed1 a_bit_of_a_value_given_away_is_caught "$GIV" __closure_1 "$MIS" "${OWN/GOTO/%zb = load i1, ptr %zo\\n  %zc = call i1 ${GC}(i8* ${GE}, i1 %zb)\\n  ret void}"
ed1 a_leak_a_join_cannot_take_in_beside_a_value_given_away_is_caught "$GIV" __closure_1 "$MIS" '/^  store i1 0, i1\* '"${GF}"'/d;/'"${GA}"' = load/d;s/^  '"${GR}"' = call i1 .*/  '"${GR}"' = icmp eq i64 0, 0\n  br i1 '"${GT}"', label %zleak, label %zchoose\nzchoose:\n  br i1 '"${GB}"', label %zhand, label %zdrop\nzhand:\n  %zq = load %String, %String* '"${GS}"'\n  %zr = call i1 '"${GC}"'(i8* '"${GE}"', %String %zq)\n  store i1 0, i1* '"${GF}"'\n  br label %zend\nzend:\n  ret void\nzleak:\n  br label %zjoin\nzdrop:/;s/^  ret void/  br label %zjoin\nzjoin:\n&/'
ed1 a_leak_a_join_cannot_take_in_past_a_call_handed_nothing_is_caught "$GIV" __closure_1 "$MIS" '/^  store i1 0, i1\* '"${GF}"'/d;/'"${GA}"' = load/d;s/^  '"${GR}"' = call i1 .*/  '"${GR}"' = icmp eq i64 0, 0\n  br i1 '"${GT}"', label %zleak, label %zdrop\nzleak:\n  br label %zjoin\nzdrop:/;s/^  ret void/  br label %zjoin\nzjoin:\n  %zr = call i1 '"${GC}"'(i8* '"${GE}"')\n&/'
# (AGORA-1884: a type of the program's with the name of a register that holds a
# value of the body's own: the call's argument has that type, and is another value)
ed1 a_value_named_as_the_type_of_an_argument_is_not_given_away "$GIV" __closure_1 "$MIS" "${OWN/GOTO/%zq = load %String, ptr %zo\\n  %zc = call i1 ${GC}(i8* ${GE}, %zq undef)\\n  br i1 %r0, label %zd, label %zx}"
# (AGORA-1937, AGORA-1943) A payload read out of a value is a view of it, and its
# own only where a call's result that is the function's gives it up. Handed on with
# no copy, released, taken twice, or beside a release of the whole: not validated,
# nor a value released by a destructor's body twice, or read after that
PAY="$D/payload_read_out_of_a_value.nu"
PCL=$("$NURLC" "$PAY" | sed -n 's/^define i64 @\(__closure_[0-9]*\)(i8\* %__env, %E .*/\1/p')
for f in named on_the_spot reads made drop__W; do ed1 "payload_program_${f}" "$PAY" "__nurl_fn.$f" "validated 1, unsupported 0, mismatch 0" ""; done
ed1 a_parameter_stored_back_into_its_own_slot "$PAY" "$PCL" "validated 1, unsupported 0, mismatch 0" ""
for f in named on_the_spot; do ed1 "a_lent_payload_handed_on_with_no_copy_in_${f}" "$PAY" "__nurl_fn.$f" "validated 0," 's/^\(  %r[0-9]* = \)call %String @__nurl_clone_String(%String \(%r[0-9]*\))/\1insertvalue %String \2, i8* null, 7/;s/insertvalue %String \(%r[0-9]*\), i8\* null, 7/load %String, %String* %r10/'; done
ed1 a_lent_payload_released "$PAY" __nurl_fn.reads "validated 0," 's/^  ret i64 %r15/  call void @__nurl_fn.drop__String(%String %r13)\n&/'
ed1 a_payload_of_a_result_taken_twice "$PAY" __nurl_fn.made "validated 0," 's/^  ret i64 %r11/  %zq = extractvalue { i1, %String } %r0, 1\n  %zr = call i64 @__nurl_fn.eat(%String %zq)\n&/'
ed1 a_payload_of_a_result_taken_beside_a_release_of_the_whole "$PAY" __nurl_fn.made "validated 0," 's/^  ret i64 %r11/  call void @__dropifv___opt.String(i1 true, { i1, %String } %r0)\n&/'
ed1 a_value_released_twice_by_its_destructor_s_body "$PAY" __nurl_fn.drop__W "validated 0," 's/^  ret void/  call void @__nurl_fn.drop_glue__W(%W %r4)\n&/'
ed1 a_value_not_released_by_its_destructor_s_body "$PAY" __nurl_fn.drop__W "validated 0," '/@__nurl_fn.drop_glue__W(/d'
ed1 a_parameter_s_slot_given_a_fresh_value_between "$PAY" "$PCL" "validated 0," 's/^  \(%r[0-9]*\) = load %E, ptr \(%r[0-9]*\)$/&\n  %zs = call %String @__nurl_fn.string_new()\n  %zp = extractvalue %String %zs, 0\n  %zi = ptrtoint ptr %zp to i64\n  %ze = insertvalue %E zeroinitializer, i64 %zi, 1\n  store %E %ze, %E* \2/'
# (AGORA-1946) A destructor nurlc writes owns each part of its value that owns
# something, and releases each once: a release left out, written twice, or of
# another part in its place, an arm that releases nothing, a stage with a part
# missing, one more or run twice, the parts after a destructor that may panic in no
# journal, or in it beside the one released. What it releases a part by is that
# part's own: elements no one releases, or another type's, have no answer.
DES="$D/destructors_nurlc_writes.nu"
OK1="validated 1, unsupported 0, mismatch 0"; NOA="validated 0, unsupported 1, mismatch 0"
GP=__nurl_fn.
gl1() {  # gl1 <what> <function edited> <function asked> <the last line's start> <sed on the first>
  "$NURLC" "$DES" > "$TMP/gl.ll" && "$NURLC" --emit-core "$DES" > "$TMP/gl.core" || { echo "FAIL: $1: not compiled"; fail=1; return; }
  sed "/^define .*@${GP}$2(/,/^}/{ $5 }" "$TMP/gl.ll" > "$TMP/gl_e.ll"
  if [ -n "$5" ] && cmp -s "$TMP/gl.ll" "$TMP/gl_e.ll"; then echo "FAIL: $1: the edit did not apply"; fail=1; return; fi
  if [ "$4" = "$OK1" ]; then
    if vok "${GP}$3" "$TMP/gl_e.ll" --sums "$TMP/gl.core" --journal --core "$TMP/gl.core" --nurlc "$NURLC" --fn "${GP}$3"; then echo "ok: $1"; else echo "FAIL: $1"; fail=1; fi
    return
  fi
  case "$("$NURL_CERT" tv "$TMP/gl_e.ll" --sums "$TMP/gl.core" --journal --core "$TMP/gl.core" --nurlc "$NURLC" --fn "${GP}$3" | tail -1)" in
    "$4"*) echo "ok: $1" ;;
    *) echo "FAIL: $1"; fail=1 ;;
  esac
}
VD='call void @nurl_vec_drop(i8\* '
for f in drop__Pair drop_ptr__Pair drop__Held drop__Held.from0 drop__Held.from1 drop__Staged drop__Staged.from1 drop____opt.Pair drop____opt.String.Pair drop____opt.sl..String drop__Vec__Pair drop__String drop__Large drop__Large.from0 drop__Wide drop__Vec__Bomb drop__Bombs.from0; do gl1 "destructor_${f}" "$f" "$f" "$OK1" ""; done
gl1 a_field_never_released drop__Pair drop__Pair "$MIS" "/$VD%d1,/d"
gl1 a_vec_field_never_released drop__Pair drop__Pair "$MIS" "/$VD%d3,/d"
gl1 a_destructor_emptied drop__Pair drop__Pair "$MIS" '/^  [%c]/d'
gl1 a_field_released_twice drop__Pair drop__Pair "$MIS" "s/^  $VD%d1,.*/&\n&/"
gl1 a_field_released_in_place_of_another drop__Pair drop__Pair "$MIS" "s/^  $VD%d3,.*/  ${VD}%d1, ptr null, i64 1)/"
gl1 a_vec_whose_elements_nobody_releases drop__Pair drop__Pair "$NOA" "s/ptr @__nurl_fn.drop_ptr__String, i64 %d5/ptr null, i64 1/"
gl1 a_vec_whose_elements_go_to_another_type_s_destructor drop__Pair drop__Pair "$NOA" "s/drop_ptr__String/drop_ptr__Pair/"
gl1 a_vec_whose_elements_have_another_size drop__Pair drop__Pair "$NOA" "s/getelementptr %String, %String\*/getelementptr %Pair, %Pair*/"
gl1 a_destructor_that_calls_itself drop__Pair drop__Pair "$NOA" '/^  [%c]/d;s/^  ret void/  call void @__nurl_fn.drop__Pair(%Pair %v)\n&/'
gl1 an_option_element_s_destructor_emptied drop_ptr__w__opt.String drop_ptr__w__opt.String "$NOA" '/^  [%c]/d'
gl1 a_destructor_that_hands_on_to_a_function_that_borrows drop__Pair drop__Pair "$NOA" '/^  [%c]/d;s/^  ret void/  call void @__nurl_fn.Pair_drop(%Pair %v)\n&/'
gl1 a_destructor_with_another_parameter_name_emptied drop__Pair drop__Pair "$NOA" 's/%Pair %v)/%Pair %q)/;/^  [%c]/d'
gl1 a_destructor_with_the_name_of_an_address_emptied drop__Pair drop__Pair "$NOA" 's/%Pair %v)/%Pair %p)/;/^  [%c]/d'
gl1 a_text_s_destructor_with_another_parameter_name_emptied drop__String drop__String "$NOA" 's/%String %v)/%String %q)/;/^  [%c]/d'
gl1 a_stage_with_another_parameter_name_emptied drop__Held.from1 drop__Held.from1 "$NOA" 's/%p)/%q)/;/^  [%c]/d'
gl1 an_arm_that_reads_what_the_other_stored drop____opt.String.Pair drop____opt.String.Pair "$NOA" 's/^entry:/&\n  %zp = alloca %__opt.String.Pair/;s/^d:/&\n  store %__opt.String.Pair %v, ptr %zp/;s/^  %q = extractvalue \(%[^ ]*\) %v, 2/  %zv = load \1, ptr %zp\n  %q = extractvalue \1 %zv, 2/'
# …nor does the shape of `drop__Pair` make a borrowing `Pair_drop` take what a caller owes
if "$NURLC" "$DES" > "$TMP/gl.ll" && "$NURLC" --emit-core "$DES" > "$TMP/gl.core"; then
  sed '/^define .*@__nurl_fn.drop__Pair(/,/^}/{/^  [%c]/d;s/^  ret void/  call void @__nurl_fn.Pair_drop(%Pair %v)\n&/};/^define .*@__nurl_fn.shown(/,/^}/{/@__dropif_Pair(/d}' "$TMP/gl.ll" > "$TMP/gl_h.ll"
  vok __nurl_fn.shown "$TMP/gl.ll" --sums "$TMP/gl.core" --journal --core "$TMP/gl.core" --nurlc "$NURLC" --fn __nurl_fn.shown || { echo "FAIL: shown, as compiled"; fail=1; }
  case "$("$NURL_CERT" tv "$TMP/gl_h.ll" --sums "$TMP/gl.core" --journal --core "$TMP/gl.core" --nurlc "$NURLC" --fn __nurl_fn.shown | tail -1)" in
    "validated 0, unsupported 1, mismatch 0"*|"validated 0, unsupported 0, mismatch 1"*) echo "ok: a_caller_whose_value_a_borrowing_method_is_given" ;;
    *) echo "FAIL: a_caller_whose_value_a_borrowing_method_is_given"; fail=1 ;;
  esac
fi
# …nor is another type's destructor an element's own because it loads one first: `drop__Pair`
# hands the texts of its Vec to `drop_ptr__Pair`, which reads a text and then a Pair
if "$NURLC" "$DES" > "$TMP/gl.ll" && "$NURLC" --emit-core "$DES" > "$TMP/gl.core"; then
  sed '/^define .*@__nurl_fn.drop__Pair(/,/^}/s/@__nurl_fn.drop_ptr__String/@__nurl_fn.drop_ptr__Pair/;/^define .*@__nurl_fn.drop_ptr__Pair(/,/^}/s/^entry:/&\n  %z = load %String, ptr %p/' "$TMP/gl.ll" > "$TMP/gl_h.ll"
  case "$("$NURL_CERT" tv "$TMP/gl_h.ll" --sums "$TMP/gl.core" --journal --core "$TMP/gl.core" --nurlc "$NURLC" --fn __nurl_fn.drop__Pair | tail -1)" in
    "$NOA"*) echo "ok: a_vec_s_elements_given_to_another_type_s_destructor" ;;
    *) echo "FAIL: a_vec_s_elements_given_to_another_type_s_destructor"; fail=1 ;;
  esac
fi
gl1 an_element_never_released drop_ptr__Pair drop_ptr__Pair "$MIS" "/@__nurl_fn.drop__Pair(/d"
gl1 an_element_s_destructor_emptied drop_ptr__Pair drop_ptr__Pair "$MIS" "/^  [%c]/d"
gl1 an_element_released_twice drop_ptr__Pair drop_ptr__Pair "$MIS" "s/^  call void @__nurl_fn.drop__Pair(.*/&\n&/"
gl1 an_arm_that_releases_nothing drop____opt.String.Pair drop____opt.String.Pair "$MIS" "/@__nurl_fn.drop__Pair(/d"
gl1 an_arm_that_releases_the_other_arm_s_part drop____opt.String.Pair drop____opt.String.Pair "$MIS" "s/%q = extractvalue \(%[^ ]*\) %v, 2/%q0 = extractvalue \1 %v, 1/;s/^  call void @__nurl_fn.drop__Pair(.*/  %q1 = extractvalue %String %q0, 0\n  ${VD}%q1, ptr null, i64 1)/"
gl1 an_option_whose_tag_is_never_asked drop____opt.String.Pair drop____opt.String.Pair "$MIS" '/^entry:/,/^x:/{/^x:/!{/^entry:/!d}};s/^x:/  br label %x\n&/'
gl1 an_option_s_destructor_emptied drop____opt.Pair drop____opt.Pair "$MIS" '/^entry:/!{/^define/!{/^  ret void/!{/^}/!d}}}'
gl1 a_slice_whose_elements_nobody_releases drop____opt.sl..String drop____opt.sl..String "$MIS" "/@__slice_drop__String(/d"
gl1 a_slice_whose_elements_are_released_twice drop____opt.sl..String drop____opt.sl..String "$MIS" 's/^  call void @__slice_drop__String(.*/&\n  %zd = bitcast %String* %d0 to i8*\n  call void @__slice_drop__String(i8* %zd, i64 %d2)/'
gl1 a_slice_whose_elements_are_released_once_its_memory_is_gone drop____opt.sl..String drop____opt.sl..String "$MIS" '/@__slice_drop__String(/{h;d};/@nurl_free(/{G}'
gl1 a_slice_whose_elements_are_released_before_and_after_its_memory drop____opt.sl..String drop____opt.sl..String "$MIS" '/@__slice_drop__String(/h;/@nurl_free(/{G}'
gl1 a_slice_whose_elements_are_released_on_one_arm_only drop____opt.sl..String drop____opt.sl..String "$NOA" 's/^  call void @__slice_drop__String(.*/  br i1 %t, label %za, label %zb\nza:\n&\n  br label %zb\nzb:/'
gl1 an_element_s_slice_walked_once_the_element_is_gone drop_ptr__Slices drop_ptr__Slices "$NOA" 's/^  call void @__nurl_fn.drop__Slices(.*/&\n  %z0 = extractvalue %Slices %d1, 1\n  %z1 = extractvalue { %String*, i64 } %z0, 0\n  %z2 = bitcast %String* %z1 to i8*\n  %z3 = extractvalue { %String*, i64 } %z0, 1\n  call void @__slice_drop__String(i8* %z2, i64 %z3)/'
gl1 a_slice_read_by_its_own_length drop__Slices drop__Slices "$OK1" 's/^  %d6 = /  %zl = extractvalue { i64*, i64 } %d0, 1\n&/'
gl1 a_slice_released_by_another_slice_s_length drop__Slices drop__Slices "$NOA" 's/^  %d6 = /  %zl = extractvalue { i64*, i64 } %d0, 1\n&/;s/i64 %d6)/i64 %zl)/'
gl1 a_slice_whose_memory_is_never_released drop____opt.sl..String drop____opt.sl..String "$MIS" "/@nurl_free(/d"
gl1 a_stage_that_leaves_a_part_out drop__Held.from1 drop__Held "$MIS" "/$VD%d2,/d"
gl1 a_staged_slice_whose_elements_nobody_releases drop__Staged.from1 drop__Staged "$NOA" "/@__slice_drop__String(/d"
gl1 a_staged_slice_whose_memory_is_never_released drop__Staged.from1 drop__Staged "$NOA" "/@nurl_free(/d"
gl1 another_type_s_stage_called drop__Held drop__Held "$NOA" "s/drop__Held.from0(i8/drop__Staged.from0(i8/"
gl1 another_type_s_stage_in_the_journal drop__Held.from0 drop__Held.from0 "$NOA" "/@nurl_journal_push_drop2(/s/drop__Held.from1/drop__Staged.from1/"
gl1 a_stage_that_runs_twice drop__Held drop__Held "$MIS" "s/^  call void @__nurl_fn.drop__Held.from0.*/&\n&/"
gl1 a_stage_entered_past_its_first_part drop__Held drop__Held "$MIS" "s/drop__Held.from0/drop__Held.from1/"
gl1 the_parts_left_in_no_journal_at_a_panic drop__Held.from0 drop__Held.from0 "$MIS" "/@nurl_journal_push_drop2(/d;/@nurl_journal_forget_slot(/d"
gl1 a_journal_entry_ended_at_another_address drop__Held.from0 drop__Held.from0 "$NOA" 's/^  %d0 = load .*/&\n  %z0 = alloca %Held\n  store %Held %d0, ptr %z0/;s/@nurl_journal_forget_slot(ptr %p)/@nurl_journal_forget_slot(ptr %z0)/'
gl1 a_journal_entry_never_ended drop__Held.from0 drop__Held.from0 "validated 0," "/@nurl_journal_forget_slot(/d"
gl1 a_stage_whose_own_panic_loses_a_part drop__Held.from0 drop__Held "$NOA" "/@nurl_journal_push_drop2(/d;/@nurl_journal_forget_slot(/d"
# …and a function lent a value releases no memory of it, by whatever name
gl1 a_lent_text_s_bytes_freed Pair_drop Pair_drop "$NOA" 's/^  call void @nurl_println(i8\* \(%r[0-9]*\))/&\n  call void @nurl_free(i8* \1)/'
gl1 a_stage_given_a_lent_text_s_bytes Pair_drop Pair_drop "$NOA" 's/^  call void @nurl_println(i8\* \(%r[0-9]*\))/&\n  call void @__nurl_fn.drop__Held.from1(i8* \1)/'
gl1 a_lent_field_released_in_place Pair_drop Pair_drop "$NOA" 's/^\(  %r[0-9]* = call i8\* @__nurl_fn.string_data(%String \)\(%r[0-9]*\))/  %zz = extractvalue %String \2, 0\n  call void @nurl_vec_drop(i8* %zz, ptr null, i64 1)\n&/'
gl1 a_lent_text_s_bytes_given_by_a_tier_freed Pair_drop Pair_drop "$NOA" 's/@__nurl_fn.string_data(/@__nurl_fn.string_data.base(/;s/^  call void @nurl_println(i8\* \(%r[0-9]*\))/&\n  call void @nurl_free(i8* \1)/'
gl1 a_lent_text_s_bytes_given_by_a_tier Pair_drop Pair_drop "$OK1" 's/@__nurl_fn.string_data(/@__nurl_fn.string_data.base(/'
gl1 a_vec_whose_elements_drop_may_panic_released_plainly drop__Vec__Bomb drop__Vec__Bomb "$NOA" 's/@nurl_vec_drop_dtor(/@nurl_vec_drop(/'
gl1 a_vec_field_whose_elements_drop_may_panic_released_plainly drop__Bombs.from0 drop__Bombs.from0 "$NOA" 's/@nurl_vec_drop_dtor(/@nurl_vec_drop(/'
gl1 a_stage_emptied_asked_by_itself drop__Held.from1 drop__Held.from1 "$NOA" '/^  [%c]/d'
gl1 a_large_value_with_another_parameter_name_emptied drop__Wide drop__Wide "$NOA" 's/%v\.bv)/%q)/;/^  [%c]/d'
gl1 a_vec_of_elements_whose_drop_may_panic_emptied drop__Vec__Bomb drop__Vec__Bomb "$NOA" 's/ %v)/ %p)/;/^  [%c]/d'
gl1 a_part_released_while_the_journal_holds_it drop__Held.from0 drop__Held.from0 "$NOA" 's/^  call void @__nurl_fn.drop__Bomb(.*/  %z1 = extractvalue %Held %d0, 1\n  %z2 = extractvalue %String %z1, 0\n  call void @nurl_vec_drop(i8* %z2, ptr null, i64 1)\n&/;/drop__Held.from1(i8/d;s/^  call void @nurl_journal_forget_slot(.*/&\n  %y1 = extractvalue %Held %d0, 2\n  %y2 = extractvalue %Vec__i64 %y1, 0\n  call void @nurl_vec_drop(i8* %y2, ptr null, i64 1)/'
gl1 a_released_part_put_in_the_journal drop__Held.from0 drop__Held.from0 "$NOA" '/@nurl_journal_push_drop2(/{h;d};/^  %d0 = load /{s/$/\n  %z1 = extractvalue %Held %d0, 1\n  %z2 = extractvalue %String %z1, 0\n  call void @nurl_vec_drop(i8* %z2, ptr null, i64 1)/;G};/drop__Held.from1(i8/d;s/^  call void @nurl_journal_forget_slot(.*/&\n  %y1 = extractvalue %Held %d0, 2\n  %y2 = extractvalue %Vec__i64 %y1, 0\n  call void @nurl_vec_drop(i8* %y2, ptr null, i64 1)/'
gl1 an_element_s_destructor_that_loads_another_type drop_ptr__Pair drop_ptr__Pair "$NOA" 's/%Pair/%Bomb/g;s/drop__Pair(/drop__Bomb(/'
GP=
gl1 a_slice_whose_helper_skips_an_element __slice_drop__String __nurl_fn.drop____opt.sl..String "$NOA" 's/\[ 0, %entry \]/[ 1, %entry ]/'
GP=__nurl_fn.
gl1 an_element_s_destructor_that_loads_a_number drop_ptr__Pair drop_ptr__Pair "$NOA" '/^  [%c]/d;s/^  ret void/  %q = bitcast i8* %p to i64*\n  %r = load i64, i64* %q\n&/'
gl1 a_destructor_of_the_whole_given_an_address drop__Pair drop__Pair "$NOA" 's/%Pair %v)/i8* %p)/;s/^  %d0 = /  %v = load %Pair, ptr %p\n&/;/^  %d[2-5] = /d;/i64 %d5)/d'
gl1 a_vec_whose_elements_function_releases_nothing drop_ptr__Pair drop__Vec__Pair "$NOA" '/@__nurl_fn.drop__Pair(/d'
gl1 a_vec_whose_elements_function_takes_a_value drop_ptr__Pair drop__Vec__Pair "$NOA" 's/(i8\* %p)/(%Pair %v)/;s/^entry:/&\n  %p = alloca %Pair\n  store %Pair %v, ptr %p/;s/^  %d0 = bitcast i8\* %p to %Pair\*$//;s/%Pair\* %d0/ptr %p/'
gl1 an_element_s_function_that_takes_a_value drop_ptr__Pair drop_ptr__Pair "$NOA" 's/(i8\* %p)/(%Pair %v)/;s/^entry:/&\n  %p = alloca %Pair\n  store %Pair %v, ptr %p/;s/^  %d0 = bitcast i8\* %p to %Pair\*$//;s/%Pair\* %d0/ptr %p/'
gl1 a_part_s_destructor_that_takes_an_address drop__Pair drop_ptr__Pair "$NOA" 's/(%Pair %v)/(i8* %v)/'
gl1 a_large_value_whose_stages_start_past_its_first_part drop__Large drop__Large "$MIS" "s/drop__Large.from0(i8/drop__Large.from1(i8/"
gl1 a_large_value_s_destructor_of_another_type drop__Large drop__Large "$NOA" 's/ptr byval(%Large)/ptr byval(%Wide)/'
GP=
gl1 helper___dropif_Large __dropif_Large __dropif_Large "$OK1" ""
gl1 a_flagged_drop_of_a_large_value_as_another_type __dropif_Large __dropif_Large "$NOA" 's/ptr byval(%Large)/ptr byval(%Wide)/'
gl1 a_flagged_drop_by_a_large_value_s_other_type __dropif_Large __dropif_Large "$NOA" 's/drop__Large(/drop__Wide(/'
GP=__nurl_fn.
gl1 a_large_value_never_released drop__Large drop__Large "$MIS" "/drop__Large.from0(/d"
gl1 a_large_value_read_from_past_its_start drop__Large drop__Large "$NOA" "s/%v.bv, i64 0/%v.bv, i64 8/"
gl1 a_large_value_whose_text_is_never_released drop__Wide drop__Wide "$MIS" "/$VD/d"
gl1 a_large_value_whose_text_is_released_twice drop__Wide drop__Wide "$MIS" "s/^  $VD.*/&\n&/"
gl1 a_stage_of_a_large_value_left_out drop__Large.from1 drop__Large "$MIS" "/$VD/d"
gl1 a_stage_not_read_whose_own_panic_loses_a_part drop__Held.from0 drop__Held "$NOA" "/@nurl_journal_push_drop2(/d;/@nurl_journal_forget_slot(/d;s/%p\\b/%q/g"
gl1 a_stage_that_leaves_its_part_out_asked_by_itself drop__Held.from1 drop__Held.from1 "$NOA" "0,/$VD/{/$VD/d}"
gl1 the_part_released_in_the_journal_at_its_panic drop__Held.from0 drop__Held.from0 "$MIS" "s/\(@nurl_journal_push_drop2(.*\)from1/\1from0/"
# (the helpers beside them: the frame nurlc writes, word for word, around such a body)
GP=
for f in __dropif_Pair __dropif_Slices __dropif___opt.Pair __dropifv_String __dropifv_sl..String __slice_drop__String __slice_drop__Vec__event __jglue_Bomb nurl_closure_drop; do gl1 "helper_${f}" "$f" "$f" "$OK1" ""; done
gl1 a_loop_that_skips_the_first_element __slice_drop__String __slice_drop__String "$NOA" 's/\[ 0, %entry \]/[ 1, %entry ]/'
gl1 a_loop_that_releases_every_other_element __slice_drop__String __slice_drop__String "$NOA" 's/add i64 %i, 1/add i64 %i, 2/'
gl1 a_loop_that_releases_one_element_over_and_over __slice_drop__String __slice_drop__String "$NOA" 's/%ep = getelementptr %String, %String\* %b, i64 %i/%ep = getelementptr %String, %String* %b, i64 0/'
gl1 a_loop_that_releases_none __slice_drop__String __slice_drop__String "validated 0," "/$VD/d"
gl1 a_loop_that_releases_each_twice __slice_drop__String __slice_drop__String "validated 0," "s/^  $VD.*/&\n&/"
gl1 a_drop_flag_read_the_other_way_round __dropif_Pair __dropif_Pair "$NOA" 's/label %d, label %x/label %x, label %d/'
gl1 a_drop_flag_not_asked __dropif_Pair __dropif_Pair "$NOA" 's/br i1 %c, label %d, label %x/br label %d/'
gl1 a_flagged_drop_that_releases_nothing __dropif_Pair __dropif_Pair "validated 0," '/drop__Pair(/d'
gl1 a_flagged_drop_that_releases_twice __dropif_Pair __dropif_Pair "validated 0," 's/^  call void @__nurl_fn.drop__Pair(.*/&\n&/'
gl1 a_flagged_drop_of_another_type __dropif_Pair __dropif_Pair "validated 0," 's/@__nurl_fn.drop__Pair(/@__nurl_fn.drop__Slices(/'
gl1 a_flagged_drop_that_reads_a_slice_as_one_of_numbers __dropifv_sl..String __dropifv_sl..String "$NOA" 's/%String\*/i64*/g; /@__slice_drop__String(/d'
gl1 a_flagged_drop_that_reads_an_option_as_another __dropif___opt.Pair __dropif___opt.Pair "$NOA" 's/%__opt.Pair/%__opt.String/g; s/drop____opt.Pair/drop____opt.String/'
gl1 a_loop_over_elements_whose_drop_may_panic __slice_drop__Bomb __slice_drop__Bomb "$NOA" '/^  [%cr]/d;s/^entry:/&\n  %b = bitcast i8* %p to %Bomb*\n  br label %h\nh:\n  %i = phi i64 [ 0, %entry ], [ %i2, %l ]\n  %c = icmp slt i64 %i, %n\n  br i1 %c, label %l, label %x\nl:\n  %ep = getelementptr %Bomb, %Bomb* %b, i64 %i\n  %ev = load %Bomb, %Bomb* %ep\n  call void @__nurl_fn.drop__Bomb(%Bomb %ev)\n  %i2 = add i64 %i, 1\n  br label %h\nx:\n  ret void/'
gl1 a_runtime_loop_given_another_type_s_release __slice_drop__Bomb __slice_drop__Bomb "$NOA" 's/@__elem_drop__Bomb/@__elem_drop__Held/'
gl1 a_runtime_loop_with_another_type_s_size __slice_drop__Bomb __slice_drop__Bomb "$NOA" 's/getelementptr %Bomb,/getelementptr %Held,/'
gl1 the_elements_of_a_released_slice_left __dropifv_sl..String __dropifv_sl..String "validated 0," '/@__slice_drop__String(/d'
gl1 the_glue_of_another_type_in_the_journal __jglue_Bomb __jglue_Bomb "$NOA" 's/@__nurl_fn.drop_glue__Bomb(/@__nurl_fn.drop_glue__Pair(/'
gl1 a_closure_drop_that_drops_nothing nurl_closure_drop nurl_closure_drop "$NOA" '/@nurl_closure_drop_nonnull(/d'
GP=__nurl_fn.
# (a part taken out of a result a second time, once the first is released)
# (`made` takes a payload of its own; the edits, one out of another result)
AGN='s/^entry:/&\n  %zs = alloca %String\n  %zt = alloca %String/;s/^  ret i64 %r11/  %zc = call { i1, %String } @__nurl_fn.mk(i64 1)\n  %zq = extractvalue { i1, %String } %zc, 1\n  store %String %zq, %String* %zs\n  call void @__dropif_String(i1 true, ptr %zs)\nMORE&/'
ed1 a_payload_of_a_result_released_once "$PAY" __nurl_fn.made "validated 1, unsupported 0, mismatch 0" "${AGN/MORE/}"
TWI='  %zu = extractvalue { i1, %String } %zc, 1\n  store %String %zu, %String* %zt\n  call void @__dropif_String(i1 true, ptr %zt)\n'
ed1 a_payload_of_a_result_released_then_taken_again "$PAY" __nurl_fn.made "validated 0," "${AGN/MORE/$TWI}"
# (…nor one part of two that own something, the other left with nobody)
ed1 a_part_of_a_result_with_another_owning_part "$PAY" __nurl_fn.made "validated 0," 's/^entry:/&\n  %zs = alloca %String/;s/^  ret i64 %r11/  %zc = call %Two @__nurl_fn.two(i64 1)\n  %zq = extractvalue %Two %zc, 0\n  store %String %zq, %String* %zs\n  call void @__dropif_String(i1 true, ptr %zs)\n&/'
# (AGORA-1943) A field read in place is a view of the value it is read out of, and so
# is a part of that field, or of the whole: used past the value's release, or written
# over by a constant, there is no answer
FLD="$D/field_read_in_place.nu"
for f in f g; do ed1 "a_field_read_in_place_in_${f}" "$FLD" "__nurl_fn.$f" "validated 1, unsupported 0, mismatch 0" ""; done
LK='call i64 @__nurl_fn.look(%String'
ed1 a_field_used_past_its_value_s_release "$FLD" __nurl_fn.f "validated 0," 's/^  ret i64 %r28/  %zz = '"$LK"' %r11)\n&/'
ed1 a_field_used_past_the_hand_over_of_its_value "$FLD" __nurl_fn.g "validated 0," 's/^  %r23 = add/  %zz = '"$LK"' %r11)\n&/'
ed1 a_part_of_a_field_used_past_its_value_s_release "$FLD" __nurl_fn.f "validated 0," 's/^  %r18 = call/  %ze = extractvalue %String %r11, 0\n&/;s/^  ret i64 %r28/  %zz = call i64 @nurl_vec_len(i8* %ze)\n&/'
ed1 a_part_of_the_whole_used_past_its_release "$FLD" __nurl_fn.f "validated 0," 's/^  %r18 = call/  %zw = load %W, ptr %r8\n  %zf = extractvalue %W %zw, 0\n&/;s/^  ret i64 %r28/  %zz = '"$LK"' %zf)\n&/'
# (…a word made of it beside, or not)
for w in '' '  %zi = ptrtoint i8* %ze to i64\n'; do
  ed1 "a_field_s_block_used_past_its_value_s_release${w:+_and_made_a_word}" "$FLD" __nurl_fn.f "validated 0," 's/^  %r18 = call/  %zp = getelementptr %W, ptr %r8, i32 0, i32 0, i32 0\n  %ze = load i8*, ptr %zp\n'"$w"'&/;s/^  ret i64 %r28/  %zz = call i64 @nurl_vec_len(i8* %ze)\n&/'
done
# (…or used through the word alone)
ed1 a_field_s_block_used_through_a_word_past_its_value_s_release "$FLD" __nurl_fn.f "validated 0," 's/^  %r18 = call/  %zp = getelementptr %W, ptr %r8, i32 0, i32 0, i32 0\n  %ze = load i8*, ptr %zp\n  %zi = ptrtoint i8* %ze to i64\n&/;s/^  ret i64 %r28/  %zq = inttoptr i64 %zi to i8*\n  %zz = call i64 @nurl_vec_len(i8* %zq)\n&/'
# (…read by the slot's address as another type's, through a join, or bound to a name)
ed1 a_field_read_through_a_cast_used_past_its_value_s_release "$FLD" __nurl_fn.f "validated 0," 's/^  %r18 = call/  %zp = bitcast %W* %r8 to %String*\n  %zf = load %String, %String* %zp\n&/;s/^  ret i64 %r28/  %zz = '"$LK"' %zf)\n&/'
ed1 a_field_chosen_at_run_time_used_past_its_value_s_release "$FLD" __nurl_fn.f "validated 0," 's/^  %r18 = call/  %zi = icmp sgt i64 %.n, 9\n  %zf = select i1 %zi, %String %r11, %String zeroinitializer\n&/;s/^  ret i64 %r28/  %zz = '"$LK"' %zf)\n&/'
ed1 a_field_s_name_used_past_its_value_s_release "$FLD" __nurl_fn.f "validated 0," 's/^entry:/&\n  %zs = alloca %String/;s/^  %r18 = call/  store %String %r11, %String* %zs\n&/;s/^  ret i64 %r28/  %zf = load %String, %String* %zs\n  %zz = '"$LK"' %zf)\n&/'
for f in f:%r20 g:%r21; do ed1 "a_field_written_over_in_${f%:*}" "$FLD" "__nurl_fn.${f%:*}" "validated 0," 's/^  '"${f#*:}"' = /  store %String zeroinitializer, ptr %r10\n&/'; done
# (AGORA-1952) An enum's drop asks its tag once for each variant that owns something,
# and releases each payload of it once, its box beside it: a variant never asked, or
# asked for another's number, a payload or a box never released, or twice, a box freed
# where nothing journals it at a panic, a payload after one that may panic in no journal,
# or in it once it is gone, another type's destructor. And a trait object's
DES="$D/enum_and_trait_object_destructors.nu"
for f in drop__Ev drop__Ev.v4.from1 drop__Seal drop__Mix drop__Mix.v1.from1 drop__Lane drop__dyn.Show; do gl1 "destructor_${f}" "$f" "$f" "$OK1" ""; done
gl1 a_variant_never_asked drop__Ev drop__Ev "$MIS" '/^  %d8 = /,/^Ln3:/{/^  %d8 = /s/.*/  br label %Ln3/;/^  br label %Ln3$/!{/^Ln3:/!d}};/^drop_done_12:/,/^Ln3:/{/^Ln3:/!d}'
gl1 a_variant_asked_twice drop__Ev drop__Ev "$NOA" 's/\(%d8 = icmp eq i64 %dtag\), 3/\1, 2/'
gl1 a_payload_s_memory_never_released drop__Ev drop__Ev "$MIS" "/$VD%d2,/d"
gl1 a_payload_s_memory_released_twice drop__Ev drop__Ev "$MIS" "s/^  $VD%d2,.*/&\n&/"
gl1 a_handle_never_released drop__Ev drop__Ev "$MIS" "/@__nurl_fn.Rc_drop__i64(/d"
gl1 a_boxed_value_never_released drop__Ev drop__Ev "$MIS" "/@__nurl_fn.drop__Pair(/d"
gl1 a_box_never_freed drop__Ev drop__Ev "$MIS" '/@nurl_free(i8\* %d10)/d'
gl1 a_box_freed_twice drop__Ev drop__Ev "$MIS" 's/^  call void @nurl_free(i8\* %d10)/&\n&/'
gl1 a_box_freed_in_place_of_another drop__Ev drop__Ev "$NOA" 's/@nurl_free(i8\* %d10)/@nurl_free(i8* %d2)/'
gl1 a_boxed_value_read_once_its_box_is_gone drop__Ev drop__Ev "$MIS" '/^  %d13 = load/{h;d};/@__nurl_fn.drop__Pair(/{H;d};/@nurl_free(i8\* %d10)/{G}'
gl1 a_handle_made_of_another_field drop__Ev drop__Ev "$NOA" 's/\(insertvalue %Rc__i64 zeroinitializer, i8\* %d5\), 0/\1, 1/'
gl1 a_tag_test_some_values_miss drop__Ev drop__Ev "$NOA" 's/^  br i1 %d3, label %Ld2, label %Ln2/  br i1 %d3, label %Ld2, label %Ln3/'
gl1 a_boxed_slice_whose_elements_nobody_releases drop__Ev drop__Ev "$MIS" '/@__slice_drop__String(/d'
gl1 a_boxed_slice_whose_elements_go_once_its_memory_is_gone drop__Ev drop__Ev "$MIS" '/@__slice_drop__String(/{h;d};/@nurl_free(i8\* %d33)/{G}'
gl1 a_boxed_slice_whose_memory_is_never_released drop__Ev drop__Ev "$MIS" '/@nurl_free(i8\* %d33)/d'
gl1 a_payload_s_journal_entry_ended_at_another_address drop__Ev drop__Ev "$NOA" 's/^  %es = alloca .*/&\n  %z0 = alloca %Ev\n  store %Ev %v, ptr %z0/;s/@nurl_journal_forget_slot(ptr %es)/@nurl_journal_forget_slot(ptr %z0)/'
gl1 a_box_in_no_journal_at_a_panic drop__Ev drop__Ev "$MIS" '/@nurl_journal_push(i8\*/d'
gl1 the_payload_after_it_in_no_journal_at_a_panic drop__Ev drop__Ev "$MIS" '/@nurl_journal_push_drop2(/d;/@nurl_journal_forget_slot(/d'
gl1 the_payload_after_it_left_out drop__Ev drop__Ev "$MIS" '/@__nurl_fn.drop__Ev.v4.from1(i8/d'
gl1 the_payload_after_it_released_twice drop__Ev drop__Ev "$MIS" 's/^  call void @__nurl_fn.drop__Ev.v4.from1(i8.*/&\n&/'
gl1 a_stage_that_releases_nothing drop__Ev.v4.from1 drop__Ev "$MIS" "/$VD/d"
gl1 a_payload_released_and_then_journaled drop__Ev drop__Ev "$NOA" '/@__nurl_fn.drop__Ev.v4.from1(i8/d;s/^  call void @nurl_journal_push_drop2(.*/  call void @__nurl_fn.drop__Ev.v4.from1(i8* %es)\n&/'
gl1 a_value_spilled_in_one_variant_s_blocks drop__Ev drop__Ev "$NOA" '/^  store %Ev %v, ptr %es/d;s/^Ld4:/&\n  store %Ev %v, ptr %es/'
gl1 a_payload_s_vec_whose_elements_function_releases_nothing drop_ptr__String drop__Ev "$NOA" "/$VD/d"
"$NURLC" "$DES" | sed '/@__nurl_fn.drop__Ev(/,/^}/s/ptr @__nurl_fn.drop_ptr__String/ptr  @__nurl_fn.drop_ptr__String/' > "$TMP/sp.ll"
sed "/^define .*@__nurl_fn.drop_ptr__String(/,/^}/{ /$VD/d }" "$TMP/sp.ll" > "$TMP/sp_e.ll"
case "$("$NURL_CERT" tv "$TMP/sp_e.ll" --sums "$TMP/gl.core" --journal --core "$TMP/gl.core" --nurlc "$NURLC" --fn __nurl_fn.drop__Ev | tail -1)" in
  "$NOA"*) echo "ok: a_payload_s_vec_whose_elements_function_releases_nothing, two spaces before its name" ;;
  *) echo "FAIL: a_payload_s_vec_whose_elements_function_releases_nothing, two spaces before its name"; fail=1 ;;
esac
GP=
gl1 a_payload_s_slice_whose_helper_releases_nothing __slice_drop__String __nurl_fn.drop__Ev "$NOA" "/$VD/d"
GP=__nurl_fn.
# (two payloads each under a test of its own in one function, as nurlc writes them in two:
# the way past the first's goes to the second's, or it is not told that this one is there)
TWO='s/^  call void @__nurl_fn.drop__Twin.v1.from1(i8.*/  %q2 = extractvalue %Twin %d1, 2\n  %q3 = inttoptr i64 %q2 to i8*\n  %q4 = icmp ne i64 %q2, 0\n  br i1 %q4, label %ql, label %qd\nql:\n  %q5 = insertvalue %Rc__i64 zeroinitializer, i8* %q3, 0\n  call void @__nurl_fn.Rc_drop__i64(%Rc__i64 %q5)\n  br label %qd\nqd:/'
gl1 two_payloads_each_under_a_test drop__Twin drop__Twin "$OK1" "$TWO"
gl1 a_payload_s_test_that_one_way_goes_past drop__Twin drop__Twin "$NOA" "$TWO"';s/^  br i1 %d4, label %drop_hlive_5, label %drop_hdone_5/  br i1 %d4, label %drop_hlive_5, label %qd/'
for f in drop__Seal drop__Lane drop__Mix.v1.from1; do gl1 "a_box_read_with_no_test_in_${f}" "$f" "$f" "$NOA" 's/^  br i1 %d[0-9]*, \(label %drop_live_[0-9]*\), .*/  br \1/'; done
gl1 a_vector_s_box_never_freed drop__Lane drop__Lane "$MIS" '/@nurl_free(/d'
gl1 a_box_read_where_its_word_is_none drop__Lane drop__Lane "$NOA" 's/^  br i1 %d3, .*/  br i1 %d3, label %drop_live_4, label %zn/;s/^drop_done_4:/zn:\n  %zd = bitcast i8* %d2 to <4 x i64>*\n  %ze = load <4 x i64>, <4 x i64>* %zd, align 16\n  br label %drop_done_4\n&/'
gl1 a_box_s_test_turned_round drop__Lane drop__Lane "$NOA" 's/^  br i1 %d3, .*/  br i1 %d3, label %drop_done_4, label %drop_live_4/'
gl1 a_box_of_plain_words_never_freed drop__Mix.v1.from1 drop__Mix "validated 0," '/@nurl_free(/d'
gl1 a_box_of_plain_words_freed_twice drop__Mix drop__Mix "$MIS" 's/^  call void @__nurl_fn.drop__Mix.v1.from1(i8.*/&\n&/'
gl1 a_one_pointer_payload_s_box_never_freed drop__Seal drop__Seal "$MIS" '/@nurl_free(/d'
gl1 a_one_pointer_payload_never_released drop__Seal drop__Seal "$MIS" '/@__nurl_fn.drop__Own(/d'
# (a stage's registers are its own: here one has the name of its caller's test, made before
# the call and read after it)
"$NURLC" "$DES" > "$TMP/sr0.ll" && "$NURLC" --emit-core "$DES" > "$TMP/sr.core"
sed '/^define .*fn.drop__Ev.v4.from1(/,/^}/s/%d1\b/%d21/g;/^define .*fn.drop__Ev(/,/^}/{/^  %d21 = /d;s/^  call void @__nurl_fn.drop__Ev.v4.from1(i8.*/  %d21 = icmp eq i64 %dtag, 5\n&/}' "$TMP/sr0.ll" > "$TMP/sr.ll"
if [ "$(diff "$TMP/sr0.ll" "$TMP/sr.ll" | grep -c '^>')" = 3 ] && vok __nurl_fn.drop__Ev "$TMP/sr.ll" --sums "$TMP/sr.core" --journal --core "$TMP/sr.core" --nurlc "$NURLC" --fn __nurl_fn.drop__Ev; then echo "ok: a_stage_s_register_named_as_its_caller_s"
else echo "FAIL: a_stage_s_register_named_as_its_caller_s"; fail=1; fi
gl1 a_trait_object_s_box_never_freed drop__dyn.Show drop__dyn.Show "$NOA" '/@nurl_free(/d'
gl1 a_trait_object_s_box_in_the_journal drop__dyn.Show drop__dyn.Show "$OK1" 's/^  call void %f(.*/  call void @nurl_journal_push(i8* %data)\n&/'
gl1 a_trait_object_s_box_in_the_journal_twice drop__dyn.Show drop__dyn.Show "$NOA" 's/^  call void %f(.*/  call void @nurl_journal_push(i8* %data)\n  call void @nurl_journal_push(i8* %data)\n&/'
gl1 a_trait_object_s_box_in_the_journal_too_late drop__dyn.Show drop__dyn.Show "$NOA" 's/^  call void %f(.*/&\n  call void @nurl_journal_push(i8* %data)/'
gl1 a_trait_object_s_value_never_released drop__dyn.Show drop__dyn.Show "$NOA" '/call void %f(/d'
# (AGORA-1962) A slot that holds a field of a borrowed value, or an element a call lends
# out of one, is a view of it: used past the value's release, handed to a function that
# takes it, released itself, or handed back as the function's own, there is no answer
VWS="$D/views_out_of_a_borrowed_value.nu"; ONE="validated 1, unsupported 0, mismatch 0"
for f in field element chosen; do ed1 "a_view_out_of_a_borrowed_value_in_${f}" "$VWS" "__nurl_fn.$f" "$ONE" ""; done
for w in %r52:an_element %r58:a_field; do
  ed1 "${w#*:}_used_past_its_owner_s_release" "$VWS" __nurl_fn.chosen "validated 0," 's/^  ret i64 %r75/  %zv = load %String, %String* '"${w%:*}"'\n  %zz = call i64 @__nurl_fn.len(%String %zv)\n&/'
  ed1 "${w#*:}_released_beside_its_owner" "$VWS" __nurl_fn.chosen "validated 0," 's/^  ret i64 %r75/  %zv = load %String, %String* '"${w%:*}"'\n  call void @__nurl_fn.drop__String(%String %zv)\n&/'
  ed1 "${w#*:}_handed_to_a_function_that_takes_it" "$VWS" __nurl_fn.chosen "validated 0," 's/^  %r74 = /  %zv = load %String, %String* '"${w%:*}"'\n  %zz = call i64 @__nurl_fn.eat(%String %zv)\n&/'
done
ed1 a_parameter_s_field_handed_to_a_function_that_takes_it "$VWS" __nurl_fn.field "validated 0," 's/^  %r18 = /  %zz = call i64 @__nurl_fn.eat(%String %r7)\n&/'
ed1 a_parameter_s_field_released "$VWS" __nurl_fn.field "validated 0," 's/^  ret i64 /  call void @__nurl_fn.drop__String(%String %r7)\n&/'
ed1 a_parameter_s_element_released "$VWS" __nurl_fn.element "validated 0," 's/^  ret i64 /  %zv = load %String, %String* %r19\n  call void @__nurl_fn.drop__String(%String %zv)\n&/'
# (a view of either of two parameters: each is one the summary says the result lends,
# whichever way round the branch that chooses goes)
for f in of_two of_chosen more; do ed1 "a_result_joined_of_two_in_${f}" "$VWS" "__nurl_fn.$f" "$ONE" ""; done
lends1() {  # lends1 <function> <the one parameter its summary lends> <its lkind> <sed on it>
  "$NURLC" "$VWS" > "$TMP/l1.ll" && "$NURLC" --emit-core "$VWS" > "$TMP/l1.core" || { echo "FAIL: $1 lends only $2: not compiled"; fail=1; return; }
  sed "/^sum\t$1\t/ { s/=0 1\t/=$2\t/g; s/lkind=220/lkind=$3/ }" "$TMP/l1.core" > "$TMP/l1_e.core"
  cmp -s "$TMP/l1.core" "$TMP/l1_e.core" && { echo "FAIL: $1 lends only $2: the edit did not apply"; fail=1; return; }
  sed "/^define .*@__nurl_fn.$1(/,/^}/{ $4 }" "$TMP/l1.ll" > "$TMP/l1_e.ll"
  if [ -n "$4" ] && cmp -s "$TMP/l1.ll" "$TMP/l1_e.ll"; then echo "FAIL: $1 lends only $2: the edit did not apply"; fail=1; return; fi
  case "$("$NURL_CERT" tv "$TMP/l1_e.ll" --sums "$TMP/l1_e.core" --fn "__nurl_fn.$1" | tail -1)" in
    "validated 0, unsupported 1, mismatch 0"*) echo "ok: $1 lends only $2${4:+ (its branch turned round)}: no answer" ;;
    *) echo "FAIL: $1 lends only $2"; fail=1 ;;
  esac
}
for l in 0:200 1:020; do
  lends1 of_two "${l%%:*}" "${l#*:}" ""
  lends1 of_chosen "${l%%:*}" "${l#*:}" ""
  lends1 of_chosen "${l%%:*}" "${l#*:}" 's/^  br i1 \(%r[0-9]*\), label %\([a-z_0-9]*\), label %\([a-z_0-9]*\)/  br i1 \1, label %\3, label %\2/'
done
# (AGORA-2006) A value the function owns, or its pointer, put in the heap and freed out of it,
# and released where it was too; a word of the heap freed that was read before is none of it
OWM="$D/part_of_an_owned_value_in_other_memory.nu"
for f in eat own; do
  ed1 "a_value_of_its_own_in_${f}" "$OWM" "__nurl_fn.$f" "$ONE" ""
  owm1() { ed1 "$1_in_${f}" "$OWM" "__nurl_fn.$f" "${3:-validated 0,}" 's/^  %r[0-9]* = call i64 @__nurl_fn.string_len(%String \(%r[0-9]*\))/&\n  %zh = call i8* @nurl_alloc(i64 8)\n'"$2"'\n  call void @nurl_free(i8* %zh)/'; }
  owm1 its_pointer_freed_out_of_a_block '  %zb = extractvalue %String \1, 0\n  store i8* %zb, ptr %zh\n  %zl = load i8*, ptr %zh\n  call void @nurl_free(i8* %zl)'
  owm1 its_value_freed_out_of_a_block '  store %String \1, ptr %zh\n  %zl = load i8*, ptr %zh\n  call void @nurl_free(i8* %zl)'
  owm1 its_value_freed_in_a_part_out_of_a_block '  store %String \1, ptr %zh\n  %zv = load %String, ptr %zh\n  %zl = extractvalue %String %zv, 0\n  call void @nurl_free(i8* %zl)'
  owm1 an_old_word_freed_out_of_a_block '  %zl = load i8*, ptr %zh\n  %zb = extractvalue %String \1, 0\n  store i8* %zb, ptr %zh\n  call void @nurl_free(i8* %zl)' "$ONE"
done
ed1 a_fresh_value_in_a_slot_and_in_a_block "$OWM" __nurl_fn.own "validated 0," 's/^  store %String \(%r[0-9]*\), %String\* .*/&\n  %zh = call i8* @nurl_alloc(i64 8)\n  store %String \1, ptr %zh\n  %zl = load i8*, ptr %zh\n  call void @nurl_free(i8* %zl)\n  call void @nurl_free(i8* %zh)/'
# (AGORA-1990) A value handed over in an enum's word: its flag left up (released as well),
# released beside the enum, put into two words, or into none with its flag down
EWD="$D/values_in_an_enums_word.nu"
for f in words local fresh two temp; do ed1 "a_value_in_an_enum_s_word_in_${f}" "$EWD" "__nurl_fn.$f" "$ONE" ""; done
ed1 a_value_in_an_enum_s_word_with_its_flag_up_in_words "$EWD" __nurl_fn.words "$MIS" '/^  store i1 0, i1\* %r2/d'
ed1 a_value_in_an_enum_s_word_with_its_flag_down_and_no_enum "$EWD" __nurl_fn.words "validated 0," 's/^  ret %P %r20/  ret %P %r7/'
ed1 a_value_in_an_enum_s_word_released_on_the_way_out "$EWD" __nurl_fn.local "validated 0," 's/^  ret /  call void @__dropif_String(i1 true, ptr %r5)\n&/'
ed1 a_fresh_value_in_an_enum_s_word_released_too "$EWD" __nurl_fn.fresh "validated 0," 's/^  ret /  call void @__nurl_fn.drop__String(%String %r4)\n&/'
ed1 a_fresh_value_in_two_words "$EWD" __nurl_fn.two "validated 0," 's/i64 %r18, 2$/i64 %r9, 2/'
ed1 a_fresh_value_in_an_enum_s_word_released_twice "$EWD" __nurl_fn.temp "validated 0," 's/^  ret /  call void @__dropifv_String(i1 true, %String %r3)\n&/'
# …put where the variant has no such value, or a number there in its place; and a literal
# lent to a call and never released, an enum's or a struct's
ed1 a_value_in_a_word_its_variant_has_not "$EWD" __nurl_fn.fresh "validated 0," 's/zeroinitializer, i64 1, 0/zeroinitializer, i64 0, 0/'
ed1 a_value_in_another_word_than_its_variant_s "$EWD" __nurl_fn.fresh "validated 0," 's/i64 %r9, 1$/i64 %r9, 2/'
ed1 a_number_in_the_word_of_a_value "$EWD" __nurl_fn.fresh "validated 0," 's/i64 %r9, 1$/i64 %.k, 1/'
ed1 a_struct_s_first_pointer_in_the_place_of_its_box "$EWD" __nurl_fn.boxed "validated 0," '/@nurl_alloc(/d;/ = bitcast i8\* /d;/^  store %Duo %r[0-9]*, %Duo\* %r23$/d;s/^  \(%r[0-9]*\) = ptrtoint %Duo\* %r23 to i64/  %zp = extractvalue %Duo %r19, 0, 0\n  \1 = ptrtoint ptr %zp to i64/'
ed1 an_enum_s_variant_changed_over_its_payload "$EWD" __nurl_fn.fresh "validated 0," 's/^  ret %Txt \(%r[0-9]*\)/  %zt = insertvalue %Txt \1, i64 0, 0\n  ret %Txt %zt/'
ed1 an_enum_with_a_value_in_its_word_never_dropped "$EWD" __nurl_fn.temp "$MIS" '/@__dropifv_Txt(/d'
ed1 an_enum_with_a_value_in_its_word_dropped_twice "$EWD" __nurl_fn.temp "validated 0," 's/^  call void @__dropifv_Txt.*/&\n&/'
# (AGORA-1974) A slot read with nothing stored in it, on every path or on one alone (the
# way past both arms of a match on one bit is none: `more`)
NOV="validated 0, unsupported 1, mismatch 0"
# (AGORA-1973) the bytes of what a parameter lends, freed by a later name of it
for f in renamed twice; do ed1 "a_parameter_named_again_in_${f}" "$VWS" "__nurl_fn.$f" "$ONE" ""; done
for f in field element renamed twice; do
  ed1 "a_parameter_s_bytes_freed_by_another_name_in_${f}" "$VWS" "__nurl_fn.$f" "$NOV" 's/^  \(%r[0-9]*\) = call i64 @__nurl_fn.len(%String \(%r[0-9]*\))/&\n  %zb = call i8* @__nurl_fn.string_data(%String \2)\n  call void @nurl_free(i8* %zb)/'
done
# …through a choice that says nothing of whose they are, or a slot named by another address
LNT='s/^entry:/&\n  %zs = alloca i8*/;s/^  \(%r[0-9]*\) = call i64 @__nurl_fn.len(%String \(%r[0-9]*\))/&\n  %zb = call i8* @__nurl_fn.string_data(%String \2)\n'
# (a block of the function's own is its own, whatever stands in it)
ed1 a_block_a_parameter_is_put_in_freed "$VWS" __nurl_fn.field "$ONE" 's/^  store %Row %.r, .*/&\n  %zb = call i8* @nurl_alloc(i64 64)\n  store %Row %.r, ptr %zb\n  call void @nurl_free(i8* %zb)/'
ed1 a_parameter_s_bytes_chosen_over_nothing_and_freed "$VWS" __nurl_fn.twice "$NOV" "$LNT"'  %zq = select i1 true, i8* %zb, i8* null\n  store i8* %zq, i8** %zs\n  %zl = load i8*, i8** %zs\n  call void @nurl_free(i8* %zl)/'
ed1 a_parameter_s_bytes_stored_by_another_address_and_freed "$VWS" __nurl_fn.twice "$NOV" "$LNT"'  %za = getelementptr i8*, i8** %zs, i64 0\n  store i8* %zb, i8** %za\n  %zl = load i8*, i8** %zs\n  call void @nurl_free(i8* %zl)/'
# …or by way of an aggregate, a number, or a block of the function's own
ed1 a_parameter_s_bytes_put_in_an_aggregate_and_freed "$VWS" __nurl_fn.twice "$NOV" 's/^entry:/&\n  %zs = alloca { i8* }/;s/^  \(%r[0-9]*\) = call i64 @__nurl_fn.len(%String \(%r[0-9]*\))/&\n  %zb = call i8* @__nurl_fn.string_data(%String \2)\n  %za = insertvalue { i8* } zeroinitializer, i8* %zb, 0\n  store { i8* } %za, ptr %zs\n  %zl = load { i8* }, ptr %zs\n  %zx = extractvalue { i8* } %zl, 0\n  call void @nurl_free(i8* %zx)/'
ed1 a_parameter_s_bytes_made_a_number_and_freed "$VWS" __nurl_fn.twice "$NOV" "$LNT"'  %zi = ptrtoint i8* %zb to i64\n  %zj = add i64 %zi, 0\n  %zl = inttoptr i64 %zj to i8*\n  store i8* %zl, i8** %zs\n  call void @nurl_free(i8* %zl)/'
ed1 a_parameter_s_bytes_kept_in_a_block_and_freed "$VWS" __nurl_fn.twice "$NOV" "$LNT"'  %zh = call i8* @nurl_alloc(i64 8)\n  store i8* %zb, ptr %zh\n  store i8* %zh, i8** %zs\n  %zl = load i8*, ptr %zh\n  call void @nurl_free(i8* %zl)\n  call void @nurl_free(i8* %zh)/'
ed1 a_parameter_s_bytes_read_out_of_a_block_by_another_address "$VWS" __nurl_fn.twice "$NOV" "$LNT"'  %zh = call i8* @nurl_alloc(i64 8)\n  store i8* %zb, ptr %zh\n  store i8* %zh, i8** %zs\n  %zg = load i8*, i8** %zs\n  %zl = load i8*, ptr %zg\n  call void @nurl_free(i8* %zl)\n  call void @nurl_free(i8* %zh)/'
ed1 a_parameter_s_memory_read_out_of_a_block_and_dropped "$VWS" __nurl_fn.twice "$NOV" 's/^  \(%r[0-9]*\) = call i64 @__nurl_fn.len(%String \(%r[0-9]*\))/&\n  %zc = extractvalue %String \2, 0\n  %zh = call i8* @nurl_alloc(i64 8)\n  store i8* %zc, ptr %zh\n  %zl = load i8*, ptr %zh\n  call void @nurl_vec_drop(i8* %zl, ptr null, i64 1)\n  call void @nurl_free(i8* %zh)/'
ed1 a_parameter_s_bytes_stored_by_a_slot_s_address_read_back "$VWS" __nurl_fn.twice "$NOV" "$LNT"'  store i8* null, i8** %zs\n  %zh = call i8* @nurl_alloc(i64 8)\n  store ptr %zs, ptr %zh\n  %za = load ptr, ptr %zh\n  store i8* %zb, i8** %za\n  %zl = load i8*, i8** %zs\n  call void @nurl_free(i8* %zl)\n  call void @nurl_free(i8* %zh)/'
ed1 a_block_with_a_number_in_it_freed "$VWS" __nurl_fn.twice "$ONE" 's/^  \(%r[0-9]*\) = call i64 @__nurl_fn.len(%String \(%r[0-9]*\))/&\n  %zh = call i8* @nurl_alloc(i64 8)\n  store i64 \1, ptr %zh\n  %zl = load i64, ptr %zh\n  call void @nurl_free(i8* %zh)/'
# …by an instruction with a tab where nurlc has a space, or by an answer that is another
# call's
ed1 a_parameter_s_bytes_stored_with_a_tab_and_freed "$VWS" __nurl_fn.twice "$NOV" "$LNT"'  %zh = call i8* @nurl_alloc(i64 8)\n  store\ti8* %zb, ptr %zh\n  %zl = load i8*, ptr %zh\n  call void @nurl_free(i8* %zl)\n  call void @nurl_free(i8* %zh)/'
ed1 a_parameter_s_bytes_said_owned_by_another_call "$VWS" __nurl_fn.twice "$NOV" "$LNT"'  call void @nurl_ret_owned_set(i64 1)\n  %zo = call i64 @nurl_ret_owned_get()\n  %zc = icmp ne i64 %zo, 0\n  %zq = select i1 %zc, i8* %zb, i8* null\n  store i8* %zq, i8** %zs\n  %zl = load i8*, i8** %zs\n  call void @nurl_free(i8* %zl)/'
ed1 a_view_s_slot_read_with_nothing_stored_in_it "$VWS" __nurl_fn.field "$NOV" '/^  store %String /d'
ed1 a_view_s_slot_read_before_it_is_stored "$VWS" __nurl_fn.field "$NOV" '/^  store %String /{h;d};/^  %r10 = load/{G}'
ed1 a_part_read_past_the_slot "$VWS" __nurl_fn.field "$NOV" 's/^\(  %r6 = getelementptr %Row, ptr %r0, i32\) 0/\1 1/'
ed1 a_part_read_as_far_past_the_slot_as_a_number_says "$VWS" __nurl_fn.more "$NOV" 's/^arm_3:/&\n  %zi = extractvalue { i1, i64 } %.o, 1/;s/^  %r5 = load .*/  %zp = getelementptr i64, ptr %r3, i64 %zi\n  %r5 = load i64, ptr %zp/'
ed1 a_slot_stored_on_one_way_alone "$VWS" __nurl_fn.of_chosen "$NOV" '/^  store %Row %r14,/d'
ed1 a_slot_stored_in_one_arm_alone "$VWS" __nurl_fn.more "$NOV" '/^  store { i1, i64 } %r11,/d'
ed1 a_match_whose_second_test_is_the_first_again "$VWS" __nurl_fn.more "$NOV" 's/icmp eq i1 %r9, 0/icmp eq i1 %r9, 1/'
ed1 a_slot_stored_in_part_alone "$VWS" __nurl_fn.more "$NOV" 's/^entry:/&\n  %zs = alloca { i64, i64 }\n  %zp = getelementptr { i64, i64 }, ptr %zs, i32 0, i32 0\n  store i64 0, ptr %zp\n  %zq = getelementptr { i64, i64 }, ptr %zs, i32 0, i32 1\n  %zv = load i64, ptr %zq/'
# (a part by its numbers, each within the slot, and by the slot's own type)
slot1() { ed1 "$1" "$VWS" __nurl_fn.more "$2" 's/^entry:/&\n  %zs = alloca '"$3"'\n  store '"$4"', ptr %zs\n'"$5"'/'; }
slot1 a_part_of_an_array "$ONE" '[2 x i64]' '[2 x i64] zeroinitializer' '  %zp = getelementptr [2 x i64], ptr %zs, i64 0, i64 1\n  %zv = load i64, ptr %zp'
slot1 a_part_past_an_array_s_end "$NOV" '[2 x i64]' '[2 x i64] zeroinitializer' '  %zp = getelementptr [2 x i64], ptr %zs, i64 0, i64 2\n  %zv = load i64, ptr %zp'
slot1 a_number_s_slot_named_an_array "$NOV" i64 'i64 7' '  %zp = getelementptr [1 x i64], ptr %zs, i64 0, i64 1\n  %zv = load i64, ptr %zp'
slot1 a_part_s_address_by_a_second_name "$ONE" '{ i64, i64 }' '{ i64, i64 } zeroinitializer' '  %zp = getelementptr { i64, i64 }, ptr %zs, i32 0, i32 1\n  %zq = getelementptr i64, ptr %zp, i64 0\n  %zv = load i64, ptr %zq'
slot1 a_slot_s_address_named_as_a_type "$NOV" i64 'i64 7' '  %Row = getelementptr i64, ptr %zs, i64 0\n  %zv = load i64, ptr %Row'
# (what is no store: a comparison of its address, or a choice between two; and an address
# made in a block that is written after the one that reads by it)
slot0() { ed1 "$1" "$VWS" __nurl_fn.more "$NOV" 's/^entry:/&\n  %zs = alloca i64\n  %zo = alloca i64\n  store i64 0, ptr %zo\n'"$2"'/'; }
slot0 a_slot_s_address_compared_is_no_store '  %zc = icmp eq ptr %zs, null\n  %zv = load i64, ptr %zs'
slot0 a_slot_read_by_a_choice_of_addresses '  %zp = select i1 true, ptr %zs, ptr %zo\n  %zv = load i64, ptr %zp'
ed1 a_slot_made_past_the_entry "$VWS" __nurl_fn.more "$NOV" 's/^entry:/&\n  br label %zmake\nzread:\n  %r902 = load i64, ptr %r900\n  br label %zgo\nzmake:\n  %r900 = alloca i64\n  br label %zread\nzgo:/'
slot0 a_slot_named_much_as_the_journal_s '  %__jc_bad = alloca i64\n  %zv = load i64, ptr %__jc_bad'
slot0 a_slot_named_as_another_but_for_a_zero '  %r901 = alloca i64\n  %r0901 = alloca i64\n  store i64 0, ptr %r901\n  %zv = load i64, ptr %r0901'
slot0 a_slot_read_atomically '  %zv = load atomic i64, ptr %zs monotonic, align 8'
slot0 a_slot_stored_atomically_in_part '  store atomic i8 7, ptr %zs monotonic, align 1\n  %zv = load i64, ptr %zs'
slot0 a_slot_whose_address_is_put_in_another '  %zp = alloca ptr\n  store ptr %zs, ptr %zp\n  %zv = load i64, ptr %zs'
ed1 a_slot_read_by_an_address_made_further_down "$VWS" __nurl_fn.more "$NOV" 's/^entry:/&\n  %r900 = alloca i64\n  br label %zmake\nzread:\n  %r902 = load i64, ptr %r901\n  br label %zgo\nzmake:\n  %r901 = getelementptr i64, ptr %r900, i64 0\n  br label %zread\nzgo:/'
ed1 a_slot_read_by_a_name_made_further_down "$VWS" __nurl_fn.more "$NOV" 's/^entry:/&\n  %r900 = alloca i64\n  br label %zmake\nzread:\n  %r902 = load i64, ptr %rlate\n  br label %zgo\nzmake:\n  %rlate = getelementptr i64, ptr %r900, i64 0\n  br label %zread\nzgo:/'
slot1 a_slot_read_by_a_wider_type "$NOV" i64 'i64 7' '  %zv = load { i64, i64 }, ptr %zs'
slot1 a_slot_stored_by_a_narrower_type "$NOV" i64 'i8 7' '  %zv = load i64, ptr %zs'
ed1 a_match_whose_tests_are_of_a_bit_read_twice "$VWS" __nurl_fn.more "$NOV" 's/^entry:/&\n  %zb = alloca i1\n  store i1 0, ptr %zb/;s/^  %r[09] = extractvalue .*/XX&/;s/^XX  \(%r[09]\) = .*/  \1 = load i1, ptr %zb/;s/^  br i1 %r1, .*/  store i1 1, ptr %zb\n&/'
ed1 a_match_whose_second_test_is_of_another_value "$VWS" __nurl_fn.more "$NOV" 's/^  %r9 = .*/  %r9 = load i1, ptr @g_other/'
# (AGORA-1969) A result owned on some calls and lent on others, read as two paths: its
# drop flag turned round, always up (a lent one released), never (an owned one leaked),
# or left out; released once more; and one that may be lent used past its owner
SOM="$D/result_owned_on_some_calls.nu"
for f in once each joined out_of_its_own; do ed1 "a_result_owned_on_some_calls_in_${f}" "$SOM" "__nurl_fn.$f" "$ONE" ""; done
for f in once:%r8:%r10 each:%r14:%r16; do
  IFS=: read -r fn q fl <<< "$f"
  ed1 "a_result_s_answer_turned_round_in_${fn}" "$SOM" "__nurl_fn.$fn" "validated 0," "s/^  store i1 ${q}, i1\* ${fl}/  %zi = xor i1 ${q}, 1\n  store i1 %zi, i1* ${fl}/"
  ed1 "a_result_taken_for_owned_on_every_call_in_${fn}" "$SOM" "__nurl_fn.$fn" "validated 0," "s/^  store i1 ${q}, i1\* ${fl}/  store i1 1, i1* ${fl}/"
  ed1 "a_result_taken_for_lent_on_every_call_in_${fn}" "$SOM" "__nurl_fn.$fn" "validated 0," "s/^  store i1 ${q}, i1\* ${fl}/  store i1 0, i1* ${fl}/"
  ed1 "a_result_whose_answer_goes_nowhere_in_${fn}" "$SOM" "__nurl_fn.$fn" "validated 0," "/^  store i1 ${q}, i1\* ${fl}/d"
  ed1 "a_result_never_released_in_${fn}" "$SOM" "__nurl_fn.$fn" "validated 0," "/@__dropif_String(/d"
  ed1 "a_result_released_twice_in_${fn}" "$SOM" "__nurl_fn.$fn" "validated 0," "s/^  call void @__dropif_String(.*/&\n&/"
done
ed1 a_result_used_past_its_release "$SOM" __nurl_fn.once "validated 0," 's/^  ret i64 %r17/  %zz = call i64 @__nurl_fn.len(%String %r13)\n&/'
ed1 a_result_used_past_the_release_of_what_lends_it "$SOM" __nurl_fn.out_of_its_own "validated 0," '/^  call void @__dropif_Row(/d; s/^  %r21 = call i64 @__nurl_fn.len/  call void @__dropif_Row(i1 true, ptr %r8)\n&/'
ed1 a_lent_result_released_with_what_lends_it "$SOM" __nurl_fn.out_of_its_own "validated 0," 's/^  call void @__dropif_String(i1 %r26/  call void @__dropif_String(i1 true/'
# (a slot with a drop flag, down: what it is given is a view of its owner all the same)
for f in name_of given_another second_name; do ed1 "a_view_in_a_slot_with_a_flag_${f}" "$SOM" "__nurl_fn.$f" "$ONE" ""; done
for f in given_another second_name; do
  ed1 "a_view_in_a_slot_with_a_flag_used_past_its_owners_release_in_${f}" "$SOM" "__nurl_fn.$f" "validated 0," '/^  call void @__dropif_Row(i1 true, ptr %r8)/d; s/^  %r[0-9]* = call i64 @__nurl_fn.len(/  call void @__dropif_Row(i1 true, ptr %r8)\n&/'
done
ed1 a_result_of_another_call_asked_about "$SOM" __nurl_fn.once "validated 0," 's/^  %r8 = call i1 @__nurl_ret_own/  %zq = call %String @__nurl_fn.string_new()\n&/'
# (AGORA-1970) What such a function says itself of who owns its result, at each return:
# turned round (a lent one said to be the caller's, one of its own said to be lent, which no
# one releases then), always the same, not said, said under another function's key, said of
# another value, or said before a call that may say something else
WFS="$D/what_a_function_says_of_its_result.nu"
for f in pick whole kept held both pair paired wrapped given vec_get__String; do ed1 "what_${f}_says_of_its_result" "$WFS" "__nurl_fn.$f" "$ONE" ""; done
for f in pick whole held vec_get__String; do
  ed1 "a_lent_result_said_to_be_the_caller_s_in_${f}" "$WFS" "__nurl_fn.$f" "validated 0," 's/^  store i1 false, ptr %r0/  store i1 true, ptr %r0/'
  ed1 "an_answer_not_given_in_${f}" "$WFS" "__nurl_fn.$f" "validated 0," '/@__nurl_hown_pub(/d'
  ed1 "one_answer_of_two_not_given_in_${f}" "$WFS" "__nurl_fn.$f" "validated 0," '/^  store i1 false, ptr %r0/{n;d}'
  ed1 "an_answer_under_another_key_in_${f}" "$WFS" "__nurl_fn.$f" "validated 0," 's/\(@__nurl_hown_pub(ptr @.__nurl_retdyn\.\)[0-9]*/\10/'
  ed1 "an_answer_before_a_call_in_${f}" "$WFS" "__nurl_fn.$f" "validated 0," 's/^  call void @__nurl_hown_pub(.*/&\n  call void @nurl_ret_hown_set(i64 1)/'
done
for f in pick whole held; do ed1 "a_result_of_its_own_said_to_be_lent_in_${f}" "$WFS" "__nurl_fn.$f" "$MIS" 's/^  store i1 true, ptr %r0/  store i1 false, ptr %r0/'; done
ed1 a_parameter_said_to_be_the_caller_s "$WFS" __nurl_fn.whole "$MIS" 's/^  store i1 false, ptr %r0/  store i1 true, ptr %r0/'
KEP='s/^  store i1 \(%r[0-9]*\), ptr %r0/'
ed1 a_drop_flag_s_answer_turned_round "$WFS" __nurl_fn.kept "validated 0," "${KEP}  %zi = xor i1 \\1, 1\\n  store i1 %zi, ptr %r0/"
ed1 a_drop_flag_s_answer_taken_for_owned "$WFS" __nurl_fn.kept "validated 0," "${KEP}  store i1 true, ptr %r0/"
ed1 a_drop_flag_s_answer_taken_for_lent "$WFS" __nurl_fn.kept "validated 0," "${KEP}  store i1 false, ptr %r0/"
ed1 a_drop_flag_read_past_a_change_of_its_slot "$WFS" __nurl_fn.kept "validated 0," 's/^  %r17 = load i1, i1\* %r9/  store i1 true, i1* %r9\n&/'
ed1 an_answer_that_is_another_flag_s "$WFS" __nurl_fn.kept "validated 0," 's/^  %r17 = load i1, i1\* %r9/  %r17 = load i1, i1* %zf/;s/^entry:/&\n  %zf = alloca i1\n  store i1 true, i1* %zf/'
# …through a helper that says something else, or asks something else; and read out of a slot
# that another name of it wrote to, or that a value read before it was cleared went back into
hlp1() {  # hlp1 <what> <program> <helper edited> <function asked> <sed on the helper>
  "$NURLC" "$2" > "$TMP/hl.ll" && "$NURLC" --emit-core "$2" > "$TMP/hl.core" || { echo "FAIL: $1: not compiled"; fail=1; return; }
  sed "/^define .*@$3(/,/^}/{ $5 }" "$TMP/hl.ll" > "$TMP/hl_e.ll"
  if cmp -s "$TMP/hl.ll" "$TMP/hl_e.ll"; then echo "FAIL: $1: the edit did not apply"; fail=1; return; fi
  case "$("$NURL_CERT" tv "$TMP/hl_e.ll" --sums "$TMP/hl.core" --fn "$4" | tail -1)" in
    "validated 0, unsupported 1,"*) echo "ok: $1" ;;
    *) echo "FAIL: $1"; fail=1 ;;
  esac
}
hlp1 an_answer_by_a_helper_that_says_owned_always "$WFS" __nurl_hown_pub __nurl_fn.whole 's/i64 %z)/i64 1)/'
hlp1 a_question_by_a_helper_that_is_turned_round "$SOM" __nurl_ret_own __nurl_fn.once 's/icmp ne i64 %g/icmp eq i64 %g/'
WHO='s/^  store i1 false, ptr %r0/'
ed1 an_answer_read_out_of_a_slot "$WFS" __nurl_fn.whole "$ONE" "s/^entry:/&\n  %zs = alloca i1/;${WHO}  store i1 false, ptr %zs\n  %zv = load i1, ptr %zs\n  store i1 %zv, ptr %r0/"
ed1 an_answer_read_out_of_a_slot_with_another_name "$WFS" __nurl_fn.whole "validated 0," "s/^entry:/&\n  %zs = alloca i1\n  %za = getelementptr i1, ptr %zs, i64 0/;${WHO}  store i1 false, ptr %zs\n  store i1 true, ptr %za\n  %zv = load i1, ptr %zs\n  store i1 %zv, ptr %r0/"
AGN="${WHO}  %zn = and i1 %zo, true\n  store i1 %zn, ptr %zs\n  br label %zp\nzp:\n  %zv = load i1, ptr %zs\n  store i1 %zv, ptr %r0/"
ed1 an_answer_out_of_a_slot_that_is_false_from_the_start "$WFS" __nurl_fn.whole "$ONE" "s/^entry:/&\n  %zs = alloca i1\n  store i1 true, ptr %zs\n  store i1 false, ptr %zs\n  %zo = load i1, ptr %zs/;$AGN"
ed1 an_answer_out_of_a_slot_given_what_it_held_before "$WFS" __nurl_fn.whole "validated 0," "s/^entry:/&\n  %zs = alloca i1\n  store i1 true, ptr %zs\n  %zo = load i1, ptr %zs\n  store i1 false, ptr %zs/;$AGN"
# …the result handed back by way of a slot that is written again once it is read, of the
# caller's memory, or of one it is not read out of; and an element whose address stands in a
# slot that is written to by another name, or handed to a call
ONQ="s/^entry:/&\n  %zq = alloca %String/"
RDQ='store %String %r22, ptr %zq\n  %zr = load %String, ptr %zq'
ed1 a_lent_result_by_way_of_a_slot "$WFS" __nurl_fn.whole "$ONE" "$ONQ;s/^  ret %String %r22/  $RDQ\n  ret %String %zr/"
ed1 a_slot_written_again_once_its_value_is_read "$WFS" __nurl_fn.whole "validated 0," "$ONQ;${WHO}  %zg = getelementptr [6 x i8], ptr @.str.2, i64 0, i64 0\n  %zw = call %String @__nurl_fn.string_from(i8* %zg)\n  store i1 true, ptr %r0/;s/^  ret %String %r22/  $RDQ\n  store %String %zw, ptr %zq\n  ret %String %zr/"
ed1 a_result_put_in_the_caller_s_memory "$WFS" __nurl_fn.whole "validated 0," "s/i1 %.own)/i1 %.own, ptr %.out)/;s/^  ret %String %r9/  store %String %r9, ptr %.out\n  %zr = load %String, ptr %.out\n  ret %String %zr/"
ed1 a_result_left_in_a_slot "$WFS" __nurl_fn.whole "validated 0," "$ONQ;s/^  ret %String %r9/  store %String %r9, ptr %zq\n  ret %String %.s/"
ed1 an_element_s_address_replaced_by_another_name "$WFS" __nurl_fn.vec_get__String "validated 0," 's/^  %r27 = load/  %za = getelementptr %String*, ptr %r26, i64 0\n  %zp = inttoptr i64 %.idx to ptr\n  store ptr %zp, ptr %za\n&/'
ed1 an_element_s_address_handed_to_a_call "$WFS" __nurl_fn.vec_get__String "validated 0," 's/^  %r27 = load/  call void @nurl_free(ptr %r26)\n&/'
# …a result said to be lent with a value of the function's own beside the lent one, before it
# or behind it
ed1 a_lent_pair_with_a_second_value_of_its_own "$WFS" __nurl_fn.both "validated 0," 's/^\(  %r[0-9]* = insertvalue %Two %r[0-9]*, %String \)%r32, 1/  %zg = getelementptr [4 x i8], ptr @.str.4, i64 0, i64 0\n  %zf = call %String @__nurl_fn.string_from(i8* %zg)\n\1%zf, 1/'
ed1 a_lent_pair_with_a_first_value_of_its_own "$WFS" __nurl_fn.both "validated 0," 's/^\(  %r[0-9]* = insertvalue %Two zeroinitializer, %String \)%r29, 0/  %zg = getelementptr [4 x i8], ptr @.str.4, i64 0, i64 0\n  %zf = call %String @__nurl_fn.string_from(i8* %zg)\n\1%zf, 0/'
# …a parameter of its own handed back as it came, said to be lent; and a value put in a slot
# and read back that is not what is handed back
ed1 a_parameter_of_its_own_said_to_be_lent "$WFS" __nurl_fn.given "validated 0," 's/^  store i1 true, ptr %r0/  store i1 false, ptr %r0/;s/^  ret %String %r12/  ret %String %.a/;/%r12 = load/d;/store %String %.a, /d;/__dropif_String(i1 true, ptr %r1)/d;/%r1 = alloca/d'
ed1 a_value_read_back_and_left "$WFS" __nurl_fn.whole "validated 0," "$ONQ;${WHO}  %zg = getelementptr [6 x i8], ptr @.str.2, i64 0, i64 0\n  %zw = call %String @__nurl_fn.string_from(i8* %zg)\n  store i1 false, ptr %r0/;s/^  ret %String %r22/  store %String %zw, ptr %zq\n  %zr = load %String, ptr %zq\n&/"
# …the same in a pair that is put into another struct
for k in "zeroinitializer, %String \\)%r[0-9]*, 0" "%r[0-9]*, %String \\)%r[0-9]*, 1"; do
  ed1 "a_lent_pair_with_a_value_of_its_own_in_a_struct (${k: -1})" "$WFS" __nurl_fn.wrapped "validated 0," "/^end_4:/,/^  br/s/^\\(  %r[0-9]* = insertvalue %Two $k/  %zg = getelementptr [4 x i8], ptr @.str.4, i64 0, i64 0\\n  %zf = call %String @__nurl_fn.string_from(i8* %zg)\\n\\1%zf, ${k: -1}/"
done
# …a parameter by the name of what stood for no register at all, right and said to be the
# caller's; and what a function lends of two parameters, where its summary names one of them
ed1 a_parameter_named_none "$WFS" __nurl_fn.whole "$ONE" 's/%\.s\b/%.none/g'
ed1 a_parameter_named_none_said_to_be_the_caller_s "$WFS" __nurl_fn.whole "validated 0," 's/%\.s\b/%.none/g;s/^  store i1 false, ptr %r0/  store i1 true, ptr %r0/;s/^  ret %String %r22/  ret %String %.none/'
"$NURLC" "$WFS" > "$TMP/two.ll" && "$NURLC" --emit-core "$WFS" > "$TMP/two.core" || { echo "FAIL: two parameters lent: not compiled"; fail=1; }
for f in pair paired wrapped; do
  for k in 200 020; do
    sed "/^sum	$f	/s/lkind=220/lkind=$k/" "$TMP/two.core" > "$TMP/two_e.core"
    if cmp -s "$TMP/two.core" "$TMP/two_e.core"; then echo "FAIL: ${f}_with_a_summary_that_lends_one_of_two_($k): the edit did not apply"; fail=1; continue; fi
    case "$("$NURL_CERT" tv "$TMP/two.ll" --sums "$TMP/two_e.core" --fn "__nurl_fn.$f" | tail -1)" in
      "validated 0,"*) echo "ok: ${f}_with_a_summary_that_lends_one_of_two ($k)" ;;
      *) echo "FAIL: ${f}_with_a_summary_that_lends_one_of_two ($k)"; fail=1 ;;
    esac
  done
done
# …and a lend of a struct that views its own text, by a call that lends on every call: right,
# and no leak
ed1 a_lend_of_a_struct_that_views_its_own_text "$ROOT/tools/fuzz/holes/binding_of_a_per_call_struct_viewing_its_own_string_handed_back_in_a_literal_runs_clean.nu" __nurl_fn.either "validated 0, unsupported 1, mismatch 0" ""
# (AGORA-1973) A slot released, or named in the journal, by the helper of another type; a
# drop flag nothing sets; a flag put up over a view; a literal of fresh values whose flag
# stays down
ed1 a_slot_released_by_the_helper_of_another_type "$SOM" __nurl_fn.once "$NOA" 's/@__dropif_String(/@__dropif_Row(/'
ed1 a_drop_flag_nothing_sets "$SOM" __nurl_fn.given_another "$NOA" '/^  store i1 false, i1\*/d'
ed1 a_flag_put_up_over_a_view "$SOM" __nurl_fn.second_name "$NOA" '/^  store %Row %r20, /d'
ed1 a_literal_of_fresh_values_whose_flag_stays_down "$SOM" __nurl_fn.second_name "$NOA" '/^  store i1 1, /d'
# …and every line of these functions changed, one at a time (mutate.py): what is still
# `validated` is listed in mutate.known
mut1() {  # mut1 <program> <functions> [<lines>]
  "$NURLC" "$1" > "$TMP/mu.ll" && "$NURLC" --emit-core "$1" > "$TMP/mu.core" || { echo "FAIL: mutants of $(basename "$1"): not compiled"; fail=1; return; }
  if python3 "$D/mutate.py" "$NURL_CERT" "$TMP/mu.ll" "$TMP/mu.core" "$2" --lines "${3:-}" --known "$D/mutate.known" --of "$(basename "$1")" > "$TMP/mu.out" 2> "$TMP/mu.err"; then echo "ok: mutants of $(basename "$1") ($(tail -1 "$TMP/mu.err"))"
  else echo "FAIL: mutants of $(basename "$1"): $(tail -1 "$TMP/mu.err")"; head -20 "$TMP/mu.out"; fail=1; fi
}
mut1 "$D/destructors_nurlc_writes.nu" 'drop|glue|elem'
mut1 "$D/enum_and_trait_object_destructors.nu" 'drop|glue|elem'
mut1 "$SOM" 'fn\.(once|each|joined|out_of_its_own|name_of|given_another|second_name)$' 'dropif|store i1|ret_own|store %'
mut1 "$WFS" 'fn\.(pick|whole|kept|held|both|pair|paired|wrapped|given|vec_get__String)$' 'hown_pub|store i1|ret %|dropif'
mut1 "$D/values_in_an_enums_word.nu" 'fn\.(words|local|fresh|two|temp)$' 'String|Txt|%P|store i1|ptrtoint'
mut1 "$D/views_out_of_a_borrowed_value.nu" 'fn\.(field|element|chosen)$' 'dropif|store i1|store %'
# (AGORA-1972) A closure environment's destructors with their stages, and the drops known by
# a number, of a dictionary's key, of a counted block and of a journal's record
for p in "$D/captures_given_away_by_a_closure.nu" "$GIV" "$D/value_cloned_under_a_read_guard.nu" "$ROOT"/compiler/tests/{raw_field_store_replaces,defer_in_a_loop_body,write_back_panicking_destructor,closure_type_args}.nu; do
  mut1 "$p" '^__cenv_o?drop|^__nurl_(rawdrop|ccdrop|ffjdrop)|^__dkdrop'
done
# (its copy says what an environment owns, and what is under a mark that the body may have
# taken it over: one that copies less; a release of it with its mark left out; and two
# captures of one type, each released under the other's flag)
cenv1() {  # cenv1 <what> <program> <the last line's start> <sed on the module, C its closure>
  "$NURLC" "$2" > "$TMP/ce.ll" && "$NURLC" --emit-core "$2" > "$TMP/ce.core" || { echo "FAIL: $1: not compiled"; fail=1; return; }
  local c; c=$(sed -n 's/^define void @__cenv_drop\.\(__closure_[0-9]*\)(.*/\1/p' "$TMP/ce.ll" | head -1)
  sed "${4//CLO/$c}" "$TMP/ce.ll" > "$TMP/ce_e.ll"
  if [ -n "$4" ] && cmp -s "$TMP/ce.ll" "$TMP/ce_e.ll"; then echo "FAIL: $1: the edit did not apply"; fail=1; return; fi
  # (a positive control: its graph checked by the kernel too)
  if [ "$3" = "$ONE" ]; then
    if vok "__cenv_drop.$c" "$TMP/ce_e.ll" --sums "$TMP/ce.core" --core "$TMP/ce.core" --journal --nurlc "$NURLC" --fn "__cenv_drop.$c"; then echo "ok: $1"; else echo "FAIL: $1"; fail=1; fi
    return
  fi
  case "$("$NURL_CERT" tv "$TMP/ce_e.ll" --sums "$TMP/ce.core" --core "$TMP/ce.core" --journal --nurlc "$NURLC" --fn "__cenv_drop.$c" | tail -1)" in
    "$3"*) echo "ok: $1" ;;
    *) echo "FAIL: $1"; fail=1 ;;
  esac
}
CGA="$D/captures_given_away_by_a_closure.nu"; TWO="$D/two_captures_an_environment_owns.nu"
cenv1 an_environment_s_destructor_and_its_copy "$CGA" "$ONE" ''
cenv1 an_environment_whose_copy_copies_less "$CGA" "validated 0," '/^define void @__cenv_clone\.CLO(/,/^}/{/^  store /d}'
cenv1 an_environment_s_capture_released_with_its_mark_left_out "$CGA" "validated 0," '/^define void @__cenv_drop\.CLO(/,/^}/{/^  %tkp1 = /d;/^  %tk1 = /d;/^  br i1 %tk1,/d;/^tky1:/d;/^  br label %tkz1/d;/^tkz1:/d}'
cenv1 an_environment_whose_copy_copies_another_place "$CGA" "validated 0," '/^define void @__cenv_clone\.CLO(/,/^}/s/^\(  %p1 = .* i32\) 1$/\1 2/'
cenv1 an_environment_of_two_captures_under_flags "$TWO" "$ONE" ''
cenv1 two_captures_each_under_the_other_s_flag "$TWO" "validated 0," '/^define void @__cenv_drop\.CLO(/,/^}/s/^\(  %qo3 = .* i32\) 1$/\1 2/;/^define void @__cenv_drop\.CLO\.from1(/,/^}/s/^\(  %qo4 = .* i32\) 2$/\1 1/'
mut1 "$TWO" '^__cenv_o?drop'
# …a stage no destructor goes on to; and one kept in no journal while what may panic goes
cenv1 a_stage_of_an_environment_s_destructor_that_nothing_runs "$TWO" "validated 2, unsupported 1," '/^define void @__cenv_drop\.CLO\.from1(/,/^}/H;$!b;G;s/\(.*\)\.from1(/\1.from99(/'
cenv1 a_stage_of_an_environment_s_destructor_in_no_journal "$TWO" "validated 0," '/^define void @__cenv_drop\.CLO(/,/^}/{/nurl_journal_push_drop2(ptr %env/d;/nurl_journal_forget_slot(ptr %env)/d}'
# (AGORA-2024) …nor one with no journal at all, where a closure is let go under a `recover`
cenv1 an_environment_s_destructor_with_no_journal_at_all "$TWO" "validated 0," '/^define void @__cenv_drop\.CLO\(\.from1\)*(/,/^}/{/call void @nurl_journal_/d}'
cenv1 an_environment_s_own_block_in_no_journal "$TWO" "validated 0," '/^define void @__cenv_drop\.CLO(/,/^}/{/call void @nurl_journal_push(i8\* %env)/d}'
# …and what only a branch on a constant that never goes there leads to is not asked about: a
# raw pointer's registration, whose flag nurlc found false. Where the branch does go there,
# or another block leads to it, it is.
cat > "$TMP/dead.nu" <<'NU'
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`
@ f s p i n → i { ? > n 3 { ( panic `more` ) } {} ^ ( nurl_str_len p ) }
@ main → i { : ~ i n 0 : !v PanicInfo r ( recover \ → v { = n ( f `ab` 2 ) } ) ^ - n 2 }
NU
"$NURLC" "$TMP/dead.nu" > "$TMP/dead.ll" && "$NURLC" --emit-core "$TMP/dead.nu" > "$TMP/dead.core"
dead1() {  # dead1 <name> <the last line's start> <sed program>
  sed "$3" "$TMP/dead.ll" > "$TMP/dead_e.ll"
  if [ -n "$3" ] && cmp -s "$TMP/dead.ll" "$TMP/dead_e.ll"; then echo "FAIL: $1: the edit did not apply"; fail=1; return; fi
  case "$("$NURL_CERT" tv "$TMP/dead_e.ll" --sums "$TMP/dead.core" --core "$TMP/dead.core" --journal --nurlc "$NURLC" --fn __nurl_fn.panic | tail -1)" in
    "$2"*) echo "ok: $1" ;; *) echo "FAIL: $1"; fail=1 ;; esac
}
dead1 a_registration_no_run_reaches "validated 1," ''
dead1 a_registration_every_run_reaches "validated 0," '/^define void @__nurl_fn\.panic(/,/^}/s/br i1 false, /br i1 true, /'
dead1 a_registration_some_run_reaches "validated 0," '/^define void @__nurl_fn\.panic(/,/^}/s/^  br i1 false, /  %is0 = icmp eq i8* %.msg, null\n  br i1 %is0, /'
dead1 a_registration_another_block_leads_to "validated 0," '/^define void @__nurl_fn\.panic(/,/^}/s/^  unreachable/  br label %jspr1/'
# (AGORA-2021) an argument is of the type its callee takes, by address too, and one is
# given for each parameter
ADT=tools/ncore/tv/an_address_of_another_type.nu
"$NURLC" "$ADT" > "$TMP/adt.ll" && "$NURLC" --emit-core "$ADT" > "$TMP/adt.core"
vok __nurl_fn.both "$TMP/adt.ll" --sums "$TMP/adt.core" --fn __nurl_fn.both && echo "ok: an_address_of_its_own_type" || { echo "FAIL: an_address_of_its_own_type"; fail=1; }
adt1() {  # adt1 <name> <sed program>
  sed "$2" "$TMP/adt.ll" > "$TMP/$1.ll"
  ! cmp -s "$TMP/adt.ll" "$TMP/$1.ll" || { echo "FAIL: $1 changes nothing"; fail=1; return; }
  case "$("$NURL_CERT" tv "$TMP/$1.ll" --sums "$TMP/adt.core" --fn __nurl_fn.both -v)" in
    *"an argument of another type than its callee takes"*) echo "ok: $1" ;; *) echo "FAIL: $1"; fail=1 ;; esac
}
adt1 an_address_of_another_type 's/call void @__nurl_fn\.set_one(/call void @__nurl_fn.set_two(/'
adt1 one_argument_too_many 's/\(call void @__nurl_fn\.set_one([^)]*\))/\1, i64 1)/'
REG="$(sed -n '/^define i64 @__nurl_fn\.through(/,/^}/s/.* call i64 %\([A-Za-z0-9_.]*\)(.*/\1/p' "$TMP/adt.ll")"
sed "/^define i64 @__nurl_fn\.through(/,/^}/s/%$REG\b/%__nurl_fn.set_one/g" "$TMP/adt.ll" > "$TMP/adtr.ll"
! cmp -s "$TMP/adt.ll" "$TMP/adtr.ll" && vok __nurl_fn.through "$TMP/adtr.ll" --sums "$TMP/adt.core" --fn __nurl_fn.through && echo "ok: a_register_named_as_a_function" || { echo "FAIL: a_register_named_as_a_function"; fail=1; }
# (AGORA-2036) A raw text's slot with no drop flag, in a module that has a release of raw text
# by value which nothing calls: a view, and a text handed back. What is owned there is still
# asked for: lost under a `null`, released and handed back, made and kept by nobody; and with
# the release called, a raw slot is an owner's again.
RAW="$D/a_raw_slot_cleared_before_it_is_given.nu"
"$NURLC" "$RAW" > "$TMP/raw.ll" && "$NURLC" --emit-core "$RAW" > "$TMP/raw.core"
raw1() {  # raw1 <name> <function> <the last line's start> <sed program>
  sed "$4" "$TMP/raw.ll" > "$TMP/raw_e.ll"
  if [ -n "$4" ] && cmp -s "$TMP/raw.ll" "$TMP/raw_e.ll"; then echo "FAIL: $1: the edit did not apply"; fail=1; return; fi
  if [ "$3" = "$ONE" ]; then
    if vok "$2" "$TMP/raw_e.ll" --sums "$TMP/raw.core" --fn "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fail=1; fi
    return
  fi
  case "$("$NURL_CERT" tv "$TMP/raw_e.ll" --sums "$TMP/raw.core" --fn "$2" | tail -1)" in "$3"*) echo "ok: $1" ;; *) echo "FAIL: $1"; fail=1 ;; esac
}
grep -q '^define .*@__dropifv_rawstr(' "$TMP/raw.ll" || { echo "FAIL: no release of raw text by value in the module"; fail=1; }
raw1 a_view_in_a_raw_slot __nurl_fn.first "$ONE" ''
raw1 a_text_handed_back_out_of_a_raw_slot __nurl_fn.twice "$ONE" ''
raw1 a_text_lost_under_a_null __nurl_fn.twice "validated 0," '/@__nurl_fn\.twice(/,/^}/s/^  store i8\* %r4, i8\*\* %r5$/&\n  store i8* null, i8** %r5/'
raw1 a_text_released_and_handed_back __nurl_fn.twice "validated 0," '/@__nurl_fn\.twice(/,/^}/s/^  ret i8\* %r6$/  call void @nurl_free(i8* %r6)\n&/'
raw1 a_text_made_in_a_raw_slot_and_kept_by_nobody __nurl_fn.first "validated 0," '/@__nurl_fn\.first(/,/^}/s/^  %r2 = load i8\*, ptr %r1$/  %r2x = load i8*, ptr %r1\n  %r2 = call i8* @__nurl_fn.nurl_str_cat(i8* %r2x, i8* %r2x)/'
raw1 a_text_made_by_a_call_written_otherwise_and_kept_by_nobody __nurl_fn.first "validated 0," '/@__nurl_fn\.first(/,/^}/s/^  %r2 = load i8\*, ptr %r1$/  %r2x = load i8*, ptr %r1\n  %r2 = call noundef i8* @__nurl_fn.nurl_str_cat(i8* %r2x, i8* %r2x)/'
raw1 a_text_made_and_read_by_nothing __nurl_fn.first "validated 0," '/@__nurl_fn\.first(/,/^}/s/^  %r2 = load i8\*, ptr %r1$/&\n  %rx = call i8* @__nurl_fn.nurl_str_cat(i8* %r2, i8* %r2)/'
raw1 a_text_taken_over_and_released __nurl_fn.take "$ONE" ''
raw1 a_text_taken_over_and_kept_by_nobody __nurl_fn.take "validated 0," '/@__nurl_fn\.take(/,/^}/{/@__nurl_rawstr_release/d}'
raw1 a_release_of_raw_text_by_value_that_is_called __nurl_fn.first "validated 0," '/@__nurl_fn\.seen(/,/^}/s/^  ret /  call void @__dropifv_rawstr(i1 false, i8* %.a)\n&/'
# (AGORA-2043) A text that a call makes and that stays in its register: read, and released there or
# not; on each way out, once, and read no more.
MADE='/@__nurl_fn\.first(/,/^}/s/^  %r2 = load i8\*, ptr %r1$/&\n  %rx = call i8* @__nurl_fn.nurl_str_cat(i8* %r2, i8* %r2)'
AGAIN='/@__nurl_fn\.first(/,/^}/s/^  %r2 = load i8\*, ptr %r1$/&\n  br label %w1\nw1:\n  %rx = call i8* @__nurl_fn.nurl_str_cat(i8* %r2, i8* %r2)\n  %rc = icmp eq i8* %rx, %r2'
READ='\n  %ry = call i64 @__nurl_fn.nurl_str_len(i8* %rx)'
FREE='\n  call void @nurl_free(i8* %rx)'
FORK='\n  %rc = icmp eq i8* %rx, %r2\n  br i1 %rc, label %w1, label %w2\nw1:'
raw1 a_text_read_and_released_in_its_register __nurl_fn.first "$ONE" "$MADE$READ$FREE/"
raw1 a_text_released_on_both_ways __nurl_fn.first "$ONE" "$MADE$FORK$FREE\n  br label %w3\nw2:$FREE\n  br label %w3\nw3:/"
raw1 a_text_released_in_each_round __nurl_fn.first "$ONE" "$AGAIN$FREE\n  br i1 %rc, label %w1, label %w2\nw2:/"
raw1 a_text_read_and_released_by_nobody __nurl_fn.first "validated 0," "$MADE$READ/"
raw1 a_text_released_on_one_way_alone __nurl_fn.first "validated 0," "$MADE$FORK$FREE\n  br label %w3\nw2:\n  br label %w3\nw3:/"
raw1 a_text_of_the_last_round_alone_released __nurl_fn.first "validated 0," "$AGAIN\n  br i1 %rc, label %w1, label %w2\nw2:$FREE/"
raw1 a_text_released_twice_in_its_register __nurl_fn.first "validated 0," "$MADE$FREE$FREE/"
raw1 a_text_released_on_one_way_and_after_it __nurl_fn.first "validated 0," "$MADE$FORK$FREE\n  br label %w3\nw2:\n  br label %w3\nw3:$FREE/"
raw1 a_text_read_after_its_release __nurl_fn.first "validated 0," "$MADE$FREE$READ/"
raw1 a_text_read_after_its_release_on_both_ways __nurl_fn.first "validated 0," "$MADE$FORK$FREE\n  br label %w3\nw2:$FREE\n  br label %w3\nw3:$READ/"
raw1 a_text_loaded_through_after_its_release __nurl_fn.first "validated 0," "$MADE$FREE\n  %ry = load i8, i8* %rx/"
raw1 a_text_nothing_takes_on_a_way_that_ends_in_no_ret __nurl_fn.first "validated 0," "$MADE$FORK\n  unreachable\nw2:$FREE/"
raw1 a_text_written_through_and_released_by_nobody __nurl_fn.first "validated 0," "$MADE\n  store i8 0, i8* %rx/"
raw1 a_text_written_through_and_released __nurl_fn.first "$ONE" "$MADE\n  store i8 0, i8* %rx$FREE/"
raw1 a_place_in_a_text_released_by_nobody __nurl_fn.first "validated 0," "$MADE\n  %rg = getelementptr i8, i8* %rx, i64 1\n  store i8 0, i8* %rg/"
raw1 a_text_released_past_a_loop __nurl_fn.first "$ONE" "$MADE\n  %rc = icmp eq i8* %rx, %r2\n  br label %w1\nw1:\n  br i1 %rc, label %w1, label %w2\nw2:$FREE/"
raw1 a_text_that_goes_round_for_ever __nurl_fn.first "validated 0," "$MADE\n  br label %w1\nw1:\n  br label %w1\nw2:/"
raw1 a_text_released_on_the_one_way_there_is __nurl_fn.first "$ONE" "${MADE/&/&\\n  %rc = xor i1 true, false}\n  br i1 %rc, label %w1, label %w2\nw1:$FREE\n  br label %w3\nw2:\n  br label %w3\nw3:/"
raw1 a_text_not_released_on_the_one_way_there_is __nurl_fn.first "validated 0," "${MADE/&/&\\n  %rc = xor i1 true, true}\n  br i1 %rc, label %w1, label %w2\nw1:$FREE\n  br label %w3\nw2:\n  br label %w3\nw3:/"

# (AGORA-2044) A text that a closure hands back and the library keeps: nurlc's constant says that
# no closure which gets there makes one, and tv takes it where every closure of the type says so.
CTX="$D/a_closures_text_kept_by_the_library.nu"
"$NURLC" "$CTX" > "$TMP/raw.ll" && "$NURLC" --emit-core "$CTX" > "$TMP/raw.core"
CTC="$(sed -n 's/^define i8\* @\(__closure_[0-9]*\)(.*/\1/p' "$TMP/raw.ll" | head -1)"  # one of the two closures: the other hands back a view all along
CTF="$(sed -n 's/^define .*@\([^(]*res_map_err[^(]*\)(.*/\1/p' "$TMP/raw.ll")"
raw1 a_closures_view_kept_by_the_library "$CTF" "$ONE" ''
raw1 a_closures_text_asked_for_and_kept_by_nobody "$CTF" "validated 0," 's/ret_owned_ask(i1 false)/ret_owned_ask(i1 true)/'
raw1 a_closures_text_asked_for_by_another_helper "$CTF" "validated 0," '/^define .*@__nurl_ret_owned_ask(/,/^}/s/phi i64 \[ 0,/phi i64 [ 1,/'
raw1 a_closures_text_that_only_nurlc_says_is_a_view "$CTF" "validated 0," "/^define i8\\* @$CTC(/,/^}/s/^  store i64 0, i64\\*/  store i64 1, i64*/"
raw1 a_closures_text_behind_a_ret_with_more_blanks "$CTF" "validated 0," "/^define i8\\* @$CTC(/,/^}/{s/^  store i64 0, i64\\*/  store i64 1, i64*/; s/^  ret i8\\* /  ret   i8* /}"

# (AGORA-2043) …and in hand where a call may panic, under a `recover`.
PNC="$D/a_text_in_hand_where_a_call_may_panic.nu"
"$NURLC" "$PNC" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$PNC" > "$TMP/pnc.core"
pnc1() {  # pnc1 <name> <the last line's start> <sed program> [<function>]
  local fn="${4:-__nurl_fn.run}"
  sed "/@${fn//./\\.}(/,/^}/${3:-s/^//}" "$TMP/pnc.ll" > "$TMP/pnc_e.ll"
  if [ -n "$3" ] && cmp -s "$TMP/pnc.ll" "$TMP/pnc_e.ll"; then echo "FAIL: $1: the edit did not apply"; fail=1; return; fi
  if [ "$2" = "$ONE" ]; then
    if vok "$fn" "$TMP/pnc_e.ll" --sums "$TMP/pnc.core" --core "$TMP/pnc.core" --journal --fn "$fn"; then echo "ok: $1"; else echo "FAIL: $1"; fail=1; fi
    return
  fi
  case "$("$NURL_CERT" tv "$TMP/pnc_e.ll" --sums "$TMP/pnc.core" --core "$TMP/pnc.core" --journal --fn "$fn" | tail -1)" in "$2"*) echo "ok: $1" ;; *) echo "FAIL: $1"; fail=1 ;; esac
}
PMADE='%rx = call i8* @__nurl_fn.nurl_str_cat(i8* %.a, i8* %.a)'
pnc1 a_text_made_and_released_after_the_call_that_may_panic "$ONE" "s/^  %r2 = /  $PMADE$FREE\n&/"
pnc1 a_text_in_hand_over_a_call_that_may_panic "validated 0," "{s/^  %r0 = /  $PMADE\n&/; s/^  %r2 = /${FREE#\\n}\n&/}"
pnc1 a_text_released_before_a_release_that_may_panic "$ONE" "s/^  call void @__dropif_Loud(/  $PMADE$FREE\n&/" __nurl_fn.own
pnc1 a_text_in_hand_over_a_release_that_may_panic "validated 0," "s/^  call void @__dropif_Loud(.*/  $PMADE\n&$FREE/" __nurl_fn.own

# (AGORA-2051) A clone helper makes a new value, and hands it back.
CLN="$D/a_clone_makes_a_value_of_its_own.nu"
"$NURLC" "$CLN" > "$TMP/raw.ll" && "$NURLC" --emit-core "$CLN" > "$TMP/raw.core"
raw1 a_clone_of_a_string __nurl_clone_String "$ONE" ''
raw1 a_clone_of_a_struct __nurl_clone_Two "$ONE" ''
raw1 a_clone_of_a_vec_of_structs __nurl_clone_Vec__Two "$ONE" ''
raw1 a_clone_that_hands_back_what_it_is_given __nurl_clone_String "validated 0," '/@__nurl_clone_String(/,/^}/s/ret %String %d2/ret %String %v/'
raw1 a_clone_that_leaves_a_part_as_it_was __nurl_clone_Two "validated 0," '/@__nurl_clone_Two(/,/^}/{/^  %d5 = /d; s/ret %Two %d5/ret %Two %d2/}'
raw1 a_clone_that_puts_the_part_itself_back __nurl_clone_Two "validated 0," '/@__nurl_clone_Two(/,/^}/s/%String %d4, 2/%String %d3, 2/'
raw1 a_clone_that_puts_one_copy_in_twice __nurl_clone_Two "validated 0," '/@__nurl_clone_Two(/,/^}/s/%String %d4, 2/%String %d1, 2/'
raw1 a_clone_of_a_vec_with_no_clone_of_its_elements __nurl_clone_Vec__Two "validated 0," '/@__nurl_clone_Vec__Two(/,/^}/s/ptr @__nurl_cloneptr_Two/ptr null/'
OPC="$D/a_clone_of_what_may_be_none.nu"
"$NURLC" "$OPC" > "$TMP/raw.ll" && "$NURLC" --emit-core "$OPC" > "$TMP/raw.core"
OPT=__nurl_clone_w__opt.String; RES=__nurl_clone_w__opt.String.String
# (`--fn` of the first name takes the second in too: the whole module is asked)
opt1() {  # opt1 <name> <the ones of the two that are validated> <sed program>
  sed "$3" "$TMP/raw.ll" > "$TMP/raw_e.ll"
  if [ -n "$3" ] && cmp -s "$TMP/raw.ll" "$TMP/raw_e.ll"; then echo "FAIL: $1: the edit did not apply"; fail=1; return; fi
  local f bad=""
  "$NURL_CERT" tv "$TMP/raw_e.ll" --sums "$TMP/raw.core" --verbose > "$TMP/opt.txt"
  for f in "$OPT" "$RES"; do
    if [[ " $2 " == *" $f "* ]]; then
      # (in the module, with a graph the kernel takes, and no word against it)
      vok "$f" "$TMP/raw_e.ll" --sums "$TMP/raw.core" && grep -qx " *-- $f" "$TMP/vok_drops.lean" || bad="$bad $f"
    else
      grep -q "^unsupported: $f: \|^mismatch: $f " "$TMP/opt.txt" || bad="$bad $f"
    fi
  done
  if [ -z "$bad" ]; then echo "ok: $1"; else echo "FAIL: $1:$bad"; fail=1; fi
}
opt1 a_clone_of_an_option_and_of_one_or_the_other "$OPT $RES" ''
opt1 a_clone_that_asks_the_wrong_way_round "" '/@__nurl_clone_w__opt/,/^}/s/label %s, label %n$/label %n, label %s/'
opt1 a_clone_of_an_option_that_hands_back_what_is_there "" '/@__nurl_clone_w__opt/,/^}/s/^\(  ret .*\) %ps$/\1 %v/'
opt1 a_clone_of_one_or_the_other_that_copies_the_first_alone "$OPT" '/@__nurl_clone_w__opt\.String\.String(/,/^}/s/^\(  ret .*\) %es$/\1 %v/'
opt1 a_clone_that_copies_what_is_not_there_in_place_of_what_is "$OPT" '/@__nurl_clone_w__opt\.String\.String(/,/^}/{s/ %v, 2$/ %v, 1/; s/ %ec, 2$/ %ec, 1/}'
opt1 a_clone_of_an_option_that_copies_where_there_is_none "$RES" '/@__nurl_clone_w__opt\.String(/,/^}/{/^n:$/,/^}/s/^  ret \(.*\) %v$/  %np = extractvalue \1 %v, 1\n  %nc = call %String @__nurl_clone_String(%String %np)\n  %ns = insertvalue \1 %v, %String %nc, 1\n  ret \1 %ns/}'
# …and what it has made is in the panic journal where the copy of a later part may panic
# (AGORA-2055); a part whose copy may is made first. Each edit leaves something to nobody.
CPY="$D/a_copy_that_may_stop_with_a_part_made.nu"
"$NURLC" "$CPY" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$CPY" > "$TMP/pnc.core"
pnc1 a_copy_whose_first_part_alone_may_panic "$ONE" '' __nurl_clone_Oud
pnc1 a_copy_whose_last_part_alone_may_panic "$ONE" '' __nurl_clone_Duo
pnc1 a_copy_with_a_part_made_where_the_next_one_may_panic "validated 0," '{s/ %Duo %v, 1$/ %Duo %v, 0/; s/%Num/%Str_/g; s/%String/%Num/g; s/%Str_/%String/g; s/clone_Num/clone_Str_/g; s/clone_String/clone_Num/g; s/clone_Str_/clone_String/g; s/ %d1, 1$/ %d1, 0/; s/ %d2, 0$/ %d2, 1/; s/ %d4, 0$/ %d4, 1/}' __nurl_clone_Duo
pnc1 a_copy_with_its_parts_made_before_one_is_put_in "validated 0," '{/^  %d2 = /d; s/^\(  %d3 = extractvalue %Oud\) %d2,/\1 %v,/; s/^  %d4 = .*/&\n  %d2 = insertvalue %Oud %v, %Num %d1, 0/}' __nurl_clone_Oud
CPT="$D/a_copy_that_may_stop_twice.nu"
"$NURLC" "$CPT" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$CPT" > "$TMP/pnc.core"
pnc1 a_copy_with_its_first_part_in_the_journal "$ONE" '' __nurl_clone_Trio
pnc1 a_copy_with_its_first_part_in_no_journal "validated 0," '{/@nurl_journal_push_drop2(/d}' __nurl_clone_Trio
pnc1 a_copy_with_its_first_part_out_of_the_journal_too_soon "validated 0," '{/@nurl_journal_forget_slot(/d; s/^  call void @nurl_journal_push_drop2(ptr \(%j[0-9]*\), .*/&\n  call void @nurl_journal_forget_slot(ptr \1)/}' __nurl_clone_Trio
pnc1 a_copy_with_its_first_part_in_the_journal_for_good "validated 0," '{/@nurl_journal_forget_slot(/d}' __nurl_clone_Trio
CPC="$D/a_copy_made_through_a_closure.nu"
"$NURLC" "$CPC" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$CPC" > "$TMP/pnc.core"
pnc1 a_copy_the_runtime_makes_of_a_struct "$ONE" '' __nurl_clone_Duo
pnc1 a_part_in_the_journal_where_the_next_one_may_panic "$ONE" '' __nurl_fn.pair
pnc1 a_part_in_the_journal_before_it_is_put_in "$ONE" '{/^  %r[0-9]* = insertvalue %Duo zeroinitializer, /{h;d}; /@nurl_journal_push_drop2(/G}' __nurl_fn.pair
pnc1 a_part_in_no_journal_where_the_next_one_may_panic "validated 0," '{/@nurl_journal_push_drop2(/d}' __nurl_fn.pair
cenv_of() { sed -n "s/^define .*@\(__cenv_$1\.__closure_[0-9]*\)(.*/\1/p" "$TMP/pnc.ll" | sed -n "$2p"; }
pnc1 an_environment_copied_with_what_may_not_panic "$ONE" '' "$(cenv_of clone 2)"
pnc1 an_environment_whose_one_capture_may_panic "$ONE" '' "$(cenv_of clone 1)"
pnc1 a_vec_the_runtime_holds_while_it_copies_the_elements "$ONE" '' __nurl_clone_Vec__Num
pnc1 a_vec_in_hand_where_the_copy_of_an_element_may_panic "validated 0," '{s/@nurl_vec_clone_held(\(.*\), ptr @__jdrop_Vec__Num)/@nurl_vec_clone(\1)/}' __nurl_clone_Vec__Num
pnc1 a_vec_the_runtime_holds_for_the_release_of_another_type "validated 0," '{s/ptr @__jdrop_Vec__Num)/ptr @__jdrop_Num)/}' __nurl_clone_Vec__Num
CPE="$D/an_environment_whose_copy_may_stop.nu"
"$NURLC" "$CPE" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$CPE" > "$TMP/pnc.core"
CEN="$(cenv_of clone 1)"
pnc1 an_environment_with_its_first_capture_in_the_journal "$ONE" '' "$CEN"
pnc1 an_environment_with_its_first_capture_in_no_journal "validated 0," '{/@nurl_journal_push_drop2(/d}' "$CEN"
pnc1 an_environment_with_its_first_capture_released_as_another_type "validated 0," '{s/@__jdrop_String/@__jdrop_Num/}' "$CEN"
pnc1 an_environment_with_its_first_capture_in_the_journal_for_good "validated 0," '{/@nurl_journal_forget_slot(/d}' "$CEN"
pnc1 an_environment_with_another_address_taken_out_of_the_journal "validated 0," '{s/^  call void @nurl_journal_forget_slot(ptr %p1)$/  %h1 = getelementptr { i64, %String, %Num }, ptr %t, i32 1, i32 1\n  call void @nurl_journal_forget_slot(ptr %h1)/}' "$CEN"
pnc1 an_environment_with_the_same_address_named_again "$ONE" '{s/^  call void @nurl_journal_forget_slot(ptr %p1)$/  %h1 = getelementptr { i64, %String, %Num }, ptr %t, i32 0, i32 1\n  call void @nurl_journal_forget_slot(ptr %h1)/}' "$CEN"
pnc1 an_environment_with_its_first_capture_in_the_journal_twice "validated 0," '{s/^  call void @nurl_journal_push_drop2(ptr %p1, .*/&\n&/}' "$CEN"
pnc1 an_environment_with_its_first_capture_in_the_journal_as_another_type_too "validated 0," '{s/^  call void @nurl_journal_push_drop2(ptr %p1, .*/&\n  call void @nurl_journal_push_drop2(ptr %p1, ptr null, ptr @__jdrop_Num)/}' "$CEN"
pnc1 an_environment_with_its_first_capture_copied_and_registered_again "validated 0," '{/^  store %String %n1, /{h;b};/^  call void @nurl_journal_push_drop2(ptr %p1, /{p;x;p;x}}' "$CEN"
pnc1 an_environment_whose_second_way_out_forgets_nothing "validated 0," '{s/^  call void @nurl_journal_forget_slot(ptr %p1)$/  br i1 undef, label %a, label %b\na:\n&\n  ret void\nb:/}' "$CEN"
pnc1 an_environment_with_an_index_of_another_width_taken_for_the_same "validated 0," '{s/^\(  %p1 = getelementptr .*\), i32 0, i32 1$/\1, i128 0, i32 1/;s/^  call void @nurl_journal_forget_slot(ptr %p1)$/  %h1 = getelementptr { i64, %String, %Num }, ptr %t, i12 80, i32 1\n  call void @nurl_journal_forget_slot(ptr %h1)/}' "$CEN"
pnc1 an_environment_with_a_constant_over_a_copy_in_the_journal "validated 0," '{s/^  call void @nurl_journal_push_drop2(ptr %p1, .*/&\n  store %String zeroinitializer, ptr %p1/}' "$CEN"
pnc1 an_environment_whose_first_copy_is_put_in_after_the_second_is_made "validated 0," '{/^  store %String %n1, /{h;d};/^  call void @nurl_journal_push_drop2(ptr %p1, /{H;d};/^  %n2 = /{G}}' "$CEN"
# (…and with a release that is given nothing of what is in the slot)
sed -i '/^define void @__jdrop_String(/,/^}/s/(%String %v)$/(%String zeroinitializer)/' "$TMP/pnc.ll"
pnc1 an_environment_with_its_first_capture_released_by_name_alone "validated 0," '' "$CEN"
sed -i '/^define void @__jdrop_String(/,/^}/{s/^  %v = load /  %x = load /; s/(%String zeroinitializer)$/(%String %v)/; s/^  call void @__nurl_fn.drop__String(/  %v = insertvalue %String zeroinitializer, i8* null, 0\n&/}' "$TMP/pnc.ll"
pnc1 an_environment_with_its_first_capture_loaded_and_not_released "validated 0," '' "$CEN"
# (…or of a part of it: a destructor of that name, and its thunk)
"$NURLC" "$CPE" > "$TMP/pnc.ll"
sed -n '/^define .*@__jdrop_String(/,/^}/{s/__jdrop_String(/__jdrop_String.but0(/;s/drop__String(/drop__String.but0(/;p}' "$TMP/pnc.ll" > "$TMP/pnc.part"
printf 'define void @__nurl_fn.drop__String.but0(%%String %%v) {\nentry:\n  ret void\n}\n' >> "$TMP/pnc.part"
cat "$TMP/pnc.part" >> "$TMP/pnc.ll"
pnc1 an_environment_with_its_first_capture_released_in_part "validated 0," '{s/@__jdrop_String)/@__jdrop_String.but0)/}' "$CEN"
CPF="$D/an_environment_of_closures_whose_copy_may_stop.nu"
"$NURLC" "$CPF" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$CPF" > "$TMP/pnc.core"
CEF="$(cenv_of clone 2)"
pnc1 an_environment_with_a_closure_in_the_journal "$ONE" '' "$CEF"
pnc1 an_environment_with_a_closure_in_no_journal "validated 0," '{/@nurl_journal_push_drop2(/d}' "$CEF"
CPF="$D/a_copy_made_for_a_fiber.nu"
"$NURLC" "$CPF" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$CPF" > "$TMP/pnc.core"
pnc1 a_copy_a_spawn_makes "$ONE" '' __nurl_clone_Duo
pnc1 a_copy_a_spawn_makes_of_an_environment "$ONE" '' "$(cenv_of adopt 1)"
# (AGORA-2059) A slice literal is a value of its function's from where it is made.
SLJ="$D/a_slice_literal_before_a_join.nu"
"$NURLC" "$SLJ" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$SLJ" > "$TMP/pnc.core"
pnc1 a_slice_literal_in_the_journal_over_a_join "$ONE" '' __nurl_fn.joined
pnc1 two_slice_literals_one_after_the_other "$ONE" '' __nurl_fn.two
pnc1 a_slice_literal_released_by_nobody "validated 0," '{/@__dropifv_sl\.i64(/d}' __nurl_fn.joined
pnc1 a_slice_literal_released_twice "validated 0," '{s/^  call void @__dropifv_sl\.i64(.*/&\n&/}' __nurl_fn.joined
pnc1 a_slice_literal_released_on_one_way_alone "validated 0," '{s/^  call void @__dropifv_sl\.i64(.*/  %rc = icmp eq i64 %.n, 3\n  br i1 %rc, label %w1, label %w2\nw1:\n&\n  br label %w2\nw2:/}' __nurl_fn.joined
pnc1 two_slice_literals_of_one_block "validated 0," '{s/^  \(%r[0-9]*\) = insertvalue { i64\*, i64 } undef, i64\* \(%r[0-9]*\), 0$/&\n  %za = insertvalue { i64*, i64 } undef, i64* \2, 0\n  %zb = insertvalue { i64*, i64 } %za, i64 2, 1\n  call void @__dropifv_sl.i64(i1 true, { i64*, i64 } %zb)/}' __nurl_fn.joined
pnc1 two_slice_literals_of_two_casts_of_one_block "validated 0," '{s/^  \(%r[0-9]*\) = bitcast i8\* \(%r[0-9]*\) to i64\*$/&\n  %zc = bitcast i8* \2 to i64*\n  %za = insertvalue { i64*, i64 } undef, i64* %zc, 0\n  %zb = insertvalue { i64*, i64 } %za, i64 2, 1\n  call void @__dropifv_sl.i64(i1 true, { i64*, i64 } %zb)/}' __nurl_fn.joined
pnc1 a_slice_of_a_place_in_a_literal_s_block "validated 0," '{s/^  \(%r[0-9]*\) = bitcast i8\* \(%r[0-9]*\) to i64\*$/&\n  %zc = getelementptr i64, i64* \1, i64 0\n  %za = insertvalue { i64*, i64 } undef, i64* %zc, 0\n  %zb = insertvalue { i64*, i64 } %za, i64 2, 1\n  call void @__dropifv_sl.i64(i1 true, { i64*, i64 } %zb)/}' __nurl_fn.joined
pnc1 a_literal_s_block_freed_by_the_place_of_an_element "validated 0," '{s/^  \(%r[0-9]*\) = bitcast i8\* \(%r[0-9]*\) to i64\*$/&\n  %zc = getelementptr i64, i64* \1, i64 0\n  %zd = bitcast i64* %zc to i8*\n  call void @nurl_free(i8* %zd)/}' __nurl_fn.joined
# (a block from the module's own `nurl_malloc` is no new one)
cp "$TMP/pnc.ll" "$TMP/pnc_rt.ll"
sed 's/^declare i8\* *@nurl_malloc(i64).*/@own.b = global [64 x i8] zeroinitializer\ndefine i8* @nurl_malloc(i64 %n) {\nentry:\n  ret i8* getelementptr ([64 x i8], [64 x i8]* @own.b, i64 0, i64 0)\n}/' "$TMP/pnc_rt.ll" > "$TMP/pnc.ll"
cmp -s "$TMP/pnc.ll" "$TMP/pnc_rt.ll" && { echo "FAIL: a_slice_literal_of_the_module_s_own_malloc: the edit did not apply"; fail=1; }
pnc1 a_slice_literal_of_the_module_s_own_malloc "validated 0," '' __nurl_fn.joined
cp "$TMP/pnc_rt.ll" "$TMP/pnc.ll"
pnc1 a_slice_literal_in_no_journal_where_a_call_may_panic "validated 0," '{/@nurl_journal_push_drop2(/d}' __nurl_fn.joined
SLC="$D/a_copy_of_a_slice_of_numbers.nu"
"$NURLC" "$SLC" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$SLC" > "$TMP/pnc.core"
pnc1 a_copy_of_a_slice_of_numbers "$ONE" '' __nurl_clone_sl.i64
pnc1 a_copy_of_a_slice_that_is_the_argument_s_block "validated 0," 's/ptr %raw, 0/ptr %dp, 0/' __nurl_clone_sl.i64
pnc1 a_copy_of_a_slice_of_too_few_bytes "validated 0," 's/, i64 %sz)$/, i64 %n)/' __nurl_clone_sl.i64
# (AGORA-2051) One more owner of a state that may hold a view: its caller's own, though the core
# IR says that it holds what the parameter views (`rviews=:%0`)
CPO="$D/one_more_owner_of_a_state_with_a_closure.nu"
"$NURLC" "$CPO" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$CPO" > "$TMP/pnc.core"
pnc1 one_more_owner_handed_on "$ONE" '' __nurl_fn.another
pnc1 one_more_owner_made_by_a_clone_helper "$ONE" '' __nurl_clone_Hd
pnc1 one_more_owner_kept_and_released "$ONE" '' __nurl_fn.size
pnc1 one_more_owner_that_is_the_parameter "validated 0, unsupported 0, mismatch 1" '{/Hd_share/d;s/ret %Hd %r8/ret %Hd %r7/}' __nurl_fn.another
pnc1 one_more_owner_released_and_handed_on "validated 0, unsupported 0, mismatch 1" 's/^  ret %Hd %r8/  call void @__nurl_fn.drop__Hd(%Hd %r8)\n&/' __nurl_fn.another
pnc1 one_more_owner_and_another_to_nobody "validated 0, unsupported 0, mismatch 1" 's/^  ret %Hd %r8/  %r9 = call %Hd @__nurl_fn.Hd_share(%Hd %r7)\n&/' __nurl_fn.another
pnc1 one_more_owner_not_released_on_one_way "validated 0, unsupported 0, mismatch 1" '{/^then_1:/,/ret/{/dropif/d}}' __nurl_fn.size
# (AGORA-2059) …and a call of the name that the checker gives a slice literal, in the module itself
pnc1 a_call_of_the_checker_s_own_name "validated 0, unsupported 1" 's/@__nurl_fn.Hd_share(%Hd %r7)/@__tv.slice_literal()/' __nurl_fn.another
SLB="$D/slice_literals_on_both_ways_in_a_loop.nu"
"$NURLC" "$SLB" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$SLB" > "$TMP/pnc.core"
pnc1 slice_literals_on_both_ways_in_a_loop "$ONE" '' __nurl_fn.body
# (AGORA-2112) What a function takes is its own from the start, whether or not a line names it
TNL="$D/a_text_taken_and_not_looked_at.nu"
"$NURLC" "$TNL" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$TNL" > "$TMP/pnc.core"
pnc1 a_text_taken_and_released "$ONE" '' __nurl_fn.gone
pnc1 a_text_taken_that_no_line_names "validated 0," '{/%r0/d}' __nurl_fn.gone
pnc1 a_text_taken_and_released_on_one_way_alone "validated 0," '{/ = alloca \|^  store \|@__dropif_/d; s/^  ret i64 \(.*\)$/  %w = icmp eq i64 %.k, 3\n  br i1 %w, label %w1, label %w2\nw1:\n  call void @__dropifv_String(i1 true, %String %.a)\n  br label %w2\nw2:\n&/}' __nurl_fn.gone
pnc1 a_raw_text_kept_a_view_of "$ONE" '' __nurl_fn.named
# (…and is no mismatch in a module that releases a raw text somewhere: there `i8*` is a type
# that owns)
cp "$TMP/pnc.ll" "$TMP/pnc_rt.ll"
printf 'define void @__dropifv_rawstr(i1 %%c, i8* %%v) {\nentry:\n  call void @nurl_free(i8* %%v)\n  ret void\n}\ndefine void @__nurl_fn.uses_it(i8* %%.v) {\nentry:\n  call void @__dropifv_rawstr(i1 true, i8* %%.v)\n  ret void\n}\n' >> "$TMP/pnc.ll"
pnc1 a_raw_text_kept_a_view_of_where_others_are_owned "validated 0, unsupported 1, mismatch 0" '' __nurl_fn.named
cp "$TMP/pnc_rt.ll" "$TMP/pnc.ll"
# A buffer given the name of another type (`( Vec u8 )` to `String`) is the same value yet
pnc1 a_buffer_made_a_string "$ONE" '' __nurl_fn.string_from
SFS="$(sed -n '/@__nurl_fn\.string_from(/,/^}/s/^  %[a-z0-9]* = getelementptr %Vec__u8, ptr \(%r[0-9]*\), i32 0, i32 0$/\1/p' "$TMP/pnc.ll")"
pnc1 a_buffer_released_and_handed_back_as_a_string "validated 0," '{s/^\(  %r[0-9]*\) = insertvalue %String zeroinitializer, i8\* \(%r[0-9]*\), 0$/&\n  call void @__dropif_Vec__u8(i1 true, ptr '"$SFS"')/}' __nurl_fn.string_from
pnc1 a_buffer_released_and_handed_back_through_a_cast "validated 0," '{s/^\(  %r[0-9]*\) = insertvalue %String zeroinitializer, i8\* \(%r[0-9]*\), 0$/  %zc = ptrtoint i8* \2 to i64\n  %zp = inttoptr i64 %zc to i8*\n\1 = insertvalue %String zeroinitializer, i8* %zp, 0\n  call void @__dropif_Vec__u8(i1 true, ptr '"$SFS"')/}' __nurl_fn.string_from
pnc1 a_buffer_released_and_handed_back_through_a_local "validated 0," '{s/^\(  %r[0-9]*\) = insertvalue %String zeroinitializer, i8\* \(%r[0-9]*\), 0$/  %zl = alloca i8*\n  store i8* \2, i8** %zl\n  %zp = load i8*, i8** %zl\n\1 = insertvalue %String zeroinitializer, i8* %zp, 0\n  call void @__dropif_Vec__u8(i1 true, ptr '"$SFS"')/}' __nurl_fn.string_from
CNM="$D/a_copy_not_made_cannot_panic.nu"
"$NURLC" "$CNM" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$CNM" > "$TMP/pnc.core"
pnc1 a_copy_not_made_cannot_panic "$ONE" '' __nurl_fn.keep
pnc1 a_copy_that_is_made_may "validated 0," '{s/@__nurl_cloneif_Num(i1 %[a-z0-9]*,/@__nurl_cloneif_Num(i1 true,/}' __nurl_fn.keep
# A new value lent in an option: let go of once, after the call, and in the journal over it
LNO="$D/a_new_value_lent_in_an_option.nu"
"$NURLC" "$LNO" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$LNO" > "$TMP/pnc.core"
pnc1 a_new_value_lent_in_an_option "$ONE" '' __nurl_fn.both
pnc1 a_new_value_lent_and_kept "validated 0," '{/@__dropifv_Mark(/d}' __nurl_fn.both
pnc1 a_new_value_lent_and_released_twice "validated 0," '{s/^  call void @__dropifv_Mark(.*/&\n&/}' __nurl_fn.both
pnc1 a_new_value_lent_and_released_before "validated 0," "{/@__dropifv_Mark(/d; s/^  %r[0-9]* = call i64 @__nurl_fn.start(/$(sed -n '/@__nurl_fn\.both(/,/^}/{/@__dropifv_Mark(/{s/[&/]/\\&/g;p}}' "$TMP/pnc.ll")\n&/}" __nurl_fn.both
pnc1 a_new_value_lent_and_in_no_journal "validated 0," '{/@nurl_journal_push_drop2(ptr %j/d; /@nurl_journal_forget_slot(ptr %j/d}' __nurl_fn.both
# (AGORA-1534) A call's result released but for the field read out of it: the field is the function's
# from there on, and the rest is released once, by a helper of the type's own (AGORA-1475)
FNC="$D/field_with_no_copy_taken_out_of_a_call_s_result.nu"
"$NURLC" "$FNC" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$FNC" > "$TMP/pnc.core"
pnc1 a_field_taken_out_of_a_call_s_result "$ONE" '' __nurl_fn.taken
pnc1 a_field_taken_and_the_rest_released_twice "validated 0," '{s/^  call void @__nurl_fn\.drop__Pair\.but1\.if(.*/&\n&/}' __nurl_fn.taken
pnc1 a_field_taken_and_the_rest_kept "validated 0," '{/@__nurl_fn\.drop__Pair\.but1\.if(/d}' __nurl_fn.taken
pnc1 a_field_taken_and_the_rest_released_never "validated 0," '{s/but1\.if(i1 true/but1.if(i1 false/}' __nurl_fn.taken
pnc1 a_field_taken_and_released_twice "validated 0," '{s/^  call void @__dropif_Conn(.*/&\n&/}' __nurl_fn.taken
pnc1 a_field_taken_and_kept "validated 0," '{/@__dropif_Conn(/d}' __nurl_fn.taken
pnc1 a_field_taken_and_the_whole_released "validated 0," '{s/^\(  call void @\)__nurl_fn\.drop__Pair\.but1\.if(i1 true, \(.*\)$/&\n\1__nurl_fn.drop__Pair(\2/}' __nurl_fn.taken
pnc1 a_field_taken_and_another_left "validated 0," '{s/drop__Pair\.but1\.if/drop__Pair.but0.if/}' __nurl_fn.taken
pnc1 a_field_taken_and_another_read "validated 0," '{s/\(= extractvalue %Pair %r[0-9]*\), 1$/\1, 0/}' __nurl_fn.taken
# (AGORA-2130) A slot with no drop flag in the panic journal: always owned, till it is handed on
AHO="$D/a_value_always_handed_on.nu"
"$NURLC" "$AHO" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$AHO" > "$TMP/pnc.core"
AHS="$(sed -n '/@__nurl_fn\.built(/,/^}/s/^  call void @nurl_journal_push_drop2(ptr \(%r[0-9]*\), ptr null, .*/\1/p' "$TMP/pnc.ll")"
AHF="  call void @nurl_journal_forget_slot(ptr $AHS)"
pnc1 a_value_always_handed_on "$ONE" '' __nurl_fn.built
pnc1 a_value_always_handed_on_in_no_journal "validated 0," '{/@nurl_journal_push_drop2(/d; /@nurl_journal_forget_slot(/d}' __nurl_fn.built
pnc1 a_value_always_handed_on_left_in_the_journal "validated 0," '{/@nurl_journal_forget_slot(/d}' __nurl_fn.built
pnc1 a_value_always_handed_on_out_of_the_journal_at_once "validated 0," "{/@nurl_journal_forget_slot(/d; s/^  call void @nurl_journal_push_drop2(.*/&\n$AHF/}" __nurl_fn.built
pnc1 a_value_always_handed_on_in_the_journal_twice "validated 0," '{s/^  call void @nurl_journal_push_drop2(.*/&\n&/}' __nurl_fn.built
pnc1 a_value_always_handed_on_as_another_type "validated 0," '{s/@__jdrop_Vec__i64)/@__jdrop_String)/}' __nurl_fn.built
pnc1 a_value_always_handed_on_and_released "validated 0," "{s/^  ret %Vec__i64 /  call void @__dropif_Vec__i64(i1 true, ptr $AHS)\n&/}" __nurl_fn.built
pnc1 a_value_always_handed_on_and_kept "validated 0," '{s/^  ret %Vec__i64 .*/  ret %Vec__i64 zeroinitializer/}' __nurl_fn.built
# …and no slot of a frame that is gone, whatever it holds: here a view of a capture, its flag down
MVR="$ROOT/tools/fuzz/holes/moved_release_of_a_vec_whose_destructor_panics_runs_clean.nu"
"$NURLC" "$MVR" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$MVR" > "$TMP/pnc.core"
MVF="$(awk '/^define.*@__closure_/{match($0,/__closure_[0-9]+/); n=substr($0,RSTART,RLENGTH); v=0} /@__nurl_fn\.vec_truncate__Bomb\(/{v=1} /@nurl_journal_forget_slot\(/{ if (v && n) { print n; exit } } /^}/{n=""}' "$TMP/pnc.ll")"
pnc1 a_view_in_the_journal_with_its_flag_down "$ONE" '' "$MVF"
pnc1 a_view_left_in_the_journal "validated 0," '{/@nurl_journal_forget_slot(/d}' "$MVF"
# (AGORA-2137) A destructor of the program's own: its parameter is in the journal with the release of
# the parts, which is what a panic of its body leaves to do
pnc1 a_destructor_of_the_programs_own "$ONE" '' __nurl_fn.drop__Bomb
pnc1 a_destructor_a_panic_would_run_again "validated 0," '{s/@__jglue_Bomb)/@__jdrop_Bomb)/}' __nurl_fn.drop__Bomb
pnc1 a_destructor_in_no_journal "validated 0," '{/@nurl_journal_push_drop2(/d; /@nurl_journal_forget_slot(/d}' __nurl_fn.drop__Bomb
pnc1 a_destructor_left_in_the_journal "validated 0," '{/@nurl_journal_forget_slot(/d}' __nurl_fn.drop__Bomb
pnc1 a_destructor_that_keeps_the_parts "validated 0," '{/@__nurl_fn\.drop_glue__Bomb(/d}' __nurl_fn.drop__Bomb
pnc1 a_destructor_that_releases_the_parts_twice "validated 0," '{s/^  call void @__nurl_fn\.drop_glue__Bomb(.*/&\n&/}' __nurl_fn.drop__Bomb
# …and nowhere else: a panic would leave the destructor out
pnc1 a_value_in_the_journal_whose_destructor_a_panic_leaves_out "validated 0," '{s/@__jdrop_\([A-Za-z_]*\))/@__jglue_\1)/}' "$MVF"
# …a release that its constant flag makes none is nothing, and one that is is asked for
AGP="$ROOT/compiler/tests/argument_place_until_the_call.nu"
"$NURLC" "$AGP" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$AGP" > "$TMP/pnc.core"
pnc1 a_release_of_the_parts_that_is_none "$ONE" '' __nurl_fn.eat
pnc1 a_release_of_the_parts_of_a_value_handed_on "validated 0," '{s/@__glueif_K(i1 false,/@__glueif_K(i1 true,/}' __nurl_fn.eat
# …and an option's helper is named by its layout; a flag that nobody reads the journal by is none
FRB="$ROOT/compiler/tests/front_basic.nu"
"$NURLC" "$FRB" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$FRB" > "$TMP/pnc.core"
pnc1 an_option_and_a_flag_in_a_journal_nobody_reads "$ONE" '' __nurl_fn.front_pool_take__Mine
pnc1 an_option_in_the_journal_as_another "validated 0," '{s/@__jdrop___opt\.Vec__Mine)/@__jdrop_Vec__Mine)/}' __nurl_fn.front_pool_take__Mine
# …and where no `recover` is over the function, its journal is read by nobody: a slot that is the
# journal's alone is no slot of the graph; one the function uses besides is
DVD="$ROOT/tools/fuzz/holes/destructor_pushing_into_its_own_vec_and_deque_while_cleared_runs_clean.nu"
"$NURLC" "$DVD" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$DVD" > "$TMP/pnc.core"
DVS="$(sed -n '/@__nurl_fn\.dnode(/,/^}/s/^  call void @nurl_journal_push_drop2(ptr \(%j[0-9]*\), .*@__jdrop_String)$/\1/p' "$TMP/pnc.ll")"
DVV="$(sed -n '/@__nurl_fn\.dnode(/,/^}/s/^  \(%r[0-9]*\) = call %String @__nurl_fn\.string_from(.*/\1/p' "$TMP/pnc.ll")"
DVE="s/^  call void @nurl_journal_forget_slot(ptr $DVS)/&\n"
pnc1 a_copy_only_the_journal_has "$ONE" '' __nurl_fn.dnode
pnc1 a_copy_the_journal_had_released_too "validated 0," "{$DVE  call void @__dropif_String(i1 true, ptr $DVS)/}" __nurl_fn.dnode
pnc1 a_value_the_journal_has_a_copy_of_released_too "validated 0," "{$DVE  call void @__dropifv_String(i1 true, %String $DVV)/}" __nurl_fn.dnode
pnc1 a_value_the_journal_has_a_copy_of_never_handed_on "validated 0," '{/@__nurl_fn\.deque_push_back__DNode(/d}' __nurl_fn.dnode
# …and none but the function's own: what is stored at another's address is handed on
DVH="$(sed -n '/@__nurl_fn\.dnode(/,/^}/s/^  \(%r[0-9]*\) = call %Rc__Deque__DNode @__nurl_fn\.rc_clone__.*/\1/p' "$TMP/pnc.ll")"
pnc1 a_value_put_where_only_the_journal_looks_and_not_the_functions_own "validated 0," "{s/^  $DVH = call .*/&\n  store %Rc__Deque__DNode $DVH, ptr @zz\n  call void @nurl_journal_push_drop2(ptr @zz, ptr null, ptr @__jdrop_Rc__Deque__DNode)\n  call void @nurl_journal_forget_slot(ptr @zz)/}" __nurl_fn.dnode
# (AGORA-2134) A call's result a slot took over: its register names the slot's value from there
TKO="$D/a_value_a_slot_took_over.nu"
"$NURLC" "$TKO" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$TKO" > "$TMP/pnc.core"
TKV="$(sed -n '/@__nurl_fn\.took(/,/^}/s/^  \(%r[0-9]*\) = call %Vec__i64 @__nurl_fn\.made(.*/\1/p' "$TMP/pnc.ll")"
TKR='^  call void @__dropif_Vec__i64(i1 true, .*'
pnc1 a_value_a_slot_took_over "$ONE" '' __nurl_fn.took
pnc1 a_value_a_slot_took_over_released_by_its_register_too "validated 0," "{s/$TKR/  call void @__dropifv_Vec__i64(i1 true, %Vec__i64 $TKV)\n&/}" __nurl_fn.took
pnc1 a_value_a_slot_took_over_read_by_its_register_after "validated 0," "{s/$TKR/&\n  %zz = call i64 @__nurl_fn.vec_len__i64(%Vec__i64 $TKV)/}" __nurl_fn.took
pnc1 a_value_a_slot_took_over_in_a_second_slot "validated 0," "{s/^entry:/&\n  %zs = alloca %Vec__i64/; s/$TKR/  store %Vec__i64 $TKV, ptr %zs\n&\n  call void @__dropif_Vec__i64(i1 true, ptr %zs)/}" __nurl_fn.took
# …and what is written in the program itself is nobody's to release
TKC='%zl = getelementptr [4 x i8], [4 x i8]* @.zz, i64 0, i64 0'
pnc1 a_text_of_the_program_freed "validated 0," "{s/$TKR/&\n  $TKC\n  call void @nurl_free(i8* %zl)/}" __nurl_fn.took
pnc1 a_text_of_the_program_released_as_an_environment "validated 0," "{s/$TKR/&\n  $TKC\n  call void @nurl_closure_drop(i8* %zl)/}" __nurl_fn.took
# (AGORA-2139) …nor is an address made of a number, or read out of memory nothing here follows, in
# checked code; `unsafe` code answers for its own, and the verdict names it
pnc1 a_number_freed_in_checked_code "validated 0," "{s/$TKR/&\n  %zi = inttoptr i64 %.n to i8*\n  call void @nurl_free(i8* %zi)/}" __nurl_fn.took
pnc1 an_address_out_of_memory_freed_in_checked_code "validated 0," "{s/$TKR/&\n  %zi = inttoptr i64 %.n to i8**\n  %zv = load i8*, i8** %zi\n  %zs = select i1 true, i8* %zv, i8* null\n  call void @nurl_closure_drop(i8* %zs)/}" __nurl_fn.took
RBL="$ROOT/tools/fuzz/holes/parked_drop_registration_never_forgotten.nu"  # (it has the library's RawBlock)
"$NURLC" "$RBL" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$RBL" > "$TMP/pnc.core"
case "$("$NURL_CERT" tv "$TMP/pnc.ll" --sums "$TMP/pnc.core" --core "$TMP/pnc.core" --fn __nurl_fn.drop__RawBlock -v)" in *"assumed: __nurl_fn.drop__RawBlock (unsafe) releases what nothing here follows: 1"*"$ONE"*) echo "ok: a_library_block_freed_by_its_address_is_named" ;; *) echo "FAIL: a_library_block_freed_by_its_address_is_named"; fail=1 ;; esac
# (AGORA-2140) A line that says no run comes there: behind a call that does not return, or past every
# value of a tag. A run that came there would be LLVM's to continue as it likes
ENR="$D/an_end_no_run_comes_to.nu"
"$NURLC" "$ENR" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$ENR" > "$TMP/pnc.core"
for fn in no_way held given asked way; do pnc1 "an_end_no_run_comes_to_$fn" "$ONE" '' "__nurl_fn.$fn"; done
pnc1 an_end_with_no_panic_before_it "validated 0," '{/@__nurl_fn\.panic(/d}' __nurl_fn.held
pnc1 an_end_after_a_function_that_returns "validated 0," '{s/call void @__nurl_fn\.no_way(i64 %\.n)/%zz = call i64 @__nurl_fn.held(i64 %.n)/}' __nurl_fn.given
pnc1 an_end_after_one_value_of_an_option_asked_twice "validated 0," '{s/icmp eq i1 \(%r[0-9]*\), 0/icmp eq i1 \1, 1/}' __nurl_fn.asked
pnc1 an_end_after_another_tag_is_asked "validated 0," '{s/extractvalue { i1, i64 } %\.x, 0/&/; s/^  \(%r[0-9]*\) = icmp eq i1 %r[0-9]*, 0$/  \1 = icmp eq i1 %zz, 0/}' __nurl_fn.asked
pnc1 an_end_after_all_but_one_value_of_an_enum "validated 0," '{s/\(icmp eq i64 %r[0-9]*\), 2$/\1, 3/}' __nurl_fn.way
pnc1 an_end_on_the_side_a_constant_takes "validated 0," '{s/^  br i1 %r[0-9]*, label %arm_2, label %next_3$/  br i1 false, label %arm_2, label %match_end_1/}' __nurl_fn.asked
pnc1 an_end_that_a_second_way_leads_to "validated 0," '{s/^  br i1 \(%r[0-9]*\), label %arm_2, label %next_3$/  br i1 \1, label %match_end_1, label %next_3/}' __nurl_fn.asked
# (AGORA-2156) The destructor of a counted handle: every path of what lets its block go is read. The
# share goes once, or there is no block; the last one's value is moved out, then the block freed, once
bxc() {  # bxc <name> <the last line's start> <sed program> <the function edited> <the handle's destructor>
  sed "/@${4//./\\.}(/,/^}/${3:-s/^//}" "$TMP/pnc.ll" > "$TMP/pnc_e.ll"
  if [ -n "$3" ] && cmp -s "$TMP/pnc.ll" "$TMP/pnc_e.ll"; then echo "FAIL: $1: the edit did not apply"; fail=1; return; fi
  local out; out="$("$NURL_CERT" tv "$TMP/pnc_e.ll" --sums "$TMP/pnc.core" --core "$TMP/pnc.core" --journal --fn "$5" -v)"
  case "$out" in *assumed:*) echo "FAIL: $1: something is assumed"; fail=1; return ;; esac
  case "$(echo "$out" | tail -1)" in "$2"*) echo "ok: $1" ;; *) echo "FAIL: $1"; fail=1 ;; esac
}
LHS="$ROOT/tools/fuzz/holes/library_handle_sent_on_a_channel_while_a_share_stays.nu"
"$NURLC" "$LHS" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$LHS" > "$TMP/pnc.core"
BXR=__nurl_fn.rcbox_release__MutexImpl; BXS=__nurl_fn.Shared_drop__MutexImpl; BXB=__nurl_fn.Box_drop__DqCtl
for fn in $BXS $BXR $BXB; do pnc1 "a_counted_block_let_go_by_$fn" "$ONE" '' "$fn"; done
bxc a_counted_block_never_freed "validated 0," '{/@nurl_free(/d}' $BXR $BXS
bxc a_counted_block_freed_twice "validated 0," '{s/^  call void @nurl_free(.*/&\n&/}' $BXR $BXS
bxc a_counted_block_freed_by_one_who_is_not_the_last "validated 0," '{s/icmp ne i64 0, %r2/icmp eq i64 0, %r2/}' $BXR $BXS
bxc a_counted_block_freed_whoever_is_the_last "validated 0," '{s/^  ret void/  call void @nurl_free(i8* %r1)\n&/}' $BXR $BXS
bxc a_counted_block_whose_share_goes_twice "validated 0," '{s/^  %r2 = call i64 @nurl_rc_release(\(.*\))/&\n  %zz = call i64 @nurl_rc_release(\1)/}' $BXR $BXS
bxc a_counted_block_released_where_there_is_none "validated 0," '{s/icmp eq i64 0, %\.p/icmp ne i64 0, %.p/}' $BXR $BXS
bxc a_counted_block_whose_value_stays_in_it "validated 0," '{/zeroinitializer, ptr/d}' $BXR $BXS
bxc a_counted_block_read_after_it_is_freed "validated 0," '{s/^  call void @nurl_free(i8\* \(%r[0-9]*\))/&\n  %zz = load i8, i8* \1/}' $BXR $BXS
bxc a_counted_block_still_owed_at_a_call_that_may_panic "validated 0," '{s/^  %r1 = .*/  call void @nurl_panic(i8* null)\n&/}' $BXR $BXS
bxc a_handle_whose_block_nobody_lets_go "validated 0," '{/@__nurl_fn\.rcbox_release__/d}' $BXS $BXS
bxc a_handle_whose_block_goes_twice "validated 0," '{s/^  call void @__nurl_fn\.rcbox_release__.*/&\n&/}' $BXS $BXS
bxc a_handle_whose_block_goes_as_another_type "validated 0," '{s/rcbox_release__MutexImpl/rcbox_release__CondImpl/}' $BXS $BXS
bxc a_box_never_freed "validated 0," '{/@nurl_free(/d}' $BXB $BXB
bxc a_box_freed_with_its_value_in_it "validated 0," '{/zeroinitializer, ptr/d}' $BXB $BXB
# (AGORA-2164) A value read in place out of memory: its slot, with no flag, is a view, while the value
# stays where it lies and is only read
VRP="$D/a_value_read_in_place.nu"
"$NURLC" "$VRP" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$VRP" > "$TMP/pnc.core"
VRF=__nurl_fn.found.ctl; VRS='^  \(store %Row \(%r[0-9]*\), %Row\* \(%r[0-9]*\)\)$'; VRG='s/^  \(%r[0-9]*\) = getelementptr %Row, %Row\* \(.*\)$/&\n  %zg = getelementptr %Row, %Row* \2/'
VRH='s/^  \(%r[0-9]*\) = getelementptr %Row, %Row\* \(%r[0-9]*\), .*$/  %zh = getelementptr %Row, %Row* \2, i64 0\n&/'
pnc1 a_value_read_in_place "$ONE" '' $VRF
pnc1 a_value_read_in_place_released_by_its_slot "validated 0," "{s/$VRS/&\n  call void @__dropif_Row(i1 true, ptr \3)/}" $VRF
pnc1 a_value_read_in_place_released_by_its_register "validated 0," "{s/$VRS/&\n  call void @__dropifv_Row(i1 true, %Row \2)/}" $VRF
pnc1 a_value_read_in_place_given_to_one_that_takes_it "validated 0," "{s/$VRS/&\n  call void @__nurl_fn.drop__Row(%Row \2)/}" $VRF
pnc1 a_value_read_in_place_put_elsewhere "validated 0," "{s/$VRS/&\n  store %Row \2, ptr %zq/}" $VRF
pnc1 a_value_read_in_place_and_the_place_emptied "validated 0," "{$VRG; s/$VRS/&\n  store %Row zeroinitializer, ptr %zg/}" $VRF
pnc1 a_value_read_in_place_and_memory_freed "validated 0," "{s/$VRS/&\n  %zi = inttoptr i64 64 to i8*\n  call void @nurl_free(i8* %zi)/}" $VRF
pnc1 a_value_read_in_place_and_a_part_of_it_emptied "validated 0," "{$VRG; s/$VRS/&\n  %zb = bitcast %Row* %zg to i8**\n  store i8* null, i8** %zb/}" $VRF
pnc1 a_value_read_in_place_and_its_address_given_on "validated 0," "{$VRH; s/$VRS/&\n  call void @__nurl_fn.zz(ptr %zh)/}" $VRF
pnc1 a_value_read_in_place_and_its_address_given_on_by_a_slot "validated 0," "{s/^entry:$/&\n  %zsl = alloca ptr/; $VRH; s/$VRS/&\n  store ptr %zh, ptr %zsl\n  %zal = load ptr, ptr %zsl\n  call void @__nurl_fn.zz(ptr %zal)/}" $VRF
pnc1 a_value_read_in_place_and_its_address_kept_in_memory "validated 0," "{s/^entry:$/&\n  %zm = call i8* @nurl_alloc(i64 8)/; $VRH; s/$VRS/&\n  store ptr %zh, ptr %zm/}" $VRF
pnc1 a_value_read_in_place_and_a_number_put_over_it "validated 0," "{$VRH; s/$VRS/&\n  %zn = getelementptr i64, ptr %zh, i64 0\n  store i64 0, i64* %zn/}" $VRF
pnc1 a_value_read_in_place_and_changed_by_the_runtime "validated 0," "{s/$VRS/&\n  %zp = extractvalue %Row \2, 0, 0\n  call void @nurl_vec_slot_clear_if(i1 zeroext true, i8* %zp, i64 0, i64 8, i64 0, i64 8)/}" $VRF
# (AGORA-2172) A value put into memory where another was taken out goes with the place; the old one is
# owed as any value is
VPA="$D/a_value_put_where_another_was.nu"
"$NURLC" "$VPA" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$VPA" > "$TMP/pnc.core"
VPF=__nurl_fn.rename; VPO='call void @__dropifv_String(i1 true, %String %r6)'
pnc1 a_value_put_where_another_was "$ONE" '' $VPF
pnc1 a_value_put_where_another_was_never_released "validated 0," "{/$VPO/d}" $VPF
pnc1 a_value_put_where_another_was_released_twice "validated 0," "{s/^  $VPO/&\n&/}" $VPF
pnc1 a_value_put_where_another_was_and_released "validated 0," '{s/^  store %String \(%r[0-9]*\), .*/&\n  call void @__dropifv_String(i1 true, %String \1)/}' $VPF
pnc1 a_value_put_where_another_was_twice "validated 0," '{s/^  store %String .*/&\n&/}' $VPF
pnc1 a_value_put_where_another_place_was_emptied "validated 0," '{s/^  %r6 = load %String, %String\* %r5/  %zg = getelementptr %Named, %Named* %.x, i32 0, i32 1\n  %r6 = load %String, %String* %zg/}' $VPF
# (…and where it is a slot of the function's that nothing was put in, there is none to take out)
cp "$TMP/pnc.ll" "$TMP/pnc_was.ll"
cat >> "$TMP/pnc.ll" <<'EOF'
define void @__nurl_fn.probe(%String %new) {
entry:
  %saved = alloca %String
  %local = alloca [1 x %String]
  %p = getelementptr [1 x %String], ptr %local, i32 0, i32 0
  %old = load %String, ptr %p
  store %String %old, ptr %saved
  store %String zeroinitializer, ptr %p
  store %String %new, ptr %p
  call void @__dropif_String(i1 true, ptr %saved)
  ret void
}
EOF
pnc1 a_value_taken_out_of_a_slot_with_none "validated 0," '' __nurl_fn.probe
cp "$TMP/pnc_was.ll" "$TMP/pnc.ll"
"$NURLC" "$MVR" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$MVR" > "$TMP/pnc.core"
VDG="$(grep -o '@__nurl_fn\.__dq_grow__fp[0-9]*(' "$TMP/pnc.ll" | head -1 | tr -d '@(')"
# …and one put over another that nobody took out leaves that one to nobody (AGORA-2173)
pnc1 a_value_put_over_one_in_a_slot "$ONE" '' "$VDG"
pnc1 a_value_put_over_one_in_a_slot_never_released "validated 0," '{/@__nurl_rawdrop\./d}' "$VDG"
pnc1 a_value_put_over_one_in_a_slot_released_twice "validated 0," '{s/^  call void @__nurl_rawdrop\..*/&\n&/}' "$VDG"
pnc1 a_value_put_over_one_in_a_slot_after_a_call "validated 0," '{s/^  store %RawBlock %r6, /  call void @__nurl_fn.zz()\n&/}' "$VDG"
# …and `unsafe` code that fills memory answers for its being empty: the verdict names it, but not where
# the old value is released in its place first
ovr() {  # ovr <name> <function> <1: it is named, 0: it is not> [<sed program for the function>]
  sed "/@${2//./\\.}(/,/^}/${4:-s/^//}" "$TMP/pnc.ll" > "$TMP/pnc_e.ll"
  if [ -n "${4:-}" ] && cmp -s "$TMP/pnc.ll" "$TMP/pnc_e.ll"; then echo "FAIL: $1: the edit did not apply"; fail=1; return; fi
  local out; out="$("$NURL_CERT" tv "$TMP/pnc_e.ll" --sums "$TMP/pnc.core" --core "$TMP/pnc.core" --fn "$2" --emit-lean "$TMP/ovr_drops.lean" -v)"
  if [ -n "$LEAN_BIN" ]; then
    # (the kernel's check, with those of vok)
    local kept; kept="$(mktemp "$KERNEL_DIR/control.XXXXXX")" && cp "$TMP/ovr_drops.lean" "$kept.lean" || { echo "FAIL: $1: its graph is not kept"; fail=1; return; }
    printf '%s of %s\n' "$2" "$1" > "$kept.what"
  fi
  case "$3$out" in
    1*"assumed: $2 (unsafe) puts a value into memory"*"$ONE"*) echo "ok: $1" ;;
    0*assumed:*) echo "FAIL: $1"; fail=1 ;;
    0*"$ONE"*) echo "ok: $1" ;;
    *) echo "FAIL: $1"; fail=1 ;;
  esac
}
SPE="$ROOT/compiler/tests/trace_span.nu"
"$NURLC" "$SPE" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$SPE" > "$TMP/pnc.core"
SPF="$(grep -o '@__nurl_fn\.__span_set_error[_a-z0-9]*(' "$TMP/pnc.ll" | head -1 | tr -d '@(')"
ovr a_value_put_where_the_old_one_was_released "$SPF" 0
ovr a_value_put_where_the_old_one_was_not_released "$SPF" 1 '{/@__nurl_rawdrop\./d}'
# (a release of another type is none of all that lay there)
ovr a_value_put_where_a_part_was_released "$SPF" 1 '{s/@__nurl_rawdrop\.[1-9][0-9]*(/@__nurl_rawdrop.0(/}'
PRE="$ROOT/compiler/tests/prometheus.nu"
"$NURLC" "$PRE" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$PRE" > "$TMP/pnc.core"
ovr a_value_put_into_memory_said_to_be_empty __nurl_fn.metric_expo_init 1
# (an address that a call hands out is no new memory: a Vec's own block)
VPS="$(grep -o '@__nurl_fn\.vec_push__String(' "$TMP/pnc.ll" | head -1 | tr -d '@(')"
ovr a_value_put_past_the_end_of_a_vec "$VPS" 1
# A closure put over another: the one that was there is let go once, and none put in between is lost
CPI="$ROOT/compiler/tests/closure_place_inout.nu"
"$NURLC" "$CPI" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$CPI" > "$TMP/pnc.core"
pnc1 a_closure_put_over_another "$ONE" '' __nurl_fn.copy_in
pnc1 a_closure_put_over_another_and_one_between "validated 0," '{s/^  call void @nurl_closure_drop(.*/  store { i64 (i8*, i64)*, i8* } %.src, { i64 (i8*, i64)*, i8* }* %.g\n&/}' __nurl_fn.copy_in
pnc1 a_closure_put_over_another_and_a_call_before_that_is_let_go "validated 0," '{s/^  call void @nurl_closure_drop(.*/  call void @__nurl_fn.zz()\n&/}' __nurl_fn.copy_in
pnc1 a_closure_put_over_another_and_one_let_go_before_that_is "validated 0," '{s/^  call void @nurl_closure_drop(.*/  call void @nurl_closure_drop(i8* null)\n&/}' __nurl_fn.copy_in
pnc1 a_closure_put_over_another_that_is_let_go_nowhere "validated 0," '{s/^  call void @nurl_closure_drop(i8\* \(%r[0-9]*\))/  %zd = select i1 false, i8* \1, i8* null\n  call void @nurl_closure_drop(i8* %zd)/}' __nurl_fn.copy_in
# (AGORA-2177) A flag kept as it is, `xor i1 %f, false`, is that flag: turned round, or another's, it is not
FKA="$D/a_flag_kept_as_it_is.nu"
"$NURLC" "$FKA" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$FKA" > "$TMP/pnc.core"
pnc1 a_flag_kept_as_it_is "$ONE" '' __nurl_fn.told
pnc1 a_flag_turned_round "validated 0," '{s/ = xor i1 \(%r[0-9]*\), false/ = xor i1 \1, true/}' __nurl_fn.told
pnc1 a_flag_named_as_a_type_is "validated 0," '{s/%r23\b/%Note/g}' __nurl_fn.told
pnc1 a_flag_set_beside_one_kept "validated 0," '{s/^  store i1 \(%r[0-9]*\), i1\* .*/  store i1 true, i1* %r1/}' __nurl_fn.told
# …and a function that answers at run time who owns its result, each time that its caller does, is one
# whose result is the caller's: where one return answers else, or the question is another call's, not
MEA="$ROOT/compiler/tests/http_measure.nu"
"$NURLC" "$MEA" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$MEA" > "$TMP/pnc.core"
PWF="$(grep -o '@__nurl_fn\.__per_word[_a-z0-9]*(' "$TMP/pnc.ll" | head -1 | tr -d '@(')"
WOF="$(grep -o '@__nurl_fn\.__word_of[_a-z0-9]*(' "$TMP/pnc.ll" | head -1 | tr -d '@(')"
pnc1 an_answer_that_is_always_yes "$ONE" '' "$PWF"
pnc1 an_answer_not_passed_on "validated 0," '{s/^  store i1 %r[0-9]*, ptr %r0/  store i1 false, ptr %r0/}' "$PWF"
pnc1 an_answer_to_another_call "validated 0," '{s/^  %r[0-9]* = call i1 @__nurl_ret_own(/  call void @__nurl_fn.zz()\n&/}' "$PWF"
cp "$TMP/pnc.ll" "$TMP/pnc_was.ll"
# (what the one asked tells is in no slot of its own)
sed "/@${WOF//./\\.}(/,/^}/{/^  %r0 = alloca i1/d}" "$TMP/pnc_was.ll" > "$TMP/pnc.ll"
cmp -s "$TMP/pnc.ll" "$TMP/pnc_was.ll" && { echo "FAIL: an_answer_from_a_slot_not_its_own: the edit did not apply"; fail=1; }
pnc1 an_answer_from_a_slot_not_its_own "validated 0," '' "$PWF"
# (the module says that no answer is told at run time, by a key its reader does not know)
awk -v k="$(sed -n "/^define.*@${PWF//./\\.}(/,/^}/s/.*@__nurl_ret_own(ptr \(@[.]__nurl_retdyn[.][0-9]*\),.*/\1/p" "$TMP/pnc_was.ll")" 'index($0, k " = ") == 1 { sub(/ = .*/, " = internal constant i1 false") } { print }' "$TMP/pnc_was.ll" > "$TMP/pnc.ll"
cmp -s "$TMP/pnc.ll" "$TMP/pnc_was.ll" && { echo "FAIL: an_answer_that_is_not_told: the edit did not apply"; fail=1; }
pnc1 an_answer_that_is_not_told "validated 0," '' "$PWF"
# (the last return of the one asked says that its result is lent)
awk -v f="@$WOF(" 'index($0, f) && /^define/ { m = 1 } m && /^  store i1 true, ptr %r0/ { n++; if (n == 3) sub(/true/, "false") } { print } /^}/ { m = 0 }' "$TMP/pnc_was.ll" > "$TMP/pnc.ll"
cmp -s "$TMP/pnc.ll" "$TMP/pnc_was.ll" && { echo "FAIL: an_answer_that_is_once_no: the edit did not apply"; fail=1; }
pnc1 an_answer_that_is_once_no "validated 0," '' "$PWF"
# (AGORA-2177) A flag joined with its value, true whichever way a run comes: what the flag holds is
# followed, and what no tag takes is gone. A way on which it is false, or the value is not the
# function's, is a leak or a second release
OAO="$D/a_value_of_one_arm_or_the_other.nu"; OAF=__nurl_fn.picked
"$NURLC" "$OAO" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$OAO" > "$TMP/pnc.core"
pnc1 a_value_of_one_arm_or_the_other "$ONE" '' $OAF
pnc1 a_value_of_the_other_arm_leaked "validated 0," '{s/\[ true, %arm_6 \]/[ false, %arm_6 ]/}' $OAF
pnc1 a_value_of_the_one_arm_leaked "validated 0," '{s/^  store i1 true, i1\* %r6/  store i1 false, i1* %r6/}' $OAF
pnc1 a_value_of_either_arm_leaked "validated 0," '{/@__dropif_String(i1 %r30, /d}' $OAF
pnc1 a_value_of_either_arm_released_twice "validated 0," '{s/^  call void @__dropif_String(i1 %r30, .*/&\n&/}' $OAF
pnc1 a_value_of_the_one_arm_released_there_too "validated 0," '{s/^  store i1 0, i1\* %r6/  store i1 1, i1* %r6/}' $OAF
pnc1 a_value_of_neither_arm_where_one_may_be "validated 0," '{s/^  %r11 = icmp eq i1 %r10, 0/  %r11 = icmp eq i1 %r10, 1/}' $OAF
pnc1 a_value_of_neither_arm_by_another_tag "validated 0," '{s/^  %r10 = extractvalue .*/  %r10 = icmp eq i8* %.x, null/}' $OAF
pnc1 a_value_of_one_arm_or_the_other_further_in "$ONE" '{s/^  \(store\|load\|%r\)/     \1/}' $OAF
pnc1 a_value_of_the_one_arm_leaked_further_in "validated 0," '{s/^  store i1 true, i1\* %r6/     store i1 false, i1* %r6/}' $OAF
pnc1 a_value_of_one_arm_beside_a_slot_of_its_name "validated 0," '{s/^  %r5 = alloca .*/&\n  %zjoin.0 = alloca %String/}' $OAF
pnc1 a_value_of_the_one_arm_for_the_other "validated 0," '{s/\[ %r14, %arm_6 \]/[ undef, %arm_6 ]/}' $OAF
# …nor does the reading again lose what the core IR protects (D0d): a temporary it never moves, found by
# how many calls its maker has, handed on beside a call that no run comes to (github#4327 review)
OAT="$D/a_value_of_one_arm_beside_a_temporary.nu"
"$NURLC" "$OAT" > "$TMP/oa.ll" && "$NURLC" --emit-core "$OAT" > "$TMP/oa.core" && "$NURLC" --g "$OAT" > "$TMP/oa.g.ll"
"$NURL_CERT" tvir "$TMP/oa.core" "$TMP/oa.g.ll" > "$TMP/oa.protect"
grep -q "^__nurl_fn.picked call:mk:1:1 " "$TMP/oa.protect" || { echo "FAIL: D0d found no never-moved temporary in picked"; fail=1; }
if vok __nurl_fn.picked "$TMP/oa.ll" --protect "$TMP/oa.protect" --sums "$TMP/oa.core" --core "$TMP/oa.core" --fn __nurl_fn.picked; then echo "ok: a_value_of_one_arm_beside_a_temporary"; else echo "FAIL: a_value_of_one_arm_beside_a_temporary"; fail=1; fi
awk '/define i64 @__nurl_fn.picked\(/ { m = 1 } m && /^}/ { m = 0 }
  { if (m && /@__nurl_fn.look\(/) sub(/@__nurl_fn.look\(/, "@__nurl_fn.eat(")
    if (m && /call void @__dropifv_Vec__i64/) next
    print
    if (m && /^next_7:/) print "  %ddt = call %Vec__i64 @__nurl_fn.mk(i64 %.n)" }' "$TMP/oa.ll" > "$TMP/oad.ll"
sed 's/^\(__nurl_fn\.picked call:mk:1:\)1 /\12 /' "$TMP/oa.protect" > "$TMP/oad.protect"
grep -q '^  %ddt = ' "$TMP/oad.ll" && grep -q '@__nurl_fn.eat(%Vec__i64 %r26)' "$TMP/oad.ll" || { echo "FAIL: the hand-on beside a value of one arm was not put in"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/oad.ll" --protect "$TMP/oad.protect" --sums "$TMP/oa.core" --core "$TMP/oa.core" --fn __nurl_fn.picked | tail -1)" in
  "validated 0,"*) echo "ok: a_temporary_handed_on_beside_a_value_of_one_arm" ;;
  *) echo "FAIL: a_temporary_handed_on_beside_a_value_of_one_arm"; fail=1 ;;
esac
# …nor the count of its `if`s, by which a binding protected on one arm is found (AGORA-2200): the
# match's last question made an `if`, whose `else` another path comes to as well, goes one way only
sed '/^define i64 @__nurl_fn\.picked(/,/^}/{s/arm_6\b/then_6/g;s/next_7\b/else_7/g;/^arm_exit_5:/,/^  br /s/^  br label %match_end_2/  br label %else_7/;s/\[ \(%r[0-9]*\), %arm_exit_5 \], \(\[ [^]]* \]\), \[ [a-z]*, %else_7 \]/[ \1, %else_7 ], \2/}' "$TMP/oa.ll" > "$TMP/oai.ll"
grep -q 'label %then_6, label %else_7' "$TMP/oai.ll" && grep -q 'phi i1 \[ %r[0-9]*, %else_7 \], \[ true, %then_6 \]' "$TMP/oai.ll" || { echo "FAIL: the question was not made an if"; fail=1; }
if vok __nurl_fn.picked "$TMP/oai.ll" --sums "$TMP/oa.core" --core "$TMP/oa.core" --fn __nurl_fn.picked; then echo "ok: an_if_that_goes_one_way"; else echo "FAIL: an_if_that_goes_one_way"; fail=1; fi
case "$("$NURL_CERT" tv "$TMP/oai.ll" --protect "$TMP/oa.protect" --sums "$TMP/oa.core" --core "$TMP/oa.core" --fn __nurl_fn.picked | tail -1)" in
  "validated 0,"*) echo "ok: an_if_that_goes_one_way_where_ifs_are_counted" ;;
  *) echo "FAIL: an_if_that_goes_one_way_where_ifs_are_counted"; fail=1 ;;
esac
# (AGORA-2199) Two addresses that are one: a flag that is left to their comparison is known. Not where
# another value was put in one of the two slots, nor where the answer is turned round
JSU="$ROOT/compiler/tests/json_stringify_invalid_utf8.nu"; SFV=__nurl_fn.string_from_vec
"$NURLC" "$JSU" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$JSU" > "$TMP/pnc.core"
pnc1 a_buffer_handed_on_under_another_name "$ONE" '' $SFV
pnc1 a_buffer_handed_on_and_the_answer_turned_round "validated 0," '{s/ = icmp ne i8\* / = icmp eq i8* /}' $SFV
pnc1 a_buffer_handed_on_and_released "validated 0," '{s/^  %r52 = load i1, i1\* %r2/  %r52 = or i1 true, true/}' $SFV
pnc1 a_buffer_beside_another_put_in_its_slot "validated 0," '{s/^  %r47 = load %Vec__u8, ptr %r7/  store %Vec__u8 zeroinitializer, ptr %r7\n&/}' $SFV
pnc1 a_buffer_handed_on_and_its_flag_left "validated 0," '{/^  store i1 %r51, /d}' $SFV
# (…nor of two constants that end alike, nor of a member told by the members of another type)
CEA='{ i8*, i8* } { i8* inttoptr (i64 1 to i8*), i8* null }, 0'; CEB='{ i8*, i8* } { i8* inttoptr (i64 2 to i8*), i8* null }, 0'
pnc1 a_buffer_beside_members_of_two_constants "validated 0," "{s/^  %r46 = .*/  %r46 = extractvalue $CEA/; s/^  %r48 = .*/  %r48 = extractvalue $CEB/}" $SFV
pnc1 a_buffer_beside_one_of_two_constants "validated 0," '{s/^  %r46 = .*/  %r46 = select i1 %r50x, i8* inttoptr (i64 1 to i8*), i8* inttoptr (i64 1 to i8*)/; s/^  %r48 = .*/  %r48 = select i1 %r50x, i8* inttoptr (i64 2 to i8*), i8* inttoptr (i64 2 to i8*)/; s/^  %r45 = .*/&\n  %r50x = load i1, i1* %r2/}' $SFV
TSA='  %ts = alloca { i8*, i8*, i8* }'; TSP='  %tv = insertvalue { i8*, i8*, i8* } zeroinitializer, i8* %r43, 1\n  store { i8*, i8*, i8* } %tv, ptr %ts'; TSU='{ [2 x i8*], i8* }'
pnc1 a_buffer_beside_a_member_by_another_types_place "validated 0," "{s/^  %r19 = alloca i64/&\n$TSA/; s/^  %r46 = .*/$TSP\n  %fp = getelementptr $TSU, ptr %ts, i32 0, i32 1\n  %r46 = load i8*, ptr %fp/}" $SFV
pnc1 a_buffer_beside_a_member_of_another_types_value "validated 0," "{s/^  %r19 = alloca i64/&\n$TSA/; s/^  %r46 = .*/$TSP\n  %tu = load $TSU, ptr %ts\n  %r46 = extractvalue $TSU %tu, 1/}" $SFV
# …and paths that meet only to return the result need not hold the same in every slot
RLD="$ROOT/tools/fuzz/holes/result_lost_when_a_defer_or_a_destructor_panics_on_the_way_out_runs_clean.nu"; RLF=__nurl_fn.t_try_l_h
"$NURLC" "$RLD" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$RLD" > "$TMP/pnc.core"
pnc1 paths_that_meet_to_return "$ONE" '' $RLF
pnc1 paths_that_meet_to_return_beside_a_name_of_the_readers "validated 0," '{s/^entry:/&\n  %r52.zret1 = add i64 0, 0/}' $RLF
pnc1 paths_that_meet_to_return_and_one_release_gone "validated 0," '{/^  call void @__dropif/d}' $RLF
# (AGORA-2206) A counted handle made: the value goes in a new block of one owner, once, at its place, and
# the block's address goes in the handle and nowhere else
CHM="$D/a_counted_handle_made.nu"
"$NURLC" "$CHM" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$CHM" > "$TMP/pnc.core"
for fn in arc_new rc_new; do pnc1 "a_counted_handle_made_by_$fn" "$ONE" '' "__nurl_fn.${fn}__Note"; done
CHA=__nurl_fn.arc_new__Note; CHR=__nurl_fn.rc_new__Note
CHI='^  \(%r[0-9]*\) = insertvalue %Arc__Note zeroinitializer, i8\* \(%r[0-9]*\), 0'
pnc1 a_counted_handle_of_two_owners "validated 0," '{s/^  store i64 1, i64\* /  store i64 2, i64* /}' $CHA
pnc1 a_counted_handle_of_no_owner "validated 0," '{/^  store i64 1, i64\* /d}' $CHA
pnc1 a_counted_handle_watched_by_nobody "validated 0," '{/, i32 0, i32 1$/{n;s/^  store i64 1,/  store i64 0,/}}' $CHA
pnc1 a_counted_handle_of_another_colour "validated 0," '{s/^  store i64 0, i64\* /  store i64 1, i64* /}' $CHR
pnc1 a_counted_handle_whose_value_is_kept "validated 0," '{s/^  store i1 false, i1\* %r2/  store i1 true, i1* %r2/}' $CHA
pnc1 a_counted_handle_with_no_value "validated 0," '{/^  store %Note %r[0-9]*, %Note\* %r[0-9]*/d}' $CHA
pnc1 a_counted_handle_whose_value_is_put_in_twice "validated 0," '{s/^  store %Note %r[0-9]*, %Note\* %r[0-9]*/&\n&/}' $CHA
pnc1 a_counted_handle_whose_value_is_put_over_by_a_number "validated 0," '{s/^  store %Note %r[0-9]*, %Note\* \(%r[0-9]*\)$/&\n  store i64 0, ptr \1/}' $CHA
pnc1 a_counted_handle_emptied_after "validated 0," "{/llvm.memset/{h;d}; /$CHI/{x;G}}" $CHA
pnc1 a_counted_handle_of_a_smaller_block "validated 0," '{s/ = getelementptr %ArcImpl__Note, %ArcImpl__Note\* null, i64 1/ = getelementptr %ArcImpl__Note, %ArcImpl__Note* null, i32 0, i32 1/}' $CHA
pnc1 a_counted_handle_of_a_block_that_is_not_new "validated 0," '{s/ = call i8\* @nurl_alloc(/ = call i8* @__nurl_fn.zz(/}' $CHA
pnc1 a_counted_handle_and_a_call_on_the_way "validated 0," "{s/$CHI/  call void @__nurl_fn.zz()\n&/}" $CHA
pnc1 a_counted_handle_whose_block_is_known_elsewhere "validated 0," "{s/$CHI/&\n  call void @__nurl_fn.zz(i8* \2)/}" $CHA
pnc1 a_counted_handle_whose_block_is_freed "validated 0," "{s/$CHI/&\n  call void @nurl_free(i8* \2)/}" $CHA
pnc1 a_counted_handle_of_another_kind "validated 0," '{s/%ArcImpl__Note/%RcImpl__Note/g}' $CHA
pnc1 a_counted_handle_lost "validated 0," '{s/^  ret %Arc__Note %r[0-9]*/  ret %Arc__Note zeroinitializer/}' $CHA
"$NURLC" "$LHS" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$LHS" > "$TMP/pnc.core"
pnc1 a_counted_handle_made_by_shared_new "$ONE" '' __nurl_fn.shared_new__MutexImpl
pnc1 a_counted_handle_made_by_shared_new_of_two_owners "validated 0," '{s/^  store i64 1, i64\* /  store i64 2, i64* /}' __nurl_fn.shared_new__MutexImpl
# (AGORA-2208) A value taken out of memory, its place left empty: the function's own from there, where the
# place is emptied, whole, and nothing is called or stored in memory on the way
POS="$D/a_value_taken_out_of_memory.nu"; POF=__nurl_fn.vec_pop__String
"$NURLC" "$POS" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$POS" > "$TMP/pnc.core"
POL='^  \(%r[0-9]*\) = load %String, %String\* \(%r[0-9]*\), !tbaa ![0-9]*$'; POZ='^  store %String zeroinitializer, ptr \(%r[0-9]*\)$'
pnc1 a_value_taken_out_of_memory "$ONE" '' $POF
pnc1 a_value_read_in_memory_and_left_there "validated 0," "{/$POZ/d}" $POF
pnc1 a_value_taken_out_and_another_place_emptied "validated 0," "{s/$POZ/  %zz = getelementptr %String, %String* \1, i64 1\n  store %String zeroinitializer, ptr %zz/}" $POF
pnc1 a_value_taken_out_after_a_call "validated 0," "{s/$POZ/  call void @__nurl_fn.zz()\n&/}" $POF
pnc1 a_value_taken_out_after_another_store "validated 0," "{s/$POZ/  store i64 0, ptr \1\n&/}" $POF
pnc1 a_value_taken_out_in_part "validated 0," "{s/$POZ/  store i64 0, ptr \1/}" $POF
pnc1 a_value_taken_out_and_lost "validated 0," '{s/^  ret { i1, %String } %r[0-9]*$/  ret { i1, %String } zeroinitializer/}' $POF
pnc1 a_value_taken_out_and_released_too "validated 0," "{s/$POL/&\n  call void @__nurl_fn.drop__String(%String \1)/}" $POF
pnc1 a_value_taken_out_of_the_functions_own_slot "validated 0," "{s/$POL/  \1 = load %String, %String* %r1/; s/$POZ/  store %String zeroinitializer, ptr %r1/}" $POF
# (AGORA-2208) An option's slot is an owner's, however its type is spaced: a second release of what is
# in one, and none, were let through
CFS="$ROOT/compiler/tests/closure_field_store_drops_old_value.nu"
"$NURLC" "$CFS" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$CFS" > "$TMP/pnc.core"
pnc1 an_options_old_value_released_twice "validated 0," '{s/^  call void @__nurl_rawdrop\.0(i1 %r[0-9]*, ptr %r[0-9]*)$/&\n&/}' __closure_5
pnc1 an_options_old_value_never_released "validated 0," '{/^  call void @__nurl_rawdrop\.0(i1 %r[0-9]*, ptr %r[0-9]*)$/d}' __closure_5
# (AGORA-2211) A slot that the panic journal has is an owner's where no other line holds its value, or
# where it is read: with its only release gone, the value is lost
while read -r jf jn js; do
  "$NURLC" "$ROOT/$jf" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$ROOT/$jf" > "$TMP/pnc.core"
  # (a private function's name has its file's number)
  jn="$(sed -n "s/^define .*@\\($jn\\)(.*/\\1/p" "$TMP/pnc.ll" | head -1)"
  pnc1 "${jn##*.}_with_its_slot_in_the_journal" "$ONE" '' "$jn"
  pnc1 "${jn##*.}_with_its_slot_in_the_journal_and_no_release" "validated 0," "{/^  call void @__dropif_$js(i1 [^ ]*, ptr %r[0-9]*)\$/d}" "$jn"
done <<'JRN'
compiler/tests/dict_of_handles.nu __nurl_fn.thread_spawn Thread
tools/fuzz/holes/value_put_where_the_old_ones_destructor_panics_runs_clean.nu __nurl_fn.g_af FH
compiler/tests/http_measure.nu __nurl_fn.fiber_local_once__HttpRoute FiberLocalMaking
tools/fuzz/holes/map_clone_with_clone_panics_under_recover_runs_clean.nu __nurl_fn.__map_release__fp[0-9]*__String__Res String
JRN
# (AGORA-2217) What lies in memory is let go there once before the next is put in; and a call's result that
# is let go on one way to the end is on each
RCS="$ROOT/tools/fuzz/holes/rc_set_panicking_before_it_stores_under_recover_runs_clean.nu"; RCF=__nurl_fn.rc_set__M
"$NURLC" "$RCS" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$RCS" > "$TMP/pnc.core"
pnc1 a_value_let_go_in_its_place "$ONE" '' $RCF
pnc1 a_value_let_go_in_its_place_twice "validated 0," '{s/^  call void @__nurl_rawdrop\.[0-9]*(.*/&\n&/}' $RCF
pnc1 a_value_let_go_in_its_place_and_read "validated 0," '{s/^  call void @__nurl_rawdrop\.[0-9]*(i1 true, ptr \(%r[0-9]*\))/&\n  %zz = load %M, ptr \1/}' $RCF
TMR="$ROOT/tools/fuzz/holes/argument_that_leaves_beside_a_view_of_a_temporary_runs_clean.nu"; TMF=__nurl_fn.brk
"$NURLC" "$TMR" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$TMR" > "$TMP/pnc.core"
pnc1 a_result_let_go_on_each_way "$ONE" '' $TMF
pnc1 a_result_let_go_on_no_way_out "validated 0," '{/^then_10:/,/^  br /{/^  call void @__dropifv_/d}}' $TMF
pnc1 a_result_let_go_on_no_way_round "validated 0," '{/^end_12:/,/^  br /{/^  call void @__dropifv_/d}}' $TMF
# (AGORA-2218) A closure's environment is let go once by its register, not used after, and one that the
# function makes is let go
CLE="$ROOT/compiler/tests/argument_place_until_the_call.nu"; CLF=__nurl_fn.run
"$NURLC" "$CLE" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$CLE" > "$TMP/pnc.core"
CLD='^  call void @nurl_closure_drop(i8\* \(%r[0-9]*\))$'
pnc1 an_environment_let_go_once "$ONE" '' $CLF
pnc1 an_environment_let_go_twice "validated 0," "{s/$CLD/&\n&/}" $CLF
pnc1 an_environment_never_let_go "validated 0," "{/$CLD/d}" $CLF
pnc1 an_environment_let_go_and_used_after "validated 0," "{s/$CLD/&\n  %zz = load i64, ptr \1/}" $CLF
pnc1 an_environment_let_go_again_in_an_arm "validated 0," '{s/^arm_5:/&\n  call void @nurl_closure_drop(i8* %r14)/}' $CLF
pnc1 an_environment_in_another_let_go_by_its_own_name "validated 0," '{s/^arm_5:/&\n  call void @nurl_closure_drop(i8* %r10)/}' $CLF
# (AGORA-2219) What takes a share off a counted block lets the block go, and what is in it, where it was the
# last, once, and nothing where it was not
RBS="$ROOT/compiler/tests/front_basic.nu"; RBF=__nurl_fn.rcbox_release__CondImpl
"$NURLC" "$RBS" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$RBS" > "$TMP/pnc.core"
RBD='^  call void @nurl_free(i8\* %r[0-9]*)$'; RBL='^  \(%r[0-9]*\) = icmp ne i64 0, \(%r[0-9]*\)$'
pnc1 a_share_let_go "$ONE" '' $RBF
pnc1 a_share_let_go_and_the_block_kept "validated 0," "{/$RBD/d}" $RBF
pnc1 a_share_let_go_and_the_block_twice "validated 0," "{s/$RBD/&\n&/}" $RBF
pnc1 a_share_let_go_that_was_not_the_last "validated 0," "{s/$RBL/  \1 = icmp eq i64 0, \2/}" $RBF
pnc1 a_share_let_go_and_the_block_whatever_it_was "validated 0," "{s/$RBL/  \1 = or i1 true, true/}" $RBF
pnc1 a_share_let_go_twice "validated 0," '{s/^  %r[0-9]* = call i64 @nurl_rc_release(i8\* \(%r[0-9]*\))$/&\n  %zz = call i64 @nurl_rc_release(i8* \1)/}' $RBF
pnc1 a_share_let_go_and_the_value_lost "validated 0," '{/^  call void @__dropif_CondImpl(/d}' $RBF
# (AGORA-2221) A closure that a name holds: its owner mark is cleared where its environment is let go
CMS="$D/closure_held_by_a_name.nu"; CMF=__nurl_fn.told
"$NURLC" "$CMS" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$CMS" > "$TMP/pnc.core"
CMD='^  call void @nurl_closure_drop(i8\* %r[0-9]*)$'
pnc1 a_name_s_closure_let_go "$ONE" '' $CMF
pnc1 a_name_s_closure_never_let_go "validated 0," "{/$CMD/d}" $CMF
pnc1 a_name_s_closure_let_go_twice "validated 0," "{s/$CMD/&\n&/}" $CMF
# …and an environment that is a copy the function made, that a container took a copy of, or that lies in a
# part of a slot where another closure is put
CLR="$ROOT/tools/fuzz/holes/closure_field_replaced_or_read_into_a_literal_runs_clean.nu"; CLV="$ROOT/compiler/tests/closure_elements_move.nu"
while read -r cn cf cp; do
  "$NURLC" "$cp" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$cp" > "$TMP/pnc.core"
  pnc1 "${cn}_let_go" "$ONE" '' "__nurl_fn.$cf"
  pnc1 "${cn}_never_let_go" "validated 0," '{/^  call void @nurl_closure_drop(i8\* %r[0-9]*)$/d}' "__nurl_fn.$cf"
done <<CLN
a_copied_environment g_2h $CLR
an_environment_in_a_part_of_a_slot g_2a $CLR
an_environment_that_a_vector_copied mk $CLV
an_environment_that_a_call_gave g_2j $CLR
an_environment_taken_out_of_memory vec_pop__fn0_3_i64 $CLV
CLN
# (AGORA-2221) What a slot had is not used after it was let go: its address given to a call, or a value that has
# what was read out of it
UAJ="$ROOT/compiler/tests/mcp_dual_era.nu"; UAH="$ROOT/compiler/tests/http2_client.nu"
"$NURLC" "$UAJ" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$UAJ" > "$TMP/pnc.core"
pnc1 a_slot_let_go_after_its_last_use "$ONE" '' __nurl_fn.json_parse_slice
pnc1 a_slot_let_go_before_its_address_is_given "validated 0," '{s/^  \(%r[0-9]*\) = call { i1, %Json, %JsonError } @__nurl_fn\.__jp_parse_root[a-z0-9_]*(%JsonParser\* \(%r[0-9]*\))$/  call void @__dropif_JsonParser(i1 true, ptr \2)\n&/; /^  call void @__dropif_JsonParser(i1 true, ptr %r[0-9]*)$/d}' __nurl_fn.json_parse_slice
"$NURLC" "$UAH" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$UAH" > "$TMP/pnc.core"
UAF="$(sed -n 's/^define .*@\(__nurl_fn\.__h2c_settings_ack[a-z0-9_]*\)(.*/\1/p' "$TMP/pnc.ll" | head -1)"
pnc1 a_part_used_before_its_slot_is_let_go "$ONE" '' "$UAF"
pnc1 a_part_used_after_its_slot_is_let_go "validated 0," '{/^  call void @__dropif_Vec__u8(i1 true, ptr %r2)$/d; s/^  %r[0-9]* = call .* @__nurl_fn\.__h2c_write_frame/  call void @__dropif_Vec__u8(i1 true, ptr %r2)\n&/}' "$UAF"
# (AGORA-2237) A value read out of a handle's memory and handed back is a borrow, as the summary says; the function's own is not
# …one of the parameter that the summary names (its `lkind` made to name the other)
HGS="$(sed -n 's/^define .*@\(__nurl_fn\.__h2c_get_stream[a-z0-9_]*\)(.*/\1/p' "$TMP/pnc.ll" | head -1)"
pnc1 a_part_of_the_parameter_that_is_lent "$ONE" '' "$HGS"
pnc1 a_part_of_memory_that_may_be_gone "validated 0," 's/^  %r[0-9]* = load %H2CStream, %H2CStream\* .*$/  call void @__nurl_fn.vec_put_back__H2CStream(%Vec__H2CStream %r2, i64 0, %H2CStream zeroinitializer)\n&/' "$HGS"
pnc1 a_part_of_memory_that_may_be_gone_by_a_call_with_a_tab "validated 0," 's/^  %r[0-9]* = load %H2CStream, %H2CStream\* .*$/  call\tvoid @__nurl_fn.vec_put_back__H2CStream(%Vec__H2CStream %r2, i64 0, %H2CStream zeroinitializer)\n&/' "$HGS"
pnc1 a_part_of_memory_that_may_be_gone_by_a_function_named_as_the_journal_s "validated 0," 's/^  %r[0-9]* = load %H2CStream, %H2CStream\* .*$/  call void @nurl_journal_gone(%Vec__H2CStream %r2)\n&/' "$HGS"
pnc1 a_part_of_memory_emptied_before "validated 0," 's/^  %r[0-9]* = load %H2CStream, %H2CStream\* \(%r[0-9]*\)$/  store %H2CStream zeroinitializer, ptr \1\n&/' "$HGS"
pnc1 a_part_of_memory_that_is_a_global_s "validated 0," 's/^\(  %r[0-9]* = load %H2CStream, \)%H2CStream\* %r[0-9]*$/\1ptr @.str.0/' "$HGS"
pnc1 a_part_of_memory_let_go_by_its_number "validated 0," 's/^  %r[0-9]* = load %H2CStream, %H2CStream\* .*$/  %zp = ptrtoint %H2ClientImpl* %.c to i64\n  call void @__nurl_fn.rcbox_release__H2ClientImpl(i64 %zp)\n&/' "$HGS"
pnc1 a_part_of_memory_at_a_number "validated 0," 's/^\(  %r[0-9]* = load %H2CStream, %H2CStream\* \)%r[0-9]*$/  %zq = inttoptr i64 4096 to %H2CStream*\n\1%zq/' "$HGS"
pnc1 a_part_of_memory_at_a_number_worked_out "validated 0," 's/^\(  %r[0-9]* = load %H2CStream, %H2CStream\* \)%r[0-9]*$/  %za = add i64 4000, 96\n  %zq = inttoptr i64 %za to %H2CStream*\n\1%zq/' "$HGS"
pnc1 a_part_of_memory_at_an_address_that_is_another_s_number "validated 0," 's/^  ret %H2CStream %r[0-9]*$/  %zq = inttoptr i64 %.idx to %H2CStream*\n  %zr = load %H2CStream, %H2CStream* %zq\n  ret %H2CStream %zr/' "$HGS"
sed -i "s/^\(sum\t${HGS#__nurl_fn.}\t.*\tlkind=\)20/\102/" "$TMP/pnc.core"
pnc1 a_part_of_another_than_the_one_that_is_lent "validated 0," '' "$HGS"
UAM="$ROOT/compiler/tests/mlkem_vectors.nu"
"$NURLC" "$UAM" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$UAM" > "$TMP/pnc.core"
pnc1 a_part_of_a_handle_lent "$ONE" '' __nurl_fn.mlkem_ek
pnc1 a_new_value_where_a_part_of_a_handle_is_lent "validated 0," 's/^  ret %Vec__u8 \(%r[0-9]*\)$/  %zq = call %Vec__u8 @__nurl_clone_Vec__u8(%Vec__u8 \1)\n  ret %Vec__u8 %zq/' __nurl_fn.mlkem_ek
pnc1 a_part_of_a_handle_lent_that_is_let_go "validated 0," 's/^  ret %Vec__u8 \(%r[0-9]*\)$/  call void @__nurl_fn.drop__Vec__u8(%Vec__u8 \1)\n&/' __nurl_fn.mlkem_ek
# (AGORA-2238) The registration of an environment that is not there, or of a value with nothing in it, does nothing
NUR="$ROOT/compiler/tests/ordmap_remove_key_destructor_panics.nu"; NUF="$ROOT/compiler/tests/panic_reclaims_closure_envs.nu"; NUG="$ROOT/compiler/tests/own_type_named_box.nu"
"$NURLC" "$NUR" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$NUR" > "$TMP/pnc.core"
pnc1 no_environment_in_the_journal "$ONE" '' __nurl_fn.take
pnc1 an_environment_in_the_journal_that_may_be_one "validated 0," 's/^  store i8\* null, ptr \(%j[0-9]*\)$/  %zq = call i8* @nurl_closure_clone(i8* null)\n  store i8* %zq, ptr \1/' __nurl_fn.take
pnc1 an_environment_in_the_journal_not_known_to_be_none "validated 0," '{/^  store i8\* null, /d}' __nurl_fn.take
pnc1 an_environment_in_the_journal_known_to_be_none_too_late "validated 0," '{/^  store i8\* null, /d; s/^  call void @nurl_journal_push_drop2(ptr \(%j[0-9]*\), ptr null, ptr @nurl_jdrop_cloenv)$/&\n  store i8* null, ptr \1/}' __nurl_fn.take
pnc1 an_environment_in_a_slot_written_to_by_way_of_a_table "validated 0," 's/^  call void @nurl_journal_push_drop2(ptr \(%j[0-9]*\), ptr null, ptr @nurl_jdrop_cloenv)$/  %__jc2 = alloca ptr\n  store ptr \1, ptr %__jc2\n  %zp = load ptr, ptr %__jc2\n  %zq = call i8* @nurl_closure_clone(i8* null)\n  store ptr %zq, ptr %zp\n&/' __nurl_fn.take
pnc1 an_environment_in_the_journal_twice_and_taken_out_once "validated 0," 's/^  call void @nurl_journal_push_drop2(ptr %j[0-9]*, ptr null, ptr @nurl_jdrop_cloenv)$/&\n&/' __nurl_fn.take
pnc1 a_registration_of_another_release_and_one_word_more "validated 0," 's/^\(  call void @nurl_journal_push_drop2(ptr %j[0-9]*, ptr null, \)ptr @nurl_jdrop_cloenv)$/\1ptr @nurl_closure_drop, ptr @nurl_jdrop_cloenv)/' __nurl_fn.take
pnc1 an_environment_in_a_slot_of_a_name_with_a_dash "validated 0," '{s/%j\([0-9][0-9]*\)/%j-\1/g; s/^  store i8\* null, ptr \(%j-[0-9]*\)$/  %zq = call i8* @nurl_closure_clone(i8* null)\n  store i8* %zq, ptr \1/}' __nurl_fn.take
pnc1 an_environment_in_a_slot_named_as_the_frame_s_table "validated 0," '{s/%j\([0-9][0-9]*\)/%__jc2/g; s/^  call void @nurl_journal_push_drop2(ptr %__jc2, .*$/  %zq = call i8* @nurl_closure_clone(i8* null)\n  store ptr %zq, ptr %__jc2\n&/}' __nurl_fn.take
"$NURLC" "$NUF" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$NUF" > "$TMP/pnc.core"
pnc1 no_owner_in_the_frame_s_table "$ONE" '' __nurl_fn.run_job
pnc1 an_owner_in_the_frame_s_table_that_may_be_one "validated 0," 's/^  call void @nurl_journal_push_drop2(ptr %__jc,.*$/&\n  %zq = call i8* @nurl_closure_clone(i8* null)\n  store i8* %zq, i8** %r10/' __nurl_fn.run_job
pnc1 a_frame_s_table_of_more_pairs_than_it_has "validated 0," 's/^  store ptr inttoptr (i64 1 to ptr), ptr %__jc$/  store ptr inttoptr (i64 2 to ptr), ptr %__jc/' __nurl_fn.run_job
pnc1 a_frame_s_table_of_a_long_number_of_pairs "validated 0," 's/^  store ptr inttoptr (i64 1 to ptr), ptr %__jc$/  store ptr inttoptr (i64 0000000010 to ptr), ptr %__jc/' __nurl_fn.run_job
pnc1 a_frame_s_table_of_bytes "validated 0," 's/^  %__jc = alloca \[3 x ptr\]$/  %__jc = alloca [3 x i8]/' __nurl_fn.run_job
"$NURLC" "$NUG" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$NUG" > "$TMP/pnc.core"
pnc1 a_value_with_nothing_in_it_in_the_journal "$ONE" '' __nurl_fn.drop__Box__i64
pnc1 a_value_in_the_journal_under_another_s_release "validated 0," 's/ptr @__jglue_Box__i64)/ptr @nurl_jdrop_cloenv)/' __nurl_fn.drop__Box__i64
# (…whose release, by the journal, reads something else than the slot)
sed -i '/^define .*@__jglue_Box__i64(/,/^}/s/ = load %Box__i64, .*$/ = load %Box__i64, ptr null/' "$TMP/pnc.ll"
grep -q " = load %Box__i64, ptr null" "$TMP/pnc.ll" || { echo "FAIL: the edit of __jglue_Box__i64 did not apply"; fail=1; }
pnc1 a_value_with_nothing_in_it_whose_release_reads_elsewhere "validated 0," '' __nurl_fn.drop__Box__i64
# (AGORA-2241) A name takes over what a field it looks at had, where the field is given another: it owns it
# then, and the field's is not released
TKO="$ROOT/tools/fuzz/holes/library_move_callback_panics_over_drop_elements_runs_clean.nu"
"$NURLC" "$TKO" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$TKO" > "$TMP/pnc.core"
pnc1 a_field_s_old_value_taken_over "$ONE" '' __nurl_fn.btree_set__Res__i64
pnc1 a_field_s_old_value_taken_over_and_released "validated 0," 's/^  \(%r[0-9]*\) = xor i1 \(%r[0-9]*\), true$/  \1 = or i1 \2, true/' __nurl_fn.btree_set__Res__i64
pnc1 a_field_s_old_value_taken_over_by_a_name_not_told "validated 0," 's/^  %r[0-9]* = call i1 @__nurl_view_take(ptr \(%r[0-9]*\), .*$/&\n  store i1 0, i1* \1/' __nurl_fn.btree_set__Res__i64
pnc1 a_field_s_old_value_released_whoever_took_it "validated 0," 's/^  call void @__nurl_rawdrop\.\([0-9]*\)(i1 \(%r[0-9]*\), ptr \(%r[0-9]*\))$/  call void @__nurl_rawdrop.\1(i1 true, ptr \3) [ "note"(i1 \2, i64 0) ]/' __nurl_fn.btree_set__Res__i64
pnc1 a_field_s_new_value_released_for_the_old "validated 0," '{/^  store %Box__BtNode %r[0-9]*, ptr %r[0-9]*$/{N;s/\(store %Box__BtNode \)%r[0-9]*\(, ptr %r[0-9]*\n  store %Box__BtNode \(%r[0-9]*\),\)/\1\3\2/}}' __nurl_fn.btree_set__Res__i64
pnc1 a_field_s_old_value_put_back_over_itself "validated 0," '{/^  store %Box__BtNode %r[0-9]*, ptr %r[0-9]*$/{N;s/\(store %Box__BtNode \(%r[0-9]*\), ptr %r[0-9]*\n  store %Box__BtNode \)%r[0-9]*,/\1\2,/}}' __nurl_fn.btree_set__Res__i64
sed -i '/^define .*@__nurl_view_take(/,/^}/s/^  store i1 %g, ptr %f$/  store i1 false, ptr %f/' "$TMP/pnc.ll"
grep -q "^  store i1 false, ptr %f$" "$TMP/pnc.ll" || { echo "FAIL: the edit of __nurl_view_take did not apply"; fail=1; }
pnc1 a_field_s_old_value_taken_over_by_another_helper "validated 0," '' __nurl_fn.btree_set__Res__i64
# (…what goes wrong on a way that no run may come to is no fault shown: no answer, and no mismatch)
"$NURLC" "$ROOT/compiler/tests/vec_ctl_param.nu" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$ROOT/compiler/tests/vec_ctl_param.nu" > "$TMP/pnc.core"
pnc1 a_field_s_old_value_taken_over_and_handed_on "validated 0, unsupported 1, mismatch 0" '' __nurl_fn.take
# (AGORA-2251) One value is not in two places: what is released for the old one is not the new one, and a field whose
# value a slot took is emptied
"$NURLC" "$TKO" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$TKO" > "$TMP/pnc.core"
pnc1 a_new_value_let_go_for_the_old_one "validated 0," '{/^  store %Box__BtNode %r[0-9]*, ptr %r[0-9]*$/{N;s/\(store %Box__BtNode \)%r[0-9]*\(, ptr %r[0-9]*\n  store %Box__BtNode \(%r[0-9]*\),\)/\1\3\2/;n;s/(i1 %r[0-9]*,/(i1 true,/}}' __nurl_fn.btree_set__Res__i64
pnc1 a_field_not_emptied_whose_value_is_taken "validated 0," '{/^  store %Box__BtNode zeroinitializer, ptr %r[0-9]*$/d}' __nurl_fn.btree_set__Res__i64
# …and where a call panics, a closure's environment is in the journal once while it is the function's
NVP="$D/an_environment_where_a_call_panics.nu"
"$NURLC" "$NVP" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$NVP" > "$TMP/pnc.core"
pnc1 an_argument_s_environment_in_the_journal "$ONE" '' __nurl_fn.fresh_arg
pnc1 an_argument_s_environment_in_no_journal "validated 0," '{/@nurl_journal_/d}' __nurl_fn.fresh_arg
pnc1 an_argument_s_environment_journaled_as_none "validated 0," 's/^  store i8\* %r1, ptr \(%j[0-9]*\)$/  store i8* null, ptr \1/' __nurl_fn.fresh_arg
pnc1 an_argument_s_environment_journaled_twice "validated 0," 's/^  store i8\* %r1, ptr \(%j[0-9]*\)$/&\n  %jz = alloca i8*\n  store i8* %r1, ptr %jz\n  call void @nurl_journal_push_drop2(ptr %jz, ptr null, ptr @nurl_jdrop_cloenv)/' __nurl_fn.fresh_arg
pnc1 an_argument_s_environment_journaled_once_it_is_gone "validated 0," '{/@nurl_journal_forget_slot/d; s/^  call void @nurl_closure_drop(i8\* %r1)$/&\n  %zz = call i64 @__nurl_fn.risky(i64 1)\n  call void @nurl_journal_forget_slot(ptr %j2)/}' __nurl_fn.fresh_arg
pnc1 a_name_s_environment "$ONE" '' __nurl_fn.held
pnc1 a_name_s_environment_that_its_mark_does_not_say "validated 0," 's/^  store i8\* %r1, i8\*\* \(%r[0-9]*\)$/  store i8* null, i8** \1/' __nurl_fn.held
# (…nor does a line that says nothing of it hide the environment, a flag switch its slot off, or `tail` what the
# journal reads)
pnc1 an_argument_s_environment_behind_a_comparison "validated 0," '{/@nurl_journal_/d; s/^  %r1 = .*$/&\n  %z = icmp eq i8* %r1, null/}' __nurl_fn.fresh_arg
pnc1 an_argument_s_environment_in_a_slot_nobody_reads "validated 0," '{/@nurl_journal_/d; s/^  %r1 = .*$/&\n  %zs = alloca { i64 (i8*)*, i8* }\n  store { i64 (i8*)*, i8* } %r0, { i64 (i8*)*, i8* }* %zs/}' __nurl_fn.fresh_arg
pnc1 an_argument_s_environment_journaled_by_a_flag "validated 0," 's/^  call void @nurl_journal_push_drop2(ptr \(%j[0-9]*\), ptr null,/  %zf = alloca i1\n  store i1 0, i1* %zf\n  call void @nurl_journal_push_drop2(ptr \1, ptr %zf,/' __nurl_fn.fresh_arg
pnc1 an_argument_s_environment_written_into "validated 0," '{/@nurl_journal_/d; s/^  %r1 = .*$/&\n  %zf = load i8, ptr %r1\n  store i8 %zf, ptr %r1/}' __nurl_fn.fresh_arg
pnc1 an_argument_s_environment_written_into_by_another_name "validated 0," '{/@nurl_journal_/d; s/^  %r1 = .*$/&\n  %zs = alloca { i64 (i8*)*, i8* }\n  store { i64 (i8*)*, i8* } %r0, { i64 (i8*)*, i8* }* %zs\n  %zc = load { i64 (i8*)*, i8* }, { i64 (i8*)*, i8* }* %zs\n  %ze = extractvalue { i64 (i8*)*, i8* } %zc, 1\n  %zb = bitcast i8* %ze to i64*\n  %zf = load i64, i64* %zb\n  store i64 %zf, i64* %zb/}' __nurl_fn.fresh_arg
ZCL='%zc = call %Vec__Tok @__nurl_cloneif_Vec__Tok'
pnc1 an_environment_past_a_copy_told_not_to_run "$ONE" "{s/^  %r1 = .*\$/&\n  $ZCL(i1 false, %Vec__Tok zeroinitializer)/}" __nurl_fn.fresh_arg
pnc1 an_environment_past_a_copy_that_runs "validated 0," "{s/^  %r1 = .*\$/&\n  $ZCL(i1 true, %Vec__Tok zeroinitializer)/}" __nurl_fn.fresh_arg
pnc1 a_call_marked_notail "$ONE" 's/ = call i64 @__nurl_fn.call1(/ = notail call i64 @__nurl_fn.call1(/' __nurl_fn.fresh_arg
pnc1 a_tail_call_over_the_journal "validated 0," 's/ = call i64 @__nurl_fn.call1(/ = tail call i64 @__nurl_fn.call1(/' __nurl_fn.fresh_arg
"$NURLC" "$TKO" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$TKO" > "$TMP/pnc.core"
pnc1 a_slot_given_the_new_value_past_the_release "$ONE" '{/^  call void @__nurl_rawdrop.0(i1 true, ptr %r39)$/s/$/\n  store %Box__BtNode %r35, ptr %r39/}' __nurl_fn.btree_set__Res__i64
pnc1 a_new_value_let_go_by_another_name "validated 0," '{/^  store %Box__BtNode %r[0-9]*, ptr %r[0-9]*$/{N;s/store %Box__BtNode %r[0-9]*\(, ptr %r[0-9]*\n  store %Box__BtNode \(%r[0-9]*\),\)/%zn = select i1 true, %Box__BtNode \2, %Box__BtNode \2\n  store %Box__BtNode %zn\1/;n;s/(i1 %r[0-9]*,/(i1 true,/}}' __nurl_fn.btree_set__Res__i64
pnc1 a_release_told_not_to_run "$ONE" '{s/^entry:$/&\n  %zs = alloca %Box__BtNode/; /^  store %Box__BtNode %r35, %Box__BtNode\* /s/$/\n  store %Box__BtNode %r35, ptr %zs\n  call void @__nurl_rawdrop.0(i1 false, ptr %zs)/}' __nurl_fn.btree_set__Res__i64
pnc1 the_same_release_told_to_run "validated 0," '{s/^entry:$/&\n  %zs = alloca %Box__BtNode/; /^  store %Box__BtNode %r35, %Box__BtNode\* /s/$/\n  store %Box__BtNode %r35, ptr %zs\n  call void @__nurl_rawdrop.0(i1 true, ptr %zs)/}' __nurl_fn.btree_set__Res__i64
pnc1 a_field_not_emptied_past_another_line "validated 0," '{/^  store %Box__BtNode zeroinitializer, ptr %r[0-9]*$/s/.*/  %zz = add i64 0, 0/}' __nurl_fn.btree_set__Res__i64
pnc1 a_field_given_its_own_value_again "validated 0," '{/^  %r65 = load/h; s/^  store %Box__BtNode zeroinitializer, ptr \(%r[0-9]*\)$/  store %Box__BtNode %r65, ptr \1/}' __nurl_fn.btree_set__Res__i64
pnc1 another_field_emptied "validated 0," '{/^  store %Box__BtNode zeroinitializer, ptr %r[0-9]*$/s/^  store %Box__BtNode zeroinitializer, ptr \(%r[0-9]*\)$/  %zg = getelementptr %Box__BtNode, ptr \1, i32 1\n  store i64 0, ptr %zg/}' __nurl_fn.btree_set__Res__i64
# (AGORA-2107) The helpers that callers know by name do what the name says: each broken in turn
HKN="$D/helpers_known_by_name.nu"
"$NURLC" "$HKN" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$HKN" > "$TMP/pnc.core"
for h in __nurl_clone_Job __nurl_clone_Hold __nurl_clone_Vec__opt_String __nurl_cloneif_Job "$(cenv_of oclone 3)"; do
  pnc1 "a_helper_as_nurlc_writes_it_${h}" "$ONE" '' "$h"
done
if out="$(NURL_CERT="$NURL_CERT" python3 "$D/break_helpers.py" "$TMP/pnc.ll" "$TMP/pnc.core" --need __nurl_cloneif,__nurl_cloneifk,__nurl_cloneptr,__cenv_clone,__cenv_oclone,__cenv_adopt,__nurl_clear_if,__nurl_taken_check)"; then
  echo "ok: no_helper_broken_is_validated"
else echo "FAIL: no_helper_broken_is_validated: $out"; fail=1; fi
GIV="$D/captures_given_away.nu"
"$NURLC" "$GIV" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$GIV" > "$TMP/pnc.core"
if [ "$(grep -c '^  store i1 0, i1\* %nsf' "$TMP/pnc.ll")" -lt 2 ]; then echo "FAIL: captures_given_away: no two marks let down"; fail=1; fi
if out="$(NURL_CERT="$NURL_CERT" python3 "$D/break_helpers.py" "$TMP/pnc.ll" "$TMP/pnc.core" --each 9 --need __cenv_clone)"; then
  echo "ok: no_capture_given_away_wrong_is_validated"
else echo "FAIL: no_capture_given_away_wrong_is_validated: $out"; fail=1; fi
# (AGORA-2051) …and an enum's copy copies what the variant there owns, each payload in its place
ENC="$D/copies_of_enums.nu"
"$NURLC" "$ENC" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$ENC" > "$TMP/pnc.core"
for h in __nurl_clone_Tree __nurl_clone_Two __nurl_clone_Vec__Tree __nurl_cloneptr_Tree __nurl_cloneslot_Pair __nurl_cloneslot_String __nurl_clone_Holds; do
  pnc1 "a_copy_of_an_enum_${h}" "$ONE" '' "$h"
done
pnc1 a_copy_of_an_enum_lost_where_the_next_panics "validated 0," '{/@nurl_journal_push_drop2(/d}' __nurl_clone_Two
if out="$(NURL_CERT="$NURL_CERT" python3 "$D/break_helpers.py" "$TMP/pnc.ll" "$TMP/pnc.core" --each 9 --need __nurl_clone,__nurl_cloneslot,__nurl_cloneptr)"; then
  echo "ok: no_copy_of_an_enum_broken_is_validated"
else echo "FAIL: no_copy_of_an_enum_broken_is_validated: $out"; fail=1; fi
# (…a box or an environment that a function of the module's own makes is no new one)
cp "$TMP/pnc.ll" "$TMP/pnc_rt.ll"
own_rt() {  # own_rt <name> <the runtime's function> <its body> <function asked about>
  sed "s/^declare [^@]*@$2(.*/$3/" "$TMP/pnc_rt.ll" > "$TMP/pnc.ll"
  if cmp -s "$TMP/pnc.ll" "$TMP/pnc_rt.ll"; then echo "FAIL: $1: the edit did not apply"; fail=1; else pnc1 "$1" "validated 0," '' "$4"; fi
}
own_rt a_box_of_the_module_s_own_allocator nurl_alloc '@own.b = global [64 x i8] zeroinitializer\ndefine i8* @nurl_alloc(i64 %n) {\nentry:\n  ret i8* getelementptr ([64 x i8], [64 x i8]* @own.b, i64 0, i64 0)\n}' __nurl_cloneslot_Pair
"$NURLC" "$HKN" > "$TMP/pnc_rt.ll" && "$NURLC" --emit-core "$HKN" > "$TMP/pnc.core"
own_rt an_environment_of_the_module_s_own_copy nurl_closure_clone 'define i8* @nurl_closure_clone(i8* %p) {\nentry:\n  ret i8* %p\n}' __nurl_cloneif_Job
own_rt a_release_of_the_module_s_own nurl_free_nonnull 'define void @nurl_free_nonnull(i8* %p) {\nentry:\n  ret void\n}' __nurl_cloneif_Job
OSL="$D/copies_of_owned_slices.nu"
"$NURLC" "$OSL" > "$TMP/pnc.ll" && "$NURLC" --emit-core "$OSL" > "$TMP/pnc.core"
for h in __nurl_clone_sl..Num __nurl_clone_sl..String __nurl_clone_Bag; do pnc1 "a_copy_of_owners_in_a_slice_${h}" "$ONE" '' "$h"; done
if out="$(NURL_CERT="$NURL_CERT" python3 "$D/break_helpers.py" "$TMP/pnc.ll" "$TMP/pnc.core" --each 9 --need __nurl_clone)"; then
  echo "ok: no_copy_of_a_slice_broken_is_validated"
else echo "FAIL: no_copy_of_a_slice_broken_is_validated: $out"; fail=1; fi
# (…a text in a struct is a view of it, but where the struct has a destructor of the program's own)
printf 'define void @__nurl_fn.Bag_drop(%%Bag %%.b) {\nentry:\n  ret void\n}\n' >> "$TMP/pnc.ll"
pnc1 a_copy_of_a_text_that_a_destructor_may_release "validated 0," '' __nurl_clone_Bag
# (AGORA-1874) A capture the body gives away is marked in the environment, by
# its own bit, or by the drop flag of whoever owns it. Each mark taken out, or
# written for the other capture: the value is released twice, caught. A mark
# written with the value given to nobody: it leaks, not validated. A mark whose
# capture is not read off the module: no answer
CAP="$D/captures_given_away_by_a_closure.nu"
for c in 1:taken_mark 3:taken_mark_of_each_of_two 5:taken_mark_in_one_arm 7:no_mark_the_captures_lent 9:flag_of_the_frame 12:flag_of_the_frame_one_closure_further_in 15:flag_of_the_environment_s_own; do
  ed1 "a_closure_that_gives_a_capture_away_with_a_${c#*:}" "$CAP" "__closure_${c%%:*}" "validated 1, unsupported 0, mismatch 0" ""
done
for c in 1 5; do ed1 "closure_${c}_its_taken_mark_left_out_is_caught" "$CAP" "__closure_$c" "$MIS" '/^  store i1 1, ptr /d'; done
for c in 9 12 15; do ed1 "closure_${c}_its_owner_s_flag_left_up_is_caught" "$CAP" "__closure_$c" "$MIS" '/^  store i1 0, i1\* /d'; done
ed1 one_of_two_taken_marks_written_for_the_other_capture_is_caught "$CAP" __closure_3 "$MIS" 's/\(\[2 x i1\] }, ptr %r[0-9]*, i32 0, i32 3, i32\) 1$/\1 0/'
ed1 a_taken_mark_with_the_capture_given_to_nobody_is_not_validated "$CAP" __closure_1 "validated 0," 's/= call i64 @__nurl_fn.eat(/= call i64 @__nurl_fn.size(/'
ed1 a_capture_lent_given_away_is_caught "$CAP" __closure_7 "$MIS" 's/= call i64 @__nurl_fn.size(/= call i64 @__nurl_fn.eat(/'
ed1 a_mark_of_a_field_there_is_none_of_has_no_answer "$CAP" __closure_1 "validated 0, unsupported 1, mismatch 0" 's/^  store i1 1, ptr \(%r[0-9]*\)/  store i8 1, ptr \1/'
capm() {  # capm <what> <the last line's start> <function> <sed on the module, but for the closure>
  "$NURLC" "$CAP" > "$TMP/lw.ll" && "$NURLC" --emit-core "$CAP" > "$TMP/lw.core" || { echo "FAIL: $1: not compiled"; fail=1; return; }
  sed "$4" "$TMP/lw.ll" > "$TMP/lw_e.ll"
  cmp -s "$TMP/lw.ll" "$TMP/lw_e.ll" && { echo "FAIL: $1: the edit did not apply"; fail=1; return; }
  case "$("$NURL_CERT" tv "$TMP/lw_e.ll" --sums "$TMP/lw.core" --fn "$3" | tail -1)" in
    "$2"*) echo "ok: $1" ;;
    *) echo "FAIL: $1"; fail=1 ;;
  esac
}
capm a_frame_s_flag_that_guards_no_slot_has_no_answer "validated 0, unsupported 1, mismatch 0" __closure_9 '/^define i64 @__nurl_fn.framed(/,/^}/s/call void @__dropif_G(i1 %r[0-9]*, ptr/call void @__nurl_other(i1 false, ptr/'
capm a_taken_mark_the_environment_s_destructor_does_not_test_has_no_answer "validated 0, unsupported 1, mismatch 0" __closure_1 '/^define void @__cenv_drop.__closure_1(/,/^}/s/^  br i1 %tk1, label/  br i1 false, label/'
capm a_taken_mark_the_destructor_tests_for_the_other_capture_has_no_answer "validated 0, unsupported 1, mismatch 0" __closure_3 '/^define void @__cenv_drop.__closure_3(/,/^}/s/\(\[2 x i1\] }, ptr %t, i32 0, i32 3, i32\) 0$/\1 1/'
# (…nor one tested in another field, nor a value read under its flag and released
# past it)
capm a_taken_mark_the_destructor_tests_in_another_field_has_no_answer "validated 0, unsupported 1, mismatch 0" __closure_1 '/^define void @__cenv_drop.__closure_1(/,/^}/s/\(%tkp1 = getelementptr .*, ptr %t, i32 0, i32\) 2, i32 0$/\1 3, i32 0/'
capm a_capture_read_under_its_flag_and_released_past_it_has_no_answer "validated 0, unsupported 1, mismatch 0" __closure_15 '/^define void @__cenv_drop.__closure_15(/,/^}/{/^  call void @__nurl_fn.drop__G(/d;s/^  ret void/  call void @__nurl_fn.drop__G(%G %vo2)\n&/}'
capm a_capture_past_its_mark_released_past_the_join_has_no_answer "validated 0, unsupported 1, mismatch 0" __closure_1 '/^define void @__cenv_drop.__closure_1(/,/^}/{/^  call void @__nurl_fn.drop__Vec__i64(/d;s/^  ret void/  call void @__nurl_fn.drop__Vec__i64(%Vec__i64 %v1)\n&/}'
# (…nor one reached by a second name of the environment, nor one that the other
# destructor, of an environment that owns a copy, releases untested)
capm a_capture_released_by_a_second_name_of_the_environment_has_no_answer "validated 0, unsupported 1, mismatch 0" __closure_1 '/^define void @__cenv_drop.__closure_1(/,/^}/s/^  ret void/  %za = bitcast i8* %env to { i64, %Vec__i64, [1 x i1] }*\n  %zp = getelementptr { i64, %Vec__i64, [1 x i1] }, { i64, %Vec__i64, [1 x i1] }* %za, i32 0, i32 1\n  %zv = load %Vec__i64, %Vec__i64* %zp\n  call void @__nurl_fn.drop__Vec__i64(%Vec__i64 %zv)\n&/'
capm a_capture_the_other_destructor_releases_untested_has_no_answer "validated 0, unsupported 1, mismatch 0" __closure_15 '/^define void @__cenv_drop.__closure_15(/{i\
define void @__cenv_odrop.__closure_15(i8* %env) {\
entry:\
  %t = bitcast i8* %env to { i64, %G, i1, i8* }*\
  %q = getelementptr { i64, %G, i1, i8* }, { i64, %G, i1, i8* }* %t, i32 0, i32 1\
  %v = load %G, %G* %q\
  call void @__nurl_fn.drop__G(%G %v)\
  ret void\
}
}'
# (…nor one released by a later link of the destructor, which nurlc writes as a
# chain, `….from1`, where that tests no mark; one that hands the environment on to a
# link that releases nothing is as good as without it)
LINK='/^define void @__cenv_drop.__closure_1(/,/^}/{s/^  ret void/  musttail call void @__cenv_drop.__closure_1.from1(i8* %env)\n&/;s/^}/&\ndefine void @__cenv_drop.__closure_1.from1(i8* %env) {\nentry:\n  %t = bitcast i8* %env to { i64, %Vec__i64, [1 x i1] }*\nREL  ret void\n}/}'
capm a_destructor_in_two_links_is_read "validated 1, unsupported 0, mismatch 0" __closure_1 "${LINK/REL/}"
capm a_capture_a_later_link_releases_untested_has_no_answer "validated 0, unsupported 1, mismatch 0" __closure_1 "${LINK/REL/  %p = getelementptr { i64, %Vec__i64, [1 x i1] \}, { i64, %Vec__i64, [1 x i1] \}* %t, i32 0, i32 1\\n  %v = load %Vec__i64, %Vec__i64* %p\\n  call void @__nurl_fn.drop__Vec__i64(%Vec__i64 %v)\\n}"
# (…nor one whose mark the destructor writes before it tests it; the journal's own
# lines, which a destructor that may stop has, are no use of the environment)
capm a_mark_the_destructor_clears_before_it_tests_it_has_no_answer "validated 0, unsupported 1, mismatch 0" __closure_1 '/^define void @__cenv_drop.__closure_1(/,/^}/s/^  %tk1 = load i1, ptr %tkp1/  store i1 0, ptr %tkp1\n&/'
capm a_destructor_registered_for_a_panic_is_read "validated 1, unsupported 0, mismatch 0" __closure_1 "${LINK/REL/}"';/^define void @__cenv_drop.__closure_1(/,/^}/{s/^  %tkp1 = /  call void @nurl_journal_push(i8* %env)\n  call void @nurl_journal_push_drop2(ptr %env, ptr null, ptr @__cenv_drop.__closure_1.from1)\n&/;s/^  musttail /  call void @nurl_journal_forget_slot(ptr %env)\n&/}'
capm a_destructor_registered_with_another_link_has_no_answer "validated 0, unsupported 1, mismatch 0" __closure_1 "${LINK/REL/}"';/^define void @__cenv_drop.__closure_1(/,/^}/s/^  %tkp1 = /  call void @nurl_journal_push_drop2(ptr %env, ptr null, ptr @__cenv_drop.__closure_3)\n&/'
capm a_capture_released_whatever_its_flag_says_has_no_answer "validated 0, unsupported 1, mismatch 0" __closure_15 '/^define void @__cenv_drop.__closure_15(/,/^}/s/^  br i1 %lo2, label %yo2, label %zo2/  br i1 %lo2, label %yo2, label %yo2/'
capm an_environment_s_flag_its_destructor_does_not_test_has_no_answer "validated 0, unsupported 1, mismatch 0" __closure_15 '/^define void @__cenv_drop.__closure_15(/,/^}/s/^  br i1 %lo[0-9]*, label/  br i1 true, label/'
case "$(bash "$ROOT/tools/ncore/tv.sh" "$ROOT/compiler/tests/p256_ct_field.nu" --journal | tail -1)" in
  *"mismatch 0"*) echo "ok: p256_ct_field: no mismatch" ;;
  *) echo "FAIL: p256_ct_field: a mismatch, or no answer"; fail=1 ;;
esac
# 2b'. (AGORA-1126) a caller binds the result of a function that lends its
# one argument back whole (fwd) as a view of it: main validates, and so
# does a read through the view after a branch (across), and a read of a
# result that may be either of two arguments where it is made (either_read:
# a read of both blocks; one released before it, it is refused), and a
# binding of such a result (either: a view of both), and fwd of that view
# (either_fwd: a view of both too). A loop that gives such a slot a view
# of one block (loop_either): refused, not a mismatch. A join of views of two
# blocks
# (a phi, or a store of each on its own path into one slot): refused. The
# view released (a second release of the owner's block: caught), the owner
# released before a read through the view, or fwd handing back a clone or a
# constant where its summary lends: none validates
"$NURLC" "$D/lent_results_bound_as_views.nu" > "$TMP/lv.ll" || exit 1
"$NURLC" --emit-core "$D/lent_results_bound_as_views.nu" > "$TMP/lv.core" || exit 1
vok _nurl_main "$TMP/lv.ll" --sums "$TMP/lv.core" --fn _nurl_main || { echo "FAIL: a lent result bound as a view does not validate"; fail=1; }
vok __nurl_fn.fwd "$TMP/lv.ll" --sums "$TMP/lv.core" --fn __nurl_fn.fwd || { echo "FAIL: fwd does not validate"; fail=1; }
vok __nurl_fn.across "$TMP/lv.ll" --sums "$TMP/lv.core" --fn __nurl_fn.across || { echo "FAIL: a view read after a branch does not validate"; fail=1; }
vok __nurl_fn.either_read "$TMP/lv.ll" --sums "$TMP/lv.core" --fn __nurl_fn.either_read || { echo "FAIL: a result of one of two arguments read where it is made does not validate"; fail=1; }
# (main's view slot: the alloca fwd's result is stored into; its owner's:
# the alloca the argument handed to fwd is loaded from)
lv_r="$(awk '/^define i64 @_nurl_main\(/ { m = 1 } m && /= call %String @__nurl_fn.fwd\(/ { r = $1 } m && r != "" && $0 ~ ("store %String " r ", ") { sub(/.*, %String\* /, ""); print; exit }' "$TMP/lv.ll")"
lv_o="$(awk '/^define i64 @_nurl_main\(/ { m = 1 } m && /= load %String, %String\* / { a[$1] = $NF } m && /= call %String @__nurl_fn.fwd\(%String / { x = $NF; sub(/\)$/, "", x); print a[x]; exit }' "$TMP/lv.ll")"
[ -n "$lv_r" ] && [ -n "$lv_o" ] || { echo "FAIL: lv's view and owner slots not found"; fail=1; }
lv_edit() {  # lv_edit <name> <awk program>: the edited LLVM, or a failure when nothing changed
  awk "$2" "$TMP/lv.ll" "$TMP/lv.ll" > "$TMP/lv_$1.ll"
  cmp -s "$TMP/lv.ll" "$TMP/lv_$1.ll" && { echo "FAIL: $1: the edit did not apply"; fail=1; return 1; }
  return 0
}
lv_refused() {  # lv_refused <llvm> <name> <fn> <want: mismatch, any, or an unsupported reason>
  local out last; out="$("$NURL_CERT" tv "$1" --sums "$TMP/lv.core" --fn "$3" -v)"; last="$(echo "$out" | tail -1)"
  case "$4:$last" in
    mismatch:*"mismatch "[1-9]*) echo "ok: $2 caught" ;;
    mismatch:*) echo "FAIL: $2 not caught ($last)"; fail=1 ;;
    any:*"mismatch "[1-9]*|any:*"unsupported "[1-9]*) echo "ok: $2 refused" ;;
    any:*) echo "FAIL: $2 not refused ($last)"; fail=1 ;;
    *) if echo "$out" | grep -qF "unsupported: $3: $4"; then echo "ok: $2 unsupported"; else echo "FAIL: $2 not unsupported ($4)"; fail=1; fi ;;
  esac
}
vok __nurl_fn.either "$TMP/lv.ll" --sums "$TMP/lv.core" --fn __nurl_fn.either || { echo "FAIL: a result of one of two arguments bound as a view of both does not validate"; fail=1; }
vok __nurl_fn.either_fwd "$TMP/lv.ll" --sums "$TMP/lv.core" --fn __nurl_fn.either_fwd || { echo "FAIL: fwd of a view of two blocks does not validate"; fail=1; }
vok __nurl_fn.picks_in_turn "$TMP/lv.ll" --sums "$TMP/lv.core" --fn __nurl_fn.picks_in_turn || { echo "FAIL: views of two blocks made in turn in sixteen branches do not validate"; fail=1; }
lv_refused "$TMP/lv.ll" a_loop_giving_a_view_of_both_a_view_of_one __nurl_fn.loop_either "a join whose paths give a borrowed slot views of different blocks, with drop states the model cannot join"
lv_refused "$TMP/lv.ll" a_join_of_views_of_two_blocks_bound_with_no_drop_flag __nurl_fn.joined any
# (each awk program reads the file twice: FNR == NR is the first pass)
lv_edit the_view_of_a_forwarded_owner_released_too "FNR == NR { next } /^define i64 @_nurl_main\\(/ { m = 1 } m && /^  ret i64 / { print \"  call void @__dropif_String(i1 true, ptr $lv_r)\" } { print } m && /^}/ { m = 0 }" \
  && lv_refused "$TMP/lv_the_view_of_a_forwarded_owner_released_too.ll" the_view_of_a_forwarded_owner_released_too _nurl_main mismatch
# (the owner's one release moved ahead of the read through the view: as many
# releases as before, the read after the block is gone)
lv_rel="  call void @__dropif_String(i1 true, ptr $lv_o)"
lv_edit the_owner_released_before_a_read_through_its_view "FNR == NR { if (\$0 ~ /^define i64 @_nurl_main\\(/) p = 1; if (p && \$0 == \"$lv_rel\") n++; if (p && /^}/) p = 0; next } /^define i64 @_nurl_main\\(/ { m = 1 } m && n == 1 && \$0 == \"$lv_rel\" { next } m && n == 1 && index(\$0, \"load %String, %String* $lv_r\") && !d { print \"$lv_rel\"; d = 1 } { print } m && /^}/ { m = 0 }" \
  && { [ "$(grep -c "@__dropif_String(" "$TMP/lv.ll")" = "$(grep -c "@__dropif_String(" "$TMP/lv_the_owner_released_before_a_read_through_its_view.ll")" ] || { echo "FAIL: the owner's release was not moved"; fail=1; }; } \
  && lv_refused "$TMP/lv_the_owner_released_before_a_read_through_its_view.ll" the_owner_released_before_a_read_through_its_view _nurl_main "a value used after it may have been released or handed on"
# (joined's phi taken apart: each path stores its own view, of a block of
# its own, into the one slot the read after the join reads)
lv_j="$(awk '/^define i64 @__nurl_fn.joined\(/ { m = 1 } m && /= phi %String / { p = $1 } m && p != "" && $0 ~ ("store %String " p ", ") { sub(/.*, %String\* /, ""); print; exit }' "$TMP/lv.ll")"
[ -n "$lv_j" ] || { echo "FAIL: joined's view slot not found"; fail=1; }
lv_edit views_of_two_blocks_stored_on_two_paths_into_one_slot "FNR == NR { next } /^define i64 @__nurl_fn.joined\\(/ { m = 1 } m && /= call %String @__nurl_fn.fwd\\(/ { print; print \"  store %String \" \$1 \", %String* $lv_j\"; next } m && /= phi %String / { ph = \$1; next } m && ph != \"\" && \$0 ~ (\"store %String \" ph \", \") { next } { print } m && /^}/ { m = 0 }" \
  && lv_refused "$TMP/lv_views_of_two_blocks_stored_on_two_paths_into_one_slot.ll" views_of_two_blocks_stored_on_two_paths_into_one_slot __nurl_fn.joined any
# (across's owner released on each path of the branch, before the read
# through the view after it)
lv_a="$(awk '/^define i64 @__nurl_fn.across\(/ { m = 1 } m && /= load %String, %String\* / { a[$1] = $NF } m && /= call %String @__nurl_fn.fwd\(%String / { x = $NF; sub(/\)$/, "", x); print a[x]; exit }' "$TMP/lv.ll")"
lv_arel="  call void @__dropif_String(i1 true, ptr $lv_a)"
lv_edit the_owner_released_on_both_paths_before_a_read_through_its_view "FNR == NR { next } /^define i64 @__nurl_fn.across\\(/ { m = 1 } m && \$0 == \"$lv_arel\" { next } { print } m && /^(then_1|else_2):\$/ { print \"$lv_arel\" } m && /^}/ { m = 0 }" \
  && lv_refused "$TMP/lv_the_owner_released_on_both_paths_before_a_read_through_its_view.ll" the_owner_released_on_both_paths_before_a_read_through_its_view __nurl_fn.across "a value used after it may have been released or handed on"
# (either_read's owners released between the call and the read of its
# result: one of them, then both - the result may be a view of either)
lv_er="$(awk '/^define i64 @__nurl_fn.either_read\(/ { m = 1 } m && /= call %String @__nurl_fn.pick\(/ { print $1; exit }' "$TMP/lv.ll")"
[ -n "$lv_er" ] || { echo "FAIL: either_read's call of pick not found"; fail=1; }
for lv_n in 1 2; do
  lv_edit "the_owners_released_before_a_read_of_one_of_two_views_$lv_n" "FNR == NR { if (\$0 ~ /^define i64 @__nurl_fn.either_read\\(/) p = 1; if (p && h < $lv_n && \$0 ~ /call void @__dropif_String\\(i1 true, ptr /) held[h++] = \$0; if (p && /^}/) p = 0; next } /^define i64 @__nurl_fn.either_read\\(/ { m = 1 } m && /call void @__dropif_String\\(i1 true, ptr / { for (q = 0; q < h; q++) if (\$0 == held[q]) next } m && index(\$0, \"(%String $lv_er)\") && \$0 !~ /@__nurl_fn.pick\\(/ { for (q = 0; q < h; q++) print held[q] } { print } m && /^}/ { m = 0 }" \
    && lv_refused "$TMP/lv_the_owners_released_before_a_read_of_one_of_two_views_$lv_n.ll" "the_owners_released_before_a_read_of_one_of_two_views_$lv_n" __nurl_fn.either_read "a value used after it may have been released or handed on"
done
# (a borrowed slot two paths store views of two parameters into, read
# after the join: compiler/tests' ppick, `? == k 1 { ^ a } {} ^ b` - a view
# of either, which the return must lend each of; a summary that lends only
# `a` does not validate it)
"$NURLC" "$ROOT/compiler/tests/join_bound_copy_given_back_to_its_owner.nu" > "$TMP/jb.ll" || exit 1
"$NURLC" --emit-core "$ROOT/compiler/tests/join_bound_copy_given_back_to_its_owner.nu" > "$TMP/jb.core" || exit 1
vok __nurl_fn.ppick "$TMP/jb.ll" --sums "$TMP/jb.core" --fn __nurl_fn.ppick || { echo "FAIL: a view of either of two parameters handed back does not validate"; fail=1; }
awk -F'\t' 'BEGIN { OFS = "\t" } $1 == "sum" && $2 == "ppick" { for (i = 3; i <= NF; i++) { if ($i ~ /^(ret_alias|lsrc|retlend)=0 1$/) sub(/=0 1$/, "=0", $i); if ($i ~ /^lkind=/) $i = "lkind=200" } } { print }' "$TMP/jb.core" > "$TMP/jb_a.core"
cmp -s "$TMP/jb.core" "$TMP/jb_a.core" && { echo "FAIL: ppick's summary was not edited"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/jb.ll" --sums "$TMP/jb_a.core" --fn __nurl_fn.ppick | tail -1)" in
  *"validated 0"*) echo "ok: a_view_of_either_parameter_returned_under_a_summary_lending_one refused" ;;
  *) echo "FAIL: a_view_of_either_parameter_returned_under_a_summary_lending_one validated"; fail=1 ;;
esac
# (either's `t` released before the read through `q`, a view of `s` or `t`;
# since AGORA-1290 the read is two loads, a dead early one beside the
# call-time one, so the release is inserted before the first only -
# before each it would release `t` twice)
lv_et="$(awk '/^define i64 @__nurl_fn.either\(/ { m = 1 } m && /= load %String, %String\* / { a[$1] = $NF } m && /= call %String @__nurl_fn.pick\(/ { x = $0; sub(/.*, %String /, "", x); sub(/,.*/, "", x); print a[x]; exit }' "$TMP/lv.ll")"
lv_eq="$(awk '/^define i64 @__nurl_fn.either\(/ { m = 1 } m && /= call %String @__nurl_fn.pick\(/ { r = $1 } m && r != "" && $0 ~ ("store %String " r ", ") { sub(/.*, %String\* /, ""); print; exit }' "$TMP/lv.ll")"
[ -n "$lv_et" ] && [ -n "$lv_eq" ] || { echo "FAIL: either's slots not found"; fail=1; }
lv_erel="  call void @__dropif_String(i1 true, ptr $lv_et)"
lv_edit the_second_owner_released_before_a_read_of_a_view_of_either "FNR == NR { next } /^define i64 @__nurl_fn.either\\(/ { m = 1 } m && \$0 == \"$lv_erel\" { next } m && !d && index(\$0, \"load %String, %String* $lv_eq\") { print \"$lv_erel\"; d = 1 } { print } m && /^}/ { m = 0 }" \
  && lv_refused "$TMP/lv_the_second_owner_released_before_a_read_of_a_view_of_either.ll" the_second_owner_released_before_a_read_of_a_view_of_either __nurl_fn.either "a value used after it may have been released or handed on"
# (either's `t` released, then the view read through a `__nurl_cloneif`
# that does not clone: its result is a second name of the view of both)
lv_edit the_second_owner_released_before_a_read_through_a_no_clone_of_a_view_of_either "FNR == NR { next } /^define i64 @__nurl_fn.either\\(/ { m = 1 } m && \$0 == \"$lv_erel\" { next } m && /= call i64 @__nurl_fn.string_len\\(%String / { x = \$0; sub(/.*%String /, \"\", x); sub(/\\).*/, \"\", x); print \"$lv_erel\"; print \"  %lvc = call %String @__nurl_cloneif_String(i1 false, %String \" x \")\"; sub(/\\(%String [^)]*\\)/, \"(%String %lvc)\"); print; next } { print } m && /^}/ { m = 0 }" \
  && lv_refused "$TMP/lv_the_second_owner_released_before_a_read_through_a_no_clone_of_a_view_of_either.ll" the_second_owner_released_before_a_read_through_a_no_clone_of_a_view_of_either __nurl_fn.either "a value used after it may have been released or handed on"
# (the view of both through a `select` whose choice is known, then `t`
# released, then the read: the select's result is the chosen operand, the
# view of both, and its read is a read of s and of t)
lv_edit the_second_owner_released_before_a_read_through_a_select_of_a_view_of_either "FNR == NR { next } /^define i64 @__nurl_fn.either\\(/ { m = 1 } m && \$0 == \"$lv_erel\" { next } m && /= call i64 @__nurl_fn.string_len\\(%String / { x = \$0; sub(/.*%String /, \"\", x); sub(/\\).*/, \"\", x); print \"  %lvc = select i1 true, %String \" x \", %String \" x; print \"$lv_erel\"; sub(/\\(%String [^)]*\\)/, \"(%String %lvc)\"); print; next } { print } m && /^}/ { m = 0 }" \
  && lv_refused "$TMP/lv_the_second_owner_released_before_a_read_through_a_select_of_a_view_of_either.ll" the_second_owner_released_before_a_read_through_a_select_of_a_view_of_either __nurl_fn.either "a value used after it may have been released or handed on"
# (either's view of both stored into `t`'s owner slot once it is released:
# the slot's release at the end frees s's or t's block a second time)
lv_edit a_view_of_either_stored_into_a_released_owner_slot "FNR == NR { next } /^define i64 @__nurl_fn.either\\(/ { m = 1 } { print } m && /= call i64 @__nurl_fn.string_len\\(%String / { x = \$0; sub(/.*%String /, \"\", x); sub(/\\).*/, \"\", x); print \"$lv_erel\"; print \"  store %String \" x \", %String* $lv_et\" } m && /^}/ { m = 0 }" \
  && lv_refused "$TMP/lv_a_view_of_either_stored_into_a_released_owner_slot.ll" a_view_of_either_stored_into_a_released_owner_slot __nurl_fn.either "a view of what a call lends back stored into a slot that releases it"
# (either_fwd's `t` released before the read through `fwd q`: fwd's result
# is a view of whatever q may be a view of, s or t)
lv_ft="$(awk '/^define i64 @__nurl_fn.either_fwd\(/ { m = 1 } m && /= load %String, %String\* / { a[$1] = $NF } m && /= call %String @__nurl_fn.pick\(/ { x = $0; sub(/.*, %String /, "", x); sub(/,.*/, "", x); print a[x]; exit }' "$TMP/lv.ll")"
lv_fr="$(awk '/^define i64 @__nurl_fn.either_fwd\(/ { m = 1 } m && /= call %String @__nurl_fn.fwd\(/ { r = $1 } m && r != "" && $0 ~ ("store %String " r ", ") { sub(/.*, %String\* /, ""); print; exit }' "$TMP/lv.ll")"
[ -n "$lv_ft" ] && [ -n "$lv_fr" ] || { echo "FAIL: either_fwd's slots not found"; fail=1; }
lv_frel="  call void @__dropif_String(i1 true, ptr $lv_ft)"
lv_edit the_second_owner_released_before_a_read_through_fwd_of_a_view_of_either "FNR == NR { next } /^define i64 @__nurl_fn.either_fwd\\(/ { m = 1 } m && \$0 == \"$lv_frel\" { next } m && !d && index(\$0, \"load %String, %String* $lv_fr\") { print \"$lv_frel\"; d = 1 } { print } m && /^}/ { m = 0 }" \
  && lv_refused "$TMP/lv_the_second_owner_released_before_a_read_through_fwd_of_a_view_of_either.ll" the_second_owner_released_before_a_read_through_fwd_of_a_view_of_either __nurl_fn.either_fwd "a value used after it may have been released or handed on"
# (main's owner released and its slot given a new block before the read
# through the view: the view is of the old block, not of the slot)
lv_edit the_owner_released_and_given_a_new_block_before_a_read_through_its_view "FNR == NR { if (\$0 ~ /^define i64 @_nurl_main\\(/) p = 1; if (p && sf == \"\" && \$0 ~ /= call %String @__nurl_fn.string_from\\(/) { sf = \$0; sub(/^ *%[^ ]+ = /, \"\", sf) } next } /^define i64 @_nurl_main\\(/ { m = 1 } { print } m && \$0 ~ (\"^  store %String %r[0-9]+, %String\\\\* \" \"$lv_r\" \"\$\") { print \"  call void @__dropif_String(i1 true, ptr $lv_o)\"; print \"  %lvnew = \" sf; print \"  store %String %lvnew, %String* $lv_o\" } m && /^}/ { m = 0 }" \
  && lv_refused "$TMP/lv_the_owner_released_and_given_a_new_block_before_a_read_through_its_view.ll" the_owner_released_and_given_a_new_block_before_a_read_through_its_view _nurl_main "a value used after it may have been released or handed on"
lv_edit a_lending_function_handing_back_a_clone "FNR == NR { next } /^define %String @__nurl_fn.fwd\\(/ { m = 1 } m && /^  ret %String %r[0-9]+\$/ { r = \$3; print \"  %rclone = call %String @__nurl_clone_String(%String \" r \")\"; print \"  ret %String %rclone\"; next } { print } m && /^}/ { m = 0 }" \
  && lv_refused "$TMP/lv_a_lending_function_handing_back_a_clone.ll" a_lending_function_handing_back_a_clone __nurl_fn.fwd any
lv_edit a_lending_function_handing_back_a_constant "FNR == NR { next } /^define %String @__nurl_fn.fwd\\(/ { m = 1 } m && /^  ret %String %r[0-9]+\$/ { print \"  ret %String zeroinitializer\"; next } { print } m && /^}/ { m = 0 }" \
  && lv_refused "$TMP/lv_a_lending_function_handing_back_a_constant.ll" a_lending_function_handing_back_a_constant __nurl_fn.fwd "returns a value other than a block its summary says the result lends"
# 2c. (AGORA-1106) an owner given another by name, then the source given a
# new value before a load of it the clear was deferred to: validated; with
# the source's clear deleted, the source still owns what o owns, and its
# release before the new value frees o's block: caught
"$NURLC" "$D/owner_given_another_by_name_then_the_source_given_a_new_value.nu" > "$TMP/og.ll" || exit 1
"$NURLC" --emit-core "$D/owner_given_another_by_name_then_the_source_given_a_new_value.nu" > "$TMP/og.core" || exit 1
vok _nurl_main "$TMP/og.ll" --sums "$TMP/og.core" --fn _nurl_main || { echo "FAIL: an owner given another by name, the source then given a new value, does not validate"; fail=1; }
awk '/^define i64 @_nurl_main\(/ { m = 1 } { if (m && prev ~ /^  store i1 %r[0-9]+, i1\* %r[0-9]+$/ && $0 ~ /^  store i1 0, i1\* %r[0-9]+$/ && !c++) { prev = $0; next } prev = $0; print } m && /^}/ { m = 0 }' "$TMP/og.ll" > "$TMP/og_noclr.ll"
cmp -s "$TMP/og.ll" "$TMP/og_noclr.ll" && { echo "FAIL: og's edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/og_noclr.ll" --sums "$TMP/og.core" --fn _nurl_main | tail -1)" in
  *"mismatch "[1-9]*) echo "ok: a_source_not_cleared_after_handing_its_value_to_another_owner caught" ;;
  *) echo "FAIL: a_source_not_cleared_after_handing_its_value_to_another_owner not caught"; fail=1 ;;
esac
# 2d. (AGORA-1106) a defer-local released in fn_cleanup under the `dkeep`
# guard: validated (the guarded join's region copied per predecessor). Its
# guarded release deleted, the guard never set, or the outer string
# released twice: refused
"$NURLC" "$D/defer_kept_values_released_in_the_cleanup.nu" > "$TMP/dk.ll" || exit 1
"$NURLC" --emit-core "$D/defer_kept_values_released_in_the_cleanup.nu" > "$TMP/dk.core" || exit 1
vok __nurl_fn.text "$TMP/dk.ll" --sums "$TMP/dk.core" --fn __nurl_fn.text || { echo "FAIL: a defer-local released under its dkeep guard does not validate"; fail=1; }
DKG=$(awk '/^define i64 @__nurl_fn.text\(/{m=1} m && /^  %r[0-9]+ = load i1, i1\* %r[0-9]+$/ {r=$1; p=$NF} m && /^  br i1 %r[0-9]+, label %dkeep\.drop/ && $3 == r"," {print p; exit}' "$TMP/dk.ll")
[ -n "$DKG" ] || { echo "FAIL: text's dkeep guard is not found in the LLVM"; fail=1; }
# (the defer-local's own drop flag: the one set true right after its store)
DKF=$(awk '/^define i64 @__nurl_fn.text\(/{m=1} m && /^defer_body_/ {b=1} b && /^  store i1 true, i1\* %r[0-9]+$/ { print $NF; exit }' "$TMP/dk.ll")
[ -n "$DKF" ] || { echo "FAIL: text's defer-local flag is not found in the LLVM"; fail=1; }
dkbad() {  # dkbad <name> <expected: mismatch, or an unsupported reason> <awk program on text's lines>
  awk -v DF="$DKF" '/^define i64 @__nurl_fn.text\(/{m=1} { if (m) { '"$3"' } else print } m && /^}/ { m = 0 }' "$TMP/dk.ll" > "$TMP/dk_$1.ll"
  cmp -s "$TMP/dk.ll" "$TMP/dk_$1.ll" && { echo "FAIL: $1: the edit did not apply"; fail=1; return; }
  local out; out="$("$NURL_CERT" tv "$TMP/dk_$1.ll" --sums "$TMP/dk.core" --fn __nurl_fn.text -v)"
  if [ "$2" = mismatch ]; then
    if echo "$out" | grep -q "^mismatch: __nurl_fn.text "; then echo "ok: $1 caught"; else echo "FAIL: $1 not caught"; fail=1; fi
  elif echo "$out" | grep -qF "unsupported: __nurl_fn.text: $2"; then echo "ok: $1 unsupported"
  else echo "FAIL: $1 not unsupported ($2)"; fail=1; fi
}
# (the slot's only release gone: the walk finds an owning slot no drop of
# it reads, and fails closed before any graph)
dkbad a_defer_local_whose_guarded_release_is_deleted "an owning slot" 'if ($0 ~ /dkeep\.drop/) g = 1; if (g && $0 ~ /call void @__dropif_String\(i1 %r[0-9]+, ptr %r[0-9]+\)/ && !c++) next; print'
dkbad a_defer_local_whose_guard_is_never_set mismatch "if (\$0 == \"  store i1 true, i1* $DKG\") next; print"
# (review of github#2533) the defer-local's flag loaded while false, then
# stored back after the value was stored and the flag set: the value is
# owned under a false flag and leaks; a flag stored back onto its own slot
# is no change only while it is the flag's current value
dkbad a_stale_flag_stored_back_onto_its_slot "a drop flag copied into a slot that does not hold the source flag's value" 'if ($0 ~ /^defer_body_/) { print; getline; print "  %sv = load i1, i1* " DF; print; next } if ($0 == "  store i1 true, i1* " DF) { print; print "  store i1 %sv, i1* " DF; next } print'
dkbad an_outer_string_released_twice_in_the_cleanup mismatch 'print; if ($0 ~ /call void @__dropif_String\(i1 true, ptr %r[0-9]+\)/ && !c++) print'
# 2e. (AGORA-1106) an owner given another by name on one arm of a value
# block whose phi nothing reads: validated; the arm's flag copy into o
# deleted (other's value handed to no one): caught
"$NURLC" "$D/owner_given_another_by_name_on_one_arm_of_a_value_block.nu" > "$TMP/vb.ll" || exit 1
"$NURLC" --emit-core "$D/owner_given_another_by_name_on_one_arm_of_a_value_block.nu" > "$TMP/vb.core" || exit 1
vok _nurl_main "$TMP/vb.ll" --sums "$TMP/vb.core" --fn _nurl_main || { echo "FAIL: an owner given another by name on one arm of a value block does not validate"; fail=1; }
awk '/^define i64 @_nurl_main\(/{m=1} { if (m && $0 ~ /^  store i1 %r[0-9]+, i1\* %r[0-9]+$/ && !c++) next; print } m && /^}/ { m = 0 }' "$TMP/vb.ll" > "$TMP/vb_noflag.ll"
cmp -s "$TMP/vb.ll" "$TMP/vb_noflag.ll" && { echo "FAIL: vb's edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/vb_noflag.ll" --sums "$TMP/vb.core" --fn _nurl_main | tail -1)" in
  *"mismatch "[1-9]*) echo "ok: an_arm_handing_a_value_to_an_owner_without_its_flag caught" ;;
  *) echo "FAIL: an_arm_handing_a_value_to_an_owner_without_its_flag not caught"; fail=1 ;;
esac
# 2f. (AGORA-1106) an aggregate of owners registered for a panic by one
# journal-only slot: validated, journal-checked. b's flag clear deleted (b
# still owned while handed into the Pair): caught; one more fresh value put
# into the literal before the panicking call, which no registration covers:
# refused
"$NURLC" "$D/aggregate_of_owners_registered_for_a_panic.nu" > "$TMP/ag.ll" || exit 1
"$NURLC" --emit-core "$D/aggregate_of_owners_registered_for_a_panic.nu" > "$TMP/ag.core" || exit 1
AGJ=(--sums "$TMP/ag.core" --journal --core "$TMP/ag.core" --nurlc "$NURLC" --fn __nurl_fn.nested)
vok __nurl_fn.nested "$TMP/ag.ll" "${AGJ[@]}" || { echo "FAIL: an aggregate of owners registered for a panic does not validate"; fail=1; }
BF2=$(awk '/^define void @__nurl_fn.nested\(/{m=1} m && /^  store i1 true, i1\* %r[0-9]+$/ { print $NF; exit }' "$TMP/ag.ll")
awk -v F="$BF2" '/^define void @__nurl_fn.nested\(/{m=1} { if (m && $0 == "  store i1 0, i1* " F) next; print } m && /^}/ { m = 0 }' "$TMP/ag.ll" > "$TMP/ag_noclr.ll"
cmp -s "$TMP/ag.ll" "$TMP/ag_noclr.ll" && { echo "FAIL: ag's clear edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/ag_noclr.ll" "${AGJ[@]}" | tail -1)" in
  *"mismatch "[1-9]*) echo "ok: a_member_still_owned_while_registered_in_an_aggregate caught" ;;
  *) echo "FAIL: a_member_still_owned_while_registered_in_an_aggregate not caught"; fail=1 ;;
esac
OI=$(awk '/^define void @__nurl_fn.nested\(/{m=1} m && /= insertvalue %Outer zeroinitializer, %Pair/ { print $1; exit }' "$TMP/ag.ll")
awk -v OI="$OI" '/^define void @__nurl_fn.nested\(/{m=1} { if (m && $0 ~ /= call %Bomb @__nurl_fn.late\(/) { print "  %xb = call %Bomb @__nurl_fn.bomb(i64 7)"; print "  %xo = insertvalue %Outer " OI ", %Bomb %xb, 1"; print; next } if (m && index($0, "insertvalue %Outer " OI ",") && $0 !~ /zeroinitializer/) sub("%Outer " OI ",", "%Outer %xo,"); print } m && /^}/ { m = 0 }' "$TMP/ag.ll" > "$TMP/ag_extra.ll"
cmp -s "$TMP/ag.ll" "$TMP/ag_extra.ll" && { echo "FAIL: ag's extra-value edit did not apply"; fail=1; }
if "$NURL_CERT" tv "$TMP/ag_extra.ll" "${AGJ[@]}" -v | grep -qF "unsupported: __nurl_fn.nested: an aggregate owed a hand-on at a panicking call"; then
  echo "ok: an_aggregate_carrying_a_value_no_registration_covers refused"
else echo "FAIL: an_aggregate_carrying_a_value_no_registration_covers not refused"; fail=1; fi
# (the registration's flag set false before the panicking call: the drain
# skips the Pair, and b, handed into it, leaks; caught, review of github#2533)
awk '/^define void @__nurl_fn.nested\(/{m=1} { print; if (m && $0 ~ /call void @nurl_journal_push_drop2\(ptr %j[0-9]+, ptr %k[0-9]+, ptr @__jdrop_Pair\)/ && !d++) { split($0, a, "ptr "); f = a[3]; sub(/,.*/, "", f); print "  store i1 0, ptr " f } } m && /^}/ { m = 0 }' "$TMP/ag.ll" > "$TMP/ag_off.ll"
cmp -s "$TMP/ag.ll" "$TMP/ag_off.ll" && { echo "FAIL: ag's flag-off edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/ag_off.ll" "${AGJ[@]}" | tail -1)" in
  *"mismatch "[1-9]*) echo "ok: an_aggregate_registration_turned_off_before_the_panic caught" ;;
  *) echo "FAIL: an_aggregate_registration_turned_off_before_the_panic not caught"; fail=1 ;;
esac
# (two aggregates built on one partial literal, {b}: the registered one
# carries x, the other y. They share b, so the registration's merge rewrites
# both, but y is in no journal entry: the other aggregate keeps its count
# and is refused at the panicking call, review of github#2533)
awk '/^define void @__nurl_fn.nested\(/{m=1} { if (m && $0 ~ /^  store %Pair %r[0-9]+, ptr %j[0-9]+$/ && !d++) { print "  %ya = call %Bomb @__nurl_fn.bomb(i64 5)"; print "  %ra = insertvalue %Pair " PB ", %Bomb %ya, 1" } if (m && $0 ~ /= insertvalue %Pair zeroinitializer, %Bomb %r[0-9]+, 0$/) { PB = $1 } print } m && /^}/ { m = 0 }' "$TMP/ag.ll" > "$TMP/ag_share.ll"
cmp -s "$TMP/ag.ll" "$TMP/ag_share.ll" && { echo "FAIL: ag's shared-member edit did not apply"; fail=1; }
if "$NURL_CERT" tv "$TMP/ag_share.ll" "${AGJ[@]}" -v | grep -qF "unsupported: __nurl_fn.nested: an aggregate owed a hand-on at a panicking call"; then
  echo "ok: an_aggregate_sharing_a_member_with_a_registered_one_carrying_its_own_value refused"
else echo "FAIL: an_aggregate_sharing_a_member_with_a_registered_one_carrying_its_own_value not refused"; fail=1; fi
# 2g. (AGORA-1106) two `if` arms each arm a defer, released in one cleanup
# under two guards in sequence: several joins copied before the walk knows
# every guard (more rounds than one guard needs)
"$NURLC" "$ROOT/compiler/tests/defer_in_an_arm_not_taken.nu" > "$TMP/da.ll" || exit 1
"$NURLC" --emit-core "$ROOT/compiler/tests/defer_in_an_arm_not_taken.nu" > "$TMP/da.core" || exit 1
vok __nurl_fn.fill "$TMP/da.ll" --sums "$TMP/da.core" --fn __nurl_fn.fill || { echo "FAIL: two arms' defers released in one cleanup do not validate"; fail=1; }
# 2h. (AGORA-1106) a loop that registers each round's temporary with the
# panic journal: its header meets an unregistered state from outside and a
# registered one along its back-edge; peeled once, it validates. The
# registration deleted, or the release of the round before: caught
"$NURLC" "$D/loop_temporary_with_a_destructor.nu" > "$TMP/fl.ll" || exit 1
"$NURLC" --emit-core "$D/loop_temporary_with_a_destructor.nu" > "$TMP/fl.core" || exit 1
FLJ=(--sums "$TMP/fl.core" --journal --core "$TMP/fl.core" --nurlc "$NURLC" --fn __nurl_fn.kept_loop)
vok __nurl_fn.kept_loop "$TMP/fl.ll" "${FLJ[@]}" || { echo "FAIL: a loop registering each round's temporary does not validate"; fail=1; }
flbad() {  # flbad <name> <awk program on kept_loop's lines>
  awk '/^define void @__nurl_fn.kept_loop\(/{m=1} { if (m) { '"$2"' } else print } m && /^}/ { m = 0 }' "$TMP/fl.ll" > "$TMP/fl_$1.ll"
  cmp -s "$TMP/fl.ll" "$TMP/fl_$1.ll" && { echo "FAIL: $1: the edit did not apply"; fail=1; return; }
  case "$("$NURL_CERT" tv "$TMP/fl_$1.ll" "${FLJ[@]}" | tail -1)" in
    *"mismatch "[1-9]*) echo "ok: $1 caught" ;;
    *) echo "FAIL: $1 not caught"; fail=1 ;;
  esac
}
flbad a_loop_temporary_never_registered_for_a_panic 'if ($0 ~ /nurl_journal_push_drop2/) next; print'
flbad a_loop_temporary_of_the_round_before_never_released 'if ($0 ~ /^loop_check_/) c = 1; if (c && $0 ~ /call void @__dropif_Kept\(i1 %r[0-9]+, ptr %r[0-9]+\)/ && !d++) next; print'
# 2i. (AGORA-1106) a slot given a borrowed parameter's value, which nothing
# releases: the slot stays a readable view; a release put in: caught
"$NURLC" "$ROOT/compiler/tests/ownership_hand_memory.nu" > "$TMP/hm.ll" || exit 1
"$NURLC" --emit-core "$ROOT/compiler/tests/ownership_hand_memory.nu" > "$TMP/hm.core" || exit 1
vok __nurl_fn.jobs_run "$TMP/hm.ll" --sums "$TMP/hm.core" --fn __nurl_fn.jobs_run || { echo "FAIL: a slot holding a borrowed parameter does not validate"; fail=1; }
# (on the path that keeps the parameter in the slot, the fall-through's,
# whose return is the second)
awk '/^define i64 @__nurl_fn.jobs_run\(/{m=1} { if (m && /^  ret i64 / && c++ == 1) print "  call void @__dropif_Vec__i64(i1 true, ptr %r0)"; print } m && /^}/ { m = 0 }' "$TMP/hm.ll" > "$TMP/hm_rel.ll"
cmp -s "$TMP/hm.ll" "$TMP/hm_rel.ll" && { echo "FAIL: hm's edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/hm_rel.ll" --sums "$TMP/hm.core" --fn __nurl_fn.jobs_run | tail -1)" in
  *"mismatch "[1-9]*) echo "ok: a_borrowed_parameter_released_by_its_holder caught" ;;
  *) echo "FAIL: a_borrowed_parameter_released_by_its_holder not caught"; fail=1 ;;
esac
# 2j. (AGORA-1106) a field given a new value through a pointer: the old
# value's drop runs in place before the store (`__nurl_rawdrop.<n>`, the
# drop glue of a type whose drop runs no code of its own) while the new
# value is out of its journaled slot. The helper calls only functions that
# cannot start a panic, so it cannot either. The glue made to call a
# panicking function, or to hand the Vec an element dropper: caught
RS="$ROOT/tools/fuzz/holes/rc_set_panicking_before_it_stores_under_recover_runs_clean.nu"
"$NURLC" "$RS" > "$TMP/rs.ll" || exit 1
"$NURLC" --emit-core "$RS" > "$TMP/rs.core" || exit 1
RSJ=(--sums "$TMP/rs.core" --journal --core "$TMP/rs.core" --nurlc "$NURLC" --fn __nurl_fn.rc_set__M)
vok __nurl_fn.rc_set__M "$TMP/rs.ll" "${RSJ[@]}" || { echo "FAIL: a field's old value dropped in place by a helper that cannot panic does not validate"; fail=1; }
rsbad() {  # rsbad <name> <awk program on drop__M's lines>
  awk '/^define void @__nurl_fn.drop__M\(/{m=1} { if (m) { '"$2"' } else print } m && /^}/ { m = 0 }' "$TMP/rs.ll" > "$TMP/rs_$1.ll"
  cmp -s "$TMP/rs.ll" "$TMP/rs_$1.ll" && { echo "FAIL: $1: the edit did not apply"; fail=1; return; }
  case "$("$NURL_CERT" tv "$TMP/rs_$1.ll" "${RSJ[@]}" | tail -1)" in
    *"mismatch "[1-9]*) echo "ok: $1 caught" ;;
    *) echo "FAIL: $1 not caught"; fail=1 ;;
  esac
}
rsbad drop_glue_that_may_panic_run_while_a_value_is_unjournaled 'if ($0 ~ /call void @nurl_vec_drop\(/) { print "  call void @__nurl_fn.__rc_taken_panic__fp4(i64 0)"; next } print'
# (the element dropper a function that may panic: a Vec drop with a direct
# element function is that function's call, read to the fixpoint)
rsbad drop_glue_handing_an_element_dropper_run_while_a_value_is_unjournaled 'if ($0 ~ /call void @nurl_vec_drop\(/) sub(/ptr null/, "ptr @__nurl_fn.__rc_taken_panic__fp4"); print'
rsbad an_element_dropper_behind_a_comment_that_reads_null 'if ($0 ~ /call void @nurl_vec_drop\(/) { sub(/ptr null/, "ptr @__nurl_fn.__rc_taken_panic__fp4"); $0 = $0 " ; , ptr null, " } print'
# (the helper reaching the glue through the drop-if wrapper, the glue made to
# panic: the wrapper is no exemption, review of github#2534)
awk '/^define void @__nurl_fn.drop__M\(/{a=1} /^define linkonce_odr void @__nurl_rawdrop\.[0-9]+\(/{b=1} { if (a && $0 ~ /call void @nurl_vec_drop\(/) { print "  call void @__nurl_fn.__rc_taken_panic__fp4(i64 0)"; next } if (b && $0 ~ /call void @__nurl_fn.drop__M\(/) { print "  call void @__dropif_M(i1 true, ptr %p)"; next } print } /^}/ { a = 0; b = 0 }' "$TMP/rs.ll" > "$TMP/rs_viadropif.ll"
cmp -s "$TMP/rs.ll" "$TMP/rs_viadropif.ll" && { echo "FAIL: rs's drop-if edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/rs_viadropif.ll" "${RSJ[@]}" | tail -1)" in
  *"mismatch "[1-9]*) echo "ok: a_panicking_destructor_behind_a_drop_if_wrapper caught" ;;
  *) echo "FAIL: a_panicking_destructor_behind_a_drop_if_wrapper not caught"; fail=1 ;;
esac
# 2k. (AGORA-1106) nurlc's sink flag: a `select` on a constant key
# (`@.__nurl_sink.<n> = private constant i1 false`) stores a slot's own
# value back, its result the operand the key chooses. The key made true
# (the select stores zero over the box), or a mutable global (the choice
# not known): caught. (nurlc's module writer folds every key it can read, and
# since AGORA-1503 a call leaves the slot of an enum it is handed alone. So the
# edit writes the whole step, as a slot is emptied for a callee that takes its
# value: after the load of a `%Shape` argument, the slot read, the select on the
# key and the store back.)
"$NURLC" "$ROOT/compiler/tests/forward_enum_payload.nu" > "$TMP/fe_w.ll" || exit 1
grep -q '^@\.__nurl_sink\.0 = private constant i1 false$' "$TMP/fe_w.ll" || { echo "FAIL: fe has no sink key"; fail=1; }
awk '/^define void @_nurl_main\(/ { m = 1 }
  { print }
  m && /^  %r[0-9]+ = load %Shape, %Shape\* %r[0-9]+$/ {
    n++; sl = $NF
    print "  %fel" n " = load %Shape, ptr " sl
    print "  %fek" n " = load i1, ptr @.__nurl_sink.0"
    print "  %fes" n " = select i1 %fek" n ", %Shape zeroinitializer, %Shape %fel" n
    print "  store %Shape %fes" n ", ptr " sl
  }
  m && /^}/ { m = 0 }' "$TMP/fe_w.ll" > "$TMP/fe.ll"
grep -q "select i1 %fek1, %Shape zeroinitializer" "$TMP/fe.ll" || { echo "FAIL: fe's selects were not written"; fail=1; }
"$NURLC" --emit-core "$ROOT/compiler/tests/forward_enum_payload.nu" > "$TMP/fe.core" || exit 1
vok _nurl_main "$TMP/fe.ll" --sums "$TMP/fe.core" --fn _nurl_main || { echo "FAIL: a select on a constant sink key does not validate"; fail=1; }
febad() {  # febad <name> <replacement of the key's definition>
  sed "s/^\(@\.__nurl_sink\.[0-9]*\) = private constant i1 false\$/\1 = $2/" "$TMP/fe.ll" > "$TMP/fe_$1.ll"
  cmp -s "$TMP/fe.ll" "$TMP/fe_$1.ll" && { echo "FAIL: $1: the edit did not apply"; fail=1; return; }
  case "$("$NURL_CERT" tv "$TMP/fe_$1.ll" --sums "$TMP/fe.core" --fn _nurl_main | tail -1)" in
    *"mismatch "[1-9]*) echo "ok: $1 caught" ;;
    *) echo "FAIL: $1 not caught"; fail=1 ;;
  esac
}
febad a_sink_key_that_stores_zero_over_an_owned_box 'private constant i1 true'
# (the key a mutable global, the choice not known: refused, review of
# github#2534)
sed "s/^\\(@\\.__nurl_sink\\.[0-9]*\\) = private constant i1 false\$/\\1 = internal global i1 false/" "$TMP/fe.ll" > "$TMP/fe_unknown.ll"
cmp -s "$TMP/fe.ll" "$TMP/fe_unknown.ll" && { echo "FAIL: fe's key edit did not apply"; fail=1; }
if "$NURL_CERT" tv "$TMP/fe_unknown.ll" --sums "$TMP/fe.core" --fn _nurl_main -v | grep -qF "a select between values the walk follows, decided at run time"; then
  echo "ok: a_select_on_a_key_whose_value_is_not_known refused"
else echo "FAIL: a_select_on_a_key_whose_value_is_not_known not refused"; fail=1; fi
# 2l. (AGORA-1106) a closure lending on a value its environment owns: the
# value loaded out of the environment into a slot, the slot's flag set true
# and false again with only its journal registration between. The slot
# never owns it: a view (`.lent`), which validates. The view released at
# the end, or the load made a fresh call result (owned, then handed
# nowhere): caught
CM="$ROOT/compiler/tests/closure_panic_mid_library_move.nu"
"$NURLC" "$CM" > "$TMP/cm.ll" || exit 1
"$NURLC" --emit-core "$CM" > "$TMP/cm.core" || exit 1
CMF=$(awk '/^define void @__closure_[0-9]+\(/{ split($3, w, "("); f = substr(w[1], 2) } /call void @__nurl_fn.bt_take\(/{ print f; exit }' "$TMP/cm.ll")
CMJ=(--sums "$TMP/cm.core" --journal --core "$TMP/cm.core" --nurlc "$NURLC" --fn "$CMF")
vok "$CMF" "$TMP/cm.ll" "${CMJ[@]}" || { echo "FAIL: a closure lending on its environment's value does not validate"; fail=1; }
cmbad() {  # cmbad <name> <awk program on the closure's lines>
  awk -v F="$CMF" '$0 ~ ("^define void @" F "\\(") {m=1} { if (m) { '"$2"' } else print } m && /^}/ { m = 0 }' "$TMP/cm.ll" > "$TMP/cm_$1.ll"
  cmp -s "$TMP/cm.ll" "$TMP/cm_$1.ll" && { echo "FAIL: $1: the edit did not apply"; fail=1; return; }
  case "$("$NURL_CERT" tv "$TMP/cm_$1.ll" "${CMJ[@]}" | tail -1)" in
    *"mismatch "[1-9]*) echo "ok: $1 caught" ;;
    *) echo "FAIL: $1 not caught"; fail=1 ;;
  esac
}
# (since AGORA-1290 the call-time load of the slot sits beside a dead early
# one; the refuter's run search finds no failing run on a graph with the dead
# read, so the edit drops it - the mutation is the unconditional release)
python3 - "$TMP/cm.ll" "$TMP/cm_a_view_of_the_environment_released_by_the_closure.ll" "$CMF" <<'PYEOF'
import sys, re
src, dst, FN = sys.argv[1:4]
L = open(src).read().split("\n")
s = next(i for i, l in enumerate(L) if l.startswith("define void @" + FN + "("))
e = next(k for k in range(s, len(L)) if L[k] == "}")
body = L[s:e + 1]
dr = next(i for i, l in enumerate(body) if re.search(r"call void @__dropif_BTree__String__Res\(i1 %r\d+, ptr %r\d+\)", l))
W = re.search(r"ptr (%r\d+)\)", body[dr]).group(1)
def used_later(reg, i):
    pat = re.compile(r"(?<![A-Za-z0-9_])" + re.escape(reg) + r"(?![A-Za-z0-9_])")
    return any(pat.search(l) for l in body[i + 1:])
dead = set()
for i, l in enumerate(body):
    m = re.search(r"(%r\d+) = load %BTree__String__Res, %BTree__String__Res\* " + re.escape(W) + r"$", l)
    if m and not used_later(m.group(1), i):
        dead.add(i)
out = []
for i, l in enumerate(body):
    if i in dead:
        continue
    if i == dr:
        l = re.sub(r"i1 %r\d+,", "i1 true,", l)
    out.append(l)
L[s:e + 1] = out
open(dst, "w").write("\n".join(L))
PYEOF
cmp -s "$TMP/cm.ll" "$TMP/cm_a_view_of_the_environment_released_by_the_closure.ll" && { echo "FAIL: a_view_of_the_environment_released_by_the_closure: the edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/cm_a_view_of_the_environment_released_by_the_closure.ll" "${CMJ[@]}" | tail -1)" in
  *"mismatch "[1-9]*) echo "ok: a_view_of_the_environment_released_by_the_closure caught" ;;
  *) echo "FAIL: a_view_of_the_environment_released_by_the_closure not caught"; fail=1 ;;
esac
cmbad a_fresh_value_registered_and_turned_off_at_once 'if (!d && $0 ~ /= load %BTree__String__Res, %BTree__String__Res\* %r[0-9]+$/) { d = 1; split($0, w, " "); print "  " w[1] " = call %BTree__String__Res @__nurl_fn.btree_new__String__Res()"; next } print'
cmbad a_field_of_a_local_registered_and_turned_off_at_once 'if ($0 ~ /^entry:$/) { print; print "  %lx = alloca %BTree__String__Res"; next } if (!d && $0 ~ /= load %BTree__String__Res, %BTree__String__Res\* %r[0-9]+$/) { d = 1; sub(/%BTree__String__Res\* %r[0-9]+$/, "%BTree__String__Res* %lx") } print'
# (the environment reached through a by-value parameter, `extractvalue`:
# an owned parameter's storage is the frame's, no view; caught, review of
# github#2534)
awk -v F="$CMF" 'index($0, "define void @" F "(i8* %__env) {") == 1 { print "define void @" F "({ i8* } %__envs) {"; m = 1; next } { print; if (m && $0 == "entry:") { print "  %__env = extractvalue { i8* } %__envs, 0"; m = 0 } }' "$TMP/cm.ll" > "$TMP/cm_byval.ll"
cmp -s "$TMP/cm.ll" "$TMP/cm_byval.ll" && { echo "FAIL: cm's by-value edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/cm_byval.ll" "${CMJ[@]}" | tail -1)" in
  *"mismatch "[1-9]*) echo "ok: a_view_of_a_by_value_parameter_s_field caught" ;;
  *) echo "FAIL: a_view_of_a_by_value_parameter_s_field not caught"; fail=1 ;;
esac
# (the view stored back into its slot, its flag set true, and the path
# ending there, no release to fail on: caught, review of github#2534)
awk -v F="$CMF" 'index($0, "define void @" F "(") == 1 {m=1} { if (m && cut && $0 !~ /^}/) next; print; if (m && !d && $0 ~ /^  store i1 0, i1\* %r[0-9]+$/) { d = 1; split($0, w, " "); fl = w[5]; print "  %vb = load %BTree__String__Res, %BTree__String__Res* " SL; print "  store %BTree__String__Res %vb, %BTree__String__Res* " SL; print "  store i1 1, i1* " fl; print "  unreachable"; cut = 1 } if (m && $0 ~ /^  store %BTree__String__Res %r[0-9]+, %BTree__String__Res\* %r[0-9]+$/ && SL == "") { SL = $NF } } m && /^}/ { m = 0; cut = 0 }' "$TMP/cm.ll" > "$TMP/cm_storeback.ll"
cmp -s "$TMP/cm.ll" "$TMP/cm_storeback.ll" && { echo "FAIL: cm's store-back edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/cm_storeback.ll" "${CMJ[@]}" | tail -1)" in
  *"mismatch "[1-9]*) echo "ok: a_view_stored_back_and_given_a_drop_flag caught" ;;
  *) echo "FAIL: a_view_stored_back_and_given_a_drop_flag not caught"; fail=1 ;;
esac
# (the view's flag set true again: refused, review of github#2534)
awk -v F="$CMF" 'index($0, "define void @" F "(") == 1 {m=1} { print; if (m && !d && $0 ~ /^  store i1 0, i1\* %r[0-9]+$/) { d = 1; split($0, w, " "); print "  store i1 1, i1* " w[5] } } m && /^}/ { m = 0 }' "$TMP/cm.ll" > "$TMP/cm_rearm.ll"
cmp -s "$TMP/cm.ll" "$TMP/cm_rearm.ll" && { echo "FAIL: cm's re-arm edit did not apply"; fail=1; }
if "$NURL_CERT" tv "$TMP/cm_rearm.ll" "${CMJ[@]}" -v | grep -qF "a drop flag set on a slot that holds a view of a value it does not own"; then
  echo "ok: a_view_of_the_environment_given_a_drop_flag refused"
else echo "FAIL: a_view_of_the_environment_given_a_drop_flag not refused"; fail=1; fi
# 2m. (AGORA-1106) a runtime call that cannot panic by its arguments:
# `nurl_closure_drop` of a null environment returns at once
# (runtime_core.c), so an owner no journal entry covers stays sound across
# it. The environment made non-null, its destructor one that may panic: caught
RF="$ROOT/compiler/tests/recover_fiber_interleave.nu"
"$NURLC" "$RF" > "$TMP/rf.ll" || exit 1
"$NURLC" --emit-core "$RF" > "$TMP/rf.core" || exit 1
RFF=$(awk '/^define /{ f = ""; if ($0 ~ /^define void @__closure_[0-9]+\(/) { split($3, w, "("); f = substr(w[1], 2) } } f != "" && /call void @nurl_closure_drop\(i8\* null\)/{ print f; exit }' "$TMP/rf.ll")
RFJ=(--sums "$TMP/rf.core" --journal --core "$TMP/rf.core" --nurlc "$NURLC" --fn "$RFF")
vok "$RFF" "$TMP/rf.ll" "${RFJ[@]}" || { echo "FAIL: a closure drop of a null environment counted as one that may panic"; fail=1; }
awk -v F="$RFF" 'index($0, "define void @" F "(") == 1 {m=1} { if (m && $0 ~ /call void @nurl_closure_drop\(i8\* null\)/) sub(/i8\* null/, "i8* %__env"); print } m && /^}/ { m = 0 }' "$TMP/rf.ll" > "$TMP/rf_env.ll"
cmp -s "$TMP/rf.ll" "$TMP/rf_env.ll" && { echo "FAIL: rf's edit did not apply"; fail=1; }
# (AGORA-1946: as nurlc has it, a release runs an env destructor of the module: one
# that panics is put beside them. Without it nothing panics)
vok "$RFF" "$TMP/rf_env.ll" "${RFJ[@]}" || { echo "FAIL: an environment's release counted as one that may panic in a module with no env destructor that does"; fail=1; }
printf 'define void @__cenv_drop.zz(i8* %%env) {\nentry:\n  call void @nurl_panic(i8* null)\n  ret void\n}\n' >> "$TMP/rf_env.ll"
case "$("$NURL_CERT" tv "$TMP/rf_env.ll" "${RFJ[@]}" | tail -1)" in
  *"mismatch "[1-9]*) echo "ok: a_closure_environment_dropped_past_an_unjournaled_owner caught" ;;
  *) echo "FAIL: a_closure_environment_dropped_past_an_unjournaled_owner not caught"; fail=1 ;;
esac
# 2n. (AGORA-1106) a destructor that may panic is a panic point: the value
# it releases is its own, and every other value the frame owns must be in
# the journal. nurlc journals `s` across `b`'s drop: validated. The entry
# deleted: caught (review of github#2534)
"$NURLC" "$D/destructor_that_may_panic_beside_another_owner.nu" > "$TMP/dp.ll" || exit 1
"$NURLC" --emit-core "$D/destructor_that_may_panic_beside_another_owner.nu" > "$TMP/dp.core" || exit 1
DPJ=(--sums "$TMP/dp.core" --journal --core "$TMP/dp.core" --nurlc "$NURLC" --fn __nurl_fn.two)
vok __nurl_fn.two "$TMP/dp.ll" "${DPJ[@]}" || { echo "FAIL: an owner journaled across a destructor that may panic does not validate"; fail=1; }
awk '/^define void @__nurl_fn.two\(/{m=1} { if (m && $0 ~ /call void @nurl_journal_push_drop2\(ptr %r[0-9]+, ptr null, ptr @__jdrop_String\)/) next; if (m && $0 ~ /call void @nurl_journal_forget_slot\(/) next; print } m && /^}/ { m = 0 }' "$TMP/dp.ll" > "$TMP/dp_nojr.ll"
cmp -s "$TMP/dp.ll" "$TMP/dp_nojr.ll" && { echo "FAIL: dp's edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/dp_nojr.ll" "${DPJ[@]}" | tail -1)" in
  *"mismatch "[1-9]*) echo "ok: an_owner_left_out_of_the_journal_across_a_panicking_destructor caught" ;;
  *) echo "FAIL: an_owner_left_out_of_the_journal_across_a_panicking_destructor not caught"; fail=1 ;;
esac
# 2o. (AGORA-1109) a clone that cannot panic: `nurl_vec_clone` with no
# element cloner allocates and copies, and an allocation that fails aborts
# the process. `rw_get`'s guard, owned across the clone, needs no journal
# entry there: no mismatch (and the function validates: the clone helper's
# result is proved fresh, 2p). The clone given an element cloner, which may
# panic: caught (AGORA-1874: nurlc writes the copy as `__nurl_cloneif_T`, which
# may stop where the clone it calls may)
"$NURLC" "$D/value_cloned_under_a_read_guard.nu" > "$TMP/rw.ll" || exit 1
"$NURLC" --emit-core "$D/value_cloned_under_a_read_guard.nu" > "$TMP/rw.core" || exit 1
grep -q "= call %Vec__u8 @__nurl_cloneif_Vec__u8(" "$TMP/rw.ll" || { echo "FAIL: rw_get's copy is not a clone-if"; fail=1; }
RWJ=(--sums "$TMP/rw.core" --journal --core "$TMP/rw.core" --nurlc "$NURLC" --fn __nurl_fn.rw_get__Vec__u8)
case "$("$NURL_CERT" tv "$TMP/rw.ll" "${RWJ[@]}" | tail -1)" in
  *"mismatch 0"*) echo "ok: a_guard_owned_across_a_clone_that_cannot_panic not refuted" ;;
  *) echo "FAIL: a_guard_owned_across_a_clone_that_cannot_panic refuted"; fail=1 ;;
esac
vok __nurl_fn.rw_get__Vec__u8 "$TMP/rw.ll" "${RWJ[@]}" || { echo "FAIL: a guard owned across a clone that cannot panic does not validate"; fail=1; }
awk '/^define linkonce_odr %Vec__u8 @__nurl_clone_Vec__u8\(/{m=1} { if (m && $0 ~ /call i8\* @nurl_vec_clone\(/) sub(/ptr null/, "ptr @__jdrop_Vec__u8"); print } m && /^}/ { m = 0 }' "$TMP/rw.ll" > "$TMP/rw_cloner.ll"
cmp -s "$TMP/rw.ll" "$TMP/rw_cloner.ll" && { echo "FAIL: rw's edit did not apply"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/rw_cloner.ll" "${RWJ[@]}" | tail -1)" in
  *"mismatch "[1-9]*) echo "ok: a_guard_owned_across_a_clone_with_an_element_cloner caught" ;;
  *) echo "FAIL: a_guard_owned_across_a_clone_with_an_element_cloner not caught"; fail=1 ;;
esac
# 2p. (AGORA-1110) a clone helper's result is fresh when its body proves it:
# each owning field of the value replaced, once, by a fresh clone, every
# other field scalars only. `dup` returns such a clone: validated. The
# helper made to keep a field shared, a field cloned through a function
# whose result is not known fresh, or the value returned as it came (the
# identity): no fresh value, refused
"$NURLC" "$D/struct_of_owners_cloned_and_returned.nu" > "$TMP/cl.ll" || exit 1
"$NURLC" --emit-core "$D/struct_of_owners_cloned_and_returned.nu" > "$TMP/cl.core" || exit 1
vok __nurl_fn.dup "$TMP/cl.ll" --sums "$TMP/cl.core" --fn __nurl_fn.dup || { echo "FAIL: a struct of owners cloned and returned does not validate"; fail=1; }
clbad() {  # clbad <name> <awk program on __nurl_clone_Pair2's lines>
  awk '/^define linkonce_odr %Pair2 @__nurl_clone_Pair2\(/{m=1} { if (m) { '"$2"' } else print } m && /^}/ { m = 0 }' "$TMP/cl.ll" > "$TMP/cl_$1.ll"
  cmp -s "$TMP/cl.ll" "$TMP/cl_$1.ll" && { echo "FAIL: $1: the edit did not apply"; fail=1; return; }
  if "$NURL_CERT" tv "$TMP/cl_$1.ll" --sums "$TMP/cl.core" --fn __nurl_fn.dup -v | grep -qF "returns an owned value that the walk does not track"; then
    echo "ok: $1 refused"
  else echo "FAIL: $1 not refused"; fail=1; fi
}
clbad a_clone_that_keeps_an_owning_field_shared 'if ($0 ~ /%d[345] = /) next; if ($0 ~ /^  ret %Pair2 /) { print "  ret %Pair2 %d2"; next } print'
clbad a_clone_of_a_field_through_a_function_not_known_fresh 'if ($0 ~ /%d4 = call %String @__nurl_clone_String/) sub(/@__nurl_clone_String/, "@nurl_string_alias"); print'
clbad an_identity_clone 'if ($0 ~ /^  ret %Pair2 /) { print "  ret %Pair2 %v"; next } print'
# A fresh clone made and not handed back: it leaks (the walk gives an unused
# call result no slot). Refused
clbad a_clone_that_leaks_an_extra_clone_of_a_field 'if ($0 ~ /^  ret %Pair2 /) print "  %dx = call %String @__nurl_clone_String(%String %d0)"; print'
# A helper that hands the whole value to a clone proved fresh, and returns
# that (`dup` made to call it): validated. Handed to the identity instead:
# refused
clvia() {  # clvia <out> <the callee of __nurl_clone_Pair2_via> [identity]
  awk -v C="$2" -v I="${3:-}" '{ if ($0 ~ /^define %Pair2 @__nurl_fn.dup\(/) {
      if (I != "") { print "define linkonce_odr %Pair2 " C "(%Pair2 %v) {"; print "entry:"; print "  ret %Pair2 %v"; print "}" }
      print "define linkonce_odr %Pair2 @__nurl_clone_Pair2_via(%Pair2 %v) {"; print "entry:"
      print "  %d0 = call %Pair2 " C "(%Pair2 %v)"; print "  ret %Pair2 %d0"; print "}"; m = 1 }
    if (m && $0 ~ /call %Pair2 @__nurl_clone_Pair2\(/) sub(/@__nurl_clone_Pair2\(/, "@__nurl_clone_Pair2_via(")
    print; if (m && /^}/) m = 0 }' "$TMP/cl.ll" > "$1"
}
clvia "$TMP/cl_via.ll" @__nurl_clone_Pair2
grep -q 'call %Pair2 @__nurl_clone_Pair2_via(' "$TMP/cl_via.ll" || { echo "FAIL: cl_via's edit did not apply"; fail=1; }
vok __nurl_fn.dup "$TMP/cl_via.ll" --sums "$TMP/cl.core" --fn __nurl_fn.dup || { echo "FAIL: a clone handed on whole from a fresh clone does not validate"; fail=1; }
clvia "$TMP/cl_via_id.ll" @__nurl_clone_Pair2_id identity
if "$NURL_CERT" tv "$TMP/cl_via_id.ll" --sums "$TMP/cl.core" --fn __nurl_fn.dup -v | grep -qF "returns an owned value that the walk does not track"; then
  echo "ok: a_clone_handed_on_whole_from_the_identity refused"
else echo "FAIL: a_clone_handed_on_whole_from_the_identity not refused"; fail=1; fi
# A fresh result alone is no clone: the whole value handed to a function
# that takes it as a `sink` and hands it back (`pass`), or lends it back
# (`fwd`), whose summaries call their results fresh: refused
for cv in pass fwd; do
  clvia "$TMP/cl_via_$cv.ll" "@__nurl_fn.$cv"
  grep -q "call %Pair2 @__nurl_fn.$cv(%Pair2 %v)" "$TMP/cl_via_$cv.ll" || { echo "FAIL: cl_via_$cv's edit did not apply"; fail=1; }
  if "$NURL_CERT" tv "$TMP/cl_via_$cv.ll" --sums "$TMP/cl.core" --fn __nurl_fn.dup -v | grep -qF "returns an owned value that the walk does not track"; then
    echo "ok: a_clone_handed_on_whole_from_$cv refused"
  else echo "FAIL: a_clone_handed_on_whole_from_$cv not refused"; fail=1; fi
done
# ... or cloned whole twice, only the second handed back: the first leaks
awk '{ if ($0 ~ /^define %Pair2 @__nurl_fn.dup\(/) {
      print "define linkonce_odr %Pair2 @__nurl_clone_Pair2_via(%Pair2 %v) {"; print "entry:"
      print "  %d0 = call %Pair2 @__nurl_clone_Pair2(%Pair2 %v)"; print "  %d1 = call %Pair2 @__nurl_clone_Pair2(%Pair2 %v)"
      print "  ret %Pair2 %d1"; print "}"; m = 1 }
    if (m && $0 ~ /call %Pair2 @__nurl_clone_Pair2\(/ && $0 !~ /%d[01] = /) sub(/@__nurl_clone_Pair2\(/, "@__nurl_clone_Pair2_via(")
    print; if (m && /^}/) m = 0 }' "$TMP/cl.ll" > "$TMP/cl_via_twice.ll"
grep -q 'call %Pair2 @__nurl_clone_Pair2_via(' "$TMP/cl_via_twice.ll" || { echo "FAIL: cl_via_twice's edit did not apply"; fail=1; }
if "$NURL_CERT" tv "$TMP/cl_via_twice.ll" --sums "$TMP/cl.core" --fn __nurl_fn.dup -v | grep -qF "returns an owned value that the walk does not track"; then
  echo "ok: a_clone_handed_on_whole_cloned_twice refused"
else echo "FAIL: a_clone_handed_on_whole_cloned_twice not refused"; fail=1; fi
# ... or handed at argument 1 as well, to one that takes that argument as a
# `sink` and hands it back (`pass2`): argument 0's mode is not the call's
awk '{ if ($0 ~ /^define %Pair2 @__nurl_fn.dup\(/) {
      print "define linkonce_odr %Pair2 @__nurl_clone_Pair2_via(%Pair2 %v) {"; print "entry:"
      print "  %d0 = call %Pair2 @__nurl_fn.pass2(%Pair2 %v, %Pair2 %v)"; print "  ret %Pair2 %d0"; print "}"; m = 1 }
    if (m && $0 ~ /call %Pair2 @__nurl_clone_Pair2\(/) sub(/@__nurl_clone_Pair2\(/, "@__nurl_clone_Pair2_via(")
    print; if (m && /^}/) m = 0 }' "$TMP/cl.ll" > "$TMP/cl_via_pass2.ll"
grep -q 'call %Pair2 @__nurl_clone_Pair2_via(' "$TMP/cl_via_pass2.ll" || { echo "FAIL: cl_via_pass2's edit did not apply"; fail=1; }
if "$NURL_CERT" tv "$TMP/cl_via_pass2.ll" --sums "$TMP/cl.core" --fn __nurl_fn.dup -v | grep -qF "returns an owned value that the walk does not track"; then
  echo "ok: a_clone_handed_on_whole_at_a_second_argument_taken_as_a_sink refused"
else echo "FAIL: a_clone_handed_on_whole_at_a_second_argument_taken_as_a_sink not refused"; fail=1; fi
# ... or to one that lends it back on some calls (`maybe`, `retdyn=1`)
awk '{ if ($0 ~ /^define %Pair2 @__nurl_fn.dup\(/) {
      print "define linkonce_odr %Pair2 @__nurl_clone_Pair2_via(%Pair2 %v) {"; print "entry:"
      print "  %d0 = call %Pair2 @__nurl_fn.maybe(%Pair2 %v, i64 1)"; print "  ret %Pair2 %d0"; print "}"; m = 1 }
    if (m && $0 ~ /call %Pair2 @__nurl_clone_Pair2\(/) sub(/@__nurl_clone_Pair2\(/, "@__nurl_clone_Pair2_via(")
    print; if (m && /^}/) m = 0 }' "$TMP/cl.ll" > "$TMP/cl_via_maybe.ll"
grep -q 'call %Pair2 @__nurl_clone_Pair2_via(' "$TMP/cl_via_maybe.ll" || { echo "FAIL: cl_via_maybe's edit did not apply"; fail=1; }
if "$NURL_CERT" tv "$TMP/cl_via_maybe.ll" --sums "$TMP/cl.core" --fn __nurl_fn.dup -v | grep -qF "returns an owned value that the walk does not track"; then
  echo "ok: a_clone_handed_on_whole_from_maybe refused"
else echo "FAIL: a_clone_handed_on_whole_from_maybe not refused"; fail=1; fi
# A Vec of Strings: the buffer cloned by `nurl_vec_clone`, each String by
# the element cloner, both bodies read: validated. No element cloner (the
# Strings shared), or a cloner that stores the element back uncloned:
# refused
"$NURLC" "$D/vec_of_strings_cloned_and_returned.nu" > "$TMP/vs.ll" || exit 1
"$NURLC" --emit-core "$D/vec_of_strings_cloned_and_returned.nu" > "$TMP/vs.core" || exit 1
vok __nurl_fn.dup "$TMP/vs.ll" --sums "$TMP/vs.core" --fn __nurl_fn.dup || { echo "FAIL: a Vec of Strings cloned and returned does not validate"; fail=1; }
vsbad() {  # vsbad <name> <sed program>
  sed "$2" "$TMP/vs.ll" > "$TMP/vs_$1.ll"
  cmp -s "$TMP/vs.ll" "$TMP/vs_$1.ll" && { echo "FAIL: $1: the edit did not apply"; fail=1; return; }
  if "$NURL_CERT" tv "$TMP/vs_$1.ll" --sums "$TMP/vs.core" --fn __nurl_fn.dup -v | grep -qF "returns an owned value that the walk does not track"; then
    echo "ok: $1 refused"
  else echo "FAIL: $1 not refused"; fail=1; fi
}
vsbad a_vec_of_strings_cloned_with_no_element_cloner 's/@nurl_vec_clone(i8\* \(%[a-z0-9]*\), ptr @__nurl_cloneptr_String,/@nurl_vec_clone(i8* \1, ptr null,/'
vsbad an_element_cloner_that_stores_the_element_back 's/^  store %String %c, %String\* %t$/  store %String %v, %String* %t/'
# The size naming another element type than the core IR's for the Vec (an
# i64's), with no element cloner: the runtime would copy the String
# handles uncloned. Refused
vsbad a_vec_of_strings_cloned_as_one_of_i64 '/^define linkonce_odr %Vec__String @__nurl_clone_Vec__String(/,/^}/{s/getelementptr %String, %String\* null/getelementptr i64, i64* null/;s/ptrtoint %String\* /ptrtoint i64* /;s/ptr @__nurl_cloneptr_String,/ptr null,/}'
# (all three edits made, in the clone helper: the size retyped, and no cloner)
awk '/^define linkonce_odr %Vec__String @__nurl_clone_Vec__String\(/,/^}/' "$TMP/vs_a_vec_of_strings_cloned_as_one_of_i64.ll" > "$TMP/vs_i64_body.ll"
for want in 'getelementptr i64, i64\* null, i32 1' 'ptrtoint i64\* %[a-z0-9]* to i64' '@nurl_vec_clone(i8\* %[a-z0-9]*, ptr null, i64 %'; do
  grep -q "$want" "$TMP/vs_i64_body.ll" || { echo "FAIL: a_vec_of_strings_cloned_as_one_of_i64: the edit '$want' did not apply"; fail=1; }
done
# A field of a vector type, which holds no pointer, left as it came beside
# an owner cloned: the parser keeps its type without spaces (`<4xi64>`), and
# the proof reads it so. The clone-if wrapper returning the clone: validated
"$NURLC" "$D/struct_with_a_vector_field_cloned_and_returned.nu" > "$TMP/clw.ll" || exit 1
"$NURLC" --emit-core "$D/struct_with_a_vector_field_cloned_and_returned.nu" > "$TMP/clw.core" || exit 1
grep -q '^%Wide2 = type { <4 x i64>,' "$TMP/clw.ll" || { echo "FAIL: Wide2's vector field is not a <4 x i64>"; fail=1; }
vok __nurl_cloneif_Wide2 "$TMP/clw.ll" --sums "$TMP/clw.core" --fn __nurl_cloneif_Wide2 || { echo "FAIL: a struct with a vector field cloned and returned does not validate"; fail=1; }
# The field made a vector of pointers, left shared by the clone: refused
sed 's/^%Wide2 = type { <4 x i64>,/%Wide2 = type { <4 x ptr>,/' "$TMP/clw.ll" > "$TMP/clw_ptr.ll"
cmp -s "$TMP/clw.ll" "$TMP/clw_ptr.ll" && { echo "FAIL: clw's edit did not apply"; fail=1; }
if "$NURL_CERT" tv "$TMP/clw_ptr.ll" --sums "$TMP/clw.core" --fn __nurl_cloneif_Wide2 -v | grep -qF "returns an owned value that the walk does not track"; then
  echo "ok: a_clone_that_keeps_a_vector_of_pointers_shared refused"
else echo "FAIL: a_clone_that_keeps_a_vector_of_pointers_shared not refused"; fail=1; fi
# The LLVM read a line at a time (AGORA-1110): a read that fails (a
# directory opens, and its first read fails) is no module, not an empty one
if "$NURL_CERT_BIN" tv "$TMP" >/dev/null 2>&1; then
  echo "FAIL: a module whose read failed was validated"; fail=1
else echo "ok: a_module_whose_read_failed refused"; fi
# 3. a flag cleared before a closure call that only borrows s: the callee's
# modes are not known, so the clear is no hand-on (it was its own
# justification): refused. The flag: the one cleared before `pass`
D3F=$(awk 'index($0, "define") && index($0, "@__nurl_fn.d3(") { m = 1 } m && /store i1 0, i1\* %r/ { print $NF; exit }' "$TMP/fo.ll")
[ -n "$D3F" ] || { echo "FAIL: d3's flag is not found in the LLVM"; fail=1; }
awk -v F="@__nurl_fn.d3(" -v FL="$D3F" 'index($0, "define") && index($0, F) { m = 1 } { if (m && $0 ~ /= call i64 %r[0-9]+\(i8\* %r[0-9]+, %String %r/) print "  store i1 0, i1* " FL; print } m && /^}/ { m = 0 }' "$TMP/fo.ll" > "$TMP/fo_d3.ll"
cmp -s "$TMP/fo.ll" "$TMP/fo_d3.ll" && { echo "FAIL: d3's edit did not apply"; fail=1; }
foc a_flag_cleared_before_a_closure_that_borrows_the_value "$TMP/fo_d3.ll" d3
# 4. every release of Box1 and its helper deleted: Box1 is still owning by
# the core IR's `ty` line, so d4's slot has no drop flag: refused
awk '/^define .*@__dropif_Box1\(/ { skip = 1 } skip { if (/^}/) skip = 0; next } /call void @__dropif_Box1\(/ { next } { print }' "$TMP/fo.ll" > "$TMP/fo_d4.ll"
cmp -s "$TMP/fo.ll" "$TMP/fo_d4.ll" && { echo "FAIL: d4's edit did not apply"; fail=1; }
foc a_struct_type_with_every_drop_deleted "$TMP/fo_d4.ll" d4
# 5. a simd function's `.x86v3` tier releases its Vec twice: certify asked
# for the dispatcher alone, which shows nothing; every tier is checked now
fo a_simd_tier_that_releases_twice d5.x86v3 'print; if ($0 ~ /call void @__dropif_Vec__i64\(i1 true, ptr %r[0-9]+\)/ && !c++) print'

# (the review of AGORA-1067's first part) 6. an aggregate one member of
# which the walk tracks (a clone) and one it does not (the Pair's own field,
# read out of its slot by a field load): a hand-on of the literal handed on the clone
# only, and the Pair's release freed its field again. An owning element that
# is no slot, aggregate or fresh call result is refused where it is put in
fo a_struct_field_put_in_a_literal_beside_a_tracked_clone d8 'if ($0 ~ /= call %String @__nurl_fn.string_from\(i8\* %r[0-9]+\)/ && seen) { fresh = $1; next } if ($0 ~ /string_clone/) seen = 1; if ($0 ~ /^  %r[0-9]+ = getelementptr \[/ && seen) next; if (fresh != "" && index($0, "%String " fresh ", 1")) sub("%String " fresh ", 1", "%String " fld ", 1"); if ($0 ~ /^  %r[0-9]+ = load %String, ptr %r[0-9]+$/ && !seen) fld = $1; print'
# 6b. a local's address stored into a pointer slot through an address tv
# cannot place (a `select`, or a chain of 33 getelementptrs), beside a
# store from outside: the pointer read back out of the slot's field may be
# the local's, so a fresh String stored through it is no hand-off. 0.6.0
# counted such a store as into no slot, read the field as outside, and
# validated the store (a leak into the frame)
G8PS='if ($0 ~ /^  %r8 = alloca %Pair$/) { print; print "  %ps = alloca ptr"; print "  %loc = alloca %String"; next } if ($0 ~ /^  ret i64/) { print "  %fp = getelementptr i8, ptr %ps, i64 0"; print "  %lp = load ptr, ptr %fp"; print "  %ns = call %String @__nurl_fn.string_from(i8* %r25)"; print "  store %String %ns, ptr %lp" }'
fo a_local_address_stored_into_a_slot_through_a_select d8 "$G8PS"' if ($0 ~ /^  store %Pair %r7, %Pair\* %r8$/) { print; print "  store ptr null, ptr %ps"; print "  %sel = select i1 true, ptr %ps, ptr %ps"; print "  store ptr %loc, ptr %sel"; next } print'
fo a_local_address_stored_into_a_slot_through_33_geps d8 "$G8PS"' if ($0 ~ /^  store %Pair %r7, %Pair\* %r8$/) { print; print "  store ptr null, ptr %ps"; p = "%ps"; for (i = 0; i < 33; i++) { print "  %g" i " = getelementptr i8, ptr " p ", i64 0"; p = "%g" i } print "  store ptr %loc, ptr " p; next } print'
# 7. the clone a literal carries released again after the literal was handed
# on: a fresh call result put into an aggregate is a member now, so the
# second release is seen
fo a_clone_released_after_the_literal_carrying_it_was_handed_on d8 'print; if ($0 ~ /call i64 @__nurl_fn.take2\(/) { print "  call void @__dropifv_String(i1 true, %String " cl ")" } if ($0 ~ /= call %String @__nurl_fn.string_clone\(/) cl = $1'
# 7b. a literal of fresh values handed to two sinks: it is a temporary the
# walk tracks, so the second hand-on finds it handed on
fo a_literal_of_fresh_values_handed_on_twice d8 'print; if ($0 ~ /= call i64 @__nurl_fn.take2\(%Box2 %r[0-9]+\)/) { l = $0; sub(/= call/, "x = call", l); sub(/^  %/, "  %t", l); print l }'
# 7c. the clone a literal carries, stored into a flagged local of the frame
# after the literal was handed on and released from there: the literal's
# value owned twice. A value a literal carries is refused where a slot of
# the frame is given it (a journal-only slot, which owns nothing, may be)
fo a_value_a_literal_carries_stored_into_a_local d8 'if ($0 ~ /^  %r[0-9]+ = alloca %Pair$/) { print; print "  %cs = alloca %String"; print "  %cf = alloca i1"; next } if ($0 ~ /= call %String @__nurl_fn.string_clone\(/) cl = $1; if ($0 ~ /^  ret i64/) { print "  store %String " cl ", %String* %cs"; print "  store i1 true, i1* %cf"; print "  %cl = load i1, i1* %cf"; print "  call void @__dropif_String(i1 %cl, ptr %cs)" } print'
# 7d. a literal extended, and its base handed on beside the extension: the
# extension carries the base's fresh value, so the base is no temporary of
# its own any more
fo a_literal_handed_on_beside_its_extension d8 'print; if ($0 ~ /= insertvalue %Box2 zeroinitializer, %String %r[0-9]+, 0$/) b = $1; if ($0 ~ /= call i64 @__nurl_fn.take2\(%Box2 %r[0-9]+\)/) print "  %tb = call i64 @__nurl_fn.take2(%Box2 " b ")"'
# 7e. one fresh value put into both fields of a literal: the literal is one
# temporary, and its release would free that value twice
fo a_fresh_value_put_into_a_literal_twice d8 'if ($0 ~ /= call %String @__nurl_fn.string_clone\(/) cl = $1; if (cl != "" && $0 ~ /= call %String @__nurl_fn.string_from\(i8\* %r[0-9]+\)/) { fr = $1; next } if (cl != "" && $0 ~ /^  %r[0-9]+ = getelementptr \[/) next; if (fr != "" && index($0, "%String " fr ", 1")) sub("%String " fr ", 1", "%String " cl ", 1"); print'
# 7f. a literal extended twice: the second extension, of a base another
# aggregate carries already, would carry its values again
fo a_literal_extended_twice d8 'print; if ($0 ~ /= insertvalue %Box2 zeroinitializer, %String %r[0-9]+, 0$/) b = $1; if ($0 ~ /^  %r[0-9]+ = getelementptr \[/) g = $1; if ($0 ~ /= call i64 @__nurl_fn.take2\(%Box2 %r[0-9]+\)/) { print "  %nf = call %String @__nurl_fn.string_from(i8* " g ")"; print "  %nx = insertvalue %Box2 " b ", %String %nf, 1"; print "  %tn = call i64 @__nurl_fn.take2(%Box2 %nx)" }'
# 7g. a fresh value's field of a literal overwritten by another fresh value:
# the first is lost (a leak the walk would not see)
fo a_fresh_field_replaced_in_a_literal d8 'if ($0 ~ /^  %r[0-9]+ = getelementptr \[/) g = $1; if ($0 ~ /= call i64 @__nurl_fn.take2\(%Box2 %r[0-9]+\)/) { a = $0; sub(/.*take2\(%Box2 /, "", a); sub(/\).*/, "", a); print "  %nf = call %String @__nurl_fn.string_from(i8* " g ")"; print "  %ny = insertvalue %Box2 " a ", %String %nf, 0"; sub("%Box2 " a "\\)", "%Box2 %ny)") } print'
# 7h. a literal handed on, then extended at its other field and handed on
# again: its String is handed on twice. A literal released or handed on is
# no base to extend
fo a_literal_extended_after_it_was_handed_on d6 'print; if ($0 ~ /= call i64 @__nurl_fn.take\(%Pair %r[0-9]+\)/) { a = $0; sub(/.*take\(%Pair /, "", a); sub(/\).*/, "", a); print "  %ne = insertvalue %Pair " a ", i64 5, 1"; print "  %te = call i64 @__nurl_fn.take(%Pair %ne)" }'
# 7i. a sink parameter moved into a flagged local, and the parameter's own
# register put into a literal handed on while the local releases it too:
# the element is what the local holds (moved_to), so the release after the
# hand-on is seen
fo a_moved_parameter_put_in_a_literal_and_released pass 'if ($0 ~ /= alloca %String$/) { print; print "  %pf = alloca i1"; next } if ($0 ~ /^  store %String %\.s, %String\* %r[0-9]+$/) { print; print "  store i1 true, i1* %pf"; slot = $NF; next } if ($0 ~ /call void @__dropif_String\(i1 true, ptr %r[0-9]+\)/) { print "  %lit = insertvalue %Pair zeroinitializer, %String %.s, 0"; print "  %tk = call i64 @__nurl_fn.take(%Pair %lit)"; print "  %pl = load i1, i1* %pf"; print "  call void @__dropif_String(i1 %pl, ptr " slot ")"; next } print'
# 7j. a literal one member of which the walk tracks (d9's moved String),
# handed on, then put into a Nest that is handed on too: its released
# member is kept, so the second hand-on fails on it
fo a_handed_on_literal_nested_and_handed_on_again d9 'print; if ($0 ~ /= call i64 @__nurl_fn.take\(%Pair %r[0-9]+\)/ && !c++) { a = $0; sub(/.*take\(%Pair /, "", a); sub(/\).*/, "", a); print "  %nn = insertvalue %Nest zeroinitializer, %Pair " a ", 0"; print "  %tn = call i64 @__nurl_fn.takenest(%Nest %nn)" }'
# 8. a value stored into an `inout` parameter's field twice: put given a drop
# flag (its first store hands the value on, over the field's old value, which is
# released first: AGORA-2172), validated; the second store hands on what the
# frame no longer holds
awk 'index($0, "define") && index($0, "@__nurl_fn.put(") { m = 1 }
  { if (m && $0 ~ /= alloca %String$/) { print; print "  %rf = alloca i1"; next }
    if (m && $0 ~ /^  store %String %\.s, %String\* %r[0-9]+$/) { print; print "  store i1 true, i1* %rf"; slot = $NF; next }
    if (m && $0 ~ /^  store %String %r[0-9]+, %String\* %r[0-9]+$/) { print "  store i1 0, i1* %rf"; print; next }
    if (m && $0 ~ /^  ret void/) { print "  %rl = load i1, i1* %rf"; print "  call void @__dropif_String(i1 %rl, ptr " slot ")" }
    print }
  m && /^}/ { m = 0 }' "$TMP/fo.ll" > "$TMP/fo_put.ll"
vok __nurl_fn.put "$TMP/fo_put.ll" --sums "$TMP/fo.core" --fn __nurl_fn.put || { echo "FAIL: put given a drop flag does not validate"; fail=1; }
awk 'index($0, "define") && index($0, "@__nurl_fn.put(") { m = 1 }
  { print; if (m && $0 ~ /^  store %String %r[0-9]+, %String\* %r[0-9]+$/ && !c++) { v = $3; sub(/,$/, "", v); print "  %r7u = getelementptr %Box2, %Box2* %.b, i32 0, i32 1"; print "  store %String " v ", %String* %r7u" } }
  m && /^}/ { m = 0 }' "$TMP/fo_put.ll" > "$TMP/fo_put2.ll"
cmp -s "$TMP/fo_put.ll" "$TMP/fo_put2.ll" && { echo "FAIL: put's second store was not added"; fail=1; }
foc a_value_stored_into_a_parameters_fields_twice "$TMP/fo_put2.ll" put

# 9. (AGORA-1209) run-time raw-text hand-over (`select` on `nurl_ret_owned_get()`
# through a non-escaping shuttle alloca): positive control + negative controls
# for each of the three soundness requirements.
"$NURLC" "$ROOT/tools/ncore/certify/raw_strings_held_in_a_vec.nu" > "$TMP/rv.ll" || exit 1
"$NURLC" --emit-core "$ROOT/tools/ncore/certify/raw_strings_held_in_a_vec.nu" > "$TMP/rv.core" || exit 1
vok _nurl_main "$TMP/rv.ll" --sums "$TMP/rv.core" --fn _nurl_main || { echo "FAIL: raw_strings_held_in_a_vec main does not validate"; fail=1; }
# (AGORA-1251) vec_at_loc__str publishes "not owned" (0) on every return, and
# tv reads that from its body: its caller's select picks null, no hand-over.
# The controls below are of a run-time hand-over, so their base has the callee
# publish a bit the walk cannot know (1, "owned"): the caller's select is then
# a hand-over again, and the base still validates.
awk '/^define i8\* @__nurl_fn\.vec_at_loc__str\(/{c=1} c && /^}/{c=0}
  { if (c && $0 ~ /call void @__nurl_ret_owned_pub\(i1 true, i64 %/) sub(/i64 %[A-Za-z0-9_.]+\)/, "i64 1)"); print }' "$TMP/rv.ll" > "$TMP/rv1.ll"
cmp -s "$TMP/rv.ll" "$TMP/rv1.ll" && { echo "FAIL: vec_at_loc__str's published bit not found in rv.ll"; fail=1; }
mv "$TMP/rv1.ll" "$TMP/rv.ll"
vok _nurl_main "$TMP/rv.ll" --sums "$TMP/rv.core" --fn _nurl_main || { echo "FAIL: raw_strings_held_in_a_vec main, its callee publishing 1, does not validate"; fail=1; }
# Extract the exact registers from _nurl_main so edits survive reg numbering changes
read -r RV_CALL RV_GET RV_CMP RV_SEL RV_SHUT RV_SLOT RV_LOAD RV_OTHER <<< "$(awk '
  /^define i64 @_nurl_main\(/ { m = 1 }
  m && /^}/ { m = 0 }
  m && /= call i8\* @__nurl_fn\.nurl_str_cat\(/ && !other { other = $1 }
  m && /= call i8\* @__nurl_fn\.vec_at_loc__str\(/ { vc = $1 }
  m && /= call i64 @nurl_ret_owned_get\(\)/ { rg = $1 }
  m && /= icmp ne i64 / && rg != "" && index($0, rg) { rc = $1 }
  m && /= select i1 / && rc != "" && index($0, rc) { rs = $1 }
  m && /^  store i8\* / && rs != "" && index($0, rs ",") && !sh { sh = $NF }
  m && /= load i8\*, i8\*\* / && sh != "" && $NF == sh && !ld { ld = $1 }
  m && /^  store i8\* / && ld != "" && index($0, ld ",") && !sl { sl = $NF }
  END { print vc, rg, rc, rs, sh, sl, ld, other }' "$TMP/rv.ll")"
[ -n "$RV_SLOT" ] && [ -n "$RV_OTHER" ] || { echo "FAIL: could not locate AGORA-1209 registers in rv.ll"; fail=1; }
rv_unsup() { # rv_unsup <name> <awk program>
  awk -v VC="$RV_CALL" -v RG="$RV_GET" -v RC="$RV_CMP" -v SELR="$RV_SEL" -v SH="$RV_SHUT" -v SL="$RV_SLOT" -v LD="$RV_LOAD" -v OT="$RV_OTHER" \
    '/^define i64 @_nurl_main\(/{m=1} m && /^}/{m=0} { if (m) { '"$2"' } else print }' "$TMP/rv.ll" > "$TMP/rv_$1.ll"
  cmp -s "$TMP/rv.ll" "$TMP/rv_$1.ll" && { echo "FAIL: $1: edit did not apply"; fail=1; return; }
  case "$("$NURL_CERT" tv "$TMP/rv_$1.ll" --sums "$TMP/rv.core" --fn _nurl_main | tail -1)" in
    "validated 0, unsupported 1, mismatch 0") echo "ok: $1 refused (unsupported)" ;;
    *) echo "FAIL: $1 not refused as unsupported"; fail=1 ;;
  esac
}
rv_mis() { # rv_mis <name> <awk program>
  awk -v VC="$RV_CALL" -v RG="$RV_GET" -v RC="$RV_CMP" -v SELR="$RV_SEL" -v SH="$RV_SHUT" -v SL="$RV_SLOT" -v LD="$RV_LOAD" -v OT="$RV_OTHER" \
    '/^define i64 @_nurl_main\(/{m=1} m && /^}/{m=0} { if (m) { '"$2"' } else print }' "$TMP/rv.ll" > "$TMP/rv_$1.ll"
  cmp -s "$TMP/rv.ll" "$TMP/rv_$1.ll" && { echo "FAIL: $1: edit did not apply"; fail=1; return; }
  case "$("$NURL_CERT" tv "$TMP/rv_$1.ll" --sums "$TMP/rv.core" --fn _nurl_main | tail -1)" in
    *"mismatch 1") echo "ok: $1 caught (mismatch 1)" ;;
    *) echo "FAIL: $1 not caught as mismatch"; fail=1 ;;
  esac
}
# (1a) select picks a different call's result (%other), not the call nurl_ret_owned_get reports on
rv_unsup ret_owned_select_wrong_call 'if ($1 == SELR) sub("i8\\* " VC ",", "i8* " OT ","); print'
# (1b) intervening call between vec_at_loc__str and nurl_ret_owned_get invalidates the tie
rv_unsup ret_owned_intervening_call 'if ($1 == RG) print "  call void @nurl_ret_owned_set(i64 1)"; print'
# (1c) inverted icmp polarity (icmp eq 0 selecting %v on true, null on false)
rv_unsup ret_owned_inverted_icmp 'if ($1 == RC) sub("icmp ne i64", "icmp eq i64"); print'
# (2) repeated select on the same call result stored into two raw slots and both released -> double free
rv_mis ret_owned_repeated_select_double_free '
  if ($0 ~ "^  " SL " = alloca i8\\*$") { print; print "  %rv_dup = alloca i8*"; print "  store i8* null, i8** %rv_dup"; next }
  if ($1 == SELR) { print; print "  %rv_sel2 = select i1 " RC ", i8* " VC ", i8* null"; print "  store i8* %rv_sel2, i8** %rv_dup"; next }
  if ($0 == "  call void @__nurl_rawstr_release(i1 true, ptr " SL ")" && ++rel == 2) { print; print "  call void @__nurl_rawstr_release(i1 true, ptr %rv_dup)"; next }
  print'
# (3a) two loads from the shuttle slot stored into two raw slots and both released -> double free
rv_mis ret_owned_shuttle_two_loads_double_free '
  if ($0 ~ "^  " SL " = alloca i8\\*$") { print; print "  %rv_dup = alloca i8*"; print "  store i8* null, i8** %rv_dup"; next }
  if ($1 == LD) { print; print "  %rv_ld2 = load i8*, i8** " SH; print "  store i8* %rv_ld2, i8** %rv_dup"; next }
  if ($0 == "  call void @__nurl_rawstr_release(i1 true, ptr " SL ")" && ++rel == 2) { print; print "  call void @__nurl_rawstr_release(i1 true, ptr %rv_dup)"; next }
  print'
# (3b) hand-over released nowhere (final release deleted) -> leak caught
rv_mis ret_owned_handover_leaked '
  if ($0 == "  call void @__nurl_rawstr_release(i1 true, ptr " SL ")" && ++rel == 2) next; print'
# (3c) shuttle slot overwritten with null (caught: a leak) or an i1 store (refused) before load
# (AGORA-1251: a null stored there is followed, the shuttle then holds
# nothing: the hand-over it held is lost, a leak caught at the return)
rv_mis ret_owned_shuttle_overwritten_before_load '
  print; if ($0 == "  store i8* " SELR ", i8** " SH) print "  store i8* null, i8** " SH'
rv_unsup ret_owned_shuttle_overwritten_by_i1 '
  print; if ($0 == "  store i8* " SELR ", i8** " SH) print "  store i1 true, ptr " SH'
# (3d) shuttle slot escapes (its address passed to a call) -> refused
rv_unsup ret_owned_shuttle_escapes '
  print; if ($0 == "  store i8* " SELR ", i8** " SH) print "  call void @nurl_println(ptr " SH ")"'

# 10. (AGORA-1218) worklist closures (reverse-ordered chains) and bare-symbol
# `ret_owned=str` restricted to declared external/runtime callees only.
python3 - <<'EOF' > "$TMP/wl_chain.ll"
print("declare void @__nurl_rawstr_release(i1, ptr)")
print("define i64 @_nurl_main() {")
print("entry:")
print("  %s = alloca i8*")
print("  store i8* null, i8** %s")
print("  br label %b0")
for i in range(60, 0, -1):
    print(f"b{i}:")
    print(f"  %p{i} = getelementptr i8, ptr %p{i-1}, i64 0")
    print(f"  br label %{'end' if i == 60 else f'b{i+1}'}")
print("b0:")
print("  %p0 = getelementptr i8, ptr %s, i64 0")
print("  br label %b1")
print("end:")
print("  %bad = load i8*, ptr %p60")
print("  call void @__nurl_rawstr_release(i1 true, ptr %s)")
print("  ret i64 0")
print("}")
EOF
if "$NURL_CERT" tv "$TMP/wl_chain.ll" --fn _nurl_main -v | grep -qF "a load through a pointer into a raw text slot"; then
  echo "ok: worklist_reverse_raw_alias_chain refused"
else echo "FAIL: worklist_reverse_raw_alias_chain not refused"; fail=1; fi
# Bare-symbol `ret_owned=str`: a declared runtime symbol (`@nurl_str_int`)
# matches `ret_owned=str`, while a module-defined bare `@foo` does not
cat > "$TMP/bare_ro.core" <<'EOF'
sum	nurl_str_int	1	ret_owned=str	body_done=1
sum	foo	1	ret_owned=str	body_done=1
sum	keep_str	1	keeps=0	body_done=1
EOF
cat > "$TMP/bare_ro.ll" <<'EOF'
declare void @__nurl_rawstr_release(i1, ptr)
declare i8* @nurl_str_int(i64)
declare void @__nurl_fn.keep_str(i8*)
define i8* @foo(i8* %x) {
entry:
  ret i8* %x
}
define i64 @__nurl_fn.use_rt() {
entry:
  %s = alloca i8*
  store i8* null, i8** %s
  %r = call i8* @nurl_str_int(i64 42)
  store i8* %r, i8** %s
  call void @__nurl_rawstr_release(i1 true, ptr %s)
  ret i64 0
}
define i64 @__nurl_fn.use_bare_defined(i8* %x) {
entry:
  %r = call i8* @foo(i8* %x)
  call void @__nurl_fn.keep_str(i8* %r)
  call void @__nurl_fn.keep_str(i8* %r)
  ret i64 0
}
define i64 @__nurl_fn.use_bare_defined_raw(i8* %x) {
entry:
  %s = alloca i8*
  store i8* null, i8** %s
  %r = call i8* @foo(i8* %x)
  store i8* %r, i8** %s
  call void @__nurl_rawstr_release(i1 true, ptr %s)
  ret i64 0
}
EOF
vok __nurl_fn.use_rt "$TMP/bare_ro.ll" --sums "$TMP/bare_ro.core" --fn __nurl_fn.use_rt || { echo "FAIL: declared runtime bare ret_owned=str did not validate"; fail=1; }
vok __nurl_fn.use_bare_defined "$TMP/bare_ro.ll" --sums "$TMP/bare_ro.core" --fn __nurl_fn.use_bare_defined || { echo "FAIL: module-defined bare @foo falsely treated as ret_owned=str"; fail=1; }
if "$NURL_CERT" tv "$TMP/bare_ro.ll" --sums "$TMP/bare_ro.core" --fn __nurl_fn.use_bare_defined_raw -v | grep -qF "a raw text slot given a value not known to be fresh"; then
  echo "ok: module_defined_bare_foo_not_treated_as_raw_fresh refused"
else echo "FAIL: module_defined_bare_foo_not_treated_as_raw_fresh not refused"; fail=1; fi

# 11. (AGORA-1210) a `sink` i8* parameter is taken per path (via meta.reg_slot),
# not per function: two mutually exclusive arms each storing it into a raw slot
# and releasing it both validate, while two stores on the same path are caught
# as a double free (mismatch 1, refuted in the kernel).
cat > "$TMP/rsink_pp.core" <<'EOF'
sum	f_both_arms	2	sink=0	body_done=1
sum	f_same_path	1	sink=0	body_done=1
EOF
cat > "$TMP/rsink_pp.ll" <<'EOF'
declare void @__nurl_rawstr_release(i1, ptr)
define i64 @__nurl_fn.f_both_arms(i8* %x, i1 %c) {
entry:
  %s1 = alloca i8*
  store i8* null, i8** %s1
  %s2 = alloca i8*
  store i8* null, i8** %s2
  br i1 %c, label %then, label %else
then:
  store i8* %x, i8** %s1
  call void @__nurl_rawstr_release(i1 true, ptr %s1)
  br label %join
else:
  store i8* %x, i8** %s2
  call void @__nurl_rawstr_release(i1 true, ptr %s2)
  br label %join
join:
  ret i64 0
}
define i64 @__nurl_fn.f_same_path(i8* %x) {
entry:
  %s1 = alloca i8*
  store i8* null, i8** %s1
  %s2 = alloca i8*
  store i8* null, i8** %s2
  store i8* %x, i8** %s1
  store i8* %x, i8** %s2
  call void @__nurl_rawstr_release(i1 true, ptr %s1)
  call void @__nurl_rawstr_release(i1 true, ptr %s2)
  ret i64 0
}
EOF
vok __nurl_fn.f_both_arms "$TMP/rsink_pp.ll" --sums "$TMP/rsink_pp.core" --fn __nurl_fn.f_both_arms || { echo "FAIL: raw sink parameter on two mutually exclusive arms did not validate"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/rsink_pp.ll" --sums "$TMP/rsink_pp.core" --fn __nurl_fn.f_same_path | tail -1)" in
  *"mismatch 1") echo "ok: raw_sink_param_same_path_double_free caught (mismatch 1)" ;;
  *) echo "FAIL: raw_sink_param_same_path_double_free not caught as mismatch"; fail=1 ;;
esac

# 12. (AGORA-1212, AGORA-1213) raw-text nullness carried across edges & joins
# (including loop pre-store release), null loads right after own release, and
# proven-null register copies into raw slots.
cat > "$TMP/rnull.core" <<'EOF'
sum	nurl_str_int	1	ret_owned=str	body_done=1
EOF
cat > "$TMP/rnull.ll" <<'EOF'
declare i8* @nurl_str_int(i64)
declare void @nurl_free(i8*)
define linkonce_odr void @__nurl_rawstr_release(i1 %c, ptr %p) alwaysinline {
entry:
  br i1 %c, label %t, label %x
t:
  %v = load i8*, ptr %p
  store i8* null, ptr %p
  call void @nurl_free(i8* %v)
  br label %x
x:
  ret void
}
define i64 @__nurl_fn.raw_null_across_edge() {
entry:
  %s = alloca i8*
  store i8* null, i8** %s
  br label %next
next:
  call void @__nurl_rawstr_release(i1 true, ptr %s)
  ret i64 0
}
define i64 @__nurl_fn.raw_null_both_join_paths(i1 %c) {
entry:
  %s = alloca i8*
  store i8* null, i8** %s
  br i1 %c, label %then, label %else
then:
  %r1 = call i8* @nurl_str_int(i64 1)
  store i8* %r1, i8** %s
  call void @__nurl_rawstr_release(i1 true, ptr %s)
  br label %join
else:
  %r2 = call i8* @nurl_str_int(i64 2)
  store i8* %r2, i8** %s
  call void @__nurl_rawstr_release(i1 true, ptr %s)
  br label %join
join:
  call void @__nurl_rawstr_release(i1 true, ptr %s)
  ret i64 0
}
define i64 @__nurl_fn.raw_null_only_one_join_path(i1 %c) {
entry:
  %s = alloca i8*
  br i1 %c, label %then, label %else
then:
  store i8* null, i8** %s
  br label %join
else:
  br label %join
join:
  call void @__nurl_rawstr_release(i1 true, ptr %s)
  ret i64 0
}
define i64 @__nurl_fn.raw_null_loop_pre_store_release(i1 %c) {
entry:
  %s = alloca i8*
  store i8* null, i8** %s
  br label %hdr
hdr:
  br i1 %c, label %body, label %exit
body:
  call void @__nurl_rawstr_release(i1 true, ptr %s)
  %r = call i8* @nurl_str_int(i64 1)
  store i8* %r, i8** %s
  call void @__nurl_rawstr_release(i1 true, ptr %s)
  br label %hdr
exit:
  call void @__nurl_rawstr_release(i1 true, ptr %s)
  ret i64 0
}
define i64 @__nurl_fn.raw_null_loop_alias_rel_backedge(i1 %c) {
entry:
  %s = alloca i8*
  %t = alloca i8*
  store i8* null, i8** %s
  store i8* null, i8** %t
  br label %hdr
hdr:
  br i1 %c, label %body, label %exit
body:
  call void @__nurl_rawstr_release(i1 true, ptr %s)
  %r = call i8* @nurl_str_int(i64 1)
  store i8* %r, i8** %s
  store i8* %r, i8** %t
  call void @__nurl_rawstr_release(i1 true, ptr %t)
  br label %hdr
exit:
  ret i64 0
}
define i64 @__nurl_fn.raw_null_load_after_own_release() {
entry:
  %a = alloca i8*
  %b = alloca i8*
  store i8* null, i8** %a
  %r = call i8* @nurl_str_int(i64 1)
  store i8* %r, i8** %a
  call void @__nurl_rawstr_release(i1 true, ptr %a)
  %v = load i8*, i8** %a
  store i8* %v, i8** %b
  call void @__nurl_rawstr_release(i1 true, ptr %b)
  ret i64 0
}
define i64 @__nurl_fn.raw_dangling_load_after_alias_release(i1 %c) {
entry:
  %a = alloca i8*
  %b = alloca i8*
  store i8* null, i8** %a
  store i8* null, i8** %b
  br i1 %c, label %then, label %else
then:
  %r = call i8* @nurl_str_int(i64 1)
  store i8* %r, i8** %a
  store i8* %r, i8** %b
  call void @__nurl_rawstr_release(i1 true, ptr %b)
  %v = load i8*, i8** %a
  ret i64 0
else:
  call void @__nurl_rawstr_release(i1 true, ptr %a)
  ret i64 0
}
define i64 @__nurl_fn.raw_proven_null_stored_over_live() {
entry:
  %a = alloca i8*
  %b = alloca i8*
  store i8* null, i8** %a
  store i8* null, i8** %b
  %r = call i8* @nurl_str_int(i64 1)
  store i8* %r, i8** %b
  %v = load i8*, i8** %a
  store i8* %v, i8** %b
  call void @__nurl_rawstr_release(i1 true, ptr %a)
  call void @__nurl_rawstr_release(i1 true, ptr %b)
  ret i64 0
}
EOF
vok __nurl_fn.raw_null_across_edge "$TMP/rnull.ll" --sums "$TMP/rnull.core" --fn __nurl_fn.raw_null_across_edge || { echo "FAIL: raw_null_across_edge did not validate"; fail=1; }
vok __nurl_fn.raw_null_both_join_paths "$TMP/rnull.ll" --sums "$TMP/rnull.core" --fn __nurl_fn.raw_null_both_join_paths || { echo "FAIL: raw_null_both_join_paths did not validate"; fail=1; }
vok __nurl_fn.raw_null_loop_pre_store_release "$TMP/rnull.ll" --sums "$TMP/rnull.core" --fn __nurl_fn.raw_null_loop_pre_store_release || { echo "FAIL: raw_null_loop_pre_store_release did not validate"; fail=1; }
vok __nurl_fn.raw_null_load_after_own_release "$TMP/rnull.ll" --sums "$TMP/rnull.core" --fn __nurl_fn.raw_null_load_after_own_release || { echo "FAIL: raw_null_load_after_own_release did not validate"; fail=1; }
case "$("$NURL_CERT" tv "$TMP/rnull.ll" --sums "$TMP/rnull.core" --fn __nurl_fn.raw_null_only_one_join_path | tail -1)" in
  *"mismatch 1") echo "ok: raw_null_only_one_join_path caught (mismatch 1)" ;;
  *) echo "FAIL: raw_null_only_one_join_path not caught as mismatch"; fail=1 ;;
esac
case "$("$NURL_CERT" tv "$TMP/rnull.ll" --sums "$TMP/rnull.core" --fn __nurl_fn.raw_null_loop_alias_rel_backedge | tail -1)" in
  *"mismatch 1") echo "ok: raw_null_loop_alias_rel_backedge caught (mismatch 1)" ;;
  *) echo "FAIL: raw_null_loop_alias_rel_backedge not caught as mismatch"; fail=1 ;;
esac
case "$("$NURL_CERT" tv "$TMP/rnull.ll" --sums "$TMP/rnull.core" --fn __nurl_fn.raw_dangling_load_after_alias_release | tail -1)" in
  *"mismatch 1") echo "ok: raw_dangling_load_after_alias_release caught (mismatch 1)" ;;
  *) echo "FAIL: raw_dangling_load_after_alias_release not caught as mismatch"; fail=1 ;;
esac
if "$NURL_CERT" tv "$TMP/rnull.ll" --sums "$TMP/rnull.core" --fn __nurl_fn.raw_proven_null_stored_over_live -v | grep -qF "null stored over a value the slot owns"; then
  echo "ok: raw_proven_null_stored_over_live refused"
else echo "FAIL: raw_proven_null_stored_over_live not refused"; fail=1; fi

# 13. A raw text in a struct's `s` field: a view while the text's own slot
# still releases it, handed over inside the struct where nothing does. Both
# validate; the text released before the struct whose destructor reads it:
# caught.
"$NURLC" "$D/raw_text_shown_by_a_struct.nu" > "$TMP/rt.ll" || exit 1
"$NURLC" --emit-core "$D/raw_text_shown_by_a_struct.nu" > "$TMP/rt.core" || exit 1
RTJ=(--sums "$TMP/rt.core" --journal --core "$TMP/rt.core" --nurlc "$NURLC")
for f in shows hands_over hands_over_an_owner; do
  vok "__nurl_fn.$f" "$TMP/rt.ll" "${RTJ[@]}" --fn "__nurl_fn.$f" || { echo "FAIL: $f (a raw text in a struct) does not validate"; fail=1; }
done
# rt_edit <name> <function> <awk program>: the function of rt.ll with a line of
# its own put where the struct would read a text that is gone: a mismatch
rt_edit() {
  awk -v F="@__nurl_fn.$2\\\\(" '$0 ~ "^define .*" F {m=1} '"$3"' {print} m && /^}/{m=0}' "$TMP/rt.ll" > "$TMP/$1.ll"
  cmp -s "$TMP/rt.ll" "$TMP/$1.ll" && { echo "FAIL: $1's edit did not apply"; fail=1; return; }
  if "$NURL_CERT" tv "$TMP/$1.ll" "${RTJ[@]}" --fn "__nurl_fn.$2" -v | grep -q "^mismatch: "; then
    echo "ok: $1 caught"
  else echo "FAIL: $1 not caught"; fail=1; fi
}
RTS='m && /call void @__nurl_rawstr_release\(/{rel=$0}'
# released while the struct's destructor is still to read it
rt_edit a_struct_released_after_the_text_it_shows shows "$RTS"' m && /call void @nurl_println\(/{print rel}'
# another text in the slot: the one the struct shows is gone all the same
rt_edit a_text_replaced_while_a_struct_shows_it shows "$RTS"' m && /call void @nurl_println\(/{print rel; print "  %zz = call i8* @__nurl_fn.nurl_str_cat(i8* %r0, i8* %r2)"; print "  store i8* %zz, i8** %r5"}'
# the struct never in a slot, and handed to the caller
rt_edit a_struct_returned_after_the_text_it_shows hands_over_an_owner "$RTS"' m && /^  ret %W/{print "  call void @__nurl_rawstr_release(i1 true, ptr " raw ")"} m && /= alloca i8\*/{raw=$1}'

# 14. A slice of closures in the journal: its thunk's name has a `$`, and
# `nurl_closure_adopt` may panic only if a method of the module that copies an
# environment may. A registration that is not read: refused, never passed over.
"$NURLC" "$D/slice_of_closures_journaled_across_a_panic.nu" > "$TMP/sj.ll" || exit 1
"$NURLC" --emit-core "$D/slice_of_closures_journaled_across_a_panic.nu" > "$TMP/sj.core" || exit 1
SJJ=(--sums "$TMP/sj.core" --journal --core "$TMP/sj.core" --nurlc "$NURLC" --fn __nurl_fn.holds)
grep -q 'nurl_journal_push_drop2(.*@__jdrop_[A-Za-z0-9_.]*\$' "$TMP/sj.ll" || { echo "FAIL: no thunk with a \$ in its name to read"; fail=1; }
vok __nurl_fn.holds "$TMP/sj.ll" "${SJJ[@]}" || { echo "FAIL: a slice of closures journaled across a panic does not validate"; fail=1; }
awk '/@__nurl_fn.holds\(/ && /^define/{m=1} m && /nurl_journal_push_drop2\(.*\$/{sub(/\(ptr %r[0-9]+,/, "(ptr null,")} {print} m && /^}/{m=0}' "$TMP/sj.ll" > "$TMP/sj_unread.ll"
cmp -s "$TMP/sj.ll" "$TMP/sj_unread.ll" && { echo "FAIL: sj's edit did not apply"; fail=1; }
if "$NURL_CERT" tv "$TMP/sj_unread.ll" "${SJJ[@]}" -v | grep -qF "a journal registration not read"; then
  echo "ok: a_journal_registration_not_read refused"
else echo "FAIL: a_journal_registration_not_read not refused"; fail=1; fi
# the registration left out: the panic finds the slice in no journal
awk '/@__nurl_fn.holds\(/ && /^define/{m=1} m && /nurl_journal_push_drop2\(.*\$/{next} {print} m && /^}/{m=0}' "$TMP/sj.ll" > "$TMP/sj_none.ll"
case "$("$NURL_CERT" tv "$TMP/sj_none.ll" "${SJJ[@]}" | tail -1)" in
  *"mismatch "[1-9]*) echo "ok: a_slice_of_closures_in_no_journal_across_a_panic caught" ;;
  *) echo "FAIL: a_slice_of_closures_in_no_journal_across_a_panic not caught"; fail=1 ;;
esac

# 15. The result's slot registered at each `^`, under flags that are always
# true there: no wrong flag. One of them false where it is registered, which
# leaves the result to nobody when the `defer` panics: caught. (Called without
# the wrapper that asks for a refutation: tv does not follow a value a `defer`
# keeps past the `^`, so there is no graph to refute, only the wrong flag.)
"$NURLC" "$D/result_slot_registered_at_each_return.nu" > "$TMP/rr.ll" || exit 1
"$NURLC" --emit-core "$D/result_slot_registered_at_each_return.nu" > "$TMP/rr.core" || exit 1
RRJ=(--sums "$TMP/rr.core" --journal --core "$TMP/rr.core" --nurlc "$NURLC" --fn __nurl_fn.two)
case "$("$NURL_CERT" tv "$TMP/rr.ll" "${RRJ[@]}" | tail -1)" in
  *"mismatch 0"*) echo "ok: a result slot registered under two flags that are always true" ;;
  *) echo "FAIL: a result slot registered under two flags that are always true is called a mismatch"; fail=1 ;;
esac
awk '/@__nurl_fn.two\(/ && /^define/{m=1} m && /store i1 true, ptr/{n++; if (n == 2) sub(/i1 true/, "i1 false")} {print} m && /^}/{m=0}' "$TMP/rr.ll" > "$TMP/rr_false.ll"
cmp -s "$TMP/rr.ll" "$TMP/rr_false.ll" && { echo "FAIL: rr's edit did not apply"; fail=1; }
if "$NURL_CERT_BIN" tv "$TMP/rr_false.ll" "${RRJ[@]}" -v | grep -q "^mismatch: .*slot journaled with wrong flag or twice"; then
  echo "ok: a_result_registered_under_a_false_flag caught"
else echo "FAIL: a_result_registered_under_a_false_flag not caught"; fail=1; fi

# 16. An `inout` parameter's value handed on by a second name: the function's
# own once the caller's place is emptied. Left in its place, handed on twice,
# or handed on nowhere: caught.
"$NURLC" "$D/parameter_handed_on_by_a_second_name.nu" > "$TMP/pn.ll" || exit 1
"$NURLC" --emit-core "$D/parameter_handed_on_by_a_second_name.nu" > "$TMP/pn.core" || exit 1
PNJ=(--sums "$TMP/pn.core" --journal --core "$TMP/pn.core" --nurlc "$NURLC" --fn __nurl_fn.hands_on)
vok __nurl_fn.hands_on "$TMP/pn.ll" "${PNJ[@]}" || { echo "FAIL: a parameter handed on by a second name does not validate"; fail=1; }
# fn_edit <name> <file> <function> <awk program> <tv arguments>: a mismatch
fn_edit() {
  local n="$1" src="$2" fn="$3" prog="$4"; shift 4
  awk -v F="@__nurl_fn.$fn\\\\(" '$0 ~ "^define .*" F {m=1} '"$prog"' {print} m && /^}/{m=0}' "$src" > "$TMP/$n.ll"
  cmp -s "$src" "$TMP/$n.ll" && { echo "FAIL: $n's edit did not apply"; fail=1; return; }
  if "$NURL_CERT" tv "$TMP/$n.ll" "$@" -v | grep -q "^mismatch: "; then
    echo "ok: $n caught"
  else echo "FAIL: $n not caught"; fail=1; fi
}
# …of which the validator says that it cannot follow it
fn_edit_un() {
  local n="$1" src="$2" fn="$3" prog="$4"; shift 4
  awk -v F="@__nurl_fn.$fn\\\\(" '$0 ~ "^define .*" F {m=1} '"$prog"' {print} m && /^}/{m=0}' "$src" > "$TMP/$n.ll"
  cmp -s "$src" "$TMP/$n.ll" && { echo "FAIL: $n's edit did not apply"; fail=1; return; }
  if "$NURL_CERT" tv "$TMP/$n.ll" "$@" -v | grep -q "^validated 0, unsupported 1, mismatch 0"; then
    echo "ok: $n refused"
  else echo "FAIL: $n not refused"; fail=1; fi
}
# …of which it does not say that it validates
fn_edit_any() {
  local n="$1" src="$2" fn="$3" prog="$4"; shift 4
  awk -v F="@__nurl_fn.$fn\\\\(" '$0 ~ "^define .*" F {m=1} '"$prog"' {print} m && /^}/{m=0}' "$src" > "$TMP/$n.ll"
  cmp -s "$src" "$TMP/$n.ll" && { echo "FAIL: $n's edit did not apply"; fail=1; return; }
  if "$NURL_CERT" tv "$TMP/$n.ll" "$@" -v | grep -q "^validated 0, unsupported"; then
    echo "ok: $n not validated"
  else echo "FAIL: $n validated"; fail=1; fi
}
fn_edit a_parameter_handed_on_and_left_in_its_place "$TMP/pn.ll" hands_on 'm && /@__nurl_zero_if\./{next}' "${PNJ[@]}"
fn_edit a_parameter_handed_on_and_emptied_on_no_run "$TMP/pn.ll" hands_on 'm && /@__nurl_zero_if\./{sub(/\(i1 [^,]*,/, "(i1 false,")}' "${PNJ[@]}"
fn_edit a_parameter_taken_out_and_handed_on_twice "$TMP/pn.ll" hands_on 'm && /call i64 @__nurl_fn.eats\(/{l=$0; sub(/%r[0-9]+ =/, "%zz =", l); print l}' "${PNJ[@]}"
fn_edit a_parameter_taken_out_and_handed_on_nowhere "$TMP/pn.ll" hands_on 'm && /call i64 @__nurl_fn.eats\(/{next}' "${PNJ[@]}"
fn_edit a_parameter_taken_out_and_read_out_of_the_slot_twice "$TMP/pn.ll" hands_on 'm && /= load { i1, %H }, { i1, %H }\* %r/ && !d {d=1; l=$0; sub(/%r[0-9]+ =/, "%q4 =", l); print; print l; next} m && /call i64 @__nurl_fn.eats\(/{l=$0; print; sub(/%r[0-9]+ =/, "%q8 =", l); sub(/%r[0-9]+\)/, "%q4)", l); print l; next}' "${PNJ[@]}"
fn_edit a_parameter_handed_on_and_owned_by_its_slot "$TMP/pn.ll" hands_on 'm && /store i1 0, i1\*/{f=$NF} m && /call i64 @__nurl_fn.eats\(/{print; print "  store i1 true, i1* " f; next}' "${PNJ[@]}"
fn_edit_un a_parameter_owned_by_a_slot_and_left_in_its_place "$TMP/pn.ll" hands_on 'm && /store i1 0, i1\*/{f=$NF} m && /@__nurl_zero_if\./{print "  store i1 true, i1* " f; next} m && /call i64 @__nurl_fn.eats\(/{next}' "${PNJ[@]}"
# (a comparison of its address, or a second name of it, empties nothing)
for ad in 'icmp eq ptr %.a, null' 'getelementptr i8, ptr %.a, i64 0'; do
  fn_edit_un "a_parameter_left_in_its_place_beside_${ad%% *}" "$TMP/pn.ll" hands_on 'm && /store i1 0, i1\*/{f=$NF} m && /@__nurl_zero_if\./{print "  %ad = '"$ad"'"; print "  store i1 true, i1* " f; next} m && /call i64 @__nurl_fn.eats\(/{next}' "${PNJ[@]}"
done
fn_edit a_parameters_place_filled_again_by_a_second_name "$TMP/pn.ll" hands_on 'm && /alloca i1$/{print; print "  %al = getelementptr i8, ptr %.a, i64 0"; next} m && /= load { i1, %H }, { i1, %H }\* %r/ && !d {d=1; print "  %nw = call { i1, %H } @__nurl_fn.make(i64 5)"; print "  store { i1, %H } %nw, ptr %al"}' "${PNJ[@]}"
# a helper of that name that does something else empties nothing
sed 's/^  store %__opt.H zeroinitializer, ptr %p$/  %q = load i1, ptr %p/' "$TMP/pn.ll" > "$TMP/pn_other.ll"
cmp -s "$TMP/pn.ll" "$TMP/pn_other.ll" && { echo "FAIL: pn_other's edit did not apply"; fail=1; }
if "$NURL_CERT" tv "$TMP/pn_other.ll" "${PNJ[@]}" -v | grep -q "^mismatch: "; then
  echo "ok: a_helper_that_empties_nothing caught"
else echo "FAIL: a_helper_that_empties_nothing not caught"; fail=1; fi

# …nor one that stores a zero of another type, which leaves the value there
sed 's/^  store %__opt.H zeroinitializer, ptr %p$/  store {} zeroinitializer, ptr %p/' "$TMP/pn.ll" > "$TMP/pn_empty.ll"
cmp -s "$TMP/pn.ll" "$TMP/pn_empty.ll" && { echo "FAIL: pn_empty's edit did not apply"; fail=1; }
if "$NURL_CERT" tv "$TMP/pn_empty.ll" "${PNJ[@]}" -v | grep -q "^mismatch: "; then
  echo "ok: a_helper_that_stores_a_zero_of_no_size caught"
else echo "FAIL: a_helper_that_stores_a_zero_of_no_size not caught"; fail=1; fi

# …nor where a load of that type, in front of the call, says that it is the place's
awk '/call void @__nurl_zero_if\.[0-9]+\(i1 [^,]*, ptr %\.a\)/ { print "  %small = load {}, ptr %.a" } { print }' "$TMP/pn_empty.ll" > "$TMP/pn_small.ll"
grep -q '%small = load {}' "$TMP/pn_small.ll" || { echo "FAIL: pn_small's edit did not apply"; fail=1; }
if "$NURL_CERT" tv "$TMP/pn_small.ll" "${PNJ[@]}" -v | grep -q "^mismatch: "; then
  echo "ok: a_load_of_no_size_before_a_zero_of_no_size caught"
else echo "FAIL: a_load_of_no_size_before_a_zero_of_no_size not caught"; fail=1; fi

# 17. A call that hands back one of the values made for it: the result is that
# value by a second name, with a journal entry of its own while the other one's
# destructor runs. The entry left out, the value released twice, or never: caught.
"$NURLC" "$D/argument_handed_back_as_the_result.nu" > "$TMP/ab.ll" || exit 1
"$NURLC" --emit-core "$D/argument_handed_back_as_the_result.nu" > "$TMP/ab.core" || exit 1
ABJ=(--sums "$TMP/ab.core" --journal --core "$TMP/ab.core" --nurlc "$NURLC" --fn __nurl_fn.keeps_the_first)
vok __nurl_fn.keeps_the_first "$TMP/ab.ll" "${ABJ[@]}" || { echo "FAIL: an argument handed back as the result does not validate"; fail=1; }
fn_edit a_result_in_no_journal_while_a_destructor_runs "$TMP/ab.ll" keeps_the_first 'm && /= call %H @__nurl_fn.first\(/{r=$1} m && r != "" && index($0, "store %H " r ", ptr %j"){j=substr($NF, 3)} m && j != "" && $0 ~ ("%[jk]" j "([^0-9]|$)"){next}' "${ABJ[@]}"
fn_edit an_argument_released_beside_the_result_it_is "$TMP/ab.ll" keeps_the_first 'm && /call void @__dropifv_H\(/{l=$0; sub(/%H %r[0-9]+/, "%H %r0", l); print l}' "${ABJ[@]}"
fn_edit a_result_that_is_an_argument_never_released "$TMP/ab.ll" keeps_the_first 'm && /= call %H @__nurl_fn.first\(/{r=$1} m && (/call void @__dropif_H\(i1 true/ || (r != "" && index($0, "store %H " r ", %H*"))){next}' "${ABJ[@]}"
# …nor where the argument is a copy on some runs only, and the value it was made
# of on the others: the result is as uncertain as it is
fn_edit_any a_result_that_may_be_a_copy_released_as_one "$TMP/ab.ll" keeps_the_first 'm && /call %H @__nurl_fn.first\(/{print "  %mc = call %H @__nurl_cloneif_H(i1 %.c, %H %r0)"; sub(/%H %r0,/, "%H %mc,")}' "${ABJ[@]}"

# The Lean route of every refusal (AGORA-1056)
for br in "$REF_DIR"/*.broken; do
  [ -e "$br" ] || continue
  echo "FAIL: a tv run printed no summary, so its refusals were not counted: $(cat "$br")"; fail=1
done
refuted=0; prot=0; expected=0
for ex in "$REF_DIR"/*.expect; do
  [ -e "$ex" ] || continue
  rf="${ex%.expect}"; want=$(cat "$ex"); expected=$((expected + want))
  have=0; [ -e "$rf" ] && have=$(grep -c "^theorem no_witness_\|^theorem hands_on_" "$rf")
  [ "$have" = "$want" ] || { echo "FAIL: $want refusals, $have refutations in $(basename "$rf")"; fail=1; }
done
for rf in "$REF_DIR"/*.lean; do
  [ -e "$rf" ] || continue
  refuted=$((refuted + $(grep -c "^theorem no_witness_" "$rf")))
  prot=$((prot + $(grep -c "^theorem hands_on_" "$rf")))
  while IFS= read -r u; do
    echo "FAIL: a refusal with no run for the kernel: ${u#-- unrefuted: }"; fail=1
  done < <(grep "^-- unrefuted: " "$rf")
  if [ -n "$LEAN_BIN" ] && grep -q "^theorem " "$rf"; then
    cp "$rf" "$KERNEL_DIR/refuted.$(basename "$rf")" || fail=1
    echo "the refutations in $(basename "$rf")" > "$KERNEL_DIR/refuted.$(basename "$rf" .lean).what"
  fi
done
# Every kept file through the kernel, a core each. A file is checked when its
# own `.ok` is there: one that was not run at all has none.
lean_checks=0
if [ -n "$LEAN_BIN" ]; then
  export LEAN_BIN
  find "$KERNEL_DIR" -name '*.lean' -print0 | xargs -0 -r -n 1 -P "${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)}" \
    bash -c '"$LEAN_BIN" --threads=1 "$1" > "${1%.lean}.out" 2>&1 && : > "${1%.lean}.ok"' _
  for kf in "$KERNEL_DIR"/*.lean; do
    [ -e "$kf" ] || continue
    if [ -e "${kf%.lean}.ok" ]; then
      case "$(basename "$kf")" in control.*) lean_checks=$((lean_checks + 1)) ;; esac
    else
      echo "FAIL: the kernel does not check $(cat "${kf%.lean}.what")"; sed 's/^/    /' "${kf%.lean}.out" | head -20; fail=1
    fi
  done
fi
[ $((refuted + prot)) = "$expected" ] || { echo "FAIL: $expected refusals, $((refuted + prot)) refutations"; fail=1; }
[ "$expected" -gt 0 ] || { echo "FAIL: no refusal was refuted"; fail=1; }
if [ -n "$LEAN_BIN" ]; then
  echo "Lean route: $expected refusals, each refuted in the kernel: $refuted with a failing run (no invariants accept their graphs), $prot with a run that hands on what the core IR never moves (D0b/D0d)"
else
  echo "Lean route: $expected refusals with a refutation written, NOT kernel-checked (no lean or no built formal/; set NURL_TV_REQUIRE_LEAN=1 to require it)"
fi
if [ -n "$LEAN_BIN" ]; then
  echo "Lean kernel: $lean_checks positive controls' Drops.lean checked"
else
  echo "Lean kernel: not run (no lean or no built formal/); set NURL_TV_REQUIRE_LEAN=1 to require it"
fi
exit $fail
