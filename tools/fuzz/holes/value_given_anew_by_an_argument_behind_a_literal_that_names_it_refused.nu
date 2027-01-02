// value_given_anew_by_an_argument_behind_a_literal_that_names_it_refused: a literal argument names a value, and a later argument of the call assigns it
// The assignment released the value, and the call read it in the literal
// map: §7.6 | A2 | rejected | - | AGORA-2274: a name keeps its value while a literal of the same call waits with it
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: P { String a i n }

: O { P p i z }

@ see P x i z → i { ^ + z ( string_len . x a ) }

@ seeo O x i z → i { ^ + z ( string_len . . x p a ) }

@ text → String { ^ ( string_from `a text that is long enough` ) }

@ main → i {
    : ~ String l ( text )
    : ~ i k 1
    ( nurl_println_int ( see @ P { l 2 } { = l ( text ) 1 } ) )
    ^ 0
}
