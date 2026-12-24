// struct_a_closure_builds_a_literal_of_is_the_binding_s_own_runs_clean: a closure that holds a `: ~` struct by pointer and builds a struct, an option, an enum and a nested literal over it, run twice, and the binding read in the closure and after it
// Closed (AGORA-1507): the literal's field is a copy, as a slice literal's element and a call's literal argument were: the closure may run again, and its frame goes on with the binding.
// main 949df9abd: the literal took the value, the binding's flag was cleared, and the read after the closure ran used the released value.
// map: §7.5 | A1 | runs-clean | - | AGORA-1507: a capture by pointer stored into a literal inside the closure
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`

: P { String s i n }
: W { P f i n }
: N { W w i n }
: | E { One P Two }

@ mk i k → P { ^ @ P { ( string_from `a text long enough for the heap` ) k } }

@ rd P a → i { ^ ( string_len . a s ) }

@ main → i {
    : ~ P z ( mk 3 )
    : ( @ i ) g \ → i { : W w @ W { z 1 } ^ + . w n ( rd z ) }
    : ( @ i ) o \ → i { : ?P w @ ?P { T z } ^ ?? w { T p → ( rd p ) F → 0 } }
    : ( @ i ) e \ → i { : E w @ E { One z } ^ ?? w { One p → ( rd p ) Two → 0 } }
    : ( @ i ) n \ → i { : N w @ N { @ W { z 1 } 2 } ^ + . w n ( rd . . w w f ) }
    : ~ i t 0
    = t + + t ( g ) ( g )
    = t + + t ( o ) ( o )
    = t + + t ( e ) ( e )
    = t + + t ( n ) ( n )
    = . z n 4
    ( nurl_println_int + t ( rd z ) )
    ^ 0
}
