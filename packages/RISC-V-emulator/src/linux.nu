// src/linux.nu — running a static RV64 Linux program in user mode.
//
// The process a program sees: its stack with arguments, environment and
// auxiliary vector, and the system calls. A call this file does not know
// answers ENOSYS, as an old kernel would, and is counted so that the caller
// can report it.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `run.nu`
$ `elf.nu`

: | ProcEnd {
    Exited i  // exit status
    Faulted i i i  // cause, value, pc
    OutOfFuel
    Unloadable ElfErr
}

: Proc {
    Machine m
    ( Vec i ) st  // the words below
    ( Vec i ) unknown  // numbers of the system calls nobody answered
    // What the program writes goes here, with the descriptor it chose, 1 or
    // 2. Returns how many bytes were taken, or a negative error number.
    ( @ i i ( Vec u ) ) output
}

// the words of a process
: i P_BRK 0
: i P_BRK_MIN 1
: i P_EXIT 2
: i P_DONE 3
: i P_WORDS 8

: i ENOSYS 38
: i EBADF 9
: i EFAULT 14
: i EINVAL 22

@ proc_new Machine m ( @ i i ( Vec u ) ) output → Proc {
    ^ @ Proc { m ( vec_zeroed [i] P_WORDS ) ( vec_new [i] ) output }
}

@ pst Proc p i k → i { ^ ( vec_at [i] . p st k ) }

@ pset Proc p i k i x → v { ( vec_put [i] . p st k x ) }

// ── start ───────────────────────────────────────────────────────

: i STACK_SIZE 8388608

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
    : ElfImage img \ ( elf_load m elf 1073741824 )
    ( pset p P_BRK . img top )
    ( pset p P_BRK_MIN . img top )
    // one page is left free at the top of the address space
    : i top - << 1 & ( ctl m M_BITS ) 63 PAGE_SIZE
    // a segment may have been put where the stack goes
    ? ( __any_mapped m - top STACK_SIZE STACK_SIZE ) { ^ @ !v ElfErr { F @ ElfErr { BadLayout } } } {}
    ? ! ( mem_map m - top STACK_SIZE STACK_SIZE | PG_R PG_W ) { ^ @ !v ElfErr { F @ ElfErr { TooBig } } } {}
    : ~ i at - top 16
    // sixteen bytes for AT_RANDOM; the caller's entropy goes in later
    : i random at
    : ( Vec i ) frame ( vec_new [i] )
    ( vec_push [i] frame ( vec_len [String] argv ) )
    ~ a argv { = at ( __push_str m at ( string_data a ) ) ( vec_push [i] frame at ) }
    ( vec_push [i] frame 0 )
    ~ e envp { = at ( __push_str m at ( string_data e ) ) ( vec_push [i] frame at ) }
    ( vec_push [i] frame 0 )
    : [i aux [i |
    3 . img phdr 4 . img phent 5 . img phnum 6 PAGE_SIZE 7 0 8 0 9 . img entry
    11 1000 12 1000 13 1000 14 1000 16 256 17 100 23 0 25 random 0 0]
    ~ x aux { ( vec_push [i] frame x ) }
    : i sp & - at * 8 ( vec_len [i] frame ) -16
    : ( Vec u ) raw ( vec_new [u] )
    ~ x frame { ( bytes_push_u64_le raw # u64 x ) }
    ? ! ( mem_write m sp ( slice_from_vec [u] raw ) T ) { ^ @ !v ElfErr { F @ ElfErr { TooBig } } } {}
    ( reg_set m 2 sp )
    ( reg_pc_set m . img entry )
    ^ @ !v ElfErr { T }
}

@ __any_mapped Machine m i va i len → b {
    : ~ i at va
    ~ < at + va len { ? != & ( cg . m pages >> at PAGE_LOG2 ) PG_MAP 0 { ^ T } {} = at + at PAGE_SIZE }
    ^ F
}

// ── system calls ────────────────────────────────────────────────

@ __arg Proc p i k → i { ^ ( reg_get . p m + 10 k ) }

// Carry out the system call the machine stopped at and step over it.
// F when the process has ended.
@ proc_syscall Proc p → b {
    : Machine m . p m
    : i nr ( reg_get m 17 )
    : i r ?? nr {
        64 → ( __sys_write p ( __arg p 0 ) ( __arg p 1 ) ( __arg p 2 ) )
        66 → ( __sys_writev p ( __arg p 0 ) ( __arg p 1 ) ( __arg p 2 ) )
        93 → ( __sys_exit p ( __arg p 0 ) )
        94 → ( __sys_exit p ( __arg p 0 ) )
        214 → ( __sys_brk p ( __arg p 0 ) )
        _ → ( __sys_unknown p nr )
    }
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

// One write moves at most this many bytes, so a guest's length never
// becomes a host allocation of that size.
: i IO_CHUNK 1048576

@ __sys_write Proc p i fd i buf i n → i {
    ? & != fd 1 != fd 2 { ^ - 0 EBADF } {}
    ? < n 0 { ^ - 0 EINVAL } {}
    ? == n 0 { ^ 0 } {}
    : i k ? > n IO_CHUNK IO_CHUNK n
    : ( Vec u ) bytes ( vec_new [u] )
    ? ! ( mem_read . p m buf k bytes ) { ^ - 0 EFAULT } {}
    // a short write is an answer; more than there was is none
    : ( @ i i ( Vec u ) ) output . p output
    : i done ( output fd bytes )
    ^ ? > done k k done
}

@ __sys_writev Proc p i fd i iov i cnt → i {
    ? & != fd 1 != fd 2 { ^ - 0 EBADF } {}
    ? | < cnt 0 > cnt 1024 { ^ - 0 EINVAL } {}
    : ( Vec u ) raw ( vec_new [u] )
    ? ! ( mem_read . p m iov * cnt 16 raw ) { ^ - 0 EFAULT } {}
    : ( Slice u ) f ( slice_from_vec [u] raw )
    : ~ i total 0
    : ~ i k 0
    ~ < k cnt {
        : i base ( slice_u64_le f * k 16 )
        : i len ( slice_u64_le f + * k 16 8 )
        = k + k 1
        ? == len 0 { continue } {}
        : i r ( __sys_write p fd base len )
        ? < r 0 { ^ ? > total 0 total r } {}
        = total + total r
        ? < r len { break } {}
    }
    ^ total
}

@ __sys_brk Proc p i want → i {
    : i cur ( pst p P_BRK )
    // below the program, or past the address space
    ? | < want ( pst p P_BRK_MIN ) ! ( va_ok . p m want ) { ^ cur } {}
    : i old & + cur PAGE_MASK -4096
    : i new & + want PAGE_MASK -4096
    ? > new old { ? ! ( __brk_grow p old new ) { ^ cur } {} } {}
    ? < new old { ( mem_unmap . p m new - old new ) } {}
    ( pset p P_BRK want )
    ^ want
}

@ __brk_grow Proc p i old i new → b {
    : ~ i va old
    ? ! ( range_ok . p m old - new old ) { ^ F } {}
    // no page is looked at when the machine cannot hold that many
    ? > >> - new old PAGE_LOG2 ( ctl . p m M_PAGE_LIMIT ) { ^ F } {}
    ~ < va new { ? != & ( cg . . p m pages >> va PAGE_LOG2 ) PG_MAP 0 { ^ F } {} = va + va PAGE_SIZE }
    ^ ( mem_map . p m old - new old | PG_R PG_W )
}

// ── running ─────────────────────────────────────────────────────

// Run the process until it ends or `limit` instructions have retired.
@ proc_run Proc p i limit → ProcEnd {
    : Machine m . p m
    : i stop_at + ( machine_retired m ) limit
    ~ T {
        : i left - stop_at ( machine_retired m )
        : i why ( machine_run m left )
        ? == why STOP_ECALL { ? ! ( proc_syscall p ) { ^ @ ProcEnd { Exited ( pst p P_EXIT ) } } {} continue } {}
        ? == why STOP_EBREAK { ^ @ ProcEnd { Faulted EXC_BREAKPOINT ( reg_pc m ) ( reg_pc m ) } } {}
        ? == why STOP_TRAP { ^ @ ProcEnd { Faulted ( trap_cause m ) ( trap_value m ) ( reg_pc m ) } } {}
        ^ @ ProcEnd { OutOfFuel }
    }
    ^ @ ProcEnd { OutOfFuel }
}
