// third_name_of_a_struct_whose_second_was_given_a_field_handed_on_runs_clean: AGORA-2007 — a cursor over a struct is given a field of its own, and a name for that cursor is handed on by value
// Closed: what takes it gets a copy where any name the value came through has a field of its own. It was moved, and the field released with the cursor.
// main 2dbda4f6: accepted; AddressSanitizer: heap-use-after-free.
// map: §2.10 | A2 | runs-clean | - | AGORA-2007: a third name of a struct whose second was given a field of its own, handed on
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: E { String under String other }

@ mk → E { ^ @ E { ( string_from `the first text, long enough for a heap buffer` ) ( string_from `another text, long enough for a heap buffer` ) } }

@ keep ( Vec E ) v sink E e → v { ( vec_push [E] v e ) }

@ third ( Vec E ) out b change → v {
    : E g ( mk )
    : ~ E x g
    ? change { = . x under ( string_from `the changed text, long enough for a heap buffer` ) } {}
    : E y x
    ( keep out y )
}

@ fourth ( Vec E ) out → v {
    : E g ( mk )
    : ~ E x g
    = . x other ( string_from `the other one changed, long enough for a heap buffer` )
    : E y x
    : ~ E z y
    ( vec_push [E] out z )
}

@ main → i {
    : ( Vec E ) out ( vec_new [E] )
    ( third out T )
    ( third out F )
    ( fourth out )
    : ( @ v ) go \ → v {
        : E g ( mk )
        : ~ E x g
        = . x under ( string_from `changed in a closure, long enough for a heap buffer` )
        : E y x
        ( keep out y )
    }
    ( go )
    : ~ i k 0
    ~ < k ( vec_len [E] out ) {
        : E e ( vec_at [E] out k )
        ( nurl_println ( string_data . e under ) )
        ( nurl_println ( string_data . e other ) )
        = k + k 1
    }
    ? != ( vec_len [E] out ) 4 { ( nurl_eprintln `probe check failed: an element is lost` ) } {}
    ^ 0
}
