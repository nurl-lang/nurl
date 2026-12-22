$ `stdlib/core/string.nu`

@ mk s x → ?String { ^ @ ?String { T ( string_from x ) } }

@ f b c → v {
    : ?String x ( mk `x long string on the heap` )
    : ?String y ( mk `y long string on the heap` )
    : ~ ? String keep ( mk `k long string on the heap` )
    = keep ? c x y
}

@ main → i { ( f T ) ( f F ) ^ 0 }
