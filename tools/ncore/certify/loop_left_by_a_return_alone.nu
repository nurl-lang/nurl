// A function that ends in a loop nothing leaves but its `^` (AGORA-2168): the
// result a number, a `Vec`, an option of one, text of its argument; under an
// `if`; with a `break` out of an inner loop. A `break` out of the last loop
// itself comes to the function's end.
$ `stdlib/core/vec.nu`

@ first_over i n i m → i {
    : ~ i k n
    ~ T {
        ? > k m { ^ k } {}
        = k + k 1
    }
}

@ filled i n → ( Vec i ) {
    : ~ i k n
    ~ T {
        : ( Vec i ) v ( vec_new [i] )
        ( vec_push [i] v k )
        ? > k 3 { ^ v } {}
        = k + k 1
    }
}

@ in_an_arm i n → i {
    ? > n 5 { ^ n } {
        : ~ i k n
        ~ T { ? > k 5 { ^ k } { = k + k 1 } }
    }
}

@ inner_break i n → i {
    : ~ i k n
    ~ T {
        ~ T { ? > k 5 { break } {} = k + k 1 }
        ? > k 7 { ^ k } {}
        = k + k 1
    }
}

@ with_a_break i n → i {
    : ~ i k n
    ~ T {
        ? > k 5 { break } {}
        = k + k 1
    }
    ^ k
}

@ main → i {
    : i a + ( first_over 1 4 ) ( vec_len [i] ( filled 1 ) )
    ^ - + + + a ( in_an_arm 2 ) ( inner_break 1 ) ( with_a_break 0 ) 26
}
