// A closure whose code changes a struct it is handed, in place (AGORA-1553): its type's interface takes the struct `inout`, as a function of the program does, so the caller lends its owner and reads it afresh after the call.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: App { String name i n }

@ main → i {
    : App app @ App { ( string_from `a` ) 1 }
    : ( @ v App ) g \ App x → v {
        : String nm . x name
        ( string_push_str nm `bcd` )
    }
    ( g app )
    ( g app )
    ^ - ( string_len . app name ) 7
}
