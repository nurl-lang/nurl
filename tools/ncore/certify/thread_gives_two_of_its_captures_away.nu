// thread_gives_two_of_its_captures_away.nu — AGORA-1840: a thread's closure
// gives two captures away and reads a third after that. Certified: M.safe,
// M.leak.
$ `stdlib/core/string.nu`
$ `stdlib/std/thread.nu`

@ eat sink String a i j sink String s String t → v { ( nurl_println_int + + j ( string_len a ) + ( string_len s ) ( string_len t ) ) }

@ main → i {
    : String a ( string_from `another text it gives away` )
    : String s ( string_from `a text the closure gives away` )
    : String t ( string_from `one that stays with it` )
    : i k 3
    ?? ( thread_spawn_owned \ → v { ( eat a k s t ) ( nurl_println_int ( string_len t ) ) } ) { T h → { : i _j ( thread_join h ) } F _ → {} }
    ^ 0
}
