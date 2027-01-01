// literal_arguments_whose_results_view_nothing_of_them_run_clean: a closure value and a getter are handed a literal that owns a String and give a text, a closure and a number that are none of it: bound, returned, thrown away
// What a literal owns is kept while its result may view it, and goes at the end of the statement at the latest.
// map: §2.8 | A2 | runs-clean | - | AGORA-2254: a closure value and a getter are handed a literal that owns a String and give a text, a closure and a number that are none of it: bound, returned, thrown away
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Req { String path i n }
: Cfg { s title String path }

@ title Cfg c → s { ^ . c title }

@ of_literal i k → s { ^ ( title @ Cfg { `abc` ( string_from `a path that is long enough to be on the heap` ) } ) }

@ main → i {
    : ( @ s Req ) label \ Req q → s { ? > . q n 1 { ^ `big` } {} ^ `small` }
    : ( @ ( @ i ) Req ) mk \ Req q → ( @ i ) { : i n . q n ^ \ → i { ^ n } }
    : s t ( label @ Req { ( string_from `a path that is long enough to be on the heap` ) 200 } )
    ( nurl_println t )
    : ( @ i ) g ( mk @ Req { ( string_from `a path that is long enough to be on the heap` ) 200 } )
    : ~ i sum ( g )
    : ~ i k 0
    ~ < k 3 {
        : s u ( title @ Cfg { `abc` ( string_from `a path that is long enough to be on the heap` ) } )
        = sum + sum ( nurl_str_len u )
        ( label @ Req { ( string_from `a path that is long enough to be on the heap` ) k } )
        = k + k 1
    }
    : ~ s w ( of_literal k )
    = w ( title @ Cfg { `abcd` ( string_from `a path that is long enough to be on the heap` ) } )
    ( nurl_println w )
    ( nurl_println_int sum )
    ^ 0
}
