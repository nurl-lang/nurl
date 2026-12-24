// field_with_a_destructor_viewed_by_an_earlier_fields_destructor_runs_clean: the viewing field is declared first, so its destructor runs while the viewed one is there (beside AGORA-1535).
// map: §2.14 | A2 | runs-clean | - | …declared the other way round
$ `stdlib/core/string.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_print . t v ) ( nurl_println_int . t n ) } }

: N { i n String own }

% Drop N { @ drop N t → v { ( nurl_print `N` ) ( nurl_println_int . t n ) } }

: L { Tk t N p }

@ mk → L {
    : N p @ N { 1 ( string_from `n one, on the heap, long` ) }
    : Tk t @ Tk { ( string_data . p own ) 1 }
    ^ @ L { t p }
}

@ main → i { : L l ( mk ) ( nurl_println `body` ) ^ 0 }
