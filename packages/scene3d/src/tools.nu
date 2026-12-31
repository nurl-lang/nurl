// scene3d/tools.nu — what a mesh lacks, made: normals, tangents, finer
// triangles, faces out of polygons.

$ `stdlib/core/vec.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/floatbits.nu`
$ `scene.nu`
$ `polygon.nu`

@ __ix ( Vec u32 ) v i k → i { ^ # i ( vec_at [u32] v k ) }

// Smooth normals, each face weighted by its angle at the vertex; vertices at
// one place share theirs, so that a seam in the texture does not show.
@ part_make_normals inout Part p → v {
    : i n ( part_vertices p )
    : i nt ( part_triangles p )
    : ( Vec V3 ) acc ( vec_zeroed [V3] n )
    : ( Vec i ) rep ( part_same_places p )
    : ~ i t 0
    ~ < t nt {
        : i a ( __ix . p idx * 3 t )
        : i b ( __ix . p idx + * 3 t 1 )
        : i c ( __ix . p idx + * 3 t 2 )
        ? & & < a n < b n < c n {
            : V3 pa ( at3 . p pos a )
            : V3 pb ( at3 . p pos b )
            : V3 pc ( at3 . p pos c )
            : V3 fn ( v3_unit_or ( v3_cross ( v3_sub pb pa ) ( v3_sub pc pa ) ) ( v3_zero ) )
            ( __add_angle acc ( vec_at [i] rep a ) fn pa pb pc )
            ( __add_angle acc ( vec_at [i] rep b ) fn pb pc pa )
            ( __add_angle acc ( vec_at [i] rep c ) fn pc pa pb )
        } {}
        = t + t 1
    }
    ( vec_clear [f32] . p nrm )
    : ~ i k 0
    ~ < k n { ( push3 . p nrm ( v3_unit ( vec_at [V3] acc ( vec_at [i] rep k ) ) ) ) = k + k 1 }
}

@ __add_angle ( Vec V3 ) acc i at V3 fn V3 p V3 q V3 r → v {
    : V3 e ( v3_unit_or ( v3_sub q p ) ( v3_zero ) )
    : V3 g ( v3_unit_or ( v3_sub r p ) ( v3_zero ) )
    : f d ( f_clamp ( v3_dot e g ) -1.0 1.0 )
    : f an ( float_atan2 ( float_sqrt ( f_max 0.0 - 1.0 * d d ) ) d )
    ( vec_put [V3] acc at ( v3_mad ( vec_at [V3] acc at ) fn an ) )
}

// For each vertex the first one at the very same place.
@ part_same_places Part p → ( Vec i ) {
    : i n ( part_vertices p )
    : ~ i cap 16
    ~ < cap * 2 n { = cap * cap 2 }
    : ( Vec i ) slot ( vec_zeroed [i] cap )
    : ~ ( Vec i ) rep ( vec_with_cap [i] n )
    : ( Slice f32 ) v ( slice_from_vec [f32] . p pos )
    : ~ i k 0
    ~ < k n {
        // (-0 and 0 are one place)
        : f x + 0.0 # f ( slice_at [f32] v * 3 k )
        : f y + 0.0 # f ( slice_at [f32] v + * 3 k 1 )
        : f z + 0.0 # f ( slice_at [f32] v + * 3 k 2 )
        : ~ i h & ( hash3 0 ( f64_to_bits x ) ( f64_to_bits y ) ( f64_to_bits z ) ) - cap 1
        : ~ i found -1
        ~ & < found 0 != 0 ( vec_at [i] slot h ) {
            : i o - ( vec_at [i] slot h ) 1
            ? & & == x # f ( slice_at [f32] v * 3 o ) == y # f ( slice_at [f32] v + * 3 o 1 ) == z # f ( slice_at [f32] v + * 3 o 2 ) { = found o } { = h & + h 1 - cap 1 }
        }
        ? < found 0 { ( vec_put [i] slot h + k 1 ) = found k } {}
        ( vec_push [i] rep found )
        = k + k 1
    }
    ^ rep
}

// Every face with three vertices and a normal of its own: flat shading.
@ part_flat Part p → Part {
    : ~ Part q ( part_new . p material )
    : i nt ( part_triangles p )
    : i n ( part_vertices p )
    : b uv == ( vec_len [f32] . p uv ) * 2 n
    : b col == ( vec_len [f32] . p col ) * 4 n
    : ~ i t 0
    ~ < t nt {
        : V3 a ( at3 . p pos ( __ix . p idx * 3 t ) )
        : V3 b ( at3 . p pos ( __ix . p idx + * 3 t 1 ) )
        : V3 c ( at3 . p pos ( __ix . p idx + * 3 t 2 ) )
        : V3 fn ( v3_unit ( v3_cross ( v3_sub b a ) ( v3_sub c a ) ) )
        : ~ i k 0
        ~ < k 3 {
            : i v ( __ix . p idx + * 3 t k )
            ( push3 . q pos ( at3 . p pos v ) )
            ( push3 . q nrm fn )
            ? uv { ( vec_push [f32] . q uv ( vec_at [f32] . p uv * 2 v ) ) ( vec_push [f32] . q uv ( vec_at [f32] . p uv + * 2 v 1 ) ) } {}
            ? col { : ~ i c4 0 ~ < c4 4 { ( vec_push [f32] . q col ( vec_at [f32] . p col + * 4 v c4 ) ) = c4 + c4 1 } } {}
            ( vec_push [u32] . q idx # u32 + * 3 t k )
            = k + k 1
        }
        = t + t 1
    }
    ^ q
}

// Tangents along u, for normal maps; the part has normals and uv.
@ part_make_tangents inout Part p → v {
    : i n ( part_vertices p )
    ? & == ( vec_len [f32] . p uv ) * 2 n == ( vec_len [f32] . p nrm ) * 3 n {} { ^ }
    : ( Vec V3 ) tu ( vec_zeroed [V3] n )
    : ( Vec V3 ) tv ( vec_zeroed [V3] n )
    : i nt ( part_triangles p )
    : ~ i t 0
    ~ < t nt {
        : i a ( __ix . p idx * 3 t )
        : i b ( __ix . p idx + * 3 t 1 )
        : i c ( __ix . p idx + * 3 t 2 )
        ? & & < a n < b n < c n {
            : V3 e1 ( v3_sub ( at3 . p pos b ) ( at3 . p pos a ) )
            : V3 e2 ( v3_sub ( at3 . p pos c ) ( at3 . p pos a ) )
            : f ua # f ( vec_at [f32] . p uv * 2 a )
            : f va # f ( vec_at [f32] . p uv + * 2 a 1 )
            : f u1 - # f ( vec_at [f32] . p uv * 2 b ) ua
            : f v1 - # f ( vec_at [f32] . p uv + * 2 b 1 ) va
            : f u2 - # f ( vec_at [f32] . p uv * 2 c ) ua
            : f v2 - # f ( vec_at [f32] . p uv + * 2 c 1 ) va
            : f d - * u1 v2 * u2 v1
            ? != d 0.0 {
                : f s ? < d 0.0 -1.0 1.0
                : V3 x ( v3_scale ( v3_sub ( v3_scale e1 v2 ) ( v3_scale e2 v1 ) ) s )
                : V3 y ( v3_scale ( v3_sub ( v3_scale e2 u1 ) ( v3_scale e1 u2 ) ) s )
                : ~ i k 0
                ~ < k 3 {
                    : i v ( __ix . p idx + * 3 t k )
                    ( vec_put [V3] tu v ( v3_add ( vec_at [V3] tu v ) x ) )
                    ( vec_put [V3] tv v ( v3_add ( vec_at [V3] tv v ) y ) )
                    = k + k 1
                }
            } {}
        } {}
        = t + t 1
    }
    ( vec_clear [f32] . p tan )
    : ~ i k 0
    ~ < k n {
        : V3 nr ( at3 . p nrm k )
        : V3 x0 ( vec_at [V3] tu k )
        : V3 x ( v3_unit_or ( v3_mad x0 nr - 0.0 ( v3_dot x0 nr ) ) ( v3_basis_x nr ) )
        ( push3 . p tan x )
        // (v runs down in the picture: the third axis points up in it)
        ( vec_push [f32] . p tan # f32 ? > ( v3_dot ( v3_cross nr x ) ( vec_at [V3] tv k ) ) 0.0 -1.0 1.0 )
        = k + k 1
    }
}

@ __pair_eq i a i b → b { ^ == a b }

// Each triangle cut in four, in the middle of its sides; the surface stays.
@ part_split4 Part p → Part {
    : ~ Part q ( part_new . p material )
    : i n ( part_vertices p )
    : i nt ( part_triangles p )
    ( vec_extend [f32] . q pos . p pos )
    : b nrm == ( vec_len [f32] . p nrm ) * 3 n
    : b uv == ( vec_len [f32] . p uv ) * 2 n
    : b col == ( vec_len [f32] . p col ) * 4 n
    ? == ( vec_len [f32] . p uv1 ) * 2 n { ( vec_extend [f32] . q uv1 . p uv1 ) } {}
    ? == ( vec_len [f32] . p tan ) * 4 n { ( vec_extend [f32] . q tan . p tan ) } {}
    ? & == ( vec_len [i32] . p joints ) * 4 n == ( vec_len [f32] . p weights ) * 4 n {
        ( vec_extend [i32] . q joints . p joints )
        ( vec_extend [f32] . q weights . p weights )
    } {}
    = . q morphs ( mem_dup . p morphs )
    ? nrm { ( vec_extend [f32] . q nrm . p nrm ) } {}
    ? uv { ( vec_extend [f32] . q uv . p uv ) } {}
    ? col { ( vec_extend [f32] . q col . p col ) } {}
    : ~ ( HashMap i i ) mids ( map_new [i i] )
    : ~ i t 0
    ~ < t nt {
        : i a ( __ix . p idx * 3 t )
        : i b ( __ix . p idx + * 3 t 1 )
        : i c ( __ix . p idx + * 3 t 2 )
        : i ab ( __mid q mids a b nrm uv col )
        : i bc ( __mid q mids b c nrm uv col )
        : i ca ( __mid q mids c a nrm uv col )
        ( part_tri q a ab ca ) ( part_tri q ab b bc ) ( part_tri q ca bc c ) ( part_tri q ab bc ca )
        = t + t 1
    }
    ^ q
}

@ __mid inout Part q inout ( HashMap i i ) mids i a i b b nrm b uv b col → i {
    : i key ? < a b + << a 32 b + << b 32 a
    ?? ( map_get [i i] mids key \ i x → i { ^ ( hash_mix x ) } \ i x i y → b { ^ == x y } ) { T v → { ^ v } F → {} }
    : i v ( part_vertices q )
    ( push3 . q pos ( v3_lerp ( at3 . q pos a ) ( at3 . q pos b ) 0.5 ) )
    ? nrm { ( push3 . q nrm ( v3_unit ( v3_add ( at3 . q nrm a ) ( at3 . q nrm b ) ) ) ) } {}
    ? uv { ( __avg . q uv 2 a b ) } {}
    ? col { ( __avg . q col 4 a b ) } {}
    // (what a list has for every vertex so far it gets for this one, too)
    ? & > v 0 == ( vec_len [f32] . q uv1 ) * 2 v { ( __avg . q uv1 2 a b ) } {}
    ? & > v 0 == ( vec_len [f32] . q tan ) * 4 v {
        : V3 ta @ V3 { # f ( vec_at [f32] . q tan * 4 a ) # f ( vec_at [f32] . q tan + * 4 a 1 ) # f ( vec_at [f32] . q tan + * 4 a 2 ) }
        : V3 tb @ V3 { # f ( vec_at [f32] . q tan * 4 b ) # f ( vec_at [f32] . q tan + * 4 b 1 ) # f ( vec_at [f32] . q tan + * 4 b 2 ) }
        ( push3 . q tan ( v3_unit_or ( v3_add ta tb ) ta ) )
        ( vec_push [f32] . q tan ( vec_at [f32] . q tan + * 4 a 3 ) )
    } {}
    ? & > v 0 == ( vec_len [i32] . q joints ) * 4 v { ( __mid_joints q a b ) } {}
    ~ m . q morphs {
        ? == ( vec_len [f32] . m pos ) * 3 v { ( __avg . m pos 3 a b ) } {}
        ? == ( vec_len [f32] . m nrm ) * 3 v { ( __avg . m nrm 3 a b ) } {}
    }
    : ?i _o ( map_set [i i] mids key v \ i x → i { ^ ( hash_mix x ) } \ i x i y → b { ^ == x y } )
    ^ v
}

// The joints of a vertex between two: half the weights of each, the four heaviest.
@ __mid_joints inout Part q i a i b → v {
    : [i js [i | 0 0 0 0 0 0 0 0]
    : [f ws [f | 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0]
    : ~ i n 0
    : ~ f all 0.0
    : ~ i k 0
    ~ < k 8 {
        : i at + * 4 ? < k 4 a b % k 4
        : i j # i ( vec_at [i32] . q joints at )
        : f w * 0.5 # f ( vec_at [f32] . q weights at )
        : ~ i seen 0
        ~ & < seen n != . js seen j { = seen + seen 1 }
        ? & == seen n != w 0.0 { = . js n j = n + n 1 } {}
        ? < seen n { = . ws seen + . ws seen w = all + all w } {}
        = k + k 1
    }
    : ~ f kept 0.0
    : i first ( vec_len [f32] . q weights )
    = k 0
    ~ < k 4 {
        : ~ i top 0
        : ~ i j 1
        ~ < j 8 { ? > . ws j . ws top { = top j } {} = j + j 1 }
        ( vec_push [i32] . q joints # i32 . js top )
        ( vec_push [f32] . q weights # f32 . ws top )
        = kept + kept . ws top
        = . ws top 0.0
        = k + k 1
    }
    ? & > kept 0.0 < kept all {
        = k 0
        ~ < k 4 { ( vec_put [f32] . q weights + first k # f32 / * all # f ( vec_at [f32] . q weights + first k ) kept ) = k + k 1 }
    } {}
}

@ __avg ( Vec f32 ) v i w i a i b → v {
    : ~ i c 0
    ~ < c w { ( vec_push [f32] v # f32 * 0.5 + # f ( vec_at [f32] v + * w a c ) # f ( vec_at [f32] v + * w b c ) ) = c + c 1 }
}

// Makes `v` w numbers for each of n vertices: `fill` where it has none yet.
@ __filled ( Vec f32 ) v i w i n f fill → v { ~ < ( vec_len [f32] v ) * w n { ( vec_push [f32] v # f32 fill ) } }

// b's triangles added to a's, moved by m. What only one of the two has the other gets:
// normals of its own shape, white, texture coordinates 0, no joints. Tangents stay where
// both have them; b's morph targets are not taken.
@ part_join inout Part a Part b0 Aff m → v {
    : i base ( part_vertices a )
    : i n ( part_vertices b0 )
    ? == n 0 { ^ } {}
    : ~ Part b ( mem_dup b0 )
    : b flip < ( aff_det m ) 0.0
    : b nrm | & > base 0 == ( vec_len [f32] . a nrm ) * 3 base == ( vec_len [f32] . b nrm ) * 3 n
    ? nrm {
        ? != ( vec_len [f32] . b nrm ) * 3 n { ( part_make_normals b ) } {}
        ? & > base 0 != ( vec_len [f32] . a nrm ) * 3 base { ( part_make_normals a ) } {}
    } {}
    : b tan & | == base 0 == ( vec_len [f32] . a tan ) * 4 base == ( vec_len [f32] . b tan ) * 4 n
    ? tan {} { ( vec_clear [f32] . a tan ) }
    : i all + base n
    : ~ i k 0
    ~ < k n { ( push3 . a pos ( aff_point m ( at3 . b pos k ) ) ) = k + k 1 }
    ? nrm { = k 0 ~ < k n { ( push3 . a nrm ( aff_normal m ( at3 . b nrm k ) ) ) = k + k 1 } } {}
    ? tan {
        = k 0
        ~ < k n {
            : V3 t0 @ V3 { # f ( vec_at [f32] . b tan * 4 k ) # f ( vec_at [f32] . b tan + * 4 k 1 ) # f ( vec_at [f32] . b tan + * 4 k 2 ) }
            ( push3 . a tan ( v3_unit_or ( aff_dir m t0 ) t0 ) )
            : f side # f ( vec_at [f32] . b tan + * 4 k 3 )
            ( vec_push [f32] . a tan # f32 ? flip - 0.0 side side )
            = k + k 1
        }
    } {}
    ( __join_list . a uv . b uv 2 base n 0.0 )
    ( __join_list . a uv1 . b uv1 2 base n 0.0 )
    ( __join_list . a col . b col 4 base n 1.0 )
    ? | > ( vec_len [i32] . a joints ) 0 > ( vec_len [i32] . b joints ) 0 {
        ( __join_list . a weights . b weights 4 base n 0.0 )
        ~ < ( vec_len [i32] . a joints ) * 4 base { ( vec_push [i32] . a joints # i32 0 ) }
        ? == ( vec_len [i32] . b joints ) * 4 n { ( vec_extend [i32] . a joints . b joints ) } {}
        ~ < ( vec_len [i32] . a joints ) * 4 all { ( vec_push [i32] . a joints # i32 0 ) }
    } {}
    ~ mo . a morphs {
        ( __filled . mo pos 3 all 0.0 )
        ? > ( vec_len [f32] . mo nrm ) 0 { ( __filled . mo nrm 3 all 0.0 ) } {}
    }
    = k 0
    ~ < k ( part_triangles b ) {
        : i x + base ( __ix . b idx * 3 k )
        : i y + base ( __ix . b idx + * 3 k 1 )
        : i z + base ( __ix . b idx + * 3 k 2 )
        ? flip { ( part_tri a x z y ) } { ( part_tri a x y z ) }
        = k + k 1
    }
}

@ __join_list ( Vec f32 ) a ( Vec f32 ) b i w i base i n f fill → v {
    : b more == ( vec_len [f32] b ) * w n
    ? | more > ( vec_len [f32] a ) 0 {} { ^ }
    ( __filled a w base fill )
    ? more { ( vec_extend [f32] a b ) } {}
    ( __filled a w + base n fill )
}

// Everything in `m` into `sc`, its nodes that have no parent under `under` (-1: they
// stay on their own). m's sky is left out.
@ scene_merge inout Scene sc Scene m i under → v {
    : i me ( vec_len [Mesh] . sc meshes )
    : i ma ( vec_len [Material] . sc materials )
    : i tx ( vec_len [Texture] . sc textures )
    : i nd ( vec_len [SceneNode] . sc nodes )
    : i ca ( vec_len [Camera] . sc cameras )
    : i li ( vec_len [Light] . sc lights )
    : i sk ( vec_len [Skin] . sc skins )
    : i sp ( vec_len [Splats] . sc splats )
    : i vo ( vec_len [Volume] . sc volumes )
    ~ x . m textures { ( vec_push [Texture] . sc textures ( mem_dup x ) ) }
    ~ x . m materials {
        : ~ Material y ( mem_dup x )
        = . . y base_tex tex ( __moved . . y base_tex tex tx )
        = . . y mr_tex tex ( __moved . . y mr_tex tex tx )
        = . . y nrm_tex tex ( __moved . . y nrm_tex tex tx )
        = . . y occ_tex tex ( __moved . . y occ_tex tex tx )
        = . . y emit_tex tex ( __moved . . y emit_tex tex tx )
        = . . y transmit_tex tex ( __moved . . y transmit_tex tex tx )
        ( vec_push [Material] . sc materials y )
    }
    ~ x . m meshes {
        : ~ Mesh y ( mesh_new ( string_data . x name ) )
        ( vec_extend [f] . y weights . x weights )
        ~ p . x parts {
            : ~ Part q ( mem_dup p )
            = . q material ( __moved . q material ma )
            ( vec_push [Part] . y parts q )
        }
        ( vec_push [Mesh] . sc meshes y )
    }
    ~ x . m cameras { ( vec_push [Camera] . sc cameras ( mem_dup x ) ) }
    ~ x . m lights { ( vec_push [Light] . sc lights ( mem_dup x ) ) }
    ~ x . m splats { ( vec_push [Splats] . sc splats ( mem_dup x ) ) }
    ~ x . m volumes { ( vec_push [Volume] . sc volumes ( mem_dup x ) ) }
    ~ x . m grounds {
        : ~ Ground y ( mem_dup x )
        : ( Vec i ) ls ( vec_new [i] )
        ~ l . x layers { ( vec_push [i] ls ( __moved l ma ) ) }
        = . y layers ls
        ( vec_push [Ground] . sc grounds y )
    }
    ~ x . m nodes {
        : ~ SceneNode y ( mem_dup x )
        = . y parent ? < . x parent 0 under + . x parent nd
        = . y mesh ( __moved . x mesh me )
        = . y skin ( __moved . x skin sk )
        = . y camera ( __moved . x camera ca )
        = . y light ( __moved . x light li )
        = . y splats ( __moved . x splats sp )
        = . y volume ( __moved . x volume vo )
        ( vec_push [SceneNode] . sc nodes y )
    }
    ~ x . m skins {
        : ~ Skin y ( mem_dup x )
        : ( Vec i ) js ( vec_new [i] )
        ~ j . x joints { ( vec_push [i] js ( __moved j nd ) ) }
        = . y joints js
        = . y root ( __moved . x root nd )
        ( vec_push [Skin] . sc skins y )
    }
    ~ x . m scatters {
        : ~ Scatter y ( mem_dup x )
        = . y mesh ( __moved . x mesh me )
        = . y parent ? < . x parent 0 under + . x parent nd
        ( vec_push [Scatter] . sc scatters y )
    }
    ~ x . m anims {
        : ~ Anim y @ Anim { ( string_clone . x name ) ( vec_new [Motion] ) . x loops }
        ~ mo . x motions {
            : ~ Motion z ( mem_dup mo )
            = . z node ( __moved . mo node nd )
            ( vec_push [Motion] . y motions z )
        }
        ( vec_push [Anim] . sc anims y )
    }
}

@ __moved i k i by → i { ^ ? < k 0 k + k by }

// Why a renderer or a writer cannot take the scene ("" when it can): a number
// that names nothing, a list of the wrong length.
@ scene_problem Scene sc → String {
    : i nm ( vec_len [Mesh] . sc meshes )
    : i nmat ( vec_len [Material] . sc materials )
    : i nn ( vec_len [SceneNode] . sc nodes )
    // how many joints a mesh asks for, however many nodes wear it; -1: one that
    // no skin has
    : ( Vec i ) asks ( vec_with_cap [i] nm )
    : ~ i k 0
    ~ < k nm {
        : Mesh m ( vec_at [Mesh] . sc meshes k )
        : ~ i most 0
        ~ p . m parts {
            ~ j . p joints { ? | < # i j 0 < most 0 { = most -1 } { ? >= # i j most { = most + # i j 1 } {} } }
            : i n ( part_vertices p )
            : s w ? != ( vec_len [f32] . p pos ) * 3 n `positions are three numbers each`
            ? & != 0 ( vec_len [f32] . p nrm ) != ( vec_len [f32] . p nrm ) * 3 n `not a normal for every vertex`
            ? & != 0 ( vec_len [f32] . p tan ) != ( vec_len [f32] . p tan ) * 4 n `not a tangent for every vertex`
            ? & != 0 ( vec_len [f32] . p uv ) != ( vec_len [f32] . p uv ) * 2 n `not a texture coordinate for every vertex`
            ? & != 0 ( vec_len [f32] . p uv1 ) != ( vec_len [f32] . p uv1 ) * 2 n `not a second texture coordinate for every vertex`
            ? & != 0 ( vec_len [f32] . p col ) != ( vec_len [f32] . p col ) * 4 n `not a colour for every vertex`
            ? != 0 % ( vec_len [u32] . p idx ) 3 `three vertices make a triangle`
            ? | != ( vec_len [i32] . p joints ) ( vec_len [f32] . p weights ) & != 0 ( vec_len [i32] . p joints ) != ( vec_len [i32] . p joints ) * 4 n `not four joints and weights for every vertex`
            ? >= . p material nmat `a material that is not there` ``
            ? != 0 ( nurl_str_len w ) { ^ ( __problem `mesh` ( string_data . m name ) w ) } {}
            ~ x . p idx { ? >= # i x n { ^ ( __problem `mesh` ( string_data . m name ) `a triangle names a vertex that is not there` ) } {} }
            ~ mo . p morphs {
                ? | != ( vec_len [f32] . mo pos ) * 3 n & != 0 ( vec_len [f32] . mo nrm ) != ( vec_len [f32] . mo nrm ) * 3 n {
                    ^ ( __problem `mesh` ( string_data . m name ) `a morph target has not every vertex` )
                } {}
            }
        }
        ( vec_push [i] asks most )
        = k + k 1
    }
    = k 0
    ~ < k nn {
        : SceneNode n ( vec_at [SceneNode] . sc nodes k )
        ? | | | | | >= . n mesh nm >= . n parent nn >= . n skin ( vec_len [Skin] . sc skins ) >= . n camera ( vec_len [Camera] . sc cameras )
        >= . n light ( vec_len [Light] . sc lights ) | >= . n splats ( vec_len [Splats] . sc splats ) >= . n volume ( vec_len [Volume] . sc volumes ) {
            ^ ( __problem `node` ( string_data . n name ) `it names something that is not there` )
        } {}
        ?? ( vec_get [Skin] . sc skins . n skin ) {
            T sk → {
                ? >= . n mesh 0 {
                    : i need ( vec_at [i] asks . n mesh )
                    ? | < need 0 > need ( vec_len [i] . sk joints ) { ^ ( __problem `node` ( string_data . n name ) `its mesh names a joint its skin has not` ) } {}
                } {}
            }
            F → {}
        }
        = k + k 1
    }
    : i ring ( __ring_of . sc nodes )
    ? >= ring 0 { ^ ( __problem `node` ( string_data . ( vec_at [SceneNode] . sc nodes ring ) name ) `its parents lead back to it` ) } {}
    : i ntex ( vec_len [Texture] . sc textures )
    ~ m . sc materials {
        ? | | | | | >= . . m base_tex tex ntex >= . . m mr_tex tex ntex >= . . m nrm_tex tex ntex >= . . m occ_tex tex ntex >= . . m emit_tex tex ntex >= . . m transmit_tex tex ntex {
            ^ ( __problem `material` ( string_data . m name ) `a texture that is not there` )
        } {}
    }
    ~ x . sc scatters {
        : i n ( scatter_len x )
        : s w ? | < . x mesh 0 >= . x mesh nm `a mesh that is not there`
        ? >= . x parent nn `a parent that is not there`
        ? != ( vec_len [f32] . x at ) * 12 n `a place is twelve numbers`
        ? & != 0 ( vec_len [f32] . x root ) != ( vec_len [f32] . x root ) n `not a root for every place` ``
        ? != 0 ( nurl_str_len w ) { ^ ( __problem `scatter` ( string_data . x name ) w ) } {}
    }
    ~ x . sc skins {
        : ~ b good < . x root nn
        ~ j . x joints { ? | < j 0 >= j nn { = good F } {} }
        ? good {} { ^ ( __problem `skin` ( string_data . x name ) `a joint that is no node` ) }
        ? & != 0 ( vec_len [f32] . x bind ) != ( vec_len [f32] . x bind ) * 12 ( vec_len [i] . x joints ) { ^ ( __problem `skin` ( string_data . x name ) `not twelve numbers for every joint` ) } {}
    }
    ~ x . sc anims {
        ~ m . x motions { ? | < . m node 0 >= . m node nn { ^ ( __problem `animation` ( string_data . x name ) `it moves a node that is not there` ) } {} }
    }
    ~ x . sc splats {
        : i n ( splats_count x )
        : i coefs * * 3 + . x degree 1 + . x degree 1
        ? | | | | | != ( vec_len [f32] . x pos ) * 3 n != ( vec_len [f32] . x size ) * 3 n != ( vec_len [f32] . x rot ) * 4 n != ( vec_len [f32] . x alpha ) n < . x degree 0 != ( vec_len [f32] . x sh ) * coefs n {
            ^ ( __problem `splats` ( string_data . x name ) `not every number for every one of them` )
        } {}
    }
    ~ x . sc volumes {
        : i n * * . x nx . x ny . x nz
        ? | | | | < . x nx 1 < . x ny 1 < . x nz 1 != ( vec_len [f32] . x density ) n & != 0 ( vec_len [f32] . x heat ) != ( vec_len [f32] . x heat ) n {
            ^ ( __problem `volume` ( string_data . x name ) `not a number for every cell` )
        } {}
    }
    : Sky sk . sc sky
    ? & != 0 ( vec_len [f32] . sk picture ) != ( vec_len [f32] . sk picture ) * * 3 . sk w . sk h { ^ ( __problem `sky` `` `its picture has not three numbers a pixel` ) } {}
    ~ g . sc grounds {
        : i n * . g nx . g nz
        : s w ? | | < . g nx 2 < . g nz 2 ! > . g cell 0.0 `a grid of at least 2 × 2 places, some metres apart`
        ? != ( vec_len [f32] . g height ) n `not a height for every place`
        ? & != 0 ( vec_len [f32] . g water ) != ( vec_len [f32] . g water ) n `not a water height for every place`
        ? & != 0 ( vec_len [u] . g kinds ) != ( vec_len [u] . g kinds ) * 4 n `not four bytes of kinds for every place`
        ? > ( vec_len [i] . g layers ) 4 `more than four layers` ``
        ? != 0 ( nurl_str_len w ) { ^ ( __problem `ground` ( string_data . g name ) w ) } {}
        ~ l . g layers { ? >= l nmat { ^ ( __problem `ground` ( string_data . g name ) `a material that is not there` ) } {} }
    }
    ^ ( string_new )
}

// A node whose parents lead back to it, -1 for none. (`seen` has the walk that met a
// node: one met again by its own walk closes a ring.)
@ __ring_of ( Vec SceneNode ) nodes → i {
    : i n ( vec_len [SceneNode] nodes )
    : ( Vec i ) seen ( vec_zeroed [i] n )
    : ~ i k 0
    ~ < k n {
        : ~ i at k
        ~ & & >= at 0 < at n == 0 ( vec_at [i] seen at ) {
            ( vec_put [i] seen at + k 1 )
            = at . ( vec_at [SceneNode] nodes at ) parent
        }
        ? & & >= at 0 < at n == ( vec_at [i] seen at ) + k 1 { ^ at } {}
        = k + k 1
    }
    ^ -1
}

@ __problem s what s name s why → String {
    : ~ String o ( string_from what )
    ( string_push_str o ` '` ) ( string_push_str o name ) ( string_push_str o `': ` ) ( string_push_str o why )
    ^ o
}
