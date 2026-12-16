// (AGORA-1187) `vec_with_cap` of numbers, a proved row (B.vec_with_cap_refines):
// an empty Vec grown at once to hold `n`, or the size check's panic. Filled,
// read, handed on; a capacity read from a variable and one a literal.

$ `stdlib/core/vec.nu`

@ squares i n → ( Vec i ) {
    : ~ ( Vec i ) v ( vec_with_cap [i] n )
    : ~ i k 0
    ~ < k n {
        ( vec_push [i] v * k k )
        = k + k 1
    }
    ^ v
}

@ main → i {
    : ( Vec i ) s ( squares 4 )
    : ~ ( Vec i ) w ( vec_with_cap [i] 2 )
    ( vec_push [i] w ( vec_at [i] s 3 ) )
    ^ - ( vec_at [i] w 0 ) 9
}
