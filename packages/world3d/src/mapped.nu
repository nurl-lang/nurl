// world3d/mapped.nu — worlds out of maps that people bring, and where those maps are kept.
//
// What is kept is the picture itself, how many metres a place of it is, and where it is from; the world is made from that
// each time anew. Its number is drawn by chance and far too long to be guessed: who has it can go there.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/random.nu`
$ `stdlib/std/float.nu`
$ `deps/image/src/image.nu`
$ `deps/topomap/src/topomap.nu`
$ `deps/worldgen/src/given.nu`
$ `deps/worldgen/src/road.nu`
$ `fly.nu`

// Seeds are below this, and the numbers of maps above.
: i FIRST_MAP 1099511627776

// So many maps are kept at most, each of so many bytes and places at most.
: i MAPS_KEPT 200

: i MAP_BYTES 10000000

: i MAP_PLACES 6000000

: MapKept { Image picture f metre String from }

@ __path_of s dir i id s what → String {
    : ~ String o ( string_from dir )
    ( string_push_str o `/` ) ( string_push_int o id ) ( string_push_str o what )
    ^ o
}

// The size that the head of a picture tells, w × h, before anything is made room for; 0 where it is no PNG or JPEG.
@ _told_places ( Vec u ) b → i {
    : i n ( vec_len [u] b )
    // (the decoder takes no PNG whose first piece is not its head, and none with two)
    ? & & > n 24 & == # i ( vec_at [u] b 0 ) 137 == # i ( vec_at [u] b 1 ) 80 == ( __big b 12 4 ) 1229472850 { ^ * ( __big b 16 4 ) ( __big b 20 4 ) } {}
    ? & > n 24 & == # i ( vec_at [u] b 0 ) 255 == # i ( vec_at [u] b 1 ) 216 {
        : ~ i at 2
        ~ < + at 9 n {
            ? != # i ( vec_at [u] b at ) 255 { ^ 0 } {}
            : i kind # i ( vec_at [u] b + at 1 )
            ? & & >= kind 192 <= kind 207 & != kind 196 & != kind 200 != kind 204 { ^ * ( __big b + at 5 2 ) ( __big b + at 7 2 ) } {}
            = at + + at 2 ( __big b + at 2 2 )
        }
    } {}
    ^ 0
}

@ __big ( Vec u ) b i at i n → i { : ~ i v 0 : ~ i k 0 ~ < k n { = v + * v 256 # i ( vec_at [u] b + at k ) = k + k 1 } ^ v }

// What somebody wrote, without what would end a text in JSON, and not longer than a line.
@ _plain s text → String {
    : ~ String o ( string_new )
    : ( Slice u ) b ( slice_of_str text )
    : ~ i k 0
    ~ & < k ( slice_len [u] b ) < k 120 { : i c # i ( slice_at [u] b k ) ? & & >= c 32 != c 34 & != c 92 < c 127 { ( string_push_char o c ) } {} = k + k 1 }
    ^ o
}

// A map that somebody brings: its number, or why it is not taken. `metre` 0: to be found out.
@ map_keep s dir ( Vec u ) bytes f metre s from → !i String {
    ? > ( vec_len [u] bytes ) MAP_BYTES { ^ @ !i String { F ( string_from `the picture is larger than ten megabytes` ) } } {}
    : i told ( _told_places bytes )
    ? | < told 1 > told MAP_PLACES { ^ @ !i String { F ( string_from ? < told 1 `it is no PNG or JPEG picture` `the picture has more than six million dots` ) } } {}
    : Image im ?? ( image_decode bytes ) { T x → x F → { ^ @ !i String { F ( string_from `the picture cannot be read` ) } } }
    : s why ( topo_refuses im )
    ? > ( nurl_str_len why ) 0 { ^ @ !i String { F ( string_from why ) } } {}
    : f found ? > metre 0.0 metre ( topo_scale im )
    ? == found 0.0 { ^ @ !i String { F ( string_from `scale` ) } } {}
    : f wide * found # f ? > . im width . im height . im width . im height
    ? | < wide 700.0 > wide 8192.0 { ^ @ !i String { F ( string_from `the map has to show between 0.7 and 8.2 kilometres` ) } } {}
    ?? ( dir_create_all dir ) { T _ → {} F _ → { ^ @ !i String { F ( string_from `there is no place to keep maps` ) } } }
    : i many ?? ( dir_list dir ) { T all → ( vec_len [String] all ) F _ → 0 }
    // (two files each)
    ? >= many * 2 MAPS_KEPT { ^ @ !i String { F ( string_from `there is no room for more maps` ) } } {}
    : i id + FIRST_MAP & ( rand_u64 ) 1125899906842623
    : ~ String note ( string_new )
    ( string_push_float note found ) ( string_push_str note `\n` ) ( string_append note ( _plain from ) ) ( string_push_str note `\n` )
    : String part ( __path_of dir id `.part` )
    : String beside ( __path_of dir id `.txt` )
    : b written ?? ( write_file ( string_data beside ) ( string_data note ) ) {
        T _ → ?? ( write_file_bytes ( string_data part ) bytes ) {
            T _ → ?? ( fs_rename ( string_data part ) ( string_data ( __path_of dir id `.map` ) ) ) { T _ → T F _ → F }
            F _ → F
        }
        F _ → F
    }
    ? written { ^ @ !i String { T id } } {}
    // (nothing is left of what could not be written whole)
    : b _a ?? ( file_delete ( string_data part ) ) { T _ → T F _ → F }
    : b _b ?? ( file_delete ( string_data beside ) ) { T _ → T F _ → F }
    ^ @ !i String { F ( string_from `the map could not be written down` ) }
}

@ map_is_kept s dir i id → b { ^ & >= id FIRST_MAP ( file_exists ( string_data ( __path_of dir id `.map` ) ) ) }

@ map_kept s dir i id → ?MapKept {
    ? ( map_is_kept dir id ) {} { ^ @ ?MapKept { F } }
    : ( Vec u ) bytes ?? ( read_file_bytes ( string_data ( __path_of dir id `.map` ) ) ) { T b → b F _ → { ^ @ ?MapKept { F } } }
    : Image im ?? ( image_decode bytes ) { T x → x F → { ^ @ ?MapKept { F } } }
    : String note ?? ( read_file ( string_data ( __path_of dir id `.txt` ) ) ) { T t → t F _ → ( string_from `2` ) }
    : ( Vec String ) lines ( string_split note `\n` )
    : f metre ?? ( string_to_float ( vec_at [String] lines 0 ) ) { T x → x F _ → 2.0 }
    ^ @ ?MapKept { T @ MapKept { im metre ? > ( vec_len [String] lines ) 1 ( string_clone ( vec_at [String] lines 1 ) ) ( string_new ) } }
}

// A place beyond the picture's edge is as far inside it again. (The outermost few rows of it tell nothing of their own.)
@ __folded f x f wide → f {
    : f low 3.0
    : f high - wide 4.0
    : ~ f v x
    ? < v low { = v - * 2.0 low v } {}
    ? > v high { = v - * 2.0 high v } {}
    ^ ( f_clamp v low high )
}

// The world of a map. The land is a square as wide as the longer side of the picture, which lies in its middle; what the
// picture does not reach is laid out as its mirror image.
@ fly_mapped GpuKit kit i id MapKept kept → FlyPack {
    : TopoMap m ( topo_read . kept picture . kept metre 5.0 )
    : f longer * . m metre # f ? > . m w . m h . m w . m h
    : ~ Plan p ( plan_new id )
    = . p n 2048
    = . p size * 256.0 ( float_ceil / longer 256.0 )
    : ~ f low 1.0e9
    : ~ f high -1.0e9
    ~ y . m height { = low ( f_min low # f y ) = high ( f_max high # f y ) }
    = . p relief ( f_clamp * 1.6 - high low 90.0 400.0 )
    = . p trees + high 400.0
    = . p snow 5000.0
    = . p autumn 0.0
    : i n . p n
    : f cell ( plan_cell p )
    : f half * 0.5 . p size
    : ~ ( Vec f32 ) height ( vec_with_cap [f32] * n n )
    : ~ ( Vec f32 ) lake ( vec_with_cap [f32] * n n )
    : ~ ( Vec u ) ground ( vec_with_cap [u] * n n )
    : ~ ( Vec u ) open ( vec_with_cap [u] * n n )
    : ~ i k 0
    ~ < k * n n {
        : f x ( __folded + * 0.5 # f . m w / - * cell # f % k n half . m metre # f . m w )
        : f z ( __folded + * 0.5 # f . m h / - * cell # f / k n half . m metre # f . m h )
        : i x0 # i x
        : i z0 # i z
        : i x1 ? < x0 - . m w 1 + x0 1 x0
        : i z1 ? < z0 - . m h 1 + z0 1 z0
        : f a - x # f x0
        : f top ( f_lerp # f ( vec_at [f32] . m height + * z0 . m w x0 ) # f ( vec_at [f32] . m height + * z0 . m w x1 ) a )
        : f bottom ( f_lerp # f ( vec_at [f32] . m height + * z1 . m w x0 ) # f ( vec_at [f32] . m height + * z1 . m w x1 ) a )
        ( vec_push [f32] height # f32 ( f_lerp top bottom - z # f z0 ) )
        : i q + * # i + z 0.5 . m w # i + x 0.5
        ( vec_push [f32] lake ( vec_at [f32] . m water q ) )
        : i g # i ( vec_at [u] . m ground q )
        ( vec_push [u] ground # u ?? g { 2 → SOIL_BOGGY 6 → SOIL_BOGGY 3 → SOIL_MOIST 4 → SOIL_ROCKY 5 → SOIL_OPEN 7 → SOIL_OPEN 8 → SOIL_OPEN _ → SOIL_ANY } )
        ( vec_push [u] open # u ? | | == g GROUND_FIELD == g GROUND_GREEN | == g GROUND_SAND == g GROUND_OPEN_MIRE 1 0 )
        = k + k 1
    }
    : World w ( world_given kit p @ Given { height lake ground } )
    : ~ ( Vec Road ) roads ( vec_new [Road] )
    ~ a . m ways {
        : ( Vec V2 ) line . a line
        : ~ ( Vec V3 ) way ( vec_new [V3] )
        ~ q line { ( vec_push [V3] way ( v3 * . m metre - . q x * 0.5 # f . m w 0.0 * . m metre - . q y * 0.5 # f . m h ) ) }
        : Road r ( road_along w way ? . a main 5.0 3.4 )
        ( vec_push [Road] roads r )
    }
    ( roads_level w roads )
    ^ ( _fly_of kit w ( places_of w 0.0 ) roads open ( string_data . kept from ) )
}
