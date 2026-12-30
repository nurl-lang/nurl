// A function that answers through an owner cell (AGORA-1286) and names its
// fresh Vec or String: the call's temporary only passes the value on, so the
// term binds it at its name, one further on for the cell.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ pick ( Vec i ) a i k → ( Vec i ) {
    ? == k 0 { ^ a } {}
    : ( Vec i ) f ( vec_new [i] )
    ( vec_push [i] f 7 )
    ^ f
}

@ named String a i k → String {
    ? == k 0 { ^ a } {}
    : String f ( string_from `ab` )
    ( string_push_str f `c` )
    ^ f
}

@ main → i {
    : ( Vec i ) o ( vec_new [i] )
    ( vec_push [i] o 1 )
    ( vec_push [i] o 2 )
    : ( Vec i ) x ( pick o 3 )
    : ( Vec i ) y ( pick o 0 )
    : String s ( string_from `s` )
    : String n ( named s 1 )
    // 1 + 2 + 3
    ^ - + + ( vec_len [i] x ) ( vec_len [i] y ) ( string_len n ) 6
}
