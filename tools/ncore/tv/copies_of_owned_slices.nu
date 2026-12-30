// (AGORA-2051) Copies of owned slices whose elements own something: of texts, whose copy cannot
// panic, and of a type whose copy may, where what is made so far is in the panic journal. And of a
// struct with a text in it that it views.
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: Num { i n String s }

@ Num_share Num x → Num {
    ? == . x n 3 { ( panic `no copy` ) } {}
    ^ @ Num { . x n ( string_clone . x s ) }
}

@ Num_drop sink Num x → v { ? > . x n 99 { ( nurl_println `big` ) } {} }

: Bag { [Num all [String names s tag i k }

@ dup Bag b → i {
    : Bag c ( mem_dup b )
    ^ . c k
}

@ main → i {
    : Bag b @ Bag { [Num | @ Num { 1 ( string_from `one` ) } @ Num { 3 ( string_from `three` ) }] [String | ( string_from `a` ) ( string_from `b` )] `bag` 1 }
    ?? ( recover \ → v { ( nurl_println_int ( dup b ) ) } ) { T u → ( nurl_println `copied` ) F e → ( nurl_println `stopped` ) }
    ^ 0
}
