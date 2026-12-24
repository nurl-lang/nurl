// A function that gives a field of its `inout` parameter a new value leaves
// the caller's binding registered: a panic after the call runs its
// destructor and releases what it holds (AGORA-1706). The function ended the
// caller's registration, and the value leaked.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: Page { ( Vec u ) data i n }
: Rows { String name Page page i n }

% Drop Rows { @ drop Rows r → v { ( nurl_print `drop ` ) ( nurl_print_int . . r page n ) ( nurl_print ` ` ) } }

@ page i n → Page { ^ @ Page { ( vec_with_cap [u] 50 ) n } }

@ rows → Rows { ^ @ Rows { ( string_from `a name long enough to be on the heap` ) ( page 1 ) 0 } }

@ fetch i x → !Page i { ? > x 100 { ^ @ !Page i { F 1 } } {} ^ @ !Page i { T ( page 2 ) } }

@ stop i x → v { ? > x 0 { ( nurl_panic `stop` ) } {} }

@ set inout Rows r → v { = . r page ( page 2 ) }

@ next inout Rows r → !b i { ?? ( fetch . r n ) { T p → { = . r page p } F e → { ^ @ !b i { F e } } } ^ @ !b i { T T } }

@ through inout Rows r → v { ( set r ) }

@ whole inout Rows r → v { = r ( rows ) }
// The panic comes while the parameter is being used.
@ within inout Rows r i x → v { ( set r ) ( stop x ) ( set r ) }

@ eat sink Rows r → v { ( nurl_print `eat ` ) }
// Hands the caller's value on, on one path.
@ some inout Rows r i give i x → v {
    ? != give 0 { ( eat r ) } {}
    ( stop x )
}

@ run i how → v {
    ?? how {
        0 → { : ~ Rows r ( rows ) ( set r ) ( stop 1 ) }
        1 → { : ~ Rows r ( rows ) ?? ( next r ) { T _ → {} F _ → {} } ( stop 1 ) }
        2 → { : ~ Rows r ( rows ) ( through r ) ( through r ) ( stop 1 ) }
        3 → { : ~ Rows r ( rows ) ( whole r ) ( stop 1 ) }
        4 → { : ~ Rows r ( rows ) ( within r 1 ) }
        5 → { : ~ Rows r ( rows ) ( within r 0 ) ( stop 1 ) }
        6 → { : ~ Rows r ( rows ) ( some r 1 1 ) }
        7 → { : ~ Rows r ( rows ) ( some r 0 1 ) }
        8 → { : ~ Rows r ( rows ) ( some r 1 0 ) ( stop 1 ) }
        9 → { : ~ Rows r ( rows ) ( some r 0 0 ) ( stop 1 ) }
        _ → { : ~ Rows r ( rows ) ( set r ) ( within r 0 ) }
    }
}

@ main → i {
    : ~ i how 0
    ~ < how 11 {
        ( nurl_print_int how ) ( nurl_print `: ` )
        : i k how
        ?? ( recover \ → v { ( run k ) } ) { T _ → { ( nurl_print `ends` ) } F _ → { ( nurl_print `stopped` ) } }
        ( nurl_print `\n` )
        = how + how 1
    }
    ^ 0
}
