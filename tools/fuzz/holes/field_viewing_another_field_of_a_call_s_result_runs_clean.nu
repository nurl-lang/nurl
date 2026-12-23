// field_viewing_another_field_of_a_call_s_result_runs_clean: AGORA-1475: `( us . ( mk ) t )` and `: Tk x . ( mk ) t`, t with a destructor and no copy, holding a view of the result's field `buf`
// Such a field stays in the result, which lives to the end of the scope: taken out, with `buf` dropped at the read, its view was read after it was freed.
// map: §7.6 | A2 | runs-clean | - | AGORA-1475: a field with no copy that views another field of a call's result is lent out of it
$ `stdlib/core/string.nu`

: Tk { s v String o }

% Drop Tk { @ drop Tk t → v { ( nurl_println ( string_data . t o ) ) } }

: L { String buf Tk t i k }

@ mk → L {
    : String b ( string_from `a text long enough for the heap` )
    : Tk t @ Tk { ( string_data b ) ( string_from `dropped` ) }
    ^ @ L { b t 1 }
}

@ us Tk t → i { ^ ( nurl_str_len . t v ) }

@ main → i {
    ( nurl_println_int ( us . ( mk ) t ) )
    ( nurl_println_int ( nurl_str_len . . ( mk ) t v ) )
    : Tk x . ( mk ) t
    ( nurl_println_int ( us x ) )
    ^ 0
}
