// slice_literal_element_made_before_a_checked_read_under_recover_runs_clean: `[String | ( string_from … ) . ( mks ) z . ss k ]` with k past the end of ss, under recover: the first two elements are the literal's own, and the third element's checked read panics before the buffer holds them.
// AGORA-1189 guard (CodeRabbit on github#2697): a slice literal's elements wait in its journal (__se_pend) for a later element that may panic, as a struct literal's fields do, and their registrations end once the buffer takes them.
// 627fabd9e: accepted, LeakSanitizer: the two Strings made before the panicking element.
// map: §7.6 | A2 | runs-clean | - | AGORA-1189 guard: a slice literal's elements made before an element whose slice read panics are released under recover
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ mks → [String {
    ^ [String | ( string_from `one fresh string long enough for a heap buffer` ) ( string_from `two` )]
}

@ mk [String ss i z i k → i {
    : [String tt [String | ( string_from `another fresh string long enough for a heap` ) . ( mks ) z . ss k]
    ^ . tt length
}

@ main → i {
    : [String ss [String | ( string_from `a fresh string long enough for a heap buffer` ) ( string_from `y` )]
    : !v PanicInfo r ( recover \ → v { ( nurl_println_int ( mk ss 0 9 ) ) } )
    ( nurl_println_int ( mk ss 0 1 ) )
    ^ 0
}
