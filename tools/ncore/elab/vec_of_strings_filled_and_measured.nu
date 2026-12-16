// A `Vec` of `String`s filled by pushes of fresh Strings and measured: C.Elab reads the element type by the name it has (`tyR`, `tyOf`), and pushes each owner as it is (AGORA-1187).
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ main → i {
    : ( Vec String ) names ( vec_new [String] )
    ( vec_push [String] names ( string_from `ada` ) )
    ( vec_push [String] names ( string_from `grace` ) )
    ^ - ( vec_len [String] names ) 2
}
