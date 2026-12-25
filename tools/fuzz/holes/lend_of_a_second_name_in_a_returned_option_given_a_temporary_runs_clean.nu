// lend_of_a_second_name_in_a_returned_option_given_a_temporary_runs_clean: `: String b a  ^ @ ?String { T ( pick c b ) }`, a a parameter, `pick` a call that lends its argument on some runs: the function lent a on, but told its callers of no lend, since b is no parameter, and a caller released the temporary it had given for a while the option showed it.
// By a second name and by a third, by a call that lends on every run, a result and a struct in place of the option. For a temporary and for a name that is read afterwards.
// map: §7.6 | A2 | runs-clean | - | AGORA-1864: a lend of a second name is a lend of what it names
$ `stdlib/core/string.nu`

: Box { String f i k }

@ ms i n → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) }

@ id String x → String { ^ x }

@ pick b c String x → String {
    ? c { ^ x } {}
    ^ ( ms 5 )
}

@ second_name b c String a → ?String {
    : String b a
    ^ @ ?String { T ( pick c b ) }
}

@ third_name b c String a → ?String {
    : String b a
    : String d b
    ^ @ ?String { T ( pick c d ) }
}

@ on_every_run String a → ?String {
    : String b a
    ^ @ ?String { T ( id b ) }
}

@ in_a_result b c String a → !String i {
    : String b a
    ^ @ !String i { T ( pick c b ) }
}

@ in_a_struct b c String a → Box {
    : String b a
    ^ @ Box { ( pick c b ) 1 }
}

@ len ? String x → i { ^ ?? x { T t → ( string_len t ) F → 0 } }

@ all b c → i {
    : ?String x ( second_name c ( ms 1 ) )
    : ?String y ( third_name c ( ms 1 ) )
    : ?String z ( on_every_run ( ms 1 ) )
    : !String i r ( in_a_result c ( ms 1 ) )
    : Box s ( in_a_struct c ( ms 1 ) )
    : i n + + ( len x ) ( len y ) ( len z )
    ^ + + n ?? r { T t → ( string_len t ) F e → e } ( string_len . s f )
}

@ of_a_name b c → i {
    : String p ( ms 1 )
    : ?String x ( second_name c p )
    : ?String y ( third_name c p )
    ^ + + ( len x ) ( len y ) ( string_len p )
}

@ main → i {
    ( nurl_println_int ( all T ) )
    ( nurl_println_int ( all F ) )
    ( nurl_println_int + ( of_a_name T ) ( of_a_name F ) )
    ^ 0
}
