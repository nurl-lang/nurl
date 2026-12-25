// diag_result_literal_with_a_computed_tag.nu: the tag of a result literal is written `T` or `F` (AGORA-1566).
$ `stdlib/core/string.nu`

@ f b c String s → !String i { ^ @ !String i { c s } }

@ main → i { ^ ?? ( f F ( string_from `text` ) ) { T s → ( string_len s ) F e → e } }
