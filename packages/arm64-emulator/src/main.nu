// src/main.nu — the arm64-emulator command.
//
//   arm64-emulator [--fuel N] [--mem MB] [--trace] [--stats] [--strace] [--root DIR] PROGRAM [ARG...]
//   arm64-emulator --system [--load ADDR] [--mem MB] [--fuel N] [--trace] [--stats] [--strace] FILE
//
// User mode loads PROGRAM (an AArch64 Linux ELF, static or dynamic)
// into a fresh machine, builds a minimal initial stack at the top of
// the window, runs the interpreter, and exits with the guest's exit
// code. Machine stops that are not a guest exit (fuel, faults, unknown
// instructions) print the reason to stderr and exit 1.
//
// System mode loads FILE as a raw flat binary at the load
// address (default 0x80000) into a flat RAM window (default 128 MiB at
// guest address 0), starts PC there with SP at the top of RAM
// 16-aligned, and runs bare-metal: no ELF, no Linux stack, no svc
// syscalls. The guest prints through the PL011 UART at 0x09000000
// (DR write transmits a byte to host stdout; reads return 0) and
// stops through the test finisher at 0x04000000 (a write of V stops
// with exit code V & 0xff and a clean message). Addresses that are
// neither RAM nor a device record a named fault and stop the machine.
// svc in system mode stops with a named reason (no exception vectors
// yet — a documented limitation).
//
// The initial stack follows the Linux AArch64 process-entry layout:
// sp points at argc, then the argv pointers, a NULL, the envp list
// and the auxv pairs, with the argument strings above, and sp 16-byte
// aligned. envp is the host's environment; stack.nu describes the auxv.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/ext/env.nu`
$ `cpu.nu`
$ `mem.nu`
$ `machine.nu`
$ `guestfs.nu`
$ `elf.nu`
$ `linux.nu`
$ `interp.nu`
$ `system.nu`
$ `stack.nu`
$ `load.nu`

@ opt_int ArgParser p s name i dflt → i {
    ?? ( args_value p name ) {
        T v → {
            ?? ( string_to_int v ) {
                T n → { ^ n }
                // not a number: what the checks refuse
                F e → { ^ -1 }
            }
        }
        F → { ^ dflt }
    }
}

// ── system mode: load-address parsing (0x… hex or decimal) ────────

@ hex_digit i ch → i {
    ? & >= ch 48 <= ch 57 { ^ - ch 48 } {}
    ? & >= ch 97 <= ch 102 { ^ - ch 87 } {}
    ? & >= ch 65 <= ch 70 { ^ - ch 55 } {}
    ^ -1
}

@ parse_dec String s i dflt → i {
    ?? ( string_to_int s ) {
        T v → { ^ v }
        F e → { ^ dflt }
    }
}

@ parse_addr String s i dflt → i {
    : i n ( string_len s )
    ? > n 2 {
        : b c0 == ( string_get s 0 ) 48
        : b c1 | == ( string_get s 1 ) 120 == ( string_get s 1 ) 88
        ? & c0 c1 {
            : ~ i v 0
            : ~ i k 2
            : ~ b ok T
            ~ & < k n ok {
                : i d ( hex_digit ( string_get s k ) )
                ? < d 0 { = ok F } { = v + * v 16 d }
                = k + k 1
            }
            ? ok { ^ v } { ^ dflt }
        } {
            ^ ( parse_dec s dflt )
        }
    } {
        ^ ( parse_dec s dflt )
    }
}

// Is root an existing directory? (The guest fs confinement root.)
// The absolute canonical path of the program, for /proc/self/exe and
// AT_EXECFN. glibc's startup requires the readlinkat answer to be
// absolute (its origin check rejects anything not starting with '/'),
// so a relative command-line path must be resolved — qemu does the
// same. Falls back to the path as given when realpath fails.
@ abs_path String path → String {
    : Path pp ( path_new ( string_data path ) )
    ?? ( path_canonical pp ) {
        T cp → { ^ ( string_from ( path_str cp ) ) }
        F → { ^ ( string_clone path ) }
    }
}

// The guest-visible program path (zig cc). When --root is set
// and the program's absolute host path lives under the root, strip
// the root prefix so the guest sees its OWN path in argv[0],
// AT_EXECFN and /proc/self/exe — the same view proot presents to
// the qemu reference (qemu-user likewise reports the guest path).
// The ELF itself is still read from the host side; only what the
// guest SEES changes. Without --root, or for a program outside the
// root, the absolute host path is kept exactly as before.
@ guest_prog_path String root String progabs → String {
    ? == ( string_len root ) 0 { ^ ( string_clone progabs ) } {}
    : String rootabs ( abs_path root )
    : i n ( string_len rootabs )
    ? & > ( string_len progabs ) n != ( nurl_str_eq ( nurl_str_slice ( string_data progabs ) 0 n ) ( string_data rootabs ) ) 0 {
        ? == ( string_get progabs n ) 47 {
            ^ ( string_from ( nurl_str_slice ( string_data progabs ) n - ( string_len progabs ) n ) )
        } {}
    } {}
    ^ ( string_clone progabs )
}

@ root_is_dir String root → b {
    ?? ( fs_stat ( string_data root ) ) {
        T st → { ^ ( stat_is_dir st ) }
        F e → { ^ F }
    }
}

// ── load + run one program; returns the process exit code ────────
//
// Dynamic linking: when the program has a PT_INTERP, the
// interpreter is resolved inside the --root guest filesystem, mapped
// just below the stack reserve, and the machine starts at the
// INTERPRETER's entry; AT_ENTRY keeps the program's entry and AT_BASE
// carries the interpreter's load base. ld.so does the relocations
// itself as guest code — the emulator only maps segments, provides
// the auxv and serves the file syscalls. Without --root a dynamic
// program is refused with a clear message (there is no guest
// filesystem to resolve the interpreter in).

// The guest's environment. Of the host's it gets what says how to talk to its
// user and where programs lie, and nothing else unasked: the rest may hold keys.
// `extra` is what --env names, NAME to pass the host's value and NAME=VALUE to
// give one. With --home, HOME is the canonical guest home, so that no path of
// the host shows and the guest's view is the same everywhere.
@ env_for_guest ( Vec String ) env ( Vec String ) extra b sethome → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ~ e env {
        : String name ( env_name e )
        : ~ b pass ( env_plain name )
        ~ x extra { ? ( string_eq x name ) { = pass T } {} }
        // a value that is given replaces the host's
        ~ x extra { ? & ( string_contains x `=` ) ( string_eq ( env_name x ) name ) { = pass F } {} }
        ? & sethome ( string_eq name ( string_from `HOME` ) ) { = pass F } {}
        ? pass { ( vec_push [String] out ( string_clone e ) ) } {}
    }
    ~ x extra {
        ? & ( string_contains x `=` ) ! & sethome ( string_eq ( env_name x ) ( string_from `HOME` ) ) { ( vec_push [String] out ( string_clone x ) ) } {}
    }
    ? sethome { ( vec_push [String] out ( string_from ( nurl_str_cat `HOME=` ( string_data ( gf_home_path ) ) ) ) ) } {}
    ^ out
}

@ env_name String e → String {
    : i at ( nurl_str_find ( string_data e ) `=` )
    ^ ? < at 0 ( string_clone e ) ( string_from ( nurl_str_slice ( string_data e ) 0 at ) )
}

@ env_plain String name → b {
    : ( Vec String ) plain ( string_split ( string_from `PATH HOME TERM TZ LANG LANGUAGE LC_ALL LC_COLLATE LC_CTYPE LC_MESSAGES LC_MONETARY LC_NUMERIC LC_TIME` ) ` ` )
    ~ p plain { ? ( string_eq p name ) { ^ T } {} }
    ^ F
}

@ run_program ( Vec u ) img ( Vec String ) argv i fuel i mem_mb b trace b stats b strace String root String tmp String home String prog b net ( Vec String ) extra → i {
    : ~ Machine m ( machine_new * * mem_mb 1024 1024 fuel trace )
    ? strace { = . m strace T } {}
    // the root must be set before the load: the interpreter is
    // resolved through it
    ( machine_set_root m root prog )
    ( machine_set_tmp m tmp )
    ( machine_set_home m home )
    ( machine_set_net m net )
    : String err ( machine_load_program m img argv ( env_for_guest ( env_list ) extra != ( string_len home ) 0 ) prog )
    ? != ( string_len err ) 0 {
        ( nurl_eprintln ( nurl_str_cat `arm64-emulator: ` ( string_data err ) ) )
        ^ 1
    } {}
    // user mode runs under the multi-process loop
    // (single-process runs degenerate to the old behavior —
    // the scheduling flags default F and machine_schedule's
    // gating keeps every path identical)
    ^ ( system_run m stats )
}

// ── system mode: load a flat binary and run it bare-metal ────────
// No ELF, no Linux stack, no syscalls: the image is copied to the
// load address (default 0x80000), PC starts there, SP is the top of
// the RAM window 16-aligned. The guest talks to the world through
// the PL011 UART (0x09000000) and stops through the test finisher
// (0x04000000); svc stops with a named reason (no exception vectors
// yet). Returns the process exit code.

@ run_system ( Vec u ) img i load i fuel i mem_mb b trace b stats b strace → i {
    : ~ Machine m ( machine_new * * mem_mb 1024 1024 fuel trace )
    ? strace { = . m strace T } {}
    ( mem_enable_system . m mem )
    : i n ( vec_len [u] img )
    ? | < load 0 ! ( mem_ok . m mem load n ) {
        ( nurl_eprintln `arm64-emulator: image does not fit the RAM window` )
        ^ 1
    } {}
    ( mem_write_bytes . m mem load img 0 n )
    = . . m cpu pc load
    = . . m cpu sp & . . m mem size ~ 15
    ( machine_run m )
    ( machine_report m )
    ? stats {
        ( nurl_eprintln ( nurl_str_cat `arm64-emulator: stats: ` ( nurl_str_cat ( nurl_str_int . m steps ) ` instructions` ) ) )
    } {}
    ? ( nurl_str_eq . m stop `finisher` ) {
        : String line ( string_new )
        ( string_push_str line `arm64-emulator: finisher: exit code ` )
        ( string_push_int line . m exit_code )
        ( nurl_eprintln ( string_data line ) )
        ^ . m exit_code
    } {
        ? ( nurl_str_eq . m stop `exit` ) { ^ . m exit_code } {
            : String why ( string_new )
            ( string_push_str why `arm64-emulator: stopped: ` )
            ( string_push_str why . m stop )
            ? ( nurl_str_eq . m stop `unknown instruction` ) {
                ( string_push_str why ` (word ` )
                ( em_hex why . m bad_word )
                ( string_push_char why 41 )
            } {}
            ? ( mem_faulted . m mem ) {
                ( string_push_str why ` at address ` )
                ( string_push_str why ( nurl_str_int . . m mem fault_addr ) )
            } {}
            ( string_push_str why ` after ` )
            ( string_push_int why . m steps )
            ( string_push_str why ` instructions` )
            ( nurl_eprintln ( string_data why ) )
            ^ 1
        } }
}

// ── argv splitting ──────────────────────────────────────────────────
// The guest's arguments may start with '-' (busybox uname -m), so the
// emulator's own options must stop at PROGRAM. The stdlib ArgParser
// keeps parsing options after the first positional, so we pre-scan
// argv ourselves, insert a `--` terminator just before PROGRAM, and
// let the parser treat everything after it as positionals. The scan
// replicates the parser's value consumption: a value-taking option
// eats the next token even when it starts with '-'.

// Does this token name a value-taking long option with no attached
// '=' value (so the next token is its value)?
@ opt_takes_next String tok → b {
    ? ( nurl_str_eq ( string_data tok ) `--fuel` ) { ^ T } {
        ? ( nurl_str_eq ( string_data tok ) `--mem` ) { ^ T } {
            ? ( nurl_str_eq ( string_data tok ) `--root` ) { ^ T } {
                ? ( nurl_str_eq ( string_data tok ) `--tmp` ) { ^ T } {
                    ? ( nurl_str_eq ( string_data tok ) `--home` ) { ^ T } {
                        ? | ( nurl_str_eq ( string_data tok ) `--load` ) ( nurl_str_eq ( string_data tok ) `--env` ) { ^ T } {
                            ^ F
                        } } } } } }
}

// Index of the PROGRAM token within toks (argv[1..]), i.e. the first
// token that is not an emulator option. == vec_len when there is none.
@ split_argv ( Vec String ) toks → i {
    : i n ( vec_len [String] toks )
    : ~ i i 0
    ~ < i n {
        : String tok ( vec_at [String] toks i )
        : i tl ( string_len tok )
        ? == tl 0 { ^ i } {}
        ? != ( string_get tok 0 ) 45 { ^ i } {}
        ? == tl 1 { ^ i } {}
        // a terminator is there already
        ? ( nurl_str_eq ( string_data tok ) `--` ) { ^ i } {}
        ? == ( string_get tok 1 ) 45 {
            // long option: value opts without '=' eat the next token
            ? & ( opt_takes_next tok ) < + i 1 n { = i + i 1 } {}
            = i + i 1
        } {
            // short cluster: walk the chars; a value-opt char
            // (f/m/r/l) ends the cluster — the rest of the cluster is
            // its value, or the next token when it is the last char
            : ~ i j 1
            : ~ b done F
            : ~ b took_next F
            ~ & < j tl ! done {
                : i ch ( string_get tok j )
                ? | | | == ch 102 == ch 109 == ch 114 == ch 108 {
                    ? & == + j 1 tl < + i 1 n { = took_next T } {}
                    = done T
                } {
                    = j + j 1
                }
            }
            ? took_next { = i + i 1 } {}
            = i + i 1
        }
    }
    ^ i
}

@ main → i {
    : ArgParser p ( args_new `arm64-emulator` `run AArch64 programs in a safe NURL interpreter: a Linux ELF (user mode) or a bare-metal flat binary (--system)` )
    ( args_flag p `trace` 116 `print pc + op + key registers per instruction to stderr` )
    ( args_flag p `stats` 0 `print the executed instruction count to stderr on exit` )
    ( args_flag p `strace` 0 `log every guest syscall (number, args, return) to stderr` )
    ( args_opt p `fuel` 102 `N` `instruction fuel before stopping (default 100000000)` )
    ( args_opt p `mem` 109 `MB` `guest memory window in MiB (default 64 user mode, 128 system mode)` )
    ( args_opt p `root` 114 `DIR` `host directory mapped to the guest / (read-only, user mode only)` )
    ( args_opt p `tmp` 0 `DIR` `host directory mapped to the guest /tmp (writable, confined, user mode only)` )
    ( args_opt p `home` 0 `DIR` `host directory mapped to the guest $HOME (/home/guest), writable, confined, user mode only` )
    ( args_flag p `net` 0 `let the program open TCP connections (user mode only)` )
    ( args_opt p `env` 0 `NAME[=VALUE]` `pass this environment variable, with the host's value or this one; may be repeated` )
    ( args_flag p `system` 115 `system mode: run a bare-metal flat binary (no ELF, no Linux)` )
    ( args_flag p `help` 104 `print this text` )
    ( args_opt p `load` 108 `ADDR` `system-mode load address, hex or decimal (default 0x80000)` )
    // argv[1..] as owned Strings (env_args_list is the safe API)
    : ( Vec String ) argv ( env_args_list )
    : ( Vec String ) toks ( vec_new [String] )
    : ~ i k 1
    ~ < k ( vec_len [String] argv ) {
        ( vec_push [String] toks ( string_from ( string_data ( vec_at [String] argv k ) ) ) )
        = k + k 1
    }
    // rebuild with a `--` terminator just before PROGRAM so the
    // parser never looks at the guest's arguments
    : i split ( split_argv toks )
    : i ntoks ( vec_len [String] toks )
    : ( Vec String ) all ( vec_new [String] )
    : ~ i k 0
    ~ < k split {
        ( vec_push [String] all ( string_from ( string_data ( vec_at [String] toks k ) ) ) )
        = k + k 1
    }
    ( vec_push [String] all ( string_from `--` ) )
    : ~ i k split
    // the one that was given is not repeated
    ? & < k ntoks == ( nurl_str_eq ( string_data ( vec_at [String] toks k ) ) `--` ) 1 { = k + k 1 } {}
    ~ < k ntoks {
        ( vec_push [String] all ( string_from ( string_data ( vec_at [String] toks k ) ) ) )
        = k + k 1
    }
    ? ! ( args_parse p all ) {
        ( nurl_eprintln ( args_error p ) )
        ( nurl_eprintln ( string_data ( args_usage p ) ) )
        ^ 2
    } {}
    ? ( args_present p `help` ) {
        ( nurl_println ( string_data ( args_usage p ) ) )
        ^ 0
    } {}
    : ( Vec String ) pos ( args_positionals p )
    ? == ( vec_len [String] pos ) 0 {
        ( nurl_eprintln `usage: arm64-emulator [--fuel N] [--mem MB] [--trace] [--stats] [--strace] [--root DIR] [--tmp DIR] [--home DIR] [--net] [--env NAME[=VALUE]] PROGRAM [ARG...]` )
        ( nurl_eprintln `       arm64-emulator --system [--load ADDR] [--mem MB] [--fuel N] [--trace] [--stats] [--strace] FILE` )
        ^ 2
    } {}
    : i fuel ( opt_int p `fuel` 100000000 )
    : b system ( args_present p `system` )
    : ~ i mem_dflt 64
    ? system { = mem_dflt 128 } {}
    : i mem_mb ( opt_int p `mem` mem_dflt )
    ? | | <= fuel 0 <= mem_mb 0 > mem_mb 65536 {
        ( nurl_eprintln `arm64-emulator: bad --fuel or --mem value` )
        ^ 2
    } {}
    : b trace ( args_present p `trace` )
    : b stats ( args_present p `stats` )
    : b strace ( args_present p `strace` )
    : String root ( args_value_or p `root` `` )
    : String tmp ( args_value_or p `tmp` `` )
    : String home ( args_value_or p `home` `` )
    : b net ( args_present p `net` )
    : ( Vec String ) extra ( args_values p `env` )
    ? system {
        ? | | != ( string_len root ) 0 != ( string_len tmp ) 0 != ( string_len home ) 0 {
            ( nurl_eprintln `arm64-emulator: --root/--tmp/--home are user-mode only` )
            ^ 2
        } {}
        ? | net > ( vec_len [String] extra ) 0 {
            ( nurl_eprintln `arm64-emulator: --net and --env are user-mode only` )
            ^ 2
        } {}
        ? > ( vec_len [String] pos ) 1 {
            ( nurl_eprintln `arm64-emulator: --system takes no guest arguments` )
            ^ 2
        } {}
        : i load ( parse_addr ( args_value_or p `load` `0x80000` ) 524288 )
        : String path ( vec_at [String] pos 0 )
        ?? ( read_file_bytes ( string_data path ) ) {
            T img → { ^ ( run_system img load fuel mem_mb trace stats strace ) }
            F e → {
                ( nurl_eprintln ( nurl_str_cat `arm64-emulator: cannot read ` ( string_data path ) ) )
                ^ 1
            }
        }
    } {
        ? & != ( string_len root ) 0 ! ( root_is_dir root ) {
            ( nurl_eprintln ( nurl_str_cat `arm64-emulator: not a directory: ` ( string_data root ) ) )
            ^ 2
        } {}
        ? & != ( string_len tmp ) 0 ! ( root_is_dir tmp ) {
            ( nurl_eprintln ( nurl_str_cat `arm64-emulator: not a directory: ` ( string_data tmp ) ) )
            ^ 2
        } {}
        ? & != ( string_len home ) 0 ! ( root_is_dir home ) {
            ( nurl_eprintln ( nurl_str_cat `arm64-emulator: not a directory: ` ( string_data home ) ) )
            ^ 2
        } {}
        : String path ( vec_at [String] pos 0 )
        ?? ( read_file_bytes ( string_data path ) ) {
            T img → {
                : String progabs ( abs_path path )
                : String gprog ( guest_prog_path root progabs )
                ? == ( nurl_str_eq ( string_data gprog ) ( string_data progabs ) ) 0 {
                    // the guest path differs from the host path: rebuild
                    // argv with the guest path as argv[0] (explicit
                    // element clones — no inner buffer is aliased)
                    : ( Vec String ) argv ( vec_new [String] )
                    ( vec_push [String] argv ( string_clone gprog ) )
                    : ~ i k 1
                    ~ < k ( vec_len [String] pos ) {
                        ( vec_push [String] argv ( string_clone ( vec_at [String] pos k ) ) )
                        = k + k 1
                    }
                    ^ ( run_program img argv fuel mem_mb trace stats strace root tmp home gprog net extra )
                } {
                    ^ ( run_program img pos fuel mem_mb trace stats strace root tmp home progabs net extra )
                }
            }
            F e → {
                ( nurl_eprintln ( nurl_str_cat `arm64-emulator: cannot read ` ( string_data path ) ) )
                ^ 1
            }
        }
    }
}
