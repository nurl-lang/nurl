// two_parameters_joined_under_a_name_and_given_away_runs_clean: `: String v ? c a o  ( set z v )`, a and o parameters, `set` a function that stores its `sink` in an `inout`: neither arm gave anything up, the callee was handed the value as it was, and the function released it as well.
// Directly, through a second name, by a block and a `??`, by second names of the parameters, pushed, beside a fresh value in a loop; a String, an option, a struct, a struct with a closure. One arm a fresh value: only the parameter's is copied.
// map: §7.6 | A2 | runs-clean | - | AGORA-1839: what takes over a value a join lent is handed a copy
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: S { String t i n }

: C { ( @ i ) f i n }

@ ms i n → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) }

@ mr i n → S { ^ @ S { ( ms n ) n } }

@ mo i n → ?String { ^ @ ?String { T ( ms n ) } }

@ mc i n → C {
    : String t ( ms n )
    ^ @ C { \ → i { ^ ( string_len t ) } n }
}

@ set inout String z sink String x → v { = z x }

@ set_struct inout S z sink S x → v { = z x }

@ set_option inout ? String z sink ? String x → v { = z x }

@ set_closure inout C z sink C x → v { = z x }

@ len ? String x → i { ^ ?? x { T t → ( string_len t ) F → 0 } }

@ directly b c String a String o → i {
    : String v ? c a o
    : ~ String z ( ms 7 )
    ( set z v )
    ^ ( string_len z )
}

@ through_a_second_name b c String a String o → i {
    : String v ? c a o
    : String w v
    : ~ String z ( ms 7 )
    ( set z w )
    ^ ( string_len z )
}

@ second_names_of_the_parameters b c String a String o → i {
    : String p a
    : String q o
    : String v { ? c p q }
    : ~ String z ( ms 7 )
    ( set z v )
    ^ ( string_len z )
}

@ out_of_a_match ? i k String a String o → i {
    : String v ?? k { T n → a F → o }
    : ~ String z ( ms 7 )
    ( set z v )
    ^ ( string_len z )
}

@ beside_a_fresh_value b c String a → i {
    : String v ? c a ( ms 22 )
    : ~ String z ( ms 7 )
    ( set z v )
    ^ ( string_len z )
}

@ in_a_loop b c String a → i {
    : ~ String z ( ms 7 )
    : ~ i k 0
    ~ < k 3 {
        = k + k 1
        : String v ? c a ( ms 22 )
        ( set z v )
    }
    ^ + ( string_len z ) ( string_len a )
}

@ pushed b c String a String o → i {
    : String v ? c a o
    : ( Vec String ) l ( vec_new [String] )
    ( vec_push [String] l v )
    ^ ( string_len ( vec_at [String] l 0 ) )
}

@ of_a_struct b c S a S o → i {
    : S v ? c a o
    : S w v
    : ~ S z ( mr 7 )
    ( set_struct z w )
    ^ ( string_len . z t )
}

@ of_an_option b c ? String a ? String o → i {
    : ?String v ? c a o
    : ~ ? String z ( mo 7 )
    ( set_option z v )
    ^ ( len z )
}

@ of_a_closure b c C a C o → i {
    : C v ? c a o
    : C w v
    : ~ C z ( mc 7 )
    ( set_closure z w )
    : ( @ i ) g . z f
    ^ ( g )
}

@ main → i {
    ( nurl_println_int + ( directly T ( ms 1 ) ( ms 22 ) ) ( directly F ( ms 1 ) ( ms 22 ) ) )
    ( nurl_println_int + ( through_a_second_name T ( ms 1 ) ( ms 22 ) ) ( through_a_second_name F ( ms 1 ) ( ms 22 ) ) )
    ( nurl_println_int + ( second_names_of_the_parameters T ( ms 1 ) ( ms 22 ) ) ( second_names_of_the_parameters F ( ms 1 ) ( ms 22 ) ) )
    ( nurl_println_int + ( out_of_a_match @ ?i { T 1 } ( ms 1 ) ( ms 22 ) ) ( out_of_a_match @ ?i { F } ( ms 1 ) ( ms 22 ) ) )
    ( nurl_println_int + ( beside_a_fresh_value T ( ms 1 ) ) ( beside_a_fresh_value F ( ms 1 ) ) )
    ( nurl_println_int + ( in_a_loop T ( ms 1 ) ) ( in_a_loop F ( ms 1 ) ) )
    ( nurl_println_int + ( pushed T ( ms 1 ) ( ms 22 ) ) ( pushed F ( ms 1 ) ( ms 22 ) ) )
    ( nurl_println_int + ( of_a_struct T ( mr 1 ) ( mr 22 ) ) ( of_a_struct F ( mr 1 ) ( mr 22 ) ) )
    ( nurl_println_int + ( of_an_option T ( mo 1 ) ( mo 22 ) ) ( of_an_option F ( mo 1 ) ( mo 22 ) ) )
    ( nurl_println_int + ( of_a_closure T ( mc 1 ) ( mc 22 ) ) ( of_a_closure F ( mc 1 ) ( mc 22 ) ) )
    ^ 0
}
