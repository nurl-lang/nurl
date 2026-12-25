// temporary_a_result_views_released_wherever_the_result_goes_runs_clean: `( f ( mk ) )`, whose result holds a view of the temporary's text beside a String of its own, used without a name: matched, dropped as a statement, at the end of a block or of an arm, in a loop, returned past, and handed on out of a block. The temporary was released by nobody.
// It lives as long as the result does, and is released after it.
// map: §7.6 | A2 | runs-clean | - | AGORA-1833
$ `stdlib/core/string.nu`

: H { String name s word }

@ mk → H { ^ @ H { ( string_from `a name with some length to it` ) `w` } }

@ f H h → ?H { ^ @ ?H { T @ H { ( string_from `another text, of its own` ) ( string_data . h name ) } } }

@ len ? H h → i { ^ ?? h { T u → ( nurl_str_len . u word ) F → 0 } }

@ matched → v { ?? ( f ( mk ) ) { T u → { ( nurl_println . u word ) } F → {} } }

@ value → i { ^ ?? ( f ( mk ) ) { T u → ( nurl_str_len . u word ) F → 0 } }

@ dropped i k → v {
    ( f ( mk ) )
    { ( f ( mk ) ) }
    ? == k 1 { ( f ( mk ) ) } {}
    ? == k 1 ( f ( mk ) ) ( f ( mk ) )
    ?? k { 1 → { ( f ( mk ) ) } _ → {} }
    ?? k { 1 → ( f ( mk ) ) _ → ( f ( mk ) ) }
}

@ looped → i {
    : ~ i k 0
    ~ < k 3 { ( f ( mk ) ) = k + k 1 ( f ( mk ) ) }
    ~ < k 6 {
        = k + k 1
        ?? ( f ( mk ) ) { T u → { ? == k 5 { ^ k } {} ( nurl_println . u word ) } F → {} }
    }
    ^ 0
}

@ main → i {
    ( matched )
    ( nurl_println_int ( value ) )
    ( dropped 1 )
    ( dropped 2 )
    ( nurl_println_int ( looped ) )
    ( nurl_println_int ( len ( f ( mk ) ) ) )
    ( nurl_println_int ( len { ( f ( mk ) ) } ) )
    ^ 0
}
