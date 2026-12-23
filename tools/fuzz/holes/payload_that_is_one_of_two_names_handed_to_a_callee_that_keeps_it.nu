// payload_that_is_one_of_two_names_handed_to_a_callee_that_keeps_it: AGORA-1496: `: ~ H u y  ? c { = u z } {}  ( put d u )`, y and z payloads each given a field, `put` pushing into a list
// Which of the two is handed over only the run knows, and with it whose given field goes along: released by the list and by its name again. `put` comes after its caller, so the refusal is made once every body is read (a callee that only reads runs clean: compiler/tests/payload_given_a_field_handed_over_once.nu).
// map: §7.6 | A2 | rejected | - | AGORA-1496: a value that may be that of either of two payload names, each given a field, was handed to a callee that keeps it
$ `stdlib/core/string.nu`

$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_println ( string_data . h t ) ) } }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( string_from `some text on the heap` ) } } }

@ pick b c → i {
    : ?H o ( mk 1 )
    : ?H p ( mk 2 )
    : ( Vec H ) d ( vec_new [H] )
    ?? o {
        T x → {
            ?? p {
                T w → {
                    : ~ H y x
                    = . y t ( string_from `another text on the heap` )
                    : ~ H z w
                    = . z t ( string_from `a third text on the heap` )
                    : ~ H u y
                    ? c { = u z } {}
                    ( put d u )
                }
                F → {}
            }
        }
        F → {}
    }
    ^ ( vec_len [H] d )
}

@ put ( Vec H ) d H h → v { ( vec_push [H] d h ) }

@ main → i {
    ( nurl_println_int ( pick T ) )
    ( nurl_println_int ( pick F ) )
    ^ 0
}
