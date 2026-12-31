// Test: a field read out of what a call made there, where the field views another field
// of it: what it was read out of stays whole until the last use of the field is over,
// in an argument, a loop, a match, a method's object, a condition and a panic.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: Mark { i n }

% Drop Mark { @ drop Mark m → v { ( nurl_print ` ~` ) ( nurl_print_int . m n ) } }

@ words i n → String { : ~ String s ( string_from `a text of its own, number ` ) ( string_push_int s n ) ^ s }

: Line { s v String text Mark m }

@ mk i n → Line { : String t ( words n ) : s v ( string_data t ) ^ @ Line { v t @ Mark { n } } }

: Lines { ( Vec s ) all String text Mark m }

@ lines i n → Lines {
    : String t ( words n )
    : ( Vec s ) a ( vec_new [s] )
    ( vec_push [s] a ( string_data t ) )
    ^ @ Lines { a t @ Mark { n } }
}

: Asked { ( @ i i ) f String text Mark m }

@ asked i n → Asked { : String t ( words n ) : s v ( string_data t ) ^ @ Asked { \ i x → i { ^ + x ( nurl_str_len v ) } t @ Mark { n } } }

: Part { s v i k }

: Held { Part p String text Mark m }

@ held i n → Held { : String t ( words n ) : Part p @ Part { ( string_data t ) n } ^ @ Held { p t @ Mark { n } } }

: Outer { Lines l i n }

@ outer i n → Outer { ^ @ Outer { ( lines n ) n } }

@ say s x → v { ( nurl_print ` ` ) ( nurl_print x ) }

@ ask ( @ i i ) f → i { ^ ( f 1 ) }

@ line s what → v { ( nurl_println `` ) ( nurl_print what ) ( nurl_print `:` ) }

@ an_argument → v { ( say . ( mk 1 ) v ) }

@ two_of_them → v { ( say . ( mk 1 ) v ) ( say . ( mk 2 ) v ) }

@ one_of_two i k → v { ( say . ? > k 1 ( mk 1 ) ( mk 2 ) v ) }

@ an_element → v { ( say ( vec_at [s] . ( lines 1 ) all 0 ) ) }

@ a_loop → v { ~ x . ( lines 1 ) all { ( say x ) } }

@ a_field_of_a_field → v { ~ x . . ( outer 1 ) l all { ( say x ) } }

@ a_match → v { ?? ( vec_get [s] . ( lines 1 ) all 0 ) { T x → { ( say x ) } F → {} } }

@ a_closure → v { ( nurl_print ` ` ) ( nurl_print_int ( ask . ( asked 1 ) f ) ) }

@ a_struct → v { ( say . . ( held 1 ) p v ) }

@ a_name → v { : s x . ( mk 1 ) v ( say x ) }

@ a_condition → v { : ~ i k 0 ~ && < k 2 != 0 ( nurl_str_len . ( mk k ) v ) { = k + k 1 } }

@ rounds → v { : ~ i k 0 ~ < k 3 { ( say . ( mk k ) v ) ? == k 1 { ^ v } {} = k + k 1 } }

@ kept → v { : ~ s x `none` : ~ i k 0 ~ < k 2 { ( say x ) = x . ( mk k ) v = k + k 1 } ( say x ) }

@ a_panic → v {
    : !v PanicInfo r ( recover \ → v { ( say . ( mk 1 ) v ) ( nurl_panic `stop` ) } )
    ?? r { T _ → {} F _ → { ( nurl_print ` recovered` ) } }
}

@ main → i {
    ( line `an argument` ) ( an_argument )
    ( line `two of them` ) ( two_of_them )
    ( line `one of two` ) ( one_of_two 1 ) ( one_of_two 2 )
    ( line `an element` ) ( an_element )
    ( line `a loop` ) ( a_loop )
    ( line `a field of a field` ) ( a_field_of_a_field )
    ( line `a match` ) ( a_match )
    ( line `a closure` ) ( a_closure )
    ( line `a struct` ) ( a_struct )
    ( line `a name` ) ( a_name )
    ( line `a condition` ) ( a_condition )
    ( line `rounds` ) ( rounds )
    ( line `kept` ) ( kept )
    ( line `a panic` ) ( a_panic )
    ( nurl_println `` )
    ^ 0
}
