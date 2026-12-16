// (AGORA-1187) A slice literal of structs of numbers, looped over: its
// binding an owned buffer of pairs (`.vec (.prod .int .int)`), each element
// a struct literal pushed in order, the loop's element lent through a view
// of it (`.sat`); a slice literal of numbers looped over too.

: Point { i x i y }

@ norm1 Point p → i { ^ + . p x . p y }

// the first point past `limit`, leaving the loop early
@ first_far i limit → i {
    : [Point ps [Point |
    @ Point { 1 2 }
    @ Point { 3 4 }
    @ Point { 5 6 }
    ]
    ~ p ps {
        : i d ( norm1 p )
        ? > d limit { ^ d } {}
    }
    ^ -1
}

@ total → i {
    : [i xs [i | 4 5 6]
    : ~ i s 0
    ~ x xs { = s + s x }
    ^ s
}

@ main → i {
    ( nurl_println_int ( first_far 5 ) )
    ( nurl_println_int ( total ) )
    ^ 0
}
