// model3d/fbx_textures.nu — pictures on their way into a scene's materials.
//
// FBX and USD give each property of a material a picture of its own, and say
// which of its channels to read; scene3d keeps roughness and metalness in one
// picture, colour and coverage in one. A `TexPool` holds what was opened, makes
// what a material needs, and makes nothing twice.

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
}

@ tex_pool → TexPool { ^ @ TexPool { ( vec_new [TexSource] ) ( map_new [String i] ) ( map_new [String i] ) 1000000000 } }

@ __find ( HashMap String i ) m String key → i {
    ^ ?? ( map_get [String i] m key \ String x → i { ^ ( hash_untrusted_bytes ( string_bytes x ) ) } \ String x String y → b { ^ ( string_eq x y ) } ) { T v → v F → -1 }
}

@ __keep ( HashMap String i ) m String key i v → v {
    : ?i _o ( map_set [String i] m ( string_clone key ) v \ String x → i { ^ ( hash_untrusted_bytes ( string_bytes x ) ) } \ String x String y → b { ^ ( string_eq x y ) } )
}

// The source of that name, -1 where there is none yet.
@ tex_known TexPool p String name → i { ^ ( __find . p names name ) }

// A picture's bytes as a source. One that cannot be read is a source too, one
// without a picture: it is not tried again.
@ tex_add inout TexPool p String name ? ( Vec u ) bytes → i {
    : i k ( vec_len [TexSource] . p sources )
    : ~ ? Image im @ ?Image { F }
    ?? bytes { T b → { ? ( __size_is_sane b ) { = im ( image_decode b ) } {} } F → {} }
    ?? im { T x → { ? | | <= . x width 0 <= . x height 0 < ( vec_len [u] . x data ) * * . x width . x height . x channels { = im @ ?Image { F } } {} } F → {} }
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
        T im → ? ( __room p * . im width . im height ) ( __put_texture p sc key source ( image_clone im ) srgb w ) -1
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

// A picture of up to four channels, each from a source of its own; as large as
// the largest of them. `n`: how many channels it gets.
@ tex_mix inout TexPool p inout Scene sc TexChannel r TexChannel g TexChannel b0 TexChannel a i n b srgb TexWay w → i {
    : String key ( string_from ? srgb `C` `N` )
    ( string_push_int key n )
    ( __channel_key key r ) ( __channel_key key g ) ( __channel_key key b0 ) ( __channel_key key a )
    ( __way_key key w )
    : i had ( __find . p made key )
    ? >= had 0 { ^ had } {}
    : Image ir ( __image_of p . r source )
    : Image ig ( __image_of p . g source )
    : Image ib ( __image_of p . b0 source )
    : Image ia ( __image_of p . a source )
    : i wd ( __most ( __most . ir width . ig width ) ( __most . ib width . ia width ) )
    : i ht ( __most ( __most . ir height . ig height ) ( __most . ib height . ia height ) )
    : ~ i named -1
    ? ( tex_there p . r source ) { = named . r source } {}
    ? & < named 0 ( tex_there p . g source ) { = named . g source } {}
    ? & < named 0 ( tex_there p . b0 source ) { = named . b0 source } {}
    ? & < named 0 ( tex_there p . a source ) { = named . a source } {}
    ? | < named 0 ! ( __room p * wd ht ) { ^ -1 } {}
    : ( Vec u ) out ( vec_with_cap [u] * * wd ht n )
    : ~ i y 0
    ~ < y ht {
        : ~ i x 0
        ~ < x wd {
            ( vec_push [u] out # u ( __mixed p ir r x y wd ht ) )
            ( vec_push [u] out # u ( __mixed p ig g x y wd ht ) )
            ( vec_push [u] out # u ( __mixed p ib b0 x y wd ht ) )
            ? == n 4 { ( vec_push [u] out # u ( __mixed p ia a x y wd ht ) ) } {}
            = x + x 1
        }
        = y + y 1
    }
    ^ ( __put_texture p sc key named ( image_of wd ht n out ) srgb w )
}

@ __mixed TexPool p Image im TexChannel c i x i y i w i h → i {
    ? < . c source 0 { ^ ( whole_within + 0.5 * 255.0 . c bias 0 255 ) } {}
    ^ ( __channel_at im c x y w h )
}

@ __most i a i b → i { ^ ? > a b a b }

// Does the picture's alpha say anything: 0 no, 1 only on and off, 2 between.
@ tex_alpha TexPool p TexChannel c → i {
    ? ( tex_there p . c source ) {} { ^ 0 }
    ^ ?? . ( vec_at [TexSource] . p sources . c source ) img {
        T im → {
            : i n * . im width . im height
            : i step + 1 / n 65536
            : ~ i k 0
            : ~ i some 0
            : ~ i between 0
            : ~ i seen 0
            ~ < k n {
                : i v ( __channel_at im c % k . im width / k . im width . im width . im height )
                ? < v 255 { = some + some 1 } {}
                ? & > v 8 < v 247 { = between + between 1 } {}
                = seen + seen 1
                = k + k step
            }
            // (the soft rim of a cut-out leaf is no glass)
            ? == some 0 0 ? > * 10 between seen 2 1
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
