// field_viewed_by_a_later_fields_destructor_runs_clean: a struct released its fields in order, so `buf` was freed and then `Tk`'s destructor read its view of it: use after free (AGORA-1535).
// Closed: a field that runs no code of the program's own is released after the last one whose destructor may read a view (__glue_order). The destructors run in the order the fields are declared.
// map: §2.14 | A2 | runs-clean | - | a text field a later field's destructor views, released after it
$ `stdlib/core/string.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_print . t v ) ( nurl_println_int . t n ) } }

: N { i n String own }

% Drop N { @ drop N t → v { ( nurl_print `N` ) ( nurl_println_int . t n ) } }

: L { String a N p String b Tk t String c N q }

@ mk → L {
    : String a ( string_from `text a long enough for the heap ` ) : String b ( string_from `text b long enough for the heap ` ) : String c ( string_from `text c long enough for the heap ` )
    : Tk t @ Tk { ( string_data b ) 1 }
    ^ @ L { a @ N { 1 ( string_from `n one, on the heap` ) } b t c @ N { 2 ( string_from `n two, on the heap` ) } }
}

@ main → i { : L l ( mk ) ( nurl_println `body` ) ^ 0 }
