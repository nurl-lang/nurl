// strings_reassigned_through_calls.nu — a binding given a call's value
// again and again (AGORA-1330). Each `=` adds what the call's value may be
// a lend of to the binding's pairs (mem_note_assign_lend): in place while
// the lists are plain (__pairs_add_in_place), by the zip and unzip
// otherwise. A call handed the binding itself keeps its earlier pairs; a
// call with no arguments has empty roots; an `=` in an arm keeps them too;
// a repeated call adds nothing new. The value handed back at the end is
// the binding's own: it runs clean under the sanitizer and the leak gate.

$ `stdlib/core/string.nu`

@ grow String p → String {
    : String q ( string_from `+` )
    ( string_push_str q ( string_data p ) )
    ^ q
}

@ join String p String r → String {
    : String q ( string_from ( string_data p ) )
    ( string_push_str q ( string_data r ) )
    ^ q
}

@ fresh → String { ^ ( string_from `fresh` ) }

@ build i n → String {
    : ~ String a ( string_from `a` )
    : String b ( string_from `b` )
    = a ( grow a )
    = a ( grow a )
    = a ( join a b )
    = a ( grow a )
    : ~ i k 0
    ~ < k n {
        ? > k 1 { = a ( grow a ) } { = a ( join a b ) }
        = k + k 1
    }
    ? > n 100 { = a ( fresh ) } {}
    = a ( join a b )
    ^ a
}

@ main → i {
    : String s ( build 4 )
    ( nurl_println ( string_data s ) )
    ( nurl_println_int ( string_len s ) )
    : String t ( build 200 )
    ( nurl_println ( string_data t ) )
    ^ 0
}
