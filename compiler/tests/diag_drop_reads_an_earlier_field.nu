// A field's destructor reads a view of an earlier field with a destructor of its own (AGORA-1535).
$ `stdlib/core/string.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_print . t v ) ( nurl_println_int . t n ) } }

: N { i n String own }

% Drop N { @ drop N t → v { ( nurl_print `N` ) ( nurl_println_int . t n ) } }

: L { N p Tk t }

@ mk → L {
    : N p @ N { 1 ( string_from `n one, on the heap, long` ) }
    : Tk t @ Tk { ( string_data . p own ) 1 }
    ^ @ L { p t }
}

@ main → i { : L l ( mk ) ( nurl_println `body` ) ^ 0 }
