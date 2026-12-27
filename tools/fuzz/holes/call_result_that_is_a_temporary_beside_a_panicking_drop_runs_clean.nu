// call_result_that_is_a_temporary_beside_a_panicking_drop_runs_clean: a call hands back one of the two values made for it, and the destructor of the other panics.
// Closed: the result was released by its journal entry and again by the unwinding.
// map: §7.2 | A2 | runs-clean | - | the journal of a call's temporaries is settled before the first of them is released: the result has one entry
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `drop ` ) ( nurl_print_int . h n ) ( nurl_print ` ` ) ( nurl_println ( string_data . h t ) ) ? == . h n 1 { ( nurl_panic `in the destructor` ) } {} } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ second H a H b → H { ^ b }

@ main → i {
    ?? ( recover \ → v { : H r ( second ( mk 1 ) ( mk 2 ) ) ( nurl_println_int . r n ) } ) { T u → {} F e → { ( nurl_println `caught` ) } }
    ^ 0
}
