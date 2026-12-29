// (AGORA-1972) An environment that owns two captures of one type, each under a flag of its
// own: a struct with a `% Drop` the program wrote, which has no copy, given away by the
// body, which may panic where `main` catches it. selftest.sh has the destructor release each
// under the flag of the other, or keep the second in no journal while the first goes.
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print ( nurl_str_int . h n ) ) ? > . h n 9 { ( panic `ten` ) } {} } }

@ mk i n → H { ^ @ H { n ( string_from `a text` ) } }

@ eat sink H x → i { ^ . x n }

@ run ( @ i ) f → i { ^ ( f ) }

@ pair → i {
    : H a ( mk 1 )
    : H b ( mk 2 )
    : ( @ i ) f \ → i { ^ + ( eat a ) ( eat b ) }
    ^ ( run f )
}

@ main → i {
    : ~ i n 0
    : !v PanicInfo r ( recover \ → v { = n ( pair ) } )
    ^ ?? r { T _ → - n 3 F _ → 1 }
}
