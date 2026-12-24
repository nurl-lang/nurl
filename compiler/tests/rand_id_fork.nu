// rand_id_fork.nu — a forked child draws identifiers of its own
// (stdlib/std/random.nu): it has its parent's memory, the ones not handed
// out yet too.
//
// requires: live

$ `stdlib/core/posix.nu`
$ `stdlib/std/random.nu`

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
        : i n ( write to # *u id 8 )
        ( _exit # i32 ? == n 8 0 1 )
    } {}
    : i ours ( rand_id64 )
    : i n ( read from # *u id 8 )
    : *i status ( zalloc [i] 1 )
    : i32 _p ( waitpid pid # *u status # i32 0 )
    ( nurl_println ? == n 8 `the child answered` `no answer` )
    ( nurl_println ? == ours . id 0 `the same identifier` `two identifiers` )
    ( nurl_free # s fds )
    ( nurl_free # s id )
    ( nurl_free # s status )
    ^ 0
}
