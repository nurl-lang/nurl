// thread_gives_a_capture_away_and_so_does_a_closure_run_here.nu — AGORA-1840:
// a function spawns one run-once closure and runs another of the same type.
// Each value meets an interface of its own. Certified: M.safe, M.leak.
$ `stdlib/core/string.nu`
$ `stdlib/std/thread.nu`

@ eat sink String a → v { ( nurl_println_int ( string_len a ) ) }

@ main → i {
    : String s ( string_from `a text the thread gives away` )
    : !Thread ThreadErr r ( thread_spawn_owned \ → v { ( eat s ) } )
    ?? r { T t → { : i _j ( thread_join t ) } F _ → {} }
    : String a ( string_from `a text given away here` )
    : ( @ v ) f \ → v { ( eat a ) }
    ( f )
    ^ 0
}
