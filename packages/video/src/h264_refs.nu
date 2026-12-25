// packages/video/src/h264_refs.nu — the pictures later ones refer to
// (ITU-T H.264, 8.2.4 and 8.2.5): which are kept, and in what order a slice
// numbers them.
//
// What is kept is a frame with its two fields. A frame refers to frames of
// which both fields are still kept; a field refers to single fields. Which
// fields are meant is said by two bits, 1 for the top one and 2 for the
// bottom one, so 3 is a whole frame.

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
    ( Front i32 ) motion  // of the top field, where the fields were coded apart
    ( Front i32 ) motion2  // …and of the bottom one; else the same again
    b apart
    Atomic how  // H4_HURT and H4_VOID, once all rows are finished
    b stand_in  // it takes the place of one that is not there
}

: i H4_HURT 1  // part of it was made up, or rests on a picture that was

: i H4_VOID 2  // nothing of it could be decoded

// A picture as a slice refers to it: all rows of its buffer, or those of one
// field.
: H4From {
    H4Pic pic
    i half  // 0 all rows, 1 the top field's, 2 the bottom field's
    i nudge  // how much further down the chroma of a field of the other parity lies, in eighths of a sample
}

: H4Ref {
    i uid  // no two frames in use have the same
    i frame_num
    i long  // the long-term number of the fields in `longs`
    i shorts  // the fields that are short-term references
    i longs  // …and long-term ones
    i top  // the fields' order counts
    i bottom
    b there  // F: it fills a gap in the numbering
    i alone  // 1 or 2: `pic` is this field alone, the other is still to come
    H4Pic pic
}

// A place in a list of references and the fields meant, as one number; -1
// for nothing.
inline @ _h4_pick i k i fields → i { ^ + * 4 k fields }

inline @ _h4_pick_of i pick → i { ^ >> pick 2 }

inline @ _h4_pick_fields i pick → i { ^ & pick 3 }

// When it is shown, or when that field of it is.
@ _h4_ref_poc H4Ref r i fields → i {
    ? | == fields 1 == . r alone 1 { ^ . r top } {}
    ? | == fields 2 == . r alone 2 { ^ . r bottom } {}
    ^ ? < . r bottom . r top . r bottom . r top
}

// ── Marking ─────────────────────────────────────────────────────────

// The numbers pictures go by, as seen from a picture `now` of `kind`, 0 for a
// frame, 1 or 2 for a field: `max` of them. Two for each frame where fields
// count, the higher for the field of the same parity.
: H4Count { i kind i now i max }

@ _h4_count H4Slice h i max → H4Count {
    ? == . h field 0 { ^ @ H4Count { 0 . h frame_num max } } {}
    ^ @ H4Count { . h field + * 2 . h frame_num 1 * 2 max }
}

// A frame number as seen from a picture numbered `now`: those that are
// higher are from before the numbers wrapped.
@ __hr_wrapped i frame_num i now i max → i { ^ ? > frame_num now - frame_num max frame_num }

// The reference that goes by `number`, long-term or short-term; -1 when there
// is none.
@ __hr_find ( Vec H4Ref ) refs H4Count c b long i number → i {
    : b frame == . c kind 0
    : i fields ? frame 3 ? == 1 & number 1 . c kind - 3 . c kind
    : i wanted ? frame number >> number 1
    : i now ? frame . c now >> . c now 1
    : i max ? frame . c max >> . c max 1
    : ~ i k 0
    ~ < k ( vec_len [H4Ref] refs ) {
        : H4Ref r ( vec_at [H4Ref] refs k )
        ? long {
            ? & == . r long wanted == fields & . r longs fields { ^ ( _h4_pick k fields ) } {}
        } {
            ? & == fields & . r shorts fields == wanted ( __hr_wrapped . r frame_num now max ) { ^ ( _h4_pick k fields ) } {}
        }
        = k + k 1
    }
    ^ -1
}

// Drop the frame at `k`.
@ __hr_drop inout ( Vec H4Ref ) refs i k → v { : ?H4Ref _gone ( vec_remove [H4Ref] refs k ) }

// The fields in `gone` of the frame at `k` are no references any more; T when
// that leaves none of it, and it goes.
@ __hr_unmark inout ( Vec H4Ref ) refs i k i gone → b {
    : i keep ^^ 3 gone
    ( vec_update [H4Ref] refs k \ inout H4Ref r → v { = . r shorts & . r shorts keep = . r longs & . r longs keep } )
    : H4Ref r ( vec_at [H4Ref] refs k )
    ? != 0 | . r shorts . r longs { ^ F } {}
    ( __hr_drop refs k )
    ^ T
}

// The oldest short-term reference goes, once there are as many references
// as the stream keeps.
@ _h4_slide inout ( Vec H4Ref ) refs i keep i now i max → v {
    ~ >= ( vec_len [H4Ref] refs ) ? < keep 1 1 keep {
        : ~ i oldest -1
        : ~ i least 0
        : ~ i k 0
        ~ < k ( vec_len [H4Ref] refs ) {
            : i shorts . ( vec_at [H4Ref] refs k ) shorts
            : i n ( __hr_wrapped . ( vec_at [H4Ref] refs k ) frame_num now max )
            ? & != shorts 0 | < oldest 0 < n least { = oldest k = least n } {}
            = k + k 1
        }
        // All of them long-term is not allowed, but may be what a damaged
        // stream comes to.
        ( __hr_drop refs ? < oldest 0 0 oldest )
    }
}

// The long-term number `number` is free, but for the frame `mine`.
@ __hr_free_long inout ( Vec H4Ref ) refs i number i mine → v {
    : ~ i k 0
    ~ < k ( vec_len [H4Ref] refs ) {
        : H4Ref r ( vec_at [H4Ref] refs k )
        ? | | == . r longs 0 != . r long number == . r uid mine { = k + k 1 } { ? ( __hr_unmark refs k . r longs ) {} { = k + k 1 } }
    }
}

// What a picture's marking came to for itself.
: H4Marked {
    i long  // its own long-term number, -1 for none
    b cleared  // everything before it is gone and numbering begins again
}

// Carry out the operations the slice header of a picture of the frame `mine`
// lists.
@ _h4_mark inout ( Vec H4Ref ) refs H4Slice h i max i mine → H4Marked {
    : ~ H4Marked out @ H4Marked { -1 F }
    : H4Count c ( _h4_count h max )
    : ~ i at 0
    ~ < at ( vec_len [i] . h marks ) {
        : i op ( vec_at [i] . h marks at )
        : i x ( vec_at [i] . h marks + at 1 )
        : i y ( vec_at [i] . h marks + at 2 )
        ? | == op 1 == op 2 {
            : i pick ( __hr_find refs c == op 2 ? == op 2 x - . c now + x 1 )
            ? >= pick 0 { : b _gone ( __hr_unmark refs ( _h4_pick_of pick ) ( _h4_pick_fields pick ) ) } {}
        } {}
        ? == op 3 {
            : i pick ( __hr_find refs c F - . c now + x 1 )
            ? & >= pick 0 < y 16 {
                : i uid . ( vec_at [H4Ref] refs ( _h4_pick_of pick ) ) uid
                ( __hr_free_long refs y uid )
                : i again ( __hr_find refs c F - . c now + x 1 )
                : i fields ( _h4_pick_fields again )
                ? >= again 0 { ( vec_update [H4Ref] refs ( _h4_pick_of again ) \ inout H4Ref r → v {
                        = . r long y
                        = . r longs | . r longs fields
                        = . r shorts & . r shorts ^^ 3 fields
                    } ) } {}
            } {}
        } {}
        ? == op 4 {
            // long-term numbers from x on are gone
            : ~ i k 0
            ~ < k ( vec_len [H4Ref] refs ) {
                : H4Ref r ( vec_at [H4Ref] refs k )
                ? & != . r longs 0 >= . r long x { ? ( __hr_unmark refs k . r longs ) {} { = k + k 1 } } { = k + k 1 }
            }
        } {}
        ? == op 5 {
            ( vec_clear [H4Ref] refs )
            = . out cleared T
            = . out long -1
        } {}
        ? & == op 6 < x 16 {
            ( __hr_free_long refs x mine )
            = . out long x
        } {}
        = at + at 3
    }
    ^ out
}

// The place of the frame `uid` among the references, -1 when it is none.
@ _h4_ref_of ( Vec H4Ref ) refs i uid → i {
    : ~ i k - ( vec_len [H4Ref] refs ) 1
    ~ & >= k 0 != . ( vec_at [H4Ref] refs k ) uid uid { = k - k 1 }
    ^ k
}

// ── Lists ───────────────────────────────────────────────────────────

// Put `x` into `list`, which is kept in the order of `key`, the lowest first.
// The lists have 16 entries at most.
@ __hr_insert ( Vec i ) list ( Vec i ) keys i x i key → v {
    : ~ i at ( vec_len [i] list )
    ( vec_push [i] list x )
    ( vec_push [i] keys key )
    ~ & > at 0 > ( vec_at [i] keys - at 1 ) key {
        ( vec_put [i] list at ( vec_at [i] list - at 1 ) )
        ( vec_put [i] keys at ( vec_at [i] keys - at 1 ) )
        = at - at 1
    }
    ( vec_put [i] list at x )
    ( vec_put [i] keys at key )
}

@ __hr_join ( Vec i ) a ( Vec i ) b → ( Vec i ) {
    : ( Vec i ) out ( vec_clone [i] a )
    ( vec_extend [i] out b )
    ^ out
}

@ __hr_same ( Vec i ) a ( Vec i ) b → b {
    ? != ( vec_len [i] a ) ( vec_len [i] b ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [i] a ) { ? != ( vec_at [i] a k ) ( vec_at [i] b k ) { ^ F } {} = k + k 1 }
    ^ T
}

// The next one of `frames` from place `at` on that has the field `field`, or
// their number.
@ __hr_with ( Vec i ) frames i at i field → i {
    : ~ i k at
    ~ & < k ( vec_len [i] frames ) == 0 & ( _h4_pick_fields ( vec_at [i] frames k ) ) field { = k + k 1 }
    ^ k
}

// A field's list out of one of frames: a field of its own parity, one of the
// other and so on, each the next there is; what is left of one parity when
// the other has run out comes last (8.2.4.2.5).
@ __hr_by_turns ( Vec i ) frames i kind → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i n ( vec_len [i] frames )
    : ~ i field kind
    : ~ i own 0
    : ~ i other 0
    ~ T {
        : i at ? == field kind ( __hr_with frames own field ) ( __hr_with frames other field )
        ? == at n {
            // the rest is of the other parity
            : i left - 3 field
            : ~ i k ( __hr_with frames ? == left kind own other left )
            ~ < k n {
                ( vec_push [i] out ( _h4_pick ( _h4_pick_of ( vec_at [i] frames k ) ) left ) )
                = k ( __hr_with frames + k 1 left )
            }
            ^ out
        } {}
        ( vec_push [i] out ( _h4_pick ( _h4_pick_of ( vec_at [i] frames at ) ) field ) )
        ? == field kind { = own + at 1 } { = other + at 1 }
        = field - 3 field
    }
    ^ out
}

// The order a slice's list `l` has before it asks for another. A P slice
// numbers the short-term ones from the newest back, a B slice by their
// distance in time, first those on its own side; long-term ones follow.
@ __hr_first ( Vec H4Ref ) refs H4Slice h i poc i max i l → ( Vec i ) {
    : b frame == . h field 0
    : ( Vec i ) near ( vec_new [i] )
    : ( Vec i ) far ( vec_new [i] )
    : ( Vec i ) long ( vec_new [i] )
    : ( Vec i ) near_k ( vec_new [i] )
    : ( Vec i ) far_k ( vec_new [i] )
    : ( Vec i ) long_k ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [H4Ref] refs ) {
        : H4Ref r ( vec_at [H4Ref] refs k )
        ? ? frame == . r longs 3 != . r longs 0 { ( __hr_insert long long_k ( _h4_pick k . r longs ) . r long ) } {}
        ? ? frame == . r shorts 3 != . r shorts 0 {
            : i pick ( _h4_pick k . r shorts )
            ? == . h kind H4_P { ( __hr_insert near near_k pick - 0 ( __hr_wrapped . r frame_num . h frame_num max ) ) } {
                // one that only fills a gap has no time
                ? . r there {
                    : i t ( _h4_ref_poc r 3 )
                    // (the first field of a frame may be shown with the second)
                    : b before ? frame < t poc <= t poc
                    : i away ? before - poc t - t poc
                    ? == before == l 0 { ( __hr_insert near near_k pick away ) } { ( __hr_insert far far_k pick away ) }
                } {}
            }
        } {}
        = k + k 1
    }
    : ( Vec i ) short ( __hr_join near far )
    ? frame { ^ ( __hr_join short long ) } {}
    ^ ( __hr_join ( __hr_by_turns short . h field ) ( __hr_by_turns long . h field ) )
}

// Put the list in the order `ops` asks for (8.2.4.3).
@ __hr_reorder ( Vec H4Ref ) refs ( Vec i ) list ( Vec i ) ops H4Count c i n → ( Vec i ) {
    : ~ ( Vec i ) out ( vec_clone [i] list )
    : ~ i guess . c now
    : ~ i at 0
    : ~ i place 0
    ~ & < at ( vec_len [i] ops ) < place n {
        : i op ( vec_at [i] ops at )
        : i x ( vec_at [i] ops + at 1 )
        : ~ i k -1
        ? == op 2 { = k ( __hr_find refs c T x ) } {
            = guess ? == op 0 - guess + x 1 + guess + x 1
            ? < guess 0 { = guess + guess . c max } {}
            ? >= guess . c max { = guess - guess . c max } {}
            = k ( __hr_find refs c F ? > guess . c now - guess . c max guess )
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

// A slice's list `l`: places in `refs` and fields, as _h4_pick makes them, as
// many as the slice uses, -1 where there is none to use.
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
    = list ( __hr_reorder refs list ? == l 0 . h order0 . h order1 ( _h4_count h max ) n )
    ~ > ( vec_len [i] list ) n { : ?i _x ( vec_pop [i] list ) }
    ~ < ( vec_len [i] list ) n { ( vec_push [i] list -1 ) }
    ^ list
}
