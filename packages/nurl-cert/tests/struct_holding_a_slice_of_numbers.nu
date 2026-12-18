// A struct holding a slice of numbers (enigma's shape, AGORA-1187): its
// literal is given a slice literal's binding, which nurlc copies in
// (__nurl_clone_sl), so the struct owns a buffer of its own, released with
// it, and the binding keeps its own (A2's `.vec .int` field). The struct
// is read by a nested field, by its slice's length, and by its slice
// handed whole to a function that reads it as a view; a result is matched
// by `T` and `_`, the `_` arm the error's. Every function proved.

: O { i lo i hi }
: P { O range [i xs }

@ total [i src → i {
    : i n . src length
    : ~ i s 0
    : ~ i k 0
    ~ < k n {
        : i v . src k
        = s + s v
        = k + k 1
    }
    ^ s
}

@ pick P p i v → i {
    ^ ? > . . p range lo v
    . . p range hi
    . . p xs length
}

@ checked i a → !i i {
    ? > a 3 { ^ @ !i i { T a } } {}
    ^ @ !i i { F 0 }
}

@ main → i {
    : [i s [i | 2 3 5 7 11]
    : P p @ P { @ O { 8 4 } s }
    : i n ( pick p 3 )
    : i t ( total . p xs )
    : !i i r ( checked + n t )
    : i k ?? r {
        T v → v
        _ → 0
    }
    ( nurl_println_int k )
    ^ 0
}
