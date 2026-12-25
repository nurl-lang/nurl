// owner_given_a_part_of_its_own_value_keeps_a_copy_runs_clean: `= c ( vec_at [C] . c kids 0 )`, C a tree; the part read in place, by a call that hands it back, through a name, as an arm of a `?` and a `??`, out of a block; c a local, an `inout` parameter
// Closed (AGORA-1483): the part is copied before the old value is released; the old value took the part with it.
// main b9286bdd8: AddressSanitizer: heap-use-after-free.
// map: §2.2 | A2 | runs-clean | - | AGORA-1483: an owner given a part of its own value
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: C { String s ( Vec C ) kids i n }

@ mk i n → C {
    : ( Vec C ) kids ( vec_new [C] )
    ? > n 0 { ( vec_push [C] kids ( mk - n 1 ) ) } {}
    ^ @ C { ( string_from `a long string on the heap` ) kids n }
}

@ kid C x → C { ^ ( vec_at [C] . x kids 0 ) }

@ kid_or C x i k → C { ? > k 0 { ^ ( vec_at [C] . x kids 0 ) } {} ^ ( mk 0 ) }

// Each step goes one level down the tree and reads the text there.
@ walk i k → i {
    : ~ C c ( mk 9 )
    = c ( vec_at [C] . c kids 0 )
    = c ( kid c )
    = c ( kid_or c k )
    : C q ( vec_at [C] . c kids 0 )
    = c q
    = c ? > k 0 ( vec_at [C] . c kids 0 ) c
    = c ?? k { 1 → ( kid c ) _ → ( mk 1 ) }
    = c { : i z 1 ( vec_at [C] . c kids 0 ) }
    ^ + ( string_len . c s ) . c n
}

@ step inout C c i k → v {
    = c ( vec_at [C] . c kids 0 )
    = c ( kid c )
    = c ? > k 0 ( kid c ) c
}

@ through_inout i k → i {
    : ~ C c ( mk 4 )
    ( step c k )
    ^ + ( string_len . c s ) . c n
}

@ main → i {
    ? | != ( walk 1 ) 27 != ( through_inout 1 ) 26 {
        ( nurl_eprintln `probe check failed: another part than the one named` )
        ^ 1
    } {}
    ^ 0
}
