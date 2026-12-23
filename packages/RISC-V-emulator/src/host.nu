// src/host.nu — the host's own streams, for a program run on the command
// line. The library uses nothing of this by itself: what a process writes
// goes where its embedder says.

$ `stdlib/core/posix.nu`
$ `stdlib/core/vec.nu`

& `c` @ nurl_fd_write i32 fd in *u buf i n → i

& `c` @ nurl_fd_read i32 fd *u buf i n → i

// An `input` for proc_new: the host's standard input.
@ host_input → ( @ i i ( Vec u ) ) { ^ \ i n ( Vec u ) out → i { ( __host_read n out ) } }

unsafe @ __host_read i n ( Vec u ) out → i {
    : ( Vec u ) got ( vec_zeroed [u] n )
    : i done ( nurl_fd_read # i32 0 ( vec_data [u] got ) n )
    ? < done 0 { ^ - 0 ( __linux_error ( nurl_errno_get ) ) } {}
    ( vec_truncate [u] got done )
    ( vec_extend [u] out got )
    ^ done
}

// An `output` for proc_new: the host's standard output and standard error.
@ host_output → ( @ i i ( Vec u ) ) { ^ \ i fd ( Vec u ) bytes → i { ( __host_write fd bytes ) } }

unsafe @ __host_write i fd ( Vec u ) bytes → i {
    : i done ( nurl_fd_write # i32 fd ( vec_data [u] bytes ) ( vec_len [u] bytes ) )
    ^ ? < done 0 - 0 ( __linux_error ( nurl_errno_get ) ) done
}

// Linux's number for what the host says went wrong. Up to ERANGE the numbers
// are Unix's and the same everywhere; of the later ones EAGAIN matters here.
@ __linux_error i e → i {
    ? == e ( posix_const `EAGAIN` ) { ^ 11 } {}
    ^ ? & >= e 1 <= e 34 e 5  // EIO
}

// For a whole process that writes to pipes: from now on a write to one
// nobody reads is an error instead of the end.
unsafe @ host_outlives_pipes → v {
    : i pipe ( posix_const `SIGPIPE` )
    ? >= pipe 0 { ( signal # i32 pipe # *u ( posix_const `SIG_IGN` ) ) } {}
}
