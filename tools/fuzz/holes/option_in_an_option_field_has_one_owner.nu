// option_in_an_option_field_has_one_owner: a struct with a field `? ? String`, or
// a result in place of either wrap, is an owner: dropped once, copied whole, its
// payload lent to a match and copied where it outlives the struct.
// map: §7.6 | A2 | runs-clean | - | AGORA-1493: such a struct was never dropped, and a payload out of one a container lends was released twice

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: W { ? ? String o String s }
: R { ! ? String i r }

@ text → String { ^ ( string_from `a text long enough for the heap` ) }

@ mkw → W { ^ @ W { @ ?? String { T @ ?String { T ( text ) } } ( text ) } }

@ out ( Vec W ) v → String {
    ?? . ( vec_at [W] v 0 ) o { T p → { ?? p { T t → { ^ t } F → {} } } F → {} }
    ^ ( text )
}

@ main → i {
    : ( Vec W ) v ( vec_new [W] )
    ( vec_push [W] v ( mkw ) )
    : W c ( mem_dup ( vec_at [W] v 0 ) )
    : String a ( out v )
    : String b ( out v )
    : R r @ R { @ !?String i { T @ ?String { T ( text ) } } }
    : ~ i n + ( string_len a ) + ( string_len b ) ( string_len . c s )
    ?? . r r { T p → { ?? p { T t → { = n + n ( string_len t ) } F → {} } } F e → {} }
    ?? . c o { T p → { ?? p { T t → { = n + n ( string_len t ) } F → {} } } F → {} }
    ( nurl_println_int n )
    ^ 0
}
