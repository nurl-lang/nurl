// slice_length_read_after_a_call_borrowed_the_slice_runs_clean: a slice's length read before a `sink` parameter takes it, after a call that borrows it, of a slice in a field, and in a loop's condition.
// map: §2.1 | A2 | runs-clean | - | AGORA-1587: a slice's length while the slice is its owner's
@ last sink [i xs → i { ^ . xs 0 }

@ first [i xs → i { ^ . xs 0 }

: B { [i xs i n }

@ main → i {
    : [i a [i | 1 2 3]
    : B b @ B { [i | 4 5] 1 }
    : ~ i n ( first a )
    : ~ i k 0
    ~ < k . a length { = n + n . a k = k + k 1 }
    = n + n . . b xs length
    : i len . a length
    ( nurl_println_int + + n len ( last a ) )
    ^ 0
}
