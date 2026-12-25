// diag_option_literal_with_a_computed_tag.nu: over a value that owns memory the tag is written `T` or `F` (AGORA-1566).
$ `stdlib/core/string.nu`

@ f b c String s → ?String { ^ @ ?String { c s } }

@ main → i { ^ ?? ( f F ( string_from `text` ) ) { T s → ( string_len s ) F → 0 } }
