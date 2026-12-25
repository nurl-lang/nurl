// packages/video/src/h264_refs.nu — the pictures later ones refer to
// (ITU-T H.264, 8.2.4 and 8.2.5): which are kept, and in what order a slice
// numbers them.

$ `stdlib/core/vec.nu`
$ `stdlib/std/front.nu`
$ `stdlib/std/atomic.nu`
$ `h264_sets.nu`
$ `h264_slice.nu`

// A decoded picture, or one still being decoded: its samples in three
// lanes, and how each block of it moved, for those that predict from that
// (h264_motion.nu says how the words are laid out). Rows of macroblocks
// are the units of both.
: H4Pic {
    ( Front u ) samples
    ( Front i32 ) motion
    Atomic how  // H4_HURT and H4_VOID, once all rows are finished
    b stand_in  // it takes the place of one that is not there
}

: i H4_HURT 1  // part of it was made up, or rests on a picture that was

: i H4_VOID 2  // nothing of it could be decoded

: H4Ref {
    i uid  // no two pictures of a stream have the same
    i frame_num
    i long  // its long-term number, -1 for one that is short-term
    i poc
    b there  // F: it fills a gap in the numbering
    H4Pic pic
}

// ── Marking ─────────────────────────────────────────────────────────

// A frame number as seen from a picture numbered `now`: those that are
// higher are from before the numbers wrapped.
@ __hr_wrapped i frame_num i now i max → i { ^ ? > frame_num now - frame_num max frame_num }

// Drop the reference at `k`.
@ __hr_drop inout ( Vec H4Ref ) refs i k → v { : ?H4Ref _gone ( vec_remove [H4Ref] refs k ) }

// The oldest short-term reference goes, once there are as many references
// as the stream keeps.
@ _h4_slide inout ( Vec H4Ref ) refs i keep i now i max → v {
    ~ >= ( vec_len [H4Ref] refs ) ? < keep 1 1 keep {
        : ~ i oldest -1
        : ~ i least 0
        : ~ i k 0
        ~ < k ( vec_len [H4Ref] refs ) {
            : i long . ( vec_at [H4Ref] refs k ) long
            : i n ( __hr_wrapped . ( vec_at [H4Ref] refs k ) frame_num now max )
            ? & < long 0 | < oldest 0 < n least { = oldest k = least n } {}
            = k + k 1
        }
        // All of them long-term is not allowed, but may be what a damaged
        // stream comes to.
        ( __hr_drop refs ? < oldest 0 0 oldest )
    }
}

@ __hr_find ( Vec H4Ref ) refs b long i number i now i max → i {
    : ~ i k 0
    ~ < k ( vec_len [H4Ref] refs ) {
        : i l . ( vec_at [H4Ref] refs k ) long
        ? long { ? == l number { ^ k } {} } {
            ? & < l 0 == number ( __hr_wrapped . ( vec_at [H4Ref] refs k ) frame_num now max ) { ^ k } {}
        }
        = k + k 1
    }
    ^ -1
}

@ __hr_free_long inout ( Vec H4Ref ) refs i number → v {
    : i k ( __hr_find refs T number 0 0 )
    ? >= k 0 { ( __hr_drop refs k ) } {}
}

// What a picture's marking came to for itself.
: H4Marked {
    i long  // its own long-term number, -1 for none
    b cleared  // everything before it is gone and numbering begins again
}

// Carry out the operations the slice header of the picture numbered `now`
// lists.
@ _h4_mark inout ( Vec H4Ref ) refs H4Slice h i max → H4Marked {
    : ~ H4Marked out @ H4Marked { -1 F }
    : i now . h frame_num
    : ~ i at 0
    ~ < at ( vec_len [i] . h marks ) {
        : i op ( vec_at [i] . h marks at )
        : i x ( vec_at [i] . h marks + at 1 )
        : i y ( vec_at [i] . h marks + at 2 )
        ? == op 1 {
            : i k ( __hr_find refs F - now + x 1 now max )
            ? >= k 0 { ( __hr_drop refs k ) } {}
        } {}
        ? == op 2 { ( __hr_free_long refs x ) } {}
        ? == op 3 {
            : i k ( __hr_find refs F - now + x 1 now max )
            ? & >= k 0 < y 16 {
                : i uid . ( vec_at [H4Ref] refs k ) uid
                : i had ( __hr_find refs T y 0 0 )
                ? & >= had 0 != . ( vec_at [H4Ref] refs had ) uid uid { ( __hr_drop refs had ) } {}
                : i again ( __hr_find refs F - now + x 1 now max )
                ? >= again 0 { ( vec_update [H4Ref] refs again \ inout H4Ref r → v { = . r long y } ) } {}
            } {}
        } {}
        ? == op 4 {
            // long-term numbers from x on are gone
            : ~ i k 0
            ~ < k ( vec_len [H4Ref] refs ) { ? >= . ( vec_at [H4Ref] refs k ) long x { ( __hr_drop refs k ) } { = k + k 1 } }
        } {}
        ? == op 5 {
            ( vec_clear [H4Ref] refs )
            = . out cleared T
            = . out long -1
        } {}
        ? & == op 6 < x 16 {
            ( __hr_free_long refs x )
            = . out long x
        } {}
        = at + at 3
    }
    ^ out
}

// ── Lists ───────────────────────────────────────────────────────────

// Put place `k` of `refs` into `list`, which is kept in the order of `key`,
// the lowest first. The lists have 16 entries at most.
@ __hr_insert ( Vec i ) list ( Vec i ) keys i k i key → v {
    : ~ i at ( vec_len [i] list )
    ( vec_push [i] list k )
    ( vec_push [i] keys key )
    ~ & > at 0 > ( vec_at [i] keys - at 1 ) key {
        ( vec_put [i] list at ( vec_at [i] list - at 1 ) )
        ( vec_put [i] keys at ( vec_at [i] keys - at 1 ) )
        = at - at 1
    }
    ( vec_put [i] list at k )
    ( vec_put [i] keys at key )
}

@ __hr_join ( Vec i ) a ( Vec i ) b ( Vec i ) c → ( Vec i ) {
    : ( Vec i ) out ( vec_clone [i] a )
    ( vec_extend [i] out b )
    ( vec_extend [i] out c )
    ^ out
}

@ __hr_same ( Vec i ) a ( Vec i ) b → b {
    ? != ( vec_len [i] a ) ( vec_len [i] b ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [i] a ) { ? != ( vec_at [i] a k ) ( vec_at [i] b k ) { ^ F } {} = k + k 1 }
    ^ T
}

// The order a slice's list `l` has before it asks for another: places in
// `refs`. A P slice numbers the short-term ones from the newest back, a B
// slice by their distance in time, first those on its own side; long-term
// ones follow.
@ __hr_first ( Vec H4Ref ) refs H4Slice h i poc i max i l → ( Vec i ) {
    : ( Vec i ) near ( vec_new [i] )
    : ( Vec i ) far ( vec_new [i] )
    : ( Vec i ) long ( vec_new [i] )
    : ( Vec i ) near_k ( vec_new [i] )
    : ( Vec i ) far_k ( vec_new [i] )
    : ( Vec i ) long_k ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [H4Ref] refs ) {
        : i n . ( vec_at [H4Ref] refs k ) long
        : i t . ( vec_at [H4Ref] refs k ) poc
        ? >= n 0 { ( __hr_insert long long_k k n ) } {
            ? == . h kind H4_P { ( __hr_insert near near_k k - 0 ( __hr_wrapped . ( vec_at [H4Ref] refs k ) frame_num . h frame_num max ) ) } {
                // one that only fills a gap has no time
                ? . ( vec_at [H4Ref] refs k ) there {
                    : b before < t poc
                    : i away ? before - poc t - t poc
                    ? == before == l 0 { ( __hr_insert near near_k k away ) } { ( __hr_insert far far_k k away ) }
                } {}
            }
        }
        = k + k 1
    }
    ^ ( __hr_join near far long )
}

// Put the list in the order `ops` asks for (8.2.4.3).
@ __hr_reorder ( Vec H4Ref ) refs ( Vec i ) list ( Vec i ) ops i now i max i n → ( Vec i ) {
    : ~ ( Vec i ) out ( vec_clone [i] list )
    : ~ i guess now
    : ~ i at 0
    : ~ i place 0
    ~ & < at ( vec_len [i] ops ) < place n {
        : i op ( vec_at [i] ops at )
        : i x ( vec_at [i] ops + at 1 )
        : ~ i k -1
        ? == op 2 { = k ( __hr_find refs T x 0 0 ) } {
            = guess ? == op 0 - guess + x 1 + guess + x 1
            ? < guess 0 { = guess + guess max } {}
            ? >= guess max { = guess - guess max } {}
            = k ( __hr_find refs F ? > guess now - guess max guess now max )
        }
        // One that is not there leaves the list as it is.
        ? >= k 0 {
            : ( Vec i ) next ( vec_new [i] )
            : ~ i j 0
            ~ & < j place < j ( vec_len [i] out ) { ( vec_push [i] next ( vec_at [i] out j ) ) = j + j 1 }
            ( vec_push [i] next k )
            ~ < j ( vec_len [i] out ) {
                ? != ( vec_at [i] out j ) k { ( vec_push [i] next ( vec_at [i] out j ) ) } {}
                = j + j 1
            }
            = out next
            = place + place 1
        } {}
        = at + at 2
    }
    ^ out
}

// A slice's list `l`: places in `refs`, as many as the slice uses, -1 where
// there is none to use.
@ _h4_list ( Vec H4Ref ) refs H4Slice h i poc i max i l → ( Vec i ) {
    : i n ? == l 0 . h refs0 . h refs1
    : ~ ( Vec i ) list ( __hr_first refs h poc max l )
    // two equal lists would be a waste
    ? & == l 1 > ( vec_len [i] list ) 1 {
        ? ( __hr_same list ( __hr_first refs h poc max 0 ) ) {
            : i a ( vec_at [i] list 0 )
            ( vec_put [i] list 0 ( vec_at [i] list 1 ) )
            ( vec_put [i] list 1 a )
        } {}
    } {}
    ~ > ( vec_len [i] list ) n { : ?i _x ( vec_pop [i] list ) }
    = list ( __hr_reorder refs list ? == l 0 . h order0 . h order1 . h frame_num max n )
    ~ > ( vec_len [i] list ) n { : ?i _x ( vec_pop [i] list ) }
    ~ < ( vec_len [i] list ) n { ( vec_push [i] list -1 ) }
    ^ list
}
