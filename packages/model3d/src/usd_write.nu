// model3d/usd_write.nu — a scene as USD: a text layer, or a usdz archive with its
// textures inside.
//
//   ( usda_write scene dir )   → !String String
//   ( usdz_bytes scene )       → !( Vec u ) String
//   ( usda_pictures scene dir ) → ( Vec SideFile )  what the text names, for beside it
//
// Lengths are metres and +Y is up, as in the scene. A mesh that several nodes
// show stands once under a class and is referenced. A mesh with a skin becomes a
// SkelRoot whose joints move in world space; one with morph targets has them as
// blend shapes. Of the scene's animations the first is written: a stage has one
// time. Splats, volumes and a sky's picture have no place in it, nor have the
// colours of a mesh whose material has a picture for its colour.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/deflate.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/image/src/image.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `flat.nu`
$ `textscan.nu`
$ `fbx_keys.nu`
$ `budget.nu`

// Time codes a second.
: f USD_RATE 24.0

// What hangs under each node and under none (the last place): nodes and scatters,
// each list a chain that -1 ends.
: UsTree { ( Vec i ) node ( Vec i ) next_node ( Vec i ) crowd ( Vec i ) next_crowd }

// `mats`: each material's path, `tinted`: that of the same with the mesh's
// colours in it, "" where there is none; `renamed`: the number that the skin
// being written gives each joint; `moved`: the first animation's motions, 4 for a
// node, -1 for none; `hidden`: the nodes nobody sees, where there are skins.
: UsOut {
    String o
    i deep
    TxTens tens
    ( HashMap String i ) taken
    ( Vec String ) mats
    ( Vec String ) tinted
    ( Vec i ) uses
    ( Vec i ) renamed
    UsTree tree
    ( Vec i ) moved
    ( Vec b ) hidden
    String dir  // of the pictures
}

// ── text ──

@ __line inout UsOut w s text → v {
    : ~ i k 0
    ~ < k . w deep { ( string_push_str . w o `    ` ) = k + k 1 }
    ( string_push_str . w o text )
}

@ __end inout UsOut w → v { ( string_push_char . w o 10 ) }

@ __ln inout UsOut w s text → v { ( __line w text ) ( __end w ) }

@ __open inout UsOut w → v { ( __ln w `{` ) = . w deep + . w deep 1 }

@ __close inout UsOut w → v { = . w deep - . w deep 1 ( __ln w `}` ) }

@ __put inout UsOut w s text → v { ( string_push_str . w o text ) }

@ __num inout UsOut w f x → v { ( _tx_push_f32 . w o # f32 ? == 0.0 * 0.0 x x 0.0 . w tens ) }

// A number of a transform or a time, in full.
@ __real inout UsOut w f x → v { ? & == x ( float_floor x ) < ( float_abs x ) 1.0e15 { ( string_push_int . w o # i x ) } { ( string_push_float . w o ? == 0.0 * 0.0 x x 0.0 ) } }

@ __tuple inout UsOut w V3 v → v {
    ( __put w `(` ) ( __real w . v x ) ( __put w `, ` ) ( __real w . v y ) ( __put w `, ` ) ( __real w . v z ) ( __put w `)` )
}

// USD writes the real part first.
@ __quat inout UsOut w Quat q → v {
    ( __put w `(` ) ( __real w . q w ) ( __put w `, ` ) ( __real w . q x ) ( __put w `, ` ) ( __real w . q y ) ( __put w `, ` ) ( __real w . q z ) ( __put w `)` )
}

@ __matrix inout UsOut w Aff m → v {
    ( __put w `( ` )
    ( __row w . m x 0.0 ) ( __put w `, ` ) ( __row w . m y 0.0 ) ( __put w `, ` ) ( __row w . m z 0.0 ) ( __put w `, ` ) ( __row w . m t 1.0 )
    ( __put w ` )` )
}

@ __row inout UsOut w V3 v f last → v {
    ( __put w `(` ) ( __real w . v x ) ( __put w `, ` ) ( __real w . v y ) ( __put w `, ` ) ( __real w . v z ) ( __put w `, ` ) ( __real w last ) ( __put w `)` )
}

// `name = [(a, b, c), …]`, `width` numbers a value; `turned`: 1 - each second.
@ __array inout UsOut w s name ( Vec f32 ) v i width b turned s meta → v {
    ( __line w name )
    ( __put w ` = [` )
    : i n / ( vec_len [f32] v ) width
    : ( Slice f32 ) x ( slice_from_vec [f32] v )
    : ~ i k 0
    ~ < k n {
        ? > k 0 { ( __put w `, ` ) } {}
        ? > width 1 { ( string_push_char . w o 40 ) } {}
        : ~ i j 0
        ~ < j width {
            ? > j 0 { ( __put w `, ` ) } {}
            : f y # f ( slice_at [f32] x + * k width j )
            ( __num w ? & turned == j 1 - 1.0 y y )
            = j + j 1
        }
        ? > width 1 { ( string_push_char . w o 41 ) } {}
        = k + k 1
    }
    ( __put w `]` )
    ( __meta w meta )
}

// ` ( meta )`, then the end of the line.
@ __meta inout UsOut w s meta → v {
    ? != 0 ( nurl_str_len meta ) {
        ( __put w ` (` ) ( __end w )
        = . w deep + . w deep 1
        ( __ln w meta )
        = . w deep - . w deep 1
        ( __line w `)` )
    } {}
    ( __end w )
}

@ __quoted inout UsOut w String raw → v {
    : String text ( _tx_clean ( string_bytes raw ) )
    ( string_push_char . w o 34 )
    : ( Slice u ) b ( string_bytes text )
    : ~ i k 0
    ~ < k ( slice_len [u] b ) {
        : i c ( slice_byte b k )
        ? | == c 34 == c 92 { ( string_push_char . w o 92 ) } {}
        ( string_push_char . w o ? < c 32 32 c )
        = k + k 1
    }
    ( string_push_char . w o 34 )
}

// ── names ──

// A name USD allows: letters, digits and _, no digit first.
@ __clean String name s or → String {
    : ( Slice u ) b ( string_bytes name )
    : ~ String o ( string_new )
    : ~ i k 0
    ~ < k ( slice_len [u] b ) {
        : i c ( slice_byte b k )
        : b digit & >= c 48 <= c 57
        ? & == k 0 digit { ( string_push_char o 95 ) } {}
        ( string_push_char o ? | | digit == c 95 & >= | c 32 97 <= | c 32 122 c 95 )
        = k + k 1
    }
    ^ ? > ( string_len o ) 0 o ( string_from or )
}

// The name under the path `above`, with a number where it is taken.
@ __unique inout UsOut w String above String name s or → String {
    : String base ( __clean name or )
    : ~ String p ( string_clone above )
    ( string_push_char p 47 ) ( string_append p base )
    : ~ i n ( _out_get . w taken p )
    ( _out_put . w taken p + 1 ? < n 0 0 n )
    ? < n 0 { ^ base } {}
    ~ T {
        : ~ String t ( string_clone base )
        ( string_push_char t 95 ) ( string_push_int t n )
        : ~ String q ( string_clone above )
        ( string_push_char q 47 ) ( string_append q t )
        ? < ( _out_get . w taken q ) 0 { ( _out_put . w taken q 1 ) ( _out_put . w taken p + n 1 ) ^ t } {}
        = n + n 1
    }
    ^ base
}

@ _out_get ( HashMap String i ) m String key → i {
    ^ ?? ( map_get [String i] m key \ String x → i { ^ ( hash_untrusted_bytes ( string_bytes x ) ) } \ String x String y → b { ^ ( string_eq x y ) } ) { T v → v F → -1 }
}

@ _out_put ( HashMap String i ) m String key i v → v {
    : ?i _o ( map_set [String i] m ( string_clone key ) v \ String x → i { ^ ( hash_untrusted_bytes ( string_bytes x ) ) } \ String x String y → b { ^ ( string_eq x y ) } )
}

@ __under String above String name → String {
    : ~ String p ( string_clone above )
    ( string_push_char p 47 )
    ( string_append p name )
    ^ p
}

// `def Type "name" ( … )`: the head of a prim. `shown`: the name as the scene
// has it, told where it had to be changed.
@ __def inout UsOut w s kind String name String shown s meta → v {
    ( __line w kind )
    ( __put w ` ` )
    ( __quoted w name )
    : b other & > ( string_len shown ) 0 ! ( string_eq name shown )
    ? | other != 0 ( nurl_str_len meta ) {
        ( __put w ` (` ) ( __end w )
        = . w deep + . w deep 1
        ? other { ( __line w `displayName = ` ) ( __quoted w shown ) ( __end w ) } {}
        ? != 0 ( nurl_str_len meta ) { ( __ln w meta ) } {}
        = . w deep - . w deep 1
        ( __line w `)` )
    } {}
    ( __end w )
    ( __open w )
}

// ── the scene ──

// Its pictures are in the folder `dir` beside it (`textures/`, with the slash).
@ usda_write Scene sc s dir → !String String {
    : ( Vec i ) deep ( vec_new [i] )
    : UsTree tree ( __tree_of sc deep )
    ~ d deep { ? > d USD_DEEP { ^ @ !String String { F ( string_from `USD: the scene's nodes stand more than 300 under each other` ) } } {} }
    : ~ UsOut w @ UsOut {
        ( string_from `#usda 1.0\n(\n` ) 1 ( _tx_tens ) ( map_new [String i] ) ( vec_new [String] ) ( vec_new [String] )
        ( vec_zeroed [i] ( vec_len [Mesh] . sc meshes ) ) ( vec_new [i] ) tree ( __motions_of sc )
        ? > ( vec_len [Skin] . sc skins ) 0 ( vec_clone [b] . ( pose_at sc -1 0.0 ) hidden ) ( vec_new [b] )
        ( string_from dir )
    }
    : f len ( scene_length sc 0 )
    ( __ln w `defaultPrim = "Scene"` )
    ? > len 0.0 { ( __line w `endTimeCode = ` ) ( __real w * len USD_RATE ) ( __end w ) } {}
    ( __ln w `framesPerSecond = 24` )
    ( __ln w `metersPerUnit = 1` )
    ? > len 0.0 { ( __ln w `startTimeCode = 0` ) } {}
    ( __ln w `timeCodesPerSecond = 24` )
    ( __ln w `upAxis = "Y"` )
    = . w deep 0
    ( __ln w `)` )
    ( __end w )
    : String root ( string_from `/Scene` )
    ( __def w `def Xform` ( string_from `Scene` ) . sc name `kind = "component"` )
    ( _out_put . w taken ( string_from `/Scene/Materials` ) 1 )
    ( _out_put . w taken ( string_from `/Scene/Meshes` ) 1 )
    ( __materials w sc )
    ( __count_uses w sc )
    ( __prototypes w sc )
    ( __kids w sc -1 root )
    ( __crowds w sc -1 root )
    ( __skinned w sc root )
    ( __sky w sc )
    ( __close w )
    ^ @ !String String { T . w o }
}

// ── materials ──

// The name of texture k in the archive, or beside the text.
@ __picture_name s dir i k → String {
    : ~ String n ( string_from dir )
    ( string_push_int n k )
    ( string_push_str n `.png` )
    ^ n
}

@ usda_pictures Scene sc s dir → ( Vec SideFile ) {
    : ( Vec SideFile ) out ( vec_new [SideFile] )
    : ~ i k 0
    ~ < k ( vec_len [Texture] . sc textures ) {
        : Texture t ( vec_at [Texture] . sc textures k )
        ? > * . . t img width . . t img height 0 { ( vec_push [SideFile] out @ SideFile { ( __picture_name dir k ) ( png_encode . t img ) } ) } {}
        = k + k 1
    }
    ^ out
}

@ __tex_there Scene sc TexRef r → b {
    ^ ?? ( vec_get [Texture] . sc textures . r tex ) { T t → > * . . t img width . . t img height 0 F → F }
}

@ __materials inout UsOut w Scene sc → v {
    : i n ( vec_len [Material] . sc materials )
    ? == n 0 { ^ } {}
    ( __def w `def Scope` ( string_from `Materials` ) ( string_new ) `` )
    : String above ( string_from `/Scene/Materials` )
    // which of them are worn with the mesh's colours, which without
    : ( Vec b ) with ( vec_zeroed [b] n )
    : ( Vec b ) without ( vec_zeroed [b] n )
    ~ m . sc meshes {
        ~ p . m parts { ? & >= . p material 0 < . p material n { ( vec_put [b] ? ( __is_tinted sc p ) with without . p material T ) } {} }
    }
    : ~ i k 0
    ~ < k n {
        : Material m ( vec_at [Material] . sc materials k )
        : b plain | ( vec_at [b] without k ) ! ( vec_at [b] with k )
        ( vec_push [String] . w mats ? plain ( __material_named w sc m above F ) ( string_new ) )
        ( vec_push [String] . w tinted ? ( vec_at [b] with k ) ( __material_named w sc m above T ) ( string_new ) )
        = k + k 1
    }
    ( __close w )
}

@ __material_named inout UsOut w Scene sc Material m String above b tinted → String {
    : String name ( __unique w above . m name `material` )
    : String path ( __under above name )
    ( __def w `def Material` name . m name `` )
    ( __material w sc m path tinted )
    ( __close w )
    ^ path
}

@ __has_colours Part p → b { : i n ( part_vertices p ) ^ & > n 0 == ( vec_len [f32] . p col ) * 4 n }

// Do the part's colours go into its material? The surface takes its colour from
// one place: where the material has a picture for it, that is the picture.
@ __is_tinted Scene sc Part p → b {
    ^ ?? ( vec_get [Material] . sc materials . p material ) { T m → & ( __has_colours p ) ! ( __tex_there sc . m base_tex ) F → F }
}

// How many parts have colours that find no place beside their material's picture.
@ usd_colours_lost Scene sc → i {
    : ~ i n 0
    ~ m . sc meshes {
        ~ p . m parts { ?? ( vec_get [Material] . sc materials . p material ) { T x → { ? & ( __has_colours p ) ( __tex_there sc . x base_tex ) { = n + n 1 } {} } F → {} } }
    }
    ^ n
}

// How much of the surface is there. (This surface knows no light through it but
// by being less there.)
@ __cover_of Material m → f { ^ * . m alpha - 1.0 * 0.9 . m transmit }

@ __is_solid Material m → b { ^ ?? . m mode { Opaque → T _ → F } }

@ __wire inout UsOut w s input String path s to → v {
    ( __line w input )
    ( __put w `.connect = <` ) ( __put w ( string_data path ) ) ( __put w to ) ( __put w `>` )
    ( __end w )
}

@ __float inout UsOut w s input f x → v { ( __line w input ) ( __put w ` = ` ) ( __real w x ) ( __end w ) }

@ __colour inout UsOut w s input V3 c → v { ( __line w input ) ( __put w ` = ` ) ( __tuple w c ) ( __end w ) }

// `tinted`: the colour, and how much is there, are the mesh's; the material's own
// are in them.
@ __material inout UsOut w Scene sc Material m String path b tinted → v {
    ( __wire w `token outputs:surface` path `/Surface.outputs:surface` )
    : b bt ( __tex_there sc . m base_tex )
    : b et ( __tex_there sc . m emit_tex )
    : b mt ( __tex_there sc . m mr_tex )
    : b nt ( __tex_there sc . m nrm_tex )
    : b ot ( __tex_there sc . m occ_tex )
    ( __def w `def Shader` ( string_from `Surface` ) ( string_new ) `` )
    ( __ln w `uniform token info:id = "UsdPreviewSurface"` )
    ? bt { ( __wire w `color3f inputs:diffuseColor` path `/Color.outputs:rgb` ) } {
        ? tinted { ( __wire w `color3f inputs:diffuseColor` path `/Tint.outputs:result` ) } { ( __colour w `color3f inputs:diffuseColor` . m base ) }
    }
    ? et { ( __wire w `color3f inputs:emissiveColor` path `/Glow.outputs:rgb` ) } { ( __colour w `color3f inputs:emissiveColor` . m emit ) }
    ? mt {
        ( __wire w `float inputs:roughness` path `/Rough.outputs:g` )
        ( __wire w `float inputs:metallic` path `/Rough.outputs:b` )
    } {
        ( __float w `float inputs:roughness` . m rough )
        ( __float w `float inputs:metallic` . m metallic )
    }
    ? nt { ( __wire w `normal3f inputs:normal` path `/Normal.outputs:rgb` ) } {}
    ? ot { ( __wire w `float inputs:occlusion` path `/Shade.outputs:r` ) } {}
    : b solid ( __is_solid m )
    ? & ! solid | bt tinted { ( __wire w `float inputs:opacity` path ? bt `/Color.outputs:a` `/Cover.outputs:result` ) } {
        ( __float w `float inputs:opacity` ? solid - 1.0 * 0.9 . m transmit ( __cover_of m ) )
    }
    ?? . m mode { Mask → { ( __float w `float inputs:opacityThreshold` . m cutoff ) } _ → {} }
    ( __float w `float inputs:ior` . m ior )
    ? > . m coat 0.0 {
        ( __float w `float inputs:clearcoat` . m coat )
        ( __float w `float inputs:clearcoatRoughness` . m coat_rough )
    } {}
    ( __ln w `token outputs:surface` )
    ( __close w )
    ? bt { ( __texture w sc . m base_tex path `Color` . m base . m alpha `float3 outputs:rgb` `float outputs:a` F ) } {}
    ? et { ( __texture w sc . m emit_tex path `Glow` . m emit 1.0 `float3 outputs:rgb` `` F ) } {}
    ? mt { ( __texture w sc . m mr_tex path `Rough` @ V3 { 1.0 . m rough . m metallic } 1.0 `float outputs:g` `float outputs:b` F ) } {}
    ? nt { ( __texture w sc . m nrm_tex path `Normal` @ V3 { * 2.0 . m nrm_scale * 2.0 . m nrm_scale 2.0 } 1.0 `float3 outputs:rgb` `` T ) } {}
    ? ot { ( __texture w sc . m occ_tex path `Shade` ( v3_all 1.0 ) 1.0 `float outputs:r` `` F ) } {}
    ? | | bt et | mt | nt ot {
        ( __reader w `Coordinates` `float2` `st` `` )
        ( __reader w `Coordinates1` `float2` `st1` `` )
    } {}
    ? tinted {
        ( __reader w `Tint` `float3` `displayColor` `` )
        ? solid {} { ( __reader w `Cover` `float` `displayOpacity` `float inputs:fallback = 1` ) }
    } {}
}

// (`else`: what it says where the mesh has none; without it that is 0)
@ __reader inout UsOut w s name s type s from s else → v {
    ( __def w `def Shader` ( string_from name ) ( string_new ) `` )
    ( __line w `uniform token info:id = "UsdPrimvarReader_` ) ( __put w type ) ( __put w `"` ) ( __end w )
    ( __line w `string inputs:varname = "` ) ( __put w from ) ( __put w `"` ) ( __end w )
    ? != 0 ( nurl_str_len else ) { ( __ln w else ) } {}
    ( __line w type ) ( __put w ` outputs:result` ) ( __end w )
    ( __close w )
}

@ __wrapped Wrap x → s { ^ ?? x { Repeat → `"repeat"` Mirror → `"mirror"` Clamp → `"clamp"` } }

@ __texture inout UsOut w Scene sc TexRef r String path s name V3 scale f a s out s out2 b normals → v {
    : Texture t ( vec_at [Texture] . sc textures . r tex )
    : b moved ! & & & & == . r su 1.0 == . r sv 1.0 == . r ou 0.0 == . r ov 0.0 == . r rot 0.0
    : s set ? == . r set 1 `/Coordinates1.outputs:result` `/Coordinates.outputs:result`
    ( __def w `def Shader` ( string_from name ) ( string_new ) `` )
    ( __ln w `uniform token info:id = "UsdUVTexture"` )
    ( __line w `asset inputs:file = @` ) ( __put w ( string_data ( __picture_name ( string_data . w dir ) . r tex ) ) ) ( __put w `@` ) ( __end w )
    ( __ln w ? . t srgb `token inputs:sourceColorSpace = "sRGB"` `token inputs:sourceColorSpace = "raw"` )
    ( __line w `token inputs:wrapS = ` ) ( __put w ( __wrapped . t wrap_u ) ) ( __end w )
    ( __line w `token inputs:wrapT = ` ) ( __put w ( __wrapped . t wrap_v ) ) ( __end w )
    ? | normals | != . scale x 1.0 | != . scale y 1.0 | != . scale z 1.0 != a 1.0 { ( __line w `float4 inputs:scale = ` ) ( __row w scale a ) ( __end w ) } {}
    // (from 0 … 1 to -1 … 1, times how strong it is)
    ? normals { ( __line w `float4 inputs:bias = ` ) ( __row w ( v3_scale scale -0.5 ) 0.0 ) ( __end w ) } {}
    ? moved {
        : ~ String mv ( string_from `/` )
        ( string_push_str mv name )
        ( string_push_str mv `Place.outputs:result` )
        ( __wire w `float2 inputs:st` path ( string_data mv ) )
    } { ( __wire w `float2 inputs:st` path set ) }
    ( __ln w out )
    ? != 0 ( nurl_str_len out2 ) { ( __ln w out2 ) } {}
    ( __close w )
    ? moved {
        : ~ String pn ( string_from name )
        ( string_push_str pn `Place` )
        ( __def w `def Shader` pn ( string_new ) `` )
        ( __ln w `uniform token info:id = "UsdTransform2d"` )
        ( __wire w `float2 inputs:in` path set )
        // the scene's v runs down: the turn goes the other way, and (0, 0) is up
        : f turn - 0.0 . r rot
        ( __float w `float inputs:rotation` * turn 57.29577951308232 )
        ( __line w `float2 inputs:scale = (` ) ( __real w . r su ) ( __put w `, ` ) ( __real w . r sv ) ( __put w `)` ) ( __end w )
        ( __line w `float2 inputs:translation = (` )
        ( __real w + . r ou * . r sv ( float_sin turn ) ) ( __put w `, ` )
        ( __real w - - 1.0 . r ov * . r sv ( float_cos turn ) ) ( __put w `)` ) ( __end w )
        ( __ln w `float2 outputs:result` )
        ( __close w )
    } {}
}

// ── meshes ──

@ __is_bent Scene sc SceneNode n → b { ^ | >= . n skin 0 > ( node_targets sc n ) 0 }

@ __count_uses inout UsOut w Scene sc → v {
    ~ n . sc nodes { ? & & >= . n mesh 0 < . n mesh ( vec_len [i] . w uses ) ! ( __is_bent sc n ) { ( vec_put [i] . w uses . n mesh + 1 ( vec_at [i] . w uses . n mesh ) ) } {} }
}

@ __mesh_path i k → String {
    : ~ String p ( string_from `/Scene/Meshes/mesh` )
    ( string_push_int p k )
    ^ p
}

// The meshes that are shown more than once, as a class nobody sees.
@ __prototypes inout UsOut w Scene sc → v {
    : ~ i k 0
    : ~ b any F
    ~ x . w uses { ? > x 1 { = any T } {} }
    ? any {} { ^ }
    ( __def w `class Scope` ( string_from `Meshes` ) ( string_new ) `` )
    ~ < k ( vec_len [i] . w uses ) {
        ? > ( vec_at [i] . w uses k ) 1 {
            : ~ String name ( string_from `mesh` )
            ( string_push_int name k )
            ( __def w `def Xform` name ( string_new ) `` )
            ( __parts w sc ( vec_at [Mesh] . sc meshes k ) ( __mesh_path k ) F -1 )
            ( __close w )
        } {}
        = k + k 1
    }
    ( __close w )
}

// Every part of a mesh as a Mesh of its own under `above`, one without triangles
// as Points. `skin`: whose joints hold its vertices, -1 for none.
@ __parts inout UsOut w Scene sc Mesh m String above b shapes i skin → v {
    ~ p . m parts {
        : String name ( __unique w above ( string_from `mesh` ) `mesh` )
        : b bent | shapes >= skin 0
        ( __def w ? ( __is_cloud p ) `def Points` `def Mesh` name . m name ? bent `prepend apiSchemas = ["SkelBindingAPI", "MaterialBindingAPI"]` `prepend apiSchemas = ["MaterialBindingAPI"]` )
        ( __part w sc p ( __under above name ) shapes skin )
        ( __close w )
    }
}

@ __part inout UsOut w Scene sc Part p String path b shapes i skin → v {
    : i n ( part_vertices p )
    : i nt ( part_triangles p )
    ? ?? ( vec_get [Material] . sc materials . p material ) { T m → . m two_sided F → F } { ( __ln w `uniform bool doubleSided = 1` ) } {}
    : Box3 box ( part_box p )
    ? > n 0 {
        ( __line w `float3[] extent = [` ) ( __tuple w . box lo ) ( __put w `, ` ) ( __tuple w . box hi ) ( __put w `]` ) ( __end w )
    } {}
    : b cloud ( __is_cloud p )
    : ~ i k 0
    ? cloud {} {
        ( __line w `int[] faceVertexCounts = [` )
        ~ < k nt { ( __put w ? > k 0 `, 3` `3` ) = k + k 1 }
        ( __put w `]` ) ( __end w )
        ( __line w `int[] faceVertexIndices = [` )
        = k 0
        ~ < k * 3 nt { ? > k 0 { ( __put w `, ` ) } {} ( string_push_int . w o # i ( vec_at [u32] . p idx k ) ) = k + k 1 }
        ( __put w `]` ) ( __end w )
    }
    : b tinted ( __is_tinted sc p )
    ?? ( vec_get [String] ? tinted . w tinted . w mats . p material ) { T mp → { ( __line w `rel material:binding = <` ) ( __put w ( string_data mp ) ) ( __put w `>` ) ( __end w ) } F → {} }
    ? == ( vec_len [f32] . p nrm ) * 3 n { ( __array w `normal3f[] normals` . p nrm 3 F `interpolation = "vertex"` ) } {}
    ( __array w `point3f[] points` . p pos 3 F `` )
    ? ( __has_colours p ) {
        : ~ V3 by ( v3_all 1.0 )
        : ~ f there 1.0
        ? tinted {
            : Material m ( vec_at [Material] . sc materials . p material )
            = by . m base
            ? ( __is_solid m ) {} { = there ( __cover_of m ) }
        } {}
        ( __colours w . p col n by there )
    } {}
    ? & > n 0 == ( vec_len [f32] . p uv ) * 2 n { ( __array w `texCoord2f[] primvars:st` . p uv 2 T `interpolation = "vertex"` ) } {}
    ? & > n 0 == ( vec_len [f32] . p uv1 ) * 2 n { ( __array w `texCoord2f[] primvars:st1` . p uv1 2 T `interpolation = "vertex"` ) } {}
    ? & >= skin 0 == ( vec_len [i32] . p joints ) * 4 n {
        ( __line w `int[] primvars:skel:jointIndices = [` )
        = k 0
        ~ < k * 4 n { ? > k 0 { ( __put w `, ` ) } {} ( string_push_int . w o ? > # f ( vec_at [f32] . p weights k ) 0.0 ?? ( vec_get [i] . w renamed # i ( vec_at [i32] . p joints k ) ) { T x → x F → 0 } 0 ) = k + k 1 }
        ( __put w `]` )
        ( __meta w `elementSize = 4; interpolation = "vertex"` )
        ( __array w `float[] primvars:skel:jointWeights` . p weights 1 F `elementSize = 4; interpolation = "vertex"` )
    } {}
    ? shapes { ( __blends w p path ) } {}
    ? cloud {} { ( __ln w `uniform token subdivisionScheme = "none"` ) }
}

@ __is_cloud Part p → b { ^ & == 0 ( vec_len [u32] . p idx ) > ( part_vertices p ) 0 }

// The colours times `by`, and how much is there times `there`.
@ __colours inout UsOut w ( Vec f32 ) col i n V3 by f there → v {
    : ( Vec f32 ) rgb ( vec_with_cap [f32] * 3 n )
    : ( Vec f32 ) a ( vec_with_cap [f32] n )
    : ~ b clear F
    : ~ i k 0
    ~ < k n {
        ( push3 rgb ( v3_mul by @ V3 { # f ( vec_at [f32] col * 4 k ) # f ( vec_at [f32] col + * 4 k 1 ) # f ( vec_at [f32] col + * 4 k 2 ) } ) )
        : f x * there # f ( vec_at [f32] col + * 4 k 3 )
        ( vec_push [f32] a # f32 x )
        ? != x 1.0 { = clear T } {}
        = k + k 1
    }
    ( __array w `color3f[] primvars:displayColor` rgb 3 F `interpolation = "vertex"` )
    ? clear { ( __array w `float[] primvars:displayOpacity` a 1 F `interpolation = "vertex"` ) } {}
}

@ __shape_name i k → String { : ~ String t ( string_from `shape` ) ( string_push_int t k ) ^ t }

@ __blends inout UsOut w Part p String path → v {
    : i n ( vec_len [Morph] . p morphs )
    ? == n 0 { ^ } {}
    ( __shape_list w `uniform token[] skel:blendShapes = [` n )
    ( __line w `rel skel:blendShapeTargets = [` )
    : ~ i k 0
    ~ < k n {
        ? > k 0 { ( __put w `, ` ) } {}
        ( __put w `<` ) ( __put w ( string_data ( __under path ( __shape_name k ) ) ) ) ( __put w `>` )
        = k + k 1
    }
    ( __put w `]` ) ( __end w )
    = k 0
    ~ < k n {
        : Morph m ( vec_at [Morph] . p morphs k )
        ( __def w `def BlendShape` ( __shape_name k ) . m name `` )
        ( __array w `uniform vector3f[] offsets` . m pos 3 F `` )
        ? == ( vec_len [f32] . m nrm ) ( vec_len [f32] . m pos ) { ( __array w `uniform vector3f[] normalOffsets` . m nrm 3 F `` ) } {}
        ( __close w )
        = k + k 1
    }
}

@ __shape_list inout UsOut w s head i n → v {
    ( __line w head )
    : ~ i k 0
    ~ < k n { ? > k 0 { ( __put w `, ` ) } {} ( __quoted w ( __shape_name k ) ) = k + k 1 }
    ( __put w `]` ) ( __end w )
}

// ── nodes ──

: i USD_DEEP 300

@ __kids inout UsOut w Scene sc i parent String above → v {
    : ~ i k ( vec_at [i] . . w tree node ? < parent 0 ( vec_len [SceneNode] . sc nodes ) parent )
    ~ >= k 0 {
        ( __node w sc k above )
        = k ( vec_at [i] . . w tree next_node k )
    }
}

// What hangs under what, and how deep each node stands. A node whose parent is
// not there stands under none, and so does one of those whose parents go round
// in a circle, the one that a Pose has on its own.
@ __tree_of Scene sc ( Vec i ) deep → UsTree {
    : i n ( vec_len [SceneNode] . sc nodes )
    : i nc ( vec_len [Scatter] . sc scatters )
    : ( Vec i ) up ( vec_with_cap [i] n )
    : ( Vec i ) done ( vec_zeroed [i] n )
    : ( Vec i ) chain ( vec_new [i] )
    ~ x . sc nodes { ( vec_push [i] up ? & >= . x parent 0 < . x parent n . x parent -1 ) ( vec_push [i] deep 0 ) }
    : ~ i k 0
    ~ < k n {
        : ~ i at k
        ~ & >= at 0 == 0 ( vec_at [i] done ? >= at 0 at 0 ) { ( vec_put [i] done at 1 ) ( vec_push [i] chain at ) = at ( vec_at [i] up at ) }
        : ~ i j ( vec_len [i] chain )
        ~ > j 0 {
            = j - j 1
            : i c ( vec_at [i] chain j )
            : i p ( vec_at [i] up c )
            ? & >= p 0 == 2 ( vec_at [i] done ? >= p 0 p 0 ) { ( vec_put [i] deep c + 1 ( vec_at [i] deep p ) ) } { ( vec_put [i] up c -1 ) }
            ( vec_put [i] done c 2 )
        }
        ( vec_clear [i] chain )
        = k + k 1
    }
    : UsTree t @ UsTree { ( __ends + n 1 ) ( __ends n ) ( __ends + n 1 ) ( __ends nc ) }
    // (from the last, so that each chain has them in their order)
    = k n
    ~ > k 0 { = k - k 1 : i p ( vec_at [i] up k ) ( __hang . t node . t next_node ? < p 0 n p k ) }
    = k nc
    ~ > k 0 {
        = k - k 1
        : i p . ( vec_at [Scatter] . sc scatters k ) parent
        ( __hang . t crowd . t next_crowd ? & >= p 0 < p n p n k )
    }
    ^ t
}

@ __ends i n → ( Vec i ) {
    : ( Vec i ) v ( vec_with_cap [i] n )
    : ~ i k 0
    ~ < k n { ( vec_push [i] v -1 ) = k + k 1 }
    ^ v
}

@ __hang ( Vec i ) first ( Vec i ) next i under i k → v { ( vec_put [i] next k ( vec_at [i] first under ) ) ( vec_put [i] first under k ) }

@ __node inout UsOut w Scene sc i k String above → v {
    : SceneNode n ( vec_at [SceneNode] . sc nodes k )
    : String name ( __unique w above . n name `node` )
    : String path ( __under above name )
    : b shared & & >= . n mesh 0 < . n mesh ( vec_len [i] . w uses ) & ! ( __is_bent sc n ) > ( vec_at [i] . w uses ? >= . n mesh 0 . n mesh 0 ) 1
    : b shaped & & >= . n mesh 0 < . n skin 0 > ( node_targets sc n ) 0
    ( __def w `def Xform` name . n name `` )
    ? . n hidden { ( __ln w `token visibility = "invisible"` ) } {}
    ( __place w sc n k )
    ? shared {
        : ~ String ref ( string_from `instanceable = true; prepend references = <` )
        ( string_append ref ( __mesh_path . n mesh ) )
        ( string_push_str ref `>` )
        ( __def w `def Xform` ( __unique w path ( string_from `shown` ) `shown` ) ( string_new ) ( string_data ref ) )
        ( __close w )
    } {}
    ? & & ! shared >= . n mesh 0 & < . n skin 0 ! shaped {
        ?? ( vec_get [Mesh] . sc meshes . n mesh ) { T m → { ( __parts w sc m path F -1 ) } F → {} }
    } {}
    ? shaped { ( __shaped w sc n k path ) } {}
    ?? ( vec_get [Camera] . sc cameras . n camera ) { T c → { ( __camera w c ( __unique w path ( string_from `camera` ) `camera` ) ) } F → {} }
    ?? ( vec_get [Light] . sc lights . n light ) { T l → { ( __light w l ( __unique w path ( string_from `light` ) `light` ) ) } F → {} }
    ( __kids w sc k path )
    ( __crowds w sc k path )
    ( __close w )
}

// Which motion of the animation that is written changes what of each node.
@ __motions_of Scene sc → ( Vec i ) {
    : i n ( vec_len [SceneNode] . sc nodes )
    : ( Vec i ) out ( __ends * 4 n )
    ?? ( vec_get [Anim] . sc anims 0 ) {
        T a → {
            // (of two that change the same, the later one counts, as in a pose)
            : ~ i k 0
            ~ m . a motions {
                ? & >= . m node 0 < . m node n {
                    : i width ?? . m what { Turn → 4 Shape → ( node_targets sc ( vec_at [SceneNode] . sc nodes . m node ) ) _ → 3 }
                    ? > ( vec_len [f] ( motion_at m 0.0 width ) ) 0 { ( vec_put [i] out + * 4 . m node # i . m what k ) } {}
                } {}
                = k + k 1
            }
        }
        F → {}
    }
    ^ out
}

@ __motion_of UsOut w Scene sc i node Moves what → ?Motion {
    : i k ( vec_at [i] . w moved + * 4 node # i what )
    ? < k 0 { ^ @ ?Motion { F } } {}
    ^ @ ?Motion { T ( mem_dup ( vec_at [Motion] . ( vec_at [Anim] . sc anims 0 ) motions k ) ) }
}

// A motion's keys with straight lines between them.
@ _straight Motion m i width → Keys {
    ?? . m how {
        Linear → { ? == ( vec_len [f] . m values ) * width ( vec_len [f] . m times ) { ^ @ Keys { ( vec_clone [f] . m times ) ( vec_clone [f] . m values ) } } {} }
        _ → {}
    }
    : ( Vec f ) t ( vec_clone [f] . m times )
    ?? . m how {
        // (a step holds until just before the next key)
        Step → { : ~ i k 1 ~ < k ( vec_len [f] . m times ) { ( vec_push [f] t - ( vec_at [f] . m times k ) 1.0e-5 ) = k + k 1 } }
        _ → {}
    }
    : ~ Budget room ( budget_from PACKED_LEAST * 8 ( vec_len [f] . m values ) )
    : b turn ?? . m what { Turn → T _ → F }
    ^ ( keys_make t width F room \ f x → ( Vec f ) {
        : ( Vec f ) v ( motion_at m x width )
        ? & turn == ( vec_len [f] v ) 4 {
            : Quat q ( quat_unit ( _quat_from v 0 ) )
            ( vec_put [f] v 0 . q x ) ( vec_put [f] v 1 . q y ) ( vec_put [f] v 2 . q z ) ( vec_put [f] v 3 . q w )
        } {}
        ? != ( vec_len [f] v ) width { ^ ( vec_zeroed [f] width ) } {}
        ^ v
    } )
}

@ __v3_from ( Vec f ) v i k → V3 { ^ @ V3 { ( vec_at [f] v * 3 k ) ( vec_at [f] v + * 3 k 1 ) ( vec_at [f] v + * 3 k 2 ) } }

// One op: its value at rest, and its samples.
@ __op inout UsOut w Scene sc i node s name Moves what V3 rest Quat turn → v {
    : b quat == # i what 1
    ( __line w name ) ( __put w ` = ` )
    ? quat { ( __quat w turn ) } { ( __tuple w rest ) }
    ( __end w )
    ?? ( __motion_of w sc node what ) {
        F → {}
        T m → {
            : Keys k ( _straight m ? quat 4 3 )
            : i n ( vec_len [f] . k t )
            ? > n 0 {
                ( __line w name ) ( __put w `.timeSamples = {` ) ( __end w )
                = . w deep + . w deep 1
                : ~ i j 0
                ~ < j n {
                    ( __line w `` ) ( __real w * USD_RATE ( vec_at [f] . k t j ) ) ( __put w `: ` )
                    ? quat { ( __quat w ( quat_unit ( _quat_from . k v * 4 j ) ) ) } { ( __tuple w ( __v3_from . k v j ) ) }
                    ( __put w `,` ) ( __end w )
                    = j + j 1
                }
                = . w deep - . w deep 1
                ( __ln w `}` )
            } {}
        }
    }
}

// Is the node moved, turned or sized?
@ __moves UsOut w i node → b {
    : i at * 4 node
    ^ & >= node 0 | | >= ( vec_at [i] . w moved at ) 0 >= ( vec_at [i] . w moved + at 1 ) 0 >= ( vec_at [i] . w moved + at 2 ) 0
}

@ __place inout UsOut w Scene sc SceneNode n i k → v {
    : V3 zero ( v3_zero )
    ? & ! . n trs ! ( __moves w k ) {
        ( __line w `matrix4d xformOp:transform = ` ) ( __matrix w . n m ) ( __end w )
        ( __ln w `uniform token[] xformOpOrder = ["xformOp:transform"]` )
        ^
    } {}
    // (what is not moved stays as the matrix has it)
    : Trs at ? . n trs @ Trs { . n t . n r . n s } ( aff_split . n m )
    ( __op w sc k `double3 xformOp:translate` @ Moves { Place } . at t ( quat_one ) )
    ( __op w sc k `quatd xformOp:orient` @ Moves { Turn } zero ( quat_unit . at r ) )
    ( __op w sc k `double3 xformOp:scale` @ Moves { Size } . at s ( quat_one ) )
    ( __ln w `uniform token[] xformOpOrder = ["xformOp:translate", "xformOp:orient", "xformOp:scale"]` )
}

// ── morph targets and skins ──

// A mesh with blend shapes: it needs a skeleton to be moved by, one joint that
// holds nothing.
@ __shaped inout UsOut w Scene sc SceneNode n i k String above → v {
    : String name ( __unique w above ( string_from `shaped` ) `shaped` )
    : String path ( __under above name )
    ( __def w `def SkelRoot` name ( string_new ) `prepend apiSchemas = ["SkelBindingAPI"]` )
    ( __wire_rel w `rel skel:animationSource` path `/Moves` )
    ( __wire_rel w `rel skel:skeleton` path `/Bones` )
    ( __def w `def Skeleton` ( string_from `Bones` ) ( string_new ) `` )
    ( __ln w `uniform matrix4d[] bindTransforms = [( (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1) )]` )
    ( __ln w `uniform token[] joints = ["still"]` )
    ( __ln w `uniform matrix4d[] restTransforms = [( (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1) )]` )
    ( __close w )
    ( __def w `def SkelAnimation` ( string_from `Moves` ) ( string_new ) `` )
    ( __shape_weights w sc n k )
    ( __close w )
    ?? ( vec_get [Mesh] . sc meshes . n mesh ) { T m → { ( __parts w sc m path T -1 ) } F → {} }
    ( __close w )
}

@ __wire_rel inout UsOut w s head String path s to → v {
    ( __line w head ) ( __put w ` = <` ) ( __put w ( string_data path ) ) ( __put w to ) ( __put w `>` ) ( __end w )
}

@ __numbers inout UsOut w ( Vec f ) v i from i n → v {
    ( __put w `[` )
    : ~ i k 0
    ~ < k n { ? > k 0 { ( __put w `, ` ) } {} ( __real w ?? ( vec_get [f] v + from k ) { T x → x F → 0.0 } ) = k + k 1 }
    ( __put w `]` )
}

@ __shape_weights inout UsOut w Scene sc SceneNode n i k → v {
    : i many ( node_targets sc n )
    ? == many 0 { ^ } {}
    ( __shape_list w `uniform token[] blendShapes = [` many )
    : ( Vec f ) rest ? > ( vec_len [f] . n weights ) 0 ( vec_clone [f] . n weights ) ?? ( vec_get [Mesh] . sc meshes . n mesh ) { T m → ( vec_clone [f] . m weights ) F → ( vec_new [f] ) }
    ( __line w `float[] blendShapeWeights = ` ) ( __numbers w rest 0 many ) ( __end w )
    ?? ( __motion_of w sc k @ Moves { Shape } ) {
        F → {}
        T m → {
            : Keys q ( _straight m many )
            ( __line w `float[] blendShapeWeights.timeSamples = {` ) ( __end w )
            = . w deep + . w deep 1
            : ~ i j 0
            ~ < j ( vec_len [f] . q t ) {
                ( __line w `` ) ( __real w * USD_RATE ( vec_at [f] . q t j ) ) ( __put w `: ` ) ( __numbers w . q v * j many many ) ( __put w `,` ) ( __end w )
                = j + j 1
            }
            = . w deep - . w deep 1
            ( __ln w `}` )
        }
    }
}

// Every node with a skin, right under the root: its joints are the scene's, told
// in world space.
@ __skinned inout UsOut w Scene sc String root → v {
    : ~ i k 0
    ~ < k ( vec_len [SceneNode] . sc nodes ) {
        : SceneNode n ( vec_at [SceneNode] . sc nodes k )
        ?? ( vec_get [Skin] . sc skins . n skin ) {
            T sk → { ?? ( vec_get [Mesh] . sc meshes . n mesh ) { T m → { ? > ( vec_len [i] . sk joints ) 0 { ( __skin w sc n k sk m root ) } {} } F → {} } }
            F → {}
        }
        = k + k 1
    }
}

// The skin with every joint after the one above it, as USD asks.
@ __ordered inout UsOut w Scene sc Skin sk → Skin {
    : i nj ( vec_len [i] . sk joints )
    : ( HashMap i i ) places ( map_new [i i] )
    : ~ i j 0
    ~ < j nj { ( __put_i places ( vec_at [i] . sk joints j ) j ) = j + j 1 }
    : ( Vec i ) deep ( vec_new [i] )
    : ~ i most 0
    = j 0
    ~ < j nj {
        : ~ i x j
        : ~ i d 0
        ~ & >= x 0 < d nj { = x ( __joint_above sc places ( vec_at [i] . sk joints x ) ) = d + d 1 }
        ( vec_push [i] deep d )
        ? > d most { = most d } {}
        = j + j 1
    }
    : ( Vec i ) joints ( vec_new [i] )
    : ( Vec f32 ) bind ( vec_new [f32] )
    : ( Vec i ) renamed ( vec_zeroed [i] nj )
    : b bound >= ( vec_len [f32] . sk bind ) * 12 nj
    : ~ i d 1
    ~ <= d most {
        = j 0
        ~ < j nj {
            ? == ( vec_at [i] deep j ) d {
                ( vec_put [i] renamed j ( vec_len [i] joints ) )
                ( vec_push [i] joints ( vec_at [i] . sk joints j ) )
                ? bound { ( vec_extend_range [f32] bind . sk bind * 12 j 12 ) } {}
            } {}
            = j + j 1
        }
        = d + d 1
    }
    = . w renamed renamed
    ^ @ Skin { ( string_clone . sk name ) joints bind . sk root }
}

@ __skin inout UsOut w Scene sc SceneNode n i k Skin sk0 Mesh m String root → v {
    : Skin sk ( __ordered w sc sk0 )
    : ~ String base ( string_clone . n name )
    ( string_push_str base `_skinned` )
    : String name ( __unique w root base `skinned` )
    : String path ( __under root name )
    : i nj ( vec_len [i] . sk joints )
    : ( HashMap i i ) places ( map_new [i i] )
    : ~ i j 0
    ~ < j nj { ( __put_i places ( vec_at [i] . sk joints j ) j ) = j + j 1 }
    // each joint's name is the path of the joints above it; where one leans in
    // the frame of the joint above (a turn under an uneven scale), which a joint
    // cannot tell, all of them stand by themselves
    : ( Vec i ) up ( vec_new [i] )
    : ~ b flat F
    = j 0
    ~ < j nj { ( vec_push [i] up ( __joint_above sc places ( vec_at [i] . sk joints j ) ) ) = j + j 1 }
    : UsFew few ( __joints_alone w sc sk )
    : f len ( scene_length sc 0 )
    : ~ i probe 0
    ~ < probe 5 {
        : Pose at ( pose_at . few sc ? > len 0.0 0 -1 * len * 0.23 # f probe )
        = j 0
        ~ < j nj { ? ( aff_has_no_shear ( __joint_local at . few sk up j ) ) {} { = flat T } = j + j 1 }
        = probe + probe 1
    }
    ( vec_clear [i] up )
    : ( Vec String ) names ( vec_new [String] )
    : ( Vec String ) paths ( vec_new [String] )
    = j 0
    ~ < j nj {
        : i node ( vec_at [i] . sk joints j )
        ( vec_push [i] up ? flat -1 ( __joint_above sc places node ) )
        : String jn ?? ( vec_get [SceneNode] . sc nodes node ) { T x → ( string_clone . x name ) F → ( string_new ) }
        : ~ String scope ( string_clone path )
        ( string_push_str scope `#` )
        ( vec_push [String] names ( __unique w scope jn `joint` ) )
        = j + j 1
    }
    = j 0
    ~ < j nj { ( vec_push [String] paths ( __joint_path names up j ) ) = j + j 1 }
    ( __def w `def SkelRoot` name ( string_new ) `prepend apiSchemas = ["SkelBindingAPI"]` )
    ? ( vec_at [b] . w hidden k ) { ( __ln w `token visibility = "invisible"` ) } {}
    ( __wire_rel w `rel skel:animationSource` path `/Moves` )
    ( __wire_rel w `rel skel:skeleton` path `/Bones` )
    ( __def w `def Skeleton` ( string_from `Bones` ) ( string_new ) `` )
    ( __line w `uniform matrix4d[] bindTransforms = [` )
    = j 0
    ~ < j nj {
        ? > j 0 { ( __put w `, ` ) } {}
        : Aff bind ? >= ( vec_len [f32] . sk bind ) * 12 + j 1 ( __aff_at . sk bind j ) ( aff_one )
        ( __matrix w ?? ( aff_inverse bind ) { T r → r F → ( aff_one ) } )
        = j + j 1
    }
    ( __put w `]` ) ( __end w )
    ( __joint_list w paths )
    : Pose rest ( pose_at . few sc -1 0.0 )
    ( __line w `uniform matrix4d[] restTransforms = [` )
    = j 0
    ~ < j nj { ? > j 0 { ( __put w `, ` ) } {} ( __matrix w ( __joint_local rest . few sk up j ) ) = j + j 1 }
    ( __put w `]` ) ( __end w )
    ( __close w )
    ( __def w `def SkelAnimation` ( string_from `Moves` ) ( string_new ) `` )
    ( __joint_list w paths )
    ( __joint_samples w few up ( __is_carried w sc sk up ) )
    ( __shape_weights w sc n k )
    ( __close w )
    ( __parts w sc m path > ( node_targets sc n ) 0 . n skin )
    ( __close w )
}

@ __put_i ( HashMap i i ) m i key i v → v {
    : ?i _o ( map_set [i i] m key v \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } )
}

@ __get_i ( HashMap i i ) m i key → i {
    ^ ?? ( map_get [i i] m key \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } ) { T v → v F → -1 }
}

@ __aff_at ( Vec f32 ) v i k → Aff { ^ @ Aff { ( at3 v * 4 k ) ( at3 v + * 4 k 1 ) ( at3 v + * 4 k 2 ) ( at3 v + * 4 k 3 ) } }

// The nearest joint above a node, as a number in the skin; -1 for none.
@ __joint_above Scene sc ( HashMap i i ) places i node → i {
    : i n ( vec_len [SceneNode] . sc nodes )
    : ~ i p ?? ( vec_get [SceneNode] . sc nodes node ) { T x → . x parent F → -1 }
    : ~ i steps 0
    ~ & & >= p 0 < p n < steps n {
        : i j ( __get_i places p )
        ? >= j 0 { ^ j } {}
        = p . ( vec_at [SceneNode] . sc nodes p ) parent
        = steps + steps 1
    }
    ^ -1
}

@ __joint_path ( Vec String ) names ( Vec i ) up i j → String {
    : ( Vec i ) chain ( vec_new [i] )
    : ~ i x j
    ~ & >= x 0 < ( vec_len [i] chain ) ( vec_len [i] up ) { ( vec_push [i] chain x ) = x ( vec_at [i] up x ) }
    : ~ String o ( string_new )
    : ~ i k ( vec_len [i] chain )
    ~ > k 0 {
        = k - k 1
        ? > ( string_len o ) 0 { ( string_push_char o 47 ) } {}
        ( string_append o ( vec_at [String] names ( vec_at [i] chain k ) ) )
    }
    ^ o
}

@ __joint_list inout UsOut w ( Vec String ) paths → v {
    ( __line w `uniform token[] joints = [` )
    : ~ i k 0
    ~ < k ( vec_len [String] paths ) { ? > k 0 { ( __put w `, ` ) } {} ( __quoted w ( vec_at [String] paths k ) ) = k + k 1 }
    ( __put w `]` ) ( __end w )
}

@ __joint_world Pose p Skin sk i j → Aff { ^ ?? ( vec_get [Aff] . p world ( vec_at [i] . sk joints j ) ) { T m → m F → ( aff_one ) } }

@ __joint_local Pose p Skin sk ( Vec i ) up i j → Aff {
    : Aff m ( __joint_world p sk j )
    : i a ( vec_at [i] up j )
    ? < a 0 { ^ m } {}
    ^ ?? ( aff_inverse ( __joint_world p sk a ) ) { T r → ( aff_mul r m ) F → m }
}

// Does something move a joint that is no joint itself, or not the one the joint
// is told from? Then what the joint does between two keys is no straight line.
@ __is_carried UsOut w Scene sc Skin sk ( Vec i ) up → b {
    : i n ( vec_len [SceneNode] . sc nodes )
    : ~ i j 0
    ~ < j ( vec_len [i] . sk joints ) {
        : i a ( vec_at [i] up j )
        : i stop ? < a 0 -1 ( vec_at [i] . sk joints a )
        : ~ i p ?? ( vec_get [SceneNode] . sc nodes ( vec_at [i] . sk joints j ) ) { T x → . x parent F → -1 }
        : ~ i steps 0
        ~ & & & >= p 0 < p n != p stop < steps n {
            ? ( __moves w p ) { ^ T } {}
            = p . ( vec_at [SceneNode] . sc nodes p ) parent
            = steps + steps 1
        }
        = j + j 1
    }
    ^ F
}

// What moves the joints of a skin, and nothing else of its scene: they are asked
// for at many moments.
: UsFew { Scene sc Skin sk }

@ __joints_alone UsOut w Scene sc Skin sk → UsFew {
    : i n ( vec_len [SceneNode] . sc nodes )
    : ( Vec i ) number ( __ends n )
    ~ j . sk joints {
        : ~ i p j
        ~ & & >= p 0 < p n < ( vec_at [i] number ? & >= p 0 < p n p 0 ) 0 { ( vec_put [i] number p 0 ) = p . ( vec_at [SceneNode] . sc nodes p ) parent }
    }
    : ~ Scene few ( scene_new `` )
    : ( Vec Motion ) ms ( vec_new [Motion] )
    : ~ i many 0
    : ~ i k 0
    ~ < k n { ? >= ( vec_at [i] number k ) 0 { ( vec_put [i] number k many ) = many + many 1 } {} = k + k 1 }
    = k 0
    ~ < k n {
        : i to ( vec_at [i] number k )
        ? >= to 0 {
            : SceneNode x ( vec_at [SceneNode] . sc nodes k )
            : ~ SceneNode y ( scene_node_new `` ? & >= . x parent 0 < . x parent n ( vec_at [i] number . x parent ) -1 ( nothing ) )
            = . y t . x t
            = . y r . x r
            = . y s . x s
            = . y trs . x trs
            = . y m . x m
            : i _y ( scene_node few y )
            : ~ i what 0
            ~ < what 3 {
                : i at ( vec_at [i] . w moved + * 4 k what )
                ? >= at 0 {
                    : ~ Motion m ( mem_dup ( vec_at [Motion] . ( vec_at [Anim] . sc anims 0 ) motions at ) )
                    = . m node to
                    ( vec_push [Motion] ms m )
                } {}
                = what + what 1
            }
        } {}
        = k + k 1
    }
    : i _a ( scene_anim few @ Anim { ( string_new ) ms } )
    : ( Vec i ) joints ( vec_new [i] )
    ~ j . sk joints { ( vec_push [i] joints ?? ( vec_get [i] number j ) { T x → x F → -1 } ) }
    ^ @ UsFew { few @ Skin { ( string_new ) joints ( vec_clone [f32] . sk bind ) . sk root } }
}

@ __joints_at UsFew few ( Vec i ) up i anim f t → ( Vec Trs ) {
    : Scene sc . few sc
    : Skin sk . few sk
    : i nj ( vec_len [i] . sk joints )
    : ( Vec Trs ) out ( vec_with_cap [Trs] nj )
    : Pose p ( pose_at sc anim t )
    : ~ i j 0
    ~ < j nj { ( vec_push [Trs] out ( aff_split ( __joint_local p sk up j ) ) ) = j + j 1 }
    ^ out
}

// The joints at every key of the animation, and between those where they do not
// go straight.
@ __joint_samples inout UsOut w UsFew few ( Vec i ) up b carried → v {
    : Scene sc . few sc
    : Skin sk . few sk
    : ( Vec f ) t0 ( vec_new [f] )
    ?? ( vec_get [Anim] . sc anims 0 ) { T a → { ~ m . a motions { ? < # i . m what 3 { ( vec_extend [f] t0 . ( _straight m ? == # i . m what 1 4 3 ) t ) } {} } } F → {} }
    : ~ ( Vec f ) t ( key_times t0 )
    : i nj ( vec_len [i] . sk joints )
    : b moves > ( vec_len [f] t ) 0
    ? moves {} { ( vec_push [f] t 0.0 ) }
    : ( Vec Trs ) all ( vec_new [Trs] )
    ? & moves carried {
        : ~ Budget room ( budget_from PACKED_LEAST * * 2 ( vec_len [f] t ) + 1 * 10 nj )
        : Keys k ( keys_make t * 10 nj T room \ f x → ( Vec f ) {
            : ( Vec Trs ) at ( __joints_at few up 0 x )
            : ( Vec f ) o ( vec_with_cap [f] * 10 nj )
            ~ r at { ( vec_extend [f] o ( _trs_numbers r ) ) }
            ^ o
        } )
        = t ( vec_clone [f] . k t )
        : ~ i j 0
        ~ < j ( vec_len [f] . k v ) { ( vec_push [Trs] all ( _trs_of . k v j ) ) = j + j 10 }
    } { ~ x t { ( vec_extend [Trs] all ( __joints_at few up ? moves 0 -1 x ) ) } }
    ( __joint_channel w `quatf[] rotations` t all nj 1 moves )
    ( __joint_channel w `half3[] scales` t all nj 2 moves )
    ( __joint_channel w `float3[] translations` t all nj 0 moves )
}

@ __joint_channel inout UsOut w s name ( Vec f ) t ( Vec Trs ) all i nj i which b moves → v {
    ( __line w name )
    ( __put w ? moves `.timeSamples = {` ` = ` )
    ? moves { ( __end w ) = . w deep + . w deep 1 } {}
    : ~ i k 0
    ~ < k ( vec_len [f] t ) {
        ? moves { ( __line w `` ) ( __real w * USD_RATE ( vec_at [f] t k ) ) ( __put w `: ` ) } {}
        ( __put w `[` )
        : ~ i j 0
        ~ < j nj {
            ? > j 0 { ( __put w `, ` ) } {}
            : Trs r ( vec_at [Trs] all + * k nj j )
            ? == which 1 { ( __quat w . r r ) } { ( __tuple w ? == which 0 . r t . r s ) }
            = j + j 1
        }
        ( __put w ? moves `],` `]` )
        ( __end w )
        = k + k 1
    }
    ? moves { = . w deep - . w deep 1 ( __ln w `}` ) } {}
}

// ── crowds ──

@ __crowds inout UsOut w Scene sc i parent String above → v {
    : ~ i k ( vec_at [i] . . w tree crowd ? < parent 0 ( vec_len [SceneNode] . sc nodes ) parent )
    ~ >= k 0 {
        : Scatter c ( vec_at [Scatter] . sc scatters k )
        ?? ( vec_get [Mesh] . sc meshes . c mesh ) { T m → { ( __crowd w sc c m above ) } F → {} }
        = k ( vec_at [i] . . w tree next_crowd k )
    }
}

@ __crowd inout UsOut w Scene sc Scatter c Mesh m String above → v {
    : String name ( __unique w above . c name `crowd` )
    : String path ( __under above name )
    : i n ( scatter_len c )
    ( __def w `def PointInstancer` name . c name `` )
    ( __line w `quath[] orientations = [` )
    : ~ i k 0
    ~ < k n { ? > k 0 { ( __put w `, ` ) } {} ( __quat w . ( aff_split ( scatter_at c k ) ) r ) = k + k 1 }
    ( __put w `]` ) ( __end w )
    ( __line w `point3f[] positions = [` )
    = k 0
    ~ < k n { ? > k 0 { ( __put w `, ` ) } {} : V3 t . ( scatter_at c k ) t ( __put w `(` ) ( __num w . t x ) ( __put w `, ` ) ( __num w . t y ) ( __put w `, ` ) ( __num w . t z ) ( __put w `)` ) = k + k 1 }
    ( __put w `]` ) ( __end w )
    ( __line w `int[] protoIndices = [` )
    = k 0
    ~ < k n { ( __put w ? > k 0 `, 0` `0` ) = k + k 1 }
    ( __put w `]` ) ( __end w )
    ( __wire_rel w `rel prototypes` path `/Prototype` )
    ( __line w `float3[] scales = [` )
    = k 0
    ~ < k n { ? > k 0 { ( __put w `, ` ) } {} : V3 z . ( aff_split ( scatter_at c k ) ) s ( __put w `(` ) ( __num w . z x ) ( __put w `, ` ) ( __num w . z y ) ( __put w `, ` ) ( __num w . z z ) ( __put w `)` ) = k + k 1 }
    ( __put w `]` ) ( __end w )
    ( __def w `def Xform` ( string_from `Prototype` ) ( string_new ) `` )
    // (one of a crowd has the shape that the mesh itself says)
    : ~ Mesh as ( mesh_new ( string_data . m name ) )
    : Pose none @ Pose { ( vec_new [Aff] ) ( vec_new [( Vec f )] ) ( vec_new [b] ) }
    = k 0
    ~ < k ( vec_len [Part] . m parts ) { ( vec_push [Part] . as parts ( _flat_part sc none @ FlatPart { -1 . c mesh k ( aff_one ) } ) ) = k + k 1 }
    ( __parts w sc as ( __under path ( string_from `Prototype` ) ) F -1 )
    ( __close w )
    ( __close w )
}

// ── cameras, lights, the sky ──

@ __camera inout UsOut w Camera c String name → v {
    ( __def w `def Camera` name . c name `` )
    // a film 36 mm wide, told in tenths of a metre as the unit asks
    : f wide 0.36
    : f high / wide ? > . c aspect 0.0 . c aspect 1.5
    : f long / * 0.5 high ( f_max 1.0e-6 ( float_tan * 0.5 ( f_clamp . c yfov 0.001 3.14 ) ) )
    ( __line w `float2 clippingRange = (` ) ( __real w . c near ) ( __put w `, ` ) ( __real w ? > . c far 0.0 . c far 1000000.0 ) ( __put w `)` ) ( __end w )
    ( __float w `float focalLength` long )
    ( __float w `float focusDistance` . c focus )
    ? > . c lens 0.0 { ( __float w `float fStop` / * 0.05 long . c lens ) } {}
    ? > . c half_height 0.0 {
        ( __float w `float horizontalAperture` * 20.0 * . c half_height ? > . c aspect 0.0 . c aspect 1.5 )
        ( __float w `float verticalAperture` * 20.0 . c half_height )
        ( __ln w `token projection = "orthographic"` )
    } {
        ( __float w `float horizontalAperture` wide )
        ( __float w `float verticalAperture` high )
        ( __ln w `token projection = "perspective"` )
    }
    ( __close w )
}

@ __light inout UsOut w Light l String name → v {
    : s kind ?? . l kind { Sun → `def DistantLight` Quad → `def RectLight` _ → `def SphereLight` }
    : b spot == # i . l kind 2
    ( __def w kind name . l name ? spot `prepend apiSchemas = ["ShapingAPI"]` `` )
    ( __colour w `color3f inputs:color` . l color )
    ?? . l kind {
        Sun → {
            : f sn ( float_sin . l size )
            ( __float w `float inputs:angle` * . l size 114.59155902616465 )
            ( __float w `float inputs:intensity` ? > sn 0.0 / . l power * PI * sn sn . l power )
            ? > sn 0.0 {} { ( __ln w `bool inputs:normalize = 1` ) }
        }
        Quad → {
            ( __float w `float inputs:height` . l h )
            ( __float w `float inputs:intensity` . l power )
            ( __float w `float inputs:width` . l w )
        }
        _ → {
            : b ball > . l size 0.0
            ( __float w `float inputs:intensity` ? ball / . l power * PI * . l size . l size * 4.0 . l power )
            ? ball {} { ( __ln w `bool inputs:normalize = 1` ) ( __ln w `bool treatAsPoint = 1` ) }
            ( __float w `float inputs:radius` ? ball . l size 0.001 )
            ? spot {
                ( __float w `float inputs:shaping:cone:angle` * . l outer 57.29577951308232 )
                ( __float w `float inputs:shaping:cone:softness` ? > . l outer 0.0 ( f_clamp - 1.0 / . l inner . l outer 0.0 1.0 ) 0.0 )
            } {}
        }
    }
    ( __close w )
}

@ __sky inout UsOut w Scene sc → v {
    : Sky k . sc sky
    ? | . k physical | > ( vec_len [f32] . k picture ) 0 == 0.0 ( v3_len . k color ) { ^ } {}
    ( __def w `def DomeLight` ( __unique w ( string_from `/Scene` ) ( string_from `Sky` ) `Sky` ) ( string_new ) `` )
    ( __colour w `color3f inputs:color` . k color )
    ( __float w `float inputs:intensity` . k gain )
    ( __close w )
}

// ── the archive ──

// A usdz: a ZIP whose files are stored as they are, each beginning at a multiple
// of 64 bytes, the scene first.
@ usdz_bytes Scene sc → !( Vec u ) String {
    : ( Vec u ) out ( vec_new [u] )
    : ( Vec u ) dir ( vec_new [u] )
    : ~ String text ( string_new )
    ?? ( usda_write sc `textures/` ) { T t → { = text t } F e → { ^ @ !( Vec u ) String { F e } } }
    : ( Vec SideFile ) pics ( usda_pictures sc `textures/` )
    ( __store out dir ( string_from `scene.usda` ) ( string_bytes text ) )
    ~ p pics { ( __store out dir . p name ( slice_from_vec [u] . p bytes ) ) }
    : i n + 1 ( vec_len [SideFile] pics )
    : i at ( vec_len [u] out )
    : i size ( vec_len [u] dir )
    ? | > + at size 0xFFFFFFF0 > n 65534 { ^ @ !( Vec u ) String { F ( string_from `USD: the scene is too large for one usdz archive (4 GB)` ) } } {}
    ( vec_extend [u] out dir )
    ( bytes_push_u32_le out # u32 0x06054b50 )
    ( bytes_push_u32_le out # u32 0 )
    ( bytes_push_u16_le out # u16 n )
    ( bytes_push_u16_le out # u16 n )
    ( bytes_push_u32_le out # u32 size )
    ( bytes_push_u32_le out # u32 at )
    ( bytes_push_u16_le out # u16 0 )
    ^ @ !( Vec u ) String { T out }
}

@ __store ( Vec u ) out ( Vec u ) dir String name ( Slice u ) data → v {
    : i at ( vec_len [u] out )
    : i nl ( string_len name )
    : i size ( slice_len [u] data )
    : i crc ( crc32_slice data )
    // an extra field of any length moves the data to the next 64
    : i pad % - 64 % + + + at 30 nl 4 64 64
    ( bytes_push_u32_le out # u32 0x04034b50 )
    ( __zip_head out crc size nl + 4 pad )
    ( bytes_extend_slice out ( string_bytes name ) )
    ( bytes_push_u16_le out # u16 0x1986 )
    ( bytes_push_u16_le out # u16 pad )
    : ~ i k 0
    ~ < k pad { ( vec_push [u] out # u 0 ) = k + k 1 }
    ( bytes_extend_slice out data )
    ( bytes_push_u32_le dir # u32 0x02014b50 )
    ( bytes_push_u16_le dir # u16 10 )
    ( __zip_head dir crc size nl 0 )
    ( bytes_push_u16_le dir # u16 0 )
    ( bytes_push_u16_le dir # u16 0 )
    ( bytes_push_u16_le dir # u16 0 )
    ( bytes_push_u32_le dir # u32 0 )
    ( bytes_push_u32_le dir # u32 at )
    ( bytes_extend_slice dir ( string_bytes name ) )
}

// What the two heads of a file share: version, flags, stored, 1980, sums.
@ __zip_head ( Vec u ) o i crc i size i nl i extra → v {
    ( bytes_push_u16_le o # u16 10 )
    ( bytes_push_u16_le o # u16 0 )
    ( bytes_push_u16_le o # u16 0 )
    ( bytes_push_u16_le o # u16 0 )
    ( bytes_push_u16_le o # u16 33 )
    ( bytes_push_u32_le o # u32 crc )
    ( bytes_push_u32_le o # u32 size )
    ( bytes_push_u32_le o # u32 size )
    ( bytes_push_u16_le o # u16 nl )
    ( bytes_push_u16_le o # u16 extra )
}
