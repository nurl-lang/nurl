// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// vec_ctl_param.nu — Vec and String handles handed by value to the
// program's own functions: one with a loop that borrows them runs as a
// body that takes each as its control block, never null (AGORA-1165);
// one with no loop, one that takes a Vec over (sink), one that may grow it
// (a push: its loop writes the header it would read), an `inout` handle,
// a closure's and a --keep function's keep the handle, each also with a
// loop. Borrowed, taken over, kept and emptied. vec_ctl_param_ir.sh checks
// how each one crosses.
// Prints 35, 0, 0, 5, 12, 3, 7, 6, 4, 9, 41, 2, 5, 3, 0, 0, 35, 6, 6
// and 6.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

// two Vecs read in one loop, each behind its bounds check: the shape whose
// header reads stayed in the loop
@ dot ( Vec i ) a ( Vec i ) b → i {
    : ~ i s 0
    : ~ i k 0
    ~ < k ( vec_len [i] a ) {
        = s + s * ( vec_at [i] a k ) ( vec_at [i] b k )
        = k + k 1
    }
    ^ s
}

// nested loops reading two Vecs and writing a third, each access behind its
// bounds check: the header reads of the second and third (after the first
// check, so "conditionally executed") stayed in the inner loop
@ blend ( Vec i ) x ( Vec i ) y ( Vec i ) out i w i h → v {
    : ~ i r 0
    ~ < r h {
        : ~ i c 0
        ~ < c w {
            : i k + * r w c
            ( vec_put [i] out k + ( vec_at [i] x k ) ( vec_at [i] y c ) )
            = c + c 1
        }
        = r + r 1
    }
}

// taken over: the block may be released while the body runs, so even
// with a loop it keeps the handle
@ consume sink ( Vec i ) v → i {
    : ~ i n 0
    ~ < n ( vec_len [i] v ) { = n + n 1 }
    ^ n
}

// grows the Vec it borrows, in a loop: each push may reallocate its buffer
// and writes its length, so no header read leaves the loop, and it keeps
// the handle
@ fill ( Vec i ) v i n → v {
    : ~ i k 0
    ~ < k n { ( vec_push [i] v k ) = k + k 1 }
}

// an iteration over one Vec that reads a second, and no `~ <` loop: the
// second's header reads stayed in the iteration the same way
@ weigh ( Vec i ) a ( Vec i ) w → i {
    : ~ i s 0
    : ~ i k 0
    ~ x a {
        = s + s * x ( vec_at [i] w k )
        = k + k 1
    }
    ^ s
}

// no loop: the handle, as it always was
@ name_len String s → i { ^ ( string_len s ) }

// a String read in a loop
@ count_byte String s i c → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k ( string_len s ) {
        ? == ( string_get s k ) c { = n + n 1 } {}
        = k + k 1
    }
    ^ n
}

@ grow inout ( Vec i ) v → v { ( vec_push [i] v 9 ) }

// an `inout` Vec read in a loop and never grown: a pointer to the
// caller's handle, which the body may not take as a block
@ inout_sum inout ( Vec i ) v → i {
    : ~ i s 0
    : ~ i k 0
    ~ < k ( vec_len [i] v ) { = s + s ( vec_at [i] v k ) = k + k 1 }
    ^ s
}

// kept for a caller in another module (--keep=kept_len): the platform's
// ABI, the handle itself
@ kept_len ( Vec i ) v → i { ^ ( vec_len [i] v ) }

// kept as well (--keep=kept_sum), and with a loop: still the handle
@ kept_sum ( Vec i ) v → i {
    : ~ i s 0
    : ~ i k 0
    ~ < k ( vec_len [i] v ) { = s + s ( vec_at [i] v k ) = k + k 1 }
    ^ s
}

@ apply ( @ i ( Vec i ) ) f ( Vec i ) v → i { ^ ( f v ) }

: Holder { ( Vec i ) v }

// moves the holder's Vec out and gives the field a new, empty one: an
// `inout` parameter goes back whole (docs/MEMORY.md §2.12) - a field left
// emptied, a null handle, would be pushed through by its caller
@ take inout Holder h → i {
    : ( Vec i ) t . h v
    = . h v ( vec_new [i] )
    ^ ( consume t )
}

// no loop: the null handle, as it always was
@ vlen ( Vec i ) v → i { ^ ( vec_len [i] v ) }

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 1 ) ( vec_push [i] a 2 ) ( vec_push [i] a 3 )
    : ( Vec i ) b ( vec_new [i] )
    ( vec_push [i] b 4 ) ( vec_push [i] b 5 ) ( vec_push [i] b 7 )
    ( nurl_println ( nurl_str_int ( dot a b ) ) )
    // an empty Vec and an empty String: a block of length 0
    : ( Vec i ) e ( vec_new [i] )
    ( nurl_println ( nurl_str_int ( dot e e ) ) )
    ( nurl_println ( nurl_str_int ( name_len ( string_new ) ) ) )
    ( nurl_println ( nurl_str_int ( name_len ( string_from `hello` ) ) ) )
    // a field taken over leaves the holder's handle empty
    : ~ Holder h @ Holder { ( vec_clone [i] b ) }
    ( nurl_println ( nurl_str_int + ( consume . h v ) 9 ) )
    ( nurl_println ( nurl_str_int ( kept_len a ) ) )
    : ~ ( Vec i ) g ( vec_clone [i] b )
    ( grow g )
    ( vec_push [i] g 1 ) ( vec_push [i] g 1 ) ( vec_push [i] g 1 )
    ( nurl_println ( nurl_str_int ( vec_len [i] g ) ) )
    ( nurl_println ( nurl_str_int + ( apply \ ( Vec i ) x → i { ^ ( vec_len [i] x ) } a ) 3 ) )
    ( nurl_println ( nurl_str_int + ( consume e ) 4 ) )
    ( nurl_println ( nurl_str_int ( vec_at [i] g 3 ) ) )
    : ( Vec i ) x ( vec_new [i] )
    : ( Vec i ) y ( vec_new [i] )
    : ( Vec i ) o ( vec_new [i] )
    : ~ i k 0
    ~ < k 12 { ( vec_push [i] x k ) ( vec_push [i] o 0 ) = k + k 1 }
    = k 0
    ~ < k 4 { ( vec_push [i] y * k 10 ) = k + k 1 }
    ( blend x y o 4 3 )
    ( nurl_println ( nurl_str_int ( vec_at [i] o 11 ) ) )
    ( nurl_println ( nurl_str_int ( count_byte ( string_from `hello` ) 108 ) ) )
    : ( Vec i ) f ( vec_new [i] )
    ( vec_push [i] f 0 )
    ( fill f 4 )
    ( nurl_println ( nurl_str_int ( vec_len [i] f ) ) )
    // a field moved out through `inout` and given an empty Vec again:
    // `dot`'s body is handed its block and reads the empty Vec that
    // `vlen`, which keeps the handle, reads
    : ~ Holder z @ Holder { ( vec_clone [i] b ) }
    ( nurl_println ( nurl_str_int ( take z ) ) )
    ( nurl_println ( nurl_str_int ( dot . z v . z v ) ) )
    ( nurl_println ( nurl_str_int ( vlen . z v ) ) )
    ( nurl_println ( nurl_str_int ( weigh a b ) ) )
    // the looping controls of the inout, --keep and closure exclusions
    : ~ ( Vec i ) w ( vec_clone [i] a )
    ( nurl_println ( nurl_str_int ( inout_sum w ) ) )
    ( nurl_println ( nurl_str_int ( kept_sum a ) ) )
    ( nurl_println ( nurl_str_int ( apply \ ( Vec i ) q → i {
        : ~ i s 0
        : ~ i k 0
        ~ < k ( vec_len [i] q ) { = s + s ( vec_at [i] q k ) = k + k 1 }
        ^ s
    } a ) ) )
    ^ 0
}
