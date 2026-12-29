// closure_hands_on_a_second_name_given_a_field_of_its_own_runs_clean: AGORA-2007 — in a closure, a cursor over a struct is given a field of its own and handed on by value
// Closed: what takes it gets a copy, as in a function: the field stays the cursor's, and the rest the struct's. It was moved, and the field released with the cursor.
// main 2dbda4f6: accepted; AddressSanitizer: heap-use-after-free.
// map: §2.10 | A2 | runs-clean | - | AGORA-2007: a closure hands on a second name that was given a field of its own
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: E { String under String other }

@ mk → E { ^ @ E { ( string_from `the first text, long enough for a heap buffer` ) ( string_from `another text, long enough for a heap buffer` ) } }

@ keep ( Vec E ) v sink E e → v { ( vec_push [E] v e ) }

@ main → i {
    : ( Vec E ) out ( vec_new [E] )
    : ( Vec E ) hold ( vec_new [E] )
    ( vec_push [E] hold ( mk ) )
    : ( @ v ) go \ → v {
        : E g ( mk )
        : ~ E x g
        = . x under ( string_from `changed in a closure, long enough for a heap buffer` )
        ( keep out x )
        // (…and out of a match on what a call hands back)
        ?? ( vec_pop [E] hold ) {
            T got → {
                : ~ E y got
                = . y other ( string_from `changed in an arm, long enough for a heap buffer` )
                ( vec_push [E] out y )
            }
            F → {}
        }
        : ( @ v ) inner \ → v {
            : E h ( mk )
            : ~ E z h
            = . z under ( string_from `changed in a closure's closure, long enough for a heap buffer` )
            ( keep out z )
        }
        ( inner )
    }
    ( go )
    : ~ i k 0
    ~ < k ( vec_len [E] out ) {
        : E e ( vec_at [E] out k )
        ( nurl_println ( string_data . e under ) )
        ( nurl_println ( string_data . e other ) )
        = k + k 1
    }
    ? != ( vec_len [E] out ) 3 { ( nurl_eprintln `probe check failed: an element is lost` ) } {}
    ^ 0
}
