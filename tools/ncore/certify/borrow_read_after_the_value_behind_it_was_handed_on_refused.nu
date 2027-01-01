// A name that is a borrow of `head` on one path and a value of its own on
// another (AGORA-2201), read after `head` was given to a Vec: refused.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ clean i n → i {
    : String head ( string_from `abc` )
    : ~ String body head
    : ( Vec String ) w ( vec_new [String] )
    ? > n 2 {
        : String inner ( string_from `ab` )
        = body inner
    } {}
    ( vec_push [String] w head )
    ^ ( string_len body )
}

@ main → i { ^ - ( clean 3 ) 2 }
