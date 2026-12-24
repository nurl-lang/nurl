// src/linux.nu — running a static RV64 Linux program in user mode.
//
// The process a program sees: its stack with arguments, environment and
// auxiliary vector, and the system calls. A call this file does not know
// answers ENOSYS, as an old kernel would, and is noted so that the caller
// can report it. There is one thread, and no signal is ever delivered: a
// fault ends the process.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/random.nu`
$ `stdlib/std/time.nu`
$ `proc.nu`
$ `elf.nu`
$ `linux_mem.nu`
$ `linux_file.nu`

: | ProcEnd {
    Exited i  // exit status
    Signalled i  // it sent itself this signal
    Faulted i i i  // cause, value, pc
    OutOfFuel
    Unloadable ElfErr
}

// ── start ───────────────────────────────────────────────────────

: i STACK_SIZE 8388608

// where a position-independent program goes
: i PIE_BASE 268435456

// Arguments and environment may take a quarter of the stack, as in Linux.
: i ARG_MAX 2097152

@ __push_str Machine m i at s t → i {
    : ( Vec u ) bytes ( bytes_from_str t )
    ( vec_push [u] bytes 0 )
    : i to - at ( vec_len [u] bytes )
    ( mem_write m to ( slice_from_vec [u] bytes ) T )
    ^ to
}

// what strings take on the stack, their pointers included
@ __room ( Vec String ) list → i {
    : ~ i n 8
    ~ x list { = n + n + ( string_len x ) 9 }
    ^ n
}

// Load a program and lay out its first stack frame: argc, argv, envp and
// the auxiliary vector, as the kernel does.
@ proc_load Proc p ( Slice u ) elf ( Vec String ) argv ( Vec String ) envp → !v ElfErr {
    : Machine m . p m
    ? > + ( __room argv ) ( __room envp ) ARG_MAX { ^ @ !v ElfErr { F @ ElfErr { ArgsTooLong } } } {}
    : ElfImage img \ ( elf_load m elf PIE_BASE )
    ( pset p P_BRK . img top )
    ( pset p P_BRK_MIN . img top )
    // one page is left free at the top of the address space
    : i top - << 1 & ( ctl m M_BITS ) 63 PAGE_SIZE
    : i bottom - top STACK_SIZE
    // a segment may have been put where the stack goes
    ? ( __any_mapped m bottom STACK_SIZE ) { ^ @ !v ElfErr { F @ ElfErr { BadLayout } } } {}
    ? ! ( mem_map m bottom STACK_SIZE | PG_R PG_W ) { ^ @ !v ElfErr { F @ ElfErr { TooBig } } } {}
    ( pset p P_MAP_TOP - bottom 1048576 )
    ( pset p P_MAP_MAX - bottom 1048576 )
    // sixteen bytes for AT_RANDOM
    : i random - top 16
    ( mem_write m random ( slice_from_vec [u] ( entropy p 16 ) ) T )
    : ~ i at random
    : ( Vec i ) frame ( vec_new [i] )
    ( vec_push [i] frame ( vec_len [String] argv ) )
    ~ a argv { = at ( __push_str m at ( string_data a ) ) ( vec_push [i] frame at ) }
    ( vec_push [i] frame 0 )
    ~ e envp { = at ( __push_str m at ( string_data e ) ) ( vec_push [i] frame at ) }
    ( vec_push [i] frame 0 )
    // AT_PHDR 3, PHENT 4, PHNUM 5, PAGESZ 6, BASE 7, FLAGS 8, ENTRY 9,
    // UID 11 to EGID 14, HWCAP 16 (a bit for each of A C D F I M),
    // CLKTCK 17, SECURE 23, RANDOM 25
    : [i aux [i | 3 . img phdr 4 . img phent 5 . img phnum 6 PAGE_SIZE 7 0 8 0 9 . img entry 11 1000 12 1000 13 1000 14 1000 16 4397 17 100 23 0 25 random 0 0]
    ~ x aux { ( vec_push [i] frame x ) }
    : i sp & - at * 8 ( vec_len [i] frame ) -16
    : ( Vec u ) raw ( vec_new [u] )
    ~ x frame { ( bytes_push_u64_le raw # u64 x ) }
    ? ! ( mem_write m sp ( slice_from_vec [u] raw ) T ) { ^ @ !v ElfErr { F @ ElfErr { TooBig } } } {}
    ( reg_set m 2 sp )
    ( reg_pc_set m . img entry )
    ^ @ !v ElfErr { T 0 }
}

// ── time and entropy ────────────────────────────────────────────

@ entropy Proc p i n → ( Vec u ) {
    ? == ( pst p P_FIXED ) 0 { ^ ( rand_bytes n ) } {}
    : ( Vec u ) o ( vec_new [u] )
    : ~ i k 0
    ~ < k n { ( vec_push [u] o # u & ( rng_next . p rng ) 255 ) = k + k 1 }
    ^ o
}

// The clocks: CLOCK_REALTIME 0, its coarse form 5 and, with no leap seconds
// told, CLOCK_TAI 11; CLOCK_MONOTONIC 1, 4, 6, 7; the time of the process and
// of its one thread, 2 and 3: how long it has been there without sleeping or
// waiting for input. A negative number names the processor clock of a
// process: its number, inverted, above three bits. Any other clock is not
// here, which -1 says.
@ __clock_of i number → i {
    : i n ( sx32 number )
    ? | & >= n 0 <= n 7 == n 11 { ^ n } {}
    ^ ? & & < n 0 != & n 3 3 ( __is_me ~ >> n 3 ) 2 -1
}

// What such a clock shows, in nanoseconds. Without the host's clock, a
// nanosecond is an instruction.
@ clock_ns Proc p i clock → i {
    ? != ( pst p P_FIXED ) 0 { ^ ( machine_retired . p m ) } {}
    ? | == clock 2 == clock 3 { ^ - - ( monotonic_ns ) ( pst p P_SINCE ) ( pst p P_SLEPT ) } {}
    ^ ? | | == clock 0 == clock 5 == clock 11 ( nurl_realtime_ns ) ( monotonic_ns )
}

@ __put_time Proc p i buf i ns i unit → i {
    ? == buf 0 { ^ 0 } {}
    : ( Vec u ) o ( vec_new [u] )
    ( bytes_push_u64_le o # u64 / ns 1000000000 )
    ( bytes_push_u64_le o # u64 / % ns 1000000000 unit )
    ^ ? ( mem_write . p m buf ( slice_from_vec [u] o ) F ) 0 - 0 EFAULT
}

@ __sys_getrandom Proc p i buf i n0 → i {
    : i n ( once n0 )
    ? ! ( user_range p buf n ) { ^ - 0 EFAULT } {}
    : ~ i done 0
    ~ < done n {
        // up to where the program may write, a page's worth at a time
        : i k ( mem_reach . p m + buf done ? > - n done PAGE_SIZE PAGE_SIZE - n done PG_W )
        ? == k 0 { ^ ? > done 0 done - 0 EFAULT } {}
        ( mem_write . p m + buf done ( slice_from_vec [u] ( entropy p k ) ) F )
        = done + done k
    }
    ^ n
}

// clock_gettime and clock_getres
@ __sys_clock Proc p i number i buf b res → i {
    : i clock ( __clock_of number )
    ? < clock 0 { ^ - 0 EINVAL } {}
    ? res { ^ ( __put_time p buf 1 1 ) } {}
    ^ ? == buf 0 - 0 EFAULT ( __put_time p buf ( clock_ns p clock ) 1 )
}

// gettimeofday, with a time zone nobody uses
@ __sys_timeofday Proc p i buf i zone → i {
    : i r ( __put_time p buf ( clock_ns p 0 ) 1000 )
    ? | < r 0 == zone 0 { ^ r } {}
    ^ ? ( mem_write . p m zone ( slice_from_vec [u] ( vec_zeroed [u] 8 ) ) F ) 0 - 0 EFAULT
}

// seconds, near 285 years: what fits in 64 bits of nanoseconds
: i SLEEP_MOST 9000000000

// Sleep for a time, or, with `until`, till the clock it names shows it. A
// process without the host's clock does not wait.
@ __sys_sleep Proc p i req i number b until → i {
    : i clock ( __clock_of number )
    ? < clock 0 { ^ - 0 EINVAL } {}
    // the clocks that go on while everybody sleeps
    ? ! | | | == clock 0 == clock 1 == clock 7 == clock 11 { ^ - 0 ENOTSUP } {}
    : ( Vec u ) raw ( vec_new [u] )
    ? ! ( mem_read . p m req 16 raw ) { ^ - 0 EFAULT } {}
    : i sec ( slice_u64_le ( slice_from_vec [u] raw ) 0 )
    : i ns ( slice_u64_le ( slice_from_vec [u] raw ) 8 )
    ? | | < sec 0 < ns 0 >= ns 1000000000 { ^ - 0 EINVAL } {}
    ? != ( pst p P_FIXED ) 0 { ^ 0 } {}
    // later than any clock comes to is as good as never
    : i want + * ? > sec SLEEP_MOST SLEEP_MOST sec 1000000000 ns
    : i began ( monotonic_ns )
    ? ! until { ( sleep_ms / + want 999999 1000000 ) } {}
    // somebody may set the clock meanwhile: look at it now and then
    ~ & until > want ( clock_ns p clock ) {
        : i left - want ( clock_ns p clock )
        ( sleep_ms ? > left 100000000 100 / + ? < left 0 0 left 999999 1000000 )
    }
    ( proc_idled p began )
    ^ 0
}

@ __any_mapped Machine m i va i len → b {
    : ~ i at va
    ~ < at + va len { ? != & ( cg . m pages >> at PAGE_LOG2 ) PG_MAP 0 { ^ T } {} = at + at PAGE_SIZE }
    ^ F
}

// ── system calls ────────────────────────────────────────────────

// Carry out the system call the machine stopped at and step over it.
// F when the process has ended. What Linux takes as an `int`, descriptors,
// process numbers, signals and flags among them, is the argument's low half.
@ proc_syscall Proc p → b {
    : Machine m . p m
    : i nr ( reg_get m 17 )
    : i a ( sys_arg p 0 )
    : i c ( sys_arg p 1 )
    : i d ( sys_arg p 2 )
    : i e ( sys_arg p 3 )
    : i a32 ( sx32 a )
    : i c32 ( sx32 c )
    : i d32 ( sx32 d )
    : i r ?? nr {
        29 → ? == ( fd_kind p a32 ) FD_FREE - 0 EBADF - 0 ENOTTY  // ioctl
        56 → ( sys_openat p a32 c d32 )
        57 → ( sys_close p a32 )
        62 → ( sys_lseek p a32 c d32 )
        63 → ( sys_read p a32 c d )
        64 → ( sys_write p a32 c d )
        65 → ( sys_vector p a32 c d F )
        66 → ( sys_vector p a32 c d T )
        67 → ( sys_pread p a32 c d e )
        78 → ( sys_readlinkat p a32 c ( sx32 e ) )
        79 → ( sys_fstatat p a32 c d ( sx32 e ) )
        80 → ( sys_fstat p a32 c )
        93 → ( __sys_exit p a )
        94 → ( __sys_exit p a )
        96 → 1  // set_tid_address: the one thread's id
        98 → ( __sys_futex p )
        99 → 0  // set_robust_list
        101 → ( __sys_sleep p a 1 F )
        113 → ( __sys_clock p a c F )
        114 → ( __sys_clock p a c T )
        115 → ( __sys_sleep p d a != & c 1 0 )  // TIMER_ABSTIME
        123 → ( __sys_affinity p a32 c32 d )
        124 → 0  // sched_yield
        // kill: 0 is its own process group
        129 → ? ( __is_me a32 ) ( __sys_kill p c32 ) - 0 ESRCH
        130 → ? <= a32 0 - 0 EINVAL ? == a32 1 ( __sys_kill p c32 ) - 0 ESRCH
        131 → ? | <= a32 0 <= c32 0 - 0 EINVAL ? & == a32 1 == c32 1 ( __sys_kill p d32 ) - 0 ESRCH
        134 → ( __sys_sigaction p a32 c d e )
        135 → ( __sys_sigprocmask p a32 c d e )
        160 → ( __sys_uname p a )
        169 → ( __sys_timeofday p a c )
        172 → 1
        173 → 0
        174 → 1000
        175 → 1000
        176 → 1000
        177 → 1000
        178 → 1
        214 → ( sys_brk p a )
        215 → ( sys_munmap p a c )
        216 → ( sys_mremap p a c d e )
        222 → ( sys_mmap p a c d e ( sx32 ( sys_arg p 4 ) ) ( sys_arg p 5 ) )
        226 → ( sys_mprotect p a c d )
        233 → ( sys_madvise p a c d32 )
        259 → 0  // riscv_flush_icache: a store already counts for fetches
        261 → ? ( __is_me a32 ) ( __sys_prlimit p c32 d e ) - 0 ESRCH
        // GRND_NONBLOCK 1; GRND_RANDOM 2 or GRND_INSECURE 4, not both
        278 → ? | != 0 & d32 -8 == & d 6 6 - 0 EINVAL ( __sys_getrandom p a c )
        _ → ( __sys_unknown p nr )
    }
    // no reservation of LR outlasts a system call, as in Linux
    ( hs . m hart H_RES -1 )
    ? != ( pst p P_DONE ) 0 { ^ F } {}
    ( reg_set m 10 r )
    ( reg_pc_set m + ( reg_pc m ) 4 )
    ^ T
}

@ __sys_unknown Proc p i nr → i {
    ~ x . p unknown { ? == x nr { ^ - 0 ENOSYS } {} }
    // a program can ask for any number; keep the report short
    ? < ( vec_len [i] . p unknown ) 64 { ( vec_push [i] . p unknown nr ) } {}
    ^ - 0 ENOSYS
}

@ __sys_exit Proc p i code → i {
    ( pset p P_EXIT & code 255 )
    ( pset p P_DONE 1 )
    ^ 0
}

// Does a process number mean this one? 0 is whoever asks.
@ __is_me i pid → b { ^ | == pid 0 == pid 1 }

// A signal to itself ends the process, as an uncaught one would, for no
// handler is ever run; but not one it ignores, nor SIGCHLD 17, SIGCONT 18,
// SIGURG 23 and SIGWINCH 28, which pass by one that does not wait for them.
@ __sys_kill Proc p i sig → i {
    ? | < sig 0 > sig SIGNALS { ^ - 0 EINVAL } {}
    ? | | | | == sig 0 == sig 17 == sig 18 == sig 23 == sig 28 { ^ 0 } {}
    ? == ( vec_at [i] . p actions * - sig 1 3 ) 1 { ^ 0 } {}
    ( pset p P_SIGNAL & sig 127 )
    ( pset p P_DONE 1 )
    ^ 0
}

// all signals but SIGKILL and SIGSTOP, which nobody can hold back
: i MASKABLE -262401

// What a program wants done about a signal is kept and told again.
@ __sys_sigaction Proc p i sig i new i old i size → i {
    ? != size 8 { ^ - 0 EINVAL } {}
    : ( Vec u ) raw ( vec_new [u] )
    ? != new 0 { ? ! ( mem_read . p m new 24 raw ) { ^ - 0 EFAULT } {} } {}
    // SIGKILL and SIGSTOP are nobody's to handle
    ? | | < sig 1 > sig SIGNALS & != new 0 | == sig 9 == sig 19 { ^ - 0 EINVAL } {}
    : i at * - sig 1 3
    : ( Vec u ) o ( vec_new [u] )
    : ~ i k 0
    ~ < k 3 { ( bytes_push_u64_le o # u64 ( vec_at [i] . p actions + at k ) ) = k + k 1 }
    ? != new 0 {
        : ( Slice u ) f ( slice_from_vec [u] raw )
        = k 0
        ~ < k 2 { ( vec_put [i] . p actions + at k ( slice_u64_le f * k 8 ) ) = k + k 1 }
        ( vec_put [i] . p actions + at 2 & ( slice_u64_le f 16 ) MASKABLE )
    } {}
    // what was there cannot be told: what is there now stays
    ^ ? | == old 0 ( mem_write . p m old ( slice_from_vec [u] o ) F ) 0 - 0 EFAULT
}

// SIG_BLOCK 0, SIG_UNBLOCK 1, SIG_SETMASK 2
@ __sys_sigprocmask Proc p i how i new i old i size → i {
    ? != size 8 { ^ - 0 EINVAL } {}
    : i was ( pst p P_SIGMASK )
    : ~ i now was
    ? != new 0 {
        : ( Vec u ) raw ( vec_new [u] )
        ? ! ( mem_read . p m new 8 raw ) { ^ - 0 EFAULT } {}
        : i set ( slice_u64_le ( slice_from_vec [u] raw ) 0 )
        ?? how { 0 → { = now | was set } 1 → { = now & was ~ set } 2 → { = now set } _ → { ^ - 0 EINVAL } }
    } {}
    ( pset p P_SIGMASK & now MASKABLE )
    ? == old 0 { ^ 0 } {}
    : ( Vec u ) o ( vec_new [u] )
    ( bytes_push_u64_le o # u64 was )
    ^ ? ( mem_write . p m old ( slice_from_vec [u] o ) F ) 0 - 0 EFAULT
}

// 0, or what is wrong with the time at address `at`
@ __bad_time Proc p i at → i {
    : ( Vec u ) raw ( vec_new [u] )
    ? ! ( mem_read . p m at 16 raw ) { ^ - 0 EFAULT } {}
    : i ns ( slice_u64_le ( slice_from_vec [u] raw ) 8 )
    ^ ? | | < ( slice_u64_le ( slice_from_vec [u] raw ) 0 ) 0 < ns 0 >= ns 1000000000 - 0 EINVAL 0
}

// 0, or why nobody can wait on the word at `at`. One the process says is its
// own (`mine`) need not be there.
@ __bad_futex Proc p i at b mine → i {
    ? != & at 3 0 { ^ - 0 EINVAL } {}
    ^ ? | ! ( va_ok . p m at ) & ! mine ! ( mem_allows . p m at 4 PG_R ) - 0 EFAULT 0
}

// Is the word at `at` still `val`? 0, or an error.
@ __futex_is Proc p i at i val → i {
    : ( Vec u ) raw ( vec_new [u] )
    ? ! ( mem_read . p m at 4 raw ) { ^ - 0 EFAULT } {}
    ^ ? == ( slice_u32_le ( slice_from_vec [u] raw ) 0 ) & val 4294967295 0 - 0 EAGAIN
}

// With one thread nobody is ever woken. A wait whose value still holds lasts
// until its time is over; one without a time would last for ever and answers
// as a spurious wake-up. Everything else is Linux's, in its order.
@ __sys_futex Proc p → i {
    : i op & ( sys_arg p 1 ) 4294967295
    : i at ( sys_arg p 0 )
    : i val ( sys_arg p 2 )
    : i time ( sys_arg p 3 )
    // FUTEX_PRIVATE_FLAG 128, FUTEX_CLOCK_REALTIME 256
    : b mine != 0 & op 128
    : b by_date != 0 & op 256
    // FUTEX_WAIT 0, _WAKE 1, _REQUEUE 3, _CMP_REQUEUE 4, _WAIT_BITSET 9,
    // _WAKE_BITSET 10
    : i kind & op ~ 384
    : b waits | == kind 0 == kind 9
    : b moves | == kind 3 == kind 4
    ? & waits != time 0 { : i bad ( __bad_time p time ) ? != bad 0 { ^ bad } {} } {}
    ? | & by_date != kind 9 ! | | | waits moves == kind 1 == kind 10 { ^ - 0 ENOSYS } {}
    // the last two name some of 32 kinds of waking, not none
    ? & | == kind 9 == kind 10 == & ( sys_arg p 5 ) 4294967295 0 { ^ - 0 EINVAL } {}
    // how many to wake, and how many to move
    ? & moves | < ( sx32 val ) 0 < ( sx32 time ) 0 { ^ - 0 EINVAL } {}
    : i bad ( __bad_futex p at mine )
    ? != bad 0 { ^ bad } {}
    ? moves {
        : i other ( __bad_futex p ( sys_arg p 4 ) mine )
        ? != other 0 { ^ other } {}
    } {}
    ? | waits == kind 4 {
        : i is ( __futex_is p at ? waits val ( sys_arg p 5 ) )
        ? != is 0 { ^ is } {}
    } {}
    ? | ! waits == time 0 { ^ 0 } {}
    // WAIT_BITSET has a time to wait until, WAIT one for how long
    : i slept ( __sys_sleep p time ? by_date 0 1 == kind 9 )
    ^ ? < slept 0 slept - 0 ETIMEDOUT
}

// sched_getaffinity: processor 0 alone
@ __sys_affinity Proc p i pid i size i buf → i {
    ? | == size 0 != & size 7 0 { ^ - 0 EINVAL } {}
    ? ! ( __is_me pid ) { ^ - 0 ESRCH } {}
    : ( Vec u ) o ( vec_new [u] )
    ( bytes_push_u64_le o # u64 1 )
    ^ ? ( mem_write . p m buf ( slice_from_vec [u] o ) F ) 8 - 0 EFAULT
}

@ __sys_uname Proc p i buf → i {
    : ( Vec u ) o ( vec_new [u] )
    ( __field65 o `Linux` ) ( __field65 o `riscv-emulator` ) ( __field65 o `6.6.0` )
    ( __field65 o `#1` ) ( __field65 o `riscv64` ) ( __field65 o `` )
    ^ ? ( mem_write . p m buf ( slice_from_vec [u] o ) F ) 0 - 0 EFAULT
}

@ __field65 ( Vec u ) o s t → v {
    : i end + ( vec_len [u] o ) 65
    ( bytes_extend_str o t )
    ~ < ( vec_len [u] o ) end { ( vec_push [u] o 0 ) }
}

// The limits are what they are: RLIMIT_STACK 3 and RLIMIT_NOFILE 7 are finite,
// and a program that wants others hears that it may not.
@ __sys_prlimit Proc p i which i new i old → i {
    ? | < which 0 > which 15 { ^ - 0 EINVAL } {}
    : i lim ?? which { 3 → STACK_SIZE 7 → FD_MAX _ → -1 }
    ? != new 0 {
        : ( Vec u ) raw ( vec_new [u] )
        ? ! ( mem_read . p m new 16 raw ) { ^ - 0 EFAULT } {}
        : ( Slice u ) f ( slice_from_vec [u] raw )
        ? | != ( slice_u64_le f 0 ) lim != ( slice_u64_le f 8 ) lim { ^ - 0 EPERM } {}
    } {}
    ? == old 0 { ^ 0 } {}
    : ( Vec u ) o ( vec_new [u] )
    ( bytes_push_u64_le o # u64 lim ) ( bytes_push_u64_le o # u64 lim )
    ^ ? ( mem_write . p m old ( slice_from_vec [u] o ) F ) 0 - 0 EFAULT
}

// ── running ─────────────────────────────────────────────────────

// Run the process until it ends or `limit` instructions have retired.
@ proc_run Proc p i limit → ProcEnd {
    : ProcEnd e ( __run p limit )
    // one that has ended has no files open, however long its host keeps it
    ?? e { OutOfFuel → {} _ → { ( vec_clear [GFile] . p files ) } }
    ^ e
}

@ __run Proc p i limit → ProcEnd {
    : Machine m . p m
    : i start ( machine_retired m )
    ~ T {
        : i why ( machine_run m - limit - ( machine_retired m ) start )
        ? == why STOP_ECALL {
            ? ( proc_syscall p ) { continue } {}
            : i sig ( pst p P_SIGNAL )
            ^ ? != sig 0 @ ProcEnd { Signalled sig } @ ProcEnd { Exited ( pst p P_EXIT ) }
        } {}
        ? == why STOP_EBREAK { ^ @ ProcEnd { Faulted EXC_BREAKPOINT ( reg_pc m ) ( reg_pc m ) } } {}
        ? == why STOP_TRAP { ^ @ ProcEnd { Faulted ( trap_cause m ) ( trap_value m ) ( reg_pc m ) } } {}
        ^ @ ProcEnd { OutOfFuel }
    }
    ^ @ ProcEnd { OutOfFuel }
}
