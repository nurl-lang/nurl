// (AGORA-2107, AGORA-2051) A program with helpers of nurlc's that their callers know by name:
// copies made under a condition, of a struct with a closure in it, of a `Vec` of options; the
// copy of an environment with a `String` and a closure in it, one that is given away among them;
// raw text handed over or kept. break_helpers.py breaks each in turn.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: Job { ( @ i i ) run String name }

@ job s name i by → Job { ^ @ Job { \ i x → i { ^ + x by } ( string_from name ) } }

@ either b c Job a Job z → Job { ^ ? c a z }

@ both sink String s sink ( @ i i ) f → ( @ i i ) { ^ \ i x → i { ^ ( f + x ( string_len s ) ) } }

@ twice ( @ i i ) f → ( @ i i ) { ^ \ i x → i { ^ ( f ( f x ) ) } }

: Hold { ( Vec ? String ) names ( @ i i ) f }

@ dup Hold h → Hold { ^ ( mem_dup h ) }

@ text i n → s { ^ ? > n 0 ( nurl_str_cat `a` `b` ) `c` }

@ main → i {
    : Job a ( job `one` 1 )
    : Job z ( job `two` 2 )
    : Job e ( either T a z )
    : ( Vec ? String ) names ( vec_new [? String] )
    ( vec_push [? String] names @ ?String { T ( string_from `n` ) } )
    : Hold h @ Hold { names ( twice ( both ( string_from `xy` ) \ i x → i { ^ * x 2 } ) ) }
    ?? ( recover \ → v {
        : Hold g ( dup h )
        : ( @ i i ) f . g f
        ( nurl_println_int + ( f 1 ) ( string_len . e name ) )
        ( nurl_println ( text 1 ) )
    } ) { T u → {} F p → {} }
    ^ 0
}
