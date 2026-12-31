// model3d/gltf_gloss.nu — KHR_materials_pbrSpecularGlossiness as a metallic,
// rough material: the metalness that reflects as much as the specular colour
// says, solved for each pixel where there are textures.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/image/src/core.nu`
$ `deps/scene3d/src/scene.nu`
$ `pics.nu`
$ `gltf_doc.nu`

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

// A picture of the two, how it lies on the grid that is baked, and the channel
// that says how much of it there is (-1: all).
: GlossPic { Texture t PicLay lay i cover }

@ __pic Scene sc TexRef how TexRef r → ?GlossPic {
    ^ ?? ( vec_get [Texture] . sc textures . r tex ) {
        // bounded: two of these at a time, of pictures the scene has
        T t → @ ?GlossPic { T @ GlossPic { ( mem_dup t ) ( _pic_lay how r ) ( _pic_cover . t img ) } }
        F → @ ?GlossPic { F }
    }
}

// The pixel of `q` at (x, y) of a w × h grid as one number, the first byte red
// and the last the coverage; all white where there is no picture.
inline @ __pixel ? GlossPic q i x i y i w i h → i {
    ?? q {
        T p → {
            : ( Slice u ) d ( slice_from_vec [u] . . . p t img data )
            : i at ( _pic_under . p t . p lay x y w h )
            : i g ? < . . . p t img channels 3 0 1
            ^ | | | ( slice_byte d at ) << ( slice_byte d + at g ) 8 << ( slice_byte d + at * 2 g ) 16 << ? < . p cover 0 255 ( slice_byte d + at . p cover ) 24
        }
        F → { ^ 4294967295 }
    }
}

// The material without the picture that has no place in it: a plain thing, as
// smooth as that says in the middle.
@ __apart inout Material m inout Scene sc V3 d f gloss TexRef dt TexRef st → v {
    : ~ f sum 0.0
    : ~ i n 0
    ?? ( vec_get [Texture] . sc textures . st tex ) {
        T t → {
            : i c ( _pic_cover . t img )
            : ( Slice u ) data ( slice_from_vec [u] . . t img data )
            : ~ i k ? < c 0 0 c
            ~ < k ( slice_len [u] data ) { = sum + sum ? < c 0 255.0 # f ( slice_byte data k ) = n + n 1 = k + k . . t img channels }
        }
        F → {}
    }
    = . m base d
    = . m base_tex dt
    = . m metallic 0.0
    = . m rough - 1.0 * gloss / sum * 255.0 # f ? > n 0 n 1
    // bounded: one name, NAME_MOST bytes
    : ~ String what ( string_clone . m name )
    ( string_push_str what ` (its specular colour does not lie as its diffuse one does)` )
    : i _t ( _pics_lost sc ( string_data what ) )
}

@ _gl_gloss inout Material m inout Scene sc ( Vec f ) diffuse V3 spec f gloss TexRef dt TexRef st inout GlTrouble e → v {
    : V3 d @ V3 { ( vec_at [f] diffuse 0 ) ( vec_at [f] diffuse 1 ) ( vec_at [f] diffuse 2 ) }
    = . m alpha ( vec_at [f] diffuse 3 )
    // (what stands beside the extension is for those who do not know it)
    = . m mr_tex ( tex_none )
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
    // the baked pictures lie as one of the two does, the other over it
    : b both & >= . dt tex 0 >= . st tex 0
    : b on_dt ( _pics_fit sc dt st )
    ? & & both ! on_dt ! ( _pics_fit sc st dt ) { ( __apart m sc d gloss dt st ) ^ } {}
    : TexRef how ? | < . dt tex 0 & both ! on_dt st dt
    : ?GlossPic a ( __pic sc how dt )
    : ?GlossPic c ( __pic sc how st )
    : ~ i w 1
    : ~ i h 1
    ?? a { T q → { = w ( _pic_needs . q t . q lay F ) = h ( _pic_needs . q t . q lay T ) } F → {} }
    ?? c {
        T q → {
            : i cw ( _pic_needs . q t . q lay F )
            : i ch ( _pic_needs . q t . q lay T )
            ? > cw w { = w cw } {}
            ? > ch h { = h ch } {}
        }
        F → {}
    }
    ? ( _gl_take_pixels e * 7 * w h ) {} { ^ }
    // bounded: 256
    : ( Vec f ) lin ( vec_with_cap [f] 256 )
    : ~ i k 0
    ~ < k 256 { ( vec_push [f] lin ( srgb_to_linear / # f k 255.0 ) ) = k + k 1 }
    // bounded: 4097
    : ( Vec i ) back ( vec_with_cap [i] 4097 )
    = k 0
    ~ <= k 4096 { ( vec_push [i] back ( __byte ( linear_to_srgb / # f k 4096.0 ) ) ) = k + k 1 }
    : Image base ( image_new w h 4 )
    : Image mr ( image_new w h 3 )
    {
        : ( Slice u ) bo ( slice_from_vec [u] . base data )
        : ( Slice u ) mo ( slice_from_vec [u] . mr data )
        : ~ i y 0
        ~ < y h {
            : ~ i x 0
            ~ < x w {
                : i pa ( __pixel a x y w h )
                : i pc ( __pixel c x y w h )
                : V3 dc ( v3_mul d @ V3 { ( vec_at [f] lin & pa 255 ) ( vec_at [f] lin & >> pa 8 255 ) ( vec_at [f] lin & >> pa 16 255 ) } )
                : V3 sp ( v3_mul spec @ V3 { ( vec_at [f] lin & pc 255 ) ( vec_at [f] lin & >> pc 8 255 ) ( vec_at [f] lin & >> pc 16 255 ) } )
                : Glossed r ( __solve dc sp )
                : i at + * y w x
                ( slice_put [u] bo * 4 at # u ( vec_at [i] back # i * 4096.0 . . r base x ) )
                ( slice_put [u] bo + * 4 at 1 # u ( vec_at [i] back # i * 4096.0 . . r base y ) )
                ( slice_put [u] bo + * 4 at 2 # u ( vec_at [i] back # i * 4096.0 . . r base z ) )
                ( slice_put [u] bo + * 4 at 3 # u >> pa 24 )
                ( slice_put [u] mo + * 3 at 1 # u ( __byte - 1.0 * gloss / # f >> pc 24 255.0 ) )
                ( slice_put [u] mo + * 3 at 2 # u ( __byte . r metallic ) )
                = x + x 1
            }
            = y + y 1
        }
    }
    // bounded: one at a time, of a picture the scene has
    : ~ Texture like ( mem_dup ( vec_at [Texture] . sc textures . how tex ) )
    ? both {
        // (one picture has one way to be read: smoothly, where one of the two is)
        : b sharp . ( vec_at [Texture] . sc textures . dt tex ) nearest
        ? == sharp . ( vec_at [Texture] . sc textures . st tex ) nearest {} {
            = . like nearest F
            // bounded: one name, NAME_MOST bytes
            : ~ String what ( string_clone . m name )
            ( string_push_str what ` (one of its two pictures is read pixel by pixel, the other smoothly)` )
            : i _t ( _pics_lost sc ( string_data what ) )
        }
    } {}
    = . m base ( v3_all 1.0 )
    = . m metallic 1.0
    = . m rough 1.0
    = . m base_tex how
    = . m mr_tex how
    = . . m base_tex tex ( scene_texture sc ( _pics_like like ( string_data . like name ) base T ) )
    = . . m mr_tex tex ( scene_texture sc ( _pics_like like ( string_data . like name ) mr F ) )
}
