// inout_slice_given_a_borrowed_slice_of_owning_elements_runs_clean: `@ setq inout [String p [String q → v { = p q }`: the caller's slot is given a copy of q, its elements too, and its old slice is released
// Stored as it came, the slot shared q's Strings with their owner (heap-use-after-free, agora #545); then it was refused, until an owned slice was a value that copies as a Vec does.
// map: §2.4 | A2 | runs-clean | - | agora #545, AGORA-1512: an inout slice of elements that own values given a slice it does not own
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk → [i { ^ [i | 1 2] }

@ sum [i a → i { : ~ i t 0 ~ x a { = t + t x } ^ t }

: Box { [i v }

: Holder { [i v i n }

: Outer { Box b i k }

@ setq inout [String p [String q → v { = p q }

@ main → i {
    : ~ [String d [String | ( string_from `old element long enough for a heap buffer` )]
    : [String q [String | ( string_from `q element long enough for a heap buffer` )]
    ( setq d q )
    ^ 0
}
