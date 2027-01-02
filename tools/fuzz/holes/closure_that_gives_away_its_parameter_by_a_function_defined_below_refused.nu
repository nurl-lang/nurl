// closure_that_gives_away_its_parameter_by_a_function_defined_below_refused: a closure hands its parameter to a function that takes it over, defined further down
// The function released the value, and so did the one who called the closure
// map: §7.6 | A2 | rejected | - | AGORA-2274: a closure reads its parameters, and what it gives away has to be its own
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: H { i n String s }

% Drop H { @ drop H h → v {} }

@ mk i n → H { ^ @ H { n ( string_from `a text that is long enough` ) } }

@ see [A] A x → i { ^ 1 }

: U { H h i z }

% Drop U { @ drop U u → v {} }

@ main → i {
    : ( @ i H ) g \ H x → i { ^ ( take x ) }
    : H l ( mk 5 )
    ( nurl_println_int ( g l ) )
    ^ 0
}

@ take H x → i { ^ ( eat x ) }

@ eat sink H x → i { ^ . x n }
