// (AGORA-1676) A number stored into one field of a struct while a view of
// another is held: by the function itself, by one it calls, and through a
// parameter that takes the number `inout`.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Meter { String name i seen ( Vec i ) log }

@ note inout Meter m → v { = . m seen + . m seen 1 }

@ step inout i k → v { = k + k 1 }

@ read inout Meter m → i {
    : s t ( string_data . m name )
    = . m seen 0
    ( note m )
    ( step . m seen )
    ? == . m seen 2 { ^ ( nurl_str_len t ) } {}
    ^ 0
}

@ main → i {
    : ~ Meter m @ Meter { ( string_from `a name on the heap` ) 7 ( vec_new [i] ) }
    ^ - ( read m ) 18
}
