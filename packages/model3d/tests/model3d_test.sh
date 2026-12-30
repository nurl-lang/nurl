#!/bin/sh
# packages/model3d — the checks of tests/check.nu, once as they are and once with
# the sanitizers; the command-line tool on files it writes itself; and files
# damaged on purpose. Run from the package dir:  ./tests/model3d_test.sh
#
#   MODEL3D_SAMPLES=dir   every model under dir is read, written as GLB and read
#                         back, too (Khronos' glTF-Sample-Assets, assimp's test
#                         models)
#   MODEL3D_ROUNDS=n      rounds of damage for each file (default 300)
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
WORK="$(mktemp -d -t model3d.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p deps
# (what a dependency needs stands beside it, as nurlpkg installs it)
link() { for d in $(sed -n 's/^\([a-z0-9_-]*\) = { path = .*/\1/p' "$1/nurl.toml"); do [ -e "deps/$d" ] || ln -s "../../$d" "deps/$d"; [ -n "${seen##* $d *}" ] && { seen="$seen$d "; link "../$d"; }; done; }
seen=" "
link .
build() { $NURL "$1" "$2" >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; echo "FAIL $1 does not compile"; exit 1; }; }

build tests/check.nu "$WORK/check"
"$WORK/check" || exit 1
build src/main.nu "$WORK/model3d"

# the tool: a cube through every format
cat >"$WORK/cube.obj" <<'EOF'
mtllib cube.mtl
o cube
v 0 0 0
v 1 0 0
v 1 1 0
v 0 1 0
v 0 0 1
v 1 0 1
v 1 1 1
v 0 1 1
usemtl red
f 4 3 2 1
f 5 6 7 8
f 1 2 6 5
f 2 3 7 6
f 3 4 8 7
f 4 1 5 8
EOF
printf 'newmtl red\nKd 1 0 0\n' >"$WORK/cube.mtl"
cd "$WORK" || exit 1
for e in glb gltf obj stl ply 3mf usda usdz; do
    ./model3d convert cube.obj "out.$e" 2>/dev/null || { echo "FAIL convert to $e"; exit 1; }
    ./model3d check "out.$e" >check.out || { cat check.out; echo "FAIL check of $e"; exit 1; }
    ./model3d info "out.$e" >info.out || { echo "FAIL info of $e"; exit 1; }
    grep -q '^  triangles 12$' info.out || { cat info.out; echo "FAIL $e: not twelve triangles"; exit 1; }
done
echo "ok   a cube through every format, with the tool"
./model3d check nothing.obj 2>/dev/null && { echo "FAIL a file that is not there is whole"; exit 1; }
printf 'v 0 0 0\nf 1 2 3\n' >bad.obj
./model3d info bad.obj 2>bad.out && { echo "FAIL a damaged file is read"; exit 1; }
grep -q 'line 2' bad.out || { cat bad.out; echo "FAIL a damaged file without a reason"; exit 1; }
echo "ok   a damaged file has a reason and an exit code"
cd - >/dev/null || exit 1

SAN=""
if NURL_SAN=1 $NURL tests/check.nu "$WORK/san" >/dev/null 2>&1; then
    ASAN_OPTIONS=symbolize=0 "$WORK/san" >"$WORK/san.out" 2>&1 || { tail -30 "$WORK/san.out"; echo "FAIL with the sanitizers"; exit 1; }
    echo "ok   the same with the sanitizers"
    SAN=1
fi
NURL_SAN=$SAN $NURL tests/fuzz.nu "$WORK/fuzz" >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; echo "FAIL tests/fuzz.nu does not compile"; exit 1; }
ASAN_OPTIONS=symbolize=0 "$WORK/fuzz" "${MODEL3D_ROUNDS:-300}" 1 "$WORK/out.glb" "$WORK/out.gltf" "$WORK/cube.obj" "$WORK/out.stl" "$WORK/out.ply" "$WORK/out.3mf" || exit 1

if [ -n "${MODEL3D_SAMPLES:-}" ]; then
    find "$MODEL3D_SAMPLES" -type f \( -iname '*.gltf' -o -iname '*.glb' -o -iname '*.obj' -o -iname '*.stl' -o -iname '*.ply' -o -iname '*.dae' -o -iname '*.3mf' \) >"$WORK/list"
    n=0; refused=0
    while IFS= read -r f; do
        "$WORK/model3d" convert "$f" "$WORK/s.glb" >/dev/null 2>"$WORK/s.err"; rc=$?
        if [ $rc -eq 1 ]; then refused=$((refused + 1)); sed "s|^|     $(basename "$f"): |" "$WORK/s.err"; continue; fi
        [ $rc -eq 0 ] || { echo "FAIL $f: exit code $rc"; exit 1; }
        "$WORK/model3d" info "$WORK/s.glb" >/dev/null || { echo "FAIL $f: what was written cannot be read"; exit 1; }
        n=$((n + 1))
    done <"$WORK/list"
    echo "ok   samples: $n through GLB and back, $refused refused"
fi
