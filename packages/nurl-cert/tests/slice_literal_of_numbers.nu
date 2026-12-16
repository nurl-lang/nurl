// (AGORA-1187) A slice literal of numbers: nurlc allocates its buffer and
// its binding owns it, released where the binding's scope ends, on every
// way out (A2's owned `.vec .int`, each element pushed, an element read
// `.at`, bounds-checked as nurlc checks it).

// the first element past `limit`, read in a loop that may leave early
@ first_above i limit → i {
    : [i xs [i | 3 1 4 1 5 9 2 6]
    : ~ i k 0
    ~ < k 8 {
        : i x . xs k
        ? > x limit { ^ x } {}
        = k + k 1
    }
    ^ -1
}

// a literal made on each pass of a loop, read in pairs
@ pair_sum i n → i {
    : ~ i s 0
    : ~ i k 0
    ~ < k n {
        : [i ps [i | 10 20 30 40]
        : i j % k 2
        : i j2 + j 2
        : i a . ps j
        : i b . ps j2
        = s + s + a b
        = k + k 1
    }
    ^ s
}

@ main → i {
    ( nurl_println_int ( first_above 4 ) )
    ( nurl_println_int ( pair_sum 3 ) )
    ^ 0
}
