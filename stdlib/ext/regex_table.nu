// stdlib/ext/regex_table.nu — the quick way through a long text for
// ext/regex.nu, which has its public calls.
//
// Two parts. The finder goes over the text 64 bytes at a time and marks where
// a match could begin, from what its first bytes have to be. The table is the
// pattern as an automaton that reads one byte a step: from a marked place on it
// tells how long the longest match is that begins right there, or that none
// does. The first place where one does is the leftmost match.
//
// What the table reads past the end of a match, or for none, is read again: a
// pattern and a text can be such that this is nearly all of it from every place
// (`a+b` in a row of a's behind one letter). So those bytes are counted, and
// when they come to more than what was gone through, the search is given back
// to the simulation in ext/regex.nu, whose cost is bounded by itself.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// How the finder knows a place.
: i RXT_EVERY 0  // it does not: the pattern matches nothing at all, too
: i RXT_RUNS 1  // the pattern is one class, once or more: its runs are the matches
: i RXT_UPTO 2  // it begins with such a run, and another class ends that
: i RXT_FROM 3  // it begins with such a run, whatever comes then
: i RXT_SETS 4  // by the sets of three of its first bytes, for eight ways to begin
: i RXT_BYTES 5  // by three bytes of a literal that it begins with

: i RXT_SIZE 4096  // numbers in the table
: i RXT_HIT 4096  // in an entry: here a match may end
: i RXT_SPARE 256  // so many bytes more than were gone through may be read for nothing
: i RXT_MORE 80  // room that is asked for behind the matches asked for
: i RXT_STATES 256  // more states of a pattern are not looked at
: i RXT_AHEAD 194  // a block and what is looked at behind it lie in so many bytes
: i RXT_TAIL 512

: RxTable {
    // An entry is the row of the next state, plus RXT_HIT; 0 is the row where
    // nothing can match any more.
    ( Vec u ) class  // of each byte
    ( Vec u32 ) next
    i start
    i kind
    // The finder's sets, 32 bytes each: what the low four bits of a byte say
    // and what the high four, a bit for each way to begin; the byte is in the
    // set for the ways that both have. (A class is told exactly.)
    ( Vec u ) sets
    // The end of the text, from `tail_from` on (-1: not taken yet), with zeros
    // behind it: what lies there is looked at as all before it is.
    ( Vec u ) tail
    i tail_from
    // The literal's three bytes, and how far into a match each is, or each of
    // the three sets.
    i b0
    i b1
    i b2
    i d0
    i d1
    i d2
    // Where the search is.
    i at  // what is before it is done with
    i origin  // where it began
    i spent  // bytes read for nothing since
    i read  // bytes read by the table, ever
    b slow  // too many: it is given up
    b over  // the text is
    i base  // the block of 64 bytes that is marked, or -1
    u64 marks  // the places in it that are left
    u64 run  // the bytes in it that are of the class of a run
    i open  // where the run began that goes on into the block, or its start
}

inline @ _rxt_has ( Slice i ) sets i at i c → b {
    ^ != 0 & 1 >> ( slice_at [i] sets + at >> c 6 ) & c 63
}

// The bytes no set of the pattern tells apart are one class. How many there
// are comes back; `class` gets each byte's. Bytes in a row that no set begins
// or ends between stand or fall together, so one of each such run is asked for.
@ _rxt_classes ( Slice i ) sets ( Vec u ) class → i {
    // Bit c: some set has just one of the bytes c - 1 and c.
    : ( Vec i ) edges ( vec_zeroed [i] 4 )
    // (The first two sets are unions of the others.)
    : ~ i at 8
    ~ < at . sets len {
        : ~ i carry 0
        : ~ i w 0
        ~ < w 4 {
            : i x ( slice_at [i] sets + at w )
            ( vec_put [i] edges w | ( vec_at [i] edges w ) ^^ x | << x 1 carry )
            = carry ? < x 0 1 0
            = w + w 1
        }
        = at + at 4
    }
    : ( Vec i ) runs ( vec_with_cap [i] 32 )  // where each begins
    : ~ i c 0
    ~ < c 256 {
        ? | == c 0 != 0 & 1 >> ( vec_at [i] edges >> c 6 ) & c 63 { ( vec_push [i] runs c ) } {}
        = c + c 1
    }
    : i nruns ( vec_len [i] runs )
    : ( Vec i ) ofs ( vec_zeroed [i] nruns )
    : ( Slice i ) of ( slice_from_vec [i] ofs )
    : ( Vec i ) name ( vec_new [i] )
    : ~ i n 1
    = at 8
    ~ < at . sets len {
        ( vec_clear [i] name )
        : b _r ( vec_resize_zeroed [i] name * 2 n )
        = n 0
        : ~ i k 0
        ~ < k nruns {
            : i part + * 2 ( slice_at [i] of k ) ? ( _rxt_has sets at ( vec_at [i] runs k ) ) 1 0
            ? == 0 ( vec_at [i] name part ) {
                = n + n 1
                ( vec_put [i] name part n )
            } {}
            ( slice_put [i] of k - ( vec_at [i] name part ) 1 )
            = k + k 1
        }
        = at + at 4
    }
    : ~ i k 0
    ~ < k nruns {
        : i end ? < + k 1 nruns ( vec_at [i] runs + k 1 ) 256
        : u byte # u ( slice_at [i] of k )
        ~ < ( vec_len [u] class ) end { ( vec_push [u] class byte ) }
        = k + k 1
    }
    ^ n
}

// ── What a pattern does next ─────────────────────────────────────────

// The states that read a byte, 128 at the most, as bits, and whether the end is
// among them.
: RxtKey { i a i b i hit }

inline @ __rxt_in RxtKey k i n → b { ^ != 0 & 1 >> ? < n 64 . k a . k b & n 63 }

// All that state `q` reaches without reading a byte: `name` has the number of
// each state that reads one. F at an anchor.
@ __rxt_reach ( Slice i ) states ( Slice i ) name i q0 inout RxtKey k → b {
    : ( Vec i ) seen ( vec_zeroed [i] ( slice_len [i] name ) )
    : ( Vec i ) todo ( vec_with_cap [i] 16 )
    ( vec_push [i] todo q0 )
    ~ > ( vec_len [i] todo ) 0 {
        : i q ?? ( vec_pop [i] todo ) { T x → x F → 0 }
        ? != 0 ( vec_at [i] seen q ) { continue } {}
        ( vec_put [i] seen q 1 )
        : i kind ( slice_at [i] states * q 4 )
        ? == kind 4 { ^ F } {}
        ? == kind 0 { = . k hit 1 continue } {}
        ? == kind 1 {
            : i n ( slice_at [i] name q )
            ? < n 64 { = . k a | . k a << 1 n } { = . k b | . k b << 1 & n 63 }
            continue
        } {}
        ? == kind 5 { ( vec_push [i] todo ( slice_at [i] states + * q 4 3 ) ) } {}
        ( vec_push [i] todo ( slice_at [i] states + * q 4 2 ) )
    }
    ^ T
}

// The pattern's states that read bytes: which, each one's set, and what comes
// after it.
: RxtPlan {
    ( Vec i ) set
    ( Vec i ) after  // 3 numbers each, as RxtKey
}

inline @ __rxt_after RxtPlan p i n → RxtKey {
    ^ @ RxtKey { ( vec_at [i] . p after * 3 n ) ( vec_at [i] . p after + 1 * 3 n ) ( vec_at [i] . p after + 2 * 3 n ) }
}

// The set of all bytes that a state of `k` reads, added to the one at `to`.
@ __rxt_union RxtPlan p RxtKey k ( Slice i ) sets ( Slice i ) to → v {
    : ~ i n 0
    ~ < n ( vec_len [i] . p set ) {
        ? ( __rxt_in k n ) {
            : ~ i w 0
            ~ < w 4 {
                ( slice_put [i] to w | ( slice_at [i] to w ) ( slice_at [i] sets + ( vec_at [i] . p set n ) w ) )
                = w + w 1
            }
        } {}
        = n + n 1
    }
}

// ── Making a table ───────────────────────────────────────────────────

// The table for a pattern, unless it has an anchor or is too large. (To be asked
// for where the CPU has a shuffle of bytes, by which the finders look up what is
// in a set: `nurl_cpu_x86_v3`. Without, the simulation is as fast.)
@ _rxt_new ( Slice i ) states ( Slice i ) sets i start ( Slice u ) literal → ?RxTable {
    : i nstates / ( slice_len [i] states ) 4
    ? > nstates RXT_STATES { ^ @ ?RxTable { F } } {}
    : ( Vec i ) names ( vec_zeroed [i] nstates )
    : ( Slice i ) name ( slice_from_vec [i] names )
    : RxtPlan p @ RxtPlan { ( vec_new [i] ) ( vec_new [i] ) }
    : ~ i q 0
    ~ < q nstates {
        ? == ( slice_at [i] states * q 4 ) 1 {
            ( slice_put [i] name q ( vec_len [i] . p set ) )
            ( vec_push [i] . p set ( slice_at [i] states + * q 4 1 ) )
        } {}
        = q + q 1
    }
    ? > ( vec_len [i] . p set ) 128 { ^ @ ?RxTable { F } } {}
    = q 0
    ~ < q nstates {
        ? == ( slice_at [i] states * q 4 ) 1 {
            : ~ RxtKey k @ RxtKey { 0 0 0 }
            ? ! ( __rxt_reach states name ( slice_at [i] states + * q 4 2 ) k ) { ^ @ ?RxTable { F } } {}
            ( vec_push [i] . p after . k a )
            ( vec_push [i] . p after . k b )
            ( vec_push [i] . p after . k hit )
        } {}
        = q + q 1
    }
    : ~ RxtKey first @ RxtKey { 0 0 0 }
    ? ! ( __rxt_reach states name start first ) { ^ @ ?RxTable { F } } {}
    : ( Vec u ) class ( vec_with_cap [u] 256 )
    : i kinds ( _rxt_classes sets class )
    : ~ i width 1
    ~ < width kinds { = width << width 1 }
    : ( Vec u32 ) next ( vec_zeroed [u32] RXT_SIZE )
    ? ! ( __rxt_fill_in p sets first class kinds width ( slice_from_vec [u32] next ) ) { ^ @ ?RxTable { F } } {}
    : ~ RxTable t @ RxTable {
        class next + width * RXT_HIT . first hit RXT_EVERY ( vec_new [u] ) ( vec_zeroed [u] RXT_TAIL ) -1
        0 0 0 0 0 0
        0 0 0 0 F F -1 0 0 0
    }
    ( __rxt_ways t p sets first literal )
    ^ @ ?RxTable { T t }
}

// The rows: each is a set of states, the first one after the dead one that of
// `first`. F when they are too many.
@ __rxt_fill_in RxtPlan p ( Slice i ) sets RxtKey first ( Vec u ) class i kinds i width ( Slice u32 ) next → b {
    : i most / RXT_SIZE width
    // A byte of each class.
    : ( Vec i ) one ( vec_zeroed [i] kinds )
    : ~ i c 255
    ~ >= c 0 { ( vec_put [i] one # i ( vec_at [u] class c ) c ) = c - c 1 }
    : ( Vec i ) keys ( vec_with_cap [i] 96 )
    : ~ i k 0
    ~ < k 3 { ( vec_push [i] keys 0 ) = k + k 1 }
    ( vec_push [i] keys . first a )
    ( vec_push [i] keys . first b )
    ( vec_push [i] keys . first hit )
    : ( Vec i ) index ( vec_zeroed [i] 512 )  // open: 1 + a row
    : ~ i rows 2
    : ~ i row 1
    : i n ( vec_len [i] . p set )
    ~ < row rows {
        : RxtKey from @ RxtKey { ( vec_at [i] keys * 3 row ) ( vec_at [i] keys + 1 * 3 row ) 0 }
        : ~ i kind 0
        ~ < kind kinds {
            = c ( vec_at [i] one kind )
            : ~ RxtKey to @ RxtKey { 0 0 0 }
            = k 0
            ~ < k n {
                ? && ( __rxt_in from k ) ( _rxt_has sets ( vec_at [i] . p set k ) c ) {
                    : RxtKey x ( __rxt_after p k )
                    = . to a | . to a . x a
                    = . to b | . to b . x b
                    = . to hit | . to hit . x hit
                } {}
                = k + k 1
            }
            : ~ i dest 0
            ? | | != . to a 0 != . to b 0 != . to hit 0 {
                : ~ i h & >> * ^^ . to a * 31 + . to b . to hit 0x9E3779B97F4A7C15 40 511
                ~ T {
                    = dest - ( vec_at [i] index h ) 1
                    ? < dest 0 { break } {}
                    ? & & == ( vec_at [i] keys * 3 dest ) . to a == ( vec_at [i] keys + 1 * 3 dest ) . to b == ( vec_at [i] keys + 2 * 3 dest ) . to hit { break } {}
                    = h & + h 1 511
                }
                ? < dest 0 {
                    ? | >= rows most >= rows 256 { ^ F } {}
                    = dest rows
                    = rows + rows 1
                    ( vec_put [i] index h + dest 1 )
                    ( vec_push [i] keys . to a )
                    ( vec_push [i] keys . to b )
                    ( vec_push [i] keys . to hit )
                } {}
            } {}
            ( slice_put [u32] next + * row width kind # u32 + * dest width * RXT_HIT . to hit )
            = kind + kind 1
        }
        = row + row 1
    }
    ^ T
}

// ── Making a finder ──────────────────────────────────────────────────

// The set of 256 bits at the front of `set` as 32 bytes at the end of `out`:
// for each low half of a byte and for each high one the kinds of rows (the
// sixteen bytes with one high half) that have it. F where there are more than
// eight kinds.
@ __rxt_exact ( Slice i ) set ( Vec u ) out → b {
    : ( Vec i ) kinds ( vec_new [i] )
    : i at ( vec_len [u] out )
    : ~ i k 0
    ~ < k 32 { ( vec_push [u] out # u 0 ) = k + k 1 }
    : ~ i high 0
    ~ < high 16 {
        : i row & >> ( slice_at [i] set >> high 2 ) * 16 & high 3 65535
        ? != row 0 {
            = k 0
            ~ & < k ( vec_len [i] kinds ) != ( vec_at [i] kinds & k 7 ) row { = k + k 1 }
            ? == k 8 { ^ F } {}
            ? == k ( vec_len [i] kinds ) {
                ( vec_push [i] kinds row )
                : ~ i low 0
                ~ < low 16 {
                    ? != 0 & 1 >> row low { ( vec_put [u] out + at low # u | # i ( vec_at [u] out + at low ) << 1 k ) } {}
                    = low + low 1
                }
            } {}
            ( vec_put [u] out + + at 16 high # u << 1 k )
        } {}
        = high + high 1
    }
    ^ T
}

// The bytes of `set` may be the one at place `j` for the way `way`: in the
// 32 bytes at `j` of `out`.
@ __rxt_way ( Slice i ) set ( Vec u ) out i j i way → v {
    : ~ i c 0
    ~ < c 256 {
        ? ( _rxt_has set 0 c ) {
            : i low + * 32 j & c 15
            : i high + + * 32 j 16 >> c 4
            ( vec_put [u] out low # u | # i ( vec_at [u] out low ) << 1 way )
            ( vec_put [u] out high # u | # i ( vec_at [u] out high ) << 1 way )
        } {}
        = c + c 1
    }
}

@ __rxt_disjoint ( Slice i ) a ( Slice i ) b2 → b {
    : ~ i w 0
    ~ < w 4 {
        ? != 0 & ( slice_at [i] a w ) ( slice_at [i] b2 w ) { ^ F } {}
        = w + w 1
    }
    ^ T
}

// About how many of 1024 bytes that one looks through are this one.
@ __rxt_common i c → i {
    ? == c 32 { ^ 150 } {}
    ? & >= c 97 <= c 122 {
        // e t a o i n s r, and j k q v x z
        ^ ? != 0 & 1 >> 0xE6111 - c 97 60 ? != 0 & 1 >> 0x2A10600 - c 97 5 20
    } {}
    ^ ? & >= c 48 <= c 57 25 ? < c 32 10 ? < c 127 8 2
}

// Three bytes of the literal to look for: the least common one, the least
// common one of the half it is not in, and one far from both.
@ __rxt_three inout RxTable t ( Slice u ) lit → v {
    : i n ( slice_len [u] lit )
    : ~ i a 0
    : ~ i k 1
    ~ < k n {
        ? < ( __rxt_common ( slice_byte lit k ) ) ( __rxt_common ( slice_byte lit a ) ) { = a k } {}
        = k + k 1
    }
    : i half >> n 1
    : i from ? < a half half 0
    : i to ? < a half n half
    : ~ i c from
    = k from
    ~ < k to {
        ? < ( __rxt_common ( slice_byte lit k ) ) ( __rxt_common ( slice_byte lit c ) ) { = c k } {}
        = k + k 1
    }
    : ~ i d a
    : ~ i best 0
    = k 0
    ~ < k n {
        : i da ? < k a - a k - k a
        : i dc ? < k c - c k - k c
        : i far ? < da dc da dc
        ? > far best { = best far = d k } {}
        = k + k 1
    }
    = . t d0 a
    = . t d1 c
    = . t d2 d
    = . t b0 ( slice_byte lit a )
    = . t b1 ( slice_byte lit c )
    = . t b2 ( slice_byte lit d )
    = . t kind RXT_BYTES
}

// What the finder of `t` goes by.
@ __rxt_ways inout RxTable t RxtPlan p ( Slice i ) sets RxtKey first ( Slice u ) literal → v {
    ? != . first hit 0 { ^ } {}
    ? >= ( slice_len [u] literal ) 2 { ( __rxt_three t literal ) ^ } {}
    : i n ( vec_len [i] . p set )
    : ~ i only 0
    ~ & < only n ! ( __rxt_in first only ) { = only + only 1 }
    : ( Vec i ) work ( vec_zeroed [i] 8 )
    : ( Slice i ) lead ( slice_window [i] ( slice_from_vec [i] work ) 0 4 )
    : ( Slice i ) then ( slice_window [i] ( slice_from_vec [i] work ) 4 4 )
    : i many + ( nurl_popcnt # u64 . first a ) ( nurl_popcnt # u64 . first b )
    ? & == many 1 < only n {
        : ~ RxtKey x ( __rxt_after p only )
        ? ( __rxt_in x only ) {
            ( slice_copy [i] lead ( slice_window [i] sets ( vec_at [i] . p set only ) 4 ) )
            ? < only 64 { = . x a ^^ . x a << 1 only } { = . x b ^^ . x b << 1 & only 63 }
            ( __rxt_union p x sets then )
            ? ( __rxt_exact lead . t sets ) {
                ? & == . x a 0 == . x b 0 { = . t kind RXT_RUNS ^ } {}
                = . t kind RXT_FROM
                ? && && == . x hit 0 ( __rxt_disjoint lead then ) ( __rxt_exact then . t sets ) { = . t kind RXT_UPTO } {}
                ^
            } {}
            ( vec_clear [u] . t sets )
        } {}
    } {}
    // What the first bytes can be, for each state to begin in (some share a way
    // when there are more than eight). Where a match may end before one of them,
    // that one may be any.
    = . t kind RXT_SETS
    ( vec_resize_zeroed [i] work + 8 * 4 * 8 RXT_DEPTH )
    : ( Slice i ) all ( slice_window [i] ( slice_from_vec [i] work ) 8 * 4 * 8 RXT_DEPTH )
    : ~ i way 0
    : ~ i k 0
    ~ < k n {
        ? ( __rxt_in first k ) {
            : ~ RxtKey now @ RxtKey { 0 0 0 }
            ? < k 64 { = . now a << 1 k } { = . now b << 1 & k 63 }
            : ~ b any F
            : ~ i j 0
            ~ < j RXT_DEPTH {
                : ( Slice i ) set ( slice_window [i] all * 4 + * j 8 & way 7 4 )
                ? any { : ~ i w 0 ~ < w 4 { ( slice_put [i] set w -1 ) = w + w 1 } } {
                    ( __rxt_union p now sets set )
                    : ~ RxtKey to @ RxtKey { 0 0 0 }
                    : ~ i m 0
                    ~ < m n {
                        ? ( __rxt_in now m ) {
                            : RxtKey x ( __rxt_after p m )
                            = . to a | . to a . x a
                            = . to b | . to b . x b
                            = . to hit | . to hit . x hit
                        } {}
                        = m + m 1
                    }
                    ? != . to hit 0 { = any T } {}
                    = now to
                }
                = j + j 1
            }
            = way + way 1
        } {}
        = k + k 1
    }
    ( __rxt_pick t all ? > way 8 8 way )
}

: i RXT_DEPTH 8  // so many of a match's first bytes are looked at

// The three places, of the first RXT_DEPTH, whose sets in `all` (eight ways a
// place) let the fewest others through, and their sets for the finder.
@ __rxt_pick inout RxTable t ( Slice i ) all i ways → v {
    : ( Vec i ) share ( vec_zeroed [i] * 8 RXT_DEPTH )  // of 1024 bytes, how many are in each
    : ~ i k 0
    ~ < k * 8 RXT_DEPTH {
        : ~ i c 0
        : ~ i sum 0
        ~ < c 256 {
            ? ( _rxt_has all * 4 k c ) { = sum + sum ( __rxt_common c ) } {}
            = c + c 1
        }
        ( vec_put [i] share k ? < sum 1024 sum 1024 )
        = k + k 1
    }
    : ( Vec i ) through ( vec_new [i] )  // of 1 << 40 places, how many a way lets through
    = k 0
    ~ < k ways { ( vec_push [i] through << 1 40 ) = k + k 1 }
    ( vec_resize_zeroed [u] . t sets 96 )
    : ~ i rest << ways 40  // …all of them
    : ~ i place 0
    ~ < place 3 {
        : ~ i best 0
        : ~ i least 9223372036854775807
        : ~ i j 0
        : ~ i far 0
        ~ < j RXT_DEPTH {
            : ~ i sum 0
            : ~ i part 0
            = k 0
            ~ < k ways {
                = sum + sum * ( vec_at [i] through k ) ( vec_at [i] share + * 8 j k )
                = part + part ( vec_at [i] share + * 8 j k )
                = k + k 1
            }
            ? < rest >> << 1 40 9 {
                // Two bytes say nearly all that single bytes can: a third is
                // the better the less it has to do with them.
                : i a - j . t d0
                : i c - j . t d1
                : i near ? < * a a * c c * a a * c c
                ? & >= near far < part * ways 300 { = far near = best j } {}
            } {
                ? < sum least { = least sum = best j } {}
            }
            = j + j 1
        }
        = rest 0
        = k 0
        ~ < k ways {
            ( __rxt_way ( slice_window [i] all * 4 + * 8 best k 4 ) . t sets place k )
            // (Told by it, a byte tells nothing more.)
            ( vec_put [i] through k >> * ( vec_at [i] through k ) ( vec_at [i] share + * 8 best k ) 10 )
            ( vec_put [i] share + * 8 best k 1024 )
            = rest + rest ( vec_at [i] through k )
            = k + k 1
        }
        ? == place 0 { = . t d0 best } { ? == place 1 { = . t d1 best } { = . t d2 best } }
        = place + place 1
    }
}

// ── Finding ──────────────────────────────────────────────────────────

// How a table's search begins at `from` in a text.
@ _rxt_begin inout RxTable t i from → v {
    = . t origin from
    = . t spent 0
    = . t slow F
    ( _rxt_move t from )
}

// …and how it goes on from there, further along.
@ _rxt_move inout RxTable t i from → v {
    = . t at from
    = . t over F
    = . t base -1
    = . t tail_from -1
}

// Which of the sixteen bytes of `x` are in the first set of `sets`, or in the
// second, as bits of bytes.
inline @ __rxt_look v128 low v128 high v128 x → v128 {
    : v128 four ( nurl_v128_bcast8 15 )
    ^ ( nurl_v128_and ( nurl_v128_shuffle8 low ( nurl_v128_and x four ) ) ( nurl_v128_shuffle8 high ( nurl_v128_and ( nurl_v128_shr64 x 4 ) four ) ) )
}

inline @ __rxt_some v128 r → u64 { ^ ^^ ( nurl_v128_eqmask8 r ( nurl_v128_zero ) ) 65535 }

// The finder's sets in registers, or its three bytes.
: RxtSets { v128 a0 v128 b0 v128 a1 v128 b1 v128 a2 v128 b2 }

inline @ __rxt_sets inout RxTable t → RxtSets {
    ? == . t kind RXT_BYTES {
        : v128 none ( nurl_v128_zero )
        ^ @ RxtSets { ( nurl_v128_bcast8 . t b0 ) none ( nurl_v128_bcast8 . t b1 ) none ( nurl_v128_bcast8 . t b2 ) none }
    } {}
    : ( Slice u ) s ( slice_from_vec [u] . t sets )
    ^ @ RxtSets {
        ( slice_v128_padded s 0 ) ( slice_v128_padded s 16 ) ( slice_v128_padded s 32 )
        ( slice_v128_padded s 48 ) ( slice_v128_padded s 64 ) ( slice_v128_padded s 80 )
    }
}

// A finder looks at the 64 bytes of a block and at some behind them. Near the
// text's end it does so in `tail`, where zeros follow: has that been taken from
// before `at`? If not, now.
@ __rxt_tail inout RxTable t ( Slice u ) text i at → v {
    ? & >= . t tail_from 0 >= at . t tail_from { ^ } {}
    ( vec_clear [u] . t tail )
    ( vec_resize_zeroed [u] . t tail RXT_TAIL )
    ( slice_copy [u] ( slice_from_vec [u] . t tail ) ( slice_window [u] text at - ( slice_len [u] text ) at ) )
    = . t tail_from at
}

inline @ __rxt_whole ( Slice u ) text i at → b { ^ <= at - ( slice_len [u] text ) RXT_AHEAD }

// Those of the block's places that the text has: `left` bytes of it are left.
inline @ __rxt_there i left → u64 { ^ ? >= left 64 # u64 -1 - << # u64 1 & left 63 # u64 1 }

// Which of 64 bytes are in a class, a bit for each.
inline @ __rxt_class ( Slice u ) x v128 low v128 high → u64 {
    ^ | | ( __rxt_some ( __rxt_look low high ( slice_v128 x 0 ) ) ) << ( __rxt_some ( __rxt_look low high ( slice_v128 x 16 ) ) ) 16
    | << ( __rxt_some ( __rxt_look low high ( slice_v128 x 32 ) ) ) 32 << ( __rxt_some ( __rxt_look low high ( slice_v128 x 48 ) ) ) 48
}

// Which of sixteen places have the three bytes that a match has where it has
// them: by the sets, or by the literal.
inline @ __rxt_three16 RxtSets g b sets ( Slice u ) text0 ( Slice u ) text1 ( Slice u ) text2 i at → u64 {
    : v128 x ( slice_v128 text0 at )
    : v128 y ( slice_v128 text1 at )
    : v128 z ( slice_v128 text2 at )
    ? sets {
        ^ ( __rxt_some ( nurl_v128_and ( __rxt_look . g a0 . g b0 x ) ( nurl_v128_and ( __rxt_look . g a1 . g b1 y ) ( __rxt_look . g a2 . g b2 z ) ) ) )
    } {}
    ^ & ( nurl_v128_eqmask8 . g a0 x ) & ( nurl_v128_eqmask8 . g a1 y ) ( nurl_v128_eqmask8 . g a2 z )
}

// On to the first block behind `. t base` that has a place, for the kinds that go
// by three bytes; or to the text's end.
inline @ __rxt_seek inout RxTable t ( Slice u ) text RxtSets g b sets → v {
    : i d0 . t d0
    : i d1 . t d1
    : i d2 . t d2
    : i len ( slice_len [u] text )
    : ~ i at + . t base 64
    : ~ u64 m # u64 0
    ~ < at len {
        // (The line that the hardware would not have brought yet.)
        ( slice_prefetch text + at 1536 )
        : b whole ( __rxt_whole text at )
        ? ! whole { ( __rxt_tail t text at ) } {}
        : ( Slice u ) in ? whole text ( slice_from_vec [u] . t tail )
        : i from ? whole at - at . t tail_from
        : ( Slice u ) x ( slice_window [u] in + from d0 64 )
        : ( Slice u ) y ( slice_window [u] in + from d1 64 )
        : ( Slice u ) z ( slice_window [u] in + from d2 64 )
        = m & ( __rxt_there - len at ) | | ( __rxt_three16 g sets x y z 0 ) << ( __rxt_three16 g sets x y z 16 ) 16
        | << ( __rxt_three16 g sets x y z 32 ) 32 << ( __rxt_three16 g sets x y z 48 ) 48
        ? != m # u64 0 { break } {}
        = at + at 64
    }
    = . t base at
    = . t marks m
}

// The block at `. t base`, for the kinds that go by runs: its places, and its
// bytes of the class. `on`: the last block marked is the one before it.
inline @ __rxt_mark inout RxTable t ( Slice u ) text RxtSets g b on → v {
    : i at . t base
    // (The line that the hardware would not have brought yet.)
    ( slice_prefetch text + at 1536 )
    : u64 there ( __rxt_there - ( slice_len [u] text ) at )
    : b whole ( __rxt_whole text at )
    ? ! whole { ( __rxt_tail t text at ) } {}
    : ( Slice u ) x ( slice_window [u] ? whole text ( slice_from_vec [u] . t tail ) ? whole at - at . t tail_from 64 )
    : u64 m & there ( __rxt_class x . g a0 . g b0 )
    : u64 carry ? on >> . t run 63 # u64 0
    ? == . t kind RXT_UPTO {
        : u64 f & there ( __rxt_class x . g a1 . g b1 )
        : u64 gaps ^^ . t run # u64 -1
        = . t open ? == carry # u64 0 at ? == gaps # u64 0 . t open - at # i ( nurl_clz gaps )
        = . t marks & f | << m 1 carry
    } { = . t marks & m ^^ | << m 1 carry # u64 -1 }
    = . t run m
}

// Read from `s` on: where the longest match ends that begins there, or -1;
// `to` is the first byte that was not looked at.
inline @ __rxt_longest ( Slice u ) class ( Slice u32 ) next i start ( Slice u ) text i s inout i to → i {
    : i len ( slice_len [u] text )
    : ~ i e start
    : ~ i end ? == & start RXT_HIT 0 -1 s
    : ~ i k s
    ~ < k len {
        = e # i ( slice_at [u32] next & + e # i ( slice_at [u] class # i ( slice_at [u] text k ) ) 4095 )
        = k + k 1
        ? == e 0 { break } {}
        ? != & e RXT_HIT 0 { = end k } {}
    }
    = to k
    ^ end
}

// The next matches of a text, as pairs of where they begin and end, into `out`:
// how many, about `most` (there is room for RXT_MORE numbers more than those). `t` has where the search goes on, whether the
// text is `over`, and whether it is given up (`slow`: what is before `. t at`
// is done with).
@ _rxt_find inout RxTable t ( Slice u ) text ( Slice i ) out i most → i {
    ? == . t kind RXT_RUNS { ^ ( __rxt_find_runs t text out most ) } {}
    ^ ( __rxt_find_marked t text out most )
}

simd @ __rxt_find_marked inout RxTable t0 ( Slice u ) text ( Slice i ) out i most → i {
    ? == ( nurl_cpu_x86_v3 ) 0 { = . t0 slow T ^ 0 } {}
    : ( Slice u ) class ( slice_window [u] ( slice_from_vec [u] . t0 class ) 0 256 )
    : ( Slice u32 ) next ( slice_window [u32] ( slice_from_vec [u32] . t0 next ) 0 RXT_SIZE )
    : RxtSets g ( __rxt_sets t0 )
    : i kind . t0 kind
    : i start . t0 start
    : i len ( slice_len [u] text )
    : ~ i at . t0 at
    : ~ i n 0
    ~ < n most {
        : ~ i s at
        ? == kind RXT_EVERY {
            ? > at len { = . t0 over T break } {}
        } {
            // (`on`: the block before is marked, so a run may come out of it.)
            : ~ b on >= . t0 base 0
            ? ! on { = . t0 base - at 64 = . t0 marks # u64 0 } {}
            ? >= kind RXT_SETS {
                ? == . t0 marks # u64 0 { ( __rxt_seek t0 text g == kind RXT_SETS ) } {}
                = . t0 over == . t0 marks # u64 0
            } {
                ~ == . t0 marks # u64 0 {
                    = . t0 base + . t0 base 64
                    ? >= . t0 base len { = . t0 over T break } {}
                    ( __rxt_mark t0 text g on )
                    = on T
                }
            }
            ? . t0 over { break } {}
            : u64 marks . t0 marks
            : i p # i ( nurl_ctz marks )
            = . t0 marks & marks - marks # u64 1
            = s + . t0 base p
            ? == kind RXT_UPTO {
                // The run that ends here, as far as it is still to be had.
                : u64 gaps & ^^ . t0 run # u64 -1 - << # u64 1 p # u64 1
                : i from ? == gaps # u64 0 . t0 open - + . t0 base 64 # i ( nurl_clz gaps )
                : i first ? < from at at from
                ? >= first s { continue } {}
                = s first
            } {}
        }
        : ~ i to s
        : i end ( __rxt_longest class next start text s to )
        = . t0 read + . t0 read - to s
        ? < end 0 {
            = . t0 spent + . t0 spent - to s
            ? > . t0 spent + RXT_SPARE - s . t0 origin { = . t0 slow T = at + s 1 break } {}
            continue
        } {}
        ( slice_put [i] out * 2 n s )
        ( slice_put [i] out + 1 * 2 n end )
        = n + n 1
        = at ? > end s end + end 1
        // The marks before it are done with; a run may begin anew right there.
        : i gone - at . t0 base
        ? | == kind RXT_FROM >= gone 64 { = . t0 base -1 } { = . t0 marks & . t0 marks << # u64 -1 & gone 63 }
        = . t0 spent + . t0 spent - to end
        ? > . t0 spent + RXT_SPARE - at . t0 origin { = . t0 slow T break } {}
    }
    = . t0 at at
    ^ n
}

// The runs of a class: where one begins and where it ends the bytes change
// sides, so the places where they do are the matches, begin and end in turn.
simd @ __rxt_find_runs inout RxTable t0 ( Slice u ) text ( Slice i ) out i most → i {
    ? == ( nurl_cpu_x86_v3 ) 0 { = . t0 slow T ^ 0 } {}
    : RxtSets g ( __rxt_sets t0 )
    : v128 low . g a0
    : v128 high . g b0
    : i len ( slice_len [u] text )
    : i enough + 1 * 2 most
    : ~ i base . t0 base
    : ~ u64 carry . t0 run
    : ~ i n 0
    // (The one that the last call left open.)
    ? < base 0 { = base . t0 at = carry # u64 0 } { ? != carry # u64 0 { ( slice_put [i] out 0 . t0 open ) = n 1 } {} }
    ~ & < n enough < base len {
        ( slice_prefetch text + base 1536 )
        : b whole ( __rxt_whole text base )
        ? ! whole { ( __rxt_tail t0 text base ) } {}
        : ( Slice u ) x ( slice_window [u] ? whole text ( slice_from_vec [u] . t0 tail ) ? whole base - base . t0 tail_from 64 )
        : u64 m & ( __rxt_there - len base ) ( __rxt_class x low high )
        : ~ u64 edges ^^ m | << m 1 carry
        = carry >> m 63
        : i to + n # i ( nurl_popcnt edges )
        ~ < n to {
            // Eight at a time: those past the last one are written over.
            : ( Slice i ) w ( slice_window [i] out n 8 )
            : ~ i k 0
            ~ < k 8 {
                ( slice_put [i] w k + base # i ( nurl_ctz edges ) )
                = edges & edges - edges # u64 1
                = k + k 1
            }
            = n + n 8
        }
        = n to
        = base + base 64
    }
    ? >= base len {
        ? != carry # u64 0 { ( slice_put [i] out n len ) = n + n 1 = carry # u64 0 } {}
        = . t0 over T
    } {}
    ? != carry # u64 0 { = . t0 open ( slice_at [i] out - n 1 ) } {}
    = . t0 base base
    = . t0 run carry
    ^ >> n 1
}
