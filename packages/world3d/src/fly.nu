// world3d/fly.nu — a made world as numbers that a graphics card draws from in real
// time: the backdrop of a game.
//
// The world goes out in one piece: four bytes that say how long the JSON behind them
// is, the JSON, and lists of numbers at the places it names. Heights and water are two
// bytes a place, trees eight bytes each, sorted into squares and shuffled within them, so
// that the first tenth of a square is a thinner wood of the same kind.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `deps/gpukit/src/checked.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `deps/worldgen/src/worldgen.nu`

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
    ^ p
}

// `head` is JSON without its last brace; `starts`: where each list begins, in this order:
// heights, water, kinds, three skins, the land beyond and its triangles, corners, the
// squares' first trees, trees. `n`: heights a side.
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

// The corners of a part, sixteen bytes each and three to a triangle: place (within
// `size`), how open it lies to the sky, normal, how far across its blade, colour, and
// how far along it: 0 for wood and stone, 255 for a whole leaf, else 1 and up, five
// millimetres each, for a twig that is to be drawn with needles. Of leaves no more than `most` triangles: a share of them, each so much larger.
@ __corners inout FlyPack out Scene sc Part p f size f high i most b needles i seed → i {
    : Material m ( vec_at [Material] . sc materials . p material )
    : b leaf > . m through 0.0
    : i nt ( part_triangles p )
    : f share ? & leaf > nt most / # f most # f nt 1.0
    : f grow ( f_min 2.4 / 1.0 ( float_sqrt share ) )
    : b dyed > ( vec_len [f32] . p col ) 0
    : f to / 32767.0 size
    : ~ i made 0
    : ~ i t 0
    ~ < t nt {
        ? & < share 1.0 >= ( rand_u01 seed t ) share { = t + t 1 continue } {}
        : i a # i ( vec_at [u32] . p idx * 3 t )
        : i b2 # i ( vec_at [u32] . p idx + * 3 t 1 )
        : i c # i ( vec_at [u32] . p idx + * 3 t 2 )
        : V3 mid ( v3_scale ( v3_add ( v3_add ( at3 . p pos a ) ( at3 . p pos b2 ) ) ( at3 . p pos c ) ) 0.3333333333 )
        : ~ i j 0
        ~ < j 3 {
            : i k ? == j 0 a ? == j 1 b2 c
            // (a blade is four corners: its foot, its right side, its tip, its left)
            : i foot * 4 / k 4
            : f across ? & leaf needles ? == % k 4 1 1.0 ? == % k 4 3 -1.0 0.0 0.0
            : f along ? & & leaf needles != % k 4 0 ( v3_dot ( v3_sub ( at3 . p pos k ) ( at3 . p pos foot ) ) ( v3_unit ( v3_sub ( at3 . p pos + foot 2 ) ( at3 . p pos foot ) ) ) ) 0.0
            : V3 at ( v3_lerp mid ( at3 . p pos k ) grow )
            : f up ( f_clamp / . at y high 0.0 1.0 )
            // a crown is lit as the round thing it is, not leaf by leaf
            : V3 round ( v3_unit ( v3 . at x * 0.35 - . at y * 0.35 high . at z ) )
            : V3 n ? leaf ( v3_unit ( v3_add ( v3_scale ( at3 . p nrm k ) 0.45 ) round ) ) ( at3 . p nrm k )
            : f far / ( float_sqrt + * . at x . at x * . at z . at z ) ( f_max 0.2 * * 0.22 high - 1.12 up )
            : f open ? leaf + 0.30 * 0.70 ( f_smoothstep 0.0 1.0 + * 0.75 far * 0.35 up ) 0.75
            : V3 dye ? dyed @ V3 { # f ( vec_at [f32] . p col * 4 k ) # f ( vec_at [f32] . p col + * 4 k 1 ) # f ( vec_at [f32] . p col + * 4 k 2 ) } ( v3_all 1.0 )
            : V3 col ( v3_mul . m base dye )
            ( bytes_push_u16_le . out data # u16 & 65535 # i * to . at x )
            ( bytes_push_u16_le . out data # u16 & 65535 # i * to . at y )
            ( bytes_push_u16_le . out data # u16 & 65535 # i * to . at z )
            ( bytes_push_u16_le . out data # u16 # i * 32767.0 open )
            ( __i8 . out data . n x ) ( __i8 . out data . n y ) ( __i8 . out data . n z ) ( __i8 . out data across )
            ( __root . out data . col x ) ( __root . out data . col y ) ( __root . out data . col z ) ( vec_push [u] . out data # u ? leaf ? needles # i ( f_clamp + 1.5 * 200.0 * along grow 1.0 254.0 ) 255 0 )
            = j + j 1
        }
        = made + made 3
        = t + t 1
    }
    ^ made
}

// A mesh into the list that is open; [first corner, corners] goes into the JSON.
@ __mesh inout FlyPack out Scene sc Mesh m f size f high i most b needles i seed i from → i {
    : ~ i n 0
    ~ p . m parts { = n + n ( __corners out sc p size high most needles + seed n ) }
    ( string_push_str . out head `[` ) ( string_push_int . out head from ) ( string_push_str . out head `,` ) ( string_push_int . out head n ) ( string_push_str . out head `]` )
    ^ + from n
}

// One form of tree, near by and further off, into the list that is open.
@ __tree inout FlyPack out Scene sc Growth g TreeMats tm i s f high i seed i from0 → i {
    : ~ i from from0
    ? > from 0 { ( string_push_str . out head `,` ) } {}
    ( string_push_str . out head `{"kind":` ) ( string_push_int . out head s )
    ( string_push_str . out head `,"high":` ) ( string_push_float . out head high )
    ( string_push_str . out head `,"size":` ) ( string_push_float . out head * 1.25 high )
    ( string_push_str . out head `,"near":` )
    = from ( __mesh out sc ( tree_mesh g tm 1 seed ) * 1.25 high high 11000 != s 2 seed from )
    ( string_push_str . out head `,"far":` )
    = from ( __mesh out sc ( tree_mesh g tm 2 seed ) * 1.25 high high 3200 != s 2 seed from )
    ( string_push_str . out head `}` )
    ^ from
}

// The heights each kind is made in.
@ __heights i species → ( Vec f ) {
    : ( Vec f ) h ( vec_new [f] )
    ? == species 0 { ( vec_push [f] h 5.0 ) ( vec_push [f] h 10.0 ) ( vec_push [f] h 16.0 ) ( vec_push [f] h 23.0 ) } ? == species 1 { ( vec_push [f] h 6.0 ) ( vec_push [f] h 12.0 ) ( vec_push [f] h 18.0 ) } { ( vec_push [f] h 3.5 ) ( vec_push [f] h 6.5 ) ( vec_push [f] h 11.0 ) }
    ^ h
}

: i TWINS 2

// Every form of tree near by and further off, and stones. The heights come back, by form.
@ __forms inout FlyPack out Plan p → ( Vec f ) {
    : ( Vec f ) highs ( vec_new [f] )
    ( __list out `corners` )
    ( __key out `forms` )
    ( string_push_str . out head `[` )
    : ~ i from 0
    : ~ i s 0
    ~ < s 3 {
        : Species sp ? == s 0 @ Species { Spruce } ? == s 1 @ Species { Pine } @ Species { Birch }
        : ( Vec f ) made ( __heights s )
        ~ high made {
            : ~ i twin 0
            ~ < twin TWINS {
                : ~ Scene sc ( scene_new `tree` )
                : i seed + + * . p seed 100 * s 40 ( vec_len [f] highs )
                : TreeMats tm ( tree_materials sc sp . p autumn twin )
                : Growth g ( growth_new sp high seed )
                = from ( __tree out sc g tm s high seed from )
                ( vec_push [f] highs high )
                = twin + twin 1
            }
        }
        = s + s 1
    }
    // behind them the bent ones, one of each species
    = s 0
    ~ < s 3 {
        : Species sp ? == s 0 @ Species { Spruce } ? == s 1 @ Species { Pine } @ Species { Birch }
        : f high ? == s 0 16.0 ? == s 1 18.0 11.0
        : ~ Scene sc ( scene_new `tree` )
        : i seed + + * . p seed 100 * s 40 39
        : TreeMats tm ( tree_materials sc sp . p autumn 1 )
        : Growth g ( growth_bent sp high seed BENT_CROOK )
        = from ( __tree out sc g tm s high seed from )
        ( vec_push [f] highs high )
        = s + s 1
    }
    ( string_push_str . out head `]` )
    ( __key out `stones` )
    ( string_push_str . out head `[` )
    : ~ i k 0
    ~ < k 4 {
        : ~ Scene sc ( scene_new `stone` )
        : ~ Part r ( rock_part + + * . p seed 1000 70 k 3 * 0.25 # f k 0.5 )
        = . r material ( rock_material sc )
        ? > k 0 { ( string_push_str . out head `,` ) } {}
        = from ( __mesh out sc ( mesh_of_part `stone` r . r material ) 1.0 1.0 1000000 F k from )
        = k + k 1
    }
    ( string_push_str . out head `]` )
    ^ highs
}

// ── the wood ──

// Squares the trees are sorted into, a side.
: i SQUARES 32

// The form for a tree of `kind` (1 spruce, 2 pine, 3 birch) that is `high`.
@ __form_for ( Vec f ) highs i kind f high i twin → i {
    : i lo ? == kind 1 0 ? == kind 2 * 4 TWINS * 7 TWINS
    : i many ? == kind 1 4 3
    : ~ i best 0
    : ~ f off 1.0e9
    : ~ i j 0
    ~ < j many {
        : f d ( float_abs ( float_log / high ( vec_at [f] highs + lo * j TWINS ) ) )
        ? < d off { = off d = best j } {}
        = j + j 1
    }
    ^ + + lo * best TWINS twin
}

// Eight bytes a tree: where it stands in its square, its form, how large, how turned, how light.
@ __trees inout FlyPack out GpuKit kit World w ( Vec f ) highs → v {
    : Plan p . w plan
    : Stands all ( stand_trees kit w ( soil_new kit w ( vec_new [V3] ) ) )
    : i n ( stands_len all )
    : f wide / . p size # f SQUARES
    : f half * 0.5 . p size
    : i many * SQUARES SQUARES
    : ( Vec i ) from ( vec_zeroed [i] + many 1 )
    : ( Vec i ) in ( vec_with_cap [i] n )
    : ~ i k 0
    ~ < k n {
        : i a ( __square / + ( stand_num all k 0 ) half wide )
        : i b2 ( __square / + ( stand_num all k 1 ) half wide )
        : i q ? == 4 # i ( stand_num all k 2 ) -1 + * b2 SQUARES a
        ( vec_push [i] in q )
        ? >= q 0 { ( vec_put [i] from + q 1 + 1 ( vec_at [i] from + q 1 ) ) } {}
        = k + k 1
    }
    = k 0
    ~ < k many { ( vec_put [i] from + k 1 + ( vec_at [i] from k ) ( vec_at [i] from + k 1 ) ) = k + k 1 }
    : i standing ( vec_at [i] from many )
    : ( Vec i ) who ( vec_zeroed [i] standing )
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
    ( __number out `trees` # f standing )
    ( __number out `squares` # f SQUARES )
    ( __list out `tree_from` )
    ~ x from { ( bytes_push_u32_le . out data # u32 x ) }
    ( __list out `tree_at` )
    ~ t who {
        : f x ( stand_num all t 0 )
        : f z ( stand_num all t 1 )
        : i kind # i ( stand_num all t 2 )
        : i h ( hash3 . p seed t 5 0 )
        : f u1 ( hash_u01 h )
        : f u2 ( hash_u01 ( hash_mix h ) )
        : f u3 ( hash_u01 ( hash_mix + h 1 ) )
        : f high * ( tree_height kind ( stand_num all t 3 ) ) + 0.9 * 0.2 u1
        : i form ? < ( hash_u01 ( hash_mix + h 2 ) ) BENT_SHARE + - ( vec_len [f] highs ) 4 kind ( __form_for highs kind high # i * u2 # f TWINS )
        : f a / + x half wide
        : f b2 / + z half wide
        ( __u16 . out data * 65535.0 - a # f ( __square a ) )
        ( __u16 . out data * 65535.0 - b2 # f ( __square b2 ) )
        ( vec_push [u] . out data # u form )
        ( vec_push [u] . out data # u # i ( f_clamp * 100.0 / high ( vec_at [f] highs form ) 1.0 255.0 ) )
        ( vec_push [u] . out data # u # i * 255.0 u3 )
        ( vec_push [u] . out data # u # i * 255.0 u1 )
    }
}

@ __square f a → i { ^ # i ( f_clamp a 0.0 - # f SQUARES 0.001 ) }

// ── all of it ──

// The world of a plan as lists.
@ fly_world GpuKit kit Plan p → FlyPack {
    : World w ( world_new kit p )
    : ~ Scene sc ( scene_new `land` )
    ( world_ground_into sc kit w )
    : Ground g ( vec_at [Ground] . sc grounds 0 )
    : ~ FlyPack out @ FlyPack { . p n ( string_from `{"seed":` ) ( vec_with_cap [u] * 24 * . p n . p n ) ( vec_new [i] ) }
    ( string_push_int . out head . p seed )
    ( __number out `n` # f . p n )
    ( __number out `size` . p size )
    ( __number out `tree_line` . p trees )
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
    : ( Vec f ) highs ( __forms out p )
    ( __trees out kit w highs )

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
