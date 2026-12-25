// owned_slice_out_of_a_try_in_an_arm.nu — a slice that owns its elements, taken
// out of a result by a `\` or a `??` arm that hands it on, goes to who takes
// it: the arm that bound the payload does not release it. (AGORA-1727)

$ `stdlib/core/string.nu`

@ ms i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ made i k → ![String i {
    ? > k 1 { ^ @ ![String i { F 3 } } {}
    ^ @ ![String i { T [String | ( ms 1 ) ( ms 2 )] }
}

@ eat sink [String z → i { ^ + . z length ( string_len . z 0 ) }

@ in_a_block i k → !i i { : [String z { \ ( made k ) } ^ @ !i i { T ( eat z ) } }

@ in_an_argument i k → !i i { ^ @ !i i { T ( eat { \ ( made k ) } ) } }

@ of_a_match i k → i { : [String z ?? ( made k ) { T v → v F e → [String | ( ms e )] } ^ ( eat z ) }

@ shown ! i i r → v { ?? r { T n → ( nurl_println_int n ) F e → ( nurl_println_int - 0 e ) } }

@ main → i {
    ( shown ( in_a_block 1 ) )
    ( shown ( in_a_block 2 ) )
    ( shown ( in_an_argument 1 ) )
    ( shown ( in_an_argument 2 ) )
    ( nurl_println_int ( of_a_match 1 ) )
    ( nurl_println_int ( of_a_match 2 ) )
    ^ 0
}
