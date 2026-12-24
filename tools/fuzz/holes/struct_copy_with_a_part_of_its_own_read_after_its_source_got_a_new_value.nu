// struct_copy_with_a_part_of_its_own_read_after_its_source_got_a_new_value: the
// 'b' of 'c' is the old one of 'm', which goes where 'm' is given another value:
// 'c' is not that value any more, so nothing hands it over.
// map: §2.2 | A2 | rejected | - | a copy of a struct given a part of its own does not take the old value over when its source is replaced (AGORA-1488)
$ `stdlib/core/string.nu`

: W { String a String b i n }

@ text → String { ^ ( string_from `a text of its own, long enough` ) }

@ main → i {
    : ~ W m @ W { ( text ) ( text ) 1 }
    : ~ W c m
    = . c a ( text )
    = m @ W { ( text ) ( text ) 1 }
    ( nurl_println ( string_data . c b ) )
    ^ 0
}
