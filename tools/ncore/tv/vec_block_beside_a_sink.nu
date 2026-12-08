$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

// a loop over a Vec it borrows beside a String it takes over: its body
// takes the control block (AGORA-1165), `tally` hands it on with the String
@ tally ( Vec i ) v sink String s → i {
    : ~ i t 0
    : ~ i k 0
    ~ < k ( vec_len [i] v ) {
        = t + t ( vec_at [i] v k )
        = k + k 1
    }
    ^ + t ( keep s )
}

@ keep sink String s → i { ^ ( string_len s ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 3 )
    ^ ( tally v ( string_from `ab` ) )
}
