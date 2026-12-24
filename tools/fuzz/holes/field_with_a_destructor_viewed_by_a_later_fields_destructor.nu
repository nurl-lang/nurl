// field_with_a_destructor_viewed_by_a_later_fields_destructor: two fields with destructors run them in the order they are declared: the later one read a view of what the first had released (AGORA-1535).
// Closed: refused where the value gains the view (self_views_order); declared the other way round it runs clean.
// map: §2.14 | A2 | rejected | - | a field with a destructor viewed by a later field's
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
