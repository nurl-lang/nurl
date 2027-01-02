// world3d/fly.nu — a made world as numbers that a graphics card draws from in real
// time: the backdrop of a game.
//
// The world goes out in one piece: four bytes that say how long the JSON behind them
// is, the JSON, and lists of numbers at the places it names. Heights and water are two
// bytes a place, trees eight bytes each, sorted into squares and shuffled within them, so
// that the first tenth of a square is a thinner wood of the same kind.

$ `stdlib/std/par.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `deps/gpukit/src/checked.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `deps/worldgen/src/places.nu`
$ `deps/worldgen/src/road.nu`
$ `deps/worldgen/src/boulders.nu`
$ `built.nu`
$ `deps/worldgen/src/worldgen.nu`
$ `deps/worldgen/src/sites.nu`
$ `deps/flora/src/grow.nu`
$ `deps/flora/src/floor.nu`
$ `deps/flora/src/spruce.nu`
$ `deps/flora/src/pine.nu`
$ `deps/flora/src/fallen.nu`

// The land of a seed: each has its own height, sharpness, season and rivers.
@ fly_plan i seed → Plan {
    : ~ Plan p ( plan_new seed )
    = . p n 2048
    = . p relief ( rand_between seed 1 520.0 1250.0 )
    = . p peaks ( rand_between seed 2 0.15 0.95 )
    = . p ice ( rand_between seed 3 0.45 0.95 )
    = . p rivers ( rand_between seed 4 4.0 8.0 )
    = . p trees + 260.0 * 0.16 . p relief
    = . p snow * . p relief ( rand_between seed 5 0.62 1.05 )
    = . p autumn ( f_smoothstep 0.35 0.75 ( rand_u01 seed 6 ) )
    = . p mires 1.0
    ^ p
}

// `head` is JSON without its last brace; `starts`: where each list begins, in this order:
// heights, water, kinds, three skins, the land beyond and its triangles, corners, the
// squares' first trees, trees, large stones. `n`: heights a side.
: FlyPack { i n String head ( Vec u ) data ( Vec i ) starts }

// The list `name` begins here.
@ __list inout FlyPack p s name → v {
    ~ != 0 & ( vec_len [u] . p data ) 15 { ( vec_push [u] . p data # u 0 ) }
    ( vec_push [i] . p starts ( vec_len [u] . p data ) )
    ( __number p name # f ( vec_len [u] . p data ) )
}

@ __key inout FlyPack p s name → v { ( string_push_str . p head `,"` ) ( string_push_str . p head name ) ( string_push_str . p head `":` ) }

@ __number inout FlyPack p s name f x → v { ( __key p name ) ( string_push_float . p head x ) }

@ __color inout FlyPack p s name V3 c → v {
    ( __key p name )
    ( string_push_str . p head `[` ) ( string_push_float . p head . c x )
    ( string_push_str . p head `,` ) ( string_push_float . p head . c y )
    ( string_push_str . p head `,` ) ( string_push_float . p head . c z )
    ( string_push_str . p head `]` )
}

inline @ __u16 ( Vec u ) out f x → v { ( bytes_push_u16_le out # u16 # i ( f_clamp + x 0.5 0.0 65535.0 ) ) }

inline @ __i8 ( Vec u ) out f x → v { ( vec_push [u] out # u & 255 # i ( float_floor + 0.5 * 127.0 ( f_clamp x -1.0 1.0 ) ) ) }

// A colour's number as its root, which keeps the dark ones apart.
inline @ __root ( Vec u ) out f x → v { ( vec_push [u] out # u # i + 0.5 * 255.0 ( float_sqrt ( f_clamp x 0.0 1.0 ) ) ) }

@ __f32 ( Vec u ) out f x → v { ( bytes_push_u32_le out # u32 ( f32_to_bits # f32 x ) ) }

// ── things ──

// What is on a leaf's blade: one leaf, or a twig with short needles, with a pine's long
// ones, or with leaves of that length; or the picture of a tree's spray, from foot to tip.
: | Clad { Whole Needles Brush Leafage f Spray }

// The last byte of a corner: which of those it is, and how far along the twig, in 2 cm
// for needles, in eighths of a leaf for leaves, and of a spray its share. Wood and stone
// have 0.
@ __clad_byte Clad c f along → i {
    ^ ?? c {
        Whole → 255
        Needles → # i ( f_clamp + 1.5 * 50.0 along 1.0 63.0 )
        Brush → # i ( f_clamp + 64.5 * 50.0 along 64.0 126.0 )
        Leafage long → # i ( f_clamp + 128.5 / * 8.0 along long 128.0 254.0 )
        Spray → # i ( f_clamp + 128.5 * 126.0 along 128.0 254.0 )
    }
}

// What a tree's own leaves do to the light in it, worked out once for all trees of the form:
// in cells, how much of the sky's light comes down there, and how much leaf there is.
: Crown { f cell i wide i up f mid ( Vec f ) light ( Vec f ) leaf }

@ __crown_none → Crown { ^ @ Crown { 1.0 0 0 0.0 ( vec_new [f] ) ( vec_new [f] ) } }

@ __crown_of Scene sc Mesh m f high → Crown {
    : ~ f reach 0.3
    ~ p . m parts {
        : ~ i k 0
        ~ < k ( part_vertices p ) { : V3 q ( at3 . p pos k ) = reach ( f_max reach ( f_max ( float_abs . q x ) ( float_abs . q z ) ) ) = k + k 1 }
    }
    : f cell ( f_max 0.10 / high 34.0 )
    : i wide ( min_i 72 + 5 * 2 # i / reach cell )
    : i up + 4 # i / * 1.1 high cell
    : f mid * 0.5 # f wide
    : i row * wide wide
    : ( Vec f ) leaf ( vec_zeroed [f] * row up )
    ~ p . m parts {
        ? > . ( vec_at [Material] . sc materials . p material ) through 0.0 {
            : ~ i t 0
            ~ < t ( part_triangles p ) {
                : V3 a ( at3 . p pos # i ( vec_at [u32] . p idx * 3 t ) )
                : V3 b2 ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 t 1 ) )
                : V3 c ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 t 2 ) )
                : V3 q ( v3_scale ( v3_add ( v3_add a b2 ) c ) 0.3333333333 )
                // (half of a blade is air)
                : f area * 0.25 ( v3_len ( v3_cross ( v3_sub b2 a ) ( v3_sub c a ) ) )
                : i x ( max_i 1 ( min_i - wide 2 # i + mid / . q x cell ) )
                : i z ( max_i 1 ( min_i - wide 2 # i + mid / . q z cell ) )
                : i y ( max_i 1 ( min_i - up 2 # i / . q y cell ) )
                : i at + * y row + * z wide x
                ( vec_put [f] leaf at + ( vec_at [f] leaf at ) / area * cell cell )
                = t + t 1
            }
        } {}
    }
    // from the top down, a little to the sides at each step
    : ( Vec f ) over ( vec_zeroed [f] * row up )
    : ~ i y - up 2
    ~ >= y 0 {
        : ~ i z 1
        ~ < z - wide 1 {
            : ~ i x 1
            ~ < x - wide 1 {
                : i a + * + y 1 row + * z wide x
                : f side + + + ( vec_at [f] over - a 1 ) ( vec_at [f] over + a 1 ) ( vec_at [f] over - a wide ) ( vec_at [f] over + a wide )
                ( vec_put [f] over - a row + ( vec_at [f] leaf a ) + * 0.56 ( vec_at [f] over a ) * 0.11 side )
                = x + x 1
            }
            = z + z 1
        }
        = y - y 1
    }
    : ( Vec f ) light ( vec_with_cap [f] * row up )
    ~ q over { ( vec_push [f] light ( float_exp * -0.62 q ) ) }
    ^ @ Crown { cell wide up mid light ( __crown_soft ( __crown_soft leaf wide up ) wide up ) }
}

// Each cell and its six neighbours together.
@ __crown_soft ( Vec f ) v i wide i up → ( Vec f ) {
    : i row * wide wide
    : ( Vec f ) out ( vec_zeroed [f] * row up )
    : ~ i y 1
    ~ < y - up 1 {
        : ~ i z 1
        ~ < z - wide 1 {
            : ~ i x 1
            ~ < x - wide 1 {
                : i a + * y row + * z wide x
                : f six + + + + + ( vec_at [f] v - a 1 ) ( vec_at [f] v + a 1 ) ( vec_at [f] v - a wide ) ( vec_at [f] v + a wide ) ( vec_at [f] v - a row ) ( vec_at [f] v + a row )
                ( vec_put [f] out a + * 0.28 ( vec_at [f] v a ) * 0.12 six )
                = x + x 1
            }
            = z + z 1
        }
        = y + y 1
    }
    ^ out
}

// A number of the cells at a place, straight between their middles.
@ __crown_at Crown c ( Vec f ) v V3 p → f {
    : f x ( f_clamp - + . c mid / . p x . c cell 0.5 0.0 # f - . c wide 2 )
    : f y ( f_clamp - / . p y . c cell 0.5 0.0 # f - . c up 2 )
    : f z ( f_clamp - + . c mid / . p z . c cell 0.5 0.0 # f - . c wide 2 )
    : i x0 # i x
    : i y0 # i y
    : i z0 # i z
    : i row * . c wide . c wide
    : i a + * y0 row + * z0 . c wide x0
    : f u - x # f x0
    : f w - z # f z0
    : f low ( f_lerp ( f_lerp ( vec_at [f] v a ) ( vec_at [f] v + a 1 ) u ) ( f_lerp ( vec_at [f] v + a . c wide ) ( vec_at [f] v + + a . c wide 1 ) u ) w )
    : i b2 + a row
    : f top ( f_lerp ( f_lerp ( vec_at [f] v b2 ) ( vec_at [f] v + b2 1 ) u ) ( f_lerp ( vec_at [f] v + b2 . c wide ) ( vec_at [f] v + + b2 . c wide 1 ) u ) w )
    ^ ( f_lerp low top - y # f y0 )
}

// Out of the leaves there: the way a tuft of them faces.
@ __crown_out Crown c V3 p → V3 {
    : f h . c cell
    ^ @ V3 {
        - ( __crown_at c . c leaf ( v3 - . p x h . p y . p z ) ) ( __crown_at c . c leaf ( v3 + . p x h . p y . p z ) )
        - ( __crown_at c . c leaf ( v3 . p x - . p y h . p z ) ) ( __crown_at c . c leaf ( v3 . p x + . p y h . p z ) )
        - ( __crown_at c . c leaf ( v3 . p x . p y - . p z h ) ) ( __crown_at c . c leaf ( v3 . p x . p y + . p z h ) )
    }
}

// The corners of a part, sixteen bytes each and three to a triangle: place (within
// `size`), how open it lies to the sky, normal, how far across its blade, colour, and
// `__clad_byte`. Of leaves no more than `most` triangles: a share of the blades, each as a
// whole and so much larger.
@ __corners inout FlyPack out Scene sc Part p f size f high i most Clad clad Crown crown i seed → i {
    : Material m ( vec_at [Material] . sc materials . p material )
    : b leaf > . m through 0.0
    : b twig & leaf ?? clad { Whole → F _ → T }
    : b spray ?? clad { Spray → T _ → F }
    : i nt ( part_triangles p )
    // (blades: four corners and two triangles each, and nothing else)
    : b blades & leaf == * 2 nt ( part_vertices p )
    : f share ? & leaf > nt most / # f most # f nt 1.0

    : f grow ( f_min 2.4 / 1.0 ( float_sqrt share ) )
    : b dyed > ( vec_len [f32] . p col ) 0
    : f to / 32767.0 size
    : ~ i made 0
    : ~ i t 0
    ~ < t nt {
        : i a # i ( vec_at [u32] . p idx * 3 t )
        ? & < share 1.0 >= ( rand_u01 seed ? blades / a 4 t ) share { = t + t 1 continue } {}
        : i b2 # i ( vec_at [u32] . p idx + * 3 t 1 )
        : i c # i ( vec_at [u32] . p idx + * 3 t 2 )
        : V3 mid ? blades
        ( v3_lerp ( at3 . p pos * 4 / a 4 ) ( at3 . p pos + * 4 / a 4 2 ) 0.5 )
        ( v3_scale ( v3_add ( v3_add ( at3 . p pos a ) ( at3 . p pos b2 ) ) ( at3 . p pos c ) ) 0.3333333333 )
        : ~ i j 0
        ~ < j 3 {
            : i k ? == j 0 a ? == j 1 b2 c
            // (a blade is four corners: its foot, its right side, its tip, its left)
            : i foot * 4 / k 4
            : f across ? twig ? == % k 4 1 1.0 ? == % k 4 3 -1.0 0.0 0.0
            : f along ? & twig != % k 4 0 ( v3_dot ( v3_sub ( at3 . p pos k ) ( at3 . p pos foot ) ) ( v3_unit ( v3_sub ( at3 . p pos + foot 2 ) ( at3 . p pos foot ) ) ) ) 0.0
            : f way ? & spray leaf / along ( f_max 1.0e-6 ( v3_dist ( at3 . p pos foot ) ( at3 . p pos + foot 2 ) ) ) * along grow
            : V3 at ( v3_lerp mid ( at3 . p pos k ) grow )
            : f up ( f_clamp / . at y high 0.0 1.0 )
            // a crown is lit as the round thing it is, and as the tufts it is made of, not leaf by leaf
            : V3 whole ( v3_unit ( v3 . at x * 0.35 - . at y * 0.35 high . at z ) )
            : V3 round ? & leaf > . crown wide 0 ( v3_unit ( v3_add ( v3_scale whole 0.45 ) ( v3_unit_or ( __crown_out crown at ) whole ) ) ) whole
            : V3 n ? leaf ( v3_unit ( v3_add ( v3_scale ( at3 . p nrm k ) 0.45 ) round ) ) ( at3 . p nrm k )
            : f far / ( float_sqrt + * . at x . at x * . at z . at z ) ( f_max 0.2 * * 0.22 high - 1.12 up )
            : f open ? > . crown wide 0 ( f_clamp ( __crown_at crown . crown light at ) 0.03 1.0 ) ? leaf + 0.30 * 0.70 ( f_smoothstep 0.0 1.0 + * 0.75 far * 0.35 up ) 0.75
            : V3 dye ? dyed @ V3 { # f ( vec_at [f32] . p col * 4 k ) # f ( vec_at [f32] . p col + * 4 k 1 ) # f ( vec_at [f32] . p col + * 4 k 2 ) } ( v3_all 1.0 )
            : V3 col ( v3_mul . m base dye )
            ( bytes_push_u16_le . out data # u16 & 65535 # i * to . at x )
            ( bytes_push_u16_le . out data # u16 & 65535 # i * to . at y )
            ( bytes_push_u16_le . out data # u16 & 65535 # i * to . at z )
            ( bytes_push_u16_le . out data # u16 # i * 32767.0 open )
            ( __i8 . out data . n x ) ( __i8 . out data . n y ) ( __i8 . out data . n z ) ( __i8 . out data across )
            ( __root . out data . col x ) ( __root . out data . col y ) ( __root . out data . col z ) ( vec_push [u] . out data # u ? leaf ( __clad_byte clad way ) 0 )
            = j + j 1
        }
        = made + made 3
        = t + t 1
    }
    ^ made
}

// How long, how thick and how old (0 … 1) the trunks are that fell long ago.
@ __logs → i { ^ 7 }

@ __log_ways i k → V3 { ^ ?? k { 0 → ( v3 6.5 0.13 0.34 ) 1 → ( v3 8.0 0.17 0.48 ) 2 → ( v3 5.0 0.16 0.62 ) 3 → ( v3 8.6 0.21 0.72 ) 4 → ( v3 6.2 0.23 0.84 ) 5 → ( v3 7.4 0.27 0.98 ) _ → ( v3 4.2 0.19 0.92 ) } }

// A mesh into the list that is open; [first corner, corners] goes into the JSON.
@ __mesh inout FlyPack out Scene sc Mesh m f size f high i most Clad clad i seed i from → i { ^ ( __mesh_in out sc m ( __crown_none ) size high most clad seed from ) }

// …of a tree, whose leaves shade each other.
@ __mesh_tree inout FlyPack out Scene sc Mesh m f size f high i most Clad clad i seed i from → i { ^ ( __mesh_in out sc m ( __crown_of sc m high ) size high most clad seed from ) }

@ __mesh_in inout FlyPack out Scene sc Mesh m Crown crown f size f high i most Clad clad i seed i from → i {
    : ~ i n 0
    ~ p . m parts { = n + n ( __corners out sc p size high most clad crown + seed n ) }
    ( string_push_str . out head `[` ) ( string_push_int . out head from ) ( string_push_str . out head `,` ) ( string_push_int . out head n ) ( string_push_str . out head `]` )
    ^ + from n
}

// …a spruce's: the part of the material `shoot` has needles all along, the other twigs are
// a tree's spray.
@ __mesh_twigs inout FlyPack out Scene sc Mesh m f size f high i shoot i seed i from → i {
    : ~ i n 0
    : Crown crown ( __crown_of sc m high )
    ~ p . m parts { = n + n ( __corners out sc p size high 100000 ? == . p material shoot @ Clad { Needles } @ Clad { Spray } crown + seed n ) }
    ( string_push_str . out head `[` ) ( string_push_int . out head from ) ( string_push_str . out head `,` ) ( string_push_int . out head n ) ( string_push_str . out head `]` )
    ^ + from n
}

// One form of tree: its species, how high it is, whether it is one of the bent. A pine has
// lived `years` where the wood is so much `closed` (100: a dense one), and elk ate it for
// some winters.
: TreeForm { i kind f high b bent i years i closed i browsed b dead }

@ __form i kind f high b bent → TreeForm { ^ @ TreeForm { kind high bent 0 0 0 F } }

// How long a tree's sprays are, on the average.
@ __spray_long Mesh m i leaf → f {
    : ~ f all 0.0
    : ~ i n 0
    ~ p . m parts {
        ? == . p material leaf {
            : ~ i k 0
            ~ < + k 3 ( part_vertices p ) { = all + all ( v3_dist ( at3 . p pos k ) ( at3 . p pos + k 2 ) ) = n + n 1 = k + k 4 }
        } {}
    }
    ^ / all # f ( max_i 1 n )
}

// What the page draws a species' spray from: a leaf's length, width and where it is
// broadest, its leaflets, the spray's length, and its lobes (a maple's five, an oak's in a row).
@ __leaf_said inout FlyPack out Leaf l f spray i kind → v {
    ( string_push_str . out head `,"leaf":[` ) ( string_push_float . out head . l long )
    ( string_push_str . out head `,` ) ( string_push_float . out head . l wide )
    ( string_push_str . out head `,` ) ( string_push_float . out head . l broad )
    ( string_push_str . out head `,` ) ( string_push_int . out head . l leaflets )
    ( string_push_str . out head `,` ) ( string_push_float . out head spray )
    ( string_push_str . out head `,` ) ( string_push_int . out head ? == kind MAPLE 5 ? == kind OAK 4 0 )
    ( string_push_str . out head `]` )
}

@ __form_list → ( Vec TreeForm ) {
    : ( Vec TreeForm ) v ( vec_new [TreeForm] )
    ( vec_push [TreeForm] v ( __form SILVER_BIRCH 5.0 F ) ) ( vec_push [TreeForm] v ( __form SILVER_BIRCH 11.0 F ) ) ( vec_push [TreeForm] v ( __form SILVER_BIRCH 18.0 F ) )
    ( vec_push [TreeForm] v ( __form DOWNY_BIRCH 3.0 F ) ) ( vec_push [TreeForm] v ( __form DOWNY_BIRCH 7.0 F ) ) ( vec_push [TreeForm] v ( __form DOWNY_BIRCH 13.0 F ) )
    ( vec_push [TreeForm] v ( __form ASPEN 7.0 F ) ) ( vec_push [TreeForm] v ( __form ASPEN 16.0 F ) )
    ( vec_push [TreeForm] v ( __form GREY_ALDER 4.0 F ) ) ( vec_push [TreeForm] v ( __form GREY_ALDER 9.0 F ) )
    ( vec_push [TreeForm] v ( __form BLACK_ALDER 6.0 F ) ) ( vec_push [TreeForm] v ( __form BLACK_ALDER 14.0 F ) )
    ( vec_push [TreeForm] v ( __form GOAT_WILLOW 3.5 F ) ) ( vec_push [TreeForm] v ( __form GOAT_WILLOW 8.0 F ) )
    ( vec_push [TreeForm] v ( __form ROWAN 2.5 F ) ) ( vec_push [TreeForm] v ( __form ROWAN 6.5 F ) )
    ( vec_push [TreeForm] v ( __form BIRD_CHERRY 3.0 F ) ) ( vec_push [TreeForm] v ( __form BIRD_CHERRY 7.5 F ) )
    ( vec_push [TreeForm] v ( __form JUNIPER_TREE 1.2 F ) ) ( vec_push [TreeForm] v ( __form JUNIPER_TREE 3.2 F ) )
    ( vec_push [TreeForm] v ( __form LINDEN 14.0 F ) ) ( vec_push [TreeForm] v ( __form MAPLE 11.0 F ) ) ( vec_push [TreeForm] v ( __form OAK 12.0 F ) )
    ( vec_push [TreeForm] v ( __form WYCH_ELM 15.0 F ) ) ( vec_push [TreeForm] v ( __form ASH 15.0 F ) )
    ( vec_push [TreeForm] v ( __form SILVER_BIRCH 11.0 T ) )
    // (a second of those one meets most)
    ( vec_push [TreeForm] v ( __form SILVER_BIRCH 14.5 F ) ) ( vec_push [TreeForm] v ( __form DOWNY_BIRCH 5.0 F ) ) ( vec_push [TreeForm] v ( __form DOWNY_BIRCH 9.5 F ) )
    ( vec_push [TreeForm] v ( __form ASPEN 11.0 F ) ) ( vec_push [TreeForm] v ( __form ROWAN 4.2 F ) )
    ^ v
}

// Pines of ten lives, each with the form it gives.
// Spruces, grown year by year: young and old, alone with a skirt down to the ground and in
// the wood with half a crown. Their forms go to the end of the list.
@ __spruces i seed f autumn ( Vec TreeForm ) forms → ( Vec SpruceTree ) {
    : ( Vec SpruceTree ) out ( vec_new [SpruceTree] )
    : ~ Habitat h ( habitat_new )
    = . h rich 0.72
    = . h year autumn
    : ~ i k 0
    ~ < k 12 {
        : i years ?? k { 0 → 6 1 → 11 2 → 20 3 → 22 4 → 36 5 → 40 6 → 60 7 → 62 8 → 95 9 → 105 10 → 48 _ → 150 }
        : i closed ?? k { 0 → 5 1 → 10 2 → 5 3 → 45 4 → 5 5 → 50 6 → 8 7 → 50 8 → 10 9 → 50 10 → 28 _ → 34 }
        : ~ SpruceTree p ( spruce_grow ( spruce_ways h # f years / # f closed 60.0 + seed * 37 k ) )
        ( vec_push [TreeForm] forms @ TreeForm { SPRUCE ( spruce_height p ) F years closed 0 F } )
        ( vec_push [SpruceTree] out p )
        = k + k 1
    }
    ^ out
}

@ __pines i seed f autumn ( Vec TreeForm ) forms → ( Vec PineTree ) {
    : i n 14
    // (each on a thread of its own: an old one takes a second to grow)
    : ( Vec PineTree ) out ( par_map_index [PineTree] n n \ i k → PineTree { ^ ( __pine_of seed autumn k ) } )
    : ~ i k 0
    ~ < k n {
        : PineTree p ( vec_at [PineTree] out k )
        ( vec_push [TreeForm] forms @ TreeForm { PINE ( pine_height p ) F # i . . p ways years # i ( float_floor + 0.5 * 100.0 . . p ways closed ) . . p ways browsed >= k 12 } )
        = k + k 1
    }
    ^ out
}

@ __pine_of i seed f autumn i k → PineTree {
    : ~ Habitat h ( habitat_new )
    = . h rich 0.35
    = . h year autumn
    : i years ?? k { 0 → 7 1 → 12 2 → 16 3 → 24 4 → 40 5 → 40 6 → 66 7 → 66 8 → 95 9 → 115 10 → 52 11 → 150 12 → 120 _ → 60 }
    : i closed ?? k { 0 → 0 1 → 10 2 → 0 3 → 40 4 → 45 5 → 8 6 → 50 7 → 8 8 → 50 9 → 12 10 → 26 11 → 30 12 → 10 _ → 20 }
    : ~ PineWays w ( pine_ways h # f years / # f closed 100.0 + seed * 31 k )
    = . w browsed ? == k 2 3 0
    : PineTree p ( pine_grow w )
    // (the last two died long ago)
    ^ ? >= k 12 ( pine_dead p ? == k 12 13 9 ) p
}

// Every form near by and further off, and stones.
@ __forms inout FlyPack out Plan p ( Vec TreeForm ) forms ( Vec PineTree ) pines ( Vec SpruceTree ) spruces → v {
    ( __list out `corners` )
    ( __key out `forms` )
    ( string_push_str . out head `[` )
    : ~ i from 0
    : ~ i k 0
    ~ fo forms {
        : TreeKind sp ( tree_species . fo kind )
        : ~ Scene sc ( scene_new `tree` )
        : i seed + + * . p seed 100 700 k
        : b needles ?? . sp habit { Leafy → F _ → T }
        : f size * 1.3 ( f_max . fo high 2.0 )
        ? > k 0 { ( string_push_str . out head `,` ) } {}
        ( string_push_str . out head `{"kind":` ) ( string_push_int . out head . fo kind )
        ( string_push_str . out head `,"name":"` ) ( string_append . out head . sp name )
        ( string_push_str . out head `","high":` ) ( string_push_float . out head . fo high )
        ( string_push_str . out head `,"size":` ) ( string_push_float . out head size )
        ( string_push_str . out head `,"through":` ) ( string_push_float . out head . . sp leaf through )
        ? . fo dead { ( string_push_str . out head `,"dead":true` ) } {}
        ( string_push_str . out head `,"near":` )
        ? == . fo kind PINE {
            // (the pines stand before the spruces at the end of the forms)
            : PineTree pine ( vec_at [PineTree] pines - k - - ( vec_len [TreeForm] forms ) ( vec_len [SpruceTree] spruces ) ( vec_len [PineTree] pines ) )
            : PinePaint c ( pine_paint sc )
            : Clad clad @ Clad { Brush }
            : Mesh close ( pine_mesh pine c ( pine_look_game ) )
            : Mesh afar ( pine_mesh pine c ( pine_look_far ) )
            ? . fo dead { ~ r . close parts { ( pine_weathered r seed ) } ~ r . afar parts { ( pine_weathered r seed ) } } {}
            = from ( __mesh_tree out sc close size . fo high 100000 clad seed from )
            ( string_push_str . out head `,"far":` )
            = from ( __mesh_tree out sc afar size . fo high 100000 clad seed from )
        } ? == . fo kind SPRUCE {
            : SpruceTree spruce ( vec_at [SpruceTree] spruces - k - ( vec_len [TreeForm] forms ) ( vec_len [SpruceTree] spruces ) )
            : SprucePaint c ( spruce_paint sc )
            : Mesh near ( spruce_mesh spruce c ( spruce_look_game ) )
            = from ( __mesh_twigs out sc near size . fo high . c shoot seed from )
            ( __leaf_said out . sp leaf ( __spray_long near . c green ) SPRUCE )
            ( string_push_str . out head `,"far":` )
            = from ( __mesh_twigs out sc ( spruce_mesh spruce c ( spruce_look_far ) ) size . fo high . c shoot seed from )
        } ? & needles != . fo kind JUNIPER_TREE {
            : Species old @ Species { Spruce }
            : Clad clad @ Clad { Needles }
            : TreeMats tm ( tree_materials sc old . p autumn & k 1 )
            : Growth g ( growth_bent old . fo high seed ? . fo bent BENT_CROOK 1.0 )
            = from ( __mesh_tree out sc ( tree_mesh g tm 1 seed ) size . fo high 11000 clad seed from )
            ( string_push_str . out head `,"far":` )
            = from ( __mesh_tree out sc ( tree_mesh g tm 2 seed ) size . fo high 3200 clad seed from )
        } {
            : ~ Habitat at ( habitat_new )
            = . at year . p autumn
            = . at light 0.35
            // (as old as one of that height is, about)
            : f years * . sp slow ( f_lerp 0.25 1.6 ( f_clamp / . fo high . sp high 0.0 1.0 ) )
            : ~ Grown g ( tree_grown sp at years . fo high seed )
            ? . fo bent { = g ( tree_bent g 0.055 seed ) } {}
            : TreePaint c ( tree_paint sc sp )
            : Clad clad ? needles @ Clad { Needles } @ Clad { Spray }
            : Mesh near ( tree_sprays g c 9000 0.010 seed )
            = from ( __mesh_tree out sc near size . fo high 100000 clad seed from )
            ? needles {} { ( __leaf_said out . sp leaf ( __spray_long near . c leaf ) . fo kind ) }
            ( string_push_str . out head `,"far":` )
            = from ( __mesh_tree out sc ( tree_sprays g c 2400 0.045 seed ) size . fo high 100000 clad seed from )
        }
        ( string_push_str . out head `}` )
        = k + k 1
    }
    ( string_push_str . out head `]` )
    ( __key out `stones` )
    ( string_push_str . out head `[` )
    : ~ i k 0
    // (four for what lies about everywhere, as many for those one has to look up to, which are cut sharper and finer, and
    // two that moss has grown over)
    ~ < k + 6 BOULDER_FORMS {
        : ~ Scene sc ( scene_new `stone` )
        : ~ Part r ? < k 4 ( rock_part + + * . p seed 1000 70 k 3 * 0.25 # f k 0.5 ) ? < k + 4 BOULDER_FORMS ( rock_part + + * . p seed 1000 170 k 4 * 0.12 # f - k 4 0.75 ) ( rock_part + + * . p seed 1000 270 k 3 0.75 1.25 )
        // (the large ones weather darker than what the frost broke off of late)
        ? >= k 4 { : ~ i c 0 ~ < c ( vec_len [f32] . r col ) { ? != % c 4 3 { ( vec_put [f32] . r col c # f32 * 0.72 # f ( vec_at [f32] . r col c ) ) } {} = c + c 1 } } {}
        = . r material ( rock_material sc )
        ? > k 0 { ( string_push_str . out head `,` ) } {}
        = from ( __mesh out sc ( mesh_of_part `stone` r . r material ) 1.0 1.0 1000000 @ Clad { Whole } k from )
        = k + k 1
    }
    ( string_push_str . out head `]` )
    // trunks that fell long ago, from some ten years to a hundred; of each half its length, how thick and how old it is
    ( __key out `logs` )
    ( string_push_str . out head `[` )
    = k 0
    ~ < k ( __logs ) {
        : V3 w ( __log_ways k )
        : ~ Scene sc ( scene_new `log` )
        : ~ Part r ( fallen_log + + * . p seed 1000 90 k . w x . w y . w z 14 5.0 )
        = . r material ( scene_material sc ( material_new `log` ( v3_all 1.0 ) 0.0 0.9 ) )
        ? > k 0 { ( string_push_str . out head `,` ) } {}
        = from ( __mesh out sc ( mesh_of_part `log` r . r material ) 5.0 1.0 1000000 @ Clad { Whole } k from )
        = k + k 1
    }
    ( string_push_str . out head `]` )
    ( __key out `log_ways` )
    ( string_push_str . out head `[` )
    = k 0
    ~ < k ( __logs ) {
        : V3 w ( __log_ways k )
        ? > k 0 { ( string_push_str . out head `,` ) } {}
        ( string_push_str . out head `[` ) ( string_push_float . out head * 0.5 . w x ) ( string_push_str . out head `,` ) ( string_push_float . out head . w y ) ( string_push_str . out head `,` ) ( string_push_float . out head . w z ) ( string_push_str . out head `,[` )
        // (and how it bends: how far its middle is to the side, at five places from its foot to its top)
        : ~ i q 0
        ~ < q 5 { ? > q 0 { ( string_push_str . out head `,` ) } {} ( string_push_float . out head ( log_bend + + * . p seed 1000 90 k . w x * 0.25 # f q ) ) = q + q 1 }
        ( string_push_str . out head `]]` )
        = k + k 1
    }
    ( string_push_str . out head `]` )
    // what a tree tears up, for one of twenty metres, and two stumps of trees that broke
    ( __key out `wrecks` )
    ( string_push_str . out head `[` )
    = k 0
    ~ < k 3 {
        : ~ Scene sc ( scene_new `wreck` )
        : i own + + * . p seed 1000 190 k
        : ~ Part r ?? k { 0 → ( root_plate own 2.6 ) 1 → ( broken_stump own 1.1 0.19 ) _ → ( broken_stump own 2.4 0.16 ) }
        = . r material ( scene_material sc ( material_new `wreck` ( v3_all 1.0 ) 0.0 0.95 ) )
        ? > k 0 { ( string_push_str . out head `,` ) } {}
        = from ( __mesh out sc ( mesh_of_part `wreck` r . r material ) 3.0 1.0 1000000 @ Clad { Whole } k from )
        = k + k 1
    }
    ( string_push_str . out head `]` )
    // what people built
    ( __key out `built` )
    ( string_push_str . out head `[` )
    = k 0
    ~ < k 6 {
        : ~ Scene sc ( scene_new `built` )
        : i _m ( scene_material sc ( material_new `old wood` ( v3_all 1.0 ) 0.0 0.9 ) )
        ? > k 0 { ( string_push_str . out head `,` ) } {}
        = from ( __mesh out sc ?? k { 0 → ( built_hut . p seed ) 1 → ( built_lean_to . p seed ) 2 → ( built_boat . p seed ) 3 → ( built_boards . p seed ) 4 → ( built_tent . p seed ) _ → ( built_log_pile . p seed ) } 6.0 1.0 1000000 @ Clad { Whole } k from )
        = k + k 1
    }
    ( string_push_str . out head `]` )
    ( __floor out p from )
}

@ __pair_of inout FlyPack out s name f a f b2 → v {
    ( string_push_str . out head `,"` ) ( string_push_str . out head name ) ( string_push_str . out head `":[` )
    ( string_push_float . out head a ) ( string_push_str . out head `,` ) ( string_push_float . out head b2 ) ( string_push_str . out head `]` )
}

// The plants of the forest floor, near by and further off, and what each of them needs: the
// page puts them where it is so (`floor_suits`, in its own words).
@ __floor inout FlyPack out Plan p i from0 → v {
    : ~ i from from0
    ( __key out `floor` )
    ( string_push_str . out head `[` )
    : ~ i k 0
    ~ < k ( floor_kinds ) {
        : FloorKind t ( floor_kind k )
        : ~ Scene sc ( scene_new `floor` )
        : FloorPaint c ( floor_paint sc t )
        : Mesh m ( floor_mesh t c . p autumn + + * . p seed 100 300 k )
        : f size ( f_max 1.8 * 1.5 . t high )
        : Clad clad ?? . t build { Frond → @ Clad { Leafage ( f_max 0.007 * 0.030 . t leaf ) } _ → @ Clad { Whole } }
        ? > k 0 { ( string_push_str . out head `,` ) } {}
        ( string_push_str . out head `{"name":"` ) ( string_append . out head . t name )
        ( string_push_str . out head `","size":` ) ( string_push_float . out head size )
        ( string_push_str . out head `,"through":0.40,"high":` ) ( string_push_float . out head . t high )
        ( string_push_str . out head `,"shade":` ) ( string_push_float . out head . t shade )
        ( string_push_str . out head `,"often":` ) ( string_push_float . out head . t often )
        ( __pair_of out `rich` . t rich0 . t rich1 )
        ( __pair_of out `wet` . t wet0 . t wet1 )
        ( __pair_of out `north` . t north0 . t north1 )
        ( string_push_str . out head `,"deep":` ) ( string_push_float . out head . t deep )
        ( string_push_str . out head ?? . t build { Pad → `,"floats":true` _ → `` } )
        // (tall grasses like reeds keep to the water and to wet ground; what grows on stones, too)
        ( string_push_str . out head ?? . t build { Reedy → ? > . t high 0.6 `,"reeds":true` `` Polypody → `,"rock":1` Feather → `,"rock":0.5` Coral → `,"rock":0.6` Cup → `,"rock":0.7` Cushion → `,"rock":0.35` _ → `` } )
        ( string_push_str . out head `,"near":` )
        = from ( __mesh out sc m size . t high 100000 clad k from )
        // (of what stands further off no stem is seen)
        : ~ Mesh few ( mesh_new `few` )
        ~ r . m parts { ? == . r material . c leaf { ( vec_push [Part] . few parts r ) } {} }
        ( string_push_str . out head `,"mid":` )
        = from ( __mesh out sc m size . t high 240 clad k from )
        ( string_push_str . out head `,"far":` )
        = from ( __mesh out sc few size . t high ?? . t build { Tuft → 150 Reedy → 150 _ → 84 } clad k from )
        ( string_push_str . out head `}` )
        = k + k 1
    }
    ( string_push_str . out head `]` )
}

// ── the wood ──

// Squares the trees are sorted into, a side.
: i SQUARES 32

// What grows on the land, for squares of 16 m: the odds of each species one after the
// other, added up, and the soil, its water, how far north it is, and the wood's years.
: WoodMap { i n f cell f half ( Vec f32 ) odds ( Vec f32 ) more }

@ __wood_map World w ( Vec TreeKind ) all → WoodMap {
    : Sites s ( sites_new w )
    : f size . . w plan size
    : f cell 16.0
    : i n # i / size cell
    : WoodMap m @ WoodMap { n cell * 0.5 size ( vec_with_cap [f32] * * n n TREES ) ( vec_with_cap [f32] * * n n 4 ) }
    : ~ i q 0
    ~ < q * n n {
        : f x - * cell + 0.5 # f % q n . m half
        : f z - * cell + 0.5 # f / q n . m half
        : Habitat at ( habitat_at s w x z )
        : ( Vec f ) odds ( tree_odds w all at x z )
        ~ v odds { ( vec_push [f32] . m odds # f32 v ) }
        ( vec_push [f32] . m more # f32 . at rich ) ( vec_push [f32] . m more # f32 . at wet ) ( vec_push [f32] . m more # f32 . at north ) ( vec_push [f32] . m more # f32 ( wood_years w x z ) )
        = q + q 1
    }
    ^ m
}

@ __odds_at WoodMap m i q i k → f { ^ # f ( vec_at [f32] . m odds + * q TREES k ) }

// The species that stands in square q; `u` is chance.
@ __who WoodMap m i q f u → i {
    : f sum ( __odds_at m q - TREES 1 )
    ? <= sum 1.0e-4 { ^ -1 } {}
    : ~ i k 0
    ~ & < k - TREES 1 < ( __odds_at m q k ) * u sum { = k + k 1 }
    ^ k
}

// The form nearest to that height.
// …and to how close the wood stands (`closed`, 0 … 1); `eaten`: elk have been at it.
// (`any`, 0 … 1: trees of one height are not all of one form)
@ __form_for ( Vec TreeForm ) forms i kind f high b bent f closed b eaten b dead i any → i {
    : ~ i best -1
    : ~ f off 1.0e9
    : ~ i k 0
    ~ fo forms {
        ? & & == . fo kind kind == . fo bent bent == . fo dead dead {
            : f d + + + * 0.30 ( rand_u01 any k ) ( float_abs ( float_log / high . fo high ) ) ? > . fo years 0 * 0.5 ( float_abs - closed / # f . fo closed 50.0 ) 0.0 ? == eaten > . fo browsed 0 0.0 9.0
            ? < d off { = off d = best k } {}
        } {}
        = k + k 1
    }
    ^ best
}

// Eight bytes a tree: where it stands in its square, its form, how large, how turned, how light.
@ __clear_cell Plan p f a → i { ^ # i ( f_clamp / + a * 0.5 . p size 2.0 0.0 - / . p size 2.0 1.0 ) }

// Where no tree stands because people do: squares of two metres, 1 round dwellings and on paths.
@ __cleared World w Places s ( Vec Road ) roads ( Vec Boulder ) stones ( Vec u ) open → ( Vec u ) {
    : Plan p . w plan
    : i n # i / . p size 2.0
    : ( Vec u ) o ( vec_zeroed [u] * n n )
    ~ a . s at { ( __clear o p n . a x . a z ?? . a kind { Hut → 8.0 LeanTo → 7.0 OldBoat → 3.0 } ) }
    // (nothing grows through a stone)
    ~ b2 stones { ? > . b2 size 1.2 { ( __clear o p n . b2 x . b2 z * 0.42 . b2 size ) } {} }
    // (all along a path, not only at its points)
    ~ way . s paths {
        : ~ i k 1
        ~ < k ( vec_len [V3] way ) {
            : V3 a ( vec_at [V3] way - k 1 )
            : V3 b2 ( vec_at [V3] way k )
            : i parts + 1 # i ( v3_dist a b2 )
            : ~ i j 0
            ~ <= j parts { : V3 q ( v3_lerp a b2 / # f j # f parts ) ( __clear o p n . q x . q z 1.2 ) = j + j 1 }
            = k + k 1
        }
    }
    // (and along the road so far that lorries get by, and round where they turn)
    ~ r roads {
        : ( Vec V3 ) line . r line
        : ~ i j 1
        ~ < j ( vec_len [V3] line ) {
            : V3 a ( vec_at [V3] line - j 1 )
            : V3 b2 ( vec_at [V3] line j )
            : i parts + 1 # i * 0.5 ( v3_dist a b2 )
            : ~ i e 0
            ~ <= e parts { : V3 q ( v3_lerp a b2 / # f e # f parts ) ( __clear o p n . q x . q z + * 0.5 . r wide 2.6 ) = e + e 1 }
            = j + j 1
        }
        // (each square metre of it, and not along some of its radii)
        : f far + . r round 5.1
        : ~ i k ? > . r round 0.0 0 10000
        ~ < k 10000 {
            : f x * far - * 0.02 # f % k 100 0.99
            : f z * far - * 0.02 # f / k 100 0.99
            ? <= + * x x * z z * far far { ( __clear o p n + . . r end x x + . . r end z z 0.1 ) } {}
            = k + k 1
        }
    }
    ? > ( vec_len [u] open ) 0 {
        : ~ i k 0
        ~ < k * n n {
            : i x / * % k n . p n n
            : i z / * / k n . p n n
            ? > # i ( vec_at [u] open + * z . p n x ) 0 { ( vec_put [u] o k # u 1 ) } {}
            = k + k 1
        }
    } {}
    ^ o
}

@ __clear ( Vec u ) o Plan p i n f x f z f r → v {
    : i x1 ( __clear_cell p + x r )
    : i z1 ( __clear_cell p + z r )
    : ~ i j ( __clear_cell p - z r )
    ~ <= j z1 {
        : ~ i i0 ( __clear_cell p - x r )
        ~ <= i0 x1 { ( vec_put [u] o + * j n i0 # u 1 ) = i0 + i0 1 }
        = j + j 1
    }
}

// So many forms the large stones have.
: i BOULDER_FORMS 4

// The large stones, each eight bytes: where it is (two of 65536 parts of the land's side), how large in 25ths of a metre, how
// it is turned in 256ths of a circle, its form, and how deep it is in the ground, a tenth of its size more, in 256ths of that.
@ __boulders inout FlyPack out Plan p ( Vec Boulder ) stones → v {
    ( __number out `boulder_count` # f ( vec_len [Boulder] stones ) )
    ( __list out `boulders` )
    ~ b2 stones {
        ( __u16 . out data * 65535.0 ( f_clamp + 0.5 / . b2 x . p size 0.0 1.0 ) )
        ( __u16 . out data * 65535.0 ( f_clamp + 0.5 / . b2 z . p size 0.0 1.0 ) )
        ( vec_push [u] . out data # u # i ( f_clamp * 25.0 . b2 size 1.0 255.0 ) )
        ( vec_push [u] . out data # u & 255 # i * 40.7436654 . b2 turn )
        // (small ones are worn like all others)
        ( vec_push [u] . out data # u ? & . b2 mossy < . b2 size 1.6 + + 4 BOULDER_FORMS % . b2 seed 2 ? < . b2 size 1.1 % . b2 seed 4 + 4 % . b2 seed BOULDER_FORMS )
        ( vec_push [u] . out data # u # i ( f_clamp * 256.0 + 0.1 . b2 sunk 0.0 255.0 ) )
    }
}

// The roads, each its middle as pairs of decimetres, how wide it is, where it ends and how far the place to turn on goes
// there from its middle, 0 where there is none.
@ __roads inout FlyPack out ( Vec Road ) roads → v {
    ( __key out `roads` )
    ( string_push_str . out head `[` )
    : ~ i n 0
    ~ r roads {
        ? > n 0 { ( string_push_str . out head `,` ) } {}
        ( __road out r )
        = n + n 1
    }
    ( string_push_str . out head `]` )
}

@ __road inout FlyPack out Road r → v {
    ( string_push_str . out head `{"line":[` )
    : ~ i j 0
    : ( Vec V3 ) line . r line
    ~ q line {
        ? > j 0 { ( string_push_str . out head `,` ) } {}
        ( string_push_int . out head # i ( float_floor + 0.5 * 10.0 . q x ) ) ( string_push_str . out head `,` ) ( string_push_int . out head # i ( float_floor + 0.5 * 10.0 . q z ) )
        = j + j 1
    }
    ( string_push_str . out head `]` )
    ( __number out `wide` . r wide ) ( __number out `round` . r round ) ( __number out `x` . . r end x ) ( __number out `z` . . r end z )
    ( string_push_str . out head `}` )
}

// What people left, and where: paths as pairs of decimetres.
@ __people inout FlyPack out Places s → v {
    ( __key out `people` )
    ( string_push_str . out head `[` )
    : ~ i k 0
    ~ a . s at {
        ? > k 0 { ( string_push_str . out head `,` ) } {}
        ( string_push_str . out head ?? . a kind { Hut → `{"kind":0` LeanTo → `{"kind":1` OldBoat → `{"kind":2` } )
        ( __number out `x` . a x ) ( __number out `z` . a z ) ( __number out `turn` . a turn )
        ( string_push_str . out head `}` )
        = k + k 1
    }
    ( string_push_str . out head `]` )
    ( __key out `paths` )
    ( string_push_str . out head `[` )
    = k 0
    ~ way . s paths {
        ( string_push_str . out head ? > k 0 `,[` `[` )
        : ~ i j 0
        ~ q way {
            ? > j 0 { ( string_push_str . out head `,` ) } {}
            ( string_push_int . out head # i ( float_floor + 0.5 * 10.0 . q x ) ) ( string_push_str . out head `,` ) ( string_push_int . out head # i ( float_floor + 0.5 * 10.0 . q z ) )
            = j + j 1
        }
        ( string_push_str . out head `]` )
        = k + k 1
    }
    ( string_push_str . out head `]` )
}

@ __trees inout FlyPack out GpuKit kit World w ( Vec TreeForm ) forms WoodMap wood ( Vec u ) cleared → v {
    : Plan p . w plan
    : ( Vec TreeKind ) all ( vec_new [TreeKind] )
    : ~ i k 0
    ~ < k TREES { ( vec_push [TreeKind] all ( tree_species k ) ) = k + k 1 }
    : Stands standing ( stand_trees kit w ( soil_new kit w ( vec_new [V3] ) ) )
    : i n ( stands_len standing )
    : f wide / . p size # f SQUARES
    : f half * 0.5 . p size
    : i many * SQUARES SQUARES
    : ( Vec i ) from ( vec_zeroed [i] + many 1 )
    : ( Vec i ) in ( vec_with_cap [i] n )
    : ( Vec i32 ) looks ( vec_with_cap [i32] n )  // the form, and a hundred times the size over it
    // how many trees each of those squares of 16 m has
    : ( Vec i ) crowd ( vec_zeroed [i] * . wood n . wood n )
    = k 0
    ~ < k n {
        : i c # i ( f_clamp / + ( stand_num standing k 0 ) half . wood cell 0.0 # f - . wood n 1 )
        : i r # i ( f_clamp / + ( stand_num standing k 1 ) half . wood cell 0.0 # f - . wood n 1 )
        : i q + * r . wood n c
        ( vec_put [i] crowd q + 1 ( vec_at [i] crowd q ) )
        = k + k 1
    }
    = k 0
    ~ < k n {
        : f x ( stand_num standing k 0 )
        : f z ( stand_num standing k 1 )
        : i h ( hash3 . p seed k 5 0 )
        : f u1 ( hash_u01 h )
        : f u2 ( hash_u01 ( hash_mix h ) )
        : f u3 ( hash_u01 ( hash_mix + h 1 ) )
        // (the squares' borders are blurred: a tree may ask the square beside its own)
        : i c # i ( f_clamp / + + x half * 14.0 - u2 0.5 . wood cell 0.0 # f - . wood n 1 )
        : i r # i ( f_clamp / + + z half * 14.0 - u3 0.5 . wood cell 0.0 # f - . wood n 1 )
        : i cellq + * r . wood n c
        : b dead == 4 # i ( stand_num standing k 2 )
        : i kind ? dead PINE ( __who wood cellq ( hash_u01 ( hash_mix + h 3 ) ) )
        : ~ i q -1
        : ~ i look 0
        ? & >= kind 0 == # u 0 ( vec_at [u] cleared + * ( __clear_cell p z ) # i / . p size 2.0 ( __clear_cell p x ) ) {
            : Habitat at @ Habitat { # f ( vec_at [f32] . wood more * 4 cellq ) # f ( vec_at [f32] . wood more + * 4 cellq 1 ) 0.3 0.0 0.0 # f ( vec_at [f32] . wood more + * 4 cellq 2 ) 0.0 }
            : f years * # f ( vec_at [f32] . wood more + * 4 cellq 3 ) + 0.30 * 0.85 ( stand_num standing k 3 )
            : f high ( f_max ? dead + 9.0 * 11.0 u3 0.6 * ( tree_high ( vec_at [TreeKind] all kind ) at years ) + 0.86 * 0.28 u1 )
            : b bent & == kind SILVER_BIRCH < ( hash_u01 ( hash_mix + h 2 ) ) * 1.6 BENT_SHARE
            : f close ( f_smoothstep 3.0 12.0 # f ( vec_at [i] crowd cellq ) )
            : b eaten & & == kind PINE & > high 2.5 < high 8.0 < ( hash_u01 ( hash_mix + h 5 ) ) 0.06
            : i form ( __form_for forms kind high bent close & eaten ! dead dead + h 6 )
            = look + * 256 form # i ( f_clamp * 100.0 / high . ( vec_at [TreeForm] forms form ) high 25.0 250.0 )
            = q + * ( __square / + z half wide ) SQUARES ( __square / + x half wide )
            ( vec_put [i] from + q 1 + 1 ( vec_at [i] from + q 1 ) )
        } {}
        ( vec_push [i] in q )
        ( vec_push [i32] looks # i32 look )
        = k + k 1
    }
    = k 0
    ~ < k many { ( vec_put [i] from + k 1 + ( vec_at [i] from k ) ( vec_at [i] from + k 1 ) ) = k + k 1 }
    : i alive ( vec_at [i] from many )
    : ( Vec i ) who ( vec_zeroed [i] alive )
    : ( Vec i ) next ( vec_clone [i] from )
    = k 0
    ~ < k n {
        : i q ( vec_at [i] in k )
        ? >= q 0 { ( vec_put [i] who ( vec_at [i] next q ) k ) ( vec_put [i] next q + 1 ( vec_at [i] next q ) ) } {}
        = k + k 1
    }
    // shuffled, square by square
    : ~ i q 0
    ~ < q many {
        : i lo ( vec_at [i] from q )
        : ~ i j - ( vec_at [i] from + q 1 ) 1
        ~ > j lo {
            : i o + lo # i * ( rand_u01 + . p seed 77 j ) # f + 1 - j lo
            : i was ( vec_at [i] who j )
            ( vec_put [i] who j ( vec_at [i] who o ) )
            ( vec_put [i] who o was )
            = j - j 1
        }
        = q + q 1
    }
    ( __number out `trees` # f alive )
    ( __number out `squares` # f SQUARES )
    ( __list out `tree_from` )
    ~ x from { ( bytes_push_u32_le . out data # u32 x ) }
    ( __list out `tree_at` )
    ~ t who {
        : i h ( hash3 . p seed t 5 0 )
        : f a / + ( stand_num standing t 0 ) half wide
        : f b2 / + ( stand_num standing t 1 ) half wide
        : i look # i ( vec_at [i32] looks t )
        ( __u16 . out data * 65535.0 - a # f ( __square a ) )
        ( __u16 . out data * 65535.0 - b2 # f ( __square b2 ) )
        ( vec_push [u] . out data # u >> look 8 )
        ( vec_push [u] . out data # u & look 255 )
        ( vec_push [u] . out data # u # i * 255.0 ( hash_u01 ( hash_mix + h 1 ) ) )
        ( vec_push [u] . out data # u # i * 255.0 ( hash_u01 h ) )
    }
}

@ __square f a → i { ^ # i ( f_clamp a 0.0 - # f SQUARES 0.001 ) }

// ── all of it ──

// The world of a plan as lists.
@ fly_world GpuKit kit Plan p → FlyPack {
    : World w ( world_new kit p )
    : Places people ( places_of w 1.0 )
    : Road road ( road_into w people )
    ( places_level w people )
    ( road_level w road )
    : ~ ( Vec Road ) roads ( vec_new [Road] )
    ? > ( vec_len [V3] . road line ) 1 { ( vec_push [Road] roads road ) } {}
    ^ ( _fly_of kit w people roads ( boulders_strewn w people roads ) ( vec_new [u] ) `` 0.0 )
}

// A world with what people left in it, as lists. `open`: n × n places of the plan, 1 where the land is kept free of trees,
// or nothing; `from`: where its map is from, and `sea`: what its heights are to be lessened by to be those of the map.
@ _fly_of GpuKit kit World w Places people ( Vec Road ) roads ( Vec Boulder ) stones ( Vec u ) open s from f sea → FlyPack {
    : Plan p . w plan
    : ~ Scene sc ( scene_new `land` )
    ( world_ground_into sc kit w )
    : Ground g ( vec_at [Ground] . sc grounds 0 )
    : ~ FlyPack out @ FlyPack { . p n ( string_from `{"seed":` ) ( vec_with_cap [u] * 24 * . p n . p n ) ( vec_new [i] ) }
    ( string_push_int . out head . p seed )
    ( __number out `n` # f . p n )
    ( __number out `size` . p size )
    ( __number out `tree_line` . p trees )
    ( __number out `sea` sea )
    ( __number out `autumn` . p autumn )
    ( __key out `snowy` )
    ( string_push_str . out head ? ( plan_snowy p ) `true` `false` )
    // where the view begins
    : View v ( world_find_lake w 0 )
    ( __color out `eye` . v eye )
    ( __color out `to` . v at )

    : RowSpan span ( grid_span . g height 1.0 )
    : f lo - . span lo 4.0
    : f to / 65535.0 - + . span hi 4.0 lo
    ( __number out `low` lo )
    ( __number out `high` + . span hi 4.0 )
    ( __list out `height` )
    ~ y . g height { ( __u16 . out data * to - # f y lo ) }
    ( __list out `water` )
    ~ y . g water { ( __u16 . out data * to - # f y lo ) }
    ( __list out `kinds` )
    ( vec_extend [u] . out data . g kinds )

    // the four layers of the ground
    ( __key out `layers` )
    ( string_push_str . out head `[0` )
    : ~ i k 0
    ~ < k 4 {
        : Material m ( vec_at [Material] . sc materials ( vec_at [i] . g layers k ) )
        : ~ FlyPack one @ FlyPack { 0 ( string_from `,{"rough":` ) ( vec_new [u] ) ( vec_new [i] ) }
        ( string_push_float . one head . m rough )
        ( __color one `base` . m base )
        : i tex . . m base_tex tex
        ? >= tex 0 {
            : Image im . ( vec_at [Texture] . sc textures tex ) img
            ~ != 0 & ( vec_len [u] . out data ) 15 { ( vec_push [u] . out data # u 0 ) }
            ( vec_push [i] . out starts ( vec_len [u] . out data ) )
            ( __number one `skin` # f ( vec_len [u] . out data ) )
            ( __number one `wide` # f ( image_width im ) )
            ( __number one `across` / 1.0 . . m base_tex su )
            ( vec_extend [u] . out data . im data )
        } {}
        ( string_push_str . one head `}` )
        ( string_append . out head . one head )
        = k + k 1
    }
    ( string_push_str . out head `]` )

    // what the soil is to plants: how rich, how wet
    : ( Vec TreeKind ) all ( vec_new [TreeKind] )
    = k 0
    ~ < k TREES { ( vec_push [TreeKind] all ( tree_species k ) ) = k + k 1 }
    : WoodMap wood ( __wood_map w all )
    ( __number out `sites` # f . wood n )
    ( __number out `tree_line` . p trees )
    ( __list out `site` )
    = k 0
    ~ < k * . wood n . wood n {
        ( vec_push [u] . out data # u # i * 255.0 ( f_clamp # f ( vec_at [f32] . wood more * 4 k ) 0.0 1.0 ) )
        ( vec_push [u] . out data # u # i * 255.0 ( f_clamp # f ( vec_at [f32] . wood more + * 4 k 1 ) 0.0 1.0 ) )
        = k + k 1
    }

    // the mountains outside
    : Part far ( vec_at [Part] . ( vec_at [Mesh] . sc meshes 0 ) parts 0 )
    ( __number out `beyond_corners` # f ( vec_len [u32] . far idx ) )
    ( __list out `beyond` )
    = k 0
    ~ < k ( part_vertices far ) {
        : V3 at ( at3 . far pos k )
        : V3 n ( at3 . far nrm k )
        ( __f32 . out data . at x ) ( __f32 . out data . at y ) ( __f32 . out data . at z )
        ( __i8 . out data . n x ) ( __i8 . out data . n y ) ( __i8 . out data . n z ) ( vec_push [u] . out data # u 0 )
        : ~ i c 0
        ~ < c 4 { ( __root . out data # f ( vec_at [f32] . far col + * 4 k c ) ) = c + c 1 }
        = k + k 1
    }
    ( __list out `beyond_idx` )
    ~ x . far idx { ( bytes_push_u32_le . out data x ) }

    // what the low plants are coloured like
    : f a . p autumn
    ( __color out `grass` ( v3_lerp ( v3 0.105 0.145 0.034 ) ( v3 0.30 0.21 0.07 ) a ) )
    ( __color out `berry` ( v3_lerp ( v3 0.060 0.105 0.022 ) ( v3 0.24 0.045 0.016 ) a ) )
    ( __color out `heather` ( v3_lerp ( v3 0.075 0.075 0.030 ) ( v3 0.13 0.062 0.030 ) a ) )
    : ( Vec TreeForm ) forms ( __form_list )
    : ( Vec PineTree ) pines ( __pines + * . p seed 100 900 . p autumn forms )
    : ( Vec SpruceTree ) spruces ( __spruces + * . p seed 100 500 . p autumn forms )
    ( __forms out p forms pines spruces )
    ( __trees out kit w forms wood ( __cleared w people roads stones open ) )
    ( __boulders out p stones )
    ( __people out people )
    ( __roads out roads )
    ( __key out `from` )
    ( string_push_str . out head `"` ) ( string_push_str . out head from ) ( string_push_str . out head `"` )

    ^ out
}

// The head with its length before it, and what follows it, at a place that 16 divides.
@ _fly_whole String head0 ( Vec u ) data → ( Vec u ) {
    : ~ String head ( string_clone head0 )
    ( string_push_str head `}` )
    ~ != 0 & + 4 ( string_len head ) 15 { ( string_push_char head 32 ) }
    : ( Vec u ) whole ( vec_with_cap [u] + + 4 ( string_len head ) ( vec_len [u] data ) )
    ( bytes_push_u32_le whole # u32 ( string_len head ) )
    ( bytes_extend_slice whole ( string_bytes head ) )
    ( vec_extend [u] whole data )
    ^ whole
}

// The world of a plan in one piece.
@ fly_pack GpuKit kit Plan p → ( Vec u ) {
    : FlyPack w ( fly_world kit p )
    ^ ( _fly_whole . w head . w data )
}
