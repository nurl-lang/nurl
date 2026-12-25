// copy_of_a_borrowed_struct_given_a_fresh_field_and_a_number_in_a_nested_one_handed_back: `: ~ Outer t from  = . t list ( vec_clone … )  = . . t info n 5  ^ t`: t was copied on the way out and the fresh field released by nobody.
// map: §7.6 | A2 | runs-clean | - | AGORA-1611: a copy of a borrowed struct given a part of its own is handed back once, whole
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Inner { String name i n }
: Outer { Inner info i id ( Vec i ) list }

@ begin Outer from → Outer { : ~ Outer t from = . t list ( vec_clone [i] . from list ) = . . t info n 5 ^ t }

@ main → i { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 3 ) : Outer all @ Outer { @ Inner { ( string_from `a name long enough for the heap here` ) 1 } 2 v } { : Outer u ( begin all ) ( nurl_println_int + . . u info n ( vec_len [i] . u list ) ) } ( nurl_println_int . . all info n ) ^ 0 }
