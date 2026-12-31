// A name that is a borrow on one path and a value of the function's own on
// another (AGORA-2201): a cursor over a parameter given a value of its own in a
// block, and once more after a read of it. It has an owner beside it, and is a
// borrow always.
$ `stdlib/core/string.nu`

@ clean String t b f → i {
    : ~ String body t
    ? > ( string_len t ) 2 {
        : String inner ( string_from `ab` )
        = body inner
    } {}
    : i n ( string_len body )
    ? f { = body ( string_from `abcd` ) } {}
    ^ + n ( string_len body )
}

@ main → i {
    : String d ( string_from `zzz` )
    ^ - + ( clean d T ) ( clean d F ) 10
}
