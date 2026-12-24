// diag_inout_borrow_of_a_plain_struct_replaced.nu — a `: ~` second name of a
// struct that has a copy shares the local's value, which the local releases:
// handed `inout` to a function that gives it, or a field of it, a new value, the
// old one would be released twice. A value with a `% Drop` of its own moves to
// the second name there (inout_borrow_takeover). (AGORA-1772)

$ `stdlib/core/string.nu`

: Mm { String t i n }

: | Ee { Aa String Bb i }

@ mk → Mm { ^ @ Mm { ( string_from `old` ) 1 } }

@ set inout Mm x → v { = . x t ( string_from `new` ) }

@ set_all inout Mm x → v { = x ( mk ) }

@ set_enum inout Ee x → v { = x @ Ee { Bb 1 } }

@ field → v { : Mm m ( mk ) : ~ Mm h m ( set h ) ( nurl_println ( string_data . h t ) ) }

@ whole → v { : ~ Mm m ( mk ) : ~ Mm h m ( set_all h ) }

@ taken sink Mm m → v { : ~ Mm h m ( set h ) }

@ enum_value → v { : Ee e @ Ee { Aa ( string_from `old` ) } : ~ Ee h e ( set_enum h ) }

@ main → i {
    ( field ) ( whole ) ( taken ( mk ) ) ( enum_value )
    ^ 0
}
