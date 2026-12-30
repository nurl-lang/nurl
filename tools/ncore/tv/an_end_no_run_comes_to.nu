// (AGORA-2140) Lines that say no run comes there, `unreachable`: behind a panic, behind a function
// that ends in one, and past a match that has asked for every value of an option and of an enum.
$ `stdlib/std/panic.nu`

: | Way { Up i Down i Off }

@ no_way i n → v { ( panic `no way` ) }

@ held i n → i { ? > n 5 { ( panic `too many` ) } {} ^ n }

@ given i n → i { ? > n 5 { ( no_way n ) } {} ^ n }

@ asked ? i x → i { ?? x { T n → { ^ n } F → { ^ 0 } } }

@ way Way w → i { ?? w { Up n → { ^ n } Down n → { ^ - 0 n } Off → { ^ 0 } } }

@ main → i {
    ( nurl_println_int + ( held 1 ) ( given 2 ) )
    ( nurl_println_int ( asked @ ?i { T 3 } ) )
    ( nurl_println_int + ( way @ Way { Up 4 } ) + ( way @ Way { Down 1 } ) ( way @ Way { Off } ) )
    ^ 0
}
