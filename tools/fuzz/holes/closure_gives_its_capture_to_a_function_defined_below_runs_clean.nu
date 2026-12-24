// closure_gives_its_capture_to_a_function_defined_below_runs_clean: `: g \ → i { : i n ( hand z ) … }`, `hand` below it and handing its parameter to a `sink`
// Whether `hand` takes `z` over is known when it is compiled. `z`, a lend of a Vec's element, took a copy where `g` is made, and what took it next copied it again: the first copy leaked.
// map: §7.5 | A1 | runs-clean | - | AGORA-1507: the binding's flag says whose its value is, also where the callee is not compiled yet
// check: default-build (a stop at run time is an exit of 134)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: B { String t i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink String a → i { ^ ( string_len a ) }

@ into_a_literal ( Vec String ) v b c → i {
    : ~ String z ( vec_at [String] v 0 )
    ? c {
        : ( @ i ) g \ → i { : i n ( hand z ) = z ( mk 3 ) ^ n }
        ( nurl_println_int ( g ) )
    } {}
    : B b @ B { z 1 }
    ^ ( string_len . b t )
}

@ into_a_vec ( Vec String ) v b c → i {
    : ~ String z ( vec_at [String] v 0 )
    : ( @ i ) g \ → i { : i n ( hand z ) = z ( mk 3 ) ^ n }
    ? c { ( nurl_println_int ( g ) ) } {}
    : ( Vec String ) w ( vec_new [String] )
    ( vec_push [String] w z )
    ^ ( vec_len [String] w )
}

@ hand String a → i { ^ ( eat a ) }

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( mk 1 ) )
    ( nurl_println_int ( into_a_literal v T ) )
    ( nurl_println_int ( into_a_literal v F ) )
    ( nurl_println_int ( into_a_vec v T ) )
    ( nurl_println_int ( into_a_vec v F ) )
    ^ 0
}
