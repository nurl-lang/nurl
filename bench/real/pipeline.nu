// pipeline — iterators, closures and the Vec combinators over records.
$ `stdlib/core/vec.nu`
$ `stdlib/std/iter.nu`

: Sale { i store i units f price }

@ main → i {
    : ~ i total 0
    : ~ i round 0
    ~ < round 20 {
        : i seed + round 3
        : ( @ ?i i ) evens ( iter_filter [i] ( iter_range 0 200000 ) \ i n → b { ^ == 0 % + n seed 3 } )
        : ( @ ?i i ) squares ( iter_map [i i] evens \ i n → i { ^ % * n n 1000 } )
        = total + total ( iter_sum_i ( iter_take [i] squares 50000 ) )
        = round + round 1
    }
    : ( Vec Sale ) sales ( vec_map [i Sale] ( range 0 500000 ) \ i n → Sale { ^ @ Sale { % n 50 + 1 % * n 7 11 + 0.5 # f % n 400 } } )
    : ~ f revenue 0.0
    = round 0
    ~ < round 10 {
        : i want round
        : ( Vec Sale ) mine ( vec_filter [Sale] sales \ Sale t → b { ^ == % . t store 10 want } )
        : ( Vec f ) worth ( vec_map [Sale f] mine \ Sale t → f { ^ * # f . t units . t price } )
        = revenue + revenue ( vec_fold [f f] worth 0.0 \ f a f b → f { ^ + a b } )
        = round + round 1
    }
    ( nurl_print_int total ) ( nurl_print ` ` ) ( nurl_println_int # i revenue )
    ^ 0
}
