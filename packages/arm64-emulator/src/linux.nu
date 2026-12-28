// src/linux.nu — syscall dispatch on svc: x8 = the syscall number.
//
// The minimal set (freestanding guests): write (64), exit (93),
// exit_group (94); anything else returned -ENOSYS.
//
// The rest, driven by `qemu-aarch64 -strace` on a real static
// glibc binary (Debian busybox-static): enough of the Linux syscall
// surface for glibc's startup and busybox's echo/uname/cat/ls:
//
//   memory:   brk (214), mmap (222), munmap (215), mprotect (226)
//   ids:      getpid/gettid (172/178), getuid/geteuid/getgid/getegid
//             (174..177) → 1000, setuid/setgid (146/144) → 0,
//             set_tid_address (96) → the pid
//   startup:  set_robust_list (99) and rseq (293) → -ENOSYS (qemu
//             answers ENOSYS for these too), prlimit64 (261) with
//             RLIMIT_STACK = {8 MiB, infinity} as qemu reports,
//             getrandom (278), uname (160) with machine = aarch64,
//             prctl (167) → 0, readlinkat (78) with /proc/self/exe,
//             ioctl (29) → -ENOTTY (qemu on a non-tty answers the
//             same), rt_sigaction (134) → 0, rt_sigprocmask (135) → 0,
//             clock_gettime (113)
//   files:    openat (56), close (57), read (63), readv (65),
//             write (64), writev (66), lseek (62), newfstatat (79),
//             fstat (80), getdents64 (61), readlinkat (78), getcwd
//             (17), chdir (49), faccessat (48), fcntl (25) — all
//             against the --root directory, read-only (guestfs.nu)
//
// fstat on fds 0/1/2 asks the HOST about the real descriptor
// (fs_fstat), so `ls` sees the same stdout kind qemu's reference run
// sees. Writes to fds ≥ 3 return -EBADF: the root is read-only.
//
// With Machine.capture set (the test harness), writes are appended to
// the out/err buffers instead of going to the host, byte-exact.
// Without capture, fd 2 goes through nurl_eprint, which takes a C
// string: an interior NUL truncates that write — a documented
// limitation of the safe stdlib's stderr surface (stdout is
// byte-exact through write_bytes).
//
// Unknown numbers still return -ENOSYS (38); the first 64 distinct
// ones are collected in bad_syscalls and reported to stderr when the
// machine stops (machine_report).

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/sysinfo.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/random.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `cpu.nu`
$ `mem.nu`
$ `machine.nu`
$ `files.nu`
$ `signal.nu`
$ `room.nu`
$ `guestfs.nu`
$ `elf.nu`
$ `load.nu`

: i LINUX_ENOSYS 38
: i LINUX_EBADF 9
: i LINUX_EMFILE 24
: i LINUX_EBUSY 16
: i LINUX_ENETUNREACH 101
: i LINUX_EFAULT 14
: i LINUX_EINVAL 22
: i LINUX_ENOTTY 25
: i LINUX_EROFS 30
: i LINUX_ENOMEM 12
: i LINUX_ENOENT 2
: i LINUX_ENOTDIR 20
: i LINUX_EISDIR 21
: i LINUX_EIO 5
: i LINUX_ENXIO 6
: i LINUX_ELOOP 40
: i LINUX_ERANGE 34
: i LINUX_ESPIPE 29
: i LINUX_EACCES 13
: i LINUX_EAGAIN 11
: i LINUX_EEXIST 17
: i LINUX_EPIPE 32
: i LINUX_ECHILD 10
: i LINUX_ENOEXEC 8
: i LINUX_EAFNOSUPPORT 97
: i LINUX_EPROTONOSUPPORT 93
: i LINUX_EINPROGRESS 115
: i LINUX_ENOTCONN 107
: i LINUX_EISCONN 106
: i LINUX_ETIMEDOUT 110

: i AF_INET 2
: i AF_INET6 10
: i SOCK_STREAM 1
: i SOCK_DGRAM 2
: i SOCK_NONBLOCK 0x800
: i SOCK_CLOEXEC 0x80000
: i SOL_SOCKET 1
: i SO_ERROR 4

: i CLONE_VM 0x100
: i CLONE_FS 0x200
: i CLONE_FILES 0x400
: i CLONE_VFORK 0x4000
: i CLONE_SIGHAND 0x800
: i CLONE_THREAD 0x10000
: i CLONE_SYSVSEM 0x40000
: i CLONE_SETTLS 0x80000
: i CLONE_PARENT_SETTID 0x100000
: i CLONE_CHILD_CLEARTID 0x200000
: i CLONE_CHILD_SETTID 0x1000000
: i EFD_SEMAPHORE 1
: i EFD_NONBLOCK 0x800
: i EFD_CLOEXEC 0x80000
: i FUTEX_WAIT 0
: i FUTEX_WAKE 1
: i FUTEX_WAIT_BITSET 9
: i FUTEX_WAKE_BITSET 10

: i AT_FDCWD -100
: i AT_SYMLINK_NOFOLLOW 0x100
: i AT_EMPTY_PATH 0x1000
: i O_ACCMODE 3
: i O_CREAT 0x40
: i O_EXCL 0x80
: i O_TRUNC 0x200
: i O_APPEND 0x400
// these two are other bits than on x86-64
: i O_DIRECTORY 0x4000
: i O_NOFOLLOW 0x8000
: i MAP_FIXED 0x10
: i RLIMIT_STACK 3

// ── --strace: per-syscall logging (qemu -strace style) ────────────
// Hex helper local to this file (interp.nu's em_hex is not importable
// here — interp imports linux, not the other way round).
@ lhex String o i v → v {
    ( string_push_str o `0x` )
    : ~ i k 15
    : ~ b started F
    ~ >= k 0 {
        : i d & >> v * k 4 15
        ? | started != d 0 {
            ( string_push_char o ? < d 10 + 48 d + 87 d )
            = started T
        } {}
        = k - k 1
    }
    ? ! started { ( string_push_char o 48 ) } {}
}

// Read a NUL-terminated guest string (bounded at 256 bytes) for
// --strace path logging.
@ guest_str inout Machine m i addr → String {
    : String s ( string_new )
    : ~ i k 0
    ~ < k 256 {
        ? ! ( mem_ok . m mem + addr k 1 ) { ^ s } {}
        : i c ( mem_r8 . m mem + addr k )
        ? == c 0 { ^ s } {}
        ( string_push_char s c )
        = k + k 1
    }
    ^ s
}

@ linux_syscall inout Machine m → v {
    : i nr ( cpu_rz . m cpu 8 )
    = . m links 0
    : i a0 ( cpu_rz . m cpu 0 )
    : i a1 ( cpu_rz . m cpu 1 )
    : i a2 ( cpu_rz . m cpu 2 )
    : i a3 ( cpu_rz . m cpu 3 )
    : i a4 ( cpu_rz . m cpu 4 )
    : i a5 ( cpu_rz . m cpu 5 )
    ?? nr {
        17 → { ( sys_getcwd m ) }
        23 → { ( sys_dup m ) }
        24 → { ( sys_dup3 m ) }
        72 → { ( sys_pselect6 m ) }
        102 → { ( sys_itimer m F ) }
        103 → { ( sys_itimer m T ) }
        129 → { ( sys_kill m ) }
        130 → { ( sys_tkill m -1 a0 a1 ) }
        131 → { ( sys_tkill m a0 a1 a2 ) }
        133 → { ( sys_rt_sigsuspend m ) }
        136 → { ( sys_rt_sigpending m ) }
        139 → { ( signal_return m ) }
        32 → { ( sys_flock m ) }
        34 → { ( sys_mkdirat m ) }
        38 → { ( sys_renameat m 0 ) }
        46 → { ( sys_ftruncate m ) }
        82 → { ( sys_fsync m ) }
        83 → { ( sys_fsync m ) }
        276 → { ( sys_renameat m a4 ) }
        35 → { ( sys_unlinkat m ) }
        36 → { ( sys_symlinkat m ) }
        59 → { ( sys_pipe2 m ) }
        123 → { ( sys_sched_getaffinity m ) }
        132 → { ( sys_sigaltstack m ) }
        260 → { ( sys_wait4 m ) }
        25 → { ( sys_fcntl m ) }
        29 → { ( sys_ioctl m ) }
        48 → { ( sys_faccessat m ) }
        49 → { ( sys_chdir m ) }
        56 → { ( sys_openat m ) }
        57 → { ( sys_close m ) }
        61 → { ( sys_getdents64 m ) }
        62 → { ( sys_lseek m ) }
        63 → { ( sys_read m ) }
        64 → { ( sys_write m ) }
        65 → { ( sys_readv m ) }
        66 → { ( sys_writev m ) }
        67 → { ( sys_pread64 m ) }
        68 → { ( sys_pwrite64 m ) }
        69 → { ( sys_preadv m ) }
        70 → { ( sys_pwritev m ) }
        71 → { ( sys_sendfile m ) }
        78 → { ( sys_readlinkat m ) }
        79 → { ( sys_newfstatat m ) }
        80 → { ( sys_fstat m ) }
        19 → { ( sys_eventfd2 m ) }
        93 → { ( sys_exit m ) }
        94 → { ( sys_exit_group m ) }
        96 → { ( sys_set_tid_address m ) }
        98 → { ( sys_futex m ) }
        99 → { ( sys_enosys_silent m ) }
        101 → { ( sys_sleep m a0 F a1 ) }
        113 → { ( sys_clock_gettime m ) }
        114 → { ( sys_clock_getres m ) }
        115 → { ( sys_sleep m a2 != & a1 1 0 a3 ) }
        124 → { ( cpu_wz . m cpu 0 0 ) = . m yielded T }
        134 → { ( sys_rt_sigaction m ) }
        135 → { ( sys_rt_sigprocmask m ) }
        144 → { ( sys_setid m ) }
        146 → { ( sys_setid m ) }
        160 → { ( sys_uname m ) }
        167 → { ( sys_prctl m ) }
        172 → { ( sys_getpid m ) }
        173 → { ( sys_getppid m ) }
        174 → { ( sys_getuid m ) }
        175 → { ( sys_getuid m ) }
        176 → { ( sys_getuid m ) }
        177 → { ( sys_getuid m ) }
        178 → { ( sys_gettid m ) }
        198 → { ( sys_socket m ) }
        203 → { ( sys_connect m ) }
        204 → { ( sys_getsockname m ) }
        205 → { ( sys_getpeername m ) }
        206 → { ( sys_sendto m ) }
        207 → { ( sys_recvfrom m ) }
        208 → { ( sys_setsockopt m ) }
        209 → { ( sys_getsockopt m ) }
        214 → { ( sys_brk m ) }
        220 → { ( sys_clone m ) }
        221 → { ( sys_execve m ) }
        215 → { ( sys_munmap m ) }
        222 → { ( sys_mmap m ) }
        226 → { ( sys_mprotect m ) }
        227 → { ( sys_msync m ) }
        261 → { ( sys_prlimit64 m ) }
        278 → { ( sys_getrandom m ) }
        293 → { ( sys_enosys_silent m ) }
        73 → { ( sys_ppoll m ) }
        169 → { ( sys_gettimeofday m ) }
        233 → { ( sys_madvise m ) }
        _ → { ( sys_unknown m nr ) }
    }
    ? & . m strace != . . m cpu pend_op 3 {
        : String line ( string_new )
        ( string_push_str line `svc tid=` )
        ( string_push_int line . . m cpu tid )
        ( string_push_str line ` nr=` )
        ( string_push_int line nr )
        // file syscalls also log the guest path (rootfs debugging)
        ? | == nr 56 == nr 79 {
            ( string_push_str line ` path="` )
            ( string_push_str line ( string_data ( guest_str m a1 ) ) )
            ( string_push_char line 34 )
        } {}
        ( string_push_str line ` (` )
        ( lhex line a0 )
        ( string_push_char line 44 )
        ( lhex line a1 )
        ( string_push_char line 44 )
        ( lhex line a2 )
        ( string_push_char line 44 )
        ( lhex line a3 )
        ( string_push_char line 44 )
        ( lhex line a4 )
        ( string_push_char line 44 )
        ( lhex line a5 )
        ( string_push_str line `) = ` )
        ( string_push_int line ( cpu_rz . m cpu 0 ) )
        ( nurl_eprintln ( string_data line ) )
    } {}
}

// ── write / writev ────────────────────────────────────────────────

// Copy count bytes from guest buf to the host's standard output (kind 4) or
// standard error (5); with capture set, append them to out/err instead.
@ write_std_bytes inout Machine m i kind ( Vec u ) data → v {
    ? . m capture {
        ? == kind 4 { ( vec_extend [u] . m out data ) } { ( vec_extend [u] . m err data ) }
        ^ v
    } {}
    ? == kind 4 { ( write_bytes data ) } { ( ewrite_stderr data ) }
}

@ fd_kind Machine m i fd → i {
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → { ^ 0 }
        T f → { ^ . f kind }
    }
}

// A read or write on a socket is recvfrom or sendto without an address: they
// take their arguments from the registers, so those are lent for the call.
@ sock_transfer inout Machine m i buf i count b sending → i {
    : ( Vec i ) kept ( vec_new [i] )
    : ~ i k 0
    ~ < k 6 {
        ( vec_push [i] kept ( cpu_rz . m cpu k ) )
        = k + k 1
    }
    ( cpu_wz . m cpu 1 buf )
    ( cpu_wz . m cpu 2 count )
    ( cpu_wz . m cpu 3 0 )
    ( cpu_wz . m cpu 4 0 )
    ( cpu_wz . m cpu 5 0 )
    ? sending { ( sys_sendto m ) } { ( sys_recvfrom m ) }
    : i r ( cpu_rz . m cpu 0 )
    = k 0
    ~ < k 6 {
        ( cpu_wz . m cpu k ( vec_at [i] kept k ) )
        = k + k 1
    }
    ^ r
}

// Write to whatever fd is; a byte count or a negative errno. When it parked
// the thread (a full pipe), pend_op says so and the registers are untouched.
@ fd_write inout Machine m i fd i buf i count → i {
    ? | < count 0 ! ( mem_ok . m mem buf count ) { ^ - 0 LINUX_EFAULT } {}
    : ~ i pdir 0
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → { = pdir . f pdir }
    }
    ?? ( fd_kind m fd ) {
        4 → {
            ( write_std_bytes m 4 ( mem_read_vec . m mem buf count ) )
            ^ count
        }
        5 → {
            ( write_std_bytes m 5 ( mem_read_vec . m mem buf count ) )
            ^ count
        }
        6 → { ^ ( sock_transfer m buf count T ) }
        7 → { ^ ( efd_write m fd buf count ) }
        9 → { ^ ? == pdir 1 ( pipe_write m fd buf count ) - 0 LINUX_EBADF }
        11 → { ^ ( file_write m fd buf count ) }
        _ → { ^ - 0 LINUX_EBADF }
    }
}

@ sys_write inout Machine m → v {
    // Clear a park marker from a previous yield (a re-executed write
    // starts fresh); the argument registers must stay untouched
    // across a park — see sys_read.
    = . . m cpu pend_op 0
    : i r ( fd_write m ( cpu_rz . m cpu 0 ) ( cpu_rz . m cpu 1 ) ( cpu_rz . m cpu 2 ) )
    ? == . . m cpu pend_op 0 { ( cpu_wz . m cpu 0 r ) } {}
}

// The answer of a call that moves several pieces: what was moved before one
// failed is reported, and the failure is left for the next call to find.
@ moved_or i total i err → i { ^ ? > total 0 total err }

// Take back the decision to wait: the call has something to answer already.
@ unpark inout Machine m → v {
    ? == . . m cpu pend_op 0 { ^ v } {}
    = . . m cpu tstate 0
    = . . m cpu pend_op 0
    = . . m cpu wait_fd -1
    = . . m cpu pc + . . m cpu pc 4
}

// The elements in order, until one is taken in part. On a pipe or a socket the
// call ends after the first that is not empty: a later one might have to wait,
// and what was written before it could not be reported.
@ sys_writev inout Machine m → v { ( fd_vector m T ) }

@ fd_vector inout Machine m b writing → v {
    = . . m cpu pend_op 0
    : i fd ( cpu_rz . m cpu 0 )
    : i iovp ( cpu_rz . m cpu 1 )
    : i iovcnt ( cpu_rz . m cpu 2 )
    ? | < iovcnt 0 > iovcnt 1024 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    ? ! ( mem_ok . m mem iovp * iovcnt 16 ) { ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v } {}
    : i kind ( fd_kind m fd )
    ? == kind 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v } {}
    : b once | | == kind 6 == kind 9 & == kind 3 ! writing
    : ~ i total 0
    : ~ i k 0
    ~ < k iovcnt {
        : i base ( mem_r64 . m mem + iovp * k 16 )
        : i len ( mem_r64 . m mem + + iovp * k 16 8 )
        ? < len 0 { ( cpu_wz . m cpu 0 ( moved_or total - 0 LINUX_EINVAL ) ) ^ v } {}
        = k + k 1
        ? > len 0 {
            : i r ? writing ( fd_write m fd base len ) ( read_fd_into m fd base len )
            ? & != . . m cpu pend_op 0 > total 0 { ( unpark m ) ( cpu_wz . m cpu 0 total ) ^ v } {}
            ? != . . m cpu pend_op 0 { ^ v } {}
            ? < r 0 {
                ( cpu_wz . m cpu 0 ? > total 0 total r )
                ^ v
            } {}
            = total + total r
            ? | once < r len { = k iovcnt } {}
        } {}
    }
    ( cpu_wz . m cpu 0 total )
}

// preadv (69) / pwritev (70) — zig cc writes its clang response
// file with pwritev and reads files positionally with preadv. The
// position is arg3 (x3); arg4 is the high half, always 0 on this
// 64-bit target (qemu's target_to_host_low_high agrees) and is
// ignored here. Positional semantics: the fd's own offset is NOT
// moved; element k lands at pos + the bytes already transferred.
// Scope: regular files only (kind 1 read / kind 11 write) — pipes,
// sockets and stdio answer EBADF (the kernel says ESPIPE; read_fd_at
// already answers EBADF for them, kept consistent). A short transfer
// stops the vector like readv/writev do.
@ sys_preadv inout Machine m → v {
    = . . m cpu pend_op 0
    : i fd ( cpu_rz . m cpu 0 )
    : i iovp ( cpu_rz . m cpu 1 )
    : i iovcnt ( cpu_rz . m cpu 2 )
    : i pos ( cpu_rz . m cpu 3 )
    ? | | <= iovcnt 0 > iovcnt 1024 < pos 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v
    } {}
    : ~ i total 0
    : ~ i k 0
    : ~ b going T
    ~ & going < k iovcnt {
        ? ! ( mem_ok . m mem + iovp * k 16 16 ) {
            ( cpu_wz . m cpu 0 ( moved_or total - 0 LINUX_EFAULT ) ) ^ v
        } {}
        : i base ( mem_r64 . m mem + iovp * k 16 )
        : i len ( mem_r64 . m mem + + iovp * k 16 8 )
        ? < len 0 { ( cpu_wz . m cpu 0 ( moved_or total - 0 LINUX_EINVAL ) ) ^ v } {}
        ? > len 0 {
            : i r ( read_fd_at m fd base len + pos total )
            ? < r 0 { ( cpu_wz . m cpu 0 ( moved_or total r ) ) ^ v } {}
            = total + total r
            ? < r len { = going F } {}
        } {}
        = k + k 1
    }
    ( cpu_wz . m cpu 0 total )
}

@ sys_pwritev inout Machine m → v {
    = . . m cpu pend_op 0
    : i fd ( cpu_rz . m cpu 0 )
    : i iovp ( cpu_rz . m cpu 1 )
    : i iovcnt ( cpu_rz . m cpu 2 )
    : i pos ( cpu_rz . m cpu 3 )
    ? | | <= iovcnt 0 > iovcnt 1024 < pos 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v
    } {}
    : ~ i total 0
    : ~ i k 0
    : ~ b going T
    ~ & going < k iovcnt {
        ? ! ( mem_ok . m mem + iovp * k 16 16 ) {
            ( cpu_wz . m cpu 0 ( moved_or total - 0 LINUX_EFAULT ) ) ^ v
        } {}
        : i base ( mem_r64 . m mem + iovp * k 16 )
        : i len ( mem_r64 . m mem + + iovp * k 16 8 )
        ? < len 0 { ( cpu_wz . m cpu 0 ( moved_or total - 0 LINUX_EINVAL ) ) ^ v } {}
        ? > len 0 {
            : i r ( file_write_at m fd base len + pos total )
            ? < r 0 { ( cpu_wz . m cpu 0 ( moved_or total r ) ) ^ v } {}
            = total + total r
            ? < r len { = going F } {}
        } {}
        = k + k 1
    }
    ( cpu_wz . m cpu 0 total )
}

// fd 2 without capture: through nurl_eprint (C string — see the header).
@ ewrite_stderr ( Vec u ) data → v {
    : String s ( string_from_vec data )
    ( nurl_eprint ( string_data s ) )
}

// ── read / readv ──────────────────────────────────────────────────

// Read up to count bytes from fd into guest buf; answers the byte
// count or a negative errno. Directories answer -EISDIR.
@ read_fd_into inout Machine m i fd i buf i count → i {
    ? ! ( mem_ok . m mem buf count ) { ^ - 0 LINUX_EFAULT } {}
    : ~ i pdir 0
    : ~ i ofd 0
    : ~ i flags 0
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → {
            = pdir . f pdir
            = ofd . f ofd
            = flags . f flags
        }
    }
    ?? ( fd_kind m fd ) {
        2 → { ^ - 0 LINUX_EISDIR }
        3 → { ^ ( stdin_read m buf count ) }
        6 → { ^ ( sock_transfer m buf count F ) }
        7 → { ^ ( efd_read m fd buf count ) }
        9 → { ^ ? == pdir 0 ( pipe_read m fd buf count ) - 0 LINUX_EBADF }
        1 → {}
        11 → {}
        _ → { ^ - 0 LINUX_EBADF }
    }
    : i pos ( ofd_pos m ofd )
    : i r ( read_fd_at m fd buf count pos )
    ? > r 0 { ( ofd_set_pos m ofd + pos r ) } {}
    ^ r
}

// The host's standard input, a line at a time, for a program that asks at a
// terminal must not wait for more than was typed. What a guest did not take
// waits for the next read, of any process.
@ stdin_read inout Machine m i buf i count → i {
    ? . m capture { ^ 0 } {}
    : i held ( locked_apply [SysState i] . m sys \ inout SysState s → i { ^ ( vec_len [u] . s typed ) } )
    ? == held 0 {
        : String line ( string_new )
        ? ! ( bufreader_read_line_raw . m input line ) { ^ 0 } {}
        : ( Vec u ) bytes ( vec_new [u] )
        : ~ i k 0
        ~ < k ( string_len line ) {
            ( vec_push [u] bytes # u ( string_get line k ) )
            = k + k 1
        }
        ( locked_update [SysState] . m sys \ inout SysState s → v { ( vec_extend [u] . s typed bytes ) } )
    } {}
    : ( Vec u ) got ( locked_apply [SysState ( Vec u )] . m sys \ inout SysState s → ( Vec u ) {
        : ( Vec u ) out ( vec_new [u] )
        : ( Vec u ) rest ( vec_new [u] )
        : ~ i k 0
        ~ < k ( vec_len [u] . s typed ) {
            ? < k count { ( vec_push [u] out ( vec_at [u] . s typed k ) ) } { ( vec_push [u] rest ( vec_at [u] . s typed k ) ) }
            = k + k 1
        }
        = . s typed rest
        ^ out
    } )
    : b ok ( mem_write_bytes . m mem buf got 0 ( vec_len [u] got ) )
    ^ ( vec_len [u] got )
}

// pread64: like read but at an explicit offset that does not
// move the file position (ld.so uses it to re-read ELF headers).
@ read_fd_at inout Machine m i fd i buf i count i pos → i {
    ( shared_sync m )
    : ~ i body 0
    : ~ i flags 0
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → {
            = body . f body
            = flags . f flags
        }
    }
    : i kind ( fd_kind m fd )
    ? == kind 2 { ^ - 0 LINUX_EISDIR } {}
    ? == kind 0 { ^ - 0 LINUX_EBADF } {}
    ? & != kind 1 != kind 11 { ^ - 0 LINUX_ESPIPE } {}
    ? == & flags O_ACCMODE 1 { ^ - 0 LINUX_EBADF } {}
    ? < pos 0 { ^ - 0 LINUX_EINVAL } {}
    ? ! ( mem_ok . m mem buf count ) { ^ - 0 LINUX_EFAULT } {}
    : ( Vec u ) got ( body_read m body pos count )
    : i n ( vec_len [u] got )
    ? > n 0 { : b ok ( mem_write_bytes . m mem buf got 0 n ) } {}
    ^ n
}

@ sys_pread64 inout Machine m → v {
    : i count ( cpu_rz . m cpu 2 )
    ? < count 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    ? == count 0 { ( cpu_wz . m cpu 0 0 ) ^ v } {}
    ( cpu_wz . m cpu 0 ( read_fd_at m ( cpu_rz . m cpu 0 ) ( cpu_rz . m cpu 1 ) count ( cpu_rz . m cpu 3 ) ) )
}

// pwrite64 (68): the positional single-buffer write — file_write_at
// at arg3, the fd's own offset untouched (added with the
// pread64/preadv number fix; zig's file writes go through pwritev,
// but the sibling completes the family).
@ sys_pwrite64 inout Machine m → v {
    : i count ( cpu_rz . m cpu 2 )
    ? < count 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    ? == count 0 { ( cpu_wz . m cpu 0 0 ) ^ v } {}
    ( cpu_wz . m cpu 0 ( file_write_at m ( cpu_rz . m cpu 0 ) ( cpu_rz . m cpu 1 ) count ( cpu_rz . m cpu 3 ) ) )
}

@ sys_read inout Machine m → v {
    // Clear a park marker from a previous yield: a re-executed read
    // (PC was rewound to the svc) starts fresh. The argument
    // registers must stay untouched across a park so the re-executed
    // svc re-reads them — writing pipe_read's park-time placeholder
    // here would destroy the fd argument (the busybox sh
    // command-substitution bug: the re-executed read saw fd=0).
    = . . m cpu pend_op 0
    : i fd ( cpu_rz . m cpu 0 )
    : i buf ( cpu_rz . m cpu 1 )
    : i count ( cpu_rz . m cpu 2 )
    ? < count 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    ? == count 0 { ( cpu_wz . m cpu 0 0 ) ^ v } {}
    : i r ( read_fd_into m fd buf count )
    ? == . . m cpu pend_op 0 { ( cpu_wz . m cpu 0 r ) } {}
    // parked (PC rewound): x0-x2 keep the syscall args for the
    // re-execution
}

// sendfile (71): from a regular file to anything that can be written.
@ sys_sendfile inout Machine m → v {
    : i out_fd ( cpu_rz . m cpu 0 )
    : i in_fd ( cpu_rz . m cpu 1 )
    : i offp ( cpu_rz . m cpu 2 )
    : i count ( cpu_rz . m cpu 3 )
    : i kind ( fd_kind m in_fd )
    : i out ( fd_kind m out_fd )
    // a pipe might have to wait in the middle; the guest copies by itself then
    ? | | < count 0 & != kind 1 != kind 11 | == out 9 == out 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v
    } {}
    : ~ i mode 0
    ? & != offp 0 ! ( mem_ok . m mem offp 8 ) { ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v } {}
    : ~ i ofd 0
    : ~ i body 0
    ?? ( vec_get [GuestFd] . m fds in_fd ) {
        F → {}
        T f → {
            = ofd . f ofd
            = body . f body
            = mode & . f flags O_ACCMODE
        }
    }
    ? == mode 1 { ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v } {}
    ( shared_sync m )
    : i pos ? == offp 0 ( ofd_pos m ofd ) ( mem_r64 . m mem offp )
    ? < pos 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    : ( Vec u ) data ( body_read m body pos ? < count 1048576 count 1048576 )
    : i n ( vec_len [u] data )
    ? > n 0 {
        ? | == out 4 == out 5 { ( write_std_bytes m out data ) } {
            ? != out 11 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
            : i r ( file_append_vec m out_fd data )
            ? < r 0 { ( cpu_wz . m cpu 0 r ) ^ v } {}
        }
        ? == offp 0 { ( ofd_set_pos m ofd + pos n ) } { ( mem_w64 . m mem offp + pos n ) }
    } {}
    ( cpu_wz . m cpu 0 n )
}

@ sys_readv inout Machine m → v { ( fd_vector m F ) }

// ── openat / close / lseek ────────────────────────────────────────

@ sys_openat inout Machine m → v {
    : i dirfd ( cpu_rz . m cpu 0 )
    : i pathp ( cpu_rz . m cpu 1 )
    : i flags ( cpu_rz . m cpu 2 )
    // without a writable area (--tmp/--home) the root is the only
    // area and read-only: the write-flag refusal happens before the
    // path is read, exactly as before the writable areas existed
    ? & & == ( string_len . m tmp ) 0 == ( string_len . m home ) 0 | | | != & flags O_ACCMODE 0 != & flags O_CREAT 0 != & flags O_TRUNC 0 != & flags O_APPEND 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EROFS ) ^ v
    } {}
    ?? ( gf_read_str m pathp 4096 ) {
        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
        T path → {
            ?? ( gf_dir_base m dirfd path ) {
                F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
                T abs → {
                    ? ( gf_in_writable m abs ) {
                        ( sys_open_area m abs flags ( gf_writable_root m abs ) ( gf_writable_rel m abs ) )
                    } {
                        // the root area stays read-only
                        ? | | | != & flags O_ACCMODE 0 != & flags O_CREAT 0 != & flags O_TRUNC 0 != & flags O_APPEND 0 {
                            ( cpu_wz . m cpu 0 - 0 LINUX_EROFS ) ^ v
                        } {}
                        : b nofollow != & flags O_NOFOLLOW 0
                        : b follow ? nofollow F T
                        ?? ( gf_resolve m abs follow ) {
                            F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
                            T gp → { ( sys_open_resolved m gp flags ) }
                        }
                    }
                }
            }
        }
    }
}

// ── the writable areas (/tmp, $HOME) ──────────────────────
// openat under a writable area (guest /tmp or /home/guest): confined
// to the area's host directory, read-write. O_CREAT creates the
// final component (the walk allows it to be missing); O_EXCL with
// O_CREAT refuses an existing file; O_TRUNC truncates through the
// host. `area` is the area's host root and `rel` the path inside it.

@ sys_open_area inout Machine m String abs i flags String area String rel → v {
    : b nofollow != & flags O_NOFOLLOW 0
    : b follow ? nofollow F T
    : b create != & flags O_CREAT 0
    ? & create != & flags O_DIRECTORY 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    // before anything is made or emptied
    ? < ( gf_fd_alloc m ) 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EMFILE ) ^ v } {}
    ?? ( gf_resolve_area m area rel follow create ) {
        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
        T gp → {
            : ~ GFPath g2 gp
            // where it is, whatever links led there
            = . g2 guest ( gf_in_area ? ( gf_in_tmp m abs ) `/tmp` `/home/guest` . gp guest )
            ?? ( fs_lstat ( string_data . g2 host ) ) {
                F e → {
                    // missing final component: O_CREAT creates it
                    ? ! create { ( cpu_wz . m cpu 0 - 0 LINUX_ENOENT ) ^ v } {}
                    // `name/` can only be a directory, and open makes none
                    ? ( gf_wants_dir rel ) { ( cpu_wz . m cpu 0 - 0 LINUX_EISDIR ) ^ v } {}
                    ?? ( write_file ( string_data . g2 host ) `` ) {
                        F e2 → { ( cpu_wz . m cpu 0 - 0 LINUX_EIO ) }
                        T _ → { ( sys_open_tmp_file m g2 flags ) }
                    }
                }
                T st → {
                    ? & create != & flags O_EXCL 0 {
                        ( cpu_wz . m cpu 0 - 0 LINUX_EEXIST ) ^ v
                    } {}
                    ? ( stat_is_dir st ) {
                        ( sys_open_dir m g2 st flags )
                    } {
                        ? ( stat_is_file st ) {
                            ( sys_open_tmp_file m g2 flags )
                        } {
                            // a link here is one O_NOFOLLOW has caught
                            ( cpu_wz . m cpu 0 - 0 ? ( stat_is_symlink st ) LINUX_ELOOP LINUX_ENXIO )
                        }
                    }
                }
            }
        }
    }
}

@ sys_open_tmp_file inout Machine m GFPath gp i flags → v {
    ?? ( fs_lstat ( string_data . gp host ) ) {
        F e2 → { ( cpu_wz . m cpu 0 - 0 LINUX_EIO ) }
        T st → { ( sys_open_body m gp st flags 11 ) }
    }
}

// a descriptor of a regular file: 1 for reading only, 11 in a writable area
@ sys_open_body inout Machine m GFPath gp FileStat st i flags i kind → v {
    ? != & flags O_DIRECTORY 0 { ( cpu_wz . m cpu 0 - 0 LINUX_ENOTDIR ) ^ v } {}
    ( shared_sync m )
    : i body ( body_open m . gp host )
    ? < body 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EACCES ) ^ v } {}
    // everybody who has the file open sees it empty
    ? & == kind 11 != & flags O_TRUNC 0 {
        ? < ( body_truncate m body 0 ) 0 {
            : i r ( body_close m body )
            ( cpu_wz . m cpu 0 - 0 LINUX_EIO )
            ^ v
        } {}
    } {}
    : i fd ( gf_fd_alloc m )
    ? < fd 0 {
        : i r ( body_close m body )
        ( cpu_wz . m cpu 0 - 0 LINUX_EMFILE )
        ^ v
    } {}
    : GuestFd g ( guest_fd_new )
    = . g kind kind
    = . g flags flags
    = . g body body
    = . g st ( gstat_from st )
    = . g path ( string_clone . gp guest )
    = . g ofd ( sys_ofd_new m ( string_clone . gp host ) body != & flags O_APPEND 0 )
    = . g sflags ? != & flags 0x80000 0 2 0
    ( vec_set [GuestFd] . m fds fd g )
    ( cpu_wz . m cpu 0 fd )
}

// Write count bytes at an absolute position of a file (pwrite's semantics: the
// descriptor's own position stays). Answers the byte count or a negative errno.
@ file_write_at inout Machine m i fd i buf i count i pos → i {
    ? | < count 0 ! ( mem_ok . m mem buf count ) { ^ - 0 LINUX_EFAULT } {}
    ^ ( file_write_vec m fd ( mem_read_vec . m mem buf count ) pos )
}

@ file_write_vec inout Machine m i fd ( Vec u ) data i pos → i {
    : i count ( vec_len [u] data )
    : ~ i flags 0
    : ~ i body 0
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → {
            = flags . f flags
            = body . f body
        }
    }
    ? | != ( fd_kind m fd ) 11 == & flags O_ACCMODE 0 { ^ - 0 LINUX_EBADF } {}
    ? == count 0 { ^ 0 } {}
    ? < pos 0 { ^ - 0 LINUX_EINVAL } {}
    // what was written through a mapping before this comes first, and the
    // mappings show it afterwards
    ( shared_sync m )
    : i r ( body_write m body pos data )
    ( shared_sync m )
    ? < r 0 { ^ - 0 LINUX_EIO } {}
    ^ count
}

// at the descriptor's position, or with O_APPEND at the end
@ file_append_vec inout Machine m i fd ( Vec u ) data → i {
    : ~ i body 0
    : ~ i ofd 0
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → {
            = body . f body
            = ofd . f ofd
        }
    }
    : i pos ? ( ofd_append m ofd ) ( body_size m body ) ( ofd_pos m ofd )
    : i r ( file_write_vec m fd data pos )
    ? > r 0 { ( ofd_set_pos m ofd + pos r ) } {}
    ^ r
}

@ file_write inout Machine m i fd i buf i count → i {
    ^ ( file_append_vec m fd ( mem_read_vec . m mem buf count ) )
}

// unlinkat: a file, or with AT_REMOVEDIR an empty directory, in a writable
// area. The root area is read-only.
@ sys_unlinkat inout Machine m → v {
    : b dir != & ( cpu_rz . m cpu 2 ) 0x200 0
    ?? ( writable_name m ( cpu_rz . m cpu 0 ) ( cpu_rz . m cpu 1 ) F ) {
        F e → { ( cpu_wz . m cpu 0 e ) }
        T gp → {
            : s host ( string_data . gp host )
            : ~ b isdir F
            ?? ( fs_lstat host ) {
                T st → { = isdir ( stat_is_dir st ) }
                F e → {}
            }
            ? & dir ! isdir { ( cpu_wz . m cpu 0 - 0 LINUX_ENOTDIR ) ^ v } {}
            ? & ! dir isdir { ( cpu_wz . m cpu 0 - 0 LINUX_EISDIR ) ^ v } {}
            ? dir {
                // the host says "other" for one that is not empty
                ?? ( dir_list host ) {
                    F e → { ( cpu_wz . m cpu 0 - 0 ( io_errno e ) ) ^ v }
                    T names → { ? > ( vec_len [String] names ) 0 { ( cpu_wz . m cpu 0 - 0 39 ) ^ v } {} }
                }
                ?? ( dir_remove host ) {
                    F e → { ( cpu_wz . m cpu 0 - 0 ( io_errno e ) ) }
                    T _ → {
                        ( dir_moved m . gp guest ( string_new ) )
                        ( dir_moved m ( gf_in_root m . gp host ) ( string_new ) )
                        ( cpu_wz . m cpu 0 0 )
                    }
                }
                ^ v
            } {}
            // it may have another name, by which it is read later
            ( shared_sync m )
            : i failed ( bodies_sync m )
            ( body_other_name m . gp host ( gf_host_area m . gp host ) )
            ?? ( file_delete host ) {
                F e → { ( cpu_wz . m cpu 0 - 0 ( io_errno e ) ) }
                T _ → {
                    ( body_renamed m . gp host ( string_new ) )
                    ( cpu_wz . m cpu 0 0 )
                }
            }
        }
    }
}

@ sys_mkdir_at inout Machine m i dirfd i pathp → v {
    ?? ( gf_read_str m pathp 4096 ) {
        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
        T path → {
            ?? ( gf_dir_base m dirfd path ) {
                F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
                T abs → {
                    ? ! ( gf_in_writable m abs ) {
                        ( cpu_wz . m cpu 0 - 0 LINUX_EROFS ) ^ v
                    } {}
                    // follow_final=F (an existing final symlink is
                    // EEXIST, not followed), allow_missing=T (the
                    // final component is what we create; missing
                    // parents still fail the walk with ENOENT)
                    ?? ( gf_resolve_area m ( gf_writable_root m abs ) ( gf_writable_rel m abs ) F T ) {
                        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
                        T gp → {
                            ?? ( fs_lstat ( string_data . gp host ) ) {
                                T st → { ( cpu_wz . m cpu 0 - 0 LINUX_EEXIST ) }
                                F → {
                                    ?? ( dir_create ( string_data . gp host ) ) {
                                        T _ → { ( cpu_wz . m cpu 0 0 ) }
                                        F e2 → { ( cpu_wz . m cpu 0 - 0 LINUX_EIO ) }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@ sys_mkdirat inout Machine m → v {
    ( sys_mkdir_at m ( cpu_rz . m cpu 0 ) ( cpu_rz . m cpu 1 ) )
}

// sched_getaffinity (123): report the host's online-CPU mask, matching
// the qemu-user reference byte-for-byte on this host. The reference
// passes the call through to the host kernel (qemu 8.2.2 linux-user/
// syscall.c): the raw syscall returns cpumask_size() in BYTES (8 on
// this host — not 0; the glibc wrapper is what returns 0), the mask
// is the calling process's host affinity (contiguous 0..n-1 here),
// len must be a multiple of 8 (qemu's own check) and at least
// cpumask_size (the kernel's check) — both -EINVAL otherwise.
// Approximations, documented: the pid argument is accepted but
// ignored (always our own mask), and the mask is synthesized as
// contiguous bits 0..sys_cpu_count-1 — byte-exact vs the reference
// whenever the host affinity is contiguous (true here; a host with a
// non-contiguous cpuset would diverge in mask content only).
// sys_cpu_count is the safe stdlib wrapper (stdlib/std/sysinfo.nu) —
// no new FFI.
@ sys_sched_getaffinity inout Machine m → v {
    : i len ( cpu_rz . m cpu 1 )
    : i buf ( cpu_rz . m cpu 2 )
    ? != & len 7 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    : i n ( sys_cpu_count )
    : i csize * / + n 63 64 8
    ? < len csize { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    ? ! ( mem_ok . m mem buf csize ) { ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v } {}
    : ~ i k 0
    ~ < k csize {
        : ~ i byte 0
        : ~ i b 0
        ~ < b 8 {
            ? < + * k 8 b n { = byte | byte << 1 b } {}
            = b + b 1
        }
        ( mem_w8 . m mem + buf k byte )
        = k + k 1
    }
    ( cpu_wz . m cpu 0 csize )
}

@ sys_open_resolved inout Machine m GFPath gp i flags → v {
    ?? ( fs_lstat ( string_data . gp host ) ) {
        F e → { ( cpu_wz . m cpu 0 - 0 LINUX_ENOENT ) }
        T st → {
            ? ( stat_is_dir st ) {
                ( sys_open_dir m gp st flags )
            } {
                ? ( stat_is_file st ) {
                    ( sys_open_file m gp st flags )
                } {
                    // a symlink here means O_NOFOLLOW caught it; device
                    // nodes, fifos and sockets cannot be opened on a
                    // read-only root
                    ? ( stat_is_symlink st ) {
                        ( cpu_wz . m cpu 0 - 0 LINUX_ELOOP )
                    } {
                        ( cpu_wz . m cpu 0 - 0 LINUX_ENXIO )
                    }
                }
            }
        }
    }
}

@ sys_open_dir inout Machine m GFPath gp FileStat st i flags → v {
    ? | != & flags O_ACCMODE 0 != & flags O_CREAT 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EISDIR ) ^ v } {}
    ?? ( dir_list ( string_data . gp host ) ) {
        F e → { ( cpu_wz . m cpu 0 - 0 LINUX_EIO ) }
        T names → {
            : i fd ( gf_fd_alloc m )
            ? < fd 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EMFILE ) ^ v } {}
            : i off ( vec_len [u] . m fd_names )
            : i cnt ( vec_len [String] names )
            : ~ i k 0
            ~ < k cnt {
                : String nm ( vec_at [String] names k )
                : ~ i j 0
                ~ < j ( string_len nm ) {
                    ( vec_push [u] . m fd_names # u ( string_get nm j ) )
                    = j + j 1
                }
                ( vec_push [u] . m fd_names 0 )
                = k + k 1
            }
            : GuestFd g ( guest_fd_new )
            = . g kind 2
            = . g flags flags
            = . g sflags ? != & flags 0x80000 0 2 0
            = . g off off
            = . g size cnt
            = . g st ( gstat_from st )
            = . g path ( string_clone . gp guest )
            ( vec_set [GuestFd] . m fds fd g )
            ( cpu_wz . m cpu 0 fd )
        }
    }
}

@ sys_open_file inout Machine m GFPath gp FileStat st i flags → v { ( sys_open_body m gp st flags 1 ) }

@ sys_close inout Machine m → v {
    : i fd ( cpu_rz . m cpu 0 )
    ? < fd 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v } {}
    : ~ i kind -1
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → { = kind . f kind }
    }
    ? | == kind -1 == kind 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
    } {}
    // the descriptor is gone either way, as with Linux
    ( cpu_wz . m cpu 0 ? < ( fd_close m fd ) 0 - 0 LINUX_EIO 0 )
}

@ sys_lseek inout Machine m → v {
    : i fd ( cpu_rz . m cpu 0 )
    : i offset ( cpu_rz . m cpu 1 )
    : i whence ( cpu_rz . m cpu 2 )
    ? | < whence 0 > whence 2 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    : i kind ( fd_kind m fd )
    ? == kind 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v } {}
    ? == kind 2 {
        // back to the first name, or to a place it was told before
        ? | != whence 0 < offset 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
        ( vec_update [GuestFd] . m fds fd \ inout GuestFd g → v { = . g pos offset } )
        ( cpu_wz . m cpu 0 offset )
        ^ v
    } {}
    ? & != kind 1 != kind 11 { ( cpu_wz . m cpu 0 - 0 LINUX_ESPIPE ) ^ v } {}
    : ~ i ofd 0
    : ~ i body 0
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → {
            = ofd . f ofd
            = body . f body
        }
    }
    : i base ? == whence 0 0 ? == whence 1 ( ofd_pos m ofd ) ( body_size m body )
    : i np + base offset
    ? < np 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    ( ofd_set_pos m ofd np )
    ( cpu_wz . m cpu 0 np )
}

// fsync and fdatasync
@ sys_fsync inout Machine m → v {
    : i fd ( cpu_rz . m cpu 0 )
    : i kind ( fd_kind m fd )
    ? == kind 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v } {}
    ? & & != kind 1 != kind 11 != kind 2 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    : ~ i body 0
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → { = body . f body }
    }
    ( shared_sync m )
    ? == kind 2 {
        // the names in it, which the host has already
        : ~ String dir ( string_new )
        ?? ( vec_get [GuestFd] . m fds fd ) {
            F → {}
            T f → { = dir ( string_clone . f path ) }
        }
        // that includes one that has been removed
        ? ! ( gf_in_writable m dir ) { ( cpu_wz . m cpu 0 0 ) ^ v } {}
        ?? ( gf_resolve_any m dir T ) {
            F e → { ( cpu_wz . m cpu 0 - 0 LINUX_EIO ) }
            T gp → { ( cpu_wz . m cpu 0 ?? ( dir_sync ( string_data . gp host ) ) { T _ → 0 F e → - 0 LINUX_EIO } ) }
        }
        ^ v
    } {}
    ( cpu_wz . m cpu 0 ? & == kind 11 < ( body_sync m body ) 0 - 0 LINUX_EIO 0 )
}

// msync: with MS_SYNC (4) all the way to the storage
@ sys_msync inout Machine m → v {
    : i addr ( cpu_rz . m cpu 0 )
    : i len ( cpu_rz . m cpu 1 )
    : i flags ( cpu_rz . m cpu 2 )
    ? | | != & addr 4095 0 != & flags ~ 7 0 == & flags 5 5 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    ? ! ( mem_ok . m mem addr len ) { ( cpu_wz . m cpu 0 - 0 LINUX_ENOMEM ) ^ v } {}
    ( shared_sync m )
    : ~ i r 0
    ? != & flags 4 0 {
        : ~ i k 0
        ~ < k ( vec_len [SharedMap] . m shared ) {
            : SharedMap s ( vec_at [SharedMap] . m shared k )
            ? & < . s addr + addr len > + . s addr . s len addr {
                ? < ( body_sync m . s body ) 0 { = r - 0 LINUX_EIO } {}
            } {}
            = k + k 1
        }
    } {}
    ( cpu_wz . m cpu 0 r )
}

// nanosleep and clock_nanosleep: the thread waits for a deadline and nothing
// else. Every clock runs like the real-time one here, but an absolute time on
// the monotonic one is told from it by its distance.
@ sys_sleep inout Machine m i tsp b absolute i remp → v {
    ? ! ( mem_ok . m mem tsp 16 ) { ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v } {}
    : i sec ( mem_r64 . m mem tsp )
    : i nsec ( mem_r64 . m mem + tsp 8 )
    ? | | < sec 0 < nsec 0 >= nsec 1000000000 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    : i now ( now_ms )
    : ~ i ms + * sec 1000 / + nsec 999999 1000000
    ? absolute { = ms - ms ? == ( cpu_rz . m cpu 0 ) 0 now ( monotonic_ms ) } {}
    ( cpu_wz . m cpu 0 0 )
    ? <= ms 0 { ^ v } {}
    = . . m cpu tstate 1
    = . . m cpu pend_op PEND_SLEEP
    // where a signal that ends it writes what was left; not for a point in time
    = . . m cpu pend_buf ? absolute 0 remp
    = . . m cpu wait_addr -1
    = . . m cpu wait_fd -1
    = . . m cpu wait_deadline + now ms
}

@ sys_ftruncate inout Machine m → v {
    : i fd ( cpu_rz . m cpu 0 )
    : i len ( cpu_rz . m cpu 1 )
    : i kind ( fd_kind m fd )
    ? == kind 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v } {}
    : ~ i body 0
    : ~ i flags 0
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → {
            = body . f body
            = flags . f flags
        }
    }
    // no file of a guest is larger than a gigabyte: it lies in memory
    ? | | != kind 11 == & flags O_ACCMODE 0 < len 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    ? > len 1073741824 { ( cpu_wz . m cpu 0 - 0 27 ) ^ v } {}
    ( shared_sync m )
    : i r ( body_truncate m body len )
    ( shared_sync m )
    ( cpu_wz . m cpu 0 ? < r 0 - 0 LINUX_EIO 0 )
}

// A name in a writable area, for the calls that change names: the host's path,
// or a negative errno in `err` when it is empty.
@ writable_name inout Machine m i dirfd i pathp b missing_ok → !GFPath i {
    ?? ( gf_read_str m pathp 4096 ) {
        F e → { ^ @ !GFPath i { F - 0 ( gf_errno e ) } }
        T path → {
            ?? ( gf_dir_base m dirfd path ) {
                F e → { ^ @ !GFPath i { F - 0 ( gf_errno e ) } }
                T abs → {
                    ? ! ( gf_in_writable m abs ) { ^ @ !GFPath i { F - 0 LINUX_EROFS } } {}
                    ?? ( gf_resolve_area m ( gf_writable_root m abs ) ( gf_writable_rel m abs ) F missing_ok ) {
                        F e → { ^ @ !GFPath i { F - 0 ( gf_errno e ) } }
                        T gp → {
                            // the directory the guest was given is not its to change
                            ? ( string_eq . gp host ( gf_writable_root m abs ) ) { ^ @ !GFPath i { F - 0 LINUX_EBUSY } } {}
                            // the whole name, not the one inside the area
                            : ~ GFPath whole gp
                            = . whole guest ( gf_in_area ? ( gf_in_tmp m abs ) `/tmp` `/home/guest` . gp guest )
                            ^ @ !GFPath i { T whole }
                        }
                    }
                }
            }
        }
    }
}

@ io_errno IoErr e → i {
    ^ ?? e {
        NotFound → LINUX_ENOENT
        PermissionDenied → LINUX_EACCES
        AlreadyExists → LINUX_EEXIST
        _ → LINUX_EIO
    }
}

// symlinkat, in a writable area. The text is the guest's own and may name
// anything: following it is the walk's business, which stays in the area.
@ sys_symlinkat inout Machine m → v {
    ?? ( gf_read_str m ( cpu_rz . m cpu 0 ) 4096 ) {
        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
        T target → {
            ? == ( string_len target ) 0 { ( cpu_wz . m cpu 0 - 0 LINUX_ENOENT ) ^ v } {}
            ?? ( writable_name m ( cpu_rz . m cpu 1 ) ( cpu_rz . m cpu 2 ) T ) {
                F e → { ( cpu_wz . m cpu 0 e ) }
                T at → {
                    ?? ( fs_symlink ( string_data target ) ( string_data . at host ) ) {
                        F e → { ( cpu_wz . m cpu 0 - 0 ( io_errno e ) ) }
                        T _ → { ( cpu_wz . m cpu 0 0 ) }
                    }
                }
            }
        }
    }
}

@ same_file String a String z → b {
    ?? ( fs_lstat ( string_data a ) ) {
        F e → { ^ F }
        T sa → {
            ?? ( fs_lstat ( string_data z ) ) {
                F e → { ^ F }
                T sz → {
                    : GStat ga ( gstat_from sa )
                    : GStat gz ( gstat_from sz )
                    ^ & == . ga dev . gz dev == . ga ino . gz ino
                }
            }
        }
    }
}

// The directory `from` is called `to` now, or gone when that is empty.
@ dir_moved inout Machine m String from String to → v {
    ? == ( string_len from ) 0 { ^ v } {}
    ( locked_update [SysState] . m sys \ inout SysState s → v {
        ( vec_push [String] . s moves ( string_clone from ) )
        ( vec_push [String] . s moves ( string_clone to ) )
    } )
    ( dirs_follow m )
    // nobody else is there to be told
    ? ( machine_alone m ) {
        ( locked_update [SysState] . m sys \ inout SysState s → v { = . s moves ( vec_new [String] ) } )
        = . m moved 0
    } {}
}

// The names a process has for its directories follow what any process has
// renamed: at once in the one that did, and before their next turn in others.
@ dirs_follow inout Machine m → v {
    : i seen . m moved
    : ( Vec String ) fresh ( locked_apply [SysState ( Vec String )] . m sys \ inout SysState s → ( Vec String ) {
        : ( Vec String ) out ( vec_new [String] )
        : ~ i k seen
        ~ < k ( vec_len [String] . s moves ) {
            ( vec_push [String] out ( string_clone ( vec_at [String] . s moves k ) ) )
            = k + k 1
        }
        ^ out
    } )
    : ~ i k 0
    ~ < k ( vec_len [String] fresh ) {
        ( dirs_renamed m ( vec_at [String] fresh k ) ( vec_at [String] fresh + k 1 ) )
        = k + k 2
    }
    = . m moved + seen ( vec_len [String] fresh )
}

// Open directories and the working directory of a process keep to the
// directory when it, or one above it, gets another name. One that was removed
// has the empty name.
@ dirs_renamed inout Machine m String from String to → v {
    = . m cwd ( dir_after . m cwd from to )
    : ~ i k 0
    ~ < k ( vec_len [GuestFd] . m fds ) {
        ( vec_update [GuestFd] . m fds k \ inout GuestFd g → v {
            ? == . g kind 2 { = . g path ( dir_after . g path from to ) } {}
        } )
        = k + k 1
    }
}

@ dir_after String name String from String to → String {
    : ( Vec String ) now ( vec_new [String] )
    ( name_after now name from to )
    // without a name nothing can be looked up in it any more
    ^ ? > ( vec_len [String] now ) 0 ( string_clone ( vec_at [String] now 0 ) ) ( string_new )
}

// renameat and renameat2 without flags
@ sys_renameat inout Machine m i flags → v {
    ? != flags 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    ?? ( writable_name m ( cpu_rz . m cpu 0 ) ( cpu_rz . m cpu 1 ) F ) {
        F e → { ( cpu_wz . m cpu 0 e ) }
        T from → {
            ?? ( writable_name m ( cpu_rz . m cpu 2 ) ( cpu_rz . m cpu 3 ) T ) {
                F e → { ( cpu_wz . m cpu 0 e ) }
                T to → {
                    : b isdir ( host_is_dir . from host )
                    : b replaced ( host_is_dir . to host )
                    ( shared_sync m )
                    : i failed ( bodies_sync m )
                    // two names of one file: Linux leaves both
                    ? ( same_file . from host . to host ) { ( cpu_wz . m cpu 0 0 ) ^ v } {}
                    ( body_other_name m . to host ( gf_host_area m . to host ) )
                    ?? ( fs_rename ( string_data . from host ) ( string_data . to host ) ) {
                        F e → { ( cpu_wz . m cpu 0 - 0 ( io_errno e ) ) }
                        T _ → {
                            ( body_renamed m . from host . to host )
                            ? ! isdir { ( cpu_wz . m cpu 0 0 ) ^ v } {}
                            // an empty one that was there is gone
                            : String none ( string_new )
                            ? replaced {
                                ( dir_moved m . to guest none )
                                ( dir_moved m ( gf_in_root m . to host ) none )
                            } {}
                            ( dir_moved m . from guest . to guest )
                            ( dir_moved m ( gf_in_root m . from host ) ( gf_in_root m . to host ) )
                            ( cpu_wz . m cpu 0 0 )
                        }
                    }
                }
            }
        }
    }
}

// ── stat family ───────────────────────────────────────────────────

@ sys_fstat inout Machine m → v { ( fstat_to m ( cpu_rz . m cpu 0 ) ( cpu_rz . m cpu 1 ) ) }

@ fstat_to inout Machine m i fd i buf → v {
    ? ! ( mem_ok . m mem buf 128 ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
    } {}
    : i kind0 ( fd_kind m fd )
    ? & >= kind0 3 <= kind0 5 {
        // stdio: ask the host about the real descriptor, so the guest
        // sees the same stdout kind qemu's reference run sees
        ?? ( fs_fstat - kind0 3 ) {
            T st → {
                ( gf_write_stat . m mem buf ( gstat_from st ) )
                ( cpu_wz . m cpu 0 0 )
            }
            F e → { ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) }
        }
        ^ v
    } {}
    : ~ i kind -1
    : ~ GStat st ( gstat_zero )
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → {
            = kind . f kind
            = st . f st
            ? | == kind 1 == kind 11 { = . st size ( body_size m . f body ) } {}
        }
    }
    ? | == kind -1 == kind 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
    } {}
    ( gf_write_stat . m mem buf st )
    ( cpu_wz . m cpu 0 0 )
}

@ sys_newfstatat inout Machine m → v {
    : i dirfd ( cpu_rz . m cpu 0 )
    : i pathp ( cpu_rz . m cpu 1 )
    : i buf ( cpu_rz . m cpu 2 )
    : i flags ( cpu_rz . m cpu 3 )
    ? ! ( mem_ok . m mem buf 128 ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
    } {}
    ?? ( gf_read_str m pathp 4096 ) {
        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
        T path → {
            // AT_EMPTY_PATH with an empty path stats the fd itself
            ? & == ( string_len path ) 0 != & flags AT_EMPTY_PATH 0 {
                ? != dirfd AT_FDCWD { ( fstat_to m dirfd buf ) ^ v } {}
            } {}
            : String named ? & == ( string_len path ) 0 != & flags AT_EMPTY_PATH 0 ( string_from `.` ) ( string_clone path )
            ?? ( gf_dir_base m dirfd named ) {
                F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
                T abs → {
                    : b nofollow != & flags AT_SYMLINK_NOFOLLOW 0
                    : b follow ? nofollow F T
                    ?? ( gf_resolve_any m abs follow ) {
                        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
                        T gp → {
                            ( shared_sync m )
                            : i failed ( bodies_sync m )
                            ?? ( fs_lstat ( string_data . gp host ) ) {
                                F e → { ( cpu_wz . m cpu 0 - 0 LINUX_ENOENT ) }
                                T st → {
                                    ( gf_write_stat . m mem buf ( gstat_from st ) )
                                    ( cpu_wz . m cpu 0 0 )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

// ── getdents64 ────────────────────────────────────────────────────

@ sys_getdents64 inout Machine m → v {
    : i fd ( cpu_rz . m cpu 0 )
    : i buf ( cpu_rz . m cpu 1 )
    : i count ( cpu_rz . m cpu 2 )
    : ~ i kind -1
    : ~ i pos 0
    : ~ i off 0
    : ~ i size 0
    : ~ i ino 0
    : ~ String dirpath ( string_from `` )
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → {
            = kind . f kind
            = pos . f pos
            = off . f off
            = size . f size
            : GStat st . f st
            = ino . st ino
            = dirpath ( string_clone . f path )
        }
    }
    ? == kind -1 { ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v } {}
    ? != kind 2 { ( cpu_wz . m cpu 0 - 0 LINUX_ENOTDIR ) ^ v } {}
    ? <= count 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    : i total + size 2
    ? >= pos total { ( cpu_wz . m cpu 0 0 ) ^ v } {}
    : ~ i written 0
    : ~ i e pos
    : ~ b going T
    ~ & going < e total {
        : ~ String name ( string_from `` )
        : ~ i eino ino
        : ~ i dtype 4
        ? == e 0 {
            = name ( string_from `.` )
        } {
            ? == e 1 {
                = name ( string_from `..` )
            } {
                = name ( gf_name_at m off - e 2 )
                // unknown, until the name is found in the area it lies in
                = dtype 0
                : ~ String at ( string_clone dirpath )
                ? != ( string_len dirpath ) 1 { ( string_push_char at 47 ) } {}
                ( string_push_str at ( string_data name ) )
                ? == ( string_len dirpath ) 0 { = at ( string_from `/..` ) } {}
                ?? ( gf_resolve_any m at F ) {
                    F er → {}
                    T gp → {
                        ?? ( fs_lstat ( string_data . gp host ) ) {
                            T est → {
                                = eino . est ino
                                = dtype & >> ( gf_mode est ) 12 15
                            }
                            F er → {}
                        }
                    }
                }
            }
        }
        : i reclen ( gf_dirent_len name )
        ? > + written reclen count { = going F } {
            ? ! ( mem_ok . m mem + buf written reclen ) {
                ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
            } {}
            ( gf_write_dirent . m mem + buf written eino + e 1 dtype name )
            = written + written reclen
            = e + e 1
        }
    }
    ? == written 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    ( vec_update [GuestFd] . m fds fd \ inout GuestFd g → v { = . g pos e } )
    ( cpu_wz . m cpu 0 written )
}

// ── readlinkat ────────────────────────────────────────────────────

// Copy up to size bytes of src (no NUL) to guest buf; answers the count.
@ readlink_copy inout Machine m i buf i size String src → v {
    : i n ( string_len src )
    : i k ? < n size n size
    ? ! ( mem_ok . m mem buf k ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
    } {}
    : ~ i j 0
    ~ < j k {
        ( mem_w8 . m mem + buf j # u ( string_get src j ) )
        = j + j 1
    }
    ( cpu_wz . m cpu 0 k )
}

@ sys_readlinkat inout Machine m → v {
    : i dirfd ( cpu_rz . m cpu 0 )
    : i pathp ( cpu_rz . m cpu 1 )
    : i buf ( cpu_rz . m cpu 2 )
    : i size ( cpu_rz . m cpu 3 )
    ? <= size 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    ?? ( gf_read_str m pathp 4096 ) {
        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
        T path → {
            ? ( nurl_str_eq ( string_data path ) `/proc/self/exe` ) {
                ( readlink_copy m buf size . m prog )
                ^ v
            } {}
            ?? ( gf_dir_base m dirfd path ) {
                F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
                T abs → {
                    ?? ( gf_resolve_any m abs F ) {
                        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
                        T gp → {
                            ( shared_sync m )
                            : i failed ( bodies_sync m )
                            ?? ( fs_lstat ( string_data . gp host ) ) {
                                F e → { ( cpu_wz . m cpu 0 - 0 LINUX_ENOENT ) }
                                T st → {
                                    ? ! ( stat_is_symlink st ) {
                                        ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v
                                    } {}
                                    ?? ( fs_readlink ( string_data . gp host ) ) {
                                        F e → { ( cpu_wz . m cpu 0 - 0 LINUX_EIO ) }
                                        T target → { ( readlink_copy m buf size target ) }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

// ── cwd / chdir / faccessat ───────────────────────────────────────

@ sys_getcwd inout Machine m → v {
    : i buf ( cpu_rz . m cpu 0 )
    : i size ( cpu_rz . m cpu 1 )
    : i n + ( string_len . m cwd ) 1
    ? == n 1 { ( cpu_wz . m cpu 0 - 0 LINUX_ENOENT ) ^ v } {}
    ? | <= size 0 < size n {
        ( cpu_wz . m cpu 0 - 0 LINUX_ERANGE ) ^ v
    } {}
    ? ! ( mem_ok . m mem buf n ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
    } {}
    ? ! ( mem_write_strz . m mem buf . m cwd ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
    } {}
    ( cpu_wz . m cpu 0 n )
}

@ sys_chdir inout Machine m → v {
    ?? ( gf_read_str m ( cpu_rz . m cpu 0 ) 4096 ) {
        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
        T path → {
            ?? ( gf_dir_base m AT_FDCWD path ) {
                F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
                T abs → {
                    ?? ( gf_resolve_any m abs T ) {
                        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
                        T gp → {
                            ( shared_sync m )
                            : i failed ( bodies_sync m )
                            ?? ( fs_lstat ( string_data . gp host ) ) {
                                F e → { ( cpu_wz . m cpu 0 - 0 LINUX_ENOENT ) }
                                T st → {
                                    ? ! ( stat_is_dir st ) {
                                        ( cpu_wz . m cpu 0 - 0 LINUX_ENOTDIR ) ^ v
                                    } {}
                                    = . m cwd ( string_clone . gp guest )
                                    ( cpu_wz . m cpu 0 0 )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@ sys_faccessat inout Machine m → v {
    : i mode ( cpu_rz . m cpu 2 )
    ?? ( gf_read_str m ( cpu_rz . m cpu 1 ) 4096 ) {
        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
        T path → {
            ?? ( gf_dir_base m ( cpu_rz . m cpu 0 ) path ) {
                F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
                T abs → {
                    ?? ( gf_resolve_any m abs T ) {
                        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
                        T gp → {
                            ?? ( fs_lstat ( string_data . gp host ) ) {
                                F e → { ( cpu_wz . m cpu 0 - 0 LINUX_ENOENT ) }
                                T st → {
                                    // only the writable areas can be written
                                    ? & != & mode 2 0 ! ( gf_in_writable m abs ) { ( cpu_wz . m cpu 0 - 0 LINUX_EROFS ) ^ v } {}
                                    // the guest may do what somebody may: its user is not looked at
                                    : i perm ( gf_mode st )
                                    : i can & | | perm >> perm 3 >> perm 6 7
                                    ( cpu_wz . m cpu 0 ? == & mode ~ can 0 0 - 0 LINUX_EACCES )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

// ── fcntl ─────────────────────────────────────────────────────────

// F_DUPFD / F_DUPFD_CLOEXEC (0/1030): the lowest free fd ≥ arg, a
// full copy of the entry (mem_dup — pipe ends share their Locked
// PipeState and count as another open end, exactly like dup3).
// cloexec sets the CLOEXEC bit (sflags bit 1) on the new fd.
@ fcntl_dupfd inout Machine m i fd i arg b cloexec → v {
    ? | < arg 0 >= arg FD_LIMIT {
        ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v
    } {}
    : ~ i okind -1
    : ~ GuestFd src ( guest_fd_new )
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → { = okind . f kind = src ( mem_dup f ) }
    }
    ? | == okind -1 == okind 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
    } {}
    : i nfd ( gf_fd_alloc_from m arg )
    ? < nfd 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EMFILE ) ^ v } {}
    // a dup'd pipe end is another open end: count it
    ? == okind 9 {
        : ~ ( Locked PipeState ) pipe ( locked_new [PipeState] @ PipeState { ( vec_new [u] ) 0 0 0 } )
        : ~ i pdir 0
        ?? ( vec_get [GuestFd] . m fds fd ) {
            F → {}
            T f → { = pipe ( mem_dup . f pipe ) = pdir . f pdir }
        }
        ( locked_update [PipeState] pipe \ inout PipeState p → v {
            ? == pdir 0 { = . p nread + . p nread 1 } { = . p nwrite + . p nwrite 1 }
        } )
    } {}
    // a dup'd file descriptor shares the open file description
    ? != . src ofd 0 { ( sys_ofd_incref m . src ofd ) } {}
    = . src sflags | & . src sflags ~ 2 ? cloexec 2 0
    ( vec_set [GuestFd] . m fds nfd src )
    ( cpu_wz . m cpu 0 nfd )
}

@ sys_fcntl inout Machine m → v {
    : i fd ( cpu_rz . m cpu 0 )
    : i cmd ( cpu_rz . m cpu 1 )
    : i arg ( cpu_rz . m cpu 2 )
    ?? cmd {
        0 → { ( fcntl_dupfd m fd arg F ) }
        1030 → {
            // F_DUPFD_CLOEXEC (busybox sh's redirection machinery)
            ( fcntl_dupfd m fd arg T )
        }
        1 → {
            // F_GETFD: the CLOEXEC bit
            : ~ i kind -1
            : ~ i sflags 0
            ?? ( vec_get [GuestFd] . m fds fd ) {
                F → {}
                T f → { = kind . f kind = sflags . f sflags }
            }
            ? | == kind -1 == kind 0 {
                ( cpu_wz . m cpu 0 - 0 LINUX_EBADF )
            } {
                ( cpu_wz . m cpu 0 & >> sflags 1 1 )
            }
        }
        2 → {
            // F_SETFD: set/clear CLOEXEC
            : ~ i kind -1
            ?? ( vec_get [GuestFd] . m fds fd ) {
                F → {}
                T f → { = kind . f kind }
            }
            ? | == kind -1 == kind 0 {
                ( cpu_wz . m cpu 0 - 0 LINUX_EBADF )
            } {
                ( vec_update [GuestFd] . m fds fd \ inout GuestFd g → v {
                    = . g sflags | & . g sflags ~ 2 ? != & arg 1 0 2 0
                } )
                ( cpu_wz . m cpu 0 0 )
            }
        }
        3 → {
            // F_GETFL
            ?? ( vec_get [GuestFd] . m fds fd ) {
                F → { ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) }
                T f → {
                    ? == . f kind 0 {
                        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF )
                    } {
                        ? == . f kind 9 {
                            // pipes: O_LARGEFILE always, plus O_NONBLOCK
                            ( cpu_wz . m cpu 0 | | 32768 ? != & . f sflags 1 0 2048 0 . f pdir )
                        } {
                            ? & >= . f kind 6 <= . f kind 8 {
                                // sockets and eventfds: read and write
                                ( cpu_wz . m cpu 0 | 2 ? != & . f sflags 1 0 2048 0 )
                                ^ v
                            } {}
                            : i shared ? & | == . f kind 1 == . f kind 11 ( ofd_append m . f ofd ) O_APPEND 0
                            ( cpu_wz . m cpu 0 | & . f flags ~ O_APPEND shared )
                        }
                    }
                }
            }
        }
        4 → {
            // F_SETFL: set/clear O_NONBLOCK on pipes
            : ~ i kind -1
            ?? ( vec_get [GuestFd] . m fds fd ) {
                F → {}
                T f → { = kind . f kind }
            }
            ? | == kind -1 == kind 0 {
                ( cpu_wz . m cpu 0 - 0 LINUX_EBADF )
            } {
                ? & >= kind 6 <= kind 9 {
                    ( vec_update [GuestFd] . m fds fd \ inout GuestFd g → v {
                        = . g sflags | & . g sflags ~ 1 ? != & arg 2048 0 1 0
                    } )
                } {}
                ? == kind 6 {
                    // how long a read of the connection waits: see sock_probe
                    ?? ( vec_get [GuestFd] . m fds fd ) {
                        F → {}
                        T f → { ? == . f sstate 1 { : TcpConn conn ( mem_dup . f conn ) ( tcp_set_timeout conn ? != & arg 2048 0 1 0 ) } {} }
                    }
                } {}
                ? | == kind 1 == kind 11 {
                    // O_APPEND belongs to the open file, whatever descriptor
                    // of whatever process it is reached by
                    : ~ i ofd 0
                    ?? ( vec_get [GuestFd] . m fds fd ) {
                        F → {}
                        T f → { = ofd . f ofd }
                    }
                    ( ofd_set_append m ofd != & arg O_APPEND 0 )
                } {}
                ( cpu_wz . m cpu 0 0 )
            }
        }
        _ → { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) }
    }
}

// ── memory: brk / mmap / munmap / mprotect ────────────────────────

@ sys_brk inout Machine m → v {
    : i addr ( cpu_rz . m cpu 0 )
    ? == addr 0 { ( cpu_wz . m cpu 0 . m brk_cur ) ^ v } {}
    ? & >= addr . m brk_start < addr . m mmap_cur {
        = . m brk_cur addr
        ( cpu_wz . m cpu 0 addr )
        ^ v
    } {}
    // Linux returns the current brk when the request cannot be met
    ( cpu_wz . m cpu 0 . m brk_cur )
}

// Copy a guest file's bytes into a fresh mapping. The range was zeroed by
// sys_mmap first, so what lies past the end of the file already reads as
// zero, as POSIX requires.
@ mmap_file_copy inout Machine m i fd i offset i base i length → v {
    : i kind ( fd_kind m fd )
    ? & != kind 1 != kind 11 { ^ v } {}
    : ~ i body 0
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → { = body . f body }
    }
    : ( Vec u ) got ( body_read m body offset length )
    ? > ( vec_len [u] got ) 0 { : b ok ( mem_write_bytes . m mem base got 0 ( vec_len [u] got ) ) } {}
}

@ sys_mmap inout Machine m → v {
    : i addr ( cpu_rz . m cpu 0 )
    : i length ( cpu_rz . m cpu 1 )
    : i flags ( cpu_rz . m cpu 3 )
    : i fd ( cpu_rz . m cpu 4 )
    : i offset ( cpu_rz . m cpu 5 )
    ? | <= length 0 > length . . m mem size {
        ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v
    } {}
    : b file == & flags 0x20 0
    : ~ i mode 0
    ? file {
        : i kind ( fd_kind m fd )
        ? & != kind 1 != kind 11 { ( cpu_wz . m cpu 0 - 0 ? == kind 0 LINUX_EBADF LINUX_EACCES ) ^ v } {}
        ?? ( vec_get [GuestFd] . m fds fd ) {
            F → {}
            T f → { = mode & . f flags O_ACCMODE }
        }
        // read always, and to write into the file for both
        ? | == mode 1 & & != & flags 1 0 != & ( cpu_rz . m cpu 2 ) 2 0 != mode 2 { ( cpu_wz . m cpu 0 - 0 LINUX_EACCES ) ^ v } {}
        ? | < offset 0 != & offset 4095 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    } {}
    : i need & + length 4095 ~ 4095
    : ~ i base 0
    ? != & flags MAP_FIXED 0 {
        ? | < addr 0 ! ( mem_ok . m mem addr need ) {
            ( cpu_wz . m cpu 0 - 0 LINUX_ENOMEM ) ^ v
        } {}
        ? != & addr 4095 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
        = base addr
        ( shared_drop m base need )
        ( room_sub m base + base need )
    } {
        : i at ( room_take m need )
        ? < at 0 { ( cpu_wz . m cpu 0 - 0 LINUX_ENOMEM ) ^ v } {}
        = base at
    }
    // POSIX: an anonymous mapping reads as zero, and so does the tail of
    // a file mapping past EOF — even over memory an earlier mapping
    // dirtied. ld.so depends on this: it maps a library's file pages
    // page-granular (those pages carry non-zero file bytes past the
    // segment filesz, e.g. the build-id note) and then clears the bss
    // range with an anonymous MAP_FIXED mmap. Zero the whole range
    // first, then lay the file bytes on top.
    ? ! ( mem_zero . m mem base need ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_ENOMEM ) ^ v
    } {}
    ? file {
        ( shared_sync m )
        ( mmap_file_copy m fd offset base need )
        : ~ i body 0
        ?? ( vec_get [GuestFd] . m fds fd ) {
            F → {}
            T f → { = body . f body }
        }
        // MAP_SHARED: to see what others write, and with PROT_WRITE on a file
        // open for that to write itself
        ? != & flags 1 0 {
            ( shared_add m base need body offset != & ( cpu_rz . m cpu 2 ) 2 0 & == ( fd_kind m fd ) 11 == mode 2 )
        } {}
    } {}
    ( cpu_wz . m cpu 0 base )
}

@ sys_munmap inout Machine m → v {
    : i addr ( cpu_rz . m cpu 0 )
    : i length ( cpu_rz . m cpu 1 )
    ? | | <= length 0 != & addr 4095 0 ! ( mem_ok . m mem addr length ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v
    } {}
    ( shared_drop m addr & + length 4095 ~ 4095 )
    // Only what lies in the part for mappings can be used again. What was
    // there stays readable until it is.
    : i from ? < addr . m mmap_cur . m mmap_cur addr
    : i to & + + addr length 4095 ~ 4095
    : i top . m mmap_top
    : i end ? > to top top to
    ? < from end { ( room_add m from end ) } {}
    ( cpu_wz . m cpu 0 0 )
}

@ sys_mprotect inout Machine m → v {
    : i addr ( cpu_rz . m cpu 0 )
    : i length ( cpu_rz . m cpu 1 )
    // protections are not enforced; the range must be valid
    ? | <= length 0 ! ( mem_ok . m mem addr length ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_ENOMEM ) ^ v
    } {}
    ? != & ( cpu_rz . m cpu 2 ) 2 0 {
        ? ! ( shared_unprotect m addr length ) { ( cpu_wz . m cpu 0 - 0 LINUX_EACCES ) ^ v } {}
    } {}
    ( cpu_wz . m cpu 0 0 )
}

// ── startup misc ──────────────────────────────────────────────────

@ sys_set_tid_address inout Machine m → v {
    // sets clear_child_tid for the calling thread and returns its tid
    = . . m cpu clear_tid ( cpu_rz . m cpu 0 )
    ( cpu_wz . m cpu 0 . . m cpu tid )
}

@ sys_getpid inout Machine m → v {
    ( cpu_wz . m cpu 0 . m pid )
}

// getppid (173): the parent's GUEST pid from the shared process
// table (0 for the root process). Guest-consistent, not
// host-comparable — qemu-user would answer the host parent pid,
// which no byte-exact comparison can match anyway.
@ sys_getppid inout Machine m → v {
    : i me . m pid
    : i pp ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        : ~ i r 0
        : ~ i k 0
        ~ < k ( vec_len [ProcEntry] . s procs ) {
            : ProcEntry e ( vec_at [ProcEntry] . s procs k )
            ? == . e pid me { = r . e ppid } {}
            = k + k 1
        }
        ^ r
    } )
    ( cpu_wz . m cpu 0 pp )
}

@ sys_getuid inout Machine m → v {
    ( cpu_wz . m cpu 0 1000 )
}

@ sys_setid inout Machine m → v {
    ( cpu_wz . m cpu 0 0 )
}

@ sys_prctl inout Machine m → v {
    ( cpu_wz . m cpu 0 0 )
}

@ sys_ioctl inout Machine m → v {
    // no tty behind any fd: ENOTTY, as qemu answers on a non-tty
    ( cpu_wz . m cpu 0 - 0 LINUX_ENOTTY )
}

// set_robust_list and rseq: -ENOSYS without reporting — qemu answers
// ENOSYS for these too, so they are known, not unknown.
@ sys_enosys_silent inout Machine m → v {
    ( cpu_wz . m cpu 0 - 0 LINUX_ENOSYS )
}

@ sys_prlimit64 inout Machine m → v {
    : i resource ( cpu_rz . m cpu 1 )
    : i old ( cpu_rz . m cpu 3 )
    ? != old 0 {
        ? ! ( mem_ok . m mem old 16 ) {
            ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
        } {}
        // RLIMIT_STACK as qemu's reference run reports it; every
        // other resource answers infinity
        : i cur ? == resource RLIMIT_STACK 8388608 - 0 1
        ( mem_w64 . m mem old cur )
        ( mem_w64 . m mem + old 8 - 0 1 )
    } {}
    ( cpu_wz . m cpu 0 0 )
}

@ sys_getrandom inout Machine m → v {
    : i buf ( cpu_rz . m cpu 0 )
    : i count ( cpu_rz . m cpu 1 )
    ? < count 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    : i n ? > count 65536 65536 count
    ? == n 0 { ( cpu_wz . m cpu 0 0 ) ^ v } {}
    ? ! ( mem_ok . m mem buf n ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
    } {}
    : ( Vec u ) rnd ( rand_bytes n )
    : ~ i k 0
    ~ < k n {
        ( mem_w8 . m mem + buf k ( vec_at [u] rnd k ) )
        = k + k 1
    }
    ( cpu_wz . m cpu 0 n )
}

// One 65-byte utsname field: the text, NUL-padded.
@ uname_field inout Machine m i buf i off s text → v {
    : i n ( nurl_str_len text )
    : ~ i k 0
    ~ < k n {
        ( mem_w8 . m mem + + buf off k # u ( nurl_str_get text k ) )
        = k + k 1
    }
    ~ < k 65 {
        ( mem_w8 . m mem + + buf off k 0 )
        = k + k 1
    }
}

@ sys_uname inout Machine m → v {
    : i buf ( cpu_rz . m cpu 0 )
    ? ! ( mem_ok . m mem buf 390 ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
    } {}
    ( uname_field m buf 0 `Linux` )
    ( uname_field m buf 65 `localhost` )
    ( uname_field m buf 130 `6.8.0` )
    ( uname_field m buf 195 `#1 SMP` )
    ( uname_field m buf 260 `aarch64` )
    ( uname_field m buf 325 `(none)` )
    ( cpu_wz . m cpu 0 0 )
}

@ sys_clock_getres inout Machine m → v {
    : i clk ( cpu_rz . m cpu 0 )
    : i tp ( cpu_rz . m cpu 1 )
    ? | < clk 0 > clk 7 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    ? != tp 0 {
        ? ! ( mem_ok . m mem tp 16 ) { ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v } {}
        ( mem_w64 . m mem tp 0 )
        ( mem_w64 . m mem + tp 8 ? | == clk 0 == clk 5 1000000 1 )
    } {}
    ( cpu_wz . m cpu 0 0 )
}

@ sys_clock_gettime inout Machine m → v {
    : i clk ( cpu_rz . m cpu 0 )
    : i tp ( cpu_rz . m cpu 1 )
    ? ! ( mem_ok . m mem tp 16 ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
    } {}
    ? | == clk 0 == clk 5 {
        // REALTIME / REALTIME_COARSE (the coarse distinction is not
        // modeled — same host clock; documented approximation)
        : i ms ( now_ms )
        ( mem_w64 . m mem tp / ms 1000 )
        ( mem_w64 . m mem + tp 8 * % ms 1000 1000000 )
        ( cpu_wz . m cpu 0 0 )
        ^ v
    } {}
    ? & >= clk 1 <= clk 7 {
        // the monotonic ones; processor time, too, is this clock's
        : i ns ( monotonic_ns )
        ( mem_w64 . m mem tp / ns 1000000000 )
        ( mem_w64 . m mem + tp 8 % ns 1000000000 )
        ( cpu_wz . m cpu 0 0 )
        ^ v
    } {}
    ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL )
}

// gettimeofday (169): struct timeval { i64 sec; i64 usec; }. The
// timezone argument is ignored (glibc passes NULL). Millisecond
// granularity from the host clock — documented approximation; the
// guest only uses values for timeouts. glibc's resolver calls this at
// the address-sorting phase (right before reading /etc/gai.conf), so
// answering ENOSYS there aborts the lookup.
@ sys_gettimeofday inout Machine m → v {
    : i tv ( cpu_rz . m cpu 0 )
    ? != tv 0 {
        ? ! ( mem_ok . m mem tv 16 ) {
            ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
        } {}
        : i ms ( now_ms )
        ( mem_w64 . m mem tv / ms 1000 )
        ( mem_w64 . m mem + tv 8 * % ms 1000 1000 )
    } {}
    ( cpu_wz . m cpu 0 0 )
}

// madvise (233): accept-and-ignore. The advice (MADV_HUGEPAGE,
// MADV_GUARD_INSTALL, MADV_DONTNEED…) has no observable effect in our
// window model — no huge pages, no guard pages, and freed ranges are
// re-zeroed by the next mapping anyway. qemu answers 0 as well.
// Documented approximation; the range is validated against the
// window like the kernel validates it against the mappings.
@ sys_madvise inout Machine m → v {
    : i addr ( cpu_rz . m cpu 0 )
    : i length ( cpu_rz . m cpu 1 )
    ? | < length 0 ! ( mem_ok . m mem addr length ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_ENOMEM ) ^ v
    } {}
    // MADV_DONTNEED promises that the memory is as new afterwards; what does not
    // do that must not say it did. The rest is advice.
    ( cpu_wz . m cpu 0 ? == & ( cpu_rz . m cpu 2 ) 0xFFFFFFFF 4 - 0 LINUX_EINVAL 0 )
}

// ── unknown numbers ───────────────────────────────────────────────

@ sys_unknown inout Machine m i nr → v {
    : i n ( vec_len [i] . m bad_syscalls )
    ? < n 64 {
        : ~ b seen F
        : ~ i k 0
        ~ < k n {
            ? == ( vec_at [i] . m bad_syscalls k ) nr { = seen T } {}
            = k + k 1
        }
        ? ! seen { ( vec_push [i] . m bad_syscalls nr ) } {}
    } {}
    ( cpu_wz . m cpu 0 - 0 LINUX_ENOSYS )
}

// ── futex, clone, thread exit, eventfd ─────────
// Cooperative scheduling lives in machine.nu (machine_schedule); this
// section is the syscall surface. No host backing and no FFI: futex
// words live in the guest window, eventfd counters in the fd table.

// Wake up to nr parked threads blocked on the futex word uaddr;
// returns how many were woken. Shared by FUTEX_WAKE and the
// CLONE_CHILD_CLEARTID exit path.
@ futex_wake_addr inout Machine m i uaddr i nr i mask → i {
    : ~ i woken 0
    : ~ i k 0
    ~ & < k ( vec_len [Cpu] . m parked ) < woken nr {
        : ~ i st -1
        : ~ i wa -1
        : ~ i wm 0
        ?? ( vec_get [Cpu] . m parked k ) {
            F → {}
            T c → { = st . c tstate = wa . c wait_addr = wm . c wait_mask }
        }
        ? & & == st 1 == wa uaddr != & wm mask 0 {
            ( vec_update [Cpu] . m parked k \ inout Cpu p → v {
                = . p tstate 0
                = . p wait_addr -1
                = . p wait_deadline 0
            } )
            = woken + woken 1
        } {}
        = k + k 1
    }
    ^ woken
}

// FUTEX_WAIT: park the calling thread when *uaddr == val (checked
// under the single stepper, so check-and-park is atomic); -EAGAIN when
// it already differs. x0 = 0 is the return value when woken.
//
// Timeout (arg3): NULL waits forever. FUTEX_WAIT takes an interval,
// FUTEX_WAIT_BITSET a deadline; both become an absolute realtime ms
// deadline at park time (clock drift ignored — documented
// approximation). An already-expired deadline answers
// -ETIMEDOUT without parking; otherwise the scheduler wakes the
// thread with -ETIMEDOUT when the deadline passes (machine_schedule).
// glibc's resolver threads park on timed WAIT_BITSET waits
// that the real kernel expires — ignoring the timeout parked them
// forever and deadlocked the lookup.
// Wake `val` of those that wait at uaddr and let up to x3 of the others wait
// at x4 instead; with `checked`, only while the word still holds x5.
@ futex_requeue inout Machine m i uaddr i val b checked → v {
    : i to ( cpu_rz . m cpu 4 )
    : i most ( vi_sx32 ( cpu_rz . m cpu 3 ) )
    ? | ! ( mem_ok . m mem to 4 ) < most 0 { ( cpu_wz . m cpu 0 - 0 ? < most 0 LINUX_EINVAL LINUX_EFAULT ) ^ v } {}
    ? & checked != ( mem_r32 . m mem uaddr ) & ( cpu_rz . m cpu 5 ) 0xFFFFFFFF { ( cpu_wz . m cpu 0 - 0 LINUX_EAGAIN ) ^ v } {}
    : i woken ( futex_wake_addr m uaddr val -1 )
    : ~ i moved 0
    : ~ i k 0
    ~ < k ( vec_len [Cpu] . m parked ) {
        ( vec_update [Cpu] . m parked k \ inout Cpu c → v {
            ? & & == . c tstate 1 == . c wait_addr uaddr < moved most {
                = . c wait_addr to
                = moved + moved 1
            } {}
        } )
        = k + k 1
    }
    ( cpu_wz . m cpu 0 + woken moved )
}

@ futex_wait inout Machine m i uaddr i val i op i timeout → v {
    : i cur ( mem_r32 . m mem uaddr )
    ? != cur val {
        ( cpu_wz . m cpu 0 - 0 LINUX_EAGAIN ) ^ v
    } {}
    : ~ i dl 0
    ? != timeout 0 {
        ? ! ( mem_ok . m mem timeout 16 ) {
            ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
        } {}
        : i sec ( mem_r64 . m mem timeout )
        : i nsec ( mem_r64 . m mem + timeout 8 )
        ? | | < sec 0 < nsec 0 >= nsec 1000000000 {
            ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v
        } {}
        : i ms + * sec 1000 / + nsec 999999 1000000
        // WAIT takes a length of time, WAIT_BITSET a point in time: on the
        // real-time clock with bit 256, on the monotonic one without
        = dl ? == & op 127 0 + ( now_ms ) ms ? != & op 256 0 ms + ( now_ms ) - ms ( monotonic_ms )
        // 0 stands for no deadline
        ? <= dl 0 { = dl 1 } {}
    } {}
    ? & != dl 0 <= dl ( now_ms ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_ETIMEDOUT ) ^ v
    } {}
    = . . m cpu tstate 1
    = . . m cpu wait_addr uaddr
    = . . m cpu wait_fd -1
    = . . m cpu wait_deadline dl
    ( cpu_wz . m cpu 0 0 )
}

// futex (98): WAIT / WAKE (+ the BITSET variants, treated the same).
// The op flags (PRIVATE 128, CLOCK_REALTIME 256) are masked off; the
// command is the low 7 bits.
@ sys_futex inout Machine m → v {
    : i uaddr ( cpu_rz . m cpu 0 )
    : i op ( cpu_rz . m cpu 1 )
    : i val ( cpu_rz . m cpu 2 )
    : i timeout ( cpu_rz . m cpu 3 )
    : i cmd & op 127
    ? ! ( mem_ok . m mem uaddr 4 ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
    } {}
    // the bit sets of 9 and 10; a wait or a wake without one is for all
    : i mask ? | == cmd 9 == cmd 10 & ( cpu_rz . m cpu 5 ) 0xFFFFFFFF 0xFFFFFFFF
    ? == mask 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    = . . m cpu wait_mask mask
    ?? cmd {
        1 → { ( cpu_wz . m cpu 0 ( futex_wake_addr m uaddr val -1 ) ) }
        10 → { ( cpu_wz . m cpu 0 ( futex_wake_addr m uaddr val mask ) ) }
        0 → { ( futex_wait m uaddr val op timeout ) }
        9 → { ( futex_wait m uaddr val op timeout ) }
        3 → { ( futex_requeue m uaddr val F ) }
        4 → { ( futex_requeue m uaddr val T ) }
        _ → { ( cpu_wz . m cpu 0 - 0 LINUX_ENOSYS ) }
    }
}

// clone (220) — spike scope: CLONE_VM threads only (one shared window).
// The child gets copies of the parent's register files, resumes at the
// instruction after the svc with x0 = 0, SP = child_stack, TPIDR_EL0 =
// tls under CLONE_SETTLS. CLONE_PARENT_SETTID writes the child tid to
// parent_tidptr at birth (the kernel does this one; glibc passes the
// SAME address as child_tidptr, which is how the tid becomes visible
// for pthread_join). CLONE_CHILD_CLEARTID only records clear_tid: at
// thread exit (sys_exit) the word is zeroed and futex-woken — the
// kernel does NOT write child_tidptr at birth (that is
// CLONE_CHILD_SETTID, not modeled here). Without CLONE_VM (a real
// fork) → -ENOSYS: the process model comes later.
// clone (220) without CLONE_VM is a real fork: a new
// process with a deep copy of the machine at the fork instant. The
// low byte of flags is the exit signal (SIGCHLD=17 for fork()); only
// the forking thread survives in the child. The child Machine is
// handed to the run loop through Machine.spawned; the parent keeps
// running and gets the child pid. CLONE_PARENT_SETTID writes the tid
// to ptid in the PARENT; CLONE_CHILD_SETTID writes it to ctid in the
// CHILD; CLONE_CHILD_CLEARTID arms the child's clear_tid (zeroed +
// futex-woke at exit — intra-child only).
@ sys_fork inout Machine m i flags i stack i ptid i tls i ctid → v {
    : i sig & flags 0xff
    ? | < sig 0 > sig 64 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v
    } {}
    : i living ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        : ~ i n 0
        ~ e . s procs { ? == . e state 0 { = n + n 1 } {} }
        ^ n
    } )
    ? >= living PROCESS_LIMIT { ( cpu_wz . m cpu 0 - 0 LINUX_EAGAIN ) ^ v } {}
    : i child_pid ( sys_next_pid m )
    : i my_pid . m pid
    // record the process entry (state 0 = running) in the shared table
    ( locked_update [SysState] . m sys \ inout SysState s → v {
        ( vec_push [ProcEntry] . s procs @ ProcEntry { child_pid my_pid 0 0 sig } )
    } )
    ( shared_sync m )
    : ~ Machine child ( machine_fork_copy m child_pid )
    // the mapped files stay mapped on both sides
    : ~ i j 0
    ~ < j ( vec_len [SharedMap] . m shared ) {
        : SharedMap s ( vec_at [SharedMap] . m shared j )
        ( shared_add child . s addr . s len . s body . s off . s writes . s may )
        = j + j 1
    }
    ? != stack 0 { = . . child cpu sp stack } {}
    // CLONE_CHILD_SETTID: the tid is written to ctid in the CHILD's memory
    ? != & flags CLONE_CHILD_SETTID 0 {
        ? ( mem_ok . child mem ctid 4 ) { ( mem_w32 . child mem ctid child_pid ) } {}
    } {}
    // CLONE_CHILD_CLEARTID: arm the child's clear_tid
    ? != & flags CLONE_CHILD_CLEARTID 0 {
        = . . child cpu clear_tid ctid
    } {}
    // CLONE_PARENT_SETTID: the tid is written to ptid in the PARENT's memory
    ? != & flags CLONE_PARENT_SETTID 0 {
        ? ( mem_ok . m mem ptid 4 ) { ( mem_w32 . m mem ptid child_pid ) } {}
    } {}
    // the inherited pipe ends are new open ends: count them so
    // EOF/EPIPE semantics survive the fork
    : ~ i k 0
    ~ < k ( vec_len [GuestFd] . child fds ) {
        : ~ i kind -1
        : ~ i pdir 0
        : ~ i ofd 0
        : ~ ( Locked PipeState ) pipe ( locked_new [PipeState] @ PipeState { ( vec_new [u] ) 0 0 0 } )
        ?? ( vec_get [GuestFd] . child fds k ) {
            F → {}
            T f → { = kind . f kind = pdir . f pdir = pipe ( mem_dup . f pipe ) = ofd . f ofd }
        }
        ? == kind 9 {
            ( locked_update [PipeState] pipe \ inout PipeState p → v {
                ? == pdir 0 { = . p nread + . p nread 1 } { = . p nwrite + . p nwrite 1 }
            } )
        } {}
        // an inherited file descriptor is another reference to the
        // same open file description
        ? != ofd 0 { ( sys_ofd_incref m ofd ) } {}
        = k + k 1
    }
    ( vec_push [Machine] . m spawned child )
    ( sys_bump m )
    ( cpu_wz . m cpu 0 child_pid )
}

@ sys_clone inout Machine m → v {
    : i flags ( cpu_rz . m cpu 0 )
    : i stack ( cpu_rz . m cpu 1 )
    : i ptid ( cpu_rz . m cpu 2 )
    : i tls ( cpu_rz . m cpu 3 )
    : i ctid ( cpu_rz . m cpu 4 )
    // vfork and posix_spawn: a process that borrows the memory until it calls
    // execve. It gets a copy, which it cannot tell apart; its parent could.
    ? | == & flags CLONE_VM 0 != & flags CLONE_VFORK 0 {
        ( sys_fork m flags stack ptid tls ctid )
        ^ v
    } {}
    : i tid ( sys_next_pid m )
    : Cpu child ( cpu_new )
    = . child x ( vec_clone [i] . . m cpu x )
    = . child f ( vec_clone [i] . . m cpu f )
    = . child sp ? != stack 0 stack . . m cpu sp
    = . child pc . . m cpu pc
    = . child nzcv . . m cpu nzcv
    = . child tpidr_el0 ? != & flags CLONE_SETTLS 0 tls . . m cpu tpidr_el0
    = . child tpidr2_el0 . . m cpu tpidr2_el0
    = . child tid tid
    = . child tstate 0
    = . child wait_addr -1
    = . child wait_fd -1
    = . child clear_tid ? != & flags CLONE_CHILD_CLEARTID 0 ctid 0
    = . child exit_code 0
    = . child pend_op 0
    = . child pend_fd -1
    = . child pend_buf 0
    = . child sigmask . . m cpu sigmask
    ( vec_set [i] . child x 0 0 )  // the child's clone return value
    ? != & flags CLONE_PARENT_SETTID 0 {
        ? ( mem_ok . m mem ptid 4 ) { ( mem_w32 . m mem ptid tid ) } {}
    } {}
    ( vec_push [Cpu] . m parked child )
    ( cpu_wz . m cpu 0 tid )
}

// exit (93): thread exit. The last live thread stops the machine with
// its code; with other threads alive, mark this one
// exited, run CLONE_CHILD_CLEARTID (zero the word + futex-wake it) and
// let the scheduler switch to a live thread.
@ sys_exit inout Machine m → v {
    : i code & ( cpu_rz . m cpu 0 ) 255
    ? == ( machine_live m ) 0 {
        = . m exit_code code
        = . m stop `exit`
        ^ v
    } {}
    = . . m cpu tstate 2
    = . . m cpu exit_code code
    : i ct . . m cpu clear_tid
    ? != ct 0 {
        ? ( mem_ok . m mem ct 4 ) {
            ( mem_w32 . m mem ct 0 )
            ( futex_wake_addr m ct 2147483647 -1 )
        } {}
    } {}
}

// exit_group (94): always stops the whole machine with the code.
@ sys_exit_group inout Machine m → v {
    = . m exit_code & ( cpu_rz . m cpu 0 ) 255
    = . m stop `exit`
}

// eventfd2 (19): a kernel-side counter fd — no host backing. write(8)
// adds the value and completes blocked readers; read(8) returns the
// counter and resets it (EFD_SEMAPHORE: decrements by 1). A read at 0
// answers -EAGAIN under EFD_NONBLOCK, otherwise parks the thread
// (pend_op 1) for the waking writer to complete.
@ sys_eventfd2 inout Machine m → v {
    : i initval ( cpu_rz . m cpu 0 )
    : i flags ( cpu_rz . m cpu 1 )
    : i fd ( gf_fd_alloc m )
    ? < fd 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EMFILE ) ^ v } {}
    : GuestFd g ( guest_fd_new )
    = . g kind 7
    = . g eval ( sys_next_id m )
    = . g pipe ( locked_new [PipeState] @ PipeState { ( vec_new [u] ) & initval 0xFFFFFFFF 0 0 } )
    = . g sflags + + ? != & flags EFD_NONBLOCK 0 1 0 ? != & flags EFD_CLOEXEC 0 2 0 ? != & flags EFD_SEMAPHORE 0 4 0
    ( vec_set [GuestFd] . m fds fd g )
    ( cpu_wz . m cpu 0 fd )
}

// The counter is PipeState.head, an unsigned number that dup and fork share;
// GuestFd.eval is the eventfd's number, by which the threads that wait for it
// are found whatever descriptor they used.
: i EFD_MAX -2  // 0xfffffffffffffffe

inline @ u64_less i a i b → b { ^ < ^^ a << 1 63 ^^ b << 1 63 }

// What waits for this eventfd in this process makes its call again. The other
// processes see the generation counter move.
@ efd_changed inout Machine m i id → v {
    : ~ i k 0
    ~ < k ( vec_len [Cpu] . m parked ) {
        ( vec_update [Cpu] . m parked k \ inout Cpu p → v {
            ? & & == . p tstate 1 | == . p pend_op 5 == . p pend_op 6 == . p pend_buf id {
                = . p tstate 0
                = . p wait_fd -1
            } {}
        } )
        = k + k 1
    }
    ( sys_bump m )
}

// Wait for the counter to change, with the call to be made again: op is 5 for
// a reader and 6 for a writer, as with a pipe.
@ efd_park inout Machine m i fd i id i op → v {
    = . . m cpu tstate 1
    = . . m cpu pend_op op
    = . . m cpu wait_fd fd
    = . . m cpu wait_addr -1
    = . . m cpu pend_buf id
    = . . m cpu wait_ev ( sys_ev m )
    = . . m cpu pc - . . m cpu pc 4
}

// eventfd read (from read_fd_into). Kernel semantics: a read
// SHORTER than 8 bytes is EINVAL, but a longer read still moves
// exactly one 8-byte counter value and returns 8 — qemu answers
// EAGAIN (not EINVAL) for read(evfd, buf, 64) at counter 0, which
// is what curl's resolver loop issues; answering EINVAL there sends
// the guest into a retry loop that never reaches the clones.
@ efd_read inout Machine m i fd i buf i count → i {
    ? < count 8 { ^ - 0 LINUX_EINVAL } {}
    ? ! ( mem_ok . m mem buf 8 ) { ^ - 0 LINUX_EFAULT } {}
    : ~ i id 0
    : ~ i sflags 0
    : ~ ( Locked PipeState ) counter ( locked_new [PipeState] @ PipeState { ( vec_new [u] ) 0 0 0 } )
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → { ^ - 0 LINUX_EBADF }
        T f → { = id . f eval = sflags . f sflags = counter ( mem_dup . f pipe ) }
    }
    // the whole of it, or with EFD_SEMAPHORE one
    : i amount ( locked_apply [PipeState i] counter \ inout PipeState p → i {
        ? == . p head 0 { ^ 0 } {}
        : i n ? != & sflags 4 0 1 . p head
        = . p head - . p head n
        ^ n
    } )
    ? != amount 0 {
        ( mem_w64 . m mem buf amount )
        ( efd_changed m id )
        ^ 8
    } {}
    ? != & sflags 1 0 { ^ - 0 LINUX_EAGAIN } {}
    ( efd_park m fd id 5 )
    ^ 0
}

// eventfd write (from sys_write): 8 bytes only. A sum past EFD_MAX has to
// wait until somebody reads.
@ efd_write inout Machine m i fd i buf i count → i {
    ? != count 8 { ^ - 0 LINUX_EINVAL } {}
    ? ! ( mem_ok . m mem buf 8 ) { ^ - 0 LINUX_EFAULT } {}
    : i val ( mem_r64 . m mem buf )
    ? == val -1 { ^ - 0 LINUX_EINVAL } {}
    : ~ i id 0
    : ~ i sflags 0
    : ~ ( Locked PipeState ) counter ( locked_new [PipeState] @ PipeState { ( vec_new [u] ) 0 0 0 } )
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → { ^ - 0 LINUX_EBADF }
        T f → { = id . f eval = sflags . f sflags = counter ( mem_dup . f pipe ) }
    }
    : b added ( locked_apply [PipeState b] counter \ inout PipeState p → b {
        ? ( u64_less - EFD_MAX . p head val ) { ^ F } {}
        = . p head + . p head val
        ^ T
    } )
    ? added { ( efd_changed m id ) ^ 8 } {}
    ? != & sflags 1 0 { ^ - 0 LINUX_EAGAIN } {}
    ( efd_park m fd id 6 )
    ^ 0
}

// ── pipes (the process model) ─────────────────────────────────────
// In-emulator pipes: both ends are GuestFds (kind 9) sharing one
// Locked PipeState, so fork's fd-table copy shares the pipe like the
// kernel shares the inode — no host fd, no new FFI. Blocking waits
// park with the PC rewound to the svc and wait_ev set to the current
// generation counter; the run loop resumes the thread only when the
// counter has moved (sys_bump on every pipe write/close), so a
// re-executed read/write re-checks the then-current state — no
// livelock, no missed wakeup. sflags bit 0 = O_NONBLOCK, bit 1 =
// CLOEXEC (per-fd; the nonblock bit is per-fd too — a documented
// approximation of the kernel's shared file-status flags).

// Close one fd, releasing whatever it holds (pipe end counts,
// socket handle, writable-file bookkeeping). Used by sys_close and
// dup3's implicit close of the target.
// -EIO's reason, -1, when the host did not take what was last written.
@ fd_close inout Machine m i fd → i {
    : ~ i r 0
    : ~ i kind -1
    : ~ i pdir 0
    : ~ i ofd 0
    : ~ i body 0
    : ~ ( Locked PipeState ) pipe ( locked_new [PipeState] @ PipeState { ( vec_new [u] ) 0 0 0 } )
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → { = kind . f kind = pdir . f pdir = pipe ( mem_dup . f pipe ) = ofd . f ofd = body . f body }
    }
    ? == kind 9 {
        ( locked_update [PipeState] pipe \ inout PipeState p → v {
            ? == pdir 0 { = . p nread - . p nread 1 } { = . p nwrite - . p nwrite 1 }
        } )
        ( sys_bump m )
    } {}
    // a closing file fd drops its OFD reference; the entry (and any
    // flock lock on it) dies with the last reference
    ? != ofd 0 {
        ? ( sys_ofd_decref m ofd ) {
            = r ( body_close m body )
            ( sys_bump m )
        } {}
    } {}
    ( vec_update [GuestFd] . m fds fd \ inout GuestFd g → v {
        = . g kind 0
        = . g pos 0
        = . g conn ( tcp_conn_none )
        = . g sstate 0
        = . g soerror 0
        = . g sflags 0
        = . g ofd 0
        = . g body 0
    } )
    ^ r
}

// flock (32) — zig's cache manifest lock (flock(fd,
// LOCK_EX|LOCK_NB) on the cache lock file; ENOSYS made zig abort
// with "checking cache failed: manifest_create Unexpected"). Locks
// live on the open file description (machine.nu's OfdEnt registry):
// two independent opens of the same file conflict, a dup'd or
// fork-inherited descriptor shares the lock — flock(2) semantics.
// LOCK_SH=1, LOCK_EX=2, LOCK_NB=4, LOCK_UN=8; any other bit is
// EINVAL. Contention answers -EWOULDBLOCK (= EAGAIN = 11) under
// LOCK_NB; a blocking call parks (pend_op 7, PC rewound, generation
// counter) and re-executes when a lock is released. Non-file
// descriptors (pipes, sockets, eventfds, stdio, directories) answer
// EBADF. Approximations: LOCK_SH|LOCK_EX together is treated as
// LOCK_EX; a failed lock conversion keeps the old lock (the kernel
// drops it); flock on stdio is refused even when the host descriptor
// is a regular file.
@ sys_flock inout Machine m → v {
    = . . m cpu pend_op 0
    : i fd ( cpu_rz . m cpu 0 )
    : i op ( cpu_rz . m cpu 1 )
    ? != & op ~ 15 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v
    } {}
    : ~ i ofd 0
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → { = ofd . f ofd }
    }
    ? == ofd 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
    } {}
    ? != & op 8 0 {
        // LOCK_UN
        ? == ( sys_ofd_lock m ofd 0 ) -1 {
            ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
        } {}
        ( sys_bump m )
        ( cpu_wz . m cpu 0 0 )
        ^ v
    } {}
    : i want ? != & op 2 0 2 1
    : i r ( sys_ofd_lock m ofd want )
    ? == r -1 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
    } {}
    ? == r 0 {
        // it may have been exclusive before
        ( sys_bump m )
        ( cpu_wz . m cpu 0 0 ) ^ v
    } {}
    ? != & op 4 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EAGAIN ) ^ v
    } {}
    // blocking and contended: park and re-execute on the next
    // generation change (a release bumps it). The argument registers
    // stay untouched — the re-executed svc reads them again.
    = . . m cpu tstate 1
    = . . m cpu pend_op 7
    = . . m cpu wait_fd fd
    = . . m cpu wait_ev ( sys_ev m )
    = . . m cpu pc - . . m cpu pc 4
}

// pipe2 (59): two kind-9 ends sharing one fresh PipeState. flags may
// carry O_CLOEXEC (0x80000) and O_NONBLOCK (0x800); anything else is
// EINVAL. The fd pair is written as two i32 at the guest pointer.
@ sys_pipe2 inout Machine m → v {
    : i fds ( cpu_rz . m cpu 0 )
    : i flags ( cpu_rz . m cpu 1 )
    ? != & flags ~ 0x80800 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v
    } {}
    ? ! ( mem_ok . m mem fds 8 ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
    } {}
    : ( Locked PipeState ) ps ( locked_new [PipeState] @ PipeState { ( vec_new [u] ) 0 1 1 } )
    : i sf | ? != & flags 0x80000 0 2 0 ? != & flags 0x800 0 1 0
    // share the state before moving the original into the read end
    : GuestFd wg ( guest_fd_new )
    = . wg kind 9
    = . wg pdir 1
    = . wg pipe ( mem_dup ps )
    = . wg sflags sf
    : GuestFd rg ( guest_fd_new )
    = . rg kind 9
    = . rg pdir 0
    = . rg pipe ps
    = . rg sflags sf
    // install the read end BEFORE allocating the write end: the
    // allocator takes the lowest free slot, and an uninstalled slot
    // would be handed out twice
    : i rfd ( gf_fd_alloc m )
    ? < rfd 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EMFILE ) ^ v } {}
    ( vec_set [GuestFd] . m fds rfd rg )
    : i wfd ( gf_fd_alloc m )
    ? < wfd 0 { : i r ( fd_close m rfd ) ( cpu_wz . m cpu 0 - 0 LINUX_EMFILE ) ^ v } {}
    ( vec_set [GuestFd] . m fds wfd wg )
    ( mem_w32 . m mem fds rfd )
    ( mem_w32 . m mem + fds 4 wfd )
    ( cpu_wz . m cpu 0 0 )
}

// dup3 (24): newfd becomes a copy of oldfd (sharing pipe/socket
// state via mem_dup), atomically closing any previous newfd.
// flags may carry O_CLOEXEC. oldfd == newfd is EINVAL.
@ sys_dup3 inout Machine m → v {
    : i oldfd ( cpu_rz . m cpu 0 )
    : i newfd ( cpu_rz . m cpu 1 )
    : i flags ( cpu_rz . m cpu 2 )
    ? != & flags ~ 0x80000 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v
    } {}
    ? == oldfd newfd {
        ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v
    } {}
    ? | < newfd 0 >= newfd FD_LIMIT {
        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
    } {}
    : ~ i okind -1
    : ~ GuestFd src ( guest_fd_new )
    ?? ( vec_get [GuestFd] . m fds oldfd ) {
        F → {}
        T f → { = okind . f kind = src ( mem_dup f ) }
    }
    ? | == okind -1 == okind 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
    } {}
    // grow the table to newfd, closing a live target first
    ~ <= ( vec_len [GuestFd] . m fds ) newfd {
        ( vec_push [GuestFd] . m fds ( guest_fd_new ) )
    }
    : ~ i tkind -1
    ?? ( vec_get [GuestFd] . m fds newfd ) {
        F → {}
        T f → { = tkind . f kind }
    }
    ? | != tkind -1 != tkind 0 { : i r ( fd_close m newfd ) } {}
    // a dup'd pipe end is another open end: count it
    ? == okind 9 {
        : ~ ( Locked PipeState ) pipe ( locked_new [PipeState] @ PipeState { ( vec_new [u] ) 0 0 0 } )
        : ~ i pdir 0
        ?? ( vec_get [GuestFd] . m fds oldfd ) {
            F → {}
            T f → { = pipe ( mem_dup . f pipe ) = pdir . f pdir }
        }
        ( locked_update [PipeState] pipe \ inout PipeState p → v {
            ? == pdir 0 { = . p nread + . p nread 1 } { = . p nwrite + . p nwrite 1 }
        } )
    } {}
    // a dup'd file descriptor shares the open file description
    ? != . src ofd 0 { ( sys_ofd_incref m . src ofd ) } {}
    = . src sflags | & . src sflags ~ 2 ? != & flags 0x80000 0 2 0
    ( vec_set [GuestFd] . m fds newfd src )
    ( cpu_wz . m cpu 0 newfd )
}

// Read from a pipe read end. Answers the byte count, 0 at EOF (all
// write ends closed), -EAGAIN under O_NONBLOCK, or parks (PC rewound,
// pend_op 5, wait_ev set) for the run loop to resume on the next
// generation change.
@ pipe_read inout Machine m i fd i buf i count → i {
    ? ! ( mem_ok . m mem buf count ) { ^ - 0 LINUX_EFAULT } {}
    : ~ i sflags 0
    : ~ ( Locked PipeState ) pipe ( locked_new [PipeState] @ PipeState { ( vec_new [u] ) 0 0 0 } )
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → { ^ - 0 LINUX_EBADF }
        T f → { = sflags . f sflags = pipe ( mem_dup . f pipe ) }
    }
    : ( Vec u ) data ( locked_apply [PipeState ( Vec u )] pipe \ inout PipeState p → ( Vec u ) {
        : i avail - ( vec_len [u] . p buf ) . p head
        ? <= avail 0 { ^ ( vec_new [u] ) } {}
        : i n ? < count avail count avail
        : ( Vec u ) out ( vec_new [u] )
        : ~ i k 0
        ~ < k n {
            ( vec_push [u] out ( vec_at [u] . p buf + . p head k ) )
            = k + k 1
        }
        = . p head + . p head n
        ? >= . p head ( vec_len [u] . p buf ) {
            = . p buf ( vec_new [u] )
            = . p head 0
        } {}
        // what has been read goes, also when the pipe never runs empty
        ? >= . p head PIPE_CAP {
            : ( Vec u ) rest ( vec_new [u] )
            : ~ i j . p head
            ~ < j ( vec_len [u] . p buf ) {
                ( vec_push [u] rest ( vec_at [u] . p buf j ) )
                = j + j 1
            }
            = . p buf rest
            = . p head 0
        } {}
        ^ out
    } )
    : i n ( vec_len [u] data )
    ? > n 0 {
        : ~ i k 0
        ~ < k n {
            ( mem_w8 . m mem + buf k ( vec_at [u] data k ) )
            = k + k 1
        }
        ( sys_bump m )  // a writer may be waiting for the room
        ^ n
    } {}
    : i nwrite ( locked_apply [PipeState i] pipe \ inout PipeState p → i { ^ . p nwrite } )
    ? == nwrite 0 { ^ 0 } {}  // EOF
    ? != & sflags 1 0 { ^ - 0 LINUX_EAGAIN } {}
    // blocking read on an empty pipe with writers open: park and
    // re-execute on the next generation change
    = . . m cpu tstate 1
    = . . m cpu pend_op 5
    = . . m cpu wait_fd fd
    = . . m cpu wait_ev ( sys_ev m )
    = . . m cpu pc - . . m cpu pc 4
    ^ 0
}

// Write to a pipe write end. Answers the byte count, -EPIPE when all
// read ends are closed, -EAGAIN under O_NONBLOCK with no space, or
// parks (pend_op 6) when full. Writes larger than the free space are
// short (documented approximation; the workloads write small
// atomic records). Bumps the generation counter so parked readers
// wake.
@ pipe_write inout Machine m i fd i buf i count → i {
    ? | < count 0 ! ( mem_ok . m mem buf count ) { ^ - 0 LINUX_EFAULT } {}
    ? == count 0 { ^ 0 } {}
    : ~ i sflags 0
    : ~ ( Locked PipeState ) pipe ( locked_new [PipeState] @ PipeState { ( vec_new [u] ) 0 0 0 } )
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → { ^ - 0 LINUX_EBADF }
        T f → { = sflags . f sflags = pipe ( mem_dup . f pipe ) }
    }
    : i nread ( locked_apply [PipeState i] pipe \ inout PipeState p → i { ^ . p nread } )
    ? == nread 0 { ( signal_raise m SIGPIPE ) ^ - 0 LINUX_EPIPE } {}
    : i space ( locked_apply [PipeState i] pipe \ inout PipeState p → i {
        ^ - PIPE_CAP - ( vec_len [u] . p buf ) . p head
    } )
    ? <= space 0 {
        ? != & sflags 1 0 { ^ - 0 LINUX_EAGAIN } {}
        = . . m cpu tstate 1
        = . . m cpu pend_op 6
        = . . m cpu wait_fd fd
        = . . m cpu wait_ev ( sys_ev m )
        = . . m cpu pc - . . m cpu pc 4
        ^ 0
    } {}
    : i n ? < count space count space
    // copy the guest bytes out, then append under the lock
    : ( Vec u ) data ( vec_new [u] )
    : ~ i k 0
    ~ < k n {
        ( vec_push [u] data ( mem_r8 . m mem + buf k ) )
        = k + k 1
    }
    ( locked_update [PipeState] pipe \ inout PipeState p → v {
        : ~ i j 0
        ~ < j n {
            ( vec_push [u] . p buf ( vec_at [u] data j ) )
            = j + j 1
        }
    } )
    ( sys_bump m )
    ^ n
}

// wait4 (260): looks up the child in the shared process
// table: exited → writes status ((code & 0xff) << 8 for a normal
// exit; no machine delivers signals) to the guest pointer and returns
// the pid; still running → parks (pend_op 4, PC rewound, wait_ev set)
// for the run loop to resume when the generation counter moves (the
// child's exit bumps it); no such child → -ECHILD. options WNOHANG
// (1) returns 0 instead of parking. pid -1 waits for any child.
@ sys_wait4 inout Machine m → v {
    : i pid ( cpu_rz . m cpu 0 )
    : i statusp ( cpu_rz . m cpu 1 )
    : i options ( cpu_rz . m cpu 2 )
    : i my_pid . m pid
    // snapshot the process table (fresh Vec built inside the closure —
    // locked_get would refuse to hand out a handle-containing copy)
    : ( Vec ProcEntry ) snap ( locked_apply [SysState ( Vec ProcEntry )] . m sys \ inout SysState s → ( Vec ProcEntry ) {
        : ( Vec ProcEntry ) out ( vec_new [ProcEntry] )
        : ~ i k 0
        ~ < k ( vec_len [ProcEntry] . s procs ) {
            ( vec_push [ProcEntry] out ( vec_at [ProcEntry] . s procs k ) )
            = k + k 1
        }
        ^ out
    } )
    : ~ i found -1
    : ~ i state 0
    : ~ i code 0
    : ~ i k 0
    ~ < k ( vec_len [ProcEntry] snap ) {
        : ProcEntry e ( vec_at [ProcEntry] snap k )
        ? == . e ppid my_pid {
            ? | == pid -1 == . e pid pid {
                // state 2 = already reaped: a second wait4 must not
                // return this child again; one that has exited comes
                // before one that still runs
                ? & != . e state 2 != state 1 {
                    = found . e pid
                    = state . e state
                    = code . e exit_code
                } {}
            } {}
        } {}
        = k + k 1
    }
    ? == found -1 {
        ( cpu_wz . m cpu 0 - 0 LINUX_ECHILD ) ^ v
    } {}
    ? == state 1 {
        // the child stays to be waited for when its status has no place
        ? & != statusp 0 ! ( mem_ok . m mem statusp 4 ) { ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v } {}
        ? != statusp 0 { ( mem_w32 . m mem statusp ? >= code 256 - code 256 << & code 255 8 ) } {}
        // reap the zombie: mark the entry so a later wait4 sees
        // ECHILD instead of returning this child again
        ( locked_update [SysState] . m sys \ inout SysState s → v {
            : ~ i j 0
            ~ < j ( vec_len [ProcEntry] . s procs ) {
                ( vec_update [ProcEntry] . s procs j \ inout ProcEntry e → v {
                    ? == . e pid found {
                        ? == . e ppid my_pid { = . e state 2 } {}
                    } {}
                } )
                = j + j 1
            }
        } )
        ( cpu_wz . m cpu 0 found ) ^ v
    } {}
    ? != & options 1 0 {
        ( cpu_wz . m cpu 0 0 ) ^ v  // WNOHANG: still running → 0
    } {}
    // park and re-execute when the generation counter moves. x0-x2
    // keep the syscall args untouched — the re-executed svc reads
    // them again (writing a park-time return value here would
    // destroy the pid argument)
    = . . m cpu tstate 1
    = . . m cpu pend_op 4
    = . . m cpu wait_fd -1
    = . . m cpu wait_ev ( sys_ev m )
    = . . m cpu pc - . . m cpu pc 4
}

// gettid (178): the calling thread's id (getpid stays the process id).
@ sys_gettid inout Machine m → v {
    ( cpu_wz . m cpu 0 . . m cpu tid )
}

// ── socket proxy (PF_INET TCP, client side) ────────────────────
//
// FFI ALLOWLIST — machine-enforced by tests/safety.sh. The hard rules
// constrain `unsafe`, not calls the compiler itself classifies as safe.
// Exactly ONE existing stdlib `& `c`` declaration is called from this
// file beyond the safe-wrapper surface and the pre-existing print
// builtins:
//
//     nurl_errno_get  (stdlib/core/posix.nu) — the host's errno.
//
// Why this one declaration and no safe alternative: the TcpConn API
// (stdlib/std/net.nu) is the only safe data path to a host connection —
// the runtime abstracts OS fds away, so raw read(2)/write(2) on a
// connection is unreachable from safe code — and its NetErr error union
// is too coarse for guest-visible semantics (NetOther covers
// ECONNREFUSED and EHOSTUNREACH alike). qemu-user proxies socket
// syscalls to the host kernel and returns the host's errno; reading it
// back is the faithful value, not an approximation, and host and guest
// are both Linux asm-generic so the numbering matches.
//
// DISCIPLINE: read errno ONLY immediately after a FAILED tcp_* call —
// never after a success, where it holds leftover garbage (exactly like
// real errno semantics). Every call site below carries this comment.
//
// Documented approximations (approved for this checkpoint; revisit only
// if the curl gate proves they matter): getsockname reads back a zeroed
// address (no safe local-address API); setsockopt accepts and returns
// success without applying (no safe API; the options curl sets do not
// change the byte stream); getsockopt other than SO_ERROR reads 0;
// shutdown / bind / listen / accept / poll / ppoll fall through to
// -ENOSYS with reporting; send writes all-or-fails (short-count
// divergence); a nonblocking connect completes synchronously inside
// connect() and reports -EINPROGRESS with the result deferred to
// getsockopt(SO_ERROR) — the guest-visible syscall sequence is
// identical, only the wall-clock timing inside connect differs.

// Map a FAILED tcp_* call to a guest errno. ALLOWLIST CALL:
// nurl_errno_get — read ONLY immediately after the failed call, never
// after a success (leftover garbage, as with real errno). Sanity-checked
// against the coarse NetErr table as fallback.
@ sock_errno NetErr e → i {
    : i h ( nurl_errno_get )
    ? & > h 0 < h 4096 { ^ h } {}
    ?? e {
        NetReset → { ^ 104 }
        NetTimeout → { ^ 11 }
        NetClosed → { ^ 104 }
        _ → { ^ 5 }
    }
}

// "a.b.c.d" for an IPv4 address held as (a<<24)|(b<<16)|(c<<8)|d.
@ sock_ip_str i saddr → String {
    : String s ( string_new )
    ( string_push_str s ( nurl_str_int & >> saddr 24 255 ) )
    ( string_push_char s 46 )
    ( string_push_str s ( nurl_str_int & >> saddr 16 255 ) )
    ( string_push_char s 46 )
    ( string_push_str s ( nurl_str_int & >> saddr 8 255 ) )
    ( string_push_char s 46 )
    ( string_push_str s ( nurl_str_int & saddr 255 ) )
    ^ s
}

// A 16-byte sockaddr_in: family u16 LE, port u16 BE, IPv4 u32 BE, 8 zero
// bytes of padding.
@ sock_addr i family i port i saddr → ( Vec u ) {
    : ( Vec u ) a ( vec_zeroed [u] 16 )
    ( vec_set [u] a 0 # u & family 255 )
    ( vec_set [u] a 1 # u & >> family 8 255 )
    ( vec_set [u] a 2 # u & >> port 8 255 )
    ( vec_set [u] a 3 # u & port 255 )
    ( vec_set [u] a 4 # u & >> saddr 24 255 )
    ( vec_set [u] a 5 # u & >> saddr 16 255 )
    ( vec_set [u] a 6 # u & >> saddr 8 255 )
    ( vec_set [u] a 7 # u & saddr 255 )
    ^ a
}

// Hand `whole` bytes, which lie in the machine as `data`, to a guest that says
// at lenp how much room it has: as much as fits, and the full length back.
// 0 or a negative errno.
@ sock_give inout Machine m i buf i lenp ( Vec u ) data → i {
    ? ! ( mem_ok . m mem lenp 4 ) { ^ - 0 LINUX_EFAULT } {}
    : i room ( vi_sx32 ( mem_r32 . m mem lenp ) )
    ? < room 0 { ^ - 0 LINUX_EINVAL } {}
    : i whole ( vec_len [u] data )
    : i n ? < room whole room whole
    ? ! ( mem_ok . m mem buf n ) { ^ - 0 LINUX_EFAULT } {}
    : b ok ( mem_write_bytes . m mem buf data 0 n )
    ( mem_w32 . m mem lenp whole )
    ^ 0
}

// Store a connect result into the fd's socket state (in place).
@ sock_set_state inout Machine m i fd i state i soerror → v {
    ( vec_update [GuestFd] . m fds fd \ inout GuestFd g → v {
        = . g sstate state
        = . g soerror soerror
    } )
}

// socket(198): AF_INET SOCK_STREAM only; the fd is bookkeeping
// until connect() — no host call yet. DGRAM and other domains are
// deferred (they fall through to the unimplemented report).
@ sys_socket inout Machine m → v {
    : i domain ( cpu_rz . m cpu 0 )
    : i type ( cpu_rz . m cpu 1 )
    : i protocol ( cpu_rz . m cpu 2 )
    : i basetype & type 15
    ? != domain AF_INET {
        // AF_INET6 datagram: the IPv6 capability probe (curl's
        // Curl_ipv6works, glibc's family detection) only opens and
        // closes the socket. A stub fd (kind 8, no host backing)
        // answers that probe; any real use (connect/send/recv) fails
        // honestly with EAFNOSUPPORT. Documented approximation.
        ? & == domain AF_INET6 == basetype SOCK_DGRAM {
            : i fd ( gf_fd_alloc m )
            ? < fd 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EMFILE ) ^ v } {}
            : GuestFd g ( guest_fd_new )
            = . g kind 8
            = . g sflags + ? != & type SOCK_NONBLOCK 0 1 0 ? != & type SOCK_CLOEXEC 0 2 0
            ( vec_set [GuestFd] . m fds fd g )
            ( cpu_wz . m cpu 0 fd )
            ^ v
        } {}
        ( cpu_wz . m cpu 0 - 0 LINUX_EAFNOSUPPORT ) ^ v
    } {}
    // AF_INET datagram (glibc's DNS resolver UDP socket): no host UDP
    // backing exists in the safe stdlib, so this is a stub fd (kind 8)
    // like the AF_INET6 probe above — any real use fails honestly with
    // EAFNOSUPPORT. Name resolution in the rootfs relies on /etc/hosts
    // (nsswitch "hosts: files"), which needs no DNS traffic; documented
    // an approximation.
    ? == basetype SOCK_DGRAM {
        : i fd ( gf_fd_alloc m )
        ? < fd 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EMFILE ) ^ v } {}
        : GuestFd g ( guest_fd_new )
        = . g kind 8
        = . g sfamily AF_INET
        = . g sflags + ? != & type SOCK_NONBLOCK 0 1 0 ? != & type SOCK_CLOEXEC 0 2 0
        ( vec_set [GuestFd] . m fds fd g )
        ( cpu_wz . m cpu 0 fd )
        ^ v
    } {}
    ? != basetype SOCK_STREAM {
        ( sys_unknown m 198 ) ^ v
    } {}
    ? & != protocol 0 != protocol 6 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EPROTONOSUPPORT ) ^ v
    } {}
    : i fd ( gf_fd_alloc m )
    ? < fd 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EMFILE ) ^ v } {}
    : GuestFd g ( guest_fd_new )
    = . g kind 6
    = . g sflags + ? != & type SOCK_NONBLOCK 0 1 0 ? != & type SOCK_CLOEXEC 0 2 0
    ( vec_set [GuestFd] . m fds fd g )
    ( cpu_wz . m cpu 0 fd )
}

// connect(203): parse the guest sockaddr_in, then tcp_connect (the only
// safe connect). Blocking sockets get 0 / -errno directly; nonblocking
// sockets get -EINPROGRESS with the outcome stored for SO_ERROR — the
// handshake itself happens synchronously inside this call (documented
// approximation: identical guest-visible sequence, different timing).
@ sys_connect inout Machine m → v {
    : i fd ( cpu_rz . m cpu 0 )
    : i addr ( cpu_rz . m cpu 1 )
    : i addrlen ( cpu_rz . m cpu 2 )
    : ~ i kind -1
    : ~ i state -1
    : ~ i sflags 0
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → { = kind . f kind = state . f sstate = sflags . f sflags }
    }
    ? | == kind -1 != kind 6 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
    } {}
    ? != state 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EISCONN ) ^ v
    } {}
    ? | < addrlen 16 ! ( mem_ok . m mem addr 16 ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v
    } {}
    : i family ( mem_r16 . m mem addr )
    ? != family AF_INET {
        ( cpu_wz . m cpu 0 - 0 LINUX_EAFNOSUPPORT ) ^ v
    } {}
    // as on a host without a network
    ? ! . m net { ( cpu_wz . m cpu 0 - 0 LINUX_ENETUNREACH ) ^ v } {}
    : i p0 ( mem_r8 . m mem + addr 2 )
    : i p1 ( mem_r8 . m mem + addr 3 )
    : i port + << p0 8 p1
    : i b0 ( mem_r8 . m mem + addr 4 )
    : i b1 ( mem_r8 . m mem + addr 5 )
    : i b2 ( mem_r8 . m mem + addr 6 )
    : i b3 ( mem_r8 . m mem + addr 7 )
    : i saddr | | << b0 24 << b1 16 | << b2 8 b3
    ?? ( tcp_connect ( string_data ( sock_ip_str saddr ) ) port ) {
        F e → {
            // ALLOWLIST CALL (via sock_errno): errno read ONLY immediately
            // after this FAILED tcp_connect, never after a success.
            : i en ( sock_errno e )
            ( sock_set_state m fd 2 en )
            ? != & sflags 1 0 {
                ( cpu_wz . m cpu 0 - 0 LINUX_EINPROGRESS )
            } {
                ( cpu_wz . m cpu 0 - 0 en )
            }
        }
        T c → {
            ? != & sflags 1 0 { ( tcp_set_timeout c 1 ) } {}
            : GuestFd g ( guest_fd_new )
            = . g kind 6
            = . g conn c
            = . g sfamily AF_INET
            = . g sport port
            = . g saddr saddr
            = . g sstate 1
            = . g soerror 0
            = . g sflags sflags
            ( vec_set [GuestFd] . m fds fd g )
            ? != & sflags 1 0 {
                ( cpu_wz . m cpu 0 - 0 LINUX_EINPROGRESS )
            } {
                ( cpu_wz . m cpu 0 0 )
            }
        }
    }
}

// sendto(206) — libc send() lowers to this with a NULL destination.
// MSG_NOSIGNAL needs no work (the emulator never raises signals).
@ sys_sendto inout Machine m → v {
    : i fd ( cpu_rz . m cpu 0 )
    : i buf ( cpu_rz . m cpu 1 )
    : i len ( cpu_rz . m cpu 2 )
    : i dest ( cpu_rz . m cpu 4 )
    : ~ i kind -1
    : ~ i state -1
    : ~ TcpConn conn ( tcp_conn_none )
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → { = kind . f kind = state . f sstate = conn ( mem_dup . f conn ) }
    }
    ? | == kind -1 != kind 6 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
    } {}
    ? != state 1 {
        ( cpu_wz . m cpu 0 - 0 LINUX_ENOTCONN ) ^ v
    } {}
    ? != dest 0 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EISCONN ) ^ v
    } {}
    ? <= len 0 {
        ( cpu_wz . m cpu 0 0 ) ^ v
    } {}
    ? ! ( mem_ok . m mem buf len ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
    } {}
    : ( Vec u ) data ( mem_read_vec . m mem buf len )
    ?? ( tcp_write_all conn data ) {
        F e → {
            // ALLOWLIST CALL (via sock_errno): only after this FAILED call.
            ( cpu_wz . m cpu 0 - 0 ( sock_errno e ) )
        }
        T → { ( cpu_wz . m cpu 0 len ) }
    }
}

@ sock_queued ( Locked PipeState ) ahead → i {
    ^ ( locked_apply [PipeState i] ahead \ inout PipeState p → i { ^ - ( vec_len [u] . p buf ) . p head } )
}

// Up to n bytes of what a poll has read from the host already; with `leave`
// they stay to be read again.
@ sock_ahead ( Locked PipeState ) ahead i n b leave → ( Vec u ) {
    ^ ( locked_apply [PipeState ( Vec u )] ahead \ inout PipeState p → ( Vec u ) {
        : ( Vec u ) out ( vec_new [u] )
        : i start . p head
        ~ & < ( vec_len [u] out ) n < . p head ( vec_len [u] . p buf ) {
            ( vec_push [u] out ( vec_at [u] . p buf . p head ) )
            = . p head + . p head 1
        }
        ? leave { = . p head start ^ out } {}
        ? >= . p head ( vec_len [u] . p buf ) {
            = . p buf ( vec_new [u] )
            = . p head 0
        } {}
        ^ out
    } )
}

// recvfrom(207): one tcp_read_chunk. NetClosed is an orderly EOF and
// answers 0; NetTimeout is the nonblocking emulation's EAGAIN (the
// 1 ms read timeout set at connect time on O_NONBLOCK sockets).
@ sys_recvfrom inout Machine m → v {
    : i fd ( cpu_rz . m cpu 0 )
    : i buf ( cpu_rz . m cpu 1 )
    : i len ( cpu_rz . m cpu 2 )
    : i srcaddr ( cpu_rz . m cpu 4 )
    : i addrlen ( cpu_rz . m cpu 5 )
    : ~ i kind -1
    : ~ i state -1
    : ~ i sfamily 0
    : ~ i sport 0
    : ~ i saddr 0
    : ~ ( Locked PipeState ) ahead ( locked_new [PipeState] @ PipeState { ( vec_new [u] ) 0 0 0 } )
    : ~ TcpConn conn ( tcp_conn_none )
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → {
            = kind . f kind
            = state . f sstate
            = conn ( mem_dup . f conn )
            = sfamily . f sfamily
            = sport . f sport
            = saddr . f saddr
            = ahead ( mem_dup . f pipe )
        }
    }
    ? | == kind -1 != kind 6 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
    } {}
    ? != state 1 {
        ( cpu_wz . m cpu 0 - 0 LINUX_ENOTCONN ) ^ v
    } {}
    ? <= len 0 {
        ( cpu_wz . m cpu 0 0 ) ^ v
    } {}
    ? ! ( mem_ok . m mem buf len ) {
        ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v
    } {}
    // ppoll read-ahead: drain the probe buffer first — poll must not
    // consume, so recv returns the buffered bytes before new host reads
    // MSG_PEEK (2) leaves what it reads; MSG_DONTWAIT (0x40) does not wait, and
    // neither does a look at what is there. Both read into the queue first.
    : i how ( cpu_rz . m cpu 3 )
    : b peek != & how 2 0
    ? | peek != & how 0x40 0 {
        ? & != & how 0x40 0 == ( sock_probe m fd 1 ) 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EAGAIN ) ^ v } {}
    } {}
    // reported once, after what came before it
    : i failure ( sock_failure m fd )
    ? & != failure 0 == ( sock_queued ahead ) 0 {
        ( sock_failed m fd 0 )
        ( cpu_wz . m cpu 0 - 0 failure )
        ^ v
    } {}
    ? & peek == ( sock_queued ahead ) 0 {
        ?? ( tcp_read_chunk conn 65536 ) {
            F e → {
                ?? e {
                    NetClosed → { ( cpu_wz . m cpu 0 0 ) }
                    NetTimeout → { ( cpu_wz . m cpu 0 - 0 LINUX_EAGAIN ) }
                    // ALLOWLIST CALL (via sock_errno): only after this FAILED call.
                    _ → { ( cpu_wz . m cpu 0 - 0 ( sock_errno e ) ) }
                }
                ^ v
            }
            T data → { ( locked_update [PipeState] ahead \ inout PipeState p → v { ( vec_extend [u] . p buf data ) } ) }
        }
    } {}
    : ( Vec u ) early ( sock_ahead ahead len peek )
    : i n ( vec_len [u] early )
    ? > n 0 {
        : b ok ( mem_write_bytes . m mem buf early 0 n )
        ( cpu_wz . m cpu 0 n )
        ? != srcaddr 0 {
            : i r ( sock_give m srcaddr addrlen ( sock_addr sfamily sport saddr ) )
            ? < r 0 { ( cpu_wz . m cpu 0 r ) } {}
        } {}
        ^ v
    } {}
    ? peek { ( cpu_wz . m cpu 0 0 ) ^ v } {}
    ?? ( tcp_read_chunk conn len ) {
        F e → {
            ?? e {
                NetClosed → { ( cpu_wz . m cpu 0 0 ) }
                NetTimeout → { ( cpu_wz . m cpu 0 - 0 LINUX_EAGAIN ) }
                _ → {
                    // ALLOWLIST CALL (via sock_errno): only after this FAILED call.
                    ( cpu_wz . m cpu 0 - 0 ( sock_errno e ) )
                }
            }
        }
        T v → {
            : i n ( vec_len [u] v )
            ( mem_write_bytes . m mem buf v 0 n )
            ( cpu_wz . m cpu 0 n )
            ? != srcaddr 0 {
                : i r ( sock_give m srcaddr addrlen ( sock_addr sfamily sport saddr ) )
                ? < r 0 { ( cpu_wz . m cpu 0 r ) } {}
            } {}
        }
    }
}

// getsockname(204). DOCUMENTED APPROXIMATION: the runtime exposes no
// safe local-address API for a connection, so the local port and
// address read back as zero.
@ sys_getsockname inout Machine m → v {
    : i fd ( cpu_rz . m cpu 0 )
    : i addr ( cpu_rz . m cpu 1 )
    : i addrlen ( cpu_rz . m cpu 2 )
    : ~ i kind -1
    ?? ( vec_get [GuestFd] . m fds fd ) { F → {} T f → { = kind . f kind } }
    ? | == kind -1 != kind 6 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
    } {}
    ( cpu_wz . m cpu 0 ( sock_give m addr addrlen ( sock_addr AF_INET 0 0 ) ) )
}

// getpeername(205): the peer address connect() gave, written back in
// sockaddr_in form — exact, no approximation.
@ sys_getpeername inout Machine m → v {
    : i fd ( cpu_rz . m cpu 0 )
    : i addr ( cpu_rz . m cpu 1 )
    : i addrlen ( cpu_rz . m cpu 2 )
    : ~ i kind -1
    : ~ i state -1
    : ~ i sfamily 0
    : ~ i sport 0
    : ~ i saddr 0
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → {
            = kind . f kind
            = state . f sstate
            = sfamily . f sfamily
            = sport . f sport
            = saddr . f saddr
        }
    }
    ? | == kind -1 != kind 6 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
    } {}
    ? != state 1 {
        ( cpu_wz . m cpu 0 - 0 LINUX_ENOTCONN ) ^ v
    } {}
    ( cpu_wz . m cpu 0 ( sock_give m addr addrlen ( sock_addr sfamily sport saddr ) ) )
}

// setsockopt(208). DOCUMENTED APPROXIMATION: accepted and answered
// success but not applied to the host socket (no safe API); the options
// curl sets (TCP_NODELAY, keepalive) do not change the byte stream.
@ sys_setsockopt inout Machine m → v {
    : i fd ( cpu_rz . m cpu 0 )
    : ~ i kind -1
    ?? ( vec_get [GuestFd] . m fds fd ) { F → {} T f → { = kind . f kind } }
    ? | == kind -1 != kind 6 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
    } {}
    ( cpu_wz . m cpu 0 0 )
}

// getsockopt(209): SO_ERROR answers the stored connect errno (the
// nonblocking-connect completion check); anything else reads back 0
// (documented approximation).
@ sys_getsockopt inout Machine m → v {
    : i fd ( cpu_rz . m cpu 0 )
    : i level ( cpu_rz . m cpu 1 )
    : i optname ( cpu_rz . m cpu 2 )
    : i optval ( cpu_rz . m cpu 3 )
    : i optlen ( cpu_rz . m cpu 4 )
    : ~ i kind -1
    : ~ i soerror 0
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → { = kind . f kind = soerror . f soerror }
    }
    ? | == kind -1 != kind 6 {
        ( cpu_wz . m cpu 0 - 0 LINUX_EBADF ) ^ v
    } {}
    : ( Vec u ) value ( vec_zeroed [u] 4 )
    ? & == level SOL_SOCKET == optname SO_ERROR {
        ? == soerror 0 { = soerror ( sock_failure m fd ) } {}
        ( vec_set [u] value 0 # u & soerror 255 )
        ( vec_set [u] value 1 # u & >> soerror 8 255 )
    } {}
    : i r ( sock_give m optval optlen value )
    // asking for it takes it
    ? & & == r 0 == level SOL_SOCKET == optname SO_ERROR {
        ( vec_update [GuestFd] . m fds fd \ inout GuestFd g → v { = . g soerror 0 } )
        ( sock_failed m fd 0 )
    } {}
    ( cpu_wz . m cpu 0 r )
}

// ── ppoll (73) ────────────────────────────────────────
// poll(2) with a timespec timeout; struct pollfd is 8 bytes:
// { i32 fd; i16 events; i16 revents }. revents is always written.
//
// Readiness model (cooperative emulator, synchronous host I/O):
// files/dirs/stdio are always ready for their natural direction;
// eventfd is readable when the counter is non-zero and always
// writable; a kind-6 socket is writable when connected, and readable
// when data is available — determined by a PROBE READ whose bytes are
// buffered with the socket (the PipeState of its GuestFd, which its
// copies share) so the next recvfrom drains the buffer first: polling must not consume.
//
// Blocking: pass 1 scans with 1 ms probes (a zero-timeout poll must
// still see available data). If nothing is ready and the timeout is
// non-zero, pass 2 probe-slices the POLLIN sockets (25 ms slices)
// until the deadline — real blocking for host network data. A poll
// set with NO connected POLLIN socket answers the timeout immediately
// (documented approximation: no parking on guest-signaled fds yet —
// if a curl flow ever needs another thread's write to wake a ppoll,
// this becomes a park + wake-on-write design). An infinite timeout is
// capped at 10 minutes. The probe read timeout is restored after every
// probe (nonblocking fds → 1 ms, blocking → none).

: i POLLIN 1
: i POLLPRI 2
: i POLLOUT 4
: i POLLERR 8
: i POLLHUP 16
: i POLLNVAL 32

// a failure of the connection that a look has met, for the next call to report
// or to ask for. It lies with the connection, in PipeState.nread, for all
// descriptors of it.
@ sock_failed inout Machine m i fd i err → v {
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → {
            : ( Locked PipeState ) shared ( mem_dup . f pipe )
            ( locked_update [PipeState] shared \ inout PipeState p → v { = . p nread err } )
        }
    }
}

@ sock_failure Machine m i fd → i {
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → { ^ 0 }
        T f → {
            ? | != . f kind 6 != . f sstate 1 { ^ 0 } {}
            : ( Locked PipeState ) shared ( mem_dup . f pipe )
            ^ ( locked_apply [PipeState i] shared \ inout PipeState p → i { ^ . p nread } )
        }
    }
}

// Probe-read one fd for POLLIN readiness; buffers any data (see
// above). Returns 1 when readable (data buffered or EOF), 0 else.
@ sock_probe inout Machine m i fd i slice_ms → i {
    : ~ i kind -1
    : ~ i state 0
    : ~ i sflags 0
    : ~ ( Locked PipeState ) ahead ( locked_new [PipeState] @ PipeState { ( vec_new [u] ) 0 0 0 } )
    : ~ TcpConn conn ( tcp_conn_none )
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → { ^ 0 }
        T f → {
            = kind . f kind
            = state . f sstate
            = sflags . f sflags
            = conn ( mem_dup . f conn )
            = ahead ( mem_dup . f pipe )
        }
    }
    ? | != kind 6 != state 1 { ^ 0 } {}
    ? > ( locked_apply [PipeState i] ahead \ inout PipeState p → i { ^ - ( vec_len [u] . p buf ) . p head } ) 0 { ^ 1 } {}
    ? != ( sock_failure m fd ) 0 { ^ 1 } {}
    ( tcp_set_timeout conn slice_ms )
    : ~ i res 0
    ?? ( tcp_read_chunk conn 65536 ) {
        F e → {
            ?? e {
                NetClosed → { = res 1 }  // EOF is readable
                NetTimeout → { = res 0 }
                // readable in that the next read answers at once
                // ALLOWLIST CALL (via sock_errno): only after this FAILED call.
                _ → { ( sock_failed m fd ( sock_errno e ) ) = res 1 }
            }
        }
        T data → {
            : i n ( vec_len [u] data )
            ? == n 0 {
                = res 1  // EOF
            } {
                ( locked_update [PipeState] ahead \ inout PipeState p → v { ( vec_extend [u] . p buf data ) } )
                = res 1
            }
        }
    }
    // restore the fd's read timeout (nonblocking → 1 ms, blocking → none)
    : i restore ? != & sflags 1 0 1 0
    ( tcp_set_timeout conn restore )
    ^ res
}

// revents for one pollfd entry (0 = not ready).
@ ppoll_one inout Machine m i fd i ev i probe_ms → i {
    : ~ i kind -1
    : ~ i state 0
    : ~ i pdir 0
    : ~ ( Locked PipeState ) pipe ( locked_new [PipeState] @ PipeState { ( vec_new [u] ) 0 0 0 } )
    ?? ( vec_get [GuestFd] . m fds fd ) {
        F → {}
        T f → {
            = kind . f kind
            = state . f sstate
            = pdir . f pdir
            = pipe ( mem_dup . f pipe )
        }
    }
    ? | == kind -1 == kind 0 { ^ POLLNVAL } {}
    ? == kind 1 { ^ & ev 7 } {}  // file: POLLIN|POLLPRI|POLLOUT
    ? == kind 11 { ^ & ev 7 } {}  // writable file: same
    ? == kind 9 {
        // pipe: read end is readable with data or at EOF (no writers);
        // write end is writable with space, or errors when no readers
        : i avail ( locked_apply [PipeState i] pipe \ inout PipeState p → i {
            ^ - ( vec_len [u] . p buf ) . p head
        } )
        : i nwrite ( locked_apply [PipeState i] pipe \ inout PipeState p → i { ^ . p nwrite } )
        : i nread ( locked_apply [PipeState i] pipe \ inout PipeState p → i { ^ . p nread } )
        // that the other side is gone is said whether asked for or not
        ? == pdir 0 {
            ^ | ? > avail 0 & ev POLLIN 0 ? == nwrite 0 POLLHUP 0
        } {
            ^ | ? > - PIPE_CAP avail 0 & ev POLLOUT 0 ? == nread 0 POLLERR 0
        }
    } {}
    ? == kind 2 { ^ & ev POLLIN } {}  // dir: readable
    ? == kind 3 { ^ & ev POLLIN } {}  // stdin: EOF is readable
    ? | == kind 4 == kind 5 { ^ & ev POLLOUT } {}
    ? == kind 7 {
        : i n ( locked_apply [PipeState i] pipe \ inout PipeState p → i { ^ . p head } )
        : ~ i r 0
        ? & ev POLLIN { ? != n 0 { = r | r POLLIN } {} } {}
        ? & ev POLLOUT { ? ( u64_less n EFD_MAX ) { = r | r POLLOUT } {} } {}
        ^ r
    } {}
    ? != kind 6 { ^ 0 } {}
    // kind 6 socket
    ? == state 2 { ^ | | POLLERR POLLHUP & ev POLLOUT } {}  // connect failed
    ? != state 1 { ^ 0 } {}  // fresh: nothing ready
    : ~ i r 0
    ? & ev POLLOUT { = r | r POLLOUT } {}  // sends never block
    ? & ev 3 {  // POLLIN|POLLPRI
        ? == ( sock_probe m fd probe_ms ) 1 { = r | r POLLIN } {}
    } {}
    ? != ( sock_failure m fd ) 0 { = r | r | POLLERR POLLHUP } {}
    ^ r
}

// Scan the whole array, write revents, return the ready count.
@ ppoll_scan inout Machine m i fds i nfds i probe_ms → i {
    : ~ i count 0
    : ~ i k 0
    ~ < k nfds {
        : i fd ( vi_sx32 ( mem_r32 . m mem + fds * k 8 ) )
        ? >= fd 0 {
            : i ev ( mem_r16 . m mem + + fds * k 8 4 )
            : i rev ( ppoll_one m fd ev probe_ms )
            ? != rev 0 {
                ( mem_w16 . m mem + + fds * k 8 6 rev )
                = count + count 1
            } {}
        } {}
        = k + k 1
    }
    ^ count
}

@ sys_ppoll inout Machine m → v {
    : i fds ( cpu_rz . m cpu 0 )
    : i nfds ( cpu_rz . m cpu 1 )
    : i tsp ( cpu_rz . m cpu 2 )
    ? | < nfds 0 > nfds 1024 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    ? & > nfds 0 ! ( mem_ok . m mem fds * nfds 8 ) { ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v } {}
    ? ! ( poll_begin m tsp ( cpu_rz . m cpu 3 ) ) { ^ v } {}
    : ~ i k 0
    ~ < k nfds {
        ( mem_w16 . m mem + + fds * k 8 6 0 )
        = k + k 1
    }
    : i ready ( ppoll_scan m fds nfds 1 )
    ? > ready 0 { ( poll_answer m ready ) ^ v } {}
    ? ( poll_expired m ) { ( poll_answer m 0 ) ^ v } {}
    ( poll_again m )
}

// Polling makes the call again until something is ready or its time is over.
// The first time round takes the timeout, a timespec or 0 for none; F when it
// was a bad one and the call has been answered. While it waits, the mask at
// maskp is the thread's; a handler's frame keeps the old one, as with
// rt_sigsuspend.
@ poll_begin inout Machine m i tsp i maskp → b {
    : b again == . . m cpu pend_op 3
    = . . m cpu pend_op 0
    ? again { ^ T } {}
    = . . m cpu poll_until 0
    ? & != maskp 0 ! ( mem_ok . m mem maskp 8 ) { ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ F } {}
    ? == tsp 0 { ( poll_mask m maskp ) ^ T } {}
    ? ! ( mem_ok . m mem tsp 16 ) { ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ F } {}
    : i sec ( mem_r64 . m mem tsp )
    : i nsec ( mem_r64 . m mem + tsp 8 )
    ? | | < sec 0 < nsec 0 >= nsec 1000000000 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ F } {}
    = . . m cpu poll_until + + ( now_ms ) * sec 1000 / + nsec 999999 1000000
    ( poll_mask m maskp )
    ^ T
}

@ poll_mask inout Machine m i maskp → v {
    ? == maskp 0 { ^ v } {}
    = . . m cpu mask_kept . . m cpu sigmask
    = . . m cpu sigmask & ( mem_r64 . m mem maskp ) ~ 0x40100
}

@ poll_expired Machine m → b { ^ & != . . m cpu poll_until 0 >= ( now_ms ) . . m cpu poll_until }

@ poll_answer inout Machine m i r → v {
    = . . m cpu poll_until 0
    ? != . . m cpu mask_kept -1 {
        = . . m cpu sigmask . . m cpu mask_kept
        = . . m cpu mask_kept -1
    } {}
    ( cpu_wz . m cpu 0 r )
}

// Come back to the call: at once when nobody else could run meanwhile, after a
// short rest of the whole emulator then, and otherwise when the others have
// had their turn.
@ poll_again inout Machine m → v {
    : i now ( now_ms )
    : i until . . m cpu poll_until
    : i rest ? & != until 0 < - until now 10 - until now 10
    = . . m cpu pend_op 3
    = . . m cpu pc - . . m cpu pc 4
    ? | | >= ( machine_runnable m ) 0 ( machine_due m ) ! ( machine_alone m ) {
        = . . m cpu tstate 1
        = . . m cpu wait_ev ( sys_ev m )
        = . . m cpu wait_deadline + now rest
        ^ v
    } {}
    ( sleep_ms ? < rest 1 1 rest )
}

// pselect6: bit sets instead of a list
@ sys_pselect6 inout Machine m → v {
    : i nfds ( cpu_rz . m cpu 0 )
    ? | < nfds 0 > nfds 1024 { ( cpu_wz . m cpu 0 - 0 LINUX_EINVAL ) ^ v } {}
    : i words / + nfds 63 64
    : ~ i which 1
    ~ <= which 3 {
        : i set ( cpu_rz . m cpu which )
        ? & != set 0 ! ( mem_ok . m mem set * words 8 ) { ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v } {}
        = which + which 1
    }
    // the sixth argument points at the mask's address and its size
    : i both ( cpu_rz . m cpu 5 )
    ? & != both 0 ! ( mem_ok . m mem both 16 ) { ( cpu_wz . m cpu 0 - 0 LINUX_EFAULT ) ^ v } {}
    ? ! ( poll_begin m ( cpu_rz . m cpu 4 ) ? == both 0 0 ( mem_r64 . m mem both ) ) { ^ v } {}
    : ( Vec i ) out ( vec_zeroed [i] * 3 + words 1 )
    : ~ i ready 0
    = which 1
    ~ <= which 3 {
        : i set ( cpu_rz . m cpu which )
        : i ev ?? which { 1 → POLLIN 2 → POLLOUT _ → POLLPRI }
        ? != set 0 {
            : ~ i fd 0
            ~ < fd nfds {
                : i at / fd 64
                ? != & >> ( mem_r64 . m mem + set * at 8 ) % fd 64 1 0 {
                    ? == ( fd_kind m fd ) 0 { ( poll_answer m - 0 LINUX_EBADF ) ^ v } {}
                    // the end of what is read counts as something to read
                    // an error too, as something to read or to write
                    : i counts ? == which 1 | | POLLIN POLLHUP POLLERR ? == which 2 | POLLOUT POLLERR 0
                    ? & != counts 0 != & ( ppoll_one m fd ev 1 ) counts 0 {
                        : i w + * - which 1 words at
                        ( vec_set [i] out w | ( vec_at [i] out w ) << 1 % fd 64 )
                        = ready + ready 1
                    } {}
                } {}
                = fd + fd 1
            }
        } {}
        = which + which 1
    }
    ? & == ready 0 ! ( poll_expired m ) { ( poll_again m ) ^ v } {}
    = which 1
    ~ <= which 3 {
        : i set ( cpu_rz . m cpu which )
        ? != set 0 {
            : ~ i w 0
            ~ < w words {
                ( mem_w64 . m mem + set * w 8 ( vec_at [i] out + * - which 1 words w ) )
                = w + w 1
            }
        } {}
        = which + which 1
    }
    ( poll_answer m ready )
}

@ sys_dup inout Machine m → v { ( fcntl_dupfd m ( cpu_rz . m cpu 0 ) 0 F ) }

// ── execve (221) — replace the process image ─────────────
// The path, argv and envp are read from the CURRENT window first;
// the target is resolved inside the guest filesystem areas (--root /
// --tmp confinement via gf_resolve_any) and pre-validated; only then
// does machine_load_program swap in a fresh window + stack. On
// failure the syscall returns -errno and the machine is untouched
// (POSIX); on success it does not return to the old code — the cpu
// is re-initialized for the new image.

// Read a guest string vector (argv/envp): 64-bit pointers until a
// NULL entry, each pointing at a NUL-terminated string. Caps
// (zig cc execs itself as clang with ~500 arguments — the old
// 256-entry/4096-byte caps failed that with ENAMETOOLONG): 4096
// entries, 131072 bytes per string (the kernel's MAX_ARG_STRLEN =
// 32 pages), 2 MiB of string bytes per vector (the classic ARG_MAX;
// the kernel accounts argv+envp together against the stack rlimit —
// documented approximation).
@ guest_str_vec inout Machine m i arrp → !( Vec String ) GFErr {
    : ~ ( Vec String ) out ( vec_new [String] )
    : ~ i k 0
    : ~ i total 0
    ~ < k 4096 {
        ? ! ( mem_ok . m mem + arrp * k 8 8 ) { ^ @ !( Vec String ) GFErr { F GEfault } } {}
        : i p ( mem_r64 . m mem + arrp * k 8 )
        ? == p 0 { ^ @ !( Vec String ) GFErr { T out } } {}
        ?? ( gf_read_str m p 131072 ) {
            F e → { ^ @ !( Vec String ) GFErr { F e } }
            T s → {
                = total + total + ( string_len s ) 1
                ? > total 2097152 { ^ @ !( Vec String ) GFErr { F GNameTooLong } } {}
                ( vec_push [String] out s )
            }
        }
        = k + k 1
    }
    ^ @ !( Vec String ) GFErr { F GNameTooLong }
}

// ── binfmt_script: shebang execve ──────────────────────────
// The kernel parses "#!interp [optional-arg]" from the first 256
// bytes (BINPRM_BUF_SIZE) of a script and re-executes the
// interpreter with argv [interp, optional-arg, script-path,
// original argv[1..]] (the original argv[0] is dropped), recursing
// at most BINPRM_MAX_RECURSION (4) levels. The interpreter path is
// resolved through the SAME guestfs confinement as any exec target.

: Shebang {
    b script  // the image starts with #!
    b bad  // malformed (empty interpreter) → ENOEXEC
    String interp
    String arg  // empty = no optional argument
}

@ shebang_parse ( Vec u ) img → Shebang {
    : ~ Shebang r @ Shebang { F F ( string_from `` ) ( string_from `` ) }
    : i n ( vec_len [u] img )
    ? < n 2 { ^ r } {}
    ? | != ( vec_at [u] img 0 ) 35 != ( vec_at [u] img 1 ) 33 { ^ r } {}
    = . r script T
    // the line: up to the first \n within the first 256 bytes
    : i lim ? < n 256 n 256
    : ~ i e 2
    ~ & < e lim != ( vec_at [u] img e ) 10 { = e + e 1 }
    // strip trailing spaces/tabs/CR
    : ~ i end e
    ~ & > end 2 | | == ( vec_at [u] img - end 1 ) 32 == ( vec_at [u] img - end 1 ) 9 == ( vec_at [u] img - end 1 ) 13 {
        = end - end 1
    }
    // skip leading spaces/tabs after #!
    : ~ i s 2
    ~ & < s end | == ( vec_at [u] img s ) 32 == ( vec_at [u] img s ) 9 { = s + s 1 }
    ? >= s end { = . r bad T ^ r } {}
    // the interpreter token: up to the next space/tab (continue while
    // the char is NEITHER space NOR tab)
    : ~ i t s
    ~ & < t end & != ( vec_at [u] img t ) 32 != ( vec_at [u] img t ) 9 { = t + t 1 }
    : ~ String interp ( string_new )
    : ~ i k s
    ~ < k t {
        ( string_push_char interp # i ( vec_at [u] img k ) )
        = k + k 1
    }
    = . r interp interp
    // the optional argument: skip spaces/tabs, rest of the line
    : ~ i a t
    ~ & < a end | == ( vec_at [u] img a ) 32 == ( vec_at [u] img a ) 9 { = a + a 1 }
    ? < a end {
        : ~ String arg ( string_new )
        : ~ i k a
        ~ < k end {
            ( string_push_char arg # i ( vec_at [u] img k ) )
            = k + k 1
        }
        = . r arg arg
    } {}
    ^ r
}

// An element-wise clone of a string vector (vec_clone is not used on
// Vec String anywhere in this codebase; the elements are cloned
// explicitly so no inner buffer is aliased).
@ str_vec_clone ( Vec String ) v → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [String] v ) {
        ( vec_push [String] out ( string_clone ( vec_at [String] v k ) ) )
        = k + k 1
    }
    ^ out
}

// The binfmt_script argv: [interp, optional-arg, script-path,
// original argv[1..]].
@ shebang_argv String interp String arg String script ( Vec String ) argv → ( Vec String ) {
    : ( Vec String ) nav ( vec_new [String] )
    ( vec_push [String] nav ( string_clone interp ) )
    ? > ( string_len arg ) 0 { ( vec_push [String] nav ( string_clone arg ) ) } {}
    ( vec_push [String] nav ( string_clone script ) )
    : ~ i k 1
    ~ < k ( vec_len [String] argv ) {
        ( vec_push [String] nav ( string_clone ( vec_at [String] argv k ) ) )
        = k + k 1
    }
    ^ nav
}

@ sys_execve inout Machine m → v {
    : i pathp ( cpu_rz . m cpu 0 )
    : i argvp ( cpu_rz . m cpu 1 )
    : i envpp ( cpu_rz . m cpu 2 )
    ?? ( gf_read_str m pathp 4096 ) {
        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
        T path → {
            ?? ( guest_str_vec m argvp ) {
                F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
                T argv → {
                    ?? ( guest_str_vec m envpp ) {
                        F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) }
                        T env → { ( sys_execve_go m path argv env ) }
                    }
                }
            }
        }
    }
}

// The resolve + pre-validate + load + commit chain. A failure leaves the
// machine as it was: the load puts the new window in place last.
@ sys_execve_go inout Machine m String path ( Vec String ) argv ( Vec String ) env → v {
    // the program may be a file that was just written
    ( shared_sync m )
    ? != ( bodies_sync m ) 0 { ( cpu_wz . m cpu 0 - 0 LINUX_EIO ) ^ v } {}
    ? == ( string_len path ) 0 { ( cpu_wz . m cpu 0 - 0 LINUX_ENOENT ) ^ v } {}
    ? & == ( string_len . m cwd ) 0 ! ( gf_is_abs path ) { ( cpu_wz . m cpu 0 - 0 LINUX_ENOENT ) ^ v } {}
    : String abs ( gf_clean m ( gf_absolute m path ) )
    : ~ String cur abs
    : ~ ( Vec String ) curargv ( str_vec_clone argv )
    : ~ i depth 0
    : ~ b going T
    ~ going {
        = going F
        ?? ( gf_resolve_any m cur T ) {
            F e → { ( cpu_wz . m cpu 0 - 0 ( gf_errno e ) ) ^ v }
            T gp → {
                ?? ( read_file_bytes ( string_data . gp host ) ) {
                    F e → { ( cpu_wz . m cpu 0 - 0 LINUX_ENOENT ) ^ v }
                    T img → {
                        : Shebang sb ( shebang_parse img )
                        ? . sb bad {
                            ( cpu_wz . m cpu 0 - 0 LINUX_ENOEXEC ) ^ v
                        } {}
                        ? ! . sb script {
                            // the ELF path (unchanged)
                            ? < ( elf_span img ) 0 {
                                ( cpu_wz . m cpu 0 - 0 LINUX_ENOEXEC ) ^ v
                            } {}
                            : String err ( machine_load_program m img curargv env cur )
                            ? != ( string_len err ) 0 {
                                ( cpu_wz . m cpu 0 - 0 LINUX_ENOEXEC ) ^ v
                            } {}
                            ( shared_forget m )
                            ( sys_execve_commit m cur )
                            ^ v
                        } {}
                        // a script: redirect to the shebang interpreter
                        // (kernel binfmt_script, at most 4 levels)
                        ? >= depth 4 {
                            ( cpu_wz . m cpu 0 - 0 LINUX_ELOOP ) ^ v
                        } {}
                        = depth + depth 1
                        : String iabs ( gf_clean m ( gf_absolute m . sb interp ) )
                        = curargv ( shebang_argv . sb interp . sb arg cur curargv )
                        = cur iabs
                        = going T
                    }
                }
            }
        }
    }
}

// The commit half of a successful execve: close the CLOEXEC fds
// (sflags bit 1 — pipes via pipe2/F_SETFD, eventfds via EFD_CLOEXEC,
// dup3 targets via O_CLOEXEC; regular-file O_CLOEXEC is not tracked,
// a documented pre-existing infidelity — ld.so closes its file fds
// explicitly), re-initialize the cpu for the new image, drop the
// parked threads (exec de-threads), and record the new program path
// (AT_EXECFN / /proc/self/exe). pc and sp were set by the load; the
// tid (process id) survives the exec.
@ sys_execve_commit inout Machine m String abs → v {
    ( signals_exec . m signals )
    = . m precise F
    = . . m cpu alt_size 0
    : ~ i k 0
    ~ < k ( vec_len [GuestFd] . m fds ) {
        : ~ i kind -1
        : ~ i sflags 0
        ?? ( vec_get [GuestFd] . m fds k ) {
            F → {}
            T f → { = kind . f kind = sflags . f sflags }
        }
        ? & != kind 0 != & sflags 2 0 { : i r ( fd_close m k ) } {}
        = k + k 1
    }
    // a fresh single-threaded cpu for the new image — glibc's _start
    // reads the stack, not the registers (documented approximation)
    = . . m cpu x ( vec_zeroed [i] 31 )
    = . . m cpu f ( vec_zeroed [i] 64 )
    = . . m cpu nzcv 0
    = . . m cpu tpidr_el0 0
    = . . m cpu tpidr2_el0 0
    = . . m cpu tstate 0
    = . . m cpu wait_addr -1
    = . . m cpu wait_fd -1
    = . . m cpu wait_deadline 0
    = . . m cpu wait_ev 0
    = . . m cpu clear_tid 0
    = . . m cpu exit_code 0
    = . . m cpu pend_op 0
    = . . m cpu pend_fd -1
    = . . m cpu pend_buf 0
    = . m parked ( vec_new [Cpu] )
    // whichever thread it was, it is the process now
    = . . m cpu tid . m pid
    = . m prog ( string_clone abs )
    = . m exit_code 0
    = . m bad_word 0
}

// Report the collected unknown syscall numbers to stderr (once, when
// the machine has stopped).
@ machine_report inout Machine m → v {
    : i n ( vec_len [i] . m bad_syscalls )
    ? > n 0 {
        : String line ( string_new )
        ( string_push_str line `unimplemented syscalls (returned -ENOSYS):` )
        : ~ i k 0
        ~ < k n {
            ( string_push_char line 32 )
            ( string_push_int line ( vec_at [i] . m bad_syscalls k ) )
            = k + k 1
        }
        ( nurl_eprintln ( string_data line ) )
    } {}
}
