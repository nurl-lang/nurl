// field_released_after_a_later_fields_destructor_panicked_runs_clean: the field kept for later is released on the unwind of the destructor that ran first (AGORA-1535).
// map: §2.14 | A2 | runs-clean | - | …where that destructor panics
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_println_int ( nurl_str_len . t v ) ) ( panic `in the destructor` ) } }

: L { String buf Tk t }

@ mkl → L { : String b ( string_from `a text long enough for the heap` ) : Tk t @ Tk { ( string_data b ) 1 } ^ @ L { b t } }

@ main → i { ?? ( recover \ → v { : L l ( mkl ) } ) { T _ → ( nurl_println `ok` ) F e → { ( nurl_println `caught` ) } } ^ 0 }
