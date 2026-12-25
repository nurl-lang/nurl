// second_name_of_what_a_call_lends_of_a_parameter_given_away_runs_clean: `: String v ( id a )  : String z v  ( eat z )`, a a parameter, `id` a call that hands its argument back: `eat` was handed a's value as it was, and a's owner released it as well. What z holds is a's still: `eat` is handed a copy, and a may be read after.
// By a second name of a, through two names, a `sink` parameter, pushed, what a call lends on some runs, a name `=` gave the parameter; a String, an option, a struct. The caller hands in a temporary and a name of its own, which it reads after.
// map: §7.6 | A2 | runs-clean | - | AGORA-1843: a second name holds what the first one holds
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: S { String t i n }

@ ms i n → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) }

@ mo i n → ?String { ^ @ ?String { T ( ms n ) } }

@ mr i n → S { ^ @ S { ( ms n ) n } }

@ id String x → String { ^ x }

@ id_option ? String x → ?String { ^ x }

@ id_struct S x → S { ^ x }

@ pick b c String x → String {
    ? c { ^ x } {}
    ^ ( ms 5 )
}

@ eat sink String x → i { ^ ( string_len x ) }

@ eat_option sink ? String x → i { ^ ?? x { T t → ( string_len t ) F → 0 } }

@ eat_struct sink S x → i { ^ ( string_len . x t ) }

@ to_a_sink String a → i {
    : String v ( id a )
    : String z v
    : i r ( eat z )
    ^ + r ( string_len a )
}

@ of_a_second_name String a → i {
    : String b a
    : String v ( id b )
    : String z v
    ^ ( eat z )
}

@ through_two_names String a → i {
    : String v ( id a )
    : String z v
    : String y z
    ^ ( eat y )
}

@ of_a_sink sink String a → i {
    : String v ( id a )
    : String z v
    : i r ( eat z )
    ^ + r ( string_len a )
}

@ of_an_option ? String a → i {
    : ?String v ( id_option a )
    : ?String z v
    ^ ( eat_option z )
}

@ of_a_struct S a → i {
    : S v ( id_struct a )
    : S z v
    ^ ( eat_struct z )
}

@ given_by_assignment String a → i {
    : ~ String v ( ms 9 )
    = v a
    : ~ String z v
    : i r ( eat z )
    ^ + r ( string_len a )
}

@ pushed String a → i {
    : String v ( id a )
    : String z v
    : ( Vec String ) l ( vec_new [String] )
    ( vec_push [String] l z )
    ^ ( string_len ( vec_at [String] l 0 ) )
}

@ pushed_by_the_first_name String a → i {
    : String v ( id a )
    : ( Vec String ) l ( vec_new [String] )
    ( vec_push [String] l v )
    ^ ( string_len ( vec_at [String] l 0 ) )
}

@ pushed_on_some_runs b c String a → i {
    : String v ( pick c a )
    : String z v
    : ( Vec String ) l ( vec_new [String] )
    ( vec_push [String] l z )
    ^ ( string_len ( vec_at [String] l 0 ) )
}

@ pushed_after_an_assignment b c String a → i {
    : ~ String v a
    = v ( pick c a )
    : String z v
    : ( Vec String ) l ( vec_new [String] )
    ( vec_push [String] l z )
    ^ ( string_len ( vec_at [String] l 0 ) )
}

@ main → i {
    ( nurl_println_int + ( to_a_sink ( ms 1 ) ) ( of_a_second_name ( ms 1 ) ) )
    ( nurl_println_int + ( through_two_names ( ms 1 ) ) ( of_a_sink ( ms 1 ) ) )
    ( nurl_println_int + ( of_an_option ( mo 1 ) ) ( of_a_struct ( mr 1 ) ) )
    ( nurl_println_int + ( given_by_assignment ( ms 1 ) ) ( pushed ( ms 1 ) ) )
    ( nurl_println_int + ( pushed_by_the_first_name ( ms 1 ) ) ( pushed_after_an_assignment T ( ms 1 ) ) )
    ( nurl_println_int + ( pushed_on_some_runs T ( ms 1 ) ) ( pushed_on_some_runs F ( ms 1 ) ) )
    : String p ( ms 1 )
    ( nurl_println_int + ( pushed p ) ( pushed_by_the_first_name p ) )
    ( nurl_println_int + ( pushed_on_some_runs T p ) ( pushed_on_some_runs F p ) )
    ( nurl_println_int + ( pushed_after_an_assignment T p ) ( pushed_after_an_assignment F p ) )
    ( nurl_println_int ( string_len p ) )
    ^ 0
}
