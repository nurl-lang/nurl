// value_without_a_copy_given_a_part_of_itself_is_refused: `= c ( kid c )`, kid handing back `( vec_at [C] . x kids 0 )`, C a tree whose nodes hold a value with a destructor and no clone
// Closed (AGORA-1487): the old value is released by the `=`, and the part of it that was handed back with it; a value with a copy is copied in there, one with none is refused.
// main b9286bdd8: AddressSanitizer: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | AGORA-1487: a part of the binding's own value
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { String s }

% Drop H { @ drop sink H h → v { ( nurl_println `drop` ) } }

: C { H h ( Vec C ) kids }

@ mk i n → C {
    : ( Vec C ) kids ( vec_new [C] )
    ? > n 0 { ( vec_push [C] kids ( mk - n 1 ) ) } {}
    ^ @ C { @ H { ( string_from `a string on the heap` ) } kids }
}

@ kid C x → C { ^ ( vec_at [C] . x kids 0 ) }

@ main → i {
    : ~ C c ( mk 2 )
    = c ( kid c )
    ( nurl_println_int ( string_len . . c h s ) )
    ^ 0
}
