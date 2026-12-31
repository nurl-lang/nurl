// tests/progs/thread_ends.nu — what ends a program with threads. One thread
// computes for ever and one sleeps for an hour, while the argument says what
// the program ends by: `trap` or `exit`, on a third thread that main waits
// for, or `main`, which returns. Built twice by tests/threads_test.sh, native
// and wasm32-wasi with --threads.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/env.nu`

: ~ i g_turns 0

@ main → i {
    : String how ( env_arg 1 )
    : b traps ( string_starts_with how `trap` )
    ?? ( thread_spawn \ → v { ~ >= g_turns 0 { = g_turns & + g_turns 1 1023 } } ) { T _ → {} F _ → { ^ 90 } }
    ?? ( thread_spawn \ → v { ( sleep_ms 3600000 ) } ) { T _ → {} F _ → { ^ 91 } }
    ? ( string_starts_with how `main` ) { ( nurl_print `main returns\n` ) ^ 3 } {}
    ?? ( thread_spawn \ → v {
        ( sleep_ms 30 )
        ( nurl_print `the thread ends it\n` )
        ? traps { : ( Vec i ) none ( vec_new [i] ) ( nurl_print_int ( vec_at [i] none 3 ) ) } { ( env_exit 7 ) }
    } ) {
        T t → { : i _r ( thread_join t ) }
        F _ → { ^ 92 }
    }
    ( nurl_print `main went on\n` )
    ^ 0
}
