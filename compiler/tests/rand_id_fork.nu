// rand_id_fork.nu — a forked child draws identifiers of its own
// (stdlib/std/random.nu): it has its parent's memory, the ones not handed
// out yet too.
//
// requires: live

$ `stdlib/core/posix.nu`
$ `stdlib/std/random.nu`

// The 8 bytes at `id`, through a call that may do a part of them.
unsafe @ all_of * i id ( @ i * u i ) part → i {
    : ~ i n 0
    : ~ i got 1
    ~ & > got 0 < n 8 { = got ( part # *u + # i id n - 8 n ) = n + n got }
    ^ n
}

unsafe @ main → i {
    : i _first ( rand_id64 )
    : *i fds ( zalloc [i] 1 )
    // (Windows has neither.)
    ? != # i ( pipe # *u fds ) 0 {
        ( nurl_free # s fds )
        ( nurl_println `no pipe, no fork` )
        ^ 0
    } {}
    : i both . fds 0
    : i32 from # i32 & both 4294967295
    : i32 to # i32 >> both 32
    : i32 pid ( fork )
    ? < # i pid 0 {
        : i32 _a ( close from )
        : i32 _b ( close to )
        ( nurl_free # s fds )
        ( nurl_println `no fork` )
        ^ 1
    } {}
    : *i id ( zalloc [i] 1 )
    ? == # i pid 0 {
        = . id 0 ( rand_id64 )
        ( _exit # i32 ? == ( all_of id \ * u at i left → i { ^ ( nurl_fd_write to at left ) } ) 8 0 1 )
    } {}
    : i ours ( rand_id64 )
    : i n ( all_of id \ * u at i left → i { ^ ( nurl_fd_read from at left ) } )
    : *i status ( zalloc [i] 1 )
    : i32 _p ( nurl_waitpid pid # *u status # i32 0 )
    ( nurl_println ? == n 8 `the child answered` `no answer` )
    ( nurl_println ? == ours . id 0 `the same identifier` `two identifiers` )
    ( nurl_free # s fds )
    ( nurl_free # s id )
    ( nurl_free # s status )
    ^ 0
}
