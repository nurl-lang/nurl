// quicksort — sort 5000 LCG-generated ints in place, print a
// position-weighted checksum (sum of (k+1)*a[k]) that only comes out
// right if the array is actually sorted. Recursion + array mutation.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ swap ( Slice i ) a i p i q → v {
    : i t ( slice_at [i] a p )
    ( slice_put [i] a p ( slice_at [i] a q ) )
    ( slice_put [i] a q t )
}

// Sorts the whole view; each half is a window of it, checked once.
@ qsort ( Slice i ) a → v {
    : i hi - ( slice_len [i] a ) 1
    ? > hi 0 {
        : i pivot ( slice_at [i] a hi )
        : ~ i st 0
        : ~ i j 0
        ~ < j hi {
            ? < ( slice_at [i] a j ) pivot { ( swap a st j ) = st + st 1 } {}
            = j + j 1
        }
        ( swap a st hi )
        ( qsort ( slice_prefix [i] a st ) )
        ( qsort ( slice_window [i] a + st 1 - hi st ) )
    } {}
}

@ main → i {
    : i N 5000
    : ( Vec i ) a__vec ( vec_zeroed [i] N )
    : ( Slice i ) a ( slice_prefix [i] ( slice_from_vec [i] a__vec ) N )
    : ~ i x 1
    : ~ i i 0
    ~ < i N {
        = x % + * x 1103515245 12345 1048576
        ( slice_put [i] a i x )
        = i + i 1
    }
    ( qsort a )
    : ~ i sum 0
    : ~ i k 0
    ~ < k N {
        = sum + sum * + k 1 ( slice_at [i] a k )
        = k + k 1
    }
    ( nurl_println_int sum )
    ^ 0
}
