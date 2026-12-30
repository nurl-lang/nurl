$ `stdlib/core/io.nu`
$ `src/dev.nu`
// The argument words of a recorded launch are addresses.
@ main → i {
    : GpuKit kit ( gk_open 0 )
    : ~ GkLaunch l ( gk_launch_none kit )
    ( vec_push [i] . l args 4096 )
    ^ 0
}
