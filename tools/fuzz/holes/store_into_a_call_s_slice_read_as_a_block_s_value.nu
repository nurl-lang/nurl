// store_into_a_call_s_slice_read_as_a_block_s_value: `: String r { = . ( mks ) z ( string_from … ) }`: the value of a store into a slice a call made, read after the store, when that slice is released as the store ends.
// An assignment is a statement. An enclosing block or arm takes no value from its target.
// 5fdd95456: accepted, ASan: heap-use-after-free reading r (the String freed with the slice).
// map: §7.6 | A2 | rejected | - | AGORA-1189 guard: the value of a store into a call's slice, which dies with the slice, cannot be read
$ `stdlib/core/string.nu`

@ mks → [String {
    ^ [String | ( string_from `one fresh string long enough for a heap buffer` ) ( string_from `two` )]
}

@ mk i z → i {
    : String r { = . ( mks ) z ( string_from `a third fresh string long enough for the heap` ) }
    ( nurl_println ( string_data r ) )
    ^ 1
}

@ main → i {
    ( nurl_println_int ( mk 0 ) )
    ^ 0
}
