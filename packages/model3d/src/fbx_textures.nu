// model3d/fbx_textures.nu — pictures on their way into a scene's materials.
//
// FBX and USD give each property of a material a picture of its own, and say
// which of its channels to read; scene3d keeps roughness and metalness in one
// picture, colour and coverage in one. A `TexPool` holds what was opened, makes
// what a material needs, and makes nothing twice.
//
// Pictures that lie differently on the surface become one where a grid of whole
// tiles holds both; else the second is left out. What is left out or cannot be
// read stands in the scene as a texture of its name without a pixel.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/image/src/image.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `fbx_poly.nu`

: TexSource { String name ? Image img }

: TexPool {
    ( Vec TexSource ) sources
    ( HashMap String i ) names  // a source by its name
    ( HashMap String i ) made  // a scene's texture by what it was made of
    i room  // how many pixels may still be made
    ( Vec i ) lost  // sources that could be read and are in no texture
    i open  // how many pixels more the sources may hold
}

@ tex_pool → TexPool { ^ @ TexPool { ( vec_new [TexSource] ) ( map_new [String i] ) ( map_new [String i] ) 1000000000 ( vec_new [i] ) 268435456 } }

// The material goes without that source.
@ tex_lose TexPool p i source → v { ( vec_push [i] . p lost source ) }

// The sources that are missing, as textures without a pixel, by their names.
// (No material names them; whoever checks the scene finds them.)
@ tex_tell_missing TexPool p inout Scene sc → v {
    : i n ( vec_len [TexSource] . p sources )
    : ( Vec b ) missing ( vec_zeroed [b] n )
    ~ k . p lost { ? & >= k 0 < k n { ( vec_put [b] missing k T ) } {} }
    : ~ i k 0
    ~ < k n {
        ? | ( vec_at [b] missing k ) ! ( tex_there p k ) {
            : i _t ( scene_texture sc ( texture_new ( string_data . ( vec_at [TexSource] . p sources k ) name ) ( image_new 0 0 4 ) T ) )
        } {}
        = k + k 1
    }
}

@ __find ( HashMap String i ) m String key → i {
    ^ ?? ( map_get [String i] m key \ String x → i { ^ ( hash_untrusted_bytes ( string_bytes x ) ) } \ String x String y → b { ^ ( string_eq x y ) } ) { T v → v F → -1 }
}

@ __keep ( HashMap String i ) m String key i v → v {
    : ?i _o ( map_set [String i] m ( string_clone key ) v \ String x → i { ^ ( hash_untrusted_bytes ( string_bytes x ) ) } \ String x String y → b { ^ ( string_eq x y ) } )
}

// The source of that name, -1 where there is none yet.
@ tex_known TexPool p String name → i { ^ ( __find . p names name ) }

// A picture's bytes as a source. One that cannot be read is a source too, one
// without a picture: it is not tried again. (All of them together may hold as
// many pixels as one large picture, and 64 for each of their bytes: a picture of
// nothing unfolds to a thousand times its size.)
@ tex_add inout TexPool p String name ? ( Vec u ) bytes → i {
    : i k ( vec_len [TexSource] . p sources )
    : ~ ? Image im @ ?Image { F }
    ?? bytes { T b → { ? ( __size_is_sane b ) { = im ( image_decode b ) } {} } F → {} }
    ?? im { T x → { ? | | <= . x width 0 <= . x height 0 < ( vec_len [u] . x data ) * * . x width . x height . x channels { = im @ ?Image { F } } {} } F → {} }
    = . p open + . p open * 64 ?? bytes { T b → ( vec_len [u] b ) F → 0 }
    : i pixels ?? im { T x → * . x width . x height F → 0 }
    ? > pixels . p open { = im @ ?Image { F } } { = . p open - . p open pixels }
    ( vec_push [TexSource] . p sources @ TexSource { ( string_clone name ) im } )
    ( __keep . p names name k )
    ^ k
}

// What a PNG's head says of its size is held against the bytes there are:
// deflate packs a row of nothing into a 1000th. (JPEG's reader asks itself.)
@ __size_is_sane ( Vec u ) b → b {
    : i n ( vec_len [u] b )
    : ( Slice u ) d ( slice_from_vec [u] b )
    ? & > n 24 & == ( slice_byte d 0 ) 137 == ( slice_byte d 1 ) 80 {
        : i w ( __be32 d 16 )
        : i h ( __be32 d 20 )
        ^ & & & > w 0 > h 0 < w 65536 & < h 65536 < * w h + 1048576 * 1100 n
    } {}
    ^ & > n 24 & == ( slice_byte d 0 ) 255 == ( slice_byte d 1 ) 216
}

@ __be32 ( Slice u ) d i at → i { ^ | | | << ( slice_byte d at ) 24 << ( slice_byte d + at 1 ) 16 << ( slice_byte d + at 2 ) 8 ( slice_byte d + at 3 ) }

@ tex_there TexPool p i source → b {
    ? | < source 0 >= source ( vec_len [TexSource] . p sources ) { ^ F } {}
    ^ ?? . ( vec_at [TexSource] . p sources source ) img { T _ → T F → F }
}

// How a picture is read: its wrapping, and whether pixels show.
: TexWay { Wrap u Wrap v b nearest }

@ tex_way → TexWay { ^ @ TexWay { @ Wrap { Repeat } @ Wrap { Repeat } F } }

@ __way_key String k TexWay w → v {
    ( string_push_char k + 65 # i . w u )
    ( string_push_char k + 65 # i . w v )
    ( string_push_char k ? . w nearest 78 76 )
}

@ __put_texture inout TexPool p inout Scene sc String key i source Image im b srgb TexWay w → i {
    : ~ Texture t ( texture_new ( string_data . ( vec_at [TexSource] . p sources source ) name ) im srgb )
    = . t wrap_u . w u
    = . t wrap_v . w v
    = . t nearest . w nearest
    : i k ( scene_texture sc t )
    ( __keep . p made key k )
    ^ k
}

// Room for a picture that is made.
@ __room inout TexPool p i pixels → b {
    ? > pixels . p room { ^ F } {}
    = . p room - . p room pixels
    ^ T
}

// The source as it is. -1 where it has no picture.
@ tex_plain inout TexPool p inout Scene sc i source b srgb TexWay w → i {
    ? ( tex_there p source ) {} { ^ -1 }
    : String key ( string_from ? srgb `c` `n` )
    ( string_push_int key source )
    ( __way_key key w )
    : i had ( __find . p made key )
    ? >= had 0 { ^ had } {}
    ^ ?? . ( vec_at [TexSource] . p sources source ) img {
        T im → {
            ? ( __room p * . im width . im height ) {} { ( tex_lose p source ) ^ -1 }
            ( __put_texture p sc key source ( image_clone im ) srgb w )
        }
        F → -1
    }
}

// One channel of a source, 0 … 3 for r g b a, 4 for how light it is, then times
// `scale` plus `bias`. A source of -1 is `bias` everywhere.
: TexChannel { i source i channel f scale f bias }

@ tex_channel i source i channel → TexChannel { ^ @ TexChannel { source channel 1.0 0.0 } }

@ tex_channel_of f x → TexChannel { ^ @ TexChannel { -1 0 0.0 x } }

// A channel's byte at the place that is (x, y) of w × h.
@ __channel_at Image im TexChannel c i x i y i w i h → i {
    : i px ? == w . im width x / * x . im width w
    : i py ? == h . im height y / * y . im height h
    : i ch . im channels
    : i at * ch + * py . im width px
    : ( Vec u ) d . im data
    : ~ i v 255
    ? == . c channel 4 {
        = v ? < ch 3 # i ( vec_at [u] d at ) / + + * 54 # i ( vec_at [u] d at ) * 183 # i ( vec_at [u] d + at 1 ) * 19 # i ( vec_at [u] d + at 2 ) 256
    } {
        ? == . c channel 3 { ? | == ch 4 == ch 2 { = v # i ( vec_at [u] d + at - ch 1 ) } {} } { = v # i ( vec_at [u] d + at ? < ch 3 0 . c channel ) }
    }
    ? & == . c scale 1.0 == . c bias 0.0 { ^ v } {}
    ^ ( whole_within + 0.5 + * # f v . c scale * 255.0 . c bias 0 255 )
}

@ __channel_key String k TexChannel c → v {
    ( string_push_char k 124 ) ( string_push_int k . c source ) ( string_push_char k 46 ) ( string_push_int k . c channel )
    ( string_push_char k 42 ) ( string_push_float k . c scale ) ( string_push_char k 43 ) ( string_push_float k . c bias )
}

@ __image_of TexPool p i source → Image {
    : Image none ( image_new 1 1 1 )
    ? ( tex_there p source ) {} { ^ none }
    ^ ?? . ( vec_at [TexSource] . p sources source ) img { T im → ( image_clone im ) F → none }
}

// Where a place of one picture is in another: u' = a·u + b·v + x,
// v' = c·u + d·v + y.
: TexMap { f a f b f c f d f x f y }

@ __map_one → TexMap { ^ @ TexMap { 1.0 0.0 0.0 1.0 0.0 0.0 } }

// From the coordinates to the picture.
@ __map_of TexRef r → TexMap {
    : f c ( float_cos . r rot )
    : f n ( float_sin . r rot )
    ^ @ TexMap { * c . r su - 0.0 * n . r sv * n . r su * c . r sv . r ou . r ov }
}

@ __map_after TexMap p TexMap q → TexMap {
    ^ @ TexMap {
        + * . p a . q a * . p b . q c + * . p a . q b * . p b . q d + * . p c . q a * . p d . q c + * . p c . q b * . p d . q d
        + + * . p a . q x * . p b . q y . p x + + * . p c . q x * . p d . q y . p y
    }
}

// (one that lays the whole picture on a line has no way back: all numbers 0)
@ __map_back TexMap m → TexMap {
    : f det - * . m a . m d * . m b . m c
    ? > ( float_abs det ) 1.0e-12 {} { ^ @ TexMap { 0.0 0.0 0.0 0.0 0.0 0.0 } }
    : f a / . m d det
    : f b0 - 0.0 / . m b det
    : f c - 0.0 / . m c det
    : f d / . m a det
    ^ @ TexMap { a b0 c d - 0.0 + * a . m x * b0 . m y - 0.0 + * c . m x * d . m y }
}

@ __is_near f a f b0 → b { ^ < ( float_abs - a b0 ) 1.0e-6 }

@ __map_same TexMap p TexMap q → b {
    ^ & & & ( __is_near . p a . q a ) ( __is_near . p b . q b ) & ( __is_near . p c . q c ) ( __is_near . p d . q d ) & ( __is_near . p x . q x ) ( __is_near . p y . q y )
}

@ __is_whole f x → b { ^ & < ( float_abs x ) 4096.0 ( __is_near x ( float_floor + x 0.5 ) ) }

// Does a tile hold whole tiles of the other picture, so that both go on alike?
@ __map_tiles TexMap m → b {
    ^ & & & ( __is_whole . m a ) ( __is_whole . m b ) & ( __is_whole . m c ) ( __is_whole . m d ) > ( float_abs - * . m a . m d * . m b . m c ) 0.5
}

@ __map_key String k TexMap m → v {
    : ( Vec f ) all ( vec_with_cap [f] 6 )
    ( vec_push [f] all . m a ) ( vec_push [f] all . m b ) ( vec_push [f] all . m c ) ( vec_push [f] all . m d ) ( vec_push [f] all . m x ) ( vec_push [f] all . m y )
    ~ x all { ( string_push_char k 44 ) ( string_push_float k x ) }
}

// A picture of up to four channels, each from a source of its own; as large as
// the largest of them. `n`: how many channels it gets.
@ tex_mix inout TexPool p inout Scene sc TexChannel r TexChannel g TexChannel b0 TexChannel a i n b srgb TexWay w → i {
    ^ ( __mix p sc r g b0 a n srgb w ( __map_one ) ( __map_one ) 0 )
}

// How a picture lies on the surface.
: TexLay { TexRef at TexWay way }

// …of sources that lie differently: the channels in `second` (1 r, 2 g, 4 b,
// 8 a) as `two`, the rest as `one`. No texture where no tile holds both, or
// there is no room. Outside of the picture `one` says what comes.
@ tex_join inout TexPool p inout Scene sc TexChannel r TexChannel g TexChannel b0 TexChannel a i n b srgb TexLay one TexLay two i second → TexRef {
    : TexMap m1 ( __map_of . one at )
    : TexMap m2 ( __map_of . two at )
    ? != . . one at set . . two at set { ^ ( tex_none ) } {}
    : ~ TexRef out . one at
    ? ( __map_same m1 m2 ) { = . out tex ( tex_mix p sc r g b0 a n srgb . one way ) ^ out } {}
    ? & ( __repeats . one way ) ( __repeats . two way ) {} { ^ ( tex_none ) }
    : TexMap m21 ( __map_after m2 ( __map_back m1 ) )
    ? ( __map_tiles m21 ) { = . out tex ( __mix p sc r g b0 a n srgb . one way ( __map_one ) m21 second ) ^ out } {}
    : TexMap m12 ( __map_after m1 ( __map_back m2 ) )
    ? ( __map_tiles m12 ) {
        = out . two at
        = . out tex ( __mix p sc r g b0 a n srgb . one way m12 ( __map_one ) second )
        ^ out
    } {}
    ? & ( __map_tiles m1 ) ( __map_tiles m2 ) {
        = out ( tex_ref ( __mix p sc r g b0 a n srgb . one way m1 m2 second ) )
        = . out set . . one at set
        ^ out
    } {}
    ^ ( tex_none )
}

@ __repeats TexWay w → b { ^ & == 0 # i . w u == 0 # i . w v }

// How many pixels the picture that is made needs across (down) for one of
// `w` × `h` that is moved, so that none of its own is passed over; what is
// asked for by a scale alone ends at 8192.
@ __across_of Image im TexMap m → i {
    : f x ( f_max * ( float_abs . m a ) # f . im width * ( float_abs . m c ) # f . im height )
    ^ ( __most . im width ( whole_within x 1 8192 ) )
}

@ __down_of Image im TexMap m → i {
    : f x ( f_max * ( float_abs . m b ) # f . im width * ( float_abs . m d ) # f . im height )
    ^ ( __most . im height ( whole_within x 1 8192 ) )
}

@ __mix inout TexPool p inout Scene sc TexChannel r TexChannel g TexChannel b0 TexChannel a i n b srgb TexWay w TexMap m1 TexMap m2 i second → i {
    : String key ( string_from ? srgb `C` `N` )
    ( string_push_int key n )
    ( __channel_key key r ) ( __channel_key key g ) ( __channel_key key b0 ) ( __channel_key key a )
    ( __way_key key w )
    ? != second 0 { ( string_push_int key second ) ( __map_key key m1 ) ( __map_key key m2 ) } {}
    : i had ( __find . p made key )
    ? >= had 0 { ^ had } {}
    : Image ir ( __image_of p . r source )
    : Image ig ( __image_of p . g source )
    : Image ib ( __image_of p . b0 source )
    : Image ia ( __image_of p . a source )
    : TexMap mr ? == 0 & second 1 m1 m2
    : TexMap mg ? == 0 & second 2 m1 m2
    : TexMap mb ? == 0 & second 4 m1 m2
    : TexMap ma ? == 0 & second 8 m1 m2
    : i wd ( __most ( __most ( __across_of ir mr ) ( __across_of ig mg ) ) ( __most ( __across_of ib mb ) ( __across_of ia ma ) ) )
    : i ht ( __most ( __most ( __down_of ir mr ) ( __down_of ig mg ) ) ( __most ( __down_of ib mb ) ( __down_of ia ma ) ) )
    : ~ i named -1
    ? ( tex_there p . r source ) { = named . r source } {}
    ? & < named 0 ( tex_there p . g source ) { = named . g source } {}
    ? & < named 0 ( tex_there p . b0 source ) { = named . b0 source } {}
    ? & < named 0 ( tex_there p . a source ) { = named . a source } {}
    ? | < named 0 ! ( __room p * wd ht ) { ^ -1 } {}
    : ( Vec u ) out ( vec_with_cap [u] * * wd ht n )
    ? != second 0 {
        : ~ i y 0
        ~ < y ht {
            : ~ i x 0
            ~ < x wd {
                ( vec_push [u] out # u ( __moved ir r mr x y wd ht ) )
                ( vec_push [u] out # u ( __moved ig g mg x y wd ht ) )
                ( vec_push [u] out # u ( __moved ib b0 mb x y wd ht ) )
                ? == n 4 { ( vec_push [u] out # u ( __moved ia a ma x y wd ht ) ) } {}
                = x + x 1
            }
            = y + y 1
        }
        ^ ( __put_texture p sc key named ( image_of wd ht n out ) srgb w )
    } {}
    : ~ i y 0
    ~ < y ht {
        : ~ i x 0
        ~ < x wd {
            ( vec_push [u] out # u ( __mixed ir r x y wd ht ) )
            ( vec_push [u] out # u ( __mixed ig g x y wd ht ) )
            ( vec_push [u] out # u ( __mixed ib b0 x y wd ht ) )
            ? == n 4 { ( vec_push [u] out # u ( __mixed ia a x y wd ht ) ) } {}
            = x + x 1
        }
        = y + y 1
    }
    ^ ( __put_texture p sc key named ( image_of wd ht n out ) srgb w )
}

@ __mixed Image im TexChannel c i x i y i w i h → i {
    ? < . c source 0 { ^ ( whole_within + 0.5 * 255.0 . c bias 0 255 ) } {}
    ^ ( __channel_at im c x y w h )
}

// The channel at the middle of pixel (x, y) of w × h, in a picture that repeats.
@ __moved Image im TexChannel c TexMap m i x i y i w i h → i {
    ? < . c source 0 { ^ ( __mixed im c x y w h ) } {}
    : f u / + 0.5 # f x # f w
    : f v / + 0.5 # f y # f h
    : f s + + * . m a u * . m b v . m x
    : f t + + * . m c u * . m d v . m y
    : i px ( whole_within * - s ( float_floor s ) # f . im width 0 - . im width 1 )
    : i py ( whole_within * - t ( float_floor t ) # f . im height 0 - . im height 1 )
    ^ ( __channel_at im c px py . im width . im height )
}

@ __most i a i b → i { ^ ? > a b a b }

// What a channel's numbers are like: how many were looked at, how many are not
// full, how many are neither full nor nothing.
: TexSeen { i seen i some i between }

@ __look Image im TexChannel c i step → TexSeen {
    : i n * . im width . im height
    : i wd . im width
    : i ch . im channels
    : ~ i k 0
    : ~ i some 0
    : ~ i between 0
    ? & & == . c scale 1.0 == . c bias 0.0 | == . c channel 0 & >= ch 3 < . c channel ch {
        : ( Slice u ) d ( slice_from_vec [u] . im data )
        : i by * step ch
        : i end * n ch
        = k . c channel
        ~ < k end {
            : i v ( slice_byte d k )
            ? < v 255 { = some + some 1 ? & > v 8 < v 247 { = between + between 1 } {} } {}
            = k + k by
        }
    } {
        ~ < k n {
            : i v ( __channel_at im c % k wd / k wd wd . im height )
            ? < v 255 { = some + some 1 ? & > v 8 < v 247 { = between + between 1 } {} } {}
            = k + k step
        }
    }
    ^ @ TexSeen { / + n - step 1 step some between }
}

// Does the picture's alpha say anything: 0 no, 1 only on and off, 2 between.
@ tex_alpha TexPool p TexChannel c → i {
    ? ( tex_there p . c source ) {} { ^ 0 }
    ^ ?? . ( vec_at [TexSource] . p sources . c source ) img {
        T im → {
            : i n * . im width . im height
            // (a picture without an alpha has one number for all of it)
            : b one & == . c channel 3 & != . im channels 4 != . im channels 2
            : i step ? one n + 1 / n 65536
            : ~ TexSeen s ( __look im c step )
            // a few pixels show that something is there, only all of them that nothing is
            ? & == . s some 0 & > step 1 ! one { = s ( __look im c 1 ) } {}
            // (the soft rim of a cut-out leaf is no glass)
            ? == . s some 0 0 ? > * 10 . s between . s seen 2 1
        }
        F → 0
    }
}

// Is it a normal map: mostly blue, red and green about the middle?
@ tex_is_normals TexPool p i source → b {
    ? ( tex_there p source ) {} { ^ F }
    ^ ?? . ( vec_at [TexSource] . p sources source ) img {
        T im → {
            : i ch . im channels
            ? < ch 3 F {
                : i n * . im width . im height
                : i step + 1 / n 4096
                : ~ i r 0
                : ~ i g 0
                : ~ i b 0
                : ~ i seen 0
                : ~ i k 0
                ~ < k n {
                    = r + r # i ( vec_at [u] . im data * ch k )
                    = g + g # i ( vec_at [u] . im data + * ch k 1 )
                    = b + b # i ( vec_at [u] . im data + * ch k 2 )
                    = seen + seen 1
                    = k + k step
                }
                & & & > r * 96 seen < r * 160 seen & > g * 96 seen < g * 160 seen > b * 176 seen
            }
        }
        F → F
    }
}

// A texture's place, told for v upwards: what the coordinates are scaled and
// turned by (radians, counter-clockwise), and where (0, 1) goes.
@ tex_placed i tex i set f su f sv f turn V2 corner → TexRef {
    ^ @ TexRef { tex set su sv . corner x - 1.0 . corner y - 0.0 turn }
}

// A picture beside the model, by the name a file gives it: as it stands, then
// without the way out of the model's folder, then by its last part alone.
@ tex_open Around a String name → ?( Vec u ) {
    ?? ( around_open a ( string_data name ) ) { T b → { ^ @ ?( Vec u ) { T b } } F → {} }
    : ( Slice u ) n ( string_bytes name )
    : i len ( slice_len [u] n )
    : ~ i at 0
    : ~ b more T
    ~ more {
        ? & == ( slice_byte n at ) 46 | == ( slice_byte n + at 1 ) 47 == ( slice_byte n + at 1 ) 92 { = at + at 2 } {
            ? & & == ( slice_byte n at ) 46 == ( slice_byte n + at 1 ) 46 | == ( slice_byte n + at 2 ) 47 == ( slice_byte n + at 2 ) 92 { = at + at 3 } { = more F }
        }
    }
    ? > at 0 {
        : String t ( string_from_slice n at - len at )
        ?? ( around_open a ( string_data t ) ) { T b → { ^ @ ?( Vec u ) { T b } } F → {} }
    } {}
    : ~ i from 0
    : ~ i k 0
    ~ < k len { : i c ( slice_byte n k ) ? | == c 47 == c 92 { = from + k 1 } {} = k + k 1 }
    ? & == from 0 > len 0 { ^ @ ?( Vec u ) { F } } {}
    : String last ( string_from_slice n from - len from )
    ?? ( around_open a ( string_data last ) ) { T b → { ^ @ ?( Vec u ) { T b } } F → {} }
    : String sub ( string_from `textures/` )
    ( string_append sub last )
    ^ ( around_open a ( string_data sub ) )
}
