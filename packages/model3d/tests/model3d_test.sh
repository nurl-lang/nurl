#!/bin/sh
# packages/model3d — the checks of tests/check.nu, once as they are and once with
# the sanitizers; the command-line tool on files it writes itself; and files
# damaged on purpose. Run from the package dir:  ./tests/model3d_test.sh
#
#   MODEL3D_SAMPLES=dir   every model under dir is read, written as GLB and read
#                         back, too (Khronos' glTF-Sample-Assets, assimp's test
#                         models)
#   MODEL3D_ROUNDS=n      rounds of damage for each file (default 300)
#   MODEL3D_SAN=0         leaves the sanitizers out, and says so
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

sh tests/bounded.sh || exit 1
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

# pictures go into a folder that is not there yet, and what is beside the model
# is not what a link leads to outside of it
mkdir -p model/in fresh
printf 'P6\n1 1\n255\n\377\000\000' >model/in/paint.ppm
cp model/in/paint.ppm secret.ppm
ln -s ../secret.ppm model/link.ppm
ln -s in/paint.ppm model/inner.ppm
printf 'mtllib m.mtl\nv 0 0 0\nv 1 0 0\nv 0 1 0\nusemtl a\nf 1 2 3\n' >model/m.obj
printf 'newmtl a\nmap_Kd inner.ppm\n' >model/m.mtl
./model3d check model/m.obj >check.out || { cat check.out; echo "FAIL a link inside the model's folder"; exit 1; }
./model3d convert model/m.obj fresh/m.usda 2>/dev/null || { echo "FAIL a picture's folder is not made"; exit 1; }
./model3d check fresh/m.usda >check.out || { cat check.out; echo "FAIL the picture beside a USD text"; exit 1; }
printf 'newmtl a\nmap_Kd link.ppm\n' >model/m.mtl
./model3d check model/m.obj >check.out && { echo "FAIL a link leads out of the model's folder"; exit 1; }
(cd model && ../model3d check m.obj) >check.out && { echo "FAIL …from inside it"; exit 1; }
echo "ok   links stay inside, folders are made"

# a model that cannot be written leaves its companion as it was
cp out.gltf keep.gltf; mkdir kept; cp keep.gltf kept/a.gltf; printf 'old' >kept/a.bin; chmod 444 kept/a.gltf
if [ -w kept/a.gltf ]; then echo "     (whoever runs this may write everywhere: files that may not be written are not tried)"; else
    ./model3d convert cube.obj kept/a.gltf 2>/dev/null && { echo "FAIL a file that may not be written is"; exit 1; }
    [ "$(cat kept/a.bin)" = old ] || { echo "FAIL a model that was not written took its companion along"; exit 1; }
    [ "$(ls -A kept | wc -l)" -eq 2 ] || { ls kept; echo "FAIL something is left behind"; exit 1; }
fi
chmod 640 kept/a.gltf; rm kept/a.bin; ln -s real.bin kept/a.bin
./model3d convert cube.obj kept/a.gltf 2>/dev/null || { echo "FAIL a model over another"; exit 1; }
[ -L kept/a.bin ] && [ -s kept/real.bin ] && [ "$(ls -A kept | wc -l)" -eq 3 ] || { ls -l kept; echo "FAIL a link is written through"; exit 1; }
[ "$(ls -l kept/a.gltf | cut -c1-10)" = "-rw-r-----" ] || { ls -l kept; echo "FAIL a file keeps who may read it"; exit 1; }
./model3d check kept/a.gltf >check.out || { cat check.out; echo "FAIL the model written over another"; exit 1; }
long=$(printf '%0247d' 0).glb
./model3d convert cube.obj "kept/$long" 2>/dev/null && ./model3d check "kept/$long" >/dev/null || { echo "FAIL a name as long as names may be"; exit 1; }
rm "kept/$long"; ln -s "$WORK/elsewhere" kept/new.glb.part; (umask 027; ./model3d convert cube.obj kept/new.glb 2>/dev/null)
[ "$(ls -l kept/new.glb | cut -c1-10)" = "-rw-r-----" ] || { ls -l kept; echo "FAIL a new file is as the umask says"; exit 1; }
[ ! -e "$WORK/elsewhere" ] && [ ! -L kept/new.glb ] || { echo "FAIL a link that lay in wait is followed"; exit 1; }
[ "$(ls -A kept | wc -l)" -eq 5 ] || { ls -A kept; echo "FAIL something is left behind"; exit 1; }
# (the way of Windows, where a file is made beside its place: nothing is left there either)
(umask 027; OS=Windows_NT ./model3d convert cube.obj kept/beside.glb 2>/dev/null) && ./model3d check kept/beside.glb >/dev/null || { echo "FAIL a file made beside its place"; exit 1; }
[ "$(ls -A kept | wc -l)" -eq 6 ] || { ls -A kept; echo "FAIL something is left behind beside it"; exit 1; }
if command -v setfacl >/dev/null && setfacl -m u:65534:r kept/a.gltf 2>/dev/null; then
    ./model3d convert cube.obj kept/a.gltf 2>/dev/null || { echo "FAIL a model over one with an access list"; exit 1; }
    getfacl -cn kept/a.gltf 2>/dev/null | grep -q '^user:65534:r' || { getfacl kept/a.gltf; echo "FAIL a file keeps its access list"; exit 1; }
fi
echo "ok   a model is written whole or not at all"

splat() { printf 'ply\nformat ascii 1.0\nelement vertex 1\nproperty float x\nproperty float y\nproperty float z\nproperty float f_dc_0\nproperty float f_dc_1\nproperty float f_dc_2\nproperty float opacity\nproperty float scale_0\nproperty float scale_1\nproperty float scale_2\nproperty float rot_0\nproperty float rot_1\nproperty float rot_2\nproperty float rot_3\nend_header\n%s 2 3 0 0 0 0 %s 0 0 1 0 0 0\n' "$1" "$2"; }
splat 1 0 >s.ply
./model3d info s.ply | grep -q '^  from 1 -2 -3$' || { ./model3d info s.ply; echo "FAIL splats have no bounds"; exit 1; }
./model3d check s.ply >/dev/null || { echo "FAIL a sound splat is not whole"; exit 1; }
splat nan 0 >s.ply
./model3d check s.ply >/dev/null && { echo "FAIL a splat that is nowhere is whole"; exit 1; }
splat 1 1000 >s.ply
./model3d check s.ply >/dev/null && { echo "FAIL a splat without end is whole"; exit 1; }
echo "ok   splats have bounds and are looked at"
# small files that ask for much: one long name, or one long list, used three thousand
# times. What a file says once may not cost as often as it is pointed at: each is read
# or refused within two gigabytes
mkdir hungry
awk -v dir=hungry 'BEGIN {
    name = "n"; while (length(name) < 1000000) name = name name; name = substr(name, 1, 1000000); times = 3000
    head = "#usda 1.0\n( metersPerUnit = 1 )\n"; one = "((1,0,0,0),(0,1,0,0),(0,0,1,0),(0,0,0,1))"
    tri = "uniform token subdivisionScheme = \"none\"\nint[] faceVertexCounts = [3]\nint[] faceVertexIndices = [0, 1, 2]\npoint3f[] points = [(0, 0, 0), (1, 0, 0), (0, 1, 0)]\n"
    f = dir "/prim.usda"; printf "%sdef \"p\" { def Mesh \"%s\" { %s } }\n", head, name, tri > f; for (i = 0; i < times; i++) printf "def \"x%d\" ( references = </p> ) {}\n", i > f; close(f)
    f = dir "/shape.usda"; printf "%sdef BlendShape \"b\" { uniform vector3f[] offsets = [(0, 0, 1)]\nuniform int[] pointIndices = [0] }\ndef \"p\" { def Mesh \"m\" { %suniform token[] skel:blendShapes = [\"%s\"]\nrel skel:blendShapeTargets = </b> } }\n", head, tri, name > f; for (i = 0; i < times; i++) printf "def \"x%d\" ( references = </p> ) { over \"m\" { double said = %d } }\n", i, i > f; close(f)
    f = dir "/joints.usda"; printf "%sdef SkelRoot \"r\" { def Skeleton \"s\" { uniform token[] joints = [", head > f; for (i = 0; i < 2000; i++) printf "%s\"j%d\"", (i ? ", " : ""), i > f; printf "]\nuniform matrix4d[] restTransforms = [" > f; for (i = 0; i < 2000; i++) printf "%s%s", (i ? ", " : ""), one > f; print "] } }" > f; for (i = 0; i < times; i++) printf "def \"x%d\" ( references = </r> ) {}\n", i > f; close(f)
    f = dir "/targets.gltf"; printf "{\"asset\":{\"version\":\"2.0\"},\"buffers\":[{\"byteLength\":36,\"uri\":\"data:application/octet-stream;base64,AAAAAAAAAAAAAAAAAACAPwAAAAAAAAAAAAAAAAAAgD8AAAAA\"}],\"bufferViews\":[{\"buffer\":0,\"byteLength\":36}],\"accessors\":[{\"bufferView\":0,\"componentType\":5126,\"count\":3,\"type\":\"VEC3\"}],\"nodes\":[{\"mesh\":0}],\"scenes\":[{\"nodes\":[0]}],\"meshes\":[{\"extras\":{\"targetNames\":[\"%s\"]},\"primitives\":[", name > f; for (i = 0; i < times; i++) printf "%s{\"attributes\":{\"POSITION\":0},\"targets\":[{}]}", (i ? "," : "") > f; print "]}]}" > f; close(f)
    f = dir "/nodes.dae"; printf "<COLLADA version=\"1.4.1\"><library_nodes><node id=\"l\" name=\"%s\"/></library_nodes><library_visual_scenes><visual_scene id=\"s\">", name > f; for (i = 0; i < times; i++) printf "<node><instance_node url=\"#l\"/></node>" > f; print "</visual_scene></library_visual_scenes><scene><instance_visual_scene url=\"#s\"/></scene></COLLADA>" > f; close(f)
    f = dir "/skins.dae"; printf "<COLLADA version=\"1.4.1\"><library_geometries><geometry id=\"g\"><mesh><source id=\"p\"><float_array count=\"9\">0 0 0 1 0 0 0 1 0</float_array><technique_common><accessor count=\"3\" stride=\"3\"/></technique_common></source><vertices id=\"v\"><input semantic=\"POSITION\" source=\"#p\"/></vertices><triangles material=\"s\" count=\"1\"><input semantic=\"VERTEX\" source=\"#v\" offset=\"0\"/><p>0 1 2</p></triangles></mesh></geometry></library_geometries><library_controllers><controller id=\"k\"><skin source=\"#g\"><source id=\"kj\"><Name_array count=\"1\">%s</Name_array></source><source id=\"kw\"><float_array count=\"1\">1</float_array></source><joints><input semantic=\"JOINT\" source=\"#kj\"/></joints><vertex_weights count=\"3\"><input semantic=\"JOINT\" source=\"#kj\" offset=\"0\"/><input semantic=\"WEIGHT\" source=\"#kw\" offset=\"1\"/><vcount>1 1 1</vcount><v>0 0 0 0 0 0</v></vertex_weights></skin></controller></library_controllers><library_visual_scenes><visual_scene id=\"s\"><node id=\"j\" sid=\"%s\"/>", name, name > f; for (i = 0; i < times; i++) printf "<node><instance_controller url=\"#k\"><bind_material><technique_common><instance_material symbol=\"s%d\" target=\"#m\"/></technique_common></bind_material></instance_controller></node>", i > f; print "</visual_scene></library_visual_scenes><scene><instance_visual_scene url=\"#s\"/></scene></COLLADA>" > f; close(f)
    f = dir "/path.usda"; printf "%sdef SkelRoot \"r\" { def Skeleton \"s\" { uniform token[] joints = [\"a", head > f; for (i = 0; i < 60000; i++) printf "/a" > f; printf "\"]\nuniform matrix4d[] restTransforms = [%s] } }\n", one > f; close(f)
    f = dir "/groups.obj"; printf "v 0 0 0\nv 1 0 0\nv 0 1 0\no %s\n", name > f; for (i = 0; i < times; i++) printf "g g%d\nf 1 2 3\n", i > f; close(f)
    f = dir "/shared.dae"; printf "<COLLADA version=\"1.4.1\"><library_geometries><geometry id=\"g\"><mesh><source id=\"p\"><float_array count=\"9\">0 0 0 1 0 0 0 1 0</float_array><technique_common><accessor count=\"3\" stride=\"3\"/></technique_common></source><vertices id=\"v\"><input semantic=\"POSITION\" source=\"#p\"/></vertices><triangles count=\"1\"><input semantic=\"VERTEX\" source=\"#v\" offset=\"0\"/><p>0 1 2</p></triangles></mesh></geometry></library_geometries><library_controllers><controller id=\"k\"><skin source=\"#g\"><source id=\"kj\"><Name_array count=\"1\">%s</Name_array></source><source id=\"kw\"><float_array count=\"1\">1</float_array></source></skin></controller>", name > f; for (i = 0; i < times; i++) printf "<controller id=\"k%d\"><skin source=\"#g\"><joints><input semantic=\"JOINT\" source=\"#kj\"/></joints><vertex_weights count=\"3\"><input semantic=\"JOINT\" source=\"#kj\" offset=\"0\"/><input semantic=\"WEIGHT\" source=\"#kw\" offset=\"1\"/><vcount>1 1 1</vcount><v>0 0 0 0 0 0</v></vertex_weights></skin></controller>", i > f; printf "</library_controllers><library_visual_scenes><visual_scene id=\"s\"><node id=\"j\" sid=\"%s\"/>", name > f; for (i = 0; i < times; i++) printf "<node><instance_controller url=\"#k%d\"/></node>", i > f; print "</visual_scene></library_visual_scenes><scene><instance_visual_scene url=\"#s\"/></scene></COLLADA>" > f; close(f)
    f = dir "/sids.dae"; sid = name name name name name name name name name name; printf "<COLLADA version=\"1.4.1\"><library_geometries><geometry id=\"g\"><mesh><source id=\"p\"><float_array count=\"9\">0 0 0 1 0 0 0 1 0</float_array><technique_common><accessor count=\"3\" stride=\"3\"/></technique_common></source><vertices id=\"v\"><input semantic=\"POSITION\" source=\"#p\"/></vertices><triangles count=\"1\"><input semantic=\"VERTEX\" source=\"#v\" offset=\"0\"/><p>0 1 2</p></triangles></mesh></geometry></library_geometries><library_controllers><controller id=\"k\"><skin source=\"#g\"><source id=\"kj\"><Name_array count=\"1\">%s</Name_array></source><source id=\"kw\"><float_array count=\"1\">1</float_array></source><joints><input semantic=\"JOINT\" source=\"#kj\"/></joints><vertex_weights count=\"3\"><input semantic=\"JOINT\" source=\"#kj\" offset=\"0\"/><input semantic=\"WEIGHT\" source=\"#kw\" offset=\"1\"/><vcount>1 1 1</vcount><v>0 0 0 0 0 0</v></vertex_weights></skin></controller></library_controllers><library_visual_scenes><visual_scene id=\"s\">", sid > f; for (i = 0; i < 190; i++) printf "<node id=\"r%d\">", i > f; printf "<node sid=\"%s\"/>", sid > f; for (i = 0; i < 190; i++) printf "</node>" > f; printf "<node><instance_controller url=\"#k\">" > f; for (i = 0; i < 190; i++) printf "<skeleton>#r%d</skeleton>", i > f; print "</instance_controller></node></visual_scene></library_visual_scenes><scene><instance_visual_scene url=\"#s\"/></scene></COLLADA>" > f; close(f)
    f = dir "/worn.usda"; many = 6000; printf "%sdef Mesh \"m\" ( prepend apiSchemas = [\"SkelBindingAPI\"] ) { %sint[] primvars:skel:jointIndices = [0, 0, 0] ( interpolation = \"vertex\"\nelementSize = 1 )\nfloat[] primvars:skel:jointWeights = [1, 1, 1] ( interpolation = \"vertex\"\nelementSize = 1 ) }\ndef SkelRoot \"r\" { def Skeleton \"s\" { uniform token[] joints = [", head, tri > f; for (i = 0; i < many; i++) printf "%s\"j%d\"", (i ? ", " : ""), i > f; printf "]\nuniform matrix4d[] restTransforms = [" > f; for (i = 0; i < many; i++) printf "%s%s", (i ? ", " : ""), one > f; printf "]\nuniform matrix4d[] bindTransforms = [" > f; for (i = 0; i < many; i++) printf "%s%s", (i ? ", " : ""), one > f; print "] }" > f; for (i = 0; i < many; i++) printf "def \"x%d\" ( references = </m> ) { rel skel:skeleton = </r/s> }\n", i > f; print "}" > f; close(f)
    short = substr(name, 1, 1000); many = 1000
    f = dir "/names.gltf"; printf "{\"asset\":{\"version\":\"2.0\"},\"buffers\":[{\"byteLength\":36,\"uri\":\"data:application/octet-stream;base64,AAAAAAAAAAAAAAAAAACAPwAAAAAAAAAAAAAAAAAAgD8AAAAA\"}],\"bufferViews\":[{\"buffer\":0,\"byteLength\":36}],\"accessors\":[{\"bufferView\":0,\"componentType\":5126,\"count\":1,\"type\":\"VEC3\"}],\"nodes\":[{\"mesh\":0}],\"scenes\":[{\"nodes\":[0]}],\"meshes\":[{\"extras\":{\"targetNames\":[" > f; for (i = 0; i < many; i++) printf "%s\"%s\"", (i ? "," : ""), short > f; empty = "{}"; for (i = 1; i < many; i++) empty = empty ",{}"; printf "]},\"primitives\":[" > f; for (i = 0; i < many * 2; i++) printf "%s{\"mode\":0,\"attributes\":{\"POSITION\":0},\"targets\":[%s]}", (i ? "," : ""), empty > f; print "]}]}" > f; close(f)
    f = dir "/names.usda"; printf "%sdef SkelRoot \"r\" { def SkelAnimation \"a\" { uniform token[] blendShapes = [\"x\"]\nfloat[] blendShapeWeights = [1] }\ndef Skeleton \"sk\" { uniform token[] joints = []\nrel skel:animationSource = </r/a> }\ndef Mesh \"m\" { rel skel:skeleton = </r/sk>\nuniform token subdivisionScheme = \"none\"\nint[] faceVertexCounts = [", head > f; for (i = 0; i < many; i++) printf "%s3", (i ? ", " : "") > f; printf "]\nint[] faceVertexIndices = [" > f; for (i = 0; i < many; i++) printf "%s0, 1, 2", (i ? ", " : "") > f; printf "]\npoint3f[] points = [(0, 0, 0), (1, 0, 0), (0, 1, 0)]\nuniform token[] skel:blendShapes = [" > f; for (i = 0; i < many * 2; i++) printf "%s\"%s%d\"", (i ? ", " : ""), short, i > f; printf "]\nrel skel:blendShapeTargets = [" > f; for (i = 0; i < many * 2; i++) printf "%s</b%d>", (i ? ", " : ""), i > f; printf "]\n" > f; for (i = 0; i < many; i++) printf "def GeomSubset \"s%d\" { uniform token elementType = \"face\"\nuniform token familyName = \"materialBind\"\nint[] indices = [%d]\nrel material:binding = </M%d> }\n", i, i, i > f; print "} }" > f; for (i = 0; i < many * 2; i++) printf "def BlendShape \"b%d\" { uniform vector3f[] offsets = [(0, 0, 1)]\nuniform int[] pointIndices = [0] }\n", i > f; for (i = 0; i < many; i++) printf "def Material \"M%d\" { token outputs:surface.connect = </M%d/s.outputs:surface>\ndef Shader \"s\" { uniform token info:id = \"UsdPreviewSurface\"\ncolor3f inputs:diffuseColor = (0, 0, %d) } }\n", i, i, i > f; close(f)
    f = dir "/skins.fbx"; printf "; FBX 7.4.0 project file\nFBXHeaderExtension:  {\n FBXVersion: 7400\n}\nObjects:  {\n Geometry: 1, \"Geometry::g\", \"Mesh\" {\n  Vertices: *9 {\n   a: 0,0,0,1,0,0,0,1,0\n  }\n  PolygonVertexIndex: *3 {\n   a: 0,1,-3\n  }\n }\n Model: 2, \"Model::bone\", \"LimbNode\" {\n }\n Deformer: 3, \"Deformer::s\", \"Skin\" {\n }\n" > f; many = 8000; for (i = 0; i < many; i++) printf " Deformer: %d, \"SubDeformer::c\", \"Cluster\" {\n }\n Model: %d, \"Model::m\", \"Mesh\" {\n }\n", 100000 + i, 200000 + i > f; printf "}\nConnections:  {\n C: \"OO\",3,1\n C: \"OO\",2,0\n" > f; for (i = 0; i < many; i++) printf " C: \"OO\",%d,3\n C: \"OO\",2,%d\n C: \"OO\",1,%d\n C: \"OO\",%d,0\n", 100000 + i, 100000 + i, 200000 + i, 200000 + i > f; print "}" > f; close(f)
    f = dir "/mats.fbx"; many = 3000; printf "; FBX 7.4.0 project file\nFBXHeaderExtension:  {\n FBXVersion: 7400\n}\nObjects:  {\n Geometry: 1, \"Geometry::g\", \"Mesh\" {\n  Vertices: *9 {\n   a: 0,0,0,1,0,0,0,1,0\n  }\n  PolygonVertexIndex: *%d {\n   a: 0,1,-3", many > f; for (i = 1; i < many / 3; i++) printf ",0,1,-3" > f; printf "\n  }\n }\n" > f; for (i = 0; i < many; i++) printf " Material: %d, \"Material::a\", \"\" {\n }\n Model: %d, \"Model::m\", \"Mesh\" {\n }\n", 100000 + i, 200000 + i > f; printf "}\nConnections:  {\n" > f; for (i = 0; i < many; i++) printf " C: \"OO\",1,%d\n C: \"OO\",%d,%d\n C: \"OO\",%d,0\n", 200000 + i, 100000 + i, 200000 + i, 200000 + i > f; print "}" > f; close(f)
    f = dir "/names.dae"; printf "<COLLADA version=\"1.4.1\"><library_nodes><node id=\"l\" name=\"%s\"/><node id=\"m\">", substr(name, 1, 1000) > f; for (i = 0; i < 400; i++) printf "<instance_node url=\"#l\"/>" > f; printf "</node></library_nodes><library_visual_scenes><visual_scene id=\"s\">" > f; for (i = 0; i < 400; i++) printf "<node><instance_node url=\"#m\"/></node>" > f; print "</visual_scene></library_visual_scenes><scene><instance_visual_scene url=\"#s\"/></scene></COLLADA>" > f; close(f)
    f = dir "/groups_names.obj"; printf "v 0 0 0\nv 1 0 0\nv 0 1 0\no %s\n", substr(name, 1, 1000) > f; for (i = 0; i < 200000; i++) printf "g %d\nf 1 2 3\n", i > f; close(f)
}'
if (ulimit -v 2000000) 2>/dev/null; then
    for f in hungry/*; do
        (ulimit -v 2000000; ./model3d info "$f") >hungry.out 2>&1; rc=$?
        [ $rc -eq 0 ] || { [ $rc -eq 1 ] && grep -q 'unfold' hungry.out; } || { cut -c1-200 hungry.out | tail -3; echo "FAIL $f (exit code $rc): a small file takes two gigabytes"; exit 1; }
    done
    # (these two took less than that and still far too much)
    for f in groups_names.obj mats.fbx names.dae; do
        ./model3d info hungry/$f >hungry.out 2>&1; rc=$?
        [ $rc -eq 1 ] && grep -q 'unfold' hungry.out || { cut -c1-200 hungry.out | tail -3; echo "FAIL $f is read (exit code $rc)"; exit 1; }
    done
    echo "ok   small files that ask for much"
else echo "     (no limit on memory here: small files that ask for much are not tried)"; fi
# work that grows with the file, not with its square: 1.5 million ends of nothing take a tenth
# of a second (17 with a table for the rest of the file at each)
awk 'BEGIN { print "solid a"; for (i = 0; i < 1500000; i++) print "endsolid"; print "facet\nvertex 0 0 0\nvertex 1 0 0\nvertex 0 1 0" }' >ends.stl
(ulimit -t 5 2>/dev/null; ./model3d info ends.stl) >ends.out 2>&1 || { tail -3 ends.out; echo "FAIL a text STL of many ends"; exit 1; }
echo "ok   a text STL of many ends"

# a Collada file for the damage: a polygon with a hole, two sets of
# coordinates, a skin with a corner on no joint, steps between straight ways, a
# node that stands for another
cat >holed.dae <<'EOF'
<COLLADA version="1.4.1"><asset><up_axis>Z_UP</up_axis></asset>
<library_images><image id="i"><init_from>model/in/pa<!-- -->int.ppm</init_from></image></library_images>
<library_effects><effect id="e"><profile_COMMON><technique sid="c"><phong><diffuse><texture texture="i" texcoord="U"/></diffuse><transparent opaque="A_ONE"><color>1 1 1 0.5</color></transparent></phong></technique></profile_COMMON></effect></library_effects>
<library_materials><material id="m&#49;"><instance_effect url="#e"/></material></library_materials>
<library_geometries><geometry id="g"><mesh>
<source id="p"><float_array count="24">0 0 0 9 0 0 9 9 0 0 9 0 2 2 0 4 2 0 4 4 0 2 4 0</float_array><technique_common><accessor count="8" stride="3"><param name="X" type="float"/><param name="Y" type="float"/><param name="Z" type="float"/></accessor></technique_common></source>
<source id="u"><float_array count="4">0 0 1 1</float_array><technique_common><accessor count="2" stride="2"/></technique_common></source>
<vertices id="v"><input semantic="POSITION" source="#p"/></vertices>
<polygons material="s" count="1"><input semantic="VERTEX" source="#v" offset="0"/><input semantic="TEXCOORD" source="#u" offset="1" set="1"/><input semantic="TEXCOORD" source="#u" offset="1" set="0"/><ph><p>0 0 1 1 2 0 3 1</p><h>4 0 5 1 6 0 7 1</h></ph></polygons></mesh></geometry></library_geometries>
<library_controllers><controller id="k"><skin source="#g"><source id="j"><Name_array count="1">b</Name_array></source><source id="w"><float_array count="3">9 1 0.5</float_array><technique_common><accessor offset="1" count="2" stride="1"/></technique_common></source><joints><input semantic="JOINT" source="#j"/></joints><vertex_weights count="8"><input semantic="JOINT" source="#j" offset="0"/><input semantic="WEIGHT" source="#w" offset="1"/><vcount>2 1 1 1 1 1 1 1</vcount><v>0 1 -1 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0</v></vertex_weights></skin></controller></library_controllers>
<library_animations><animation><source id="t"><float_array count="4">0 1 2 4</float_array></source><source id="o"><float_array count="4">0 90 10 200</float_array></source><source id="n"><Name_array count="4">STEP LINEAR STEP LINEAR</Name_array></source><sampler id="a"><input semantic="INPUT" source="#t"/><input semantic="OUTPUT" source="#o"/><input semantic="INTERPOLATION" source="#n"/></sampler><channel source="#a" target="b/r.ANGLE"/><channel source="#a" target="b/t.X"/></animation></library_animations>
<library_visual_scenes><visual_scene id="z"><node id="b" sid="b"><translate sid="t">0 1 0</translate><rotate sid="r">0 0 1 0</rotate><instance_geometry url="#g"><bind_material><technique_common><instance_material symbol="s" target="#m1"><bind_vertex_input semantic="U" input_semantic="TEXCOORD" input_set="1"/></instance_material></technique_common></bind_material></instance_geometry></node><node id="c"><instance_node url="#b"/><instance_controller url="#k"/><instance_controller url="#k"/></node></visual_scene></library_visual_scenes>
<scene><instance_visual_scene url="#z"/></scene></COLLADA>
EOF
./model3d check holed.dae >check.out || { cat check.out; echo "FAIL a Collada file with a hole"; exit 1; }
cd - >/dev/null || exit 1

SAN=""
if [ "${MODEL3D_SAN:-1}" = 0 ]; then echo "     (without the sanitizers, as MODEL3D_SAN=0 says)"; else
    NURL_SAN=1 $NURL tests/check.nu "$WORK/san" >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; echo "FAIL tests/check.nu does not compile with the sanitizers (MODEL3D_SAN=0 leaves them out)"; exit 1; }
    ASAN_OPTIONS=symbolize=0 "$WORK/san" >"$WORK/san.out" 2>&1 || { tail -30 "$WORK/san.out"; echo "FAIL with the sanitizers"; exit 1; }
    echo "ok   the same with the sanitizers"
    SAN=1
fi
NURL_SAN=$SAN $NURL tests/fuzz.nu "$WORK/fuzz" >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; echo "FAIL tests/fuzz.nu does not compile"; exit 1; }
# every round names itself before it begins: a round that is still the last after $1
# seconds never ends, and is stopped
. tests/watched.sh
FUZZ_STALL=2 watched 3 5 1 "$WORK/cube.obj" >"$WORK/stall.out" 2>&1 && { echo "FAIL a round without end is not noticed"; exit 1; }
grep -q 'never ends: .*cube.obj round 2$' "$WORK/stall.out" || { cat "$WORK/stall.out"; echo "FAIL a round without end is not named"; exit 1; }
watched 60 "${MODEL3D_ROUNDS:-300}" 1 "$WORK/out.glb" "$WORK/out.gltf" "$WORK/cube.obj" "$WORK/out.stl" "$WORK/out.ply" "$WORK/out.3mf" "$WORK/holed.dae" "$WORK/model/m.obj" || { tail -20 "$WORK/fuzz.err"; exit 1; }

if [ -n "${MODEL3D_SAMPLES:-}" ]; then
    find "$MODEL3D_SAMPLES" -type f \( -iname '*.gltf' -o -iname '*.glb' -o -iname '*.obj' -o -iname '*.stl' -o -iname '*.ply' -o -iname '*.dae' -o -iname '*.3mf' \) >"$WORK/list" || { echo "FAIL not every model under $MODEL3D_SAMPLES can be found"; exit 1; }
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
