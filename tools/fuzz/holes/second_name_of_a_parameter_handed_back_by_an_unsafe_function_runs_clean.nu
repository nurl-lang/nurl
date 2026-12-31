// second_name_of_a_parameter_handed_back_by_an_unsafe_function_runs_clean: AGORA-2213 — an `unsafe` function that takes `h` over on one path and hands it back by a second name on another: handed back, the value was released by nobody.
// map: §7.6 | A2 | runs-clean | - | AGORA-2213: a second name of a parameter handed back is that parameter
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

// SAFETY: reads the first byte of a text, which has its end mark at least.
unsafe @ keep_or_back ( Vec String ) v String h b keep → String {
    : String q h
    : i first # i . # *u ( string_data h ) 0
    ? & keep != first 0 { ( vec_push [String] v q ) ^ ( string_from `another text, long enough for the heap` ) } {}
    ^ q
}

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    : String a ( keep_or_back v ( string_from `one text, long enough for the heap` ) F )
    : String b ( keep_or_back v ( string_from `two texts, long enough for the heap` ) T )
    ( nurl_println ( string_data a ) )
    ( nurl_println ( string_data b ) )
    ^ 0
}
