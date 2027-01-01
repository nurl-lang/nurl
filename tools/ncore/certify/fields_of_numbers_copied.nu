// AGORA-2252: a field of plain numbers given a name, a number, an enum of bare
// variants or a struct of numbers, is a copy: the name outlives a change of the
// struct.
$ `stdlib/core/string.nu`

: | Mode { Fast Slow }

: Point { i x i y }

: Config { String name Mode mode Point at i n }

@ weight Config c → i {
    : Mode m . c mode
    : Point p . c at
    ^ + ?? m { Fast → 0 Slow → 1 } + . p x . p y
}

@ main → i {
    : ~ Config c @ Config { ( string_from `a` ) @ Mode { Slow } @ Point { 1 2 } 3 }
    : i w ( weight c )
    : Point p . c at
    : Mode m . c mode
    = c @ Config { ( string_from `b` ) @ Mode { Fast } @ Point { 0 0 } 0 }
    ^ ? == + w + . p y ?? m { Fast → 0 Slow → 1 } 7 0 1
}
