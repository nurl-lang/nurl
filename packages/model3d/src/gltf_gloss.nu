// model3d/gltf_gloss.nu — KHR_materials_pbrSpecularGlossiness as a metallic,
// rough material: the metalness that reflects as much as the specular colour
// says, solved for each pixel where there are textures.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/image/src/core.nu`
$ `deps/scene3d/src/scene.nu`

: Glossed { V3 base f metallic }

@ __bright V3 c → f { ^ ( float_sqrt + + * 0.299 * . c x . c x * 0.587 * . c y . c y * 0.114 * . c z . c z ) }

@ __solve V3 diffuse V3 spec → Glossed {
    : f rest - 1.0 ( f_max . spec x ( f_max . spec y . spec z ) )
    : f d ( __bright diffuse )
    : f s ( __bright spec )
    : ~ f metal 0.0
    ? > s 0.04 {
        : f b2 - + / * d rest 0.96 s 0.08
        : f disc ( f_max 0.0 - * b2 b2 * 0.16 - 0.04 s )
        = metal ( f_clamp / - ( float_sqrt disc ) b2 0.08 0.0 1.0 )
    } {}
    : V3 a ( v3_scale diffuse / / rest 0.96 ( f_max - 1.0 metal 1.0e-6 ) )
    : V3 c ( v3_scale ( v3_sub spec ( v3_all * 0.04 - 1.0 metal ) ) / 1.0 ( f_max metal 1.0e-6 ) )
    : V3 m ( v3_lerp a c * metal metal )
    ^ @ Glossed { ( v3_min ( v3_max m ( v3_zero ) ) ( v3_all 1.0 ) ) metal }
}

@ __byte f x → i { ^ # i + 0.5 * 255.0 ( f_clamp x 0.0 1.0 ) }

// The pixel of `im` at (x, y) of a w × h grid laid over it, as four bytes; all
// white where there is no picture.
@ __pixel Image im i x i y i w i h i c → i {
    ? == . im width 0 { ^ 255 } {}
    : i px / * x . im width w
    : i py / * y . im height h
    : i ch . im channels
    ? & == c 3 != ch 4 { ^ 255 } {}
    : i at + * + * py . im width px ch ? < ch 3 0 c
    ^ ( slice_byte ( slice_from_vec [u] . im data ) at )
}

@ _gl_gloss inout Material m inout Scene sc ( Vec f ) diffuse V3 spec f gloss TexRef dt TexRef st → v {
    : V3 d @ V3 { ( vec_at [f] diffuse 0 ) ( vec_at [f] diffuse 1 ) ( vec_at [f] diffuse 2 ) }
    = . m alpha ( vec_at [f] diffuse 3 )
    : Glossed whole ( __solve d spec )
    // one answer for the whole of it: no picture to go by, or nothing that
    // shines more than any plain thing does
    ? | & < . dt tex 0 < . st tex 0 & < . st tex 0 <= ( __bright spec ) 0.04 {
        = . m base . whole base
        = . m metallic . whole metallic
        = . m rough - 1.0 gloss
        = . m base_tex dt
        ^
    } {}
    : Image none ( image_new 0 0 4 )
    : Image a ?? ( vec_get [Texture] . sc textures . dt tex ) { T t → ( mem_dup . t img ) F → ( image_new 0 0 4 ) }
    : Image c ?? ( vec_get [Texture] . sc textures . st tex ) { T t → ( mem_dup . t img ) F → none }
    : i w ? > . a width . c width . a width . c width
    : i h ? > . a height . c height . a height . c height
    : ( Vec f ) lin ( vec_with_cap [f] 256 )
    : ~ i k 0
    ~ < k 256 { ( vec_push [f] lin ( srgb_to_linear / # f k 255.0 ) ) = k + k 1 }
    : ( Vec i ) back ( vec_with_cap [i] 4097 )
    = k 0
    ~ <= k 4096 { ( vec_push [i] back ( __byte ( linear_to_srgb / # f k 4096.0 ) ) ) = k + k 1 }
    : Image base ( image_new w h 4 )
    : Image mr ( image_new w h 3 )
    : ( Slice u ) bo ( slice_from_vec [u] . base data )
    : ( Slice u ) mo ( slice_from_vec [u] . mr data )
    : ~ i y 0
    ~ < y h {
        : ~ i x 0
        ~ < x w {
            : V3 dc ( v3_mul d @ V3 { ( vec_at [f] lin ( __pixel a x y w h 0 ) ) ( vec_at [f] lin ( __pixel a x y w h 1 ) ) ( vec_at [f] lin ( __pixel a x y w h 2 ) ) } )
            : V3 sp ( v3_mul spec @ V3 { ( vec_at [f] lin ( __pixel c x y w h 0 ) ) ( vec_at [f] lin ( __pixel c x y w h 1 ) ) ( vec_at [f] lin ( __pixel c x y w h 2 ) ) } )
            : Glossed r ( __solve dc sp )
            : i at + * y w x
            ( slice_put [u] bo * 4 at # u ( vec_at [i] back # i * 4096.0 . . r base x ) )
            ( slice_put [u] bo + * 4 at 1 # u ( vec_at [i] back # i * 4096.0 . . r base y ) )
            ( slice_put [u] bo + * 4 at 2 # u ( vec_at [i] back # i * 4096.0 . . r base z ) )
            ( slice_put [u] bo + * 4 at 3 # u ( __pixel a x y w h 3 ) )
            ( slice_put [u] mo + * 3 at 1 # u ( __byte - 1.0 * gloss / # f ( __pixel c x y w h 3 ) 255.0 ) )
            ( slice_put [u] mo + * 3 at 2 # u ( __byte . r metallic ) )
            = x + x 1
        }
        = y + y 1
    }
    : TexRef how ? >= . dt tex 0 dt st
    : Texture like ( mem_dup ( vec_at [Texture] . sc textures . how tex ) )
    = . m base ( v3_all 1.0 )
    = . m metallic 1.0
    = . m rough 1.0
    = . m base_tex how
    = . m mr_tex how
    : ~ Texture tb ( texture_new ( string_data . like name ) base T )
    = . tb wrap_u . like wrap_u
    = . tb wrap_v . like wrap_v
    : ~ Texture tm ( texture_new ( string_data . like name ) mr F )
    = . tm wrap_u . like wrap_u
    = . tm wrap_v . like wrap_v
    = . . m base_tex tex ( scene_texture sc tb )
    = . . m mr_tex tex ( scene_texture sc tm )
}
