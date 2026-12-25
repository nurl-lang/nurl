// parameter_handed_on_by_a_second_name.nu — a second name of a by-value
// parameter, `: String z p`, pushed into a container: the function takes the
// parameter over, as where it pushes `p`, and its caller drops nothing. A `: ~`
// one that an `=` gave another value on some path, a join, a block and a
// closure's own parameter hand on a copy. (AGORA-1497)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ ms i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ ln String x → i { ^ ( string_len x ) }

@ keep String p → i { : ( Vec String ) v ( vec_new [String] ) : String z p ( vec_push [String] v z ) ^ ( vec_len [String] v ) }

@ keep_mut String p → i { : ( Vec String ) v ( vec_new [String] ) : ~ String z p ( vec_push [String] v z ) ^ ( vec_len [String] v ) }

@ keep_twice_named String p → i { : ( Vec String ) v ( vec_new [String] ) : String y p : String z y ( vec_push [String] v z ) ^ ( vec_len [String] v ) }

@ keep_put String p → i { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( ms 2 ) ) : String z p ( vec_put [String] v 0 z ) ^ ( ln ( vec_at [String] v 0 ) ) }

@ keep_on_a_path String p b c → i { : ( Vec String ) v ( vec_new [String] ) : String z p ? c { ( vec_push [String] v z ) } {} ^ ( vec_len [String] v ) }

@ keep_later String p → i { : String z p ^ ( keep z ) }

@ given_another String p b c → i { : ( Vec String ) v ( vec_new [String] ) : ~ String z p ? c { = z ( ms 3 ) } {} ( vec_push [String] v z ) ^ ( vec_len [String] v ) }

@ by_a_block String p → i { : ( Vec String ) v ( vec_new [String] ) : String z p ( vec_push [String] v { z } ) ^ ( vec_len [String] v ) }

@ by_a_closure String p → i {
    : ( Vec String ) v ( vec_new [String] )
    : ( @ v String ) c \ String q → v { : String z q ( vec_push [String] v z ) }
    ( c p )
    ^ + ( ln p ) ( vec_len [String] v )
}

@ main → i {
    : String a ( ms 1 ) ( nurl_println_int ( keep a ) )
    : String b ( ms 1 ) ( nurl_println_int ( keep_mut b ) )
    : String c ( ms 1 ) ( nurl_println_int ( keep_twice_named c ) )
    : String d ( ms 1 ) ( nurl_println_int ( keep_put d ) )
    : String e ( ms 1 ) ( nurl_println_int ( keep_on_a_path e T ) )
    : String f ( ms 1 ) ( nurl_println_int ( keep_on_a_path f F ) )
    : String g ( ms 1 ) ( nurl_println_int ( keep_later g ) )
    ( nurl_println_int ( keep ( ms 1 ) ) )
    ( nurl_println_int ( keep_on_a_path ( ms 1 ) F ) )
    : String h ( ms 1 )
    ( nurl_println_int ( given_another h T ) )
    ( nurl_println_int ( given_another h F ) )
    ( nurl_println_int ( given_another ( ms 1 ) T ) )
    ( nurl_println_int ( by_a_block h ) )
    ( nurl_println_int ( by_a_closure h ) )
    ( nurl_println_int ( ln h ) )
    ^ 0
}
