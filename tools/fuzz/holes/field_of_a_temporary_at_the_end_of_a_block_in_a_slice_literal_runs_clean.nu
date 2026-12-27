// field_of_a_temporary_at_the_end_of_a_block_in_a_slice_literal_runs_clean: `[P | { . ( mkb 1 ) f } ]`.
// Guard for AGORA-1918: the slice copied a value that was its own already, and nothing released the first one: a leak.
// map: §7.6 | A2 | runs-clean | - | a field taken out of a temporary at a block's end is the slice's own
$ `stdlib/core/vec.nu`

: P { ( Vec i ) v i n }

@ mk i n → P {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v n )
    ^ @ P { v n }
}

@ us P x → i { ^ + . x n ( vec_len [i] . x v ) }

: B { P f i n }

@ mkb i n → B { ^ @ B { ( mk n ) n } }

@ main → i {
    : [P y [P | { . ( mkb 1 ) f } . ( mkb 2 ) f]
    ( nurl_println_int + ( us . y 0 ) ( us . y 1 ) )
    ^ 0
}
