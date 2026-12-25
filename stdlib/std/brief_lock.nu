// stdlib/std/brief_lock.nu — a lock in one word, for library code that holds
// it for a few instructions: never across a call that waits, allocates much or
// runs anybody else's code. 0: free.
//
// Whoever finds it held tries again, and lets other threads run after a while:
// the holder's may be one of them. (stdlib/std/thread.nu's Locked is the lock
// for everything else: a fiber parks on it, and it knows its holder.)

$ `stdlib/std/atomic.nu`

& `c` @ nurl_sleep_blocking_ms i ms → i

@ __brief_wait * u word → v {
    : ~ i tries 0
    ~ != 0 ( nurl_atomic_i64_swap word 1 ) {
        = tries + tries 1
        ? == 0 % tries 100 { : i _s ( nurl_sleep_blocking_ms 0 ) } {}
    }
}

inline @ _brief_lock * u word → v { ? != 0 ( nurl_atomic_i64_swap word 1 ) { ( __brief_wait word ) } {} }

inline @ _brief_unlock * u word → v { ( nurl_atomic_i64_store_release word 0 ) }
