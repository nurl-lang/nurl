: ~ i SEED 7
: ~ b SEEN F
: ~ f SCALE 1.5

@ step i n → i { ^ + * n 31 1 }

@ next → i {
    = SEED & ( step SEED ) 1023
    ^ SEED
}

@ main → i {
    = SEEN T
    = SCALE * SCALE 2.0
    : ~ i k 0
    ~ < k 3 {
        = SEED + SEED k
        = k + k 1
    }
    : i a ( next )
    ? SEEN { ^ % + a ( next ) 7 } {}
    ^ 0
}
