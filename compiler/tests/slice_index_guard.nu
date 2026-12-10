// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// slice_index_guard.nu — a slice element read `. s k` and write
// `= . s k v` with a runtime index check the index against the slice's
// length (AGORA-1189). slice_index_guard_ir.sh reads this program's IR: a
// loop bounded by the slice's own length (total, scale) keeps no check at
// -O2, an index from elsewhere (pick, put_at) keeps its one. Out-of-range
// indexes panic: slice_index_out_of_bounds_panics.nu.
$ `stdlib/core/vec.nu`

@ total [i xs → i {
    : ~ i k 0
    : ~ i s 0
    ~ < k . xs length { = s + s . xs k = k + k 1 }
    ^ s
}

@ scale [i xs i f → v {
    : ~ i k 0
    ~ < k . xs length { = . xs k * f . xs k = k + k 1 }
}

@ pick [i xs i k → i { ^ . xs k }

@ put_at [i xs i k i v → v { = . xs k v }

@ main → i {
    : [i seed [i | 3 4 5 6 7 8 9 10]
    ( nurl_println_int ( total seed ) )
    ( scale seed 3 )
    ( nurl_println_int ( total seed ) )
    ( put_at seed 7 100 )
    ( nurl_println_int ( pick seed 7 ) )
    // (the Vec's own index panic is declared beside the slice's: one
    // declaration in the module)
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v ( pick seed 0 ) )
    ( nurl_println_int ( vec_at [i] v 0 ) )
    ^ 0
}
