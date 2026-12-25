// second_name_of_an_inout_parameter_with_no_copy_borrows_it: `@ f inout H a → v { : H y a … }` and `: ~ H z ( mk 7 )  = z a`, H with a `% Drop`: the new name took the value over and released what the caller still holds.
// Of a struct, an option and a result with a destructor on both sides; bound, assigned, given another after, in a block.
// map: §7.6 | A2 | runs-clean | - | AGORA-1530: what an `inout` parameter holds is its caller's, under every name
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: N { i n }

% Drop N { @ drop N h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ res i n → !H N { ^ @ !H N { T ( mk n ) } }

@ number ! H N x → i { ^ ?? x { T q → . q n F e → . e n } }

@ bound inout H a → i {
    : H y a
    ^ . y n
}

@ assigned inout H a → i {
    : ~ H z ( mk 7 )
    = z a
    : i r . z n
    = z ( mk 8 )
    ^ + r . z n
}

@ of_a_result inout ! H N a → i {
    : ~ ! H N z ( res 7 )
    = z { a }
    : i r ( number z )
    : !H N y a
    = z ( res 8 )
    ^ + + r ( number z ) ( number y )
}

@ of_an_option inout ? H a → i {
    : ~ ? H z @ ?H { T ( mk 7 ) }
    = z a
    ^ ?? z { T q → . q n F → 0 }
}

@ main → i {
    : ~ H h ( mk 1 )
    ( nurl_println_int ( bound h ) )
    ( nurl_println_int ( assigned h ) )
    ( nurl_println_int . h n )
    : ~ ! H N r ( res 2 )
    ( nurl_println_int ( of_a_result r ) )
    ( nurl_println_int ( number r ) )
    : ~ ? H o @ ?H { T ( mk 3 ) }
    ( nurl_println_int ( of_an_option o ) )
    ( nurl_println_int ?? o { T q → . q n F → 0 } )
    ^ 0
}
