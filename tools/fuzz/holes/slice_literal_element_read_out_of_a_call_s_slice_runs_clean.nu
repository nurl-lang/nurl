// slice_literal_element_read_out_of_a_call_s_slice_runs_clean: `[String | . ( mks ) z ]`: the element is a String copied out of a slice a call made.
// AGORA-1189 guard (found on the way to the review of github#2697): the read's copy is the element's own by the read's bit (h266), as a struct literal's field is, so the literal takes it over rather than copying it again.
// 627fabd9e: accepted, LeakSanitizer: the read's copy, copied a second time into the buffer.
// map: §7.6 | A2 | runs-clean | - | AGORA-1189 guard: a slice literal's element read out of a call's slice is taken over, not copied twice
$ `stdlib/core/string.nu`

@ mks → [String {
    ^ [String | ( string_from `one fresh string long enough for a heap buffer` ) ( string_from `two` )]
}

@ mk i z → i {
    : [String ss [String | . ( mks ) z]
    ^ . ss length
}

@ main → i {
    ( nurl_println_int ( mk 0 ) )
    ( nurl_println_int ( mk 1 ) )
    ^ 0
}
