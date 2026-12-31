// model3d/gltf_draco.nu — Draco's mesh bitstream 2.2, as KHR_draco_mesh_compression
// carries it: both ways of coding triangles (one after another, and Edgebreaker
// with plain or valence-coded symbols), every way of coding attributes that
// such a file may use, and every predictor.
//
//   ( _draco_unpack packed json attributes most )  → Draco     `why` where it cannot
//   ( _draco_floats d `NORMAL` 3 kind norm )  → ? ( Vec f32 )
//   ( _draco_ints d `JOINTS_0` 4 )            → ? ( Vec u32 )
//   ( _draco_triangles d )                    → ? ( Vec u32 )
//
// The stream is not to be trusted: counts are held against the bytes there are,
// every number that names a corner, a vertex or a value is checked where it is
// used, and a walk around a vertex ends after as many steps as there are corners.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/ext/json_doc.nu`

// An attribute, a value for each point: whole numbers, or floats.
: DracoAttr { i id i comps b real ( Vec f32 ) floats ( Vec i32 ) ints }

: Draco { s why i points ( Vec u32 ) idx ( Vec DracoAttr ) attrs ( Vec String ) names ( Vec i ) ids b any }

@ _draco_none → Draco { ^ ( __no `` ) }

@ __no s why → Draco { ^ @ Draco { why 0 ( vec_new [u32] ) ( vec_new [DracoAttr] ) ( vec_new [String] ) ( vec_new [i] ) F } }

// ── what is asked of it ──

@ __named Draco d s key → i {
    ? ! . d any { ^ -1 } {}
    : ~ i k 0
    ~ n . d names {
        ? != 0 ( nurl_str_eq ( string_data n ) key ) {
            : i id ( vec_at [i] . d ids k )
            : ~ i j 0
            ~ a . d attrs { ? == . a id id { ^ j } {} = j + j 1 }
        } {}
        = k + k 1
    }
    ^ -1
}

@ _draco_bytes Draco d → i {
    : ~ i n * 4 ( vec_len [u32] . d idx )
    ~ a . d attrs { = n + n * 4 * . a comps . d points }
    ^ n
}

@ _draco_floats Draco d s key i comps i kind b norm → ?( Vec f32 ) {
    : i k ( __named d key )
    ? < k 0 { ^ @ ?( Vec f32 ) { F } } {}
    : DracoAttr a ( vec_at [DracoAttr] . d attrs k )
    ? != . a comps comps { ^ @ ?( Vec f32 ) { T ( vec_new [f32] ) } } {}
    // bounded: what `_draco_bytes` counts, asked for when it was unpacked
    ? . a real { ^ @ ?( Vec f32 ) { T ( vec_clone [f32] . a floats ) } } {}
    : f top ? ! norm 1.0 ? == kind 5120 127.0 ? == kind 5121 255.0 ? == kind 5122 32767.0 ? == kind 5123 65535.0 1.0
    // bounded: what `_draco_bytes` counts, asked for when it was unpacked
    : ( Vec f32 ) out ( vec_with_cap [f32] ( vec_len [i32] . a ints ) )
    ~ v . a ints { : f x / # f # i v top ( vec_push [f32] out # f32 ? & norm < x -1.0 -1.0 x ) }
    ^ @ ?( Vec f32 ) { T out }
}

@ _draco_ints Draco d s key i comps → ?( Vec u32 ) {
    : i k ( __named d key )
    ? < k 0 { ^ @ ?( Vec u32 ) { F } } {}
    : DracoAttr a ( vec_at [DracoAttr] . d attrs k )
    : ( Vec u32 ) out ( vec_new [u32] )
    ? | != . a comps comps . a real { ^ @ ?( Vec u32 ) { T out } } {}
    ~ v . a ints { ( vec_push [u32] out # u32 & # i v 4294967295 ) }
    ^ @ ?( Vec u32 ) { T out }
}

@ _draco_triangles Draco d → ?( Vec u32 ) {
    // bounded: what `_draco_bytes` counts, asked for when it was unpacked
    ? . d any { ^ @ ?( Vec u32 ) { T ( vec_clone [u32] . d idx ) } } {}
    ^ @ ?( Vec u32 ) { F }
}

// ── bytes ──

// Where the reading is; `why` once something is wrong.
// `solo`: positions are the only attribute with triangles of its own.
: DrIn { i at s why b solo }

inline @ __bad DrIn r → b { ^ != 0 ( nurl_str_len . r why ) }

@ __wrong inout DrIn r s why → v { ? ( __bad r ) {} { = . r why why } }

inline @ __u8 ( Slice u ) b inout DrIn r → i {
    ? >= . r at ( slice_len [u] b ) { ( __wrong r `it ends too early` ) ^ 0 } {}
    : i v # i ( slice_at [u] b . r at )
    = . r at + . r at 1
    ^ v
}

@ __u32 ( Slice u ) b inout DrIn r → i {
    ? > + . r at 4 ( slice_len [u] b ) { ( __wrong r `it ends too early` ) ^ 0 } {}
    : i v ( slice_u32_le b . r at )
    = . r at + . r at 4
    ^ v
}

// Seven bits a byte, up to 2^56.
@ __var ( Slice u ) b inout DrIn r → i {
    : ~ i v 0
    : ~ i shift 0
    ~ < shift 56 {
        : i c ( __u8 b r )
        = v | v << & c 127 shift
        ? < c 128 { ^ v } {}
        = shift + shift 7
    }
    ( __wrong r `a number that does not end` )
    ^ 0
}

// `n` bytes from here on.
@ __take ( Slice u ) b i n inout DrIn r → ( Slice u ) {
    ? | < n 0 > n - ( slice_len [u] b ) . r at { ( __wrong r `it ends too early` ) ^ ( slice_window [u] b 0 0 ) } {}
    : i from . r at
    = . r at + from n
    ^ ( slice_window [u] b from n )
}

inline @ __i32 i v → i { ^ - & v 2147483647 & v 2147483648 }

inline @ __signed i v → i { ^ ? == & v 1 0 >> v 1 - - 0 >> v 1 1 }

// `n` bits from bit `at` on, the lowest first.
inline @ __bits ( Slice u ) b i at i n → i {
    : ~ i v 0
    : ~ i got 0
    : ~ i k >> at 3
    : ~ i skip & at 7
    ~ < got n {
        = v | v << >> ( slice_byte b k ) skip got
        = got + got - 8 skip
        = skip 0
        = k + k 1
    }
    ^ & v - << 1 n 1
}

// ── entropy ──

// Both kinds of range coder: a state, and bytes that come from the back.
: DrAns { i state i left }

@ __ans ( Slice u ) b i base → DrAns {
    : i n ( slice_len [u] b )
    ? == n 0 { ^ @ DrAns { base 0 } } {}
    : i size + 1 >> ( slice_byte b - n 1 ) 6
    ? > size n { ^ @ DrAns { base 0 } } {}
    : ~ i v 0
    : ~ i k 0
    ~ < k size { = v | v << ( slice_byte b + - n size k ) * 8 k = k + k 1 }
    ^ @ DrAns { + base & v - << 1 - * 8 size 2 1 - n size }
}

inline @ __flag ( Slice u ) b inout DrAns a i zero → b {
    : i p - 256 zero
    ? & < . a state 4096 > . a left 0 {
        = . a left - . a left 1
        = . a state | << . a state 8 ( slice_byte b . a left )
    } {}
    : i x . a state
    : i q * >> x 8 p
    ? < & x 255 p { = . a state + q & x 255 ^ T } {}
    = . a state - - x q p
    ^ F
}

// A coder's bits with their probability, as they follow in the stream.
: DrFlags { ( Slice u ) b i zero DrAns a }

@ __flags ( Slice u ) b inout DrIn r → DrFlags {
    : i zero ( __u8 b r )
    : i n ( __var b r )
    : ( Slice u ) w ( __take b n r )
    ^ @ DrFlags { w zero ( __ans w 4096 ) }
}

: DrTable { i bits ( Vec i32 ) lut ( Vec i32 ) prob ( Vec i32 ) from }

@ __table ( Slice u ) b i bits inout DrIn r → DrTable {
    : i n ( __var b r )
    : i whole << 1 bits
    : DrTable t @ DrTable { bits ( vec_new [i32] ) ( vec_new [i32] ) ( vec_new [i32] ) }
    ? | ( __bad r ) > n * 64 + 1 - ( slice_len [u] b ) . r at { ( __wrong r `more symbols than it can hold` ) ^ t } {}
    // bounded: checked above: 64 for each byte that is left
    ( vec_reserve [i32] . t prob n )
    ~ & < ( vec_len [i32] . t prob ) n ! ( __bad r ) {
        : i d ( __u8 b r )
        : i token & d 3
        ? == token 3 {
            : ~ i k 0
            ~ <= k >> d 2 { ( vec_push [i32] . t prob # i32 0 ) = k + k 1 }
        } {
            : ~ i p >> d 2
            : ~ i k 0
            ~ < k token { = p | p << ( __u8 b r ) - * 8 + k 1 2 = k + k 1 }
            ( vec_push [i32] . t prob # i32 p )
        }
    }
    ? | ( __bad r ) != ( vec_len [i32] . t prob ) n { ( __wrong r `a table of symbols that is damaged` ) ^ t } {}
    // bounded: a table of 2^20 numbers at most
    ( vec_reserve [i32] . t lut whole )
    : ~ i sum 0
    : ~ i k 0
    ~ < k n {
        ( vec_push [i32] . t from # i32 sum )
        : i p # i ( vec_at [i32] . t prob k )
        ? > p - whole sum { ( __wrong r `probabilities of more than one` ) ^ t } {}
        : ~ i j 0
        ~ < j p { ( vec_push [i32] . t lut # i32 k ) = j + j 1 }
        = sum + sum p
        = k + k 1
    }
    ? & != sum whole > n 0 { ( __wrong r `probabilities of less than one` ) } {}
    ^ t
}

inline @ __symbol ( Slice u ) b inout DrAns a ( Slice i32 ) lut ( Slice i32 ) prob ( Slice i32 ) from i bits i base → i {
    ~ & < . a state base > . a left 0 {
        = . a left - . a left 1
        = . a state | << . a state 8 ( slice_byte b . a left )
    }
    : i rem & . a state - << 1 bits 1
    : i s0 # i ( slice_at [i32] lut rem )
    = . a state - + * >> . a state bits # i ( slice_at [i32] prob s0 ) rem # i ( slice_at [i32] from s0 )
    ^ s0
}

// `n` numbers, in groups of `comps`.
@ __symbols ( Slice u ) b i n i comps inout DrIn r → ( Vec i32 ) {
    : ( Vec i32 ) out ( vec_new [i32] )
    ? == n 0 { ^ out } {}
    : i scheme ( __u8 b r )
    ? > scheme 1 { ( __wrong r `a way of coding numbers that is not known` ) ^ out } {}
    : i most ? == scheme 1 ( __u8 b r ) 0
    ? > most 32 { ( __wrong r `numbers of too many bits` ) ^ out } {}
    : i want / * 3 most 2
    : i bits ? == scheme 0 12 ? > want 20 20 ? < want 12 12 want
    : DrTable t ( __table b bits r )
    ? ( __bad r ) { ^ out } {}
    ? == 0 ( vec_len [i32] . t lut ) { ( __wrong r `a table of no symbols` ) ^ out } {}
    : i size ( __var b r )
    : ( Slice u ) w ( __take b size r )
    ? ( __bad r ) { ^ out } {}
    : i base << 4 bits
    : ~ DrAns a ( __ans w base )
    : ( Slice i32 ) lut ( slice_from_vec [i32] . t lut )
    : ( Slice i32 ) prob ( slice_from_vec [i32] . t prob )
    : ( Slice i32 ) from ( slice_from_vec [i32] . t from )
    // bounded: n values of an attribute, checked against `room` where it is read
    ( vec_reserve [i32] out n )
    ? == scheme 1 {
        : ~ i k 0
        ~ < k n { ( vec_push [i32] out # i32 ( __symbol w a lut prob from bits base ) ) = k + k 1 }
        ^ out
    } {}
    // each group: how many bits its numbers have, and those bits
    : i total * 8 - ( slice_len [u] b ) . r at
    : ( Slice u ) rest ( slice_window [u] b . r at - ( slice_len [u] b ) . r at )
    : ~ i at 0
    : ~ i k 0
    ~ < k n {
        : i width ( __symbol w a lut prob from bits base )
        ? | > width 32 > * width comps - total at { ( __wrong r `it ends too early` ) ^ out } {}
        : ~ i c 0
        ~ < c comps { ( vec_push [i32] out # i32 ( __i32 ( __bits rest at width ) ) ) = at + at width = c + c 1 }
        = k + k comps
    }
    = . r at + . r at / + at 7 8
    ^ out
}

// ── triangles with their neighbours ──

// `opp`: the corner across the edge that faces a corner, -1 for none; `vert`: the
// vertex at a corner; `left`: the corner of a vertex furthest to its left.
: DrMesh { i faces ( Vec i32 ) opp ( Vec i32 ) vert ( Vec i32 ) left ( Vec b ) hole }

inline @ __next i c → i { ^ ? < c 0 c ? == % c 3 2 - c 2 + c 1 }

inline @ __prev i c → i { ^ ? < c 0 c ? == % c 3 0 + c 2 - c 1 }

inline @ __get ( Vec i32 ) v i k → i { ^ ? < k 0 -1 # i ( vec_at [i32] v k ) }

inline @ __set ( Vec i32 ) v i k i x → v { ( vec_put [i32] v k # i32 x ) }

inline @ __swing_left ( Vec i32 ) opp i c → i { ^ ( __next ( __get opp ( __next c ) ) ) }

inline @ __swing_right ( Vec i32 ) opp i c → i { ^ ( __prev ( __get opp ( __prev c ) ) ) }

@ __filled i n i x → ( Vec i32 ) {
    // bounded: n is a number of corners or points, checked against `room` and `most`
    : ( Vec i32 ) v ( vec_with_cap [i32] n )
    : ~ i k 0
    ~ < k n { ( vec_push [i32] v # i32 x ) = k + k 1 }
    ^ v
}

@ __all_true i n → ( Vec b ) {
    // bounded: n is a number of corners or points, checked against `room` and `most`
    : ( Vec b ) v ( vec_with_cap [b] n )
    : ~ i k 0
    ~ < k n { ( vec_push [b] v T ) = k + k 1 }
    ^ v
}

: DrSplit { i source i split b right }

: i DR_C 0
: i DR_S 1
: i DR_L 3
: i DR_R 5
: i DR_E 7

// Joins two corners across an edge; F where one has a neighbour already.
@ __join DrMesh m i a i c → b {
    ? | | < a 0 < c 0 == a c { ^ F } {}
    ? | >= ( __get . m opp a ) 0 >= ( __get . m opp c ) 0 { ^ F } {}
    ( __set . m opp a c )
    ( __set . m opp c a )
    ^ T
}

: DrSymbols {
    b by_valence
    ( Slice u ) bits  // plain: one bit for C, three for the others
    ( Vec ( Vec i32 ) ) contexts
    ( Vec i ) left  // of each context
    ( Vec i32 ) valence
}

@ __more DrMesh m → i { ( vec_push [i32] . m left # i32 -1 ) ^ - ( vec_len [i32] . m left ) 1 }

@ __grow ( Vec i32 ) valence i v i by → v { ? & >= v 0 < v ( vec_len [i32] valence ) { ( __set valence v + by ( __get valence v ) ) } {} }

// The triangles, by Edgebreaker's symbols in the order opposite to the coder's.
// How many vertices they have.
@ __connect DrMesh m DrSymbols sy i symbols ( Vec DrSplit ) splits i most DrFlags start inout DrIn r → i {
    : s damaged `its triangles are damaged`
    : ( Vec i ) stack ( vec_new [i] )
    // corners kept for a later S, by its number
    : ( Vec i ) kept ( vec_new [i] )
    : ~ ( Vec i32 ) waits ( __filled + symbols 1 -1 )
    : ~ i next_split - ( vec_len [DrSplit] splits ) 1
    : ~ i bit 0
    : ~ i context -1
    : ~ i faces 0
    : ~ i steps 0
    : i corners * 3 . m faces
    : ~ ( Vec i ) alone ( vec_new [i] )
    : ~ i id 0
    ~ < id symbols {
        : ~ i sym DR_E
        ? . sy by_valence {
            ? >= context 0 {
                : i left - ( vec_at [i] . sy left context ) 1
                ? < left 0 { ( __wrong r damaged ) ^ 0 } {}
                ( vec_put [i] . sy left context left )
                : i code # i ( vec_at [i32] ( vec_at [( Vec i32 )] . sy contexts context ) left )
                = sym ? == code 0 DR_C ? == code 1 DR_S ? == code 2 DR_L ? == code 3 DR_R ? == code 4 DR_E -1
            } {}
        } {
            ? > bit * 8 ( slice_len [u] . sy bits ) { ( __wrong r damaged ) ^ 0 } {}
            ? == ( __bits . sy bits bit 1 ) 0 { = sym DR_C = bit + bit 1 } { = sym ( __bits . sy bits bit 3 ) = bit + bit 3 }
        }
        : i c * 3 faces
        = faces + faces 1
        : i n ( vec_len [i] stack )
        ? & == n 0 != sym DR_E { ( __wrong r damaged ) ^ 0 } {}
        : ~ i top ? > n 0 ( vec_at [i] stack - n 1 ) -1
        ? == sym DR_C {
            : i x ( __get . m vert ( __next top ) )
            : i lm ? >= x 0 ( __get . m left x ) -1
            : i cb ( __next lm )
            ? < cb 0 { ( __wrong r damaged ) ^ 0 } {}
            : i pa ( __get . m vert ( __prev top ) )
            : i nb ( __get . m vert ( __next cb ) )
            ? | | == x pa == x nb | < pa 0 < nb 0 { ( __wrong r damaged ) ^ 0 } {}
            ? & != top cb & ( __join m top + c 1 ) ( __join m cb + c 2 ) {} { ( __wrong r damaged ) ^ 0 }
            ( __set . m vert c x ) ( __set . m vert + c 1 nb ) ( __set . m vert + c 2 pa )
            ( __set . m left pa + c 2 )
            ( vec_put [b] . m hole x F )
            ( vec_put [i] stack - n 1 c )
        } ? | == sym DR_R == sym DR_L {
            : i across ? == sym DR_R + c 2 + c 1
            : i cl ? == sym DR_R + c 1 c
            : i cr ? == sym DR_R c + c 2
            ? ( __join m across top ) {} { ( __wrong r damaged ) ^ 0 }
            : i v ( __more m )
            ? >= v most { ( __wrong r damaged ) ^ 0 } {}
            ( __set . m vert across v )
            ( __set . m left v across )
            : i vr ( __get . m vert ( __prev top ) )
            : i vl ( __get . m vert ( __next top ) )
            ? | < vr 0 < vl 0 { ( __wrong r damaged ) ^ 0 } {}
            ( __set . m vert cr vr )
            ( __set . m left vr cr )
            ( __set . m vert cl vl )
            ( vec_put [i] stack - n 1 c )
        } ? == sym DR_S {
            : ?i _p ( vec_pop [i] stack )
            : i w # i ( vec_at [i32] waits id )
            ? >= w 0 { ( vec_push [i] stack ( vec_at [i] kept w ) ) } {}
            : i n2 ( vec_len [i] stack )
            ? == n2 0 { ( __wrong r damaged ) ^ 0 } {}
            : i ca ( vec_at [i] stack - n2 1 )
            ? & != ca top & ( __join m ca + c 2 ) ( __join m top + c 1 ) {} { ( __wrong r damaged ) ^ 0 }
            : i vp ( __get . m vert ( __prev ca ) )
            : i va ( __get . m vert ( __next ca ) )
            : i vb ( __get . m vert ( __prev top ) )
            : ~ i cn ( __next top )
            : i vn ( __get . m vert cn )
            ? | | < vp 0 < va 0 | < vb 0 < vn 0 { ( __wrong r damaged ) ^ 0 } {}
            ( __set . m vert c vp ) ( __set . m vert + c 1 va ) ( __set . m vert + c 2 vb )
            ( __set . m left vb + c 2 )
            ? . sy by_valence { ( __grow . sy valence vp ( __get . sy valence vn ) ) } {}
            ( __set . m left vp ( __get . m left vn ) )
            : i first cn
            ~ >= cn 0 {
                ( __set . m vert cn vp )
                = cn ( __swing_left . m opp cn )
                = steps + steps 1
                ? | == cn first > steps * 64 + 16 corners { ( __wrong r damaged ) ^ 0 } {}
            }
            ( __set . m left vn -1 )
            ( vec_push [i] alone vn )
            ( vec_put [i] stack - n2 1 c )
        } ? == sym DR_E {
            : i v ( __more m )
            : i v1 ( __more m )
            : i v2 ( __more m )
            ? >= v2 most { ( __wrong r damaged ) ^ 0 } {}
            ( __set . m vert c v ) ( __set . m vert + c 1 v1 ) ( __set . m vert + c 2 v2 )
            ( __set . m left v c ) ( __set . m left v1 + c 1 ) ( __set . m left v2 + c 2 )
            ( vec_push [i] stack c )
        } { ( __wrong r damaged ) ^ 0 }
        ? . sy by_valence {
            : i v0 ( __get . m vert c )
            : i v1 ( __get . m vert + c 1 )
            : i v2 ( __get . m vert + c 2 )
            : i more0 ? == sym DR_E 2 ? | == sym DR_R == sym DR_L 1 0
            ( __grow . sy valence v0 more0 )
            ( __grow . sy valence v1 ? | == sym DR_L == sym DR_E 2 1 )
            ( __grow . sy valence v2 ? | == sym DR_R == sym DR_E 2 1 )
            : i now ( __get . sy valence v1 )
            = context - ? < now 2 2 ? > now 7 7 now 2
        } {}
        ? & != sym DR_C != sym DR_S {
            : i coder - - symbols id 1
            ~ & >= next_split 0 == . ( vec_at [DrSplit] splits ? < next_split 0 0 next_split ) source coder {
                : DrSplit sp ( vec_at [DrSplit] splits next_split )
                = next_split - next_split 1
                : i to - - symbols . sp split 1
                ? | < to 0 >= to symbols { ( __wrong r damaged ) ^ 0 } {}
                ( __set waits to ( vec_len [i] kept ) )
                ( vec_push [i] kept ? . sp right ( __next c ) ( __prev c ) )
            }
        } {}
        = id + id 1
    }
    // faces inside, where the coder began
    : ~ DrAns a . start a
    ~ > ( vec_len [i] stack ) 0 {
        : i ca ( vec_at [i] stack - ( vec_len [i] stack ) 1 )
        : ?i _p ( vec_pop [i] stack )
        ? ( __flag . start b a . start zero ) {
            ? >= faces . m faces { ( __wrong r damaged ) ^ 0 } {}
            : i vn ( __get . m vert ( __next ca ) )
            : i cb ( __next ? >= vn 0 ( __get . m left vn ) -1 )
            : i vx ( __get . m vert ( __next cb ) )
            : i cc ( __next ? >= vx 0 ( __get . m left vx ) -1 )
            : i vp ( __get . m vert ( __next cc ) )
            ? | | == ca cb == ca cc | == cb cc | < vn 0 | < vx 0 < vp 0 { ( __wrong r damaged ) ^ 0 } {}
            : i c * 3 faces
            = faces + faces 1
            ? & & ( __join m c ca ) ( __join m + c 1 cb ) ( __join m + c 2 cc ) {} { ( __wrong r damaged ) ^ 0 }
            ( __set . m vert c vx ) ( __set . m vert + c 1 vp ) ( __set . m vert + c 2 vn )
            ( vec_put [b] . m hole vx F ) ( vec_put [b] . m hole vp F ) ( vec_put [b] . m hole vn F )
        } {}
    }
    ? != faces . m faces { ( __wrong r damaged ) ^ 0 } {}
    : ~ i nv ( vec_len [i32] . m left )
    ? . r solo {
        // the numbers of vertices are those of points: no gaps
        ~ gap alone {
            : ~ i src - nv 1
            ~ & >= src 0 < ( __get . m left src ) 0 { = nv - nv 1 = src - nv 1 }
            ? >= src gap {
                : i first ( __get . m left src )
                : ~ i c first
                : ~ b back F
                ~ >= c 0 {
                    ? != ( __get . m vert c ) src { ( __wrong r damaged ) ^ 0 } {}
                    ( __set . m vert c gap )
                    = steps + steps 1
                    ? > steps * 64 + 16 corners { ( __wrong r damaged ) ^ 0 } {}
                    ? back { = c ( __swing_right . m opp c ) } {
                        = c ( __swing_left . m opp c )
                        ? == c first { = c -1 } ? < c 0 { = back T = c ( __swing_right . m opp first ) } {}
                    }
                }
                ( __set . m left gap first )
                ( __set . m left src -1 )
                ( vec_put [b] . m hole gap ( vec_at [b] . m hole src ) )
                ( vec_put [b] . m hole src F )
                = nv - nv 1
            } {}
        }
    } {}
    ^ nv
}

// ── attributes and their seams ──

// The triangles as an attribute sees them: cut open where its value jumps.
: DrSeen { ( Vec i32 ) opp ( Vec i32 ) vert ( Vec i32 ) left }

@ __cut_open DrMesh m ( Vec b ) seam inout DrIn r → DrSeen {
    : i corners * 3 . m faces
    // bounded: as large as the mesh, which was checked against `room`
    : DrSeen s @ DrSeen { ( vec_clone [i32] . m opp ) ( __filled corners -1 ) ( vec_new [i32] ) }
    // bounded: as large as the mesh, which was checked against `room`
    : ( Vec b ) on ( vec_zeroed [b] ( vec_len [i32] . m left ) )
    : ~ i c 0
    ~ < c corners {
        ? ( vec_at [b] seam c ) {
            ( __set . s opp c -1 )
            ( vec_put [b] on ( __get . m vert ( __next c ) ) T )
            ( vec_put [b] on ( __get . m vert ( __prev c ) ) T )
        } {}
        = c + c 1
    }
    : ~ i steps 0
    : ~ i v 0
    ~ < v ( vec_len [i32] . m left ) {
        : i start ( __get . m left v )
        ? >= start 0 {
            : ~ i first start
            ? ( vec_at [b] on v ) {
                : ~ i act ( __swing_left . s opp first )
                ~ >= act 0 {
                    = first act
                    = act ( __swing_left . s opp act )
                    = steps + steps 1
                    ? | == act start > steps * 8 + 16 corners { ( __wrong r `its seams are damaged` ) ^ s } {}
                }
            } {}
            : ~ i now ( vec_len [i32] . s left )
            ( vec_push [i32] . s left # i32 first )
            ( __set . s vert first now )
            : ~ i act ( __swing_right . m opp first )
            ~ & >= act 0 != act first {
                ? ( vec_at [b] seam ( __next act ) ) {
                    = now ( vec_len [i32] . s left )
                    ( vec_push [i32] . s left # i32 act )
                } {}
                ( __set . s vert act now )
                = act ( __swing_right . m opp act )
                = steps + steps 1
                ? > steps * 8 + 16 corners { ( __wrong r `its seams are damaged` ) ^ s } {}
            }
        } {}
        = v + v 1
    }
    = c 0
    ~ < c corners { ? < ( __get . s vert c ) 0 { ( __wrong r `its seams are damaged` ) ^ s } {} = c + c 1 }
    ^ s
}

// The order in which values come: `corner` has a corner for each, `entry` the
// value of each vertex.
: DrOrder { ( Vec i32 ) corner ( Vec i32 ) entry }

inline @ __meet DrOrder o i v i c → b {
    ? | < v 0 >= ( __get . o entry v ) 0 { ^ F } {}
    ( __set . o entry v ( vec_len [i32] . o corner ) )
    ( vec_push [i32] . o corner # i32 c )
    ^ T
}

inline @ __seen ( Vec b ) faces i c → b { ^ ? < c 0 T ( vec_at [b] faces / c 3 ) }

@ __by_depth DrSeen s i faces → DrOrder {
    : DrOrder o @ DrOrder { ( vec_new [i32] ) ( __filled ( vec_len [i32] . s left ) -1 ) }
    // bounded: as large as the mesh, which was checked against `room`
    : ( Vec b ) done ( vec_zeroed [b] faces )
    : ( Vec i ) stack ( vec_new [i] )
    : ~ i f0 0
    ~ < f0 faces {
        ? ( vec_at [b] done f0 ) {} {
            : i c0 * 3 f0
            : b _a ( __meet o ( __get . s vert + c0 1 ) + c0 1 )
            : b _b ( __meet o ( __get . s vert + c0 2 ) + c0 2 )
            ( vec_push [i] stack c0 )
            ~ > ( vec_len [i] stack ) 0 {
                : ~ i c ( vec_at [i] stack - ( vec_len [i] stack ) 1 )
                ? ( __seen done c ) { : ?i _p ( vec_pop [i] stack ) continue } {}
                ~ T {
                    ( vec_put [b] done / c 3 T )
                    : i v ( __get . s vert c )
                    ? ( __meet o v c ) {
                        : i lm ( __get . s left v )
                        ? & >= lm 0 >= ( __swing_left . s opp lm ) 0 {
                            : i to ( __get . s opp ( __next c ) )
                            ? ! ( __seen done to ) { = c to continue } {}
                        } {}
                    } {}
                    : i right ( __get . s opp ( __next c ) )
                    : i left ( __get . s opp ( __prev c ) )
                    ? ( __seen done right ) {
                        ? ( __seen done left ) { : ?i _p ( vec_pop [i] stack ) break } {}
                        = c left
                    } {
                        ? ( __seen done left ) { = c right } {
                            ( vec_put [i] stack - ( vec_len [i] stack ) 1 left )
                            ( vec_push [i] stack right )
                            break
                        }
                    }
                }
            }
        }
        = f0 + f0 1
    }
    ^ o
}

@ __by_degree DrSeen s i faces → DrOrder {
    : DrOrder o @ DrOrder { ( vec_new [i32] ) ( __filled ( vec_len [i32] . s left ) -1 ) }
    // bounded: as large as the mesh, which was checked against `room`
    : ( Vec b ) done ( vec_zeroed [b] faces )
    : ( Vec i32 ) degree ( __filled ( vec_len [i32] . s left ) 0 )
    : ( Vec ( Vec i ) ) stacks ( vec_new [( Vec i )] )
    ( vec_push [( Vec i )] stacks ( vec_new [i] ) ) ( vec_push [( Vec i )] stacks ( vec_new [i] ) ) ( vec_push [( Vec i )] stacks ( vec_new [i] ) )
    : ~ i f0 0
    ~ < f0 faces {
        : i c0 * 3 f0
        ( vec_push [i] ( vec_at [( Vec i )] stacks 0 ) c0 )
        : ~ i best 0
        : b _a ( __meet o ( __get . s vert + c0 1 ) + c0 1 )
        : b _b ( __meet o ( __get . s vert + c0 2 ) + c0 2 )
        : b _c ( __meet o ( __get . s vert c0 ) c0 )
        ~ T {
            : ~ i c -1
            ~ & < c 0 < best 3 {
                ?? ( vec_pop [i] ( vec_at [( Vec i )] stacks best ) ) { T x → { = c x } F → { = best + best 1 } }
            }
            ? < c 0 { break } {}
            ? ( __seen done c ) { continue } {}
            ~ T {
                ( vec_put [b] done / c 3 T )
                : b _m ( __meet o ( __get . s vert c ) c )
                : i right ( __get . s opp ( __next c ) )
                : i left ( __get . s opp ( __prev c ) )
                : b rs ( __seen done right )
                ? ! ( __seen done left ) {
                    : i p ( __priority o degree s left )
                    ? & rs <= p best { = c left continue } {}
                    ( vec_push [i] ( vec_at [( Vec i )] stacks p ) left )
                    ? < p best { = best p } {}
                } {}
                ? ! rs {
                    : i p ( __priority o degree s right )
                    ? <= p best { = c right continue } {}
                    ( vec_push [i] ( vec_at [( Vec i )] stacks p ) right )
                    ? < p best { = best p } {}
                } {}
                break
            }
        }
        = f0 + f0 1
    }
    ^ o
}

@ __priority DrOrder o ( Vec i32 ) degree DrSeen s i c → i {
    : i v ( __get . s vert c )
    ? >= ( __get . o entry v ) 0 { ^ 0 } {}
    : i d + 1 ( __get degree v )
    ( __set degree v d )
    ^ ? > d 1 1 2
}

// ── values ──

// How the values of one attribute are coded: 0 raw, 1 whole numbers, 2 steps of
// a range, 3 directions.
: DrAtt { i type i data i comps i id i coder i of }

@ __data_size i data → i {
    ^ ? | | == data 1 == data 2 == data 11 1 ? | == data 3 == data 4 2 ? | | == data 5 == data 6 == data 9 4 0
}

@ __clamp i x i lo i hi → i { ^ ? < x lo lo ? > x hi hi x }

// What a predicted number and its correction make, kept between lo and hi.
inline @ __wrap i pred i corr i lo i hi → i {
    : i v + ( __clamp pred lo hi ) corr
    ^ ? > v hi - v + 1 - hi lo ? < v lo + v + 1 - hi lo v
}

@ __root i n → i {
    ? <= n 0 { ^ 0 } {}
    // (as a coder has it: the largest whole number whose square is not more)
    : ~ i x # i ( float_sqrt # f n )
    ~ > x / n ? < x 1 1 x { = x - x 1 }
    ~ <= + x 1 / n + x 1 { = x + x 1 }
    ^ x
}

@ __abs i x → i { ^ ? < x 0 - 0 x x }

inline @ __div i a i b2 → i { ^ ? | == b2 0 == b2 -1 - 0 a / a b2 }

// Directions as two numbers: how many steps there are, and the middle one.
: DrOct { i top i mid }

@ __oct_turn i x i y i times → ( Vec i ) {
    // bounded: 2
    : ( Vec i ) o ( vec_with_cap [i] 2 )
    ? == times 1 { ( vec_push [i] o y ) ( vec_push [i] o - 0 x ) } ? == times 2 { ( vec_push [i] o - 0 x ) ( vec_push [i] o - 0 y ) } ? == times 3 { ( vec_push [i] o - 0 y ) ( vec_push [i] o x ) } { ( vec_push [i] o x ) ( vec_push [i] o y ) }
    ^ o
}

@ __oct_flip i s0 i t0 i mid → ( Vec i ) {
    : ~ i ss 0
    : ~ i st 0
    ? & >= s0 0 >= t0 0 { = ss 1 = st 1 } ? & <= s0 0 <= t0 0 { = ss -1 = st -1 } { = ss ? > s0 0 1 -1 = st ? > t0 0 1 -1 }
    : i cs * ss mid
    : i ct * st mid
    : i a - * 2 s0 cs
    : i c - * 2 t0 ct
    : i s1 ? >= * ss st 0 - 0 c c
    : i t1 ? >= * ss st 0 - 0 a a
    // bounded: 2
    : ( Vec i ) o ( vec_with_cap [i] 2 )
    ( vec_push [i] o / + s1 cs 2 ) ( vec_push [i] o / + t1 ct 2 )
    ^ o
}

@ __oct_wrap i x DrOct q → i { ^ ? > x . q mid - x . q top ? < x - 0 . q mid + x . q top x }

// The direction that a predicted one and a correction make.
@ __oct_fix i ps i pt i cs i ct DrOct q → ( Vec i ) {
    : ~ i x - ps . q mid
    : ~ i y - pt . q mid
    : b inside <= + ( __abs x ) ( __abs y ) . q mid
    ? inside {} { : ( Vec i ) f1 ( __oct_flip x y . q mid ) = x ( vec_at [i] f1 0 ) = y ( vec_at [i] f1 1 ) }
    : b settled | & == x 0 == y 0 & < x 0 <= y 0
    : i times ? == x 0 ? == y 0 0 ? > y 0 3 1 ? > x 0 ? >= y 0 2 1 ? <= y 0 0 3
    ? settled {} { : ( Vec i ) t1 ( __oct_turn x y times ) = x ( vec_at [i] t1 0 ) = y ( vec_at [i] t1 1 ) }
    : ~ i a ( __oct_wrap + x cs q )
    : ~ i c ( __oct_wrap + y ct q )
    ? settled {} { : ( Vec i ) t2 ( __oct_turn a c % - 4 times 4 ) = a ( vec_at [i] t2 0 ) = c ( vec_at [i] t2 1 ) }
    ? inside {} { : ( Vec i ) f2 ( __oct_flip a c . q mid ) = a ( vec_at [i] f2 0 ) = c ( vec_at [i] f2 1 ) }
    // bounded: 2
    : ( Vec i ) o ( vec_with_cap [i] 2 )
    ( vec_push [i] o ( __i32 + a . q mid ) ) ( vec_push [i] o ( __i32 + c . q mid ) )
    ^ o
}

// What the predictors of one attribute go by: its triangles, its order, and the
// positions (already whole) by their own.
: DrGuide { b has DrSeen s DrOrder o ( Vec i32 ) pvert ( Vec i32 ) pentry ( Vec i32 ) pos }

@ __pos_at DrGuide g i entry i c → i {
    : i corner ( __get . . g o corner entry )
    ^ ( __pos_of g corner c )
}

@ __pos_of DrGuide g i corner i c → i {
    : i e ( __get . g pentry ( __get . g pvert corner ) )
    ^ ? < e 0 0 # i ( vec_at [i32] . g pos + * 3 e c )
}

// The value beyond the edge that faces corner ci, laid over; F where one of its
// three is not known yet.
@ __beyond DrGuide g i ci i p ( Vec i32 ) v i comps ( Vec i ) out i at → b {
    : i oc ( __get . . g s opp ci )
    ? < oc 0 { ^ F } {}
    : i a ( __get . . g o entry ( __get . . g s vert oc ) )
    : i n ( __get . . g o entry ( __get . . g s vert ( __next oc ) ) )
    : i q ( __get . . g o entry ( __get . . g s vert ( __prev oc ) ) )
    ? | | | < a 0 < n 0 < q 0 | | >= a p >= n p >= q p { ^ F } {}
    : ~ i c 0
    ~ < c comps {
        ( vec_put [i] out + at c ( __i32 - + # i ( vec_at [i32] v + * n comps c ) # i ( vec_at [i32] v + * q comps c ) # i ( vec_at [i32] v + * a comps c ) ) )
        = c + c 1
    }
    ^ T
}

// The corrections in `v` made values, in place.
@ __predict ( Slice u ) b DrGuide g i method i transform i n i comps ( Vec i32 ) v inout DrIn r → v {
    : ( Vec DrFlags ) crease ( vec_new [DrFlags] )
    : ( Vec i ) crease_n ( vec_new [i] )
    : ~ ( Vec b ) turns ( vec_new [b] )
    ? & != method 0 ! . g has { ( __wrong r `a predictor that has no triangles to go by` ) ^ } {}
    ? & >= method 5 | == 0 ( vec_len [i32] . g pos ) != comps 2 { ( __wrong r `a predictor that has no positions to go by` ) ^ } {}
    ? == method 4 {
        : ~ i k 0
        ~ < k 4 {
            : i m ( __var b r )
            ( vec_push [i] crease_n m )
            ( vec_push [DrFlags] crease ? > m 0 ( __flags b r ) @ DrFlags { ( slice_window [u] b 0 0 ) 0 @ DrAns { 4096 0 } } )
            = k + k 1
        }
    } ? == method 5 {
        : i m ( __u32 b r )
        : DrFlags w ( __flags b r )
        ? | ( __bad r ) > m n { ( __wrong r `more turns than values` ) ^ } {}
        : ~ DrAns a . w a
        : ~ b last T
        : ~ i k 0
        ~ < k m {
            ? ( __flag . w b a . w zero ) {} { = last ! last }
            ( vec_push [b] turns last )
            = k + k 1
        }
    } ? == method 6 {} ? | == method 0 == method 1 {} { ( __wrong r `a predictor that is not known` ) ^ }
    ? ( __bad r ) { ^ } {}
    // what holds the numbers together
    : ~ i lo 0
    : ~ i hi 0
    : ~ DrOct q @ DrOct { 1 0 }
    ? == transform 1 {
        ? == method 6 { ( __wrong r `directions predicted as plain numbers` ) ^ } {}
        = lo ( __i32 ( __u32 b r ) )
        = hi ( __i32 ( __u32 b r ) )
        ? > lo hi { ( __wrong r `a range that is empty` ) ^ } {}
    } ? == transform 3 {
        : i m ( __u32 b r )
        : i _c ( __u32 b r )
        : i width - 64 # i ( nurl_clz # u64 m )
        ? | | < width 2 > width 30 | != comps 2 & != method 0 != method 6 { ( __wrong r `directions of a size that cannot be` ) ^ } {}
        = . q top - << 1 width 1
        = . q mid / - . q top 1 2
    } { ( __wrong r `a way of correcting that is not known` ) ^ }
    ? == method 6 {
        : DrFlags w ( __flags b r )
        : ~ DrAns a . w a
        : ~ i k 0
        ~ < k n { ( vec_push [b] turns ( __flag . w b a . w zero ) ) = k + k 1 }
    } {}
    ? ( __bad r ) { ^ } {}
    ? == n 0 { ^ } {}
    // bounded: five values of one point, 255 numbers each at most
    : ( Vec i ) pred ( vec_zeroed [i] * 5 comps )
    // bounded: 4
    : ( Vec i ) used ( vec_zeroed [i] 4 )
    : ( Vec DrAns ) ca ( vec_new [DrAns] )
    ~ w crease { ( vec_push [DrAns] ca . w a ) }
    : ~ i p 0
    ~ < p n {
        : i at * p comps
        : ~ b made F
        ? == method 1 { ? > p 0 { = made ( __beyond g ( __get . . g o corner p ) p v comps pred 0 ) } {} } {}
        ? & == method 4 > p 0 {
            // up to four of them, all around the vertex
            : i start ( __get . . g o corner p )
            : ~ i ci start
            : ~ i many 0
            : ~ b first T
            : ~ i steps 0
            ~ & >= ci 0 < steps ( vec_len [i32] . . g s opp ) {
                ? ( __beyond g ci p v comps pred * many comps ) { = many + many 1 ? == many 4 { break } {} } {}
                = ci ? first ( __swing_left . . g s opp ci ) ( __swing_right . . g s opp ci )
                ? == ci start { break } {}
                ? & < ci 0 first { = first F = ci ( __swing_right . . g s opp start ) } {}
                = steps + steps 1
            }
            ? > many 0 {
                : i ctx - many 1
                : ~ i kept 0
                : ~ i c 0
                ~ < c comps { ( vec_put [i] pred + * 4 comps c 0 ) = c + c 1 }
                : ~ i k 0
                ~ < k many {
                    : i no ( vec_at [i] used ctx )
                    ? >= no ( vec_at [i] crease_n ctx ) { ( __wrong r `fewer creases than it needs` ) ^ } {}
                    ( vec_put [i] used ctx + no 1 )
                    : DrFlags w ( vec_at [DrFlags] crease ctx )
                    : ~ DrAns a ( vec_at [DrAns] ca ctx )
                    : b cut ( __flag . w b a . w zero )
                    ( vec_put [DrAns] ca ctx a )
                    ? cut {} {
                        = kept + kept 1
                        = c 0
                        ~ < c comps { ( vec_put [i] pred + * 4 comps c + ( vec_at [i] pred + * 4 comps c ) ( vec_at [i] pred + * k comps c ) ) = c + c 1 }
                    }
                    = k + k 1
                }
                ? > kept 0 {
                    = made T
                    = c 0
                    ~ < c comps { ( vec_put [i] pred c / ( vec_at [i] pred + * 4 comps c ) kept ) = c + c 1 }
                } {}
            } {}
        } {}
        ? == method 5 { = made T ( __predict_uv g p v pred turns r ) ? ( __bad r ) { ^ } {} } {}
        ? == method 6 { = made T ( __predict_normal g p pred q ( vec_at [b] turns p ) ) } {}
        ? made {} {
            : ~ i c 0
            ~ < c comps { ( vec_put [i] pred c ? == p 0 0 # i ( vec_at [i32] v + - at comps c ) ) = c + c 1 }
        }
        ? == transform 1 {
            : ~ i c 0
            ~ < c comps {
                ( __set v + at c ( __i32 ( __wrap ( vec_at [i] pred c ) # i ( vec_at [i32] v + at c ) lo hi ) ) )
                = c + c 1
            }
        } {
            : ( Vec i ) o ( __oct_fix ( vec_at [i] pred 0 ) ( vec_at [i] pred 1 ) # i ( vec_at [i32] v at ) # i ( vec_at [i32] v + at 1 ) q )
            ( __set v at ( vec_at [i] o 0 ) )
            ( __set v + at 1 ( vec_at [i] o 1 ) )
        }
        = p + p 1
    }
}

// A texture coordinate from the shape of its triangle and its other two.
@ __predict_uv DrGuide g i p ( Vec i32 ) v ( Vec i ) out ( Vec b ) turns inout DrIn r → v {
    : i corner ( __get . . g o corner p )
    : i en ( __get . . g o entry ( __get . . g s vert ( __next corner ) ) )
    : i ep ( __get . . g o entry ( __get . . g s vert ( __prev corner ) ) )
    ? & & >= en 0 < en p & >= ep 0 < ep p {
        : i nu # i ( vec_at [i32] v * 2 en )
        : i nv # i ( vec_at [i32] v + * 2 en 1 )
        : i pu # i ( vec_at [i32] v * 2 ep )
        : i pv # i ( vec_at [i32] v + * 2 ep 1 )
        ? & == nu pu == nv pv { ( vec_put [i] out 0 pu ) ( vec_put [i] out 1 pv ) ^ } {}
        // bounded: 3
        : ( Vec i ) pn ( vec_with_cap [i] 3 )
        // bounded: 3
        : ( Vec i ) cn ( vec_with_cap [i] 3 )
        : ~ i len2 0
        : ~ i dot 0
        : ~ i c 0
        ~ < c 3 {
            : i a ( __pos_at g en c )
            ( vec_push [i] pn - ( __pos_at g ep c ) a )
            ( vec_push [i] cn - ( __pos_at g p c ) a )
            = len2 + len2 * ( vec_at [i] pn c ) ( vec_at [i] pn c )
            = dot + dot * ( vec_at [i] pn c ) ( vec_at [i] cn c )
            = c + c 1
        }
        ? != len2 0 {
            : i du - pu nu
            : i dv - pv nv
            : i xu + * nu len2 * du dot
            : i xv + * nv len2 * dv dot
            : ~ i off2 0
            = c 0
            ~ < c 3 {
                : i d - ( vec_at [i] cn c ) ( __div * ( vec_at [i] pn c ) dot len2 )
                = off2 + off2 * d d
                = c + c 1
            }
            : i root ( __root * off2 len2 )
            : i cu * dv root
            : i cv * - 0 du root
            ?? ( vec_pop [b] turns ) {
                T way → {
                    ( vec_put [i] out 0 ( __i32 ( __div ? way + xu cu - xu cu len2 ) ) )
                    ( vec_put [i] out 1 ( __i32 ( __div ? way + xv cv - xv cv len2 ) ) )
                }
                F → { ( __wrong r `fewer turns than it needs` ) }
            }
            ^
        } {}
    } {}
    : i from ? & >= en 0 < en p en - p 1
    ( vec_put [i] out 0 ? < from 0 0 # i ( vec_at [i32] v * 2 from ) )
    ( vec_put [i] out 1 ? < from 0 0 # i ( vec_at [i32] v + * 2 from 1 ) )
}

// A normal from the triangles around its vertex.
@ __predict_normal DrGuide g i p ( Vec i ) out DrOct q b flip → v {
    : i start ( __get . . g o corner p )
    : i x0 ( __pos_of g start 0 )
    : i y0 ( __pos_of g start 1 )
    : i z0 ( __pos_of g start 2 )
    : ~ i nx 0
    : ~ i ny 0
    : ~ i nz 0
    : ~ i c start
    : ~ b lefts T
    : ~ i steps 0
    ~ & >= c 0 <= steps ( vec_len [i32] . . g s opp ) {
        : i a ( __next c )
        : i d ( __prev c )
        : i ax - ( __pos_of g a 0 ) x0
        : i ay - ( __pos_of g a 1 ) y0
        : i az - ( __pos_of g a 2 ) z0
        : i dx - ( __pos_of g d 0 ) x0
        : i dy - ( __pos_of g d 1 ) y0
        : i dz - ( __pos_of g d 2 ) z0
        = nx + nx - * ay dz * az dy
        = ny + ny - * az dx * ax dz
        = nz + nz - * ax dy * ay dx
        ? lefts {
            = c ( __swing_left . . g s opp c )
            ? < c 0 { = lefts F = c ( __swing_right . . g s opp start ) } ? == c start { = c -1 } {}
        } { = c ( __swing_right . . g s opp c ) }
        = steps + steps 1
    }
    : i sum + + ( __abs nx ) ( __abs ny ) ( __abs nz )
    ? > sum 536870912 {
        : i k / sum 536870912
        = nx / nx k = ny / ny k = nz / nz k
    } {}
    : i all + + ( __abs nx ) ( __abs ny ) ( __abs nz )
    : i mid . q mid
    ? <= all 0 { = nx mid = ny 0 = nz 0 } {
        = nx / * nx mid all
        = ny / * ny mid all
        : i rest - - mid ( __abs nx ) ( __abs ny )
        = nz ? >= nz 0 rest - 0 rest
    }
    ? flip { = nx - 0 nx = ny - 0 ny = nz - 0 nz } {}
    // onto the square
    : i most - . q top 1
    : ~ i s0 0
    : ~ i t0 0
    ? >= nx 0 { = s0 + ny mid = t0 + nz mid } {
        = s0 ? < ny 0 ( __abs nz ) - most ( __abs nz )
        = t0 ? < nz 0 ( __abs ny ) - most ( __abs ny )
    }
    ? | | & == s0 0 == t0 0 & == s0 0 == t0 most & == s0 most == t0 0 { = s0 most = t0 most } ? & == s0 0 > t0 mid { = t0 - * 2 mid t0 } ? & == s0 most < t0 mid { = t0 - * 2 mid t0 } ? & == t0 most < s0 mid { = s0 - * 2 mid s0 } ? & == t0 0 > s0 mid { = s0 - * 2 mid s0 } {}
    ( vec_put [i] out 0 s0 )
    ( vec_put [i] out 1 t0 )
}

// The unit vector of a place on the square, s and t from 0 to 1.
@ __direction f s0 f t0 ( Vec f32 ) out → v {
    : ~ f s1 s0
    : ~ f t1 t0
    : f sum + s0 t0
    : f dif - s0 t0
    : ~ f side 1.0
    ? & & >= sum 0.5 <= sum 1.5 & >= dif -0.5 <= dif 0.5 {} {
        = side -1.0
        ? <= sum 0.5 { = s1 - 0.5 t0 = t1 - 0.5 s0 } ? >= sum 1.5 { = s1 - 1.5 t0 = t1 - 1.5 s0 } ? <= dif -0.5 { = s1 - t0 0.5 = t1 + s0 0.5 } { = s1 + t0 0.5 = t1 - s0 0.5 }
    }
    : f sum1 + s1 t1
    : f dif1 - s1 t1
    : f y - * 2.0 s1 1.0
    : f z - * 2.0 t1 1.0
    : f a - * 2.0 sum1 1.0
    : f b2 - 3.0 * 2.0 sum1
    : f c + * 2.0 dif1 1.0
    : f d - 1.0 * 2.0 dif1
    : f ab ? < a b2 a b2
    : f cd ? < c d c d
    : f x * side ? < ab cd ab cd
    : f l ( float_sqrt + + * x x * y y * z z )
    ? < l 1.0e-3 { ( vec_push [f32] out # f32 0.0 ) ( vec_push [f32] out # f32 0.0 ) ( vec_push [f32] out # f32 0.0 ) } {
        ( vec_push [f32] out # f32 / x l ) ( vec_push [f32] out # f32 / y l ) ( vec_push [f32] out # f32 / z l )
    }
}

// ── the whole ──

// Passes over descriptions of the data, which say nothing about it.
@ __metadata ( Slice u ) b inout DrIn r → v {
    : ~ i many ( __var b r )
    // the attributes' ones have a number before them, the file's has none
    ~ & > many 0 ! ( __bad r ) {
        : i _id ( __var b r )
        ( __element b r )
        = many - many 1
    }
    ( __element b r )
}

@ __element ( Slice u ) b inout DrIn r → v {
    // how many are open at each depth
    : ( Vec i ) open ( vec_new [i] )
    ( vec_push [i] open 1 )
    ~ & > ( vec_len [i] open ) 0 ! ( __bad r ) {
        : i d - ( vec_len [i] open ) 1
        : i left ( vec_at [i] open d )
        ? == left 0 { : ?i _p ( vec_pop [i] open ) continue } {}
        ( vec_put [i] open d - left 1 )
        ? > d 0 { : ( Slice u ) _k ( __take b ( __u8 b r ) r ) } {}
        : ~ i entries ( __var b r )
        ~ & > entries 0 ! ( __bad r ) {
            : ( Slice u ) _k ( __take b ( __u8 b r ) r )
            : ( Slice u ) _v ( __take b ( __var b r ) r )
            = entries - entries 1
        }
        : i inner ( __var b r )
        ? > d 64 { ( __wrong r `descriptions inside each other without end` ) } { ( vec_push [i] open inner ) }
    }
}

: DrShape { DrMesh m i points ( Vec u32 ) idx ( Vec ( Vec b ) ) seams i count }

@ __no_mesh → DrMesh { ^ @ DrMesh { 0 ( vec_new [i32] ) ( vec_new [i32] ) ( vec_new [i32] ) ( vec_new [b] ) } }

// `most`: how many bytes it may unfold to.
@ __sequential ( Slice u ) b i room i most inout DrIn r → DrShape {
    : i faces ( __var b r )
    : i points ( __var b r )
    : i how ( __u8 b r )
    : ~ ( Vec u32 ) idx ( vec_new [u32] )
    ? | > faces room > points * 3 room { ( __wrong r `more triangles than it can hold` ) } {}
    ? > * 24 faces most { ( __wrong r `it unfolds to far more than the file holds` ) } {}
    ? & ! ( __bad r ) == how 0 {
        : ( Vec i32 ) sy ( __symbols b * 3 faces 1 r )
        : ~ i last 0
        ~ v sy {
            : i d # i v
            = last ( __i32 ? == & d 1 0 + last >> d 1 - last >> d 1 )
            ( vec_push [u32] idx # u32 & last 4294967295 )
        }
    } {}
    ? & ! ( __bad r ) != how 0 {
        : i size ? < points 256 1 ? < points 65536 2 ? < points 2097152 0 4
        : ~ i k 0
        ~ & < k * 3 faces ! ( __bad r ) {
            : ~ i v 0
            ? == size 0 { = v ( __var b r ) } {
                : ~ i j 0
                ~ < j size { = v | v << ( __u8 b r ) * 8 j = j + j 1 }
            }
            ( vec_push [u32] idx # u32 & v 4294967295 )
            = k + k 1
        }
    } {}
    ? ! ( __bad r ) { ~ v idx { ? >= # i v points { ( __wrong r `a triangle names a point that is not there` ) break } {} } } {}
    ^ @ DrShape { ( __no_mesh ) points idx ( vec_new [( Vec b )] ) 0 }
}

@ __edgebreaker ( Slice u ) b i room i most inout DrIn r → DrShape {
    : DrShape none @ DrShape { ( __no_mesh ) 0 ( vec_new [u32] ) ( vec_new [( Vec b )] ) 0 }
    : i how ( __u8 b r )
    : i verts ( __var b r )
    : i faces ( __var b r )
    : i data ( __u8 b r )
    : i symbols ( __var b r )
    : i split_symbols ( __var b r )
    ? & != how 0 != how 2 { ( __wrong r `a way of coding triangles that is not known` ) ^ none } {}
    ? | > faces room | | > verts * 3 faces < faces symbols | > faces + symbols / symbols 3 > split_symbols symbols {
        ( __wrong r `more triangles than it can hold` )
        ^ none
    } {}
    // the tables of its triangles, corners and vertices, before any is made
    : i tables + + * 24 faces * 5 + verts split_symbols + * 4 symbols ? == how 2 * 4 + verts split_symbols 0
    ? > tables most { ( __wrong r `it unfolds to far more than the file holds` ) ^ none } {}
    // where one symbol's edge is kept for another
    : i ns ( __var b r )
    ? > ns faces { ( __wrong r `more splits than triangles` ) ^ none } {}
    : ( Vec DrSplit ) splits ( vec_new [DrSplit] )
    : ~ i last 0
    : ~ i k 0
    ~ & < k ns ! ( __bad r ) {
        : i source + last ( __var b r )
        : i back ( __var b r )
        ? | > back source > source symbols { ( __wrong r `a split of nothing` ) } {}
        ( vec_push [DrSplit] splits @ DrSplit { source - source back F } )
        = last source
        = k + k 1
    }
    : ( Slice u ) sides ( __take b / + ns 7 8 r )
    ? ( __bad r ) { ^ none } {}
    = k 0
    ~ < k ns {
        : DrSplit s0 ( vec_at [DrSplit] splits k )
        ( vec_put [DrSplit] splits k @ DrSplit { . s0 source . s0 split == ( __bits sides k 1 ) 1 } )
        = k + k 1
    }
    : i ends + verts split_symbols
    : DrSymbols sy @ DrSymbols {
        == how 2
        ? == how 0 ( __take b ( __var b r ) r ) ( slice_window [u] b 0 0 )
        ( vec_new [( Vec i32 )] ) ( vec_new [i] ) ( __filled ? == how 2 ends 0 0 )
    }
    : DrFlags start ( __flags b r )
    : ( Vec DrFlags ) seam_bits ( vec_new [DrFlags] )
    = k 0
    ~ & < k data ! ( __bad r ) { ( vec_push [DrFlags] seam_bits ( __flags b r ) ) = k + k 1 }
    ? == how 2 {
        = k 0
        : ~ i all 0
        ~ & < k 6 ! ( __bad r ) {
            : i n ( __var b r )
            = all + all n
            ? | > n faces > all faces { ( __wrong r `more symbols than triangles` ) ^ none } {}
            ( vec_push [i] . sy left n )
            ( vec_push [( Vec i32 )] . sy contexts ( __symbols b n 1 r ) )
            = k + k 1
        }
    } {}
    ? ( __bad r ) { ^ none } {}
    : DrMesh m @ DrMesh { faces ( __filled * 3 faces -1 ) ( __filled * 3 faces -1 ) ( vec_new [i32] ) ( __all_true + ends 1 ) }
    = . r solo == data 0
    : i nv ( __connect m sy symbols splits ends start r )
    ? ( __bad r ) { ^ none } {}
    ~ v . m vert { ? < # i v 0 { ( __wrong r `its triangles are damaged` ) ^ none } {} }
    // where values jump: of each corner whether they do, and three numbers of
    // the mesh that is cut open there
    ? > + tables * * 39 faces data most { ( __wrong r `it unfolds to far more than the file holds` ) ^ none } {}
    : ( Vec ( Vec b ) ) seams ( vec_new [( Vec b )] )
    : ( Vec DrAns ) coders ( vec_new [DrAns] )
    // bounded: counted by the check above: it unfolds to far more than the file holds
    ~ w seam_bits { ( vec_push [( Vec b )] seams ( vec_zeroed [b] * 3 faces ) ) ( vec_push [DrAns] coders . w a ) }
    : ~ i c 0
    ~ < c * 3 faces {
        : i o ( __get . m opp c )
        ? | < o 0 >= / o 3 / c 3 {
            = k 0
            ~ < k data {
                : ~ b cut T
                ? >= o 0 {
                    : DrFlags w ( vec_at [DrFlags] seam_bits k )
                    : ~ DrAns a ( vec_at [DrAns] coders k )
                    = cut ( __flag . w b a . w zero )
                    ( vec_put [DrAns] coders k a )
                } {}
                ? cut {
                    ( vec_put [b] ( vec_at [( Vec b )] seams k ) c T )
                    ? >= o 0 { ( vec_put [b] ( vec_at [( Vec b )] seams k ) o T ) } {}
                } {}
                = k + k 1
            }
        } {}
        = c + c 1
    }
    ^ @ DrShape { m nv ( vec_new [u32] ) seams data }
}

// The points: the corners around each vertex, a new one wherever an attribute
// jumps.
@ __points DrShape sh ( Vec DrSeen ) seen ( Vec i32 ) to inout DrIn r → i {
    : DrMesh m . sh m
    : ~ i points 0
    : ~ i steps 0
    : i limit * * 8 + 1 ( vec_len [DrSeen] seen ) + 16 ( vec_len [i32] . m opp )
    : ~ i v 0
    ~ < v ( vec_len [i32] . m left ) {
        : i c0 ( __get . m left v )
        ? >= c0 0 {
            : ~ i first c0
            ? ( vec_at [b] . m hole v ) {} {
                : ~ b found F
                ~ s0 seen {
                    ? found {} {
                        : i mine ( __get . s0 vert c0 )
                        : ~ i c ( __swing_right . m opp c0 )
                        ~ & & >= c 0 != c c0 ! found {
                            ? != ( __get . s0 vert c ) mine { = first c = found T } { = c ( __swing_right . m opp c ) }
                            = steps + steps 1
                            ? > steps limit { ( __wrong r `its triangles are damaged` ) ^ 0 } {}
                        }
                    }
                }
            }
            ( __set to first points )
            = points + points 1
            : ~ i before first
            : ~ i c ( __swing_right . m opp first )
            ~ & >= c 0 != c first {
                : ~ b jumps F
                ~ s0 seen { ? != ( __get . s0 vert c ) ( __get . s0 vert before ) { = jumps T } {} }
                ? jumps { ( __set to c points ) = points + points 1 } { ( __set to c ( __get to before ) ) }
                = before c
                = c ( __swing_right . m opp c )
                = steps + steps 1
                ? > steps limit { ( __wrong r `its triangles are damaged` ) ^ 0 } {}
            }
        } {}
        = v + v 1
    }
    ^ points
}

// The raw or coded numbers of one attribute, `n` values: whole numbers, before
// they are turned to what they stand for.
@ __coded ( Slice u ) b DrGuide g DrAtt a i n inout DrIn r → ( Vec i32 ) {
    : i comps ? == . a coder 3 2 . a comps
    : i method0 ( __u8 b r )
    : i method - method0 * 2 & method0 128
    : i transform ? == method -2 0 ( __u8 b r )
    : i packed ( __u8 b r )
    : ~ ( Vec i32 ) v ( vec_new [i32] )
    ? ( __bad r ) { ^ v } {}
    ? > packed 0 { = v ( __symbols b * n comps comps r ) } {
        : i size ( __u8 b r )
        ? | | < size 1 > size 4 > * n comps / - ( slice_len [u] b ) . r at ? < size 1 1 size { ( __wrong r `it ends too early` ) ^ v } {}
        : ~ i k 0
        ~ < k * n comps {
            : ~ i x 0
            : ~ i j 0
            ~ < j size { = x | x << ( __u8 b r ) * 8 j = j + j 1 }
            ( vec_push [i32] v # i32 ( __i32 x ) )
            = k + k 1
        }
    }
    ? | ( __bad r ) != ( vec_len [i32] v ) * n comps { ( __wrong r `it ends too early` ) ^ v } {}
    ? != transform 3 {
        : ~ i k 0
        ~ < k ( vec_len [i32] v ) { ( __set v k ( __signed & # i ( vec_at [i32] v k ) 4294967295 ) ) = k + k 1 }
    } {}
    ? != method -2 { ( __predict b g method transform n comps v r ) } {}
    ^ v
}

@ _draco_unpack ( Slice u ) b JsonDoc json JsonAt attributes i most → Draco {
    : ~ DrIn r @ DrIn { 11 `` F }
    ? < ( slice_len [u] b ) 11 { ^ ( __no `Draco: it is too short` ) } {}
    ? & & == ( slice_byte b 0 ) 68 == ( slice_byte b 1 ) 82 == ( slice_byte b 2 ) 65 {} { ^ ( __no `Draco: it does not begin with DRACO` ) }
    ? & == ( slice_byte b 5 ) 2 == ( slice_byte b 6 ) 2 {} { ^ ( __no `Draco: a version other than 2.2` ) }
    ? == ( slice_byte b 7 ) 1 {} { ^ ( __no `Draco: no mesh` ) }
    : i how ( slice_byte b 8 )
    ? > how 1 { ^ ( __no `Draco: a way of coding that is not known` ) } {}
    ? >= ( slice_byte b 10 ) 128 { ( __metadata b r ) } {}
    // (a stream says nothing about a million flat triangles in a few bytes: so
    // many more than its bytes are believed)
    : i room + 65536 * 256 ( slice_len [u] b )
    : DrShape sh ? == how 0 ( __sequential b room most r ) ( __edgebreaker b room most r )
    ? ( __bad r ) { ^ ( __no . r why ) } {}

    // the coders of attributes, and what each has
    : i nd ( __u8 b r )
    : ( Vec i ) data ( vec_new [i] )
    : ( Vec i ) per_corner ( vec_new [i] )
    : ( Vec i ) walk ( vec_new [i] )
    : ~ i k 0
    ~ < k nd {
        : i id ? == how 1 ( __u8 b r ) 255
        ( vec_push [i] data ? > id 127 -1 id )
        ( vec_push [i] per_corner ? == how 1 ( __u8 b r ) 0 )
        ( vec_push [i] walk ? == how 1 ( __u8 b r ) 0 )
        = k + k 1
    }
    : ( Vec DrAtt ) atts ( vec_new [DrAtt] )
    = k 0
    ~ & < k nd ! ( __bad r ) {
        : i n ( __var b r )
        ? > n 64 { ^ ( __no `Draco: too many attributes` ) } {}
        : i first ( vec_len [DrAtt] atts )
        : ~ i j 0
        ~ < j n {
            : i type ( __u8 b r )
            : i kind ( __u8 b r )
            : i comps ( __u8 b r )
            : i _n ( __u8 b r )
            : i id ( __var b r )
            ( vec_push [DrAtt] atts @ DrAtt { type kind comps id 0 k } )
            ? | == comps 0 > comps 16 { ^ ( __no `Draco: an attribute of no numbers, or of too many` ) } {}
            = j + j 1
        }
        = j 0
        ~ < j n {
            : DrAtt a ( vec_at [DrAtt] atts + first j )
            ( vec_put [DrAtt] atts + first j @ DrAtt { . a type . a data . a comps . a id ( __u8 b r ) k } )
            = j + j 1
        }
        = k + k 1
    }
    ? ( __bad r ) { ^ ( __no . r why ) } {}

    // points, and the order of each coder's values
    : i corners * 3 . . sh m faces
    : ( Vec i32 ) to ? == how 1 ( __filled corners -1 ) ( vec_new [i32] )
    : ( Vec DrSeen ) seen ( vec_new [DrSeen] )
    : ~ i points . sh points
    // bounded: the mesh once more
    : ~ ( Vec u32 ) idx ( vec_clone [u32] . sh idx )
    ? == how 1 {
        ~ w . sh seams { ( vec_push [DrSeen] seen ( __cut_open . sh m w r ) ) ? ( __bad r ) { ^ ( __no . r why ) } {} }
        ? == . sh count 0 { ~ v . . sh m vert { ( vec_push [u32] idx # u32 # i v ) } } {
            = points ( __points sh seen to r )
            ? ( __bad r ) { ^ ( __no . r why ) } {}
            ~ v to { ? < # i v 0 { ^ ( __no `Draco: its triangles are damaged` ) } {} ( vec_push [u32] idx # u32 # i v ) }
        }
    } {}
    ? == . sh count 0 { ? == how 1 { ~ v idx { ? >= # i v points { ^ ( __no `Draco: its triangles are damaged` ) } {} } } {} } {}

    // all that comes out of it, before any of it is made
    : ~ i left - most * 4 ( vec_len [u32] idx )
    ~ a atts { = left - left * * 4 . a comps points }
    ? < left 0 { ^ ( __no `Draco: it unfolds to far more than the file holds` ) } {}
    : ( Vec DracoAttr ) made ( vec_new [DracoAttr] )
    // bounded: the mesh once more
    : DrSeen whole @ DrSeen { ( vec_clone [i32] . . sh m opp ) ( vec_clone [i32] . . sh m vert ) ( vec_clone [i32] . . sh m left ) }
    : ~ ( Vec i32 ) pentry ( vec_new [i32] )
    : ~ ( Vec i32 ) pos ( vec_new [i32] )
    = k 0
    ~ < k nd {
        : i d ( vec_at [i] data k )
        : b own & == ( vec_at [i] per_corner k ) 1 >= d 0
        ? & >= d 0 >= d ( vec_len [DrSeen] seen ) { ^ ( __no `Draco: an attribute of no seams` ) } {}
        ? & own != 0 ( vec_at [i] walk k ) { ^ ( __no `Draco: an order that is not known` ) } {}
        // bounded: the mesh once more, for one coder at a time
        : ~ DrGuide g @ DrGuide { == how 1 ( mem_dup ? own ( vec_at [DrSeen] seen d ) whole ) @ DrOrder { ( vec_new [i32] ) ( vec_new [i32] ) } ( vec_clone [i32] . . sh m vert ) ( vec_clone [i32] pentry ) ( vec_clone [i32] pos ) }
        ? == how 1 { = . g o ? == 1 ( vec_at [i] walk k ) ( __by_degree . g s . . sh m faces ) ( __by_depth . g s . . sh m faces ) } {}
        : i n ? == how 1 ( vec_len [i32] . . g o corner ) points
        // the value of each point
        : ~ ( Vec i32 ) of ( vec_new [i32] )
        ? == how 1 {
            = of ( __filled points 0 )
            : ~ i c 0
            ~ < c corners { ( __set of # i ( vec_at [u32] idx c ) ( __get . . g o entry ( __get . . g s vert c ) ) ) = c + c 1 }
            ~ v of { ? < # i v 0 { ^ ( __no `Draco: a point without a value` ) } {} }
        } {}
        : ( Vec ( Vec i32 ) ) coded ( vec_new [( Vec i32 )] )
        : ( Vec ( Slice u ) ) raw ( vec_new [( Slice u )] )
        ~ a atts {
            ? == . a of k {
                ? > * n . a comps * 16 room { ^ ( __no `Draco: more values than it can hold` ) } {}
                ? == . a coder 0 {
                    : i size ( __data_size . a data )
                    ? == size 0 { ^ ( __no `Draco: a type of number that is not read` ) } {}
                    ( vec_push [( Slice u )] raw ( __take b * * n . a comps size r ) )
                    ( vec_push [( Vec i32 )] coded ( vec_new [i32] ) )
                } {
                    ? > . a coder 3 { ^ ( __no `Draco: a way of coding an attribute that is not known` ) } {}
                    ? & == . a coder 3 != . a comps 3 { ^ ( __no `Draco: a direction is three numbers` ) } {}
                    : ( Vec i32 ) v ( __coded b g a n r )
                    // (the first positions, three whole numbers each and one
                    // for every vertex, are what others are predicted from)
                    // bounded: the positions once more
                    ? & & & == . a type 0 == . a comps 3 & != . a coder 3 ! own & == 0 ( vec_len [i32] pos ) ! ( __bad r ) { = pos ( vec_clone [i32] v ) = pentry ( vec_clone [i32] . . g o entry ) = . g pos ( vec_clone [i32] v ) = . g pentry ( vec_clone [i32] . . g o entry ) } {}
                    ( vec_push [( Vec i32 )] coded v )
                    ( vec_push [( Slice u )] raw ( slice_window [u] b 0 0 ) )
                }
                ? ( __bad r ) { ^ ( __no . r why ) } {}
            } {}
        }
        : ~ i j 0
        ~ a atts {
            ? == . a of k {
                : ( Vec i32 ) v ( vec_at [( Vec i32 )] coded j )
                : ( Slice u ) w ( vec_at [( Slice u )] raw j )
                : DracoAttr out @ DracoAttr { . a id . a comps | == . a coder 2 | == . a coder 3 == . a data 9 ( vec_new [f32] ) ( vec_new [i32] ) }
                : ( Vec f32 ) fl ( vec_new [f32] )
                : ( Vec i32 ) wh ( vec_new [i32] )
                ? == . a coder 0 { ( __raw w . a data * n . a comps fl wh ) } ? == . a coder 1 {
                    : i size ( __data_size . a data )
                    ~ x v { ( vec_push [i32] wh # i32 ( __as . a data # i x ) ) }
                    ? | == size 0 == . a data 9 { ^ ( __no `Draco: a type of number that is not read` ) } {}
                } ? == . a coder 2 {
                    : ( Vec f ) lo ( vec_new [f] )
                    : ~ i c 0
                    ~ < c . a comps { ( vec_push [f] lo # f ( bits_to_f32 ( __u32 b r ) ) ) = c + c 1 }
                    : f range # f ( bits_to_f32 ( __u32 b r ) )
                    : i bits ( __u8 b r )
                    ? | ( __bad r ) | < bits 1 > bits 30 { ^ ( __no `Draco: steps of a size that cannot be` ) } {}
                    : f32 step # f32 / range # f - << 1 bits 1
                    : ~ i q 0
                    // (in 32 bits, as every decoder does it)
                    ~ x v { ( vec_push [f32] fl + * # f32 # i x step # f32 ( vec_at [f] lo % q . a comps ) ) = q + q 1 }
                } {
                    : i bits ( __u8 b r )
                    ? | ( __bad r ) | < bits 2 > bits 30 { ^ ( __no `Draco: directions of a size that cannot be` ) } {}
                    : f most # f - << 1 bits 2
                    : ~ i q 0
                    ~ < q n { ( __direction / # f # i ( vec_at [i32] v * 2 q ) most / # f # i ( vec_at [i32] v + * 2 q 1 ) most fl ) = q + q 1 }
                }
                // from values to points
                : i cs . a comps
                : ~ i p 0
                ~ < p points {
                    : i e ? == how 1 # i ( vec_at [i32] of p ) p
                    : ~ i c 0
                    ~ < c cs {
                        ? . out real { ( vec_push [f32] . out floats ( vec_at [f32] fl + * e cs c ) ) } { ( vec_push [i32] . out ints ( vec_at [i32] wh + * e cs c ) ) }
                        = c + c 1
                    }
                    = p + p 1
                }
                ( vec_push [DracoAttr] made out )
                = j + j 1
            } {}
        }
        = k + k 1
    }
    : ( Vec String ) names ( vec_new [String] )
    : ( Vec i ) ids ( vec_new [i] )
    : ~ JsonAt m ( json_doc_first json attributes )
    = k 0
    ~ < k ( json_at_len attributes ) {
        : ( Slice u ) key ( json_doc_key json m )
        ( vec_push [String] names ( string_from_slice key 0 ( slice_len [u] key ) ) )
        ( vec_push [i] ids ?? ( json_doc_int json m ) { T v → v F _ → -1 } )
        = m ( json_doc_next json m )
        = k + k 1
    }
    ^ @ Draco { `` points idx made names ids T }
}

// A whole number as its type holds it.
@ __as i data i x → i {
    ? == data 1 { : i v & x 255 ^ - v * 2 & v 128 } {}
    ? | == data 2 == data 11 { ^ & x 255 } {}
    ? == data 3 { : i v & x 65535 ^ - v * 2 & v 32768 } {}
    ? == data 4 { ^ & x 65535 } {}
    ^ x
}

@ __raw ( Slice u ) w i data i n ( Vec f32 ) fl ( Vec i32 ) wh → v {
    : i size ( __data_size data )
    : ~ i k 0
    ~ < k n {
        : i x ? == size 1 ( slice_byte w k ) ? == size 2 ( slice_u16_le w * 2 k ) ( slice_u32_le w * 4 k )
        ? == data 9 { ( vec_push [f32] fl ( bits_to_f32 x ) ) } { ( vec_push [i32] wh # i32 ( __i32 ( __as data x ) ) ) }
        = k + k 1
    }
}
