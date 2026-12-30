// A new value put in an option that a call only borrows: the value is let go of after the call by
// its own name, and is the function's until then; the call takes two others and may panic.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: Mark { i n String s }

@ mark_share Mark m → Mark { ? == . m n 9 { ( panic `no` ) } {} ^ @ Mark { . m n ( string_clone . m s ) } }

@ start ? Mark m sink ( Vec String ) ups sink ( Vec String ) dns i k → i {
    ? == k 7 { ( panic `seven` ) } {}
    : i j ?? m { T x → . x n F → 0 }
    ^ + j + ( vec_len [String] ups ) ( vec_len [String] dns )
}

@ both Mark m sink ( Vec String ) ups sink ( Vec String ) dns i k → i { ^ ( start @ ?Mark { T ( mark_share m ) } ups dns k ) }

@ main → i {
    : Mark m @ Mark { 1 ( string_from `m` ) }
    ?? ( recover \ → v {
        ( nurl_println_int ( both m ( vec_new [String] ) ( vec_new [String] ) 1 ) )
        ( nurl_println_int ( both m ( vec_new [String] ) ( vec_new [String] ) 7 ) )
    } ) { T u → {} F e → { ( nurl_println `stopped` ) } }
    ^ 0
}
