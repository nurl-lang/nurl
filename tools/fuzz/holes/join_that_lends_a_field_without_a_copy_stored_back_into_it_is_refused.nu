// join_that_lends_a_field_without_a_copy_stored_back_into_it_is_refused: `= . w c ? > k 0 ( mk ) . w c`, the field of a type with a destructor and no clone
// Closed (AGORA-1487): the store releases the field's old value, which the join hands back on one run; a join's own answer is asked at a field as it is at a binding.
// main b9286bdd8: AddressSanitizer: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | AGORA-1487: a join stored into a field
$ `stdlib/core/string.nu`

: H { String s }

% Drop H { @ drop sink H h → v { ( nurl_println `drop` ) } }

: W { i n H c }

@ mk → H { ^ @ H { ( string_from `a string on the heap` ) } }

@ go i k → i {
    : ~ W w @ W { 1 ( mk ) }
    = . w c ? > k 0 ( mk ) . w c
    ^ ( string_len . . w c s )
}

@ main → i { ( nurl_println_int + ( go 1 ) ( go 0 ) ) ^ 0 }
