// model3d/pics.nu — the pictures a model names by file, each read once, and
// pictures made of others.
//
//   : ~ Pics p ( _pics_new )
//   : i t ( _pics_texture p sc around `wood.png` T )    // -1: not to be had
//
// A picture that cannot be had or read stands in the scene as a texture of that
// name with no pixels.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/dict.nu`
$ `deps/image/src/image.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`

: Pics { ( Dict i ) known }

@ _pics_new → Pics { ^ @ Pics { ( dict_new [i] ) } }

// A name without the folders before it, whichever way they are written.
@ _base_name s path → String {
    : ( Slice u ) b ( slice_of_str path )
    : ~ i from 0
    : ~ i k 0
    ~ < k ( slice_len [u] b ) { ? | == ( slice_byte b k ) 47 == ( slice_byte b k ) 92 { = from + k 1 } {} = k + k 1 }
    ^ ( string_from_slice b from - ( slice_len [u] b ) from )
}

// The file `name`, or, where a path leads nowhere, the one of that name beside
// the model.
@ _beside Around around s name → ?( Vec u ) {
    ?? ( around_open around name ) { T v → { ^ @ ?( Vec u ) { T v } } F → {} }
    : String base ( _base_name name )
    ? | == 0 ( string_len base ) != 0 ( nurl_str_eq ( string_data base ) name ) { ^ @ ?( Vec u ) { F } } {}
    ^ ( around_open around ( string_data base ) )
}

@ _pics_texture inout Pics p inout Scene sc Around around s name b srgb → i {
    : ~ String key ( string_from ? srgb `c ` `n ` )
    ( string_push_str key name )
    ?? ( dict_get [i] . p known ( string_data key ) ) { T v → { ^ v } F → {} }
    : ~ Image pic ( image_new 0 0 4 )
    : ~ String other ( string_from ? srgb `n ` `c ` )
    ( string_push_str other name )
    : i had ?? ( dict_get [i] . p known ( string_data other ) ) { T v → v F → -1 }
    ? >= had 0 { = pic ( image_clone . ( vec_at [Texture] . sc textures had ) img ) } {
        ?? ( _beside around name ) {
            T v → { ?? ( image_decode v ) { T o → { = pic o } F → {} } }
            F → {}
        }
    }
    : b there > . pic width 0
    : i n ( scene_texture sc ( texture_new ( string_data ( _base_name name ) ) pic srgb ) )
    : i is ? there n -1
    : b _s ( dict_set [i] . p known ( string_data key ) is )
    ^ is
}

// Channel c of the picture at (x, y) of a w × h grid laid over it.
inline @ _pic_at Image im ( Slice u ) data i x i y i w i h i c → i {
    : i px ? == w . im width x / * x . im width w
    : i py ? == h . im height y / * y . im height h
    : i ch . im channels
    ^ ( slice_byte data + * + * py . im width px ch ? >= c ch 0 c )
}

// Are the three colours of every pixel one?
@ _pic_is_grey Image im → b {
    ? < . im channels 3 { ^ T } {}
    : ( Slice u ) d ( slice_from_vec [u] . im data )
    : i n * . im width . im height
    : ~ i k 0
    ~ < k n {
        : i at * k . im channels
        : i r ( slice_byte d at )
        ? & <= - r ( slice_byte d + at 1 ) 2 & <= - ( slice_byte d + at 1 ) r 2 & <= - r ( slice_byte d + at 2 ) 2 <= - ( slice_byte d + at 2 ) r 2 {} { ^ F }
        = k + k 1
    }
    ^ T
}

// The normals of a picture of heights.
@ _pic_normals Image im f strength → Image {
    : i w . im width
    : i h . im height
    : ( Slice u ) d ( slice_from_vec [u] . im data )
    : Image out ( image_new w h 3 )
    : ( Slice u ) o ( slice_from_vec [u] . out data )
    : ~ i y 0
    ~ < y h {
        : i up % + y - h 1 h
        : i down % + y 1 h
        : ~ i x 0
        ~ < x w {
            : f dx # f - ( _pic_at im d % + x - w 1 w y w h 0 ) ( _pic_at im d % + x 1 w y w h 0 )
            : f dy # f - ( _pic_at im d x down w h 0 ) ( _pic_at im d x up w h 0 )
            : V3 n ( v3_unit @ V3 { * strength / dx 255.0 * strength / dy 255.0 1.0 } )
            : i at * 3 + * y w x
            ( slice_put [u] o at # u # i + 0.5 * 127.5 + 1.0 . n x )
            ( slice_put [u] o + at 1 # u # i + 0.5 * 127.5 + 1.0 . n y )
            ( slice_put [u] o + at 2 # u # i + 0.5 * 127.5 + 1.0 . n z )
            = x + x 1
        }
        = y + y 1
    }
    ^ out
}

// One picture of up to four others' channels: `from` has a texture (-1: `or`)
// and a channel for each.
@ _pic_joined Scene sc ( Vec i ) tex ( Vec i ) channel ( Vec i ) or → Image {
    : i n ( vec_len [i] tex )
    : ~ i w 1
    : ~ i h 1
    ~ t tex {
        ?? ( vec_get [Texture] . sc textures t ) {
            T x → { ? > . . x img width w { = w . . x img width } {} ? > . . x img height h { = h . . x img height } {} }
            F → {}
        }
    }
    : Image out ( image_new w h n )
    : ( Slice u ) o ( slice_from_vec [u] . out data )
    : ~ i c 0
    ~ < c n {
        ?? ( vec_get [Texture] . sc textures ( vec_at [i] tex c ) ) {
            T x → {
                : Image im . x img
                : ( Slice u ) d ( slice_from_vec [u] . im data )
                : i ch ( vec_at [i] channel c )
                : ~ i y 0
                ~ < y h {
                    : ~ i q 0
                    ~ < q w { ( slice_put [u] o + * n + * y w q c # u ( _pic_at im d q y w h ch ) ) = q + q 1 }
                    = y + y 1
                }
            }
            F → {
                : ~ i k c
                ~ < k * n * w h { ( slice_put [u] o k # u ( vec_at [i] or c ) ) = k + k n }
            }
        }
        = c + c 1
    }
    ^ out
}

// ── names ──

@ __hex i c → i {
    ? & >= c 48 <= c 57 { ^ - c 48 } {}
    : i l | c 32
    ^ ? & >= l 97 <= l 102 - l 87 -1
}

// A URI's text with its %XX put in.
@ _uri_plain ( Slice u ) t → String {
    : i n ( slice_len [u] t )
    : ~ String o ( string_with_cap n )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte t k )
        : i hi ? == c 37 ( __hex ( slice_byte t + k 1 ) ) -1
        : i lo ? >= hi 0 ( __hex ( slice_byte t + k 2 ) ) -1
        ? & >= lo 0 > + hi lo 0 { ( string_push_char o + * 16 hi lo ) = k + k 3 } { ( string_push_char o c ) = k + k 1 }
    }
    ^ o
}
