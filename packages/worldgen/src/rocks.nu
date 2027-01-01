// worldgen/rocks.nu — boulders and stones: a ball cut by planes, as frost splits rock,
// worn and grown over.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `deps/flora/src/sprig.nu`

// About one metre across, `depth` times cut in four from twenty faces. `worn`: 0 sharp
// from the mountain, 1 round from the river; `moss`: how much grows on top.
@ rock_part i seed i depth f worn f moss → Part {
    : ~ Part p ( shape_ico 1.0 depth )
    : ~ Luck l ( luck_new + seed 4000 )
    : i cuts + 9 ( luck_i l 7 )
    : ( Vec V3 ) dirs ( vec_new [V3] )
    : ( Vec f ) offs ( vec_new [f] )
    : ~ i k 0
    ~ < k cuts {
        ( vec_push [V3] dirs ( v3_unit ( v3 ( luck l -1.0 1.0 ) ( luck l -0.8 0.9 ) ( luck l -1.0 1.0 ) ) ) )
        ( vec_push [f] offs ( luck l 0.48 0.84 ) )
        = k + k 1
    }
    : V3 size @ V3 { ( luck l 0.42 0.62 ) ( luck l 0.28 0.46 ) ( luck l 0.36 0.56 ) }
    : i n ( part_vertices p )
    ( vec_clear [f32] . p uv )
    = k 0
    ~ < k n {
        : ~ V3 q ( at3 . p pos k )
        : ~ i j 0
        ~ < j cuts {
            : V3 d ( vec_at [V3] dirs j )
            : f over - ( v3_dot q d ) ( vec_at [f] offs j )
            // (worn edges give before the plane is reached)
            : f soft * 0.22 worn
            ? > over - 0.0 soft { = q ( v3_mad q d - 0.0 ? > over soft over ? > soft 0.0 / * + over soft + over soft * 4.0 soft 0.0 ) } {}
            = j + j 1
        }
        : f big ( fbm3 + seed 1 ( v3_scale q 1.6 ) 3 2.0 0.5 )
        : f small ( fbm3 + seed 2 ( v3_scale q 6.5 ) 4 2.1 0.6 )
        = q ( v3_scale q + 1.0 + * 0.12 big * ( f_lerp 0.075 0.02 worn ) small )
        ( put3 . p pos k ( v3_mul q size ) )
        = k + k 1
    }
    ( part_make_normals p )
    = k 0
    ~ < k n {
        : V3 q ( at3 . p pos k )
        : V3 nr ( at3 . p nrm k )
        : f a ( fbm3 + seed 3 ( v3_scale q 5.0 ) 4 2.0 0.6 )
        : f b ( fbm3 + seed 4 ( v3_scale q 11.0 ) 3 2.0 0.6 )
        : f e ( fbm3 + seed 5 ( v3_scale q 40.0 ) 2 2.0 0.6 )
        : ~ V3 c ( v3_scale ( v3 0.175 0.168 0.158 ) + 1.0 + * 0.45 a * 0.5 e )
        // lichens: pale in patches, a little orange
        = c ( v3_lerp c ( v3 0.30 0.31 0.25 ) * 0.7 * ( f_smoothstep 0.10 0.22 b ) - 1.0 * 0.7 worn )
        = c ( v3_lerp c ( v3 0.34 0.19 0.05 ) * 0.6 ( f_smoothstep 0.30 0.36 a ) )
        = c ( v3_lerp c ( v3_scale ( v3 0.055 0.07 0.018 ) + 1.0 b ) * ( f_smoothstep 0.25 0.6 + + * 0.75 . nr y - * 1.2 moss 0.9 * 0.7 a ) ( f_min 1.0 * 2.0 moss ) )
        ( push3 . p col c )
        ( vec_push [f32] . p col # f32 1.0 )
        = k + k 1
    }
    ^ p
}

@ rock_material inout Scene sc → i { ^ ( scene_material sc ( material_new `stone` ( v3_all 1.0 ) 0.0 0.85 ) ) }
