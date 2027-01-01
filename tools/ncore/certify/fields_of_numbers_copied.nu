// AGORA-2252: a field of plain numbers given a name, a number, an enum of bare
// variants or a struct of numbers, is a copy: the name outlives a change of the
// struct, and a number out of a Vec's element outlives the element.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: | Mode { Fast Slow }

: Point { i x i y }

: Config { String name Mode mode Point at i n }

@ weight Config c → i {
    : Mode m . c mode
    : Point p . c at
    ^ + ?? m { Fast → 0 Slow → 1 } + . p x . p y
}

@ tall ( Vec Point ) ps i k → i {
    : i h . ( vec_at [Point] ps k ) y
    : ~ i n 0
    ~ < n h { = n + n 1 }
    ^ + n h
}

// (the copies outlive the temporary, and do not stand in the way of a change
// of the field beside them)
@ shifted → i {
    : Point p . ( made 3 ) at
    : Mode m . ( made 4 ) mode
    ^ + . p x ?? m { Fast → 0 Slow → 1 }
}

@ made i k → Config { ^ @ Config { ( string_from `m` ) @ Mode { Fast } @ Point { k 1 } k } }

@ renamed Config c → i {
    : Point p . c at
    : String n . c name
    ( string_push_str n `bc` )
    ^ + . p x ( string_len n )
}

@ main → i {
    : ~ Config c @ Config { ( string_from `a` ) @ Mode { Slow } @ Point { 1 2 } 3 }
    : i w ( weight c )
    : Point p . c at
    : Mode m . c mode
    = c @ Config { ( string_from `b` ) @ Mode { Fast } @ Point { 0 0 } 0 }
    : ( Vec Point ) ps ( vec_new [Point] )
    ( vec_push [Point] ps @ Point { 1 2 } )
    ? != ( tall ps 0 ) 4 { ^ 2 } {}
    ? != + ( shifted ) ( renamed ( made 2 ) ) 8 { ^ 3 } {}
    ^ ? == + w + . p y ?? m { Fast → 0 Slow → 1 } 7 0 1
}
