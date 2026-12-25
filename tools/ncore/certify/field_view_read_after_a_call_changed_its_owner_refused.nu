// (AGORA-1676) The call stores a number and gives the struct another value
// too: the view of its field ends there.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Meter { String name i seen ( Vec i ) log }

@ note inout Meter m → v {
    = . m seen + . m seen 1
    = m @ Meter { ( string_from `another name` ) 0 ( vec_new [i] ) }
}

@ read inout Meter m → i {
    : s t ( string_data . m name )
    ( note m )
    ^ ( nurl_str_len t )
}

@ main → i {
    : ~ Meter m @ Meter { ( string_from `a name on the heap` ) 7 ( vec_new [i] ) }
    ^ ( read m )
}
