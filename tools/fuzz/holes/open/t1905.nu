$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ? == . h n 1 { ( nurl_panic `in the destructor` ) } {} } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ copy H h → String { ^ ( string_from ( string_data . h t ) ) }

@ main → i {
    : ~ i r 0
    ?? ( recover \ → v {
        : String s ( copy ( mk 1 ) )
        = r ( string_len s )
    } ) { T u → {} F e → {} }
    ^ r
}
