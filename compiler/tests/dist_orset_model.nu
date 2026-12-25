// An OrSet against the set it is defined as: all tags ever added and all tags
// ever removed, both kept for good. Four replicas add, remove, merge a peer in
// place or from its bytes, and every element is asked of both after each step.
// The state must not grow with the history, replicas that have seen the same
// must encode the same, and bytes that are no encoding must change nothing.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/dist/crdt.nu`
$ `stdlib/dist/replicator.nu`

: Model {
    ( Vec OrTag ) adds
    ( Vec OrTag ) gone
}

@ tag_eq OrTag a OrTag b → b { ^ & & == . a elem . b elem == . a replica . b replica == . a seq . b seq }

@ has ( Vec OrTag ) v OrTag t → b {
    : ~ b found F
    ~ x v { ? ( tag_eq x t ) { = found T } {} }
    ^ found
}

@ union ( Vec OrTag ) into ( Vec OrTag ) from → v { ~ t from { ? ( has into t ) {} { ( vec_push [OrTag] into t ) } } }

@ model_has Model m i elem → b {
    : ~ b found F
    ~ t . m adds { ? && == . t elem elem ! ( has . m gone t ) { = found T } {} }
    ^ found
}

@ next inout i seed i below → i {
    = seed & + * seed 1103515245 12345 2147483647
    ^ % >> seed 8 below
}

@ say s label b ok → v { ( nurl_print label ) ( nurl_println ? ok `YES` `NO` ) }

@ main → i {
    : i replicas 4
    : i elems 12
    : ( Vec OrSet ) sets ( vec_new [OrSet] )
    : ( Vec Model ) models ( vec_new [Model] )
    : ( Vec i ) seqs ( vec_new [i] )
    : ~ i r 0
    ~ < r replicas {
        ( vec_push [OrSet] sets ( orset_new ) )
        ( vec_push [Model] models @ Model { ( vec_new [OrTag] ) ( vec_new [OrTag] ) } )
        ( vec_push [i] seqs 0 )
        = r + r 1
    }
    : ~ i seed 7
    : ~ i wrong 0
    : ~ i step 0
    ~ < step 1500 {
        : i at ( next seed replicas )
        : i id - 2 at  // ids below zero sort first
        : i elem - ( next seed elems ) 3
        : OrSet s ( vec_at [OrSet] sets at )
        : Model m ( vec_at [Model] models at )
        : i what ( next seed 10 )
        ? < what 4 {
            ( orset_add s id elem )
            ( vec_set [i] seqs at + ( vec_at [i] seqs at ) 1 )
            ( vec_push [OrTag] . m adds @ OrTag { elem id ( vec_at [i] seqs at ) } )
        } ? < what 7 {
            ( orset_remove s elem )
            ~ t . m adds { ? && == . t elem elem ! ( has . m gone t ) { ( vec_push [OrTag] . m gone t ) } {} }
        } {
            : i peer ( next seed replicas )
            ? == what 7 { ( orset_merge s ( vec_at [OrSet] sets peer ) ) } {
                ? ( orset_merge_bytes s ( orset_encode ( vec_at [OrSet] sets peer ) ) ) {} { = wrong + wrong 1 }
            }
            : Model theirs ( mem_dup ( vec_at [Model] models peer ) )
            ( union . m adds . theirs adds )
            ( union . m gone . theirs gone )
        }
        : ~ i e -3
        ~ < e - elems 3 {
            ? != ( orset_contains s e ) ( model_has m e ) { = wrong + wrong 1 } {}
            = e + e 1
        }
        = step + step 1
    }
    ( say `the sets answer as their model: ` == wrong 0 )

    // Everybody hears of everybody: one state, one encoding.
    : ~ i round 0
    ~ < round 2 {
        : ~ i a 0
        ~ < a replicas {
            : ~ i b 0
            ~ < b replicas { ( orset_merge ( vec_at [OrSet] sets a ) ( vec_at [OrSet] sets b ) ) = b + b 1 }
            = a + a 1
        }
        = round + round 1
    }
    : OrSet first ( vec_at [OrSet] sets 0 )
    : ( Vec u ) bytes ( orset_encode first )
    : ~ b alike T
    ~ s sets { ? ( crdt_in_sync bytes ( orset_encode s ) ) {} { = alike F } }
    ( say `replicas in sync encode the same: ` alike )
    : ( Vec i ) held ( orset_elems first )
    : ~ b ordered T
    : ~ i k 1
    ~ < k ( vec_len [i] held ) { ? >= ( vec_at [i] held - k 1 ) ( vec_at [i] held k ) { = ordered F } {} = k + k 1 }
    ( say `the elements are listed once, in order: ` ordered )

    // An add stands for the tags of the element that the set has.
    ( orset_add first 77 0 )
    : ~ i tags 0
    : ( Vec OrTag ) all ( orset_tags first )
    ~ t all { ? == . t elem 0 { = tags + tags 1 } {} }
    ( say `an element added again has one tag: ` == tags 1 )

    // An element that comes and goes leaves nothing behind.
    : OrSet busy ( orset_new )
    ( orset_add busy 1 5 )
    : i before ( vec_len [u] ( orset_encode busy ) )
    = k 0
    ~ < k 200 { ( orset_remove busy 5 ) ( orset_add busy 1 5 ) = k + k 1 }
    ( say `200 removals later the state is as large: ` == ( vec_len [u] ( orset_encode busy ) ) before )

    // Bytes that are no encoding are refused and change nothing.
    : ( Vec u ) whole ( orset_encode busy )
    : ~ b untouched T
    : ~ b refused T
    = k 0
    ~ < k ( vec_len [u] bytes ) {
        : ( Vec u ) cut ( vec_new [u] )
        : ~ i j 0
        ~ < j k { ( vec_push [u] cut ( vec_at [u] bytes j ) ) = j + j 1 }
        ? ( orset_merge_bytes busy cut ) { = refused F } {}
        ? ( crdt_in_sync ( orset_encode busy ) whole ) {} { = untouched F }
        = k + k 1
    }
    ( vec_push [u] bytes # u 0 )
    ? ( orset_merge_bytes busy bytes ) { = refused F } {}
    ( say `a cut or overlong payload is refused: ` refused )
    ? ( crdt_in_sync ( orset_encode busy ) whole ) {} { = untouched F }
    ( say `and changed nothing: ` untouched )

    : PNCounter c ( pncounter_new )
    ( pncounter_inc c 9 4 )
    ( pncounter_inc c -9 3 )
    ( pncounter_dec c 0 2 )
    : ( Vec u ) cb ( pncounter_encode c )
    : PNCounter same ( pncounter_new )
    ( pncounter_dec same 0 2 )
    ( pncounter_inc same -9 3 )
    ( pncounter_inc same 9 4 )
    ( say `a counter encodes alike however it was made: ` ( crdt_in_sync cb ( pncounter_encode same ) ) )
    // What a peer knew earlier takes nothing back.
    ( pncounter_inc same 9 10 )
    ( pncounter_merge same c )
    ( pncounter_merge c same )
    ( say `a merge keeps the larger total of each replica: ` && == ( pncounter_value same ) 15 == ( pncounter_value c ) 15 )
    ( vec_push [u] cb # u 0 )
    ( say `an overlong counter is refused: ` ! ( pncounter_merge_bytes same cb ) )
    ( say `and its value stays: ` == ( pncounter_value same ) 15 )
    ^ 0
}
