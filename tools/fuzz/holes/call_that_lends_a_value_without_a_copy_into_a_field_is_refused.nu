// call_that_lends_a_value_without_a_copy_into_a_field_is_refused: `= . w c ( id e )`, e a local of a type with a destructor and no clone, id handing its argument back
// Closed (AGORA-1487): the struct drops what it holds and e drops it too; judged at module end on the callee's final summary, as a literal's field `@ W { 1 ( id e ) }` is.
// main b9286bdd8: AddressSanitizer: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | AGORA-1487: a call's lend stored into a field
$ `stdlib/core/string.nu`

: H { String s }

% Drop H { @ drop sink H h → v { ( nurl_println `drop` ) } }

: W { i n H c }

@ mk → H { ^ @ H { ( string_from `a string on the heap` ) } }

@ id H x → H { ^ x }

@ main → i {
    : ~ W w @ W { 1 ( mk ) }
    : H e ( mk )
    = . w c ( id e )
    ( nurl_println_int ( string_len . . w c s ) )
    ^ 0
}
