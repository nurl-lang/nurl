// drop_type_of_numbers_released_once.nu — a type whose fields are only
// numbers, with a destructor of its own (a file descriptor, a handle number),
// is a resource like any other: each value is released once (AGORA-1465).
// Every value gets a number when it is made and prints it when it is dropped;
// each route says how many were made and dropped. The programs that would
// release one twice are refused: tools/fuzz/holes/drop_type_of_*.nu.

$ `stdlib/core/vec.nu`

: ~ i made 0

: ~ i dropped 0

: H { i n }

% Drop H { @ drop sink H h → v { = dropped + dropped 1 ( nurl_print `[drop ` ) ( nurl_print ( nurl_str_int . h n ) ) ( nurl_print `] ` ) } }

: R { H h i k }

: O { ? H o i k }

@ hn → H { = made + made 1 ^ @ H { made } }

@ mkr → R { ^ @ R { ( hn ) 1 } }

@ mko → O { ^ @ O { @ ?H { T ( hn ) } 1 } }

@ num H h → i { ^ . h n }

@ eat sink H h → i { ^ . h n }

@ renew inout H h → v { = h ( hn ) }

@ own sink H h → H { ^ h }

@ lend H h → H { ^ h }

@ pick b c H a H z → H { ^ ? c a z }

@ field_read → i { : R r ( mkr ) : H v . r h ^ ( num v ) }

@ field_replaced → i { : ~ R r ( mkr ) : H v . r h = . r h ( hn ) ^ + ( num v ) ( num . r h ) }

@ field_of_a_temporary → i { ^ ( num . ( mkr ) h ) }

@ option_payload → i { : ?H o @ ?H { T ( hn ) } ^ ?? o { T x → ( eat x ) F → 0 } }

@ option_field → i { : O r ( mko ) ^ ?? . r o { T x → ( num x ) F → 0 } }

@ mk → ?H { ^ @ ?H { T ( hn ) } }

// The payload read by position goes to a `sink` with its option, on the runs
// it is handed over: by its own name and by a second one.
@ by_position b c → i { : ?H o ( mk ) : H x . o 1 ? c { ^ ( eat x ) } {} ^ ( num x ) }

@ by_a_second_name b c → i { : ?H o ( mk ) : H x . o 1 : H y x ? c { ^ ( eat y ) } {} ^ ( num y ) }

@ literal → i { : H a ( hn ) : R q @ R { a 2 } ^ ( num . q h ) }

@ moved → i { : H a ( hn ) : H z a ^ ( eat z ) }

@ through_a_sink → i { : H a ( hn ) : H z ( own a ) ^ ( num z ) }

@ lent → i { : H a ( hn ) : H z ( lend a ) ^ + ( num z ) ( num a ) }

@ picked → i { : H a ( hn ) : H z ( hn ) : H c ( pick T a z ) ^ ( num c ) }

@ joined → i { : H a ( hn ) : H z ( hn ) : H c ? > made 1 a z ^ ( num c ) }

@ renewed → i { : ~ H a ( hn ) ( renew a ) ^ ( num a ) }

@ renewed_field → i { : ~ R r ( mkr ) ( renew . r h ) ^ ( num . r h ) }

@ captured → i { : H a ( hn ) : ( @ i ) f \ → i { ^ ( num a ) } ^ + ( f ) ( num a ) }

@ elements → i {
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ( hn ) )
    ( vec_push [H] v ( hn ) )
    : ~ i s 0
    ~ x v { = s + s ( num x ) }
    ^ + s ?? ( vec_get [H] v 0 ) { T x → ( num x ) F → 0 }
}

@ popped → i {
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ( hn ) )
    ( vec_push [H] v ( hn ) )
    ^ ?? ( vec_pop [H] v ) { T x → ( eat x ) F → 0 }
}

@ route s what ( @ i ) f → v {
    = made 0
    = dropped 0
    ( nurl_print what )
    ( nurl_print `: ` )
    : i n ( f )
    ( nurl_print ( nurl_str_int n ) )
    ( nurl_print `, made ` )
    ( nurl_print ( nurl_str_int made ) )
    ( nurl_print ` dropped ` )
    ( nurl_println_int dropped )
}

@ main → i {
    ( route `field read` \ → i { ^ ( field_read ) } )
    ( route `field replaced` \ → i { ^ ( field_replaced ) } )
    ( route `field of a temporary` \ → i { ^ ( field_of_a_temporary ) } )
    ( route `option payload` \ → i { ^ ( option_payload ) } )
    ( route `option field` \ → i { ^ ( option_field ) } )
    ( route `by position, taken` \ → i { ^ ( by_position T ) } )
    ( route `by position, kept` \ → i { ^ ( by_position F ) } )
    ( route `second name, taken` \ → i { ^ ( by_a_second_name T ) } )
    ( route `second name, kept` \ → i { ^ ( by_a_second_name F ) } )
    ( route `literal` \ → i { ^ ( literal ) } )
    ( route `moved` \ → i { ^ ( moved ) } )
    ( route `through a sink` \ → i { ^ ( through_a_sink ) } )
    ( route `lent` \ → i { ^ ( lent ) } )
    ( route `picked` \ → i { ^ ( picked ) } )
    ( route `joined` \ → i { ^ ( joined ) } )
    ( route `renewed` \ → i { ^ ( renewed ) } )
    ( route `renewed field` \ → i { ^ ( renewed_field ) } )
    ( route `captured` \ → i { ^ ( captured ) } )
    ( route `elements` \ → i { ^ ( elements ) } )
    ( route `popped` \ → i { ^ ( popped ) } )
    ^ 0
}
