// tests/same.nu — what two scenes differ in, "" for nothing. Numbers of vertices
// are held to the last bit; places, angles and colours to `eps`.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/floatbits.nu`
$ `deps/scene3d/src/scene3d.nu`

@ same_f32 ( Vec f32 ) a ( Vec f32 ) b f eps → b {
    ? != ( vec_len [f32] a ) ( vec_len [f32] b ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [f32] a ) {
        : f x # f ( vec_at [f32] a k )
        : f y # f ( vec_at [f32] b k )
        ? <= ( float_abs - x y ) eps {} { ^ F }
        = k + k 1
    }
    ^ T
}

@ same_f ( Vec f ) a ( Vec f ) b f eps → b {
    ? != ( vec_len [f] a ) ( vec_len [f] b ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [f] a ) {
        ? <= ( float_abs - ( vec_at [f] a k ) ( vec_at [f] b k ) ) eps {} { ^ F }
        = k + k 1
    }
    ^ T
}

@ near_f f a f b f eps → b { ^ <= ( float_abs - a b ) * eps ( f_max 1.0 ( float_abs a ) ) }

@ near_v V3 a V3 b f eps → b { ^ & & ( near_f . a x . b x eps ) ( near_f . a y . b y eps ) ( near_f . a z . b z eps ) }

@ __say s what i k s more → String {
    : ~ String o ( string_from what )
    ( string_push_char o 32 ) ( string_push_int o k ) ( string_push_str o more )
    ^ o
}

@ part_differs Part a Part b → s {
    ? ! ( same_f32 . a pos . b pos 0.0 ) { ^ ` positions` } {}
    ? ! ( same_f32 . a nrm . b nrm 0.0005 ) { ^ ` normals` } {}
    ? ! ( same_f32 . a tan . b tan 0.0005 ) { ^ ` tangents` } {}
    ? ! ( same_f32 . a uv . b uv 0.0 ) { ^ ` uv` } {}
    ? ! ( same_f32 . a uv1 . b uv1 0.0 ) { ^ ` second uv` } {}
    ? ! ( same_f32 . a col . b col 0.0 ) { ^ ` colours` } {}
    ? ! ( vec_eq [u32] . a idx . b idx \ u32 x u32 y → b { ^ == x y } ) { ^ ` triangles` } {}
    ? ! ( vec_eq [i32] . a joints . b joints \ i32 x i32 y → b { ^ == x y } ) { ^ ` joints` } {}
    ? ! ( same_f32 . a weights . b weights 1.0e-3 ) { ^ ` weights` } {}
    ? != ( vec_len [Morph] . a morphs ) ( vec_len [Morph] . b morphs ) { ^ ` morph targets` } {}
    : ~ i k 0
    ~ m . a morphs {
        : Morph o ( vec_at [Morph] . b morphs k )
        ? & ( same_f32 . m pos . o pos 0.0 ) ( same_f32 . m nrm . o nrm 0.0 ) {} { ^ ` a morph target` }
        = k + k 1
    }
    ? != . a material . b material { ^ ` material` } {}
    ^ ``
}

// The same picture, read by the same coordinates.
@ __same_tex TexRef a TexRef b2 → b { ^ | & < . a tex 0 < . b2 tex 0 & == . a tex . b2 tex == . a set . b2 set }

@ material_differs Material a Material b f e → s {
    ? ! ( string_eq . a name . b name ) { ^ ` name` } {}
    ? ! & ( near_v . a base . b base e ) ( near_f . a alpha . b alpha e ) { ^ ` base colour` } {}
    ? ! & ( near_f . a metallic . b metallic e ) ( near_f . a rough . b rough e ) { ^ ` metal or roughness` } {}
    ? ! ( near_v . a emit . b emit e ) { ^ ` light` } {}
    ? ! & & ( near_f . a ior . b ior e ) ( near_f . a spec . b spec e ) ( near_v . a spec_tint . b spec_tint e ) { ^ ` reflection` } {}
    ? ! & & ( near_f . a transmit . b transmit e ) == . a thin . b thin ( near_v . a absorb . b absorb e ) { ^ ` transmission` } {}
    ? ! & ( near_f . a coat . b coat e ) ( near_v . a sheen . b sheen e ) { ^ ` coat or sheen` } {}
    ? ! & & ( near_f . a aniso . b aniso e ) ( near_f . a through . b through e ) == . a unlit . b unlit { ^ ` the rest` } {}
    ? ! & & ( __same_tex . a base_tex . b base_tex ) ( __same_tex . a nrm_tex . b nrm_tex ) & ( __same_tex . a mr_tex . b mr_tex ) ( __same_tex . a emit_tex . b emit_tex ) { ^ ` textures` } {}
    : TexRef p . a base_tex
    : TexRef q . b base_tex
    ? ! & & & & ( near_f . p rot . q rot e ) ( near_f . p su . q su e ) ( near_f . p sv . q sv e ) ( near_f . p ou . q ou e ) ( near_f . p ov . q ov e ) { ^ ` how the texture lies` } {}
    ? ! & == # i . a mode # i . b mode ( near_f . a cutoff . b cutoff e ) { ^ ` how it covers` } {}
    ? != . a two_sided . b two_sided { ^ ` its two sides` } {}
    ? ! ( near_f . a coat_rough . b coat_rough e ) { ^ ` how rough the coat is` } {}
    ^ ``
}

@ camera_differs Camera a Camera b f e → s {
    ? ! & & ( near_f . a yfov . b yfov e ) ( near_f . a aspect . b aspect e ) ( near_f . a half_height . b half_height e ) { ^ ` what it sees` } {}
    ? ! & ( near_f . a near . b near e ) ( near_f . a far . b far e ) { ^ ` how far it sees` } {}
    ? ! & & ( near_f . a lens . b lens e ) ( near_f . a focus . b focus e ) == . a blades . b blades { ^ ` its lens` } {}
    ^ ``
}

@ light_differs Light a Light b f e → s {
    ? != # i . a kind # i . b kind { ^ ` kind` } {}
    ? ! & & ( near_v . a color . b color e ) ( near_f . a power . b power e ) ( near_f . a size . b size e ) { ^ ` its light` } {}
    ? ! & ( near_f . a inner . b inner e ) ( near_f . a outer . b outer e ) { ^ ` its cone` } {}
    ^ ``
}

// Where instance j of a crowd stands in the world.
@ __stands Scatter s ( Vec Aff ) world i j → Aff { ^ ? < . s parent 0 ( scatter_at s j ) ( aff_mul ( vec_at [Aff] world . s parent ) ( scatter_at s j ) ) }

// What a motion moves and how it goes from key to key, as one number.
@ motion_kind Motion m → i {
    ^ + * 3 ?? . m what { Place → 0 Turn → 1 Size → 2 Shape → 3 } ?? . m how { Step → 0 Linear → 1 Cubic → 2 }
}

@ scene_differs Scene a Scene b f eps → String {
    ? != ( vec_len [Mesh] . a meshes ) ( vec_len [Mesh] . b meshes ) { ^ ( __say `meshes` ( vec_len [Mesh] . b meshes ) `` ) } {}
    ? != ( vec_len [Material] . a materials ) ( vec_len [Material] . b materials ) { ^ ( __say `materials` ( vec_len [Material] . b materials ) `` ) } {}
    ? != ( vec_len [SceneNode] . a nodes ) ( vec_len [SceneNode] . b nodes ) { ^ ( __say `nodes` ( vec_len [SceneNode] . b nodes ) `` ) } {}
    ? != ( vec_len [Camera] . a cameras ) ( vec_len [Camera] . b cameras ) { ^ ( __say `cameras` 0 `` ) } {}
    ? != ( vec_len [Light] . a lights ) ( vec_len [Light] . b lights ) { ^ ( __say `lights` 0 `` ) } {}
    ? != ( vec_len [Skin] . a skins ) ( vec_len [Skin] . b skins ) { ^ ( __say `skins` 0 `` ) } {}
    ? != ( vec_len [Anim] . a anims ) ( vec_len [Anim] . b anims ) { ^ ( __say `animations` 0 `` ) } {}
    ? != ( vec_len [Scatter] . a scatters ) ( vec_len [Scatter] . b scatters ) { ^ ( __say `scatters` 0 `` ) } {}
    : ~ i k 0
    ~ m . a meshes {
        : Mesh o ( vec_at [Mesh] . b meshes k )
        ? != ( vec_len [Part] . m parts ) ( vec_len [Part] . o parts ) { ^ ( __say `mesh` k ` parts` ) } {}
        : ~ i j 0
        ~ p . m parts {
            : s w ( part_differs p ( vec_at [Part] . o parts j ) )
            ? != 0 ( nurl_str_len w ) { ^ ( __say `mesh` k w ) } {}
            = j + j 1
        }
        = k + k 1
    }
    = k 0
    ~ m . a materials {
        : s w ( material_differs m ( vec_at [Material] . b materials k ) eps )
        ? != 0 ( nurl_str_len w ) { ^ ( __say `material` k w ) } {}
        = k + k 1
    }
    : ( Vec Aff ) wa . ( pose_at a -1 0.0 ) world
    : ( Vec Aff ) wb . ( pose_at b -1 0.0 ) world
    = k 0
    ~ n . a nodes {
        : SceneNode o ( vec_at [SceneNode] . b nodes k )
        ? ! ( string_eq . n name . o name ) { ^ ( __say `node` k ` name` ) } {}
        ? | != . n mesh . o mesh | != . n camera . o camera | != . n light . o light | != . n skin . o skin != . n hidden . o hidden { ^ ( __say `node` k ` what it shows` ) } {}
        : Aff x ( vec_at [Aff] wa k )
        : Aff y ( vec_at [Aff] wb k )
        ? ! & & & ( near_v . x x . y x eps ) ( near_v . x y . y y eps ) ( near_v . x z . y z eps ) ( near_v . x t . y t eps ) { ^ ( __say `node` k ` place` ) } {}
        = k + k 1
    }
    = k 0
    ~ c . a cameras {
        : s w ( camera_differs c ( vec_at [Camera] . b cameras k ) eps )
        ? != 0 ( nurl_str_len w ) { ^ ( __say `camera` k w ) } {}
        = k + k 1
    }
    = k 0
    ~ l . a lights {
        : s w ( light_differs l ( vec_at [Light] . b lights k ) eps )
        ? != 0 ( nurl_str_len w ) { ^ ( __say `light` k w ) } {}
        = k + k 1
    }
    = k 0
    ~ s0 . a scatters {
        : Scatter o ( vec_at [Scatter] . b scatters k )
        ? != ( scatter_len s0 ) ( scatter_len o ) { ^ ( __say `scatter` k ` how many` ) } {}
        : ~ i j 0
        ~ < j ( scatter_len s0 ) {
            : Aff x ( __stands s0 wa j )
            : Aff y ( __stands o wb j )
            ? ! & & & ( near_v . x x . y x eps ) ( near_v . x y . y y eps ) ( near_v . x z . y z eps ) ( near_v . x t . y t eps ) { ^ ( __say `scatter` k ` a place` ) } {}
            = j + j 1
        }
        = k + k 1
    }
    = k 0
    ~ s0 . a skins {
        : Skin o ( vec_at [Skin] . b skins k )
        ? & ( same_f32 . s0 bind . o bind 0.0 ) ( vec_eq [i] . s0 joints . o joints \ i x i y → b { ^ == x y } ) {} { ^ ( __say `skin` k `` ) }
        = k + k 1
    }
    = k 0
    ~ an . a anims {
        : Anim o ( vec_at [Anim] . b anims k )
        ? != ( vec_len [Motion] . an motions ) ( vec_len [Motion] . o motions ) { ^ ( __say `animation` k ` motions` ) } {}
        : ~ i j 0
        ~ m . an motions {
            : Motion q ( vec_at [Motion] . o motions j )
            ? & & & == . m node . q node == ( motion_kind m ) ( motion_kind q ) ( same_f . m times . q times 1.0e-5 ) ( same_f . m values . q values 1.0e-5 ) {} { ^ ( __say `animation` k ` a motion` ) }
            = j + j 1
        }
        = k + k 1
    }
    ^ ( string_new )
}
