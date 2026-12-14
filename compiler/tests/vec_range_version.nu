// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// vec_range_version.nu — loops whose Vec accesses run unchecked in a copy
// of the loop, entered only when every index the loop can form is inside
// its Vec (AGORA-1182), and loops that keep their checks: an index read
// from another Vec, a counter that steps by 2, a guard that fails (the
// bound is past the end) and the loop as it was runs. vec_range_version_ir.sh
// checks which loops are copied, and that a loop that shrinks its Vec
// still stops at the first index past the new end.
// A row-major column — the counter times a stride, plus an offset — is
// copied too, its guard testing the column's first and last index
// (AGORA-1198).
// Prints 1000, 45, 3, -1, 190, 20, 21, 480, 4 and -1.

$ `stdlib/core/vec.nu`

// the counter plus an offset fixed for the loop (row * w + c): copied
@ fill ( Vec i ) px i w i row i c → v {
    : ~ i x 0
    ~ < x w {
        ( vec_put [i] px + * row w x + c x )
        = x + x 1
    }
}

// an offset below the counter (x - 1, x from 1): copied
@ sum_prev ( Vec i ) v i n → i {
    : ~ i s 0
    : ~ i x 1
    : i m + n 1
    ~ < x m {
        = s + s ( vec_at [i] v - x 1 )
        = x + x 1
    }
    ^ s
}

// the bound may be past the end: then the copy is not entered, and the
// loop as it was returns before its index leaves the Vec
@ first_at_least ( Vec i ) v i n i t → i {
    : ~ i x 0
    ~ < x n {
        ? >= ( vec_at [i] v x ) t { ^ x } {}
        = x + x 1
    }
    ^ -1
}

// an index read from another Vec: that access keeps its check, the one
// reading the index list goes unchecked in the copy
@ gather ( Vec i ) lut ( Vec i ) idx i n → i {
    : ~ i s 0
    : ~ i x 0
    ~ < x n {
        = s + s ( vec_at [i] lut ( vec_at [i] idx x ) )
        = x + x 1
    }
    ^ s
}

// the counter times a stride plus an offset (y * w + x): copied, the
// guard testing the first and the last index of the column
@ col_sum ( Vec i ) v i w i h i x → i {
    : ~ i s 0
    : ~ i y 0
    ~ < y h {
        = s + s ( vec_at [i] v + * y w x )
        = y + y 1
    }
    ^ s
}

// the column may run past the end: then the copy is not entered, and the
// loop as it was returns before its index leaves the Vec
@ col_find ( Vec i ) v i w i h i x i t → i {
    : ~ i y 0
    ~ < y h {
        ? >= ( vec_at [i] v + x * w y ) t { ^ y } {}
        = y + y 1
    }
    ^ -1
}

// a counter that steps by 2: not copied
@ every_other ( Vec i ) v → i {
    : ~ i s 0
    : ~ i x 0
    ~ < x ( vec_len [i] v ) {
        = s + s ( vec_at [i] v x )
        = x + x 2
    }
    ^ s
}

@ main → i {
    : ( Vec i ) px ( vec_zeroed [i] 100 )
    : ~ i r 0
    ~ < r 10 { ( fill px 10 r + r 1 ) = r + r 1 }
    : ~ i t 0
    = r 0
    ~ < r 100 { = t + t ( vec_at [i] px r ) = r + r 1 }
    ( nurl_println ( nurl_str_int t ) )
    : ( Vec i ) v ( vec_new [i] )
    = r 0
    ~ < r 10 { ( vec_push [i] v r ) = r + r 1 }
    ( nurl_println ( nurl_str_int ( sum_prev v 10 ) ) )
    ( nurl_println ( nurl_str_int ( first_at_least v 1000 3 ) ) )
    ( nurl_println ( nurl_str_int ( first_at_least v 10 50 ) ) )
    : ( Vec i ) idx ( vec_new [i] )
    ( vec_push [i] idx 9 ) ( vec_push [i] idx 9 ) ( vec_push [i] idx 1 )
    ( nurl_println ( nurl_str_int * 10 ( gather v idx 3 ) ) )
    ( nurl_println ( nurl_str_int ( every_other v ) ) )
    ( nurl_println ( nurl_str_int + ( vec_at [i] px 99 ) 2 ) )
    : ( Vec i ) g ( vec_new [i] )
    = r 0
    ~ < r 100 { ( vec_push [i] g r ) = r + r 1 }
    ( nurl_println ( nurl_str_int ( col_sum g 10 10 3 ) ) )
    ( nurl_println ( nurl_str_int ( col_find g 10 1000 3 43 ) ) )
    ( nurl_println ( nurl_str_int ( col_find g 10 10 3 1000 ) ) )
    ^ 0
}
