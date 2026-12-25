// parameter_joined_under_a_name_given_to_a_sink_and_read_after_runs_clean: `: String z ? c a ( mk )  ( eat z )`, a a parameter, and then `a` is read: the arm took a's value over, the `sink` released it, and `a` was read after. The engine holds `a` lent there and the `sink` handed a copy.
// By the parameter's own name, by a second name of it, in an arm that is a block, in a `??`, pushed, in a loop; a String, an option of one, a struct. A `sink` parameter moves, as before.
// map: §7.6 | A2 | runs-clean | - | AGORA-1828: an arm of a join that is bound lends a parameter
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: S { String t i n }

@ ms → String { ^ ( string_from `a text long enough for the heap` ) }

@ mo → ?String { ^ @ ?String { T ( ms ) } }

@ mr → S { ^ @ S { ( ms ) 1 } }

@ eat sink String x → i { ^ ( string_len x ) }

@ eat_option sink ? String x → i { ^ ?? x { T t → ( string_len t ) F → 0 } }

@ eat_struct sink S x → i { ^ ( string_len . x t ) }

@ len ? String x → i { ^ ?? x { T t → ( string_len t ) F → 0 } }

@ own_name b c String a → i {
    : String z ? c a ( ms )
    : i r ( eat z )
    ^ + r ( string_len a )
}

@ second_name b c String a → i {
    : String b a
    : String z ? c b ( ms )
    : i r ( eat z )
    ^ + r ( string_len a )
}

@ in_a_block b c String a → i {
    : ~ String z ? c {
        : i k 1
        a
    } ( ms )
    : i r ( eat z )
    ^ + r ( string_len a )
}

@ of_an_option b c ? String a → i {
    : ?String b a
    : ?String z ? c b ( mo )
    : i r ( eat_option z )
    ^ + r ( len a )
}

@ of_a_struct b c S a → i {
    : S z ? c a ( mr )
    : i r ( eat_struct z )
    ^ + r ( string_len . a t )
}

@ out_of_a_match ? i o String a → i {
    : String z ?? o { T n → a F → ( ms ) }
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v z )
    ^ + ( string_len ( vec_at [String] v 0 ) ) ( string_len a )
}

@ in_a_loop b c String a → i {
    : ~ i r 0
    : ~ i k 0
    ~ < k 2 {
        = k + k 1
        : String z ? c a ( ms )
        = r + r + ( eat z ) ( string_len a )
    }
    ^ r
}

@ of_a_sink b c sink String a → i {
    : String z ? c a ( ms )
    ^ ( eat z )
}

@ main → i {
    ( nurl_println_int + ( own_name T ( ms ) ) ( own_name F ( ms ) ) )
    ( nurl_println_int + ( second_name T ( ms ) ) ( second_name F ( ms ) ) )
    ( nurl_println_int + ( in_a_block T ( ms ) ) ( in_a_block F ( ms ) ) )
    ( nurl_println_int + ( of_an_option T ( mo ) ) ( of_an_option F ( mo ) ) )
    ( nurl_println_int + ( of_a_struct T ( mr ) ) ( of_a_struct F ( mr ) ) )
    ( nurl_println_int + ( out_of_a_match @ ?i { T 1 } ( ms ) ) ( out_of_a_match @ ?i { F } ( ms ) ) )
    ( nurl_println_int + ( in_a_loop T ( ms ) ) ( in_a_loop F ( ms ) ) )
    ( nurl_println_int + ( of_a_sink T ( ms ) ) ( of_a_sink F ( ms ) ) )
    ^ 0
}
