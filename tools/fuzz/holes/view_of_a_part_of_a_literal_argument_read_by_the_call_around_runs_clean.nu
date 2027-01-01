// view_of_a_part_of_a_literal_argument_read_by_the_call_around_runs_clean: views of what a literal argument holds are read by the call around: a slice, a raw string, a closure that is picked out of it
// The literal goes when the call that takes the result is done. Dropped before, each of them was read after.
// map: §2.8 | A2 | runs-clean | - | AGORA-2254: views of what a literal argument holds are read by the call around: a slice, a raw string, a closure that is picked out of it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`

: Sh { ( Vec i ) s }
: Ss { String s i n }
: Two { ( @ i ) a ( @ i ) b }

@ one i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ view Sh h → ( Slice i ) { ^ ( slice_from_vec [i] . h s ) }

@ text Ss h → s { ^ ( string_data . h s ) }

@ over Sh h → ( @ i ) { ^ \ → i { ^ ( vec_len [i] . h s ) } }

@ pick Two t b w → ( @ i ) { ? w { ^ . t a } {} ^ . t b }

@ run ( @ i ) f → i { ^ ( f ) }

@ of_option ? ( Vec i ) o → ( Slice i ) { ?? o { T x → { ^ ( slice_from_vec [i] x ) } F → { ^ ( slice_empty [i] ) } } }

@ main → i {
    ( nurl_println_int ( first ( view @ Sh { ( one 7 ) } ) ) )
    ( nurl_println ( text @ Ss { ( string_from `a string that is long enough to be on the heap` ) 1 } ) )
    ( nurl_println_int ( run ( over @ Sh { ( one 8 ) } ) ) )
    ( nurl_println_int ( first ( of_option @ ?( Vec i ) { T ( one 9 ) } ) ) )
    : i k ( vec_len [i] ( one 4 ) )
    : ( @ i ) p ( pick @ Two { \ → i { ^ + k 1 } \ → i { ^ + k 2 } } F )
    ( nurl_println_int ( p ) )
    : i n ? > k 0 ( first ( view @ Sh { ( one 5 ) } ) ) 0
    ( nurl_println_int n )
    ^ 0
}
