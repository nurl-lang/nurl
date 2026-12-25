// The hash ring against its definition: the owner of a key is the member with
// the point nearest clockwise, of all the points of the members there are.
// Members join and leave at random, some twice, and after each step a few keys
// are asked of the ring and of a search through every point.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/dist/ring.nu`

@ next inout i seed i below → i {
    = seed & + * seed 1103515245 12345 2147483647
    ^ % >> seed 8 below
}

@ fnv ( Vec u ) data → i {
    : ~ i h 0xcbf29ce484222325
    ~ x data { = h * ^^ h # i x 0x100000001b3 }
    ^ h
}

@ name i x → ( Vec u ) { : ( Vec u ) v ( vec_new [u] ) ( bytes_push_u32_be v # u32 * x 2654435761 ) ^ v }

@ point i who i v → i { : ( Vec u ) b ( name who ) ( bytes_push_u32_be b # u32 v ) ^ ( fnv b ) }

// The distinct members by the distance of their nearest point at or after
// `at`, wrapping round.
@ owners ( Vec i ) vnodes i at i want → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( Vec i ) hashes ( vec_new [i] )
    : ( Vec b ) after ( vec_new [b] )
    : i n ( vec_len [i] vnodes )
    : ~ i who 0
    ~ < who n {
        : ~ i best 0
        : ~ b any F
        : ~ b best_after F
        : ~ i v 0
        ~ < v ( vec_at [i] vnodes who ) {
            : i h ( point who v )
            : b aft >= h at
            ? || ! any ? == aft best_after < h best aft { = best h = best_after aft = any T } {}
            = v + v 1
        }
        ( vec_push [i] hashes best )
        ( vec_push [b] after best_after )
        = who + who 1
    }
    : ( Vec b ) used ( vec_new [b] )
    ~ v vnodes { ( vec_push [b] used == v 0 ) }
    : ~ b more T
    ~ && more < ( vec_len [i] out ) want {
        : ~ i pick -1
        = who 0
        ~ < who n {
            ? ( vec_at [b] used who ) {} {
                : b nearer ? < pick 0 T ? == ( vec_at [b] after who ) ( vec_at [b] after pick ) < ( vec_at [i] hashes who ) ( vec_at [i] hashes pick ) ( vec_at [b] after who )
                ? nearer { = pick who } {}
            }
            = who + who 1
        }
        ? < pick 0 { = more F } { ( vec_set [b] used pick T ) ( vec_push [i] out pick ) }
    }
    ^ out
}

@ main → i {
    : i members 9
    : ( Vec i ) vnodes ( vec_new [i] )  // 0: not a member
    : ~ i k 0
    ~ < k members { ( vec_push [i] vnodes 0 ) = k + k 1 }
    : Ring r ( ring_new )
    : ~ i seed 11
    : ~ i wrong 0
    : ~ i step 0
    ~ < step 400 {
        : i who ( next seed members )
        ? < ( next seed 5 ) 3 {
            : i vn + 1 ( next seed 6 )
            ( ring_add_member r ( name who ) vn )
            ( vec_set [i] vnodes who vn )
        } {
            ( ring_remove_member r ( name who ) )
            ( vec_set [i] vnodes who 0 )
        }
        // Not every step is followed by a lookup: joins gather unsorted.
        ? == ( next seed 3 ) 0 {
            : ~ i q 0
            ~ < q 4 {
                : ( Vec u ) key ( name + 1000 ( next seed 100000 ) )
                : ( Vec i ) want ( owners vnodes ( fnv key ) 3 )
                : ( Vec ( Vec u ) ) got ( ring_owners r key 3 )
                ? != ( vec_len [i] want ) ( vec_len [( Vec u )] got ) { = wrong + wrong 1 } {
                    : ~ i j 0
                    ~ < j ( vec_len [i] want ) {
                        : ( Vec u ) pk ( name ( vec_at [i] want j ) )
                        ? ( bytes_eq pk ( vec_at [( Vec u )] got j ) ) {} { = wrong + wrong 1 }
                        ? ( ring_is_owner r key + j 1 pk ) {} { = wrong + wrong 1 }
                        ? ( ring_is_owner r key j pk ) { = wrong + wrong 1 } {}
                        = j + j 1
                    }
                }
                ?? ( ring_owner_pk r key ) {
                    T pk → { ? || == ( vec_len [i] want ) 0 ! ( bytes_eq pk ( name ( vec_at [i] want 0 ) ) ) { = wrong + wrong 1 } {} }
                    F → { ? == ( vec_len [i] want ) 0 {} { = wrong + wrong 1 } }
                }
                = q + q 1
            }
        } {}
        = step + step 1
    }
    : ~ i points 0
    ~ v vnodes { = points + points v }
    ( nurl_println ? == wrong 0 `every key has the owners the definition gives it` `an owner differs` )
    ( nurl_println ? == points ( ring_point_count r ) `each member has its points once` `points are missing or double` )
    ^ 0
}
