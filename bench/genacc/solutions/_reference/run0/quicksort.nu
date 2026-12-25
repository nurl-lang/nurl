// quicksort — sort 5000 LCG-generated ints in place, print a
// position-weighted checksum (sum of (k+1)*a[k]) that only comes out
// right if the array is actually sorted. Recursion + array mutation.
$ `stdlib/core/vec.nu`

@ swap ( Vec i ) a i p i q → v {
    : i t ( vec_at [i] a p )
    ( vec_set [i] a p ( vec_at [i] a q ) )
    ( vec_set [i] a q t )
}

@ qsort ( Vec i ) a i lo i hi → v {
    ? < lo hi {
        : i pivot ( vec_at [i] a hi )
        : ~ i st lo
        : ~ i j lo
        ~ < j hi {
            ? < ( vec_at [i] a j ) pivot { ( swap a st j ) = st + st 1 } {}
            = j + j 1
        }
        ( swap a st hi )
        ( qsort a lo - st 1 )
        ( qsort a + st 1 hi )
    } {}
}

@ main → i {
    : i N 5000
    : ( Vec i ) a ( vec_new [i] )
    : ~ i x 1
    : ~ i i 0
    ~ < i N {
        = x % + * x 1103515245 12345 1048576
        ( vec_push [i] a x )
        = i + i 1
    }
    ( qsort a 0 - N 1 )
    : ~ i sum 0
    : ~ i k 0
    ~ < k N {
        = sum + sum * + k 1 ( vec_at [i] a k )
        = k + k 1
    }
    ( nurl_println_int sum )
    ^ 0
}
