// src/stack.nu — the initial guest stack, built at the top of the
// window.
//
// Linux AArch64 process-entry layout: sp points at argc, then the
// argv pointers, a NULL, the envp list and the auxv pairs, with the
// argument strings above the pointer block, and sp 16-byte aligned.
//
// The environment is the HOST's environment, forwarded like
// qemu-aarch64 does (stdlib/ext/env.nu's env_list) — real binaries
// read it (LANG/LC_* select the locale, LS_COLORS/COLUMNS change ls
// output, TZ changes time rendering), so an empty envp would make
// the guest behave differently from the qemu reference.
//
// The auxv carries what glibc's startup
// actually reads:
//
//   AT_PHDR/AT_PHENT/AT_PHNUM  the program header table (elf.nu)
//   AT_PAGESZ                  4096
//   AT_BASE                    the interpreter's load base (0 when
//                              static; dynamic linking)
//   AT_FLAGS                   0
//   AT_ENTRY                   the PROGRAM's entry point (the machine
//                              starts at the interpreter's entry when
//                              dynamic — ld.so jumps to AT_ENTRY)
//   AT_UID/AT_EUID/AT_GID/AT_EGID  1000 (the uid qemu's reference
//                              run reports)
//   AT_HWCAP                   0 — the emulator implements no SVE and
//                              no optional extensions, so glibc's
//                              ifunc resolution must pick the generic
//                              routines; advertising hardware we do
//                              not emulate would crash the guest
//   AT_CLKTCK                  100
//   AT_SECURE                  0
//   AT_RANDOM                  pointer to 16 random bytes (stack
//                              canary / pointer guard seed)
//   AT_EXECFN                  pointer to the argv[0] string
//   AT_NULL                    terminator
//
// There is no AT_SYSINFO_EHDR: no vdso, so clock_gettime and friends
// go through the syscall path, which linux.nu implements.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/random.nu`
$ `stdlib/ext/env.nu`
$ `mem.nu`
$ `machine.nu`

// Write one auxv pair (type, value) at slot k of the block at a.
@ stack_auxv inout Mem mem i a i k i type i val → v {
    ( mem_w64 mem + a * k 16 type )
    ( mem_w64 mem + + a * k 16 8 val )
}

// Returns the new SP, or -1 when anything does not fit (a fault is
// recorded in mem). entry is the PROGRAM's entry (AT_ENTRY); atbase
// is the interpreter load base (AT_BASE, 0 when static); execfn_s is
// the AT_EXECFN string. The caller sets the machine's PC and SP
// separately — PC to the interpreter's entry when dynamic. Takes the
// environment explicitly so execve can pass the guest's envp (the
// initial load passes the host environment).
@ stack_build inout Mem mem ( Vec String ) argv ( Vec String ) env String execfn_s i entry i phdr i phnum i atbase → i {
    : i n ( vec_len [String] argv )
    : i nenv ( vec_len [String] env )
    : ~ i top . mem size
    : ( Vec i ) ptrs ( vec_new [i] )
    // the argument strings, downward from the top of the window
    : ~ i k 0
    ~ < k n {
        : String a ( vec_at [String] argv k )
        = top - top + ( string_len a ) 1
        ? ! ( mem_write_strz mem top a ) { ^ -1 } {}
        ( vec_push [i] ptrs top )
        = k + k 1
    }
    // the environment strings, below the argument strings
    : ( Vec i ) envptrs ( vec_new [i] )
    : ~ i k 0
    ~ < k nenv {
        : String e ( vec_at [String] env k )
        = top - top + ( string_len e ) 1
        ? ! ( mem_write_strz mem top e ) { ^ -1 } {}
        ( vec_push [i] envptrs top )
        = k + k 1
    }
    // the argv[0] string again for AT_EXECFN
    : String prog ( string_clone execfn_s )
    = top - top + ( string_len prog ) 1
    ? ! ( mem_write_strz mem top prog ) { ^ -1 } {}
    : i execfn top
    // 16 random bytes for AT_RANDOM
    : ( Vec u ) rnd ( rand_bytes 16 )
    = top - top 16
    ? ! ( mem_write_bytes mem top rnd 0 16 ) { ^ -1 } {}
    : i randp top
    // the pointer block: argc, argv[0..n), NULL, envp[0..m), NULL,
    // 17 auxv pairs (16 real + AT_NULL)
    : i words + + + n nenv 3 * 17 2
    = top - top * words 8
    = top & top ~ 15
    : i sp top
    ( mem_w64 mem sp n )
    : ~ i j 0
    ~ < j n {
        ( mem_w64 mem + sp * 8 + j 1 ( vec_at [i] ptrs j ) )
        = j + j 1
    }
    : i p + sp * 8 + n 1
    ( mem_w64 mem p 0 )
    : ~ i j 0
    ~ < j nenv {
        ( mem_w64 mem + p * 8 + j 1 ( vec_at [i] envptrs j ) )
        = j + j 1
    }
    ( mem_w64 mem + p * 8 + nenv 1 0 )
    : i a + p * 8 + nenv 2
    ( stack_auxv mem a 0 3 phdr )
    ( stack_auxv mem a 1 4 56 )
    ( stack_auxv mem a 2 5 phnum )
    ( stack_auxv mem a 3 6 4096 )
    ( stack_auxv mem a 4 7 atbase )
    ( stack_auxv mem a 5 8 0 )
    ( stack_auxv mem a 6 9 entry )
    ( stack_auxv mem a 7 11 1000 )
    ( stack_auxv mem a 8 12 1000 )
    ( stack_auxv mem a 9 13 1000 )
    ( stack_auxv mem a 10 14 1000 )
    ( stack_auxv mem a 11 16 0 )
    ( stack_auxv mem a 12 17 100 )
    ( stack_auxv mem a 13 23 0 )
    ( stack_auxv mem a 14 25 randp )
    ( stack_auxv mem a 15 31 execfn )
    ( stack_auxv mem a 16 0 0 )
    ? ( mem_faulted mem ) { ^ -1 } {}
    ^ sp
}

// The initial-load wrapper: host environment, the machine's prog as
// AT_EXECFN, SP installed into the cpu. Returns F when it does not fit.
@ build_stack_full inout Machine m ( Vec String ) argv i entry i phdr i phnum i atbase → b {
    : i sp ( stack_build . m mem argv ( env_list ) . m prog entry phdr phnum atbase )
    ? < sp 0 { ^ F } {}
    = . . m cpu sp sp
    ^ T
}

// The minimal entry point: no ELF metadata available, so AT_PHDR/AT_ENTRY
// are 0. Freestanding guests never read the auxv.
@ build_stack inout Machine m ( Vec String ) argv → b {
    ^ ( build_stack_full m argv 0 0 0 0 )
}
