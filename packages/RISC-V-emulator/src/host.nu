// src/host.nu — the host's own streams, for a program run on the command
// line. The library uses nothing of this by itself: what a process writes
// goes where its embedder says.

$ `stdlib/core/posix.nu`
$ `stdlib/core/vec.nu`

& `c` @ nurl_fd_write i32 fd in *u buf i n → i

// An `output` for proc_new: the host's standard output and standard error.
@ host_output → ( @ i i ( Vec u ) ) { ^ \ i fd ( Vec u ) bytes → i { ( __host_write fd bytes ) } }

unsafe @ __host_write i fd ( Vec u ) bytes → i {
    : i done ( nurl_fd_write # i32 fd ( vec_data [u] bytes ) ( vec_len [u] bytes ) )
    ^ ? < done 0 -5 done  // EIO
}

// For a whole process that writes to pipes: from now on a write to one
// nobody reads is an error instead of the end.
unsafe @ host_outlives_pipes → v {
    : i pipe ( posix_const `SIGPIPE` )
    ? >= pipe 0 { ( signal # i32 pipe # *u ( posix_const `SIG_IGN` ) ) } {}
}
