// payload_given_a_field_handed_over_once.nu — a match's payload with no copy,
// under a `: ~` name, is given a new field, a new value, or both, on every run
// or on some, and then handed over: to a `sink`, to a Vec, into a literal, by a
// second name, out of the function (AGORA-1496). The field it was given goes
// with the value, the one that replaced is released once, and the option it
// came from releases nothing it gave away. Every value and every text gets a
// number when it is made; each route says how many values were made and
// dropped. The same through `: ~ H x . o 1` is refused:
// tools/fuzz/holes/payload_read_by_position_*.nu.

$ `stdlib/core/string.nu`

$ `stdlib/core/vec.nu`

: ~ i made 0

: ~ i dropped 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = dropped + dropped 1 ( nurl_print `[drop ` ) ( nurl_print ( string_data . h t ) ) ( nurl_print `] ` ) } }

@ tx i n → String { : ~ String v ( string_from `text ` ) ( string_push_int v n ) ^ v }

@ mk i n → H { = made + made 1 ^ @ H { n ( tx n ) } }

@ some i n → ?H { ^ @ ?H { T ( mk n ) } }

@ num H h → i { ^ + * 100 . h n ( string_len . h t ) }

@ eat sink H h → i { ^ ( num h ) }

@ gid [A] sink A x → A { ^ x }

@ field_then_sink b c → i { : ?H o ( some 1 ) ^ ?? o { T x → { : ~ H y x = . y t ( tx 22 ) ( eat y ) } F → 0 } }

@ field_on_some_runs b c → i { : ?H o ( some 1 ) ^ ?? o { T x → { : ~ H y x ? c { = . y t ( tx 22 ) } {} ( eat y ) } F → 0 } }

@ field_then_push b c → i {
    : ?H o ( some 1 )
    : ( Vec H ) v ( vec_new [H] )
    ?? o { T x → { : ~ H y x = . y t ( tx 22 ) ( vec_push [H] v y ) } F → {} }
    ^ ( vec_len [H] v )
}

@ field_then_kept b c → i { : ?H o ( some 1 ) ^ ?? o { T x → { : ~ H y x = . y t ( tx 22 ) : H z ( gid [H] y ) ( num z ) } F → 0 } }

@ by_a_second_name b c → i { : ?H o ( some 1 ) ^ ?? o { T x → { : ~ H y x = . y t ( tx 22 ) : H z y ( eat z ) } F → 0 } }

@ in_an_inner_block b c → i { : ?H o ( some 1 ) ^ ?? o { T x → { : ~ H y x = . y t ( tx 22 ) { : H z y ( eat z ) } } F → 0 } }

// (the second name is given the field, and gives the value back)
@ given_back b c → i { : ?H o ( some 1 ) ^ ?? o { T x → { : ~ H y x : ~ H z y ? c { = . z t ( tx 22 ) } {} = y z ( eat y ) } F → 0 } }

@ value_then_literal b c → i {
    : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x = y ( mk 7 ) : ?H q @ ?H { T y } ?? q { T u → ( num u ) F → 0 } } F → 0 }
}

@ value_on_some_runs b c → i {
    : ?H o ( some 1 )
    : ( Vec H ) v ( vec_new [H] )
    ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} ( vec_push [H] v y ) } F → {} }
    ^ ( vec_len [H] v )
}

@ value_and_field b c → i {
    : ?H o ( some 1 )
    : ( Vec H ) v ( vec_new [H] )
    ?? o { T x → { : ~ H y x = y ( mk 7 ) = . y t ( tx 22 ) ( vec_push [H] v y ) } F → {} }
    ^ ( vec_len [H] v )
}

@ out b c → H { : ?H o ( some 1 ) ?? o { T x → { : ~ H y x = y ( mk 7 ) ^ y } F → { ^ ( mk 3 ) } } }

@ out_by_a_second_name b c → H {
    : ?H o ( some 1 )
    ?? o { T x → { : ~ H y x = y ( mk 7 ) : H z y ^ z } F → { ^ ( mk 3 ) } }
}

@ handed_out b c → i { : H y ( out c ) ^ ( num y ) }

@ handed_out_twice_named b c → i { : H y ( out_by_a_second_name c ) ^ ( num y ) }

// (read by position, it is lent: given a value of its own on every run, it
// owns that one and hands it on)
@ by_position b c → i { : ?H o ( some 1 ) : ~ H x . o 1 = x ( mk 7 ) = . x t ( tx 22 ) ^ ( eat x ) }

// (…and read, not handed on, it may be given a field: `o` keeps its own)
@ by_position_read b c → i { : ?H o ( some 1 ) : ~ H x . o 1 ? c { = . x t ( tx 22 ) } {} ^ + ( num x ) ?? o { T y → ( num y ) F → 0 } }

// (one of two names, each given a field: which one it is only the run knows. A
// callee that reads it moves nothing, and each option drops its own - also one
// whose body comes later. Handed to one that keeps it, it is refused:
// payload_that_is_one_of_two_names_handed_to_a_callee_that_keeps_it.nu)
@ one_of_two_read b c → i {
    : ?H o ( some 1 )
    : ?H p ( some 3 )
    ^ ?? o {
        T x → {
            ?? p {
                T w → {
                    : ~ H y x
                    = . y t ( tx 22 )
                    : ~ H z w
                    = . z t ( tx 333 )
                    : ~ H u y
                    ? c { = u z } {}
                    + ( num u ) ( read_later u )
                }
                F → 0
            }
        }
        F → 0
    }
}

// (…and of two that are the same value)
@ one_of_two_names_of_one b c → i {
    : ?H o ( some 1 )
    ^ ?? o {
        T x → {
            : ~ H y x
            = . y t ( tx 22 )
            : ~ H a y
            : ~ H u a
            ? c { = u y } {}
            + ( num u ) ( read_later u )
        }
        F → 0
    }
}

// (…and given a new value on every path after that, it hands that one on)
@ one_of_two_names_then_new b c → i {
    : ?H o ( some 1 )
    ^ ?? o {
        T x → {
            : ~ H y x
            = . y t ( tx 22 )
            : ~ H a y
            : ~ H u a
            ? c { = u y } {}
            = u ( mk 7 )
            ( eat u )
        }
        F → 0
    }
}

@ read_later H h → i { ^ ( num h ) }

@ show s name i r → v {
    ( nurl_print `| ` )
    ( nurl_print name )
    ( nurl_print ` ` )
    ( nurl_print ( nurl_str_int r ) )
    ( nurl_print ? == made dropped ` once` ` WRONG` )
    ( nurl_println `` )
    = made 0
    = dropped 0
}

@ both s name ( @ i b ) f → v { ( show name ( f T ) ) ( show name ( f F ) ) }

@ main → i {
    ( both `field_then_sink` \ b c → i { ^ ( field_then_sink c ) } )
    ( both `field_on_some_runs` \ b c → i { ^ ( field_on_some_runs c ) } )
    ( both `field_then_push` \ b c → i { ^ ( field_then_push c ) } )
    ( both `field_then_kept` \ b c → i { ^ ( field_then_kept c ) } )
    ( both `by_a_second_name` \ b c → i { ^ ( by_a_second_name c ) } )
    ( both `in_an_inner_block` \ b c → i { ^ ( in_an_inner_block c ) } )
    ( both `given_back` \ b c → i { ^ ( given_back c ) } )
    ( both `value_then_literal` \ b c → i { ^ ( value_then_literal c ) } )
    ( both `value_on_some_runs` \ b c → i { ^ ( value_on_some_runs c ) } )
    ( both `value_and_field` \ b c → i { ^ ( value_and_field c ) } )
    ( both `handed_out` \ b c → i { ^ ( handed_out c ) } )
    ( both `handed_out_twice_named` \ b c → i { ^ ( handed_out_twice_named c ) } )
    ( both `by_position` \ b c → i { ^ ( by_position c ) } )
    ( both `by_position_read` \ b c → i { ^ ( by_position_read c ) } )
    ( both `one_of_two_read` \ b c → i { ^ ( one_of_two_read c ) } )
    ( both `one_of_two_names_of_one` \ b c → i { ^ ( one_of_two_names_of_one c ) } )
    ( both `one_of_two_names_then_new` \ b c → i { ^ ( one_of_two_names_then_new c ) } )
    ^ 0
}
