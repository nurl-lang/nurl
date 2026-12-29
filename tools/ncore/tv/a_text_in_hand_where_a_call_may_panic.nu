// (AGORA-2043) `run` may run under a `recover`, and `may` panics on some runs. selftest.sh has
// `run` make a raw text and keep it in its register: over the call of `may` it is no slot's,
// so the unwind would lose it.
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ may i n → i { ? > n 5 { ( panic `more than five` ) } {} ^ n }

@ run s a i n → i { ^ + ( may n ) ( nurl_str_len a ) }

@ main → i {
    ?? ( recover \ → v { : i k ( run ( nurl_str_cat `a` `b` ) 1 ) ( nurl_print ( nurl_str_int k ) ) } ) { T u → {} F e → {} }
    ^ 0
}
