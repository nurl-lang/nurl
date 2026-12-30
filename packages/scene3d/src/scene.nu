// scene3d/scene.nu — a scene as data.
//
// A `Scene` is lists; everything in it names other things by their index in
// those lists, -1 for none. Lengths are metres, angles radians, colours linear
// light (Rec. 709). The frame is glTF's: right-handed, +Y up, a camera and a
// light look along their node's -Z.
//
//   : ~ Scene sc ( scene_new `yard` )
//   : i red ( scene_material sc ( material_new `red` ( rgb_hex 0xC03020 ) 0.0 0.5 ) )
//   : i ball ( scene_mesh sc ( mesh_of_part `ball` ( shape_sphere 1.0 48 ) red ) )
//   : i n ( scene_put sc `ball` ( mesh_at ball ) ( v3 0.0 1.0 0.0 ) )

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/image/src/core.nu`

// ── meshes ──

// What a morph target adds to a part's positions and normals, per vertex
// (`nrm` may be empty).
: Morph { String name ( Vec f32 ) pos ( Vec f32 ) nrm }

// Triangles of one material: `idx` holds three vertices each, counter-clockwise
// seen from the front. A list a part does not have is empty.
: Part {
    ( Vec f32 ) pos  // x y z
    ( Vec f32 ) nrm  // x y z, unit length
    ( Vec f32 ) tan  // x y z and the side (±1) of the third axis
    ( Vec f32 ) uv  // u v, v down
    ( Vec f32 ) uv1  // the second set
    ( Vec f32 ) col  // r g b a, times the material's base colour
    ( Vec u32 ) idx
    ( Vec i32 ) joints  // four a vertex, into the skin's joints
    ( Vec f32 ) weights  // four a vertex
    ( Vec Morph ) morphs
    i material
}

: Mesh { String name ( Vec Part ) parts ( Vec f ) weights }

@ part_new i material → Part {
    ^ @ Part {
        ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] )
        ( vec_new [u32] ) ( vec_new [i32] ) ( vec_new [f32] ) ( vec_new [Morph] ) material
    }
}

@ part_vertices Part p → i { ^ / ( vec_len [f32] . p pos ) 3 }

@ part_triangles Part p → i { ^ / ( vec_len [u32] . p idx ) 3 }

@ push3 ( Vec f32 ) v V3 p → v { ( vec_push [f32] v # f32 . p x ) ( vec_push [f32] v # f32 . p y ) ( vec_push [f32] v # f32 . p z ) }

@ push2 ( Vec f32 ) v f a f b → v { ( vec_push [f32] v # f32 a ) ( vec_push [f32] v # f32 b ) }

@ at3 ( Vec f32 ) v i k → V3 {
    ^ @ V3 { # f ( vec_at [f32] v * 3 k ) # f ( vec_at [f32] v + * 3 k 1 ) # f ( vec_at [f32] v + * 3 k 2 ) }
}

@ put3 ( Vec f32 ) v i k V3 p → v {
    ( vec_put [f32] v * 3 k # f32 . p x ) ( vec_put [f32] v + * 3 k 1 # f32 . p y ) ( vec_put [f32] v + * 3 k 2 # f32 . p z )
}

// The new vertex's number.
@ part_vertex inout Part p V3 at V3 normal f u f v → i {
    : i n ( part_vertices p )
    ( push3 . p pos at ) ( push3 . p nrm normal ) ( push2 . p uv u v )
    ^ n
}

@ part_tri inout Part p i a i b i c → v {
    ( vec_push [u32] . p idx # u32 a ) ( vec_push [u32] . p idx # u32 b ) ( vec_push [u32] . p idx # u32 c )
}

@ part_quad inout Part p i a i b i c i d → v { ( part_tri p a b c ) ( part_tri p a c d ) }

@ mesh_new s name → Mesh { ^ @ Mesh { ( string_from name ) ( vec_new [Part] ) ( vec_new [f] ) } }

@ mesh_of_part s name sink Part p i material → Mesh {
    : ~ Mesh m ( mesh_new name )
    : ~ Part q p
    = . q material material
    ( vec_push [Part] . m parts q )
    ^ m
}

@ part_box Part p → Box3 {
    : ~ Box3 b ( box3_none )
    : i n ( part_vertices p )
    : ~ i k 0
    ~ < k n { = b ( box3_grow b ( at3 . p pos k ) ) = k + k 1 }
    ^ b
}

@ mesh_box Mesh m → Box3 {
    : ~ Box3 b ( box3_none )
    ~ p . m parts { = b ( box3_join b ( part_box p ) ) }
    ^ b
}

// ── materials ──

// A texture's place in a material: which, by which set of coordinates, and how
// those are moved: scaled, turned by `rot`, then shifted.
: TexRef { i tex i set f su f sv f ou f ov f rot }

@ tex_none → TexRef { ^ @ TexRef { -1 0 1.0 1.0 0.0 0.0 0.0 } }

@ tex_ref i tex → TexRef { ^ @ TexRef { tex 0 1.0 1.0 0.0 0.0 0.0 } }

: | AlphaMode { Opaque Mask Blend }

// glTF 2.0's metallic-roughness material and its extensions. A number is the
// whole value where its texture is none, and a factor of the texture where not.
: Material {
    String name
    V3 base  // base colour
    f alpha
    TexRef base_tex  // rgb, sRGB; a: coverage
    f metallic
    f rough
    TexRef mr_tex  // g: roughness, b: metalness
    TexRef nrm_tex
    f nrm_scale
    TexRef occ_tex  // r; read by viewers that have no light transport
    V3 emit  // radiance, W/(sr·m²) by channel
    TexRef emit_tex
    AlphaMode mode
    f cutoff  // Mask: covered where alpha ≥ this
    b two_sided
    f ior
    f spec  // strength of the dielectric reflection
    V3 spec_tint
    f transmit  // share of light through the surface, as through glass
    TexRef transmit_tex
    b thin  // a film without an inside (a pane, a leaf): no refraction
    V3 absorb  // absorption inside, 1/m by channel
    f coat
    f coat_rough
    V3 sheen
    f sheen_rough
    f aniso  // -1 … 1, along the tangent
    f through  // share of the diffuse light that leaves on the other side
    V3 through_tint
    b unlit
}

@ material_new s name V3 base f metallic f rough → Material {
    ^ @ Material {
        ( string_from name ) base 1.0 ( tex_none ) metallic rough ( tex_none ) ( tex_none ) 1.0 ( tex_none )
        ( v3_zero ) ( tex_none ) @ AlphaMode { Opaque } 0.5 F 1.5 1.0 ( v3_all 1.0 ) 0.0 ( tex_none ) F ( v3_zero )
        0.0 0.0 ( v3_zero ) 0.5 0.0 0.0 ( v3_all 1.0 ) F
    }
}

// Clear glass of colour `tint` at one metre.
@ material_glass s name V3 tint f rough → Material {
    : ~ Material m ( material_new name ( v3_all 1.0 ) 0.0 rough )
    = . m transmit 1.0
    = . m absorb @ V3 { - 0.0 ( float_log ( f_max 1.0e-6 . tint x ) ) - 0.0 ( float_log ( f_max 1.0e-6 . tint y ) ) - 0.0 ( float_log ( f_max 1.0e-6 . tint z ) ) }
    ^ m
}

@ material_light s name V3 radiance → Material {
    : ~ Material m ( material_new name ( v3_zero ) 0.0 1.0 )
    = . m emit radiance
    ^ m
}

: | Wrap { Repeat Mirror Clamp }

// A picture and how it is read. `srgb`: its colours are sRGB, not numbers.
: Texture { String name Image img b srgb Wrap wrap_u Wrap wrap_v b nearest }

@ texture_new s name sink Image img b srgb → Texture {
    ^ @ Texture { ( string_from name ) img srgb @ Wrap { Repeat } @ Wrap { Repeat } F }
}

// ── cameras and lights ──

: Camera {
    String name
    f yfov  // vertical angle of view
    f aspect  // width / height; 0: the picture's own
    f near
    f far  // 0: none
    f half_height  // > 0: orthographic, half the height it sees
    f lens  // radius of the aperture, m; 0: everything is sharp
    f focus  // distance to what is sharp
    i blades  // of the aperture; 0: round
}

@ camera_new s name f yfov → Camera { ^ @ Camera { ( string_from name ) yfov 0.0 0.1 0.0 0.0 0.0 10.0 0 } }

// Sun: from a direction, `power` in lux (W/m² by channel), `size` its angular
// radius. Point and Spot: `power` in candela, `size` the radius of the ball it
// comes from. Quad: a rectangle w × h, `power` its radiance.
: | LightKind { Sun Point Spot Quad }

: Light { String name LightKind kind V3 color f power f size f inner f outer f w f h }

@ light_new s name LightKind kind V3 color f power → Light {
    ^ @ Light { ( string_from name ) kind color power 0.0 0.0 0.7853981633974483 1.0 1.0 }
}

// ── nodes ──

// `m` is what the node is placed by. While `trs`, it is made of t, r and s,
// which animations change.
: SceneNode {
    String name
    i parent
    V3 t
    Quat r
    V3 s
    b trs
    Aff m
    i mesh
    i skin
    i camera
    i light
    i splats
    i volume
    ( Vec f ) weights  // of the mesh's morph targets; empty: the mesh's own
    b hidden
}

// What a node shows.
: What { i mesh i skin i camera i light i splats i volume }

@ nothing → What { ^ @ What { -1 -1 -1 -1 -1 -1 } }

@ mesh_at i k → What { : ~ What w ( nothing ) = . w mesh k ^ w }

@ camera_at i k → What { : ~ What w ( nothing ) = . w camera k ^ w }

@ light_at i k → What { : ~ What w ( nothing ) = . w light k ^ w }

@ splats_at i k → What { : ~ What w ( nothing ) = . w splats k ^ w }

@ volume_at i k → What { : ~ What w ( nothing ) = . w volume k ^ w }

@ scene_node_new s name i parent What w → SceneNode {
    ^ @ SceneNode { ( string_from name ) parent ( v3_zero ) ( quat_one ) ( v3_all 1.0 ) T ( aff_one ) . w mesh . w skin . w camera . w light . w splats . w volume ( vec_new [f] ) F }
}

// One mesh in many places: a forest, a crowd. Twelve numbers a place, the
// columns of its transform, under the node `parent` (-1: the world).
// They may lean in the wind: `give` is how far, in metres a metre of height when it blows
// at 10 m/s; `root` the height each stands at, one number a place (empty: its own). `moves`: the places are
// read again for every picture, as for sparks and snow; a forest is read once.
: Scatter { String name i mesh i parent ( Vec f32 ) at f give ( Vec f32 ) root b moves }

@ scatter_new s name i mesh → Scatter { ^ @ Scatter { ( string_from name ) mesh -1 ( vec_new [f32] ) 0.0 ( vec_new [f32] ) F } }

@ scatter_push inout Scatter s Aff m → v { ( push3 . s at . m x ) ( push3 . s at . m y ) ( push3 . s at . m z ) ( push3 . s at . m t ) }

@ scatter_len Scatter s → i { ^ / ( vec_len [f32] . s at ) 12 }

@ scatter_at Scatter s i k → Aff {
    ^ @ Aff { ( at3 . s at * 4 k ) ( at3 . s at + * 4 k 1 ) ( at3 . s at + * 4 k 2 ) ( at3 . s at + * 4 k 3 ) }
}

// The joints are nodes; `bind` has twelve numbers for each: from the mesh's
// frame to the joint's as they were when they were tied together.
: Skin { String name ( Vec i ) joints ( Vec f32 ) bind i root }

// ── animation ──

: | Moves { Place Turn Size Shape }

: | Between { Step Linear Cubic }

// What one node does over time: `values` has a key's numbers (3, 4, 3 or as many
// as there are targets) one after the other; Cubic has three times as many, the
// tangent in, the value, the tangent out.
: Motion { i node Moves what Between how ( Vec f ) times ( Vec f ) values }

// `loops`: it begins again where it ends, when all are played (`pose_all`).
: Anim { String name ( Vec Motion ) motions b loops }

// ── splats and volumes ──

// 3-D Gaussians. Sizes are standard deviations in metres, rotations x y z w,
// `sh` 3·(degree + 1)² coefficients each, all of red's basis functions first
// interleaved by colour: r g b of function 0, r g b of function 1, ….
: Splats { String name i degree ( Vec f32 ) pos ( Vec f32 ) size ( Vec f32 ) rot ( Vec f32 ) alpha ( Vec f32 ) sh }

@ splats_count Splats s → i { ^ / ( vec_len [f32] . s pos ) 3 }

// A box of numbers: density, and temperature where there is fire. `nx` runs
// fastest. The box is `size` metres, from the node's origin.
: Volume {
    String name
    i nx
    i ny
    i nz
    V3 size
    ( Vec f32 ) density
    ( Vec f32 ) heat  // kelvin; empty: none
    V3 scatter  // 1/m by channel at density 1
    V3 absorb
    f forward  // -1 … 1: which way it scatters
    f glow  // radiance of the heat, times
}

// ── ground and water ──

// Land as heights over a level grid: nx × nz of them, `cell` metres apart, the first
// at (x0, z0), x running fastest. `water` is the height of a water surface at the
// same places, dry where it lies under the ground (empty: no water at all).
// `kinds` has a byte for each of the four materials of `layers` at each place: how
// much of it is there.
: Ground {
    String name
    i nx
    i nz
    f cell
    f x0
    f z0
    ( Vec f32 ) height
    ( Vec f32 ) water
    ( Vec u ) kinds
    ( Vec i ) layers
    f bumps  // height of the small unevenness between grid places, m
    Water wet
}

// How water looks: what a metre of it takes from the light, how high its waves are
// (m), how long the longest, and the time they are drawn at.
: Water { V3 absorb V3 murk f wave f length f time V2 wind }

@ water_new → Water { ^ @ Water { ( v3 0.35 0.09 0.06 ) ( v3 0.004 0.012 0.012 ) 0.05 6.0 0.0 ( v2 1.0 0.3 ) } }

@ ground_new s name i nx i nz f cell → Ground {
    ^ @ Ground {
        ( string_from name ) nx nz cell * -0.5 * cell # f - nx 1 * -0.5 * cell # f - nz 1
        ( vec_zeroed [f32] * nx nz ) ( vec_new [f32] ) ( vec_new [u] ) ( vec_new [i] ) 0.0 ( water_new )
    }
}

// The height at a place, between the grid's; the edge goes on for ever.
@ ground_at Ground g f x f z → f {
    : f u ( f_clamp / - x . g x0 . g cell 0.0 - # f . g nx 1.000001 )
    : f v ( f_clamp / - z . g z0 . g cell 0.0 - # f . g nz 1.000001 )
    : i ix # i u
    : i iz # i v
    : f fx - u # f ix
    : f fz - v # f iz
    : i k + * iz . g nx ix
    : ( Slice f32 ) h ( slice_from_vec [f32] . g height )
    : f a ( f_lerp # f ( slice_at [f32] h k ) # f ( slice_at [f32] h + k 1 ) fx )
    : f b ( f_lerp # f ( slice_at [f32] h + k . g nx ) # f ( slice_at [f32] h + + k . g nx 1 ) fx )
    ^ ( f_lerp a b fz )
}

@ ground_normal Ground g f x f z → V3 {
    : f e . g cell
    ^ ( v3_unit @ V3 { - ( ground_at g - x e z ) ( ground_at g + x e z ) * 2.0 e - ( ground_at g x - z e ) ( ground_at g x + z e ) } )
}

// ── the sky ──

// What is behind everything. A picture is equirectangular, r g b linear light;
// else the sky is computed from the sun where `sun_up`, else it is `color`.
: Sky {
    V3 color
    i w
    i h
    ( Vec f32 ) picture
    f turn  // about +Y
    f gain
    b physical  // a clear sky with the sun at `sun`
    V3 sun  // towards it
    f haze  // 1: none, 10: thick
    f sun_gain  // 1: ours; less for a moon in its place
    Clouds clouds
    Mist mist
    f stars  // 1: as bright as they are
    f aurora  // 1: a strong one
    f aurora_time  // s
    V2 wind  // m/s along x and z, and
    f wind_time  // the moment things lean at
}

// A layer of clouds between two heights over y = 0. They drift by `move`, which a
// film changes with time.
: Clouds {
    f cover  // 0: none, 1: closed
    f base
    f top
    f density  // extinction where they are thick, 1/m
    f size  // of the largest shapes, m
    V3 move
    i seed
}

@ clouds_none → Clouds { ^ @ Clouds { 0.0 1200.0 3000.0 0.03 6000.0 ( v3_zero ) 1 } }

// Water in the air, thinning upwards: `density` (extinction, 1/m) at the height
// `base`, an e-th of it `depth` metres higher.
: Mist { f density f base f depth V3 color f forward }

@ mist_none → Mist { ^ @ Mist { 0.0 0.0 50.0 ( v3_all 0.95 ) 0.5 } }

@ sky_color V3 c → Sky { ^ @ Sky { c 0 0 ( vec_new [f32] ) 0.0 1.0 F ( v3 0.0 1.0 0.0 ) 2.0 1.0 ( clouds_none ) ( mist_none ) 1.0 0.0 0.0 ( v2 0.0 0.0 ) 0.0 } }

@ sky_physical V3 sun f haze → Sky { ^ @ Sky { ( v3_zero ) 0 0 ( vec_new [f32] ) 0.0 1.0 T ( v3_unit sun ) haze 1.0 ( clouds_none ) ( mist_none ) 1.0 0.0 0.0 ( v2 0.0 0.0 ) 0.0 } }

// ── the scene ──

: Scene {
    String name
    ( Vec Mesh ) meshes
    ( Vec Material ) materials
    ( Vec Texture ) textures
    ( Vec SceneNode ) nodes
    ( Vec Scatter ) scatters
    ( Vec Camera ) cameras
    ( Vec Light ) lights
    ( Vec Skin ) skins
    ( Vec Anim ) anims
    ( Vec Splats ) splats
    ( Vec Volume ) volumes
    ( Vec Ground ) grounds
    Sky sky
}

@ scene_new s name → Scene {
    ^ @ Scene {
        ( string_from name ) ( vec_new [Mesh] ) ( vec_new [Material] ) ( vec_new [Texture] ) ( vec_new [SceneNode] ) ( vec_new [Scatter] )
        ( vec_new [Camera] ) ( vec_new [Light] ) ( vec_new [Skin] ) ( vec_new [Anim] ) ( vec_new [Splats] ) ( vec_new [Volume] ) ( vec_new [Ground] )
        ( sky_color ( v3_zero ) )
    }
}

// Each puts something into the scene and gives its number.
@ scene_mesh inout Scene sc sink Mesh x → i { ( vec_push [Mesh] . sc meshes x ) ^ - ( vec_len [Mesh] . sc meshes ) 1 }

@ scene_material inout Scene sc sink Material x → i { ( vec_push [Material] . sc materials x ) ^ - ( vec_len [Material] . sc materials ) 1 }

@ scene_texture inout Scene sc sink Texture x → i { ( vec_push [Texture] . sc textures x ) ^ - ( vec_len [Texture] . sc textures ) 1 }

@ scene_camera inout Scene sc sink Camera x → i { ( vec_push [Camera] . sc cameras x ) ^ - ( vec_len [Camera] . sc cameras ) 1 }

@ scene_light inout Scene sc sink Light x → i { ( vec_push [Light] . sc lights x ) ^ - ( vec_len [Light] . sc lights ) 1 }

@ scene_scatter inout Scene sc sink Scatter x → i { ( vec_push [Scatter] . sc scatters x ) ^ - ( vec_len [Scatter] . sc scatters ) 1 }

@ scene_skin inout Scene sc sink Skin x → i { ( vec_push [Skin] . sc skins x ) ^ - ( vec_len [Skin] . sc skins ) 1 }

@ scene_anim inout Scene sc sink Anim x → i { ( vec_push [Anim] . sc anims x ) ^ - ( vec_len [Anim] . sc anims ) 1 }

@ scene_splats inout Scene sc sink Splats x → i { ( vec_push [Splats] . sc splats x ) ^ - ( vec_len [Splats] . sc splats ) 1 }

@ scene_volume inout Scene sc sink Volume x → i { ( vec_push [Volume] . sc volumes x ) ^ - ( vec_len [Volume] . sc volumes ) 1 }

@ scene_ground inout Scene sc sink Ground x → i { ( vec_push [Ground] . sc grounds x ) ^ - ( vec_len [Ground] . sc grounds ) 1 }

@ scene_node inout Scene sc sink SceneNode x → i { ( vec_push [SceneNode] . sc nodes x ) ^ - ( vec_len [SceneNode] . sc nodes ) 1 }

// Something at a place in the world.
@ scene_put inout Scene sc s name What w V3 at → i {
    : ~ SceneNode n ( scene_node_new name -1 w )
    = . n t at
    ^ ( scene_node sc n )
}

@ scene_put_as inout Scene sc s name What w Aff m → i {
    : ~ SceneNode n ( scene_node_new name -1 w )
    = . n m m
    = . n trs F
    ^ ( scene_node sc n )
}

// Node k to where m puts it.
@ scene_place inout Scene sc i k Aff m → v {
    : ~ SceneNode n ( mem_dup ( vec_at [SceneNode] . sc nodes k ) )
    = . n trs F
    = . n m m
    ( vec_put [SceneNode] . sc nodes k n )
}

// Node k (a camera, a lamp) to `from`, looking at `to`.
@ scene_aim inout Scene sc i k V3 from V3 to → v { ( scene_place sc k ( aff_look from to @ V3 { 0.0 1.0 0.0 } ) ) }

// The camera of node k: its angle of view, its aperture and what is sharp.
@ scene_lens inout Scene sc i k f yfov f lens f focus → v {
    : i c . ( vec_at [SceneNode] . sc nodes k ) camera
    ? < c 0 { ^ } {}
    : ~ Camera x ( mem_dup ( vec_at [Camera] . sc cameras c ) )
    = . x yfov yfov
    = . x lens lens
    = . x focus focus
    ( vec_put [Camera] . sc cameras c x )
}

// The first of that name, -1 for none.
@ scene_find Scene sc s name → i {
    : ~ i k 0
    ~ < k ( vec_len [SceneNode] . sc nodes ) {
        ? != 0 ( nurl_str_eq ( string_data . ( vec_at [SceneNode] . sc nodes k ) name ) name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ node_local SceneNode n → Aff { ^ ? . n trs ( aff_trs . n t . n r . n s ) . n m }
