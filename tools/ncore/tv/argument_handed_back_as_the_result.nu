// argument_handed_back_as_the_result: a call that hands back one of the two
// values made for it. The other's destructor may panic, and the result has a
// journal entry of its own before that one runs (AGORA-1905;
// tools/ncore/tv/selftest.sh).
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ? == . h n 1 { ( nurl_panic `drop` ) } {} } }

@ make i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ first H a H b → H { ^ a }

@ keeps_the_first b c → i { : H q ( first ( make 2 ) ( make 1 ) ) ^ . q n }

@ main → i {
    ?? ( recover \ → v { ( nurl_println_int ( keeps_the_first T ) ) } ) { T u → { ^ 1 } F e → { ^ 0 } }
}
