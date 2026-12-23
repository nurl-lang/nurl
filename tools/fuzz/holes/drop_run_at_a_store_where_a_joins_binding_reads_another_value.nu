// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `k` reads `h` where `c` holds and `other` where it does not. There the
// store releases `h`'s old value at once: its `drop` clears the payload `sl`
// views through another share.
// map: §2.14, §7.6 | A2 | rejected | - | a store hands the old value over only on the runs a join's binding reads it, and runs its `% Drop` on the others
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: H { ( Rc ( Vec u ) ) a }

% Drop H {
    @ drop H h → v {
        ( vec_clear [u] ( rc_get [( Vec u )] . h a ) )
        ( vec_shrink_to_fit [u] ( rc_get [( Vec u )] . h a ) )
    }
}

@ mk → H {
    : ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v 7 )
    ^ @ H { ( rc_new [( Vec u )] v ) }
}

@ f b c → i {
    : ~ H h ( mk )
    : ( Rc ( Vec u ) ) r2 ( rc_clone [( Vec u )] . h a )
    : ( Slice u ) sl ( slice_from_vec [u] ( rc_get [( Vec u )] r2 ) )
    : ~ H other ( mk )
    : ~ H k ? c h other
    = h ( mk )
    ^ # i ( slice_at [u] sl 0 )
}

@ main → i {
    ( nurl_println_int + ( f F ) ( f T ) )
    ^ 0
}
