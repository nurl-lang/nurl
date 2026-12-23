// print_buf_two_threads.nu — two threads that capture their output at the
// same time (nurl_print_buf_start / nurl_print_buf_stop).
//
// The capture is the process's: a frame gets what any thread prints while
// it is the innermost one, so whose text lands where is not defined. The
// buffer behind it is one block that grows and is cut back, and both used to
// happen beside the print lock: a crash, a "stack overflow" of a stack two
// deep, or text on stdout that belongs to a capture. Now every byte
// printed is in exactly one capture.
//
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`

@ main → i {
    : Atomic bytes ( atomic_new 0 )
    : ( @ v ) work \ → v {
        : ~ i k 0
        ~ < k 20000 {
            ( nurl_print_buf_start )
            ( nurl_print `0123456789012345678901234567890123456789` )
            : s got ( nurl_print_buf_stop )
            ( atomic_add bytes ( nurl_str_len got ) )
            = k + k 1
        }
    }
    ?? ( thread_spawn work ) {
        T a → {
            ( work )
            ( thread_join a )
        }
        F _ → { ( nurl_println `no thread` ) }
    }
    ( nurl_print `captured of 1600000: ` )
    ( nurl_println_int ( atomic_load bytes ) )
    ^ 0
}
