// (AGORA-1573) A slice of numbers owned by what holds it, all the way: a
// call hands one back, a binding is given a new one, a choice hands over
// one of two, and a `sink` parameter takes the last. Each buffer is freed
// once, where its owner ends.
@ up_to i n → [i { ^ [i | 1 2 n] }

@ pick b wide → [i {
    : [i short [i | 1 2]
    ^ ? wide [i | 3 4 5 6] short
}

@ sum [i xs → i {
    : ~ i t 0
    ~ x xs { = t + t x }
    ^ t
}

@ last sink [i xs → i {
    : i k - . xs length 1
    ^ . xs k
}

@ main → i {
    : ~ [i r ( up_to 3 )
    : i a ( sum r )
    = r ( pick F )
    : i b + ( sum r ) . r 0
    ( nurl_println_int . r length )
    = r ( pick T )
    ^ - + + a b ( last r ) 16
}
