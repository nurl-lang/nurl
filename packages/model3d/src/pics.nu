// model3d/pics.nu — the pictures a model names by file, each read once, and
// pictures made of others.
//
//   : ~ Pics p ( _pics_new )
//   : i t ( _pics_texture p sc around `wood.png` T )    // -1: not to be had
//
// A picture that cannot be had or read, or cannot be made, stands in the scene
// as a texture of that name with no pixels.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/hash_keyed.nu`
$ `deps/image/src/image.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `textscan.nu`

// How many bytes pictures may unfold to whatever they hold, and for each byte of
// a picture's file: no packed picture says more with one (a byte of deflate
// stands for 1032 at most).
: i PICS_ROOM 67108864
: i PICS_MOST 1032

// `known` has what was made and asked for, by what it was made of; `room` is
// how many bytes of pixels may still be made, `held` how many bytes the
// pictures' files can have between them.
: Pics { ( Dict i ) known i room i held }

@ _pics_new → Pics { ^ ( _pics_of 1152921504606846976 ) }

// …of a package that holds `held` bytes in all.
@ _pics_of i held → Pics { ^ @ Pics { ( dict_new [i] ) PICS_ROOM held } }

// Room for `n` bytes of pixels more?
@ _pics_take inout Pics p i n → b {
    ? | < n 0 > n . p room { ^ F } {}
    = . p room - . p room n
    ^ T
}

@ _image_bytes Image im → i { ^ * * . im width . im height . im channels }

// A texture of that name without pixels; -1.
@ _pics_lost inout Scene sc s name → i {
    : i _n ( scene_texture sc ( texture_new name ( image_new 0 0 4 ) F ) )
    ^ -1
}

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

@ __knows Pics p String key → ?i { ^ ( dict_get [i] . p known ( string_data key ) ) }

@ __learn Pics p String key i is → v { : b _s ( dict_set [i] . p known ( string_data key ) is ) }

@ __key2 s what i a i b2 → String {
    : ~ String k ( string_from what )
    ( string_push_int k a ) ( string_push_char k 32 ) ( string_push_int k b2 )
    ^ k
}

@ _pics_texture inout Pics p inout Scene sc Around around s name b srgb → i {
    : ~ String key ( string_from ? srgb `c ` `n ` )
    ( string_push_str key name )
    ?? ( __knows p key ) { T v → { ^ v } F → {} }
    : ~ String other ( string_from ? srgb `n ` `c ` )
    ( string_push_str other name )
    : ~ Image pic ( image_new 0 0 4 )
    : ~ i had ?? ( __knows p other ) { T v → v F → -1 }
    // the same bytes by whatever name are one picture
    : ~ String same ( string_new )
    ? < had 0 {
        ?? ( _beside around name ) {
            T v → {
                : i n ( vec_len [u] v )
                : i sum ( hash_untrusted_bytes ( slice_from_vec [u] v ) )
                = same ( __key2 ? srgb `=c ` `=n ` n sum )
                : ~ b again F
                ?? ( __knows p same ) {
                    T t → {
                        // bounded: one name, for a name the model says
                        : i is ? & >= t 0 ( _pics_take p n ) t ( _pics_lost sc ( string_data ( _tx_name ( string_bytes ( _base_name name ) ) ) ) )
                        ( __learn p key is )
                        ^ is
                    }
                    F → {}
                }
                ?? ( __knows p ( __key2 ? srgb `=n ` `=c ` n sum ) ) { T t → { = had t = again T } F → {} }
                ? again {} {
                    : i counts ? < n . p held n . p held
                    = . p held - . p held counts
                    = . p room + . p room * PICS_MOST counts
                    ?? ( image_decode v ) { T o → { ? ( _pics_take p ( _image_bytes o ) ) { = pic o } {} } F → {} }
                }
            }
            F → {}
        }
    } {}
    ? >= had 0 {
        : Image o . ( vec_at [Texture] . sc textures had ) img
        // bounded: _pics_take has just asked for it
        ? ( _pics_take p ( _image_bytes o ) ) { = pic ( image_clone o ) } {}
    } {}
    : b there > . pic width 0
    // bounded: one name, for a name the model says
    : i n ( scene_texture sc ( texture_new ( string_data ( _tx_name ( string_bytes ( _base_name name ) ) ) ) pic srgb ) )
    : i is ? there n -1
    ( __learn p key is )
    ? > ( string_len same ) 0 { ( __learn p same is ) } {}
    ^ is
}

// A texture that is read as `from` is: how it goes on past its edges, and between
// its pixels.
@ _pics_like Texture from s name sink Image im b srgb → Texture {
    : ~ Texture x ( texture_new name im srgb )
    = . x wrap_u . from wrap_u
    = . x wrap_v . from wrap_v
    = . x nearest . from nearest
    ^ x
}

// Texture `tex` once more, held at its edges.
@ _pics_clamped inout Pics p inout Scene sc i tex → i {
    : String key ( __key2 `edge ` tex 0 )
    ?? ( __knows p key ) { T v → { ^ v } F → {} }
    // bounded: one at a time, of a picture the scene has
    : Texture t ( mem_dup ( vec_at [Texture] . sc textures tex ) )
    : ~ i is -1
    ? ( _pics_take p ( _image_bytes . t img ) ) {
        // bounded: _pics_take has just asked for it
        : ~ Texture x ( _pics_like t ( string_data . t name ) ( image_clone . t img ) . t srgb )
        = . x wrap_u @ Wrap { Clamp }
        = . x wrap_v @ Wrap { Clamp }
        = is ( scene_texture sc x )
    } { = is ( _pics_lost sc ( string_data . t name ) ) }
    ( __learn p key is )
    ^ is
}

// Texture `tex` as normals: itself, or made of it where it is a picture of
// heights.
@ _pics_bump inout Pics p inout Scene sc i tex → i {
    : String key ( __key2 `bump ` tex 0 )
    ?? ( __knows p key ) { T v → { ^ v } F → {} }
    : ~ i is tex
    ? ( _pics_is_grey p sc tex ) {
        // bounded: one at a time, of a picture the scene has
        : Texture t ( mem_dup ( vec_at [Texture] . sc textures tex ) )
        = is ? ( _pics_take p * 3 * . . t img width . . t img height )
        ( scene_texture sc ( _pics_like t ( string_data . t name ) ( _pic_normals t 2.0 ) F ) )
        ( _pics_lost sc ( string_data . t name ) )
    } {}
    ( __learn p key is )
    ^ is
}

@ _pics_is_grey inout Pics p Scene sc i tex → b {
    : String key ( __key2 `grey ` tex 0 )
    ?? ( __knows p key ) { T v → { ^ == v 1 } F → {} }
    : b is ( _pic_is_grey . ( vec_at [Texture] . sc textures tex ) img )
    ( __learn p key ? is 1 0 )
    ^ is
}

// The channel that says how much of texture `tex` covers, -1 where all does.
@ _pics_cover inout Pics p Scene sc i tex → i {
    : String key ( __key2 `cover ` tex 0 )
    ?? ( __knows p key ) { T v → { ^ v } F → {} }
    : Image im . ( vec_at [Texture] . sc textures tex ) img
    : i c ( _pic_cover im )
    : i is ? & >= c 0 ( __full im c ) -1 c
    ( __learn p key is )
    ^ is
}

// Has the picture a channel of coverage that says nothing: all is there?
@ _pics_whole inout Pics p Scene sc i tex → b {
    ^ & >= ( _pic_cover . ( vec_at [Texture] . sc textures tex ) img ) 0 < ( _pics_cover p sc tex ) 0
}

// Is something read for the first time? `what` says what: a library of
// materials, by its name or by its bytes.
@ _pics_first inout Pics p s what → b { ^ ( dict_set [i] . p known what 1 ) }

@ __full Image im i channel → b {
    : ( Slice u ) d ( slice_from_vec [u] . im data )
    : ~ i k channel
    ~ < k ( slice_len [u] d ) { ? != ( slice_byte d k ) 255 { ^ F } {} = k + k . im channels }
    ^ T
}

// The channel of coverage: the last of two or four.
@ _pic_cover Image im → i { ^ ? == . im channels 2 1 ? == . im channels 4 3 -1 }

// Channel c of the picture at (x, y) of a w × h grid laid over it: 0, 1 and 2
// are its colour, 3 its coverage.
inline @ _pic_at Image im ( Slice u ) data i x i y i w i h i c → i {
    ^ ( slice_byte data + ( __pic_place im x y w h ) ( __pic_part im c ) )
}

inline @ __pic_place Image im i x i y i w i h → i {
    : i px ? == w . im width x / * x . im width w
    : i py ? == h . im height y / * y . im height h
    ^ * + * py . im width px . im channels
}

inline @ __pic_part Image im i c → i { ^ ? < c 3 ? < . im channels 3 0 c - . im channels 1 }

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

// What lies beside the first or the last of n pixels: the other end where the
// picture goes on, the pixel itself where it is held or turned round there.
inline @ __beside i k i n Wrap wrap → i {
    ? & >= k 0 < k n { ^ k } {}
    ^ ?? wrap { Repeat → % + k n n _ → ? < k 0 0 - n 1 }
}

// The normals of a picture of heights.
@ _pic_normals Texture t f strength → Image {
    : Image im . t img
    : i w . im width
    : i h . im height
    : ( Slice u ) d ( slice_from_vec [u] . im data )
    : Image out ( image_new w h 3 )
    : ( Slice u ) o ( slice_from_vec [u] . out data )
    : ~ i y 0
    ~ < y h {
        : i up ( __beside - y 1 h . t wrap_v )
        : i down ( __beside + y 1 h . t wrap_v )
        : ~ i x 0
        ~ < x w {
            : f dx # f - ( _pic_at im d ( __beside - x 1 w . t wrap_u ) y w h 0 ) ( _pic_at im d ( __beside + x 1 w . t wrap_u ) y w h 0 )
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

// ── pictures over one another ──

// Where a picture's square lies on another's: its place (x, y), each from 0 to
// 1, is (xx x + xy y + x0, yx x + yy y + y0) there. `plain`: the very same.
: PicLay { b fits b plain f xx f xy f yx f yy f x0 f y0 }

@ __lay_none → PicLay { ^ @ PicLay { F F 1.0 0.0 0.0 1.0 0.0 0.0 } }

// How the picture that lies as `a` does lies on the one of `b2`. It has to be
// the same over again wherever `a` begins anew, else one picture cannot say
// both.
@ _pic_lay TexRef a TexRef b2 → PicLay {
    ? != . a set . b2 set { ^ ( __lay_none ) } {}
    ? & & == . a su . b2 su == . a sv . b2 sv & & == . a ou . b2 ou == . a ov . b2 ov == . a rot . b2 rot { ^ @ PicLay { T T 1.0 0.0 0.0 1.0 0.0 0.0 } } {}
    ? | == . a su 0.0 == . a sv 0.0 { ^ ( __lay_none ) } {}
    // a turned back and sized back, then sized and turned as b2
    : f ca ( float_cos . a rot )
    : f sa ( float_sin . a rot )
    : f cb ( float_cos . b2 rot )
    : f sb ( float_sin . b2 rot )
    : f u / . b2 su . a su
    : f v / . b2 sv . a sv
    : f xx + * * cb u ca * * sb v sa
    : f xy - * * cb u sa * * sb v ca
    : f yx - * * sb u ca * * cb v sa
    : f yy + * * sb u sa * * cb v ca
    ? & & ( __whole xx ) ( __whole xy ) & ( __whole yx ) ( __whole yy ) {} { ^ ( __lay_none ) }
    : f rx ( float_round xx )
    : f ry ( float_round xy )
    : f sx ( float_round yx )
    : f sy ( float_round yy )
    : f x0 - . b2 ou + * rx . a ou * ry . a ov
    : f y0 - . b2 ov + * sx . a ou * sy . a ov
    ? == 0.0 * 0.0 + x0 y0 {} { ^ ( __lay_none ) }
    ^ @ PicLay { T F rx ry sx sy x0 y0 }
}

// (at most 16 times over: more is no pattern that somebody laid)
@ __whole f x → b { ^ & <= ( float_abs x ) 16.0 <= ( float_abs - x ( float_round x ) ) 1.0e-6 }

@ __wrapped f x Wrap how → f {
    ?? how {
        Clamp → { ^ ( f_max 0.0 ( f_min 0.99999999 x ) ) }
        Mirror → {
            : f t - * 0.5 x ( float_floor * 0.5 x )
            ^ ? < t 0.5 * 2.0 t - 1.99999999 * 2.0 t
        }
        Repeat → { ^ - x ( float_floor x ) }
    }
}

// Where in its data the texture's pixel at (x, y) of a w × h grid of the picture
// that lies on it so begins.
inline @ _pic_under Texture t PicLay l i x i y i w i h → i {
    ? . l plain { ^ ( __pic_place . t img x y w h ) } {}
    ^ ( __pic_far t l x y w h )
}

@ __pic_far Texture t PicLay l i x i y i w i h → i {
    : f px / + 0.5 # f x # f w
    : f py / + 0.5 # f y # f h
    : f qx ( __wrapped + + * . l xx px * . l xy py . l x0 . t wrap_u )
    : f qy ( __wrapped + + * . l yx px * . l yy py . l y0 . t wrap_v )
    : i iw . . t img width
    : i ih . . t img height
    : i ix # i * qx # f iw
    : i iy # i * qy # f ih
    ^ * + * ? >= iy ih - ih 1 iy iw ? >= ix iw - iw 1 ix . . t img channels
}

// How wide (or, for `high`, how high) a grid has to be to show all of the
// texture that lies so.
@ _pic_needs Texture t PicLay l b high → i {
    : i iw . . t img width
    : i ih . . t img height
    ? . l plain { ^ ? high ih iw } {}
    // (a step to the side may go through both of its directions at once)
    ^ + * iw # i ( float_abs ? high . l xy . l xx ) * ih # i ( float_abs ? high . l yy . l yx )
}

// Can one picture that lies as `a` does say what the one of `b2` says, outside of
// its first tile, too?
@ _pics_fit Scene sc TexRef a TexRef b2 → b {
    : PicLay l ( _pic_lay a b2 )
    ? . l fits {} { ^ F }
    ?? ( vec_get [Texture] . sc textures . a tex ) {
        T p → {
            ?? ( vec_get [Texture] . sc textures . b2 tex ) {
                T q → {
                    : b alike & == # i . p wrap_u # i . q wrap_u == # i . p wrap_v # i . q wrap_v
                    : b goes_on & == # i . p wrap_u # i @ Wrap { Repeat } == # i . p wrap_v # i @ Wrap { Repeat }
                    ^ & alike | . l plain goes_on
                }
                F → {}
            }
        }
        F → {}
    }
    ^ T
}

// One picture of up to four textures' channels: `from` has a texture (none:
// the number `or`) and a channel for each. It lies as one of them does, which is
// what comes back; none where they do not lie over one another, or where it
// would unfold to too much.
@ _pics_joined inout Pics p inout Scene sc s name ( Vec TexRef ) from ( Vec i ) channel ( Vec i ) or b srgb → TexRef {
    : i n ( vec_len [TexRef] from )
    : ~ String key ( string_from ? srgb `join c` `join n` )
    : ~ i c 0
    ~ r from {
        ( string_push_char key 32 ) ( string_push_int key . r tex ) ( string_push_char key 46 ) ( string_push_int key ( vec_at [i] channel c ) )
        ? >= . r tex 0 {
            ( string_push_char key 46 ) ( string_push_int key . r set )
            ( string_push_char key 32 ) ( string_push_float key . r su ) ( string_push_char key 32 ) ( string_push_float key . r sv )
            ( string_push_char key 32 ) ( string_push_float key . r ou ) ( string_push_char key 32 ) ( string_push_float key . r ov ) ( string_push_char key 32 ) ( string_push_float key . r rot )
        } { ( string_push_char key 61 ) ( string_push_int key ( vec_at [i] or c ) ) }
        = c + c 1
    }
    // the one that all others lie over
    : ~ i base -1
    : ~ i k 0
    ~ & < base 0 < k n {
        : TexRef a ( vec_at [TexRef] from k )
        ? >= . a tex 0 {
            = base k
            ~ r from { ? & >= . r tex 0 ! ( _pics_fit sc a r ) { = base -1 } {} }
        } {}
        = k + k 1
    }
    : ~ TexRef out ( tex_none )
    ? >= base 0 { = out ( vec_at [TexRef] from base ) } {}
    ?? ( __knows p key ) {
        T v → { ? >= v 0 { = . out tex v ^ out } { ^ ( tex_none ) } }
        F → {}
    }
    : ~ i w 1
    : ~ i h 1
    ~ r from {
        ?? ( vec_get [Texture] . sc textures . r tex ) {
            T x → {
                : PicLay l ( _pic_lay out r )
                : i nw ( _pic_needs x l F )
                : i nh ( _pic_needs x l T )
                ? > nw w { = w nw } {}
                ? > nh h { = h nh } {}
            }
            F → {}
        }
    }
    ? | < base 0 ! ( _pics_take p * n * w h ) {
        : ~ String what ( string_from name )
        ( string_push_str what ` (joined of pictures that do not lie over one another, or that unfold to too much)` )
        ( __learn p key ( _pics_lost sc ( string_data what ) ) )
        ^ ( tex_none )
    } {}
    : Image pic ( image_new w h n )
    {
        : ( Slice u ) o ( slice_from_vec [u] . pic data )
        = c 0
        ~ < c n {
            : TexRef r ( vec_at [TexRef] from c )
            ?? ( vec_get [Texture] . sc textures . r tex ) {
                T x → {
                    : ( Slice u ) d ( slice_from_vec [u] . . x img data )
                    : PicLay l ( _pic_lay out r )
                    : i ch ( __pic_part . x img ( vec_at [i] channel c ) )
                    : ~ i y 0
                    ~ < y h {
                        : ~ i q 0
                        ~ < q w { ( slice_put [u] o + * n + * y w q c # u ( slice_byte d + ( _pic_under x l q y w h ) ch ) ) = q + q 1 }
                        = y + y 1
                    }
                }
                F → {
                    = k c
                    ~ < k * n * w h { ( slice_put [u] o k # u ( vec_at [i] or c ) ) = k + k n }
                }
            }
            = c + c 1
        }
    }
    // bounded: one at a time, of a picture the scene has
    : Texture like ( mem_dup ( vec_at [Texture] . sc textures . out tex ) )
    : i is ( scene_texture sc ( _pics_like like name pic srgb ) )
    ( __learn p key is )
    = . out tex is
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
