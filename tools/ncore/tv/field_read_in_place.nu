// (AGORA-1943) A field of an owning value read in place, through its address: `f` in
// a slot with a drop flag, `g` in one with none, which gives its value up whole.
// selftest.sh reads the field again past the release, by itself, as a part of it, and
// as a part of the whole, and writes over it.
$ `stdlib/core/string.nu`

: W { String t i n }

@ eat sink W w → i { ^ . w n }

@ look String t → i { ^ ( string_len t ) }

@ f i n → i {
    : W w @ W { ( string_from `x` ) n }
    : i k ( look . w t )
    ? > n 3 { ^ ( eat w ) } {}
    ^ k
}

@ g i n → i {
    : W w @ W { ( string_from `x` ) n }
    : i k ( look . w t )
    ^ + k ( eat w )
}

@ main → i { ^ + ( f 1 ) ( g 2 ) }
